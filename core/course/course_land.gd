class_name CourseLand
extends RouteDem
## The ground of a course made for a workout (Course): rolling valley floor,
## a cone of a mountain for every climb (the road switchbacks up its flank),
## lakes and rivers carved into it, and big ranges kept well back from the road
## for the horizon. Stands in for real elevation data (RouteDem), so the
## true-map rider (R42) rides it unchanged. Read-only once built: terrain
## workers sample it freely.

const FLANK := 0.22             ## mountain flank: rise per metre out from the peak
const TOP_ROUND := 60.0         ## the peak is rounded over this radius
const FIELD_CELL := 100.0       ## distance-to-the-road field
const FIELD_PAD := 4000.0
const RANGE_FROM := 1400.0      ## the far ranges rise from this far off the road...
const RANGE_TO := 3600.0        ## ...to their full height here
const LAKE_SHORE := 0.12        ## a lake's shore climbs this much per metre
const RIVER_BANK := 0.1         ## and a river's valley side

## {c: Vector2, peak: float, foot: float (radius where it meets the valley)}
var mountains: Array[Dictionary] = []
## {c: Vector2, r: float, level: float, ph: float}
var lakes: Array[Dictionary] = []
## {p: Vector2 (where the road crosses), d: Vector2 (along it), level: float, half: float, len: float}
var rivers: Array[Dictionary] = []

var _base := FastNoiseLite.new()
var _fine := FastNoiseLite.new()
var _range := FastNoiseLite.new()
var _rough := FastNoiseLite.new()
var _field := PackedFloat32Array()
var _field_o := Vector2.ZERO
var _field_w := 0
var _field_h := 0


func _init(seed_v := 1) -> void:
	_base.seed = seed_v
	_base.frequency = 1.0 / 900.0
	_base.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_fine.seed = seed_v + 1
	_fine.frequency = 1.0 / 160.0
	_range.seed = seed_v + 2
	_range.frequency = 1.0 / 2600.0
	_range.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	_range.fractal_octaves = 5
	_rough.seed = seed_v + 3
	_rough.frequency = 1.0 / 380.0
	_rough.fractal_octaves = 3


func has_data() -> bool:
	return true


## The valley floor alone: gentle rolls, a few metres either way.
func base(x: float, z: float) -> float:
	return _base.get_noise_2d(x, z) * 14.0 + _fine.get_noise_2d(x, z) * 2.5


## A lake's shoreline radius toward angle a (round, with bays and points).
static func lake_r(l: Dictionary, a: float) -> float:
	return float(l.r) * (1.0 + 0.16 * sin(3.0 * a + float(l.ph)) + 0.08 * sin(5.0 * a + float(l.ph) * 2.3))


## A river's centre line wanders this far off its straight line at t metres along it.
static func river_wander(rv: Dictionary, t: float) -> float:
	return 40.0 * sin(t / 230.0 + float(rv.level)) + 18.0 * sin(t / 90.0)


