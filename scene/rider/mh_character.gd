class_name MhCharacter
extends Node3D
## A realistic rider put together from MakeHuman parts (CC0) for a
## CharacterLook: the body with its skin and eyes, then hair, clothes, shoes
## and the rest, each on the body's one skeleton so they all move together.
## Skin under what is worn is tucked in (each covering part has a bit in the
## body's UV2), so it never pokes through cloth when the legs bend.

## Skins whose picture is not the colour its swatch promises: the woman's Tan is painted nearly white.
const TONES := {"female/tan": Vector3(0.84, 0.66, 0.53)}
const SKIN_SHADER := preload("res://scene/rider/mh_skin.gdshader")
const CLOTH_SHADER := preload("res://scene/rider/mh_cloth.gdshader")
const GEAR_SHADER := preload("res://scene/rider/mh_gear.gdshader")
const HAIR_SHADER := preload("res://scene/rider/mh_hair.gdshader")
const LOCKS_SHADER := preload("res://scene/rider/mh_locks.gdshader")
const BEARD_SHADER := preload("res://scene/rider/mh_beard.gdshader")
const STUBBLE_SHADER := preload("res://scene/rider/mh_stubble.gdshader")
const BROW_SHADER := preload("res://scene/rider/mh_brow.gdshader")
## Outer layers are drawn this many metres nearer the camera (mh_cloth.gdshader).
const LAYER_BIAS := {"shoes": 0.012, "bottom": 0.016, "top": 0.022, "gloves": 0.014}
## A top hangs over the trousers and both bend at the waist, so round the hips it is
## drawn this much nearer still; the trousers never show through it.
const HIP_BIAS := 0.07
## Long trousers over the shoes: the hem stays in front of the laces and the heel.
const FOOT_BIAS := 0.05
## Eyes, brows and lashes are each a few centimetres: under a pixel long before a rider up
## the road (drawn out to 260 m) is this far off, so past it they are not drawn. Glasses are wider.
const FACE_SEEN := 50.0
const GLASSES_SEEN := 80.0
## How far a part's covered vertices tuck in. Not a waistband: as the rider leans the top
## rides up, and tucked bits would show as notches with skin between them.
const TUCK := {"bottom": 0.0}

var skeleton: Skeleton3D
var look: Dictionary = {}
var _bottom: ShaderMaterial  ## the trousers worn now; they are told where the feet are
var _skin: ShaderMaterial    ## the skin, when in shoes; it is told where the feet are
var _top: ShaderMaterial     ## the top worn now; it is told where the hips are
var ground_offset := 0.0    ## how far the skeleton's origin is above the soles, in metres

static var _textures: Dictionary = {}
static var _warming: Dictionary = {}      # picture path -> true: asked for in the background (warm), not yet taken
static var _eye_mats: Dictionary = {}     # eyes id -> their material: the same for every rider with those eyes
static var _pressed: Dictionary = {}      # hair file + helmet -> the hair as it lies under it (_under_helmet)
static var _card_mats: Dictionary = {}    # [picture, colour, grey] -> a lash material, likewise

# The bones the clothes are told about each frame, found once a build, and where each
# was when the materials last heard: a rider standing still (or unseen) costs nothing.
const SIDES: Array[String] = ["l", "r"]
const FOOT_PARAM: Array[StringName] = [&"foot_l", &"foot_r"]
const DOWN_PARAM: Array[StringName] = [&"down_l", &"down_r"]
const BALL_PARAM: Array[StringName] = [&"ball_l", &"ball_r"]
var _found := false
var _pelvis := -1
var _foot := PackedInt32Array([-1, -1])
var _calf := PackedInt32Array([-1, -1])
var _ball := PackedInt32Array([-1, -1])
var _shod := false
var _was_hips := Vector3.INF
var _was_foot: Array[Vector3] = [Vector3.INF, Vector3.INF]     # as the skin heard it
var _was_calf: Array[Vector3] = [Vector3.INF, Vector3.INF]
var _was_ball: Array[Vector3] = [Vector3.INF, Vector3.INF]
var _was_hem: Array[Vector3] = [Vector3.INF, Vector3.INF]      # as the trousers heard it


## Build (or rebuild) for a look. False if the parts are missing.
## On a bike, leaning forward: long hair lies along the back. Set before build().
var seated := false


