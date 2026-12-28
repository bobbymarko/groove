class_name RealClouds
extends SubViewport
## The realistic look's clouds as a picture of the whole sky, fixed to the
## compass (R43): the sky shader (real_sky.gdshader) reads it smoothly at full
## resolution instead of marching the clouds itself. Clouds change slowly
## (they drift a few metres a second kilometres away), so the costly march
## (cloud_pano.gdshader) redraws only a few tiles of the picture a frame, the
## ones in view far more often than the rest; when the view turns, tiles
## coming into view are the stalest and go first.
## Drawn on the screen at half resolution, as they were, the clouds' edges were
## blocky and the march's grain, fixed to the screen, crawled across them
## whenever the view turned; here grain and edges turn with the sky.

const SIZE := Vector2i(4096, 1024)       ## about 11 texels a degree round the compass, 15-26 a degree near the horizon
const TILE := Vector2i(256, 128)
const PER_FRAME := 2                     ## 65,536 texels per frame, prioritising the current view
const SEEN_WEIGHT := 8.0                 ## how much sooner a tile in view comes round than one out of view
const MARGIN := 0.35                     ## radians past the view's edge that still count as in view
const PANO_LOW := -0.1                   ## as sky_march.gdshaderinc
const PANO_SHAPE := 0.75

var mat := ShaderMaterial.new()          ## the march's parameters (RealLook keeps them the same as the sky's)
var _rects: Array[ColorRect] = []
var _age := PackedFloat32Array()
var _az := PackedFloat32Array()          ## each tile's middle, compass (radians)
var _el := PackedVector2Array()          ## each tile's lowest and highest elevation (radians)
var _fill := true                        ## the first frame marches every tile
var _seen := PackedByteArray()           ## kept from frame to frame, not made anew
var _shown: Array[int] = []              ## the tiles marched last frame: the only ones to hide again


func _init() -> void:
	name = "RealClouds"
	size = SIZE
	disable_3d = true
	use_hdr_2d = true                    # float texels: light past 1
	transparent_bg = true
	render_target_clear_mode = SubViewport.CLEAR_MODE_NEVER   # tiles not marched this frame keep what they had
	render_target_update_mode = SubViewport.UPDATE_ALWAYS
	mat.shader = load("res://scene/real/cloud_pano.gdshader")
	mat.set_shader_parameter("pano_size", Vector2(SIZE))
	var cols := SIZE.x / TILE.x
	var rows := SIZE.y / TILE.y
	for ty in rows:
		for tx in cols:
			var r := ColorRect.new()
			r.position = Vector2(tx * TILE.x, ty * TILE.y)
			r.size = Vector2(TILE)
			r.material = mat
			add_child(r)
			_rects.append(r)
			_age.append(0.0)
			_az.append((float(tx) + 0.5) / float(cols) * TAU - PI)
			_el.append(Vector2(elevation(float(ty + 1) / float(rows)), elevation(float(ty) / float(rows))))


## The elevation (radians) at a height `v` down the picture (0 top, 1 bottom).
static func elevation(v: float) -> float:
	return PANO_LOW + (0.5 * PI - PANO_LOW) * pow(clampf(1.0 - v, 0.0, 1.0), 1.0 / PANO_SHAPE)


## March every tile next frame (the clouds' noise has arrived, or the sky changed all at once).
func refill() -> void:
	_fill = true


## Every frame: march the tiles that most need it for this view (with no camera
## yet, `cam` null: simply the stalest).
func update(cam: Camera3D) -> void:
	if _fill:
		_fill = false
		for i in _rects.size():
			_rects[i].visible = true
			_age[i] = 0.0
		_shown.assign(range(_rects.size()))
		return
	if cam == null:
		var none := _seen
		none.resize(_rects.size())
		none.fill(0)
		for i in _rects.size():
			_age[i] += 1.0
		_show(choose(_age, none, PER_FRAME))
		return
	var fwd := -cam.global_basis.z
	var az_c := atan2(fwd.z, fwd.x)
	var el_c := asin(clampf(fwd.y, -1.0, 1.0))
	var half_v := deg_to_rad(cam.fov) * 0.5
	var vp := cam.get_viewport().get_visible_rect().size
	var half_h := atan(tan(half_v) * vp.x / maxf(vp.y, 1.0))
	var tile_half := PI / float(SIZE.x / TILE.x)
	var seen := _seen
	seen.resize(_rects.size())
	for i in _rects.size():
		_age[i] += 1.0
		var el: Vector2 = _el[i]
		seen[i] = int(absf(wrapf(_az[i] - az_c, -PI, PI)) < half_h + tile_half + MARGIN \
			and el.x < el_c + half_v + MARGIN and el.y > el_c - half_v - MARGIN)
	_show(choose(_age, seen, PER_FRAME))


## March these tiles this frame, and no longer the last frame's.
func _show(pick: Array[int]) -> void:
	for i in _shown:
		_rects[i].visible = false
	for i in pick:
		_rects[i].visible = true
		_age[i] = 0.0
	_shown = pick


## The `n` tiles to march: the stalest, a tile in view (`seen`) counting
## SEEN_WEIGHT times its age. Pure (unit-tested).
static func choose(age: PackedFloat32Array, seen: PackedByteArray, n: int) -> Array[int]:
	var pick: Array[int] = []
	var score: Array[float] = []
	for i in age.size():
		var s := age[i] * (SEEN_WEIGHT if seen[i] != 0 else 1.0)
		var at := score.size()
		while at > 0 and score[at - 1] < s:
			at -= 1
		if at < n:
			score.insert(at, s)
			pick.insert(at, i)
			if score.size() > n:
				score.pop_back()
				pick.pop_back()
	return pick
