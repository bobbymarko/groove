class_name CharacterPanel
extends VBoxContainer
## The Character screen, in the home screen's side sheet: you on your bike,
## turning slowly, above the choices: body, skin, eyes, then each part (hair,
## beard, top, bottom, shoes, gloves, glasses) with its colour, then the bike.
## Mods' bikes are listed with the game's (CharacterLook.register_mod_bike).
## Every pick saves at once (App.character) and the preview rebuilds.

const HAIR_COLORS := ["#16130f", "#3a2a1e", "#5e3c22", "#8a5a2a", "#b07a3e", "#d8b06a", "#a2482a", "#8e8e8e", "#e8e4dc", "#2f6fd0", "#d23c8a"]
const CLOTH_COLORS := ["#f2f2f2", "#1a1a1e", "#6a6e76", "#d23c3c", "#f07a2a", "#f0c83a", "#3a9a4a", "#1aa6a0", "#2f6fd0", "#1e2a5a", "#7a3ab0", "#e04a8a"]
const SLOT_TITLES := {"hair": "Hair", "beard": "Beard", "top": "Top", "bottom": "Bottoms", "shoes": "Shoes",
	"gloves": "Gloves", "glasses": "Glasses"}

var look: Dictionary
var _view: SubViewport
var _stage: Node3D
var _rider: Rider
var _turn := 0.0
var _choices: VBoxContainer
var _rebuild_queued := false
var _cam: Camera3D
var _frame_in := 0          ## frames until the camera fits the new rider (it needs a frame to build)


func _ready() -> void:
	add_theme_constant_override("separation", 12)
	look = CharacterLook.sanitize(App.character)
	_build_preview()
	var fade := EdgeFade.new()
	fade.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(fade)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	fade.add_child(scroll)
	_choices = VBoxContainer.new()
	_choices.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_choices.add_theme_constant_override("separation", 12)
	scroll.add_child(_choices)
	_build_choices()


func _process(delta: float) -> void:
	if _rider == null or not is_instance_valid(_rider):
		return
	_turn += delta * 0.35
	_rider.rotation.y = _turn
	_rider.animate(70.0, 4.0, delta)
	if _frame_in > 0:
		_frame_in -= 1
		if _frame_in == 0:
			_fit_camera()


## The preview: its own little world with a light, a floor and the rider.
func _build_preview() -> void:
	var box := SubViewportContainer.new()
	box.stretch = true
	box.custom_minimum_size = Vector2(0, 340)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(box)
	_view = SubViewport.new()
	_view.own_world_3d = true
	_view.transparent_bg = true
	_view.msaa_3d = Viewport.MSAA_4X
	box.add_child(_view)
	_stage = Node3D.new()
	_view.add_child(_stage)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_CLEAR_COLOR
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.62, 0.66, 0.74)
	env.environment.ambient_light_energy = 0.9
	env.environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	_stage.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-38, 35, 0)
	sun.light_energy = 1.15
	sun.shadow_enabled = true
	_stage.add_child(sun)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-15, -150, 0)
	fill.light_energy = 0.35
	_stage.add_child(fill)
	var floor_disc := MeshInstance3D.new()
	var disc := CylinderMesh.new()
	disc.top_radius = 1.35
	disc.bottom_radius = 1.35
	disc.height = 0.02
	floor_disc.mesh = disc
	floor_disc.position.y = -0.01
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color(1, 1, 1, 0.12)
	fm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	floor_disc.material_override = fm
	_stage.add_child(floor_disc)
	_cam = Camera3D.new()
	_cam.fov = 30.0
	_stage.add_child(_cam)
	_cam.look_at_from_position(Vector3(0.0, 1.3, 3.5), Vector3(0.0, 0.88, 0.0))
	_rebuild_rider()


func _rebuild_rider() -> void:
	_rebuild_queued = false
	if _rider and is_instance_valid(_rider):
		_rider.queue_free()
	_rider = Rider.new()
	_rider.look = look
	_rider.fat_bike = look.bike == "fat"
	_rider.rotation.y = _turn
	_stage.add_child(_rider)
	_frame_in = 2


## Frame whatever is being ridden: a bike, or a mod's horse twice the size.
func _fit_camera() -> void:
	var box := AABB()
	var first := true
	# Skinned meshes report where they stand at rest, not posed: their bones say where they are.
	for vi: MeshInstance3D in _rider.find_children("*", "MeshInstance3D", true, false):
		if not vi.is_visible_in_tree() or vi.skin != null:
			continue
		var b := vi.global_transform * vi.get_aabb()
		box = b if first else box.merge(b)
		first = false
	for sk: Skeleton3D in _rider.find_children("*", "Skeleton3D", true, false):
		if not sk.is_visible_in_tree():
			continue
		for i in sk.get_bone_count():
			var at := (sk.global_transform * sk.get_bone_global_pose(i)).origin
			box = AABB(at, Vector3.ZERO) if first else box.expand(at)
			first = false
	if first:
		return
	box = box.grow(0.12)            # bones are inside the body: give it its flesh back
	box.size.y += 0.2               # and the head above its last bone
	var half := tan(deg_to_rad(_cam.fov * 0.5))
	var aspect := float(_view.size.x) / maxf(1.0, float(_view.size.y))
	var wide := maxf(box.size.x, box.size.z)
	var dist := clampf(maxf(box.size.y * 0.62 / half, wide * 0.6 / (half * aspect)), 2.5, 9.0)
	var center := box.get_center()
	var tw := create_tween().set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	var to := Transform3D.IDENTITY.looking_at(Vector3(0.0, -0.16, -1.0), Vector3.UP)
	to.origin = center + Vector3(0.0, dist * 0.16, dist)
	tw.tween_property(_cam, "global_transform", to, 0.35)