func build(new_look: Dictionary) -> bool:
	look = CharacterLook.sanitize(new_look)
	for c in get_children():
		remove_child(c)
		c.queue_free()
	skeleton = null
	_top = null
	_bottom = null
	_skin = null
	_found = false
	_shod = false
	_was_hips = Vector3.INF
	for i in 2:
		_was_foot[i] = Vector3.INF
		_was_calf[i] = Vector3.INF
		_was_ball[i] = Vector3.INF
		_was_hem[i] = Vector3.INF
	var info := CharacterLook.body_info(look.body)
	var scene := load(CharacterLook.DIR + str(info.get("file", ""))) as PackedScene if not info.is_empty() else null
	if scene == null:
		return false
	var body := scene.instantiate() as Node3D
	body.name = "Body"
	add_child(body)
	skeleton = body.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	ground_offset = float(info.get("ground_m", 0.0))
	var worn := 0
	var deep := 0    # bits of the bottoms: a waistband tucks in under a top, so the skin goes deeper there
	for slot: String in CharacterLook.SLOTS:
		var id := str(look.parts[slot].id)
		# Not under hair or a beard: the head never bends, and tucked skin there would
		# leave a step across the forehead and cheeks where the hair ends.
		# (Groove's own clothes cover the same skin as an older part, and use its bit: "hides".)
		var p := CharacterLook.part(id)
		var bit := int(p.get("bit", p.get("hides", -1)))
		if bit >= 0 and not slot in ["hair", "beard"]:
			worn |= 1 << bit
			if slot == "bottom":
				deep |= 1 << bit
	var hair_color := CharacterLook.color_of(look, "hair", Color("3a2a1e"))
	for mi: MeshInstance3D in skeleton.find_children("*", "MeshInstance3D", true, false):
		match mi.name:
			"body":
				_dress_body(mi, worn, deep)
			"eyes":
				mi.material_override = _eye_material()
				mi.visibility_range_end = FACE_SEEN
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF      # (inside the head)
			"eyebrows":
				mi.material_override = _brow_material(hair_color)
				mi.visibility_range_end = FACE_SEEN
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			"eyelashes":
				mi.material_override = _card_material(CharacterLook.catalog().face.eyelashes, Color(0.08, 0.06, 0.05), false)
				mi.visibility_range_end = FACE_SEEN
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for slot: String in CharacterLook.SLOTS:
		var id := str(look.parts[slot].id)
		if id != "":
			_wear(slot, CharacterLook.part(id), CharacterLook.color_of(look, slot), worn)
	return true


func _process(_delta: float) -> void:
	if skeleton == null or (_top == null and _skin == null and _bottom == null) or not is_visible_in_tree():
		return
	if not _found:
		_found = true
		_pelvis = skeleton.find_bone("pelvis")
		for i in 2:
			_foot[i] = skeleton.find_bone("foot_" + SIDES[i])
			_calf[i] = skeleton.find_bone("calf_" + SIDES[i])
			_ball[i] = skeleton.find_bone("ball_" + SIDES[i])
	if _top and _pelvis >= 0:
		var hips := skeleton.get_bone_global_pose(_pelvis).origin
		if hips != _was_hips:
			_was_hips = hips
			_top.set_shader_parameter(&"hips", hips)
	for i in 2:
		if _foot[i] < 0:
			continue
		var at := skeleton.get_bone_global_pose(_foot[i]).origin
		if _skin and _calf[i] >= 0:
			var calf := skeleton.get_bone_global_pose(_calf[i]).origin
			var ball := skeleton.get_bone_global_pose(_ball[i]).origin if _ball[i] >= 0 else Vector3.INF
			if at != _was_foot[i] or calf != _was_calf[i] or ball != _was_ball[i]:
				_was_foot[i] = at
				_was_calf[i] = calf
				_was_ball[i] = ball
				_skin.set_shader_parameter(FOOT_PARAM[i], at)
				_skin.set_shader_parameter(DOWN_PARAM[i], (at - calf).normalized())
				if _ball[i] >= 0:
					_skin.set_shader_parameter(BALL_PARAM[i], ball)
			if not _shod:
				_shod = true
				_skin.set_shader_parameter(&"shod", true)
		if _bottom and at != _was_hem[i]:
			_was_hem[i] = at
			_bottom.set_shader_parameter(FOOT_PARAM[i], at)


