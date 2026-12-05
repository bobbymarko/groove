class_name Trail
extends RefCounted
## The trail the rider follows. It runs along +Z, meanders in X, and its height
## profile comes from a grade provider: by default gentle rolling terrain, during
## a workout the upcoming power targets (hard efforts climb, recoveries descend).
## Heights are integrated once per metre and cached so the terrain and the rider
## agree exactly.

const STEP := 1.0                 # metres per height sample
const GRADE_SMOOTHING := 0.16     # per metre; ~6 m to settle

var grade_provider: Callable      # func(z: float) -> float grade in percent, or invalid
var _heights: PackedFloat64Array = [0.0]
## The river's datum (realistic look): the trail's height, but never rising
## faster than RIVER_RISE per metre (water does not climb a 14 % interval) nor
## falling faster than RIVER_FALL. One value per height sample.
var _river: PackedFloat64Array = [0.0]
const RIVER_RISE := 0.008
const RIVER_FALL := 0.05
## The sea's level along the trail (realistic look, coast biome): one value per
## height sample. Workouts swing the trail hundreds of metres, so the sea
## cannot stay put: it creeps after the trail, never rising faster than
## SEA_RISE per metre (a climb lifts the rider onto headlands high over the
## water) and, looking SEA_LOOK metres ahead, starting down early and steadily
## enough to stay SEA_MIN_GAP under the trail. Mostly so gentle that the sea
## reads as level; only a long descent close to the water tilts it as much as
## the trail. The land between trail and water takes up the difference
## (TerrainStreamer's coast).
var sea_on := false
var _sea: PackedFloat64Array = []
const SEA_RISE := 0.025
const SEA_EASE := 0.012          ## how fast it sinks back toward its goal when nothing forces it
const SEA_LOOK := 500
const SEA_MIN_GAP := 2.2
const SEA_BLOCK := 64
var sea_low := 3.5               ## how far under the trail the sea likes to be beside the beaches,
var sea_more := 26.0             ## and how much further beside the highest land (the shore's kind sets both)
var _sea_noise := FastNoiseLite.new()
var _grade := 0.0
var _noise := FastNoiseLite.new()
var _bend := FastNoiseLite.new()   ## the meander: plain noise, no finer layers (they made the trail jink every 10-25 m)
var _seed := 7


func _init(seed_value: int = 7) -> void:
	_seed = seed_value
	_noise.seed = seed_value
	_noise.frequency = 0.02
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_bend.seed = seed_value
	_bend.frequency = 0.02
	_bend.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_bend.fractal_type = FastNoiseLite.FRACTAL_NONE
	_sea_noise.seed = 21
	_sea_noise.frequency = 0.0011
	_sea_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH


## An independent copy for worker threads: same meander and the heights cached
## so far. The copy extends itself with the default profile if asked further,
## so callers must extend the original first (see TerrainStreamer._pump).
func snapshot() -> Trail:
	var t := Trail.new(_seed)
	t._heights = _heights.duplicate()
	t._river = _river.duplicate()
	t._grade = _grade
	t.sea_on = sea_on
	t.sea_low = sea_low
	t.sea_more = sea_more
	t._sea = _sea.duplicate()
	return t


## Lateral position of the trail centre at distance z.
func x_at(z: float) -> float:
	# Wavelengths of roughly 200 m and 70 m: sweeping bends, no wobble.
	return _bend.get_noise_2d(z * 0.25, 0.0) * 14.0 + _bend.get_noise_2d(z * 0.7, 50.0) * 3.0


## Lateral slope dx/dz, used for heading and lean.
func dx_at(z: float) -> float:
	return (x_at(z + 0.5) - x_at(z - 0.5))


## Curvature (second derivative of x over a 6 m baseline), positive bends right.
func curvature_at(z: float) -> float:
	return (x_at(z + 3.0) - 2.0 * x_at(z) + x_at(z - 3.0)) / 9.0


