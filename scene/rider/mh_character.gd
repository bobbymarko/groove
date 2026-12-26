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
const HAIR_SHADER := preload("res://scene/rider/mh_hair.gdshader")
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


## Build (or rebuild) for a look. False if the parts are missing.
func build(new_look: Dictionary) -> bool:
	look = CharacterLook.sanitize(new_look)
	for c in get_children():
		remove_child(c)
		c.queue_free()
	skeleton = null
	_top = null
	_bottom = null
	_skin = null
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
		if id != "" and CharacterLook.part(id).has("bit") and not slot in ["hair", "beard"]:
			worn |= 1 << int(CharacterLook.part(id).bit)
			if slot == "bottom":
				deep |= 1 << int(CharacterLook.part(id).bit)
	var hair_color := CharacterLook.color_of(look, "hair", Color("3a2a1e"))
	for mi: MeshInstance3D in skeleton.find_children("*", "MeshInstance3D", true, false):
		match mi.name:
			"body":
				_dress_body(mi, worn, deep)
			"eyes":
				mi.material_override = _eye_material()
			"eyebrows":
				mi.material_override = _brow_material(hair_color)
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			"eyelashes":
				mi.material_override = _card_material(CharacterLook.catalog().face.eyelashes, Color(0.08, 0.06, 0.05), false)
	for slot: String in CharacterLook.SLOTS:
		var id := str(look.parts[slot].id)
		if id != "":
			_wear(slot, CharacterLook.part(id), CharacterLook.color_of(look, slot), worn)
	return true


func _process(_delta: float) -> void:
	if _top and skeleton:
		var b := skeleton.find_bone("pelvis")
		if b >= 0:
			_top.set_shader_parameter("hips", skeleton.get_bone_global_pose(b).origin)
	if _skin and skeleton:
		for side: String in ["l", "r"]:
			var foot := skeleton.find_bone("foot_" + side)
			var calf := skeleton.find_bone("calf_" + side)
			if foot >= 0 and calf >= 0:
				var at := skeleton.get_bone_global_pose(foot).origin
				_skin.set_shader_parameter("foot_" + side, at)
				_skin.set_shader_parameter("down_" + side, (at - skeleton.get_bone_global_pose(calf).origin).normalized())
				var ball := skeleton.find_bone("ball_" + side)
				if ball >= 0:
					_skin.set_shader_parameter("ball_" + side, skeleton.get_bone_global_pose(ball).origin)
				_skin.set_shader_parameter("shod", true)
	if _bottom and skeleton:
		for foot: String in ["foot_l", "foot_r"]:
			var f := skeleton.find_bone(foot)
			if f >= 0:
				_bottom.set_shader_parameter(foot, skeleton.get_bone_global_pose(f).origin)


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
	var m := StandardMaterial3D.new()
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
	var m := StandardMaterial3D.new()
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
	var scene := load(CharacterLook.DIR + str(entry.file)) as PackedScene
	if scene == null:
		return
	var root := scene.instantiate()
	var m: Material
	if slot == "beard":
		var hairs := ShaderMaterial.new()
		hairs.shader = STUBBLE_SHADER if p.id == "beard_scruffy" else BEARD_SHADER
		hairs.set_shader_parameter("tint", color)
		m = hairs
	elif slot == "hair":
		m = _hair_material(entry, color)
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
		m = c
	for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		var skin := mi.skin
		mi.owner = null
		mi.get_parent().remove_child(mi)
		mi.name = slot
		skeleton.add_child(mi)
		mi.skin = skin
		mi.skeleton = NodePath("..")
		mi.material_override = m
	root.free()


static func _tex(path: String) -> Texture2D:
	if path == "":
		return null
	if not _textures.has(path):
		_textures[path] = load(CharacterLook.DIR + path)
	return _textures[path]