## Lets go of the pictures no rider wears any more (each skin is some 22 MB of video memory).
## For when riders have gone: what is still worn stays, so nothing is loaded twice.
## `awaited`: pictures warmed for riders who are still on their way (skin_paths); they stay
## too, or the rider they were loaded for would load them again, on the frame they appear.
## `wait`: a warm-up nobody waits for and still loading is waited for and let go, not left
## with the loader (the end of a ride). Returns true while one is still with the loader.
static func forget_unused(awaited: PackedStringArray = PackedStringArray(), wait := false) -> bool:
	# Warmed and loaded: taken from the loader (which would hold them for good), and let go below unless awaited.
	var loading := false
	for path: String in _warming.keys():
		var busy := ResourceLoader.load_threaded_get_status(CharacterLook.DIR + path) == ResourceLoader.THREAD_LOAD_IN_PROGRESS
		if busy and (awaited.has(path) or not wait):
			loading = loading or not awaited.has(path)
			continue
		_warming.erase(path)
		_textures[path] = ResourceLoader.load_threaded_get(CharacterLook.DIR + path)
	for path: String in _textures.keys():
		if awaited.has(path):
			continue
		# Off the list: a picture nobody else holds is gone at once, and one still worn goes back on.
		# (Counting its holders here did not work: this function's own workings were among them, so
		# the count never came down to "only ours" and nothing was ever let go.)
		var weak := _take(path)
		if weak != null and weak.get_ref() != null:
			_textures[path] = weak.get_ref()
	return loading


## Takes a picture off the list and hands back a weak hold on it (null if there was no picture).
## A function of its own, so that when it has returned nothing of ours holds the picture.
static func _take(path: String) -> WeakRef:
	if _textures[path] == null:
		return null
	var weak: WeakRef = weakref(_textures[path])
	_textures.erase(path)
	return weak


## Are a look's pictures still on their way (warm)?
static func is_warming(look: Dictionary) -> bool:
	for path: String in skin_paths(look):
		if _warming.has(path) and ResourceLoader.load_threaded_get_status(CharacterLook.DIR + path) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			return true
	return false


## The pictures of a look's skin: what warm() loads ahead of time.
static func skin_paths(of_look: Dictionary) -> PackedStringArray:
	var out := PackedStringArray()
	for s: Dictionary in CharacterLook.skins(str(of_look.get("body", ""))):
		if s.id != of_look.get("skin"):
			continue
		for key: String in ["tex", "normal", "detail", "orm"]:
			var path := str(s.get(key, ""))
			if path != "":
				out.append(path)
	return out


## The body in the chosen skin, with the skin under what is worn tucked in (mh_skin.gdshader).
func _dress_body(mi: MeshInstance3D, worn: int, deep: int) -> void:
	var skin_tex := ""
	var skin_normal := ""
	var skin_detail := ""
	var skin_orm := ""
	for s: Dictionary in CharacterLook.skins(look.body):
		if s.id == look.skin:
			skin_tex = s.tex
			skin_normal = str(s.get("normal", ""))
			skin_detail = str(s.get("detail", ""))
			skin_orm = str(s.get("orm", ""))
	var m := ShaderMaterial.new()
	m.shader = SKIN_SHADER
	m.set_shader_parameter("skin_tex", _tex(skin_tex))
	m.set_shader_parameter("skin_normal", _tex(skin_normal))
	m.set_shader_parameter("pores", _tex(str(CharacterLook.catalog().face.get("pores", ""))))
	if skin_normal == "":
		m.set_shader_parameter("crease_strength", 0.0)
	if skin_detail != "":     # the skin's own painted pores, in place of the tiled ones
		m.set_shader_parameter("detail", _tex(skin_detail))
		m.set_shader_parameter("has_detail", true)
	if skin_orm != "":
		m.set_shader_parameter("orm", _tex(skin_orm))
		m.set_shader_parameter("has_orm", true)
	m.set_shader_parameter("tone", TONES.get("%s/%s" % [look.body, look.skin], Vector3.ONE))
	m.set_shader_parameter("worn", worn)
	m.set_shader_parameter("deep", deep)
	if str(look.parts.shoes.id) != "":
		_skin = m
	mi.material_override = m


func _eye_material() -> StandardMaterial3D:
	if _eye_mats.has(look.eyes):
		return _eye_mats[look.eyes]
	var m := StandardMaterial3D.new()
	_eye_mats[look.eyes] = m
	for e: Dictionary in CharacterLook.eyes():
		if e.id == look.eyes:
			m.albedo_texture = _tex(e.tex)
	# A wet, glassy eye: a sharp clear coat over the iris catches the light.
	# Faint, though: a strong one lays the sky over the iris, a glazed stare.
	m.albedo_color = Color(0.9, 0.85, 0.81)      # nor are the whites ever pure white
	m.roughness = 0.4
	m.metallic_specular = 0.25
	m.clearcoat_enabled = true
	m.clearcoat = 0.3
	m.clearcoat_roughness = 0.04
	return m


