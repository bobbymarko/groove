class_name TreadMarks
extends MeshInstance3D
## The tyre track the rear wheel leaves behind: a ribbon of quads laid just
## above the terrain along the rider's path, alternating lug and gap so it
## reads as tread, fading back into the ground colour with age.

const MAX_POINTS := 360        # about 50 m of track
const SPACING := 0.14          # metres between samples, one lug each
const WIDTH := 0.11            # fat-bike contact patch
const LIFT := 0.012            # just above the terrain so it does not z-fight
const JUMP := 2.5              # metres: further than this from the last sample is a new track, not a stripe across
const REAL_SPACING := 0.3      # realistic: the shader draws the knobs, so samples only follow the bends
const REACH := 0.12            # realistic: half the ribbon's width, the crumbled lip and all

var _pts: Array[Vector3] = []
var _rights: Array[Vector3] = []
var _first := 0                ## the oldest point still drawn (older ones wait in front to be dropped together)
var _gone := 0                 ## points taken off the front for good: with _first, how many the track has outrun
var _verts := PackedVector3Array()   ## kept between rebuilds: a full track is the same size every time
var _norms := PackedVector3Array()
var _cols := PackedColorArray()
var _idx := PackedInt32Array()       ## two triangles over each quad's four corners; the same numbers every time, so only added to
var _mesh := ArrayMesh.new()
var real := false              ## the realistic look: a print pressed into the ground (tread_marks.gdshader)
var spacing := SPACING
var keep := MAX_POINTS         ## how many samples of track stay (fewer for the other riders of a group)
var lift := LIFT               ## above what height_fn gives (a map route's trail is laid a little over it)
var snow := 0.0                ## realistic: how snowy it is under the wheel now; each sample remembers its own
var _snows := PackedFloat32Array()
var _uvs := PackedVector2Array()
var _snow_for := ""            ## the preset _snow was read for
var _snow := false


func _init(real_look := false) -> void:
	mesh = _mesh
	top_level = true
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	real = real_look
	if real:
		spacing = REAL_SPACING
		keep = 160
		var p := ShaderMaterial.new()
		p.shader = load("res://scene/world/tread_marks.gdshader")
		p.set_shader_parameter("puff", WheelDust.noise())
		p.set_shader_parameter("reach", REACH)
		material_override = p
		return
	var m := MeshLib.cel_material(true)
	m.set_shader_parameter("smooth_lighting", true)
	material_override = m


## The tread's width in metres (realistic look): a fat bike's is twice a gravel bike's.
func set_tyre(width: float) -> void:
	if real:
		(material_override as ShaderMaterial).set_shader_parameter("tyre", width * 0.5)


## Call every frame with the rear-wheel contact point (global), the bike's
## right vector and a height function; samples are spaced `spacing` apart.
func add(pos: Vector3, right: Vector3, height_fn: Callable) -> void:
	if not _pts.is_empty():
		var moved := Vector2(_pts[-1].x, _pts[-1].z).distance_to(Vector2(pos.x, pos.z))
		if moved < spacing:
			return
		if moved > JUMP:
			clear()        # the rider was moved (a group ride's correction, a skip)
	pos.y = float(height_fn.call(pos.x, pos.z)) + lift
	var r := Vector3(right.x, 0.0, right.z).normalized()
	if r.length() < 0.5:
		r = Vector3.RIGHT
	_pts.append(pos)
	_rights.append(r)
	_snows.append(snow)
	if _pts.size() - _first > keep:
		_first += 1
		# (dropped a few hundred at a time: taking one off the front moves all the rest, every lug)
		if _first >= keep:
			_pts = _pts.slice(_first)
			_rights = _rights.slice(_first)
			_snows = _snows.slice(_first)
			_gone += _first
			_first = 0
	_rebuild()


func clear() -> void:
	_pts.clear()
	_rights.clear()
	_snows.clear()
	_first = 0
	_gone = 0
	_mesh.clear_surfaces()