func height(x: float, z: float) -> float:
	var p := Vector2(x, z)
	var h := base(x, z)
	var off := _road_distance(p)
	if off > RANGE_FROM:
		var k := smoothstep(RANGE_FROM, RANGE_TO, off)
		var r := _range.get_noise_2d(x, z) * 0.5 + 0.5
		h += k * (180.0 + 900.0 * r * r)
	for m in mountains:
		var c: Vector2 = m.c
		var foot: float = m.foot
		var d := p.distance_to(c)
		if d > foot + 200.0:
			continue
		var peak: float = m.peak
		var cone := peak - FLANK * d
		if d < TOP_ROUND:
			cone = peak - FLANK * (d * d / (2.0 * TOP_ROUND) + TOP_ROUND * 0.5)   # rounded, the same slope at its edge
		# Gullies and spurs down the flanks, faint where the road runs (its grade stays the plan's).
		cone += _rough.get_noise_2d(x, z) * lerpf(1.5, 16.0, smoothstep(40.0, 260.0, off)) * smoothstep(TOP_ROUND, TOP_ROUND * 3.0, d)
		h = _smax(h, cone, 40.0)
	for l in lakes:
		var c: Vector2 = l.c
		var d := p.distance_to(c)
		if d > float(l.r) * 1.25 + 400.0:
			continue                   # (lake_r is never over 1.24 r: no need to work the shore out)
		var rr := lake_r(l, (p - c).angle())
		if d > rr + 400.0:
			continue
		var level: float = l.level
		h = minf(h, level if d < rr else level + (d - rr) * LAKE_SHORE)
	for rv in rivers:
		var o: Vector2 = rv.p
		var dir: Vector2 = rv.d
		var t := (p - o).dot(dir)
		if absf(t) > float(rv.len):
			continue
		var across := absf((p - o).dot(dir.orthogonal()) - river_wander(rv, t))
		if across > 300.0:
			continue
		var level: float = rv.level
		var half: float = rv.half
		h = minf(h, level + maxf(across - half, 0.0) * RIVER_BANK)
	return h


static func _smax(a: float, b: float, k: float) -> float:
	var hh := clampf(0.5 + 0.5 * (b - a) / k, 0.0, 1.0)
	return lerpf(a, b, hh) + k * hh * (1.0 - hh)


## The road's line, for the horizon: distance to it on a coarse grid (100 m),
## blended between cells. Call once the road is laid.
func set_road(points: PackedVector2Array) -> void:
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for q in points:
		lo = lo.min(q)
		hi = hi.max(q)
	_field_o = lo - Vector2(FIELD_PAD, FIELD_PAD)
	_field_w = int(ceil((hi.x - lo.x + 2.0 * FIELD_PAD) / FIELD_CELL)) + 1
	_field_h = int(ceil((hi.y - lo.y + 2.0 * FIELD_PAD) / FIELD_CELL)) + 1
	_field.resize(_field_w * _field_h)
	_field.fill(INF)
	for q in points:
		var c := Vector2i(((q - _field_o) / FIELD_CELL).round())
		_field[c.y * _field_w + c.x] = 0.0
	# Two-pass chamfer distance (3-4 weights, near enough for a horizon).
	var a := FIELD_CELL
	var b := FIELD_CELL * 1.4142
	for y in _field_h:
		for x in _field_w:
			var i := y * _field_w + x
			var v := _field[i]
			if x > 0: v = minf(v, _field[i - 1] + a)
			if y > 0:
				v = minf(v, _field[i - _field_w] + a)
				if x > 0: v = minf(v, _field[i - _field_w - 1] + b)
				if x < _field_w - 1: v = minf(v, _field[i - _field_w + 1] + b)
			_field[i] = v
	for y in range(_field_h - 1, -1, -1):
		for x in range(_field_w - 1, -1, -1):
			var i := y * _field_w + x
			var v := _field[i]
			if x < _field_w - 1: v = minf(v, _field[i + 1] + a)
			if y < _field_h - 1:
				v = minf(v, _field[i + _field_w] + a)
				if x < _field_w - 1: v = minf(v, _field[i + _field_w + 1] + b)
				if x > 0: v = minf(v, _field[i + _field_w - 1] + b)
			_field[i] = v


func _road_distance(p: Vector2) -> float:
	if _field.is_empty():
		return 0.0
	var f := (p - _field_o) / FIELD_CELL
	var x0 := floori(f.x)
	var y0 := floori(f.y)
	if x0 < 0 or y0 < 0 or x0 >= _field_w - 1 or y0 >= _field_h - 1:
		return FIELD_PAD + 1000.0
	var tx := f.x - x0
	var ty := f.y - y0
	var i := y0 * _field_w + x0
	return lerpf(lerpf(_field[i], _field[i + 1], tx), lerpf(_field[i + _field_w], _field[i + _field_w + 1], tx), ty)