## Brows go with the hair but stay natural, also under pink or white hair.
func _brow_material(hair_color: Color) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = BROW_SHADER
	m.set_shader_parameter("brow_tex", _tex(CharacterLook.catalog().face.eyebrows))
	m.set_shader_parameter("tint", hair_color.lerp(Color(0.16, 0.1, 0.07), 0.75))
	return m


## Lashes are cards with see-through gaps.
func _card_material(tex_path: String, color: Color, grey_tex: bool) -> StandardMaterial3D:
	var key := [tex_path, color, grey_tex]
	if _card_mats.has(key):
		return _card_mats[key]
	var m := StandardMaterial3D.new()
	_card_mats[key] = m
	m.albedo_texture = _tex(tex_path)
	m.albedo_color = color if grey_tex else Color.WHITE
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	m.alpha_scissor_threshold = 0.4
	m.alpha_antialiasing_mode = BaseMaterial3D.ALPHA_ANTIALIASING_ALPHA_TO_COVERAGE
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	# Hair: a soft sheen, and light from behind glows through its edges.
	m.roughness = 0.55
	m.metallic_specular = 0.35
	m.backlight_enabled = true
	m.backlight = (color if grey_tex else Color(0.3, 0.25, 0.2)).lightened(0.15) * 0.5
	m.rim_enabled = true
	m.rim = 0.25
	m.rim_tint = 0.8
	return m


## Hair: strands with their own light and shade (mh_hair.gdshader).
func _hair_material(entry: Dictionary, color: Color) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = HAIR_SHADER
	m.set_shader_parameter("hair_tex", _tex(entry.tex))
	m.set_shader_parameter("tint", color)
	var normal := str(entry.get("normal", ""))
	if normal != "":
		m.set_shader_parameter("hair_normal", _tex(normal))
		m.set_shader_parameter("has_normal", true)
	return m


func _wear(slot: String, p: Dictionary, color: Color, worn: int) -> void:
	var entry: Dictionary = p.bodies[look.body]
	if entry.has("fuzz"):      # the clipped hair under the locks (tools/build_hair.py)
		_wear(slot, {"id": p.id, "bodies": {look.body: {"file": entry.fuzz}}}, color, worn)
	var file := str(entry.get("ride", entry.file) if seated else entry.file)
	var scene := load(CharacterLook.DIR + file) as PackedScene
	if scene == null:
		return
	var root := scene.instantiate()
	var m: Material
	if slot == "beard":
		var hairs := ShaderMaterial.new()
		hairs.shader = STUBBLE_SHADER if p.id == "beard_scruffy" else BEARD_SHADER
		hairs.set_shader_parameter("tint", color)
		m = hairs
	elif slot == "hair" and not entry.has("tex"):      # hair by hair, as a beard is
		m = ShaderMaterial.new()
		m.shader = BEARD_SHADER
		m.set_shader_parameter("tint", color)
		m.set_shader_parameter("hair", 0.00062)
		m.set_shader_parameter("gloss", 0.03)
		m.set_shader_parameter("show", 0.9)
		m.set_shader_parameter("even", 0.8 if p.bodies[look.body].has("fuzz") and p.id != "hair_fade" else 0.0)
		for s: Dictionary in CharacterLook.skins(look.body):
			if s.id == look.skin:
				m.set_shader_parameter("under", Color(str(s.get("swatch", "#cc9080"))))
	elif slot == "hair" and p.bodies[look.body].has("fuzz"):
		m = ShaderMaterial.new()
		m.shader = LOCKS_SHADER
		m.set_shader_parameter("layer_bias", LAYER_BIAS.top + 0.003)
		m.set_shader_parameter("hair_tex", _tex(entry.tex))
		m.set_shader_parameter("tint", color)
	elif slot == "hair":
		m = _hair_material(entry, color)
	elif entry.get("gear", false):
		var hard := ShaderMaterial.new()
		hard.shader = GEAR_SHADER
		hard.set_shader_parameter("gear_tex", _tex(entry.tex))
		hard.set_shader_parameter("tint", color)
		hard.set_shader_parameter("layer_bias", LAYER_BIAS.get(slot, 0.0))
		if str(entry.get("normal", "")) != "":
			hard.set_shader_parameter("gear_normal", _tex(entry.normal))
			hard.set_shader_parameter("has_normal", true)
		m = hard
	elif slot == "glasses":
		var g := StandardMaterial3D.new()
		g.albedo_texture = _tex(entry.tex)
		g.albedo_color = color
		g.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS
		g.cull_mode = BaseMaterial3D.CULL_DISABLED
		g.roughness = 0.2
		m = g
	else:
		var c := ShaderMaterial.new()      # tucks under what is worn over it (mh_cloth.gdshader)
		c.shader = CLOTH_SHADER
		c.set_shader_parameter("cloth_tex", _tex(entry.tex))
		c.set_shader_parameter("tint", color)
		c.set_shader_parameter("worn", worn)
		c.set_shader_parameter("roughness", 0.6 if slot == "shoes" else 0.85)
		c.set_shader_parameter("sheen", 0.1 if slot == "shoes" else 0.35)
		c.set_shader_parameter("layer_bias", LAYER_BIAS.get(slot, 0.0))
		c.set_shader_parameter("tuck", TUCK.get(slot, 0.02))
		if slot == "top":
			c.set_shader_parameter("hip_bias", HIP_BIAS)
			_top = c
		elif slot == "bottom":
			c.set_shader_parameter("foot_bias", FOOT_BIAS)
			_bottom = c
		var normal := str(entry.get("normal", ""))
		if normal != "":
			c.set_shader_parameter("cloth_normal", _tex(normal))
			c.set_shader_parameter("has_normal", true)
		if entry.has("weave"):
			c.set_shader_parameter("weave", _tex("textures/kit_weave_n.png"))
			c.set_shader_parameter("weave_tiles", float(entry.weave))
			c.set_shader_parameter("roughness", float(entry.get("rough", 0.8)))
			c.set_shader_parameter("sheen", 0.2)
		m = c
	for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		var skin := mi.skin
		mi.owner = null
		mi.get_parent().remove_child(mi)
		mi.name = slot
		if slot == "hair" and str(look.parts.helmet.id) != "":
			mi.mesh = _under_helmet(mi.mesh, file, str(look.parts.helmet.id))
		skeleton.add_child(mi)
		mi.skin = skin
		mi.skeleton = NodePath("..")
		mi.material_override = m
		# A beard is up to 98,000 triangles of hairs a pixel wide, and glasses a pane of
		# see-through card: neither throws a shadow worth drawing them again for.
		if slot == "beard" or slot == "glasses":
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if slot == "glasses":
			mi.visibility_range_end = GLASSES_SEEN
	root.free()