func _rebuild() -> void:
	_mesh.clear_surfaces()
	var n := _pts.size() - _first
	if n < 2:
		return
	if real:
		_rebuild_real(n)
		return
	# A pressed-in track: dark floor fading back to the ground colour. (A lighter
	# lip either side was tried and dropped: it read as an outline.)
	var ground := Palette.TRAIL_DARK
	var lug := ground.darkened(0.38)
	var gap := ground.darkened(0.18)
	if _snow_for != Palette.preset_id:
		_snow_for = Palette.preset_id
		_snow = bool(ScenePreset.get_preset(Palette.preset_id).get("snow", false))
	if _snow:
		# Packed snow: the track is a slightly deeper, bluer snow, never brown.
		lug = ground.lerp(Palette.SNOW_SHADOW, 0.55)
		gap = ground.lerp(Palette.SNOW_SHADOW, 0.25)
	# Rebuilt at every new lug (most frames at speed): written straight into
	# arrays, not vertex by vertex through the engine. Each quad is four corners
	# and two triangles over them. Once only: the shader draws both sides itself
	# (cull_disabled), and a second copy wound the other way was the same picture
	# drawn twice in the same place.
	var quads := n - 1
	if _verts.size() != quads * 4:
		_verts.resize(quads * 4)
		_cols.resize(quads * 4)
		_norms.resize(quads * 4)
		_norms.fill(Vector3.UP)
		@warning_ignore("integer_division")
		var had := _idx.size() / 6       # (always a whole number of quads)
		_idx.resize(quads * 6)
		for q in range(had, quads):
			var v := q * 4
			var t := q * 6
			_idx[t] = v; _idx[t + 1] = v + 1; _idx[t + 2] = v + 2
			_idx[t + 3] = v; _idx[t + 4] = v + 2; _idx[t + 5] = v + 3
	# Lug or gap by the point's own number, not its place in the window: counted
	# from the oldest point drawn, the whole pattern stepped one lug at every new point.
	var odd := (_gone + _first) & 1
	var o := 0
	for i in range(1, n):
		var age := 1.0 - float(i) / float(n)          # 0 = freshest, 1 = about to vanish
		var fade := age * age
		var is_lug := ((i + odd) & 1) == 0
		var floor_col := (lug if is_lug else gap).lerp(ground, fade)
		var half := WIDTH * 0.5 * (1.0 if is_lug else 0.85)
		var a := _pts[_first + i - 1]
		var b := _pts[_first + i]
		var ra := _rights[_first + i - 1] * half
		var rb := _rights[_first + i] * half
		_verts[o] = a - ra; _verts[o + 1] = a + ra; _verts[o + 2] = b + rb; _verts[o + 3] = b - rb
		_cols[o] = floor_col; _cols[o + 1] = floor_col; _cols[o + 2] = floor_col; _cols[o + 3] = floor_col
		o += 4
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _verts
	arrays[Mesh.ARRAY_NORMAL] = _norms
	arrays[Mesh.ARRAY_COLOR] = _cols
	arrays[Mesh.ARRAY_INDEX] = _idx
	_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)


## Two vertices a sample, so the print runs on unbroken from one to the next.
func _rebuild_real(n: int) -> void:
	if _verts.size() != n * 2:
		_verts.resize(n * 2)
		_norms.resize(n * 2)
		_cols.resize(n * 2)
		_uvs.resize(n * 2)
		@warning_ignore("integer_division")
		var had := _idx.size() / 6
		_idx.resize((n - 1) * 6)
		for q in range(had, n - 1):
			var v := q * 2
			var t := q * 6
			_idx[t] = v; _idx[t + 1] = v + 1; _idx[t + 2] = v + 2
			_idx[t + 3] = v + 1; _idx[t + 4] = v + 3; _idx[t + 5] = v + 2
	var from := (_gone + _first) % 500       # (metres along stay small, or a long ride would lose the knobs; 150 m is a whole number of them, so no seam)
	for i in n:
		var p := _pts[_first + i]
		var r := _rights[_first + i]
		var o := i * 2
		var old := 1.0 - float(i) / float(n)
		var c := Color(_snows[_first + i], 0.0, 0.0, 1.0 - old * old)
		var along := (from + i) * spacing
		_verts[o] = p - r * REACH; _verts[o + 1] = p + r * REACH
		_norms[o] = r; _norms[o + 1] = r
		_cols[o] = c; _cols[o + 1] = c
		_uvs[o] = Vector2(-1.0, along); _uvs[o + 1] = Vector2(1.0, along)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _verts
	arrays[Mesh.ARRAY_NORMAL] = _norms
	arrays[Mesh.ARRAY_COLOR] = _cols
	arrays[Mesh.ARRAY_TEX_UV] = _uvs
	arrays[Mesh.ARRAY_INDEX] = _idx
	_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