func _changed(rebuild_choices := false) -> void:
	look = CharacterLook.sanitize(look)
	App.character = look
	App.save_settings()
	if not _rebuild_queued:      # several picks in one frame build once
		_rebuild_queued = true
		_rebuild_rider.call_deferred()
	if rebuild_choices:
		_build_choices.call_deferred()


func _build_choices() -> void:
	for c in _choices.get_children():
		_choices.remove_child(c)
		c.queue_free()
	var body := HudStyle.section(_choices, "Body")
	var bodies: Array = CharacterLook.bodies()
	var names := {"male": "Man", "female": "Woman"}
	var labels: Array = []
	for b: String in bodies:
		labels.append(names.get(b, b.capitalize()))
	HudStyle.segmented(body, labels, bodies.find(look.body), func(i: int) -> void:
		look.body = bodies[i]
		_changed(true))
	var skin := HudStyle.section(_choices, "Skin")
	var skin_row := _swatch_row(skin)
	for s: Dictionary in CharacterLook.skins(look.body):
		_swatch(skin_row, Color.from_string(str(s.get("swatch", "#c89070")), Color.TAN), look.skin == s.id, s.name,
			func() -> void:
				look.skin = s.id
				_changed(true))
	var eye := HudStyle.section(_choices, "Eyes")
	var eye_row := _swatch_row(eye)
	for e: Dictionary in CharacterLook.eyes():
		_swatch(eye_row, Color.from_string(str(e.get("swatch", "#5a3a22")), Color.BROWN), look.eyes == e.id, e.name,
			func() -> void:
				look.eyes = e.id
				_changed(true))
	for slot: String in CharacterLook.SLOTS:
		_slot_section(slot)
	var bike := HudStyle.section(_choices, "Bike")
	var bike_row := HFlowContainer.new()
	bike_row.add_theme_constant_override("h_separation", 8)
	bike_row.add_theme_constant_override("v_separation", 8)
	bike.add_child(bike_row)
	for b: Dictionary in CharacterLook.bikes():
		var text := str(b.name) + ("  (mod)" if str(b.get("mod", "")) != "" else "")
		_pill(bike_row, text, look.bike == b.id, func() -> void:
			look.bike = b.id
			_changed(true))
	var room := Control.new()          # the last row can scroll clear of the fade
	room.custom_minimum_size.y = 90
	_choices.add_child(room)


func _slot_section(slot: String) -> void:
	var sec := HudStyle.section(_choices, SLOT_TITLES.get(slot, slot.capitalize()))
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", 8)
	row.add_theme_constant_override("v_separation", 8)
	sec.add_child(row)
	var current := str(look.parts[slot].id)
	if not slot in CharacterLook.REQUIRED:
		_pill(row, "None", current == "", func() -> void:
			look.parts[slot] = {"id": "", "color": ""}
			_changed(true))
	for p: Dictionary in CharacterLook.parts_of(slot, look.body):
		_pill(row, str(p.name), current == p.id, func() -> void:
			var keep := str(look.parts[slot].color)
			look.parts[slot] = {"id": p.id, "color": keep if keep != "" else str(p.color)}
			_changed(true))
	if current == "":
		return
	var colors_row := _swatch_row(sec)
	var palette: Array = HAIR_COLORS if slot in ["hair", "beard"] else CLOTH_COLORS
	var now := CharacterLook.color_of(look, slot)
	for hex: String in palette:
		var c := Color(hex)
		_swatch(colors_row, c, c.is_equal_approx(now), hex, func() -> void:
			look.parts[slot].color = "#" + c.to_html(false)
			_changed(true))
	var pick := ColorPickerButton.new()     # any colour at all
	pick.color = now
	pick.edit_alpha = false
	pick.custom_minimum_size = Vector2(44, 30)
	pick.tooltip_text = "Any colour"
	pick.focus_mode = Control.FOCUS_NONE
	pick.popup_closed.connect(func() -> void:
		look.parts[slot].color = "#" + pick.color.to_html(false)
		_changed(true))
	colors_row.add_child(pick)


func _swatch_row(parent: Control) -> HFlowContainer:
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", 8)
	row.add_theme_constant_override("v_separation", 8)
	parent.add_child(row)
	return row


## A round colour button; the picked one has a cyan ring.
func _swatch(parent: Control, color: Color, picked: bool, tip: String, on_pressed: Callable) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(30, 30)
	b.focus_mode = Control.FOCUS_NONE
	b.tooltip_text = tip
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	for st in ["normal", "hover", "pressed"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = color
		sb.set_corner_radius_all(15)
		sb.set_border_width_all(3 if picked else (2 if st == "hover" else 1))
		sb.border_color = HudStyle.CYAN if picked or st == "hover" else Color(1, 1, 1, 0.35)
		b.add_theme_stylebox_override(st, sb)
	b.pressed.connect(on_pressed)
	parent.add_child(b)
	return b


func _pill(parent: Control, text: String, picked: bool, on_pressed: Callable) -> Button:
	return HudStyle.button(parent, text, 13, on_pressed, "primary" if picked else "ghost")