## Height of the trail at distance z (extends the cache as needed).
func h_at(z: float) -> float:
	if z <= 0.0:
		return _heights[0]
	var idx := int(floor(z / STEP))
	while _heights.size() <= idx + 1:
		_extend()
	var f := z / STEP - idx
	return lerpf(_heights[idx], _heights[idx + 1], f)


## The river datum at z, from what is cached (never extends the trail).
func river_base(z: float) -> float:
	var f := clampf(z / STEP, 0.0, float(_river.size() - 1))
	var i := mini(int(floor(f)), _river.size() - 2)
	if i < 0:
		return _river[0]
	return lerpf(_river[i], _river[i + 1], f - i)


## The sea's level at z (coast). Extends the trail SEA_LOOK metres past z.
func sea_at(z: float) -> float:
	var f := maxf(z / STEP, 0.0)
	var i := int(floor(f))
	while _sea.size() <= i + 1:
		_sea_block()
	return lerpf(_sea[i], _sea[i + 1], f - i)


## How far under the trail the sea would like to be at sample i: low
## beside the long beaches, higher where the coast is cliffs.
func sea_goal_gap(i: int) -> float:
	var n := _sea_noise.get_noise_1d(float(i) * STEP)
	return sea_low + sea_more * smoothstep(-0.1, 0.45, n)


func _sea_block() -> void:
	var i0 := _sea.size()
	var i1 := i0 + SEA_BLOCK
	h_at((i1 + SEA_LOOK) * STEP)
	for i in range(i0, i1):
		var goal := _heights[i] - sea_goal_gap(i)
		if i == 0:
			_sea.append(minf(goal, _heights[0] - SEA_MIN_GAP))
			continue
		var prev := _sea[i - 1]
		var s := prev + clampf(goal - prev, -SEA_EASE * STEP, SEA_RISE * STEP)
		# Wherever the trail ahead dips toward the water, start down now, at the
		# steady rate that just clears it (never less than needed, so a long
		# descent is shared out smoothly rather than met with a sudden drop).
		var need := 0.0
		for j in range(i, i + SEA_LOOK + 1, 4):
			need = maxf(need, (prev - (_heights[j] - SEA_MIN_GAP)) / float(j - i + 1))
		_sea.append(minf(s, prev - need * STEP))


## Current grade in percent at z (from the cached profile).
func grade_at(z: float) -> float:
	return (h_at(z + 1.0) - h_at(z - 1.0)) / 2.0 * 100.0


func heading_at(z: float) -> Vector3:
	return Vector3(dx_at(z), (h_at(z + 0.5) - h_at(z - 0.5)), 1.0).normalized()


func position_at(z: float) -> Vector3:
	return Vector3(x_at(z), h_at(z), z)


func _extend() -> void:
	var z := _heights.size() * STEP
	var target := _default_grade(z)
	if grade_provider.is_valid():
		var g: Variant = grade_provider.call(z)
		if g is float or g is int:
			target = float(g)
	_grade = lerpf(_grade, target, GRADE_SMOOTHING)
	_heights.append(_heights[-1] + _grade / 100.0 * STEP)
	_river.append(_river[-1] + clampf(_heights[-1] - _river[-1], -RIVER_FALL * STEP, RIVER_RISE * STEP))


func _default_grade(z: float) -> float:
	return _noise.get_noise_2d(z * 0.35, 200.0) * 5.0


## Map a workout target (fraction of FTP) to a visual grade: easy spins
## descend, threshold and above climb. Exaggerated well beyond real trails so
## a hard interval reads as a wall at this render scale: 0.5 FTP -> -8 %,
## 0.7 flat, 1.06 -> +14 %, 1.2 -> +20 %, capped at 24 %.
static func grade_for_target(fraction: float) -> float:
	return clampf((fraction - 0.7) * 40.0, -10.0, 24.0)
