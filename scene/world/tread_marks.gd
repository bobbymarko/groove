class_name TreadMarks
extends MeshInstance3D
## The tyre track the rear wheel leaves behind: a ribbon of quads laid just
## above the terrain along the rider's path, alternating lug and gap so it
## reads as tread, fading back into the ground colour with age.

const MAX_POINTS := 360        # about 50 m of track
const SPACING := 0.14          # metres between samples, one lug each
const WIDTH := 0.11            # fat-bike contact patch
const LIFT := 0.012            # just above the terrain so it does not z-fight
const REAL_DIRT := Color(0.05, 0.04, 0.03)      ## pressed, damp earth under the tyre
const REAL_SNOW := Color(0.42, 0.5, 0.66)       ## packed snow in shade

var _pts: Array[Vector3] = []
var _rights: Array[Vector3] = []
var _mesh := ImmediateMesh.new()
var real := false              ## the realistic look: a lit, see-through darkening of the ground
var keep := MAX_POINTS         ## how many samples of track stay (fewer for the other riders of a group)

const JUMP := 2.5              ## metres: further than this from the last sample is a new track, not a stripe across


func _init(real_look := false) -> void:
	mesh = _mesh
	top_level = true
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	real = real_look
	if real:
		# The cel material glares in the realistic light: plain lit colour, fading out by its alpha.
		var sm := StandardMaterial3D.new()
		sm.vertex_color_use_as_albedo = true
		sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		sm.roughness = 1.0
		sm.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
		material_override = sm
		return
	var m := MeshLib.cel_material(true)
	m.set_shader_parameter("smooth_lighting", true)
	material_override = m


## Call every frame with the rear-wheel contact point (global), the bike's
## right vector and a height function; samples are spaced SPACING apart.
func add(pos: Vector3, right: Vector3, height_fn: Callable) -> void:
	if not _pts.is_empty():
		var gone := Vector2(_pts[-1].x, _pts[-1].z).distance_to(Vector2(pos.x, pos.z))
		if gone < SPACING:
			return
		if gone > JUMP:
			clear()        # the rider was moved (a group ride's correction, a skip)
	pos.y = float(height_fn.call(pos.x, pos.z)) + LIFT
	var r := Vector3(right.x, 0.0, right.z).normalized()
	if r.length() < 0.5:
		r = Vector3.RIGHT
	_pts.append(pos)
	_rights.append(r)
	if _pts.size() > keep:
		_pts.pop_front()
		_rights.pop_front()
	_rebuild()


func clear() -> void:
	_pts.clear()
	_rights.clear()
	_mesh.clear_surfaces()


func _rebuild() -> void:
	_mesh.clear_surfaces()
	if _pts.size() < 2:
		return
	# A pressed-in track: dark floor fading back to the ground colour. (A lighter
	# lip either side was tried and dropped: it read as an outline.)
	var ground := Palette.TRAIL_DARK
	var lug := ground.darkened(0.38)
	var gap := ground.darkened(0.18)
	if bool(ScenePreset.get_preset(Palette.preset_id).get("snow", false)):
		# Packed snow: the track is a slightly deeper, bluer snow, never brown.
		lug = ground.lerp(Palette.SNOW_SHADOW, 0.55)
		gap = ground.lerp(Palette.SNOW_SHADOW, 0.25)
	var snow := bool(ScenePreset.get_preset(Palette.preset_id).get("snow", false))
	if real:
		ground = Color(REAL_SNOW if snow else REAL_DIRT, 0.0)
		lug = Color(ground, 0.5 if snow else 0.6)
		gap = Color(ground, 0.25 if snow else 0.3)
	_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := _pts.size()
	for i in range(1, n):
		var age := 1.0 - float(i) / float(n)          # 0 = freshest, 1 = about to vanish
		var fade := age * age
		var floor_col := (lug if i % 2 == 0 else gap).lerp(ground, fade)
		var half := WIDTH * 0.5 * (1.0 if i % 2 == 0 else 0.85)
		var a := _pts[i - 1]
		var b := _pts[i]
		var ra := _rights[i - 1] * half
		var rb := _rights[i] * half
		_quad(a - ra, a + ra, b + rb, b - rb, floor_col)
	_mesh.surface_end()


## Upward-facing quad, emitted in both windings so it shows from either side.
func _quad(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, col: Color) -> void:
	for tri in [[p0, p1, p2], [p0, p2, p3], [p0, p2, p1], [p0, p3, p2]]:
		for v in tri:
			_mesh.surface_set_normal(Vector3.UP)
			_mesh.surface_set_color(col)
			_mesh.surface_add_vertex(v)