## Hair with a helmet on: what would come through it is pressed inside, easing out below
## the rim, as it does. Worked out once for each pair of hair and helmet.
func _under_helmet(mesh: Mesh, file: String, helmet: String) -> Mesh:
	var key := file + helmet
	if _pressed.has(key):
		return _pressed[key]
	var crown: Dictionary = CharacterLook.part(helmet).bodies[look.body].get("crown", {})
	if crown.is_empty():
		return mesh
	var c := Vector3(crown.c[0], crown.c[1], crown.c[2])
	var r := Vector3(crown.r[0], crown.r[1], crown.r[2]) - Vector3.ONE * 0.002
	var rim: Array = crown.rim
	var out := ArrayMesh.new()
	for s in mesh.get_surface_count():
		var arr := mesh.surface_get_arrays(s)
		var at: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		for i in at.size():
			var p := at[i]
			var d := (p - c) / r
			var far := d.length()
			if far <= 1.0:
				continue
			var y: float = rim[0][1]
			for k in rim.size() - 1:
				if p.z > rim[k][0]:
					y = lerpf(rim[k][1], rim[k + 1][1], clampf((p.z - rim[k][0]) / (rim[k + 1][0] - rim[k][0]), 0.0, 1.0))
			at[i] = c + d / far * r * lerpf(far, 1.0, smoothstep(y - 0.03, y, p.y))
		arr[Mesh.ARRAY_VERTEX] = at
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	_pressed[key] = out
	return out


static func _tex(path: String) -> Texture2D:
	if path == "":
		return null
	if not _textures.has(path):
		if _warming.erase(path):
			_textures[path] = ResourceLoader.load_threaded_get(CharacterLook.DIR + path)    # (waits, if it is not in yet)
		else:
			_textures[path] = load(CharacterLook.DIR + path)
	return _textures[path]


## A rider with this look is about to come into view: its skin's pictures (some
## 20 MB each, most of what building a rider waits for) start loading in the
## background, so the frame that builds the rider finds them there.
static func warm(look: Dictionary) -> void:
	for path: String in skin_paths(look):
		if _textures.has(path) or _warming.has(path) or not ResourceLoader.exists(CharacterLook.DIR + path):
			continue
		if ResourceLoader.load_threaded_request(CharacterLook.DIR + path) == OK:
			_warming[path] = true
