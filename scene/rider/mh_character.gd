class_name MhCharacter
extends Node3D
## A realistic rider put together from MakeHuman parts (CC0) for a
## CharacterLook: the body with its skin and eyes, then hair, clothes, shoes
## and the rest, each on the body's one skeleton so they all move together.
## Skin under what is worn is tucked in (each covering part has a bit in the
## body's UV2), so it never pokes through cloth when the legs bend.

const SKIN_SHADER := preload("res://scene/rider/mh_skin.gdshader")
const CLOTH_SHADER := preload("res://scene/rider/mh_cloth.gdshader")

var skeleton: Skeleton3D
var look: Dictionary = {}
var ground_offset := 0.0    ## how far the skeleton's origin is above the soles, in metres

static var _textures: Dictionary = {}


## Build (or rebuild) for a look. False if the parts are missing.
func build(new_look: Dictionary) -> bool:
	look = CharacterLook.sanitize(new_look)
	for c in get_children():
		remove_child(c)
		c.queue_free()
	skeleton = null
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
	for slot: String in CharacterLook.SLOTS:
		var id := str(look.parts[slot].id)
		if id != "" and CharacterLook.part(id).has("bit"):
			worn |= 1 << int(CharacterLook.part(id).bit)
	var hair_color := CharacterLook.color_of(look, "hair", Color("3a2a1e"))
	for mi: MeshInstance3D in skeleton.find_children("*", "MeshInstance3D", true, false):
		match mi.name:
			"body":
				_dress_body(mi, worn)
			"eyes":
				mi.material_override = _eye_material()
			"eyebrows":
				mi.material_override = _card_material(CharacterLook.catalog().face.eyebrows, hair_color.darkened(0.2), true)
			"eyelashes":
				mi.material_override = _card_material(CharacterLook.catalog().face.eyelashes, Color(0.08, 0.06, 0.05), false)
	for slot: String in CharacterLook.SLOTS:
		var id := str(look.parts[slot].id)
		if id != "":
			_wear(slot, CharacterLook.part(id), CharacterLook.color_of(look, slot), worn)
	return true


## The body in the chosen skin, with the skin under what is worn tucked in (mh_skin.gdshader).
func _dress_body(mi: MeshInstance3D, worn: int) -> void:
	var skin_tex := ""
	for s: Dictionary in CharacterLook.skins(look.body):
		if s.id == look.skin:
			skin_tex = s.tex
	var m := ShaderMaterial.new()
	m.shader = SKIN_SHADER
	m.set_shader_parameter("skin_tex", _tex(skin_tex))
	m.set_shader_parameter("worn", worn)
	mi.material_override = m


func _eye_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	for e: Dictionary in CharacterLook.eyes():
		if e.id == look.eyes:
			m.albedo_texture = _tex(e.tex)
	m.roughness = 0.12
	return m


## Hair, brows and lashes are cards with see-through gaps.
func _card_material(tex_path: String, color: Color, grey_tex: bool) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = _tex(tex_path)
	m.albedo_color = color if grey_tex else Color.WHITE
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	m.alpha_scissor_threshold = 0.4
	m.alpha_antialiasing_mode = BaseMaterial3D.ALPHA_ANTIALIASING_ALPHA_TO_COVERAGE
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.roughness = 0.7
	return m


func _wear(slot: String, p: Dictionary, color: Color, worn: int) -> void:
	var entry: Dictionary = p.bodies[look.body]
	var scene := load(CharacterLook.DIR + str(entry.file)) as PackedScene
	if scene == null:
		return
	var root := scene.instantiate()
	var m: Material
	if slot in ["hair", "beard"]:
		m = _card_material(entry.tex, color, true)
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
