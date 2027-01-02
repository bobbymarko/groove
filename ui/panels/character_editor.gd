class_name CharacterEditor
extends Control
## The Character screen, full screen, as Where to ride is (ScenePicker): you,
## big and live on the left, and the choices in a sidebar on the right.
##
## You are at your campsite (Campsite), seen from low down.
##
## Two views: hanging out (standing about, IdlePose) and on the bike
## (pedalling). Drag takes the camera round you, the wheel zooms, Full body and Face
## frame you again; and the camera moves to whatever you are changing (hair,
## face and glasses to the face, shoes to the feet).
##
## The sidebar has starting looks (presets) and the categories, one open at a
## time, each with pictures of its parts (tools/render_char_thumbs.gd renders
## them into assets/character/mh/thumbs) and its colours. The dice makes up a
## look (in a category's header: only that category); undo steps back, reset
## goes back to how you were when you came in. Every pick saves at once
## (App.character). Mods' bikes are listed with the game's.

signal closed

const SIDEBAR := 470.0
const HERO_PITCH := -0.1         ## the whole of you is seen from a little below: you stand tall
const LOWEST := 0.16             ## m: the camera stays this far off the ground
const THUMBS := "res://assets/character/mh/thumbs/"
const THUMB := 92.0              ## px: one picture in a grid
const HAIR_COLORS := ["#16130f", "#33271f", "#4d3a2d", "#6d5542", "#8f775b", "#c9a67d", "#6e4334", "#8e8e8e", "#e8e4dc", "#2f6fd0", "#d23c8a"]
const BAG_COLORS := ["#404536", "#1e1f21", "#5b5f63", "#8a7556", "#6e4a30", "#2b3c55", "#a8442f", "#d08a2c"]
const BIKE_COLORS := ["#ef6a01", "#dc352d", "#feb801", "#3e8f4b", "#01b5cc", "#2f6fd0", "#7a3ab0", "#e04a8a", "#f4f5f5", "#1b1b1d"]
const CLOTH_COLORS := ["#f2f2f2", "#1a1a1e", "#6a6e76", "#d23c3c", "#f07a2a", "#f0c83a", "#3a9a4a", "#1aa6a0", "#2f6fd0", "#1e2a5a", "#7a3ab0", "#e04a8a"]
## The sidebar's categories, in order: title, the slots it holds, where the camera goes.
const CATEGORIES := [
	{"id": "body", "title": "Body", "focus": "full"},
	{"id": "hair", "title": "Hair", "slots": ["hair"], "focus": "face"},
	{"id": "helmet", "title": "Helmet", "slots": ["helmet"], "focus": "face"},
	{"id": "face", "title": "Face", "slots": ["beard", "glasses"], "focus": "face"},
	{"id": "top", "title": "Top", "slots": ["top"], "focus": "chest"},
	{"id": "bottom", "title": "Bottoms", "slots": ["bottom"], "focus": "legs"},
	{"id": "shoes", "title": "Shoes", "slots": ["shoes"], "focus": "feet"},
	{"id": "gloves", "title": "Gloves", "slots": ["gloves"], "focus": "hands"},
	{"id": "bike", "title": "Bike", "focus": "full"},
]
const FACING := 0.45               ## which way you stand at the campsite (radians from +z)
## What there is to choose for a mod's person.
const PERSON_CATEGORIES := ["body", "bike"]
## Where the camera looks for each framing: the bones it centres on, how far
## above them, how far away (m) and from how high (radians).
const FOCUS := {
	"face": {"bones": ["head"], "up": -0.035, "dist": 1.05, "pitch": -0.07, "yaw": 0.35},
	"chest": {"bones": ["spine_03", "neck_01"], "up": 0.0, "dist": 1.75, "pitch": -0.09},
	"legs": {"bones": ["thigh_l", "thigh_r", "calf_l", "calf_r"], "up": 0.0, "dist": 1.9, "pitch": 0.02},
	"feet": {"bones": ["foot_l", "foot_r"], "up": 0.0, "dist": 1.5, "pitch": 0.25, "yaw": 0.7},
	"hands": {"bones": ["hand_l", "hand_r"], "up": 0.0, "dist": 1.35, "pitch": 0.02, "yaw": 0.9},
}
## Starting looks. Each keeps the bike you have.
const PRESETS := [
	{"name": "Commuter", "body": "male", "skin": "fair", "eyes": "blue", "parts": {
		"hair": ["hair_short_c", "#33271f"], "top": ["top_polo", "#1e2a5a"], "bottom": ["bottom_jeans", "#3a5a8a"],
		"shoes": ["shoes_sneakers", "#6a6e76"], "glasses": ["glasses_round", "#1a1a1e"]}},
	{"name": "Racer", "body": "female", "skin": "tan", "eyes": "brown", "parts": {
		"hair": ["hair_ponytail", "#16130f"], "top": ["top_xc", "#c8412b"], "bottom": ["bottom_bib", "#1a1a1e"],
		"shoes": ["shoes_xc", "#e8e8e4"], "gloves": ["gloves_short", "#1a1a1e"], "glasses": ["glasses_shield", "#1a1a1e"], "helmet": ["helmet_trail", "#e8e8e4"]}},
	{"name": "Weekend", "body": "male", "skin": "brown", "eyes": "brown", "parts": {
		"hair": ["hair_afro", "#16130f"], "beard": ["beard_short", "#16130f"], "top": ["top_tshirt", "#f0c83a"],
		"bottom": ["bottom_shorts", "#1e2a5a"], "shoes": ["shoes_trainers", "#f2f2f2"]}},
	{"name": "Explorer", "body": "female", "skin": "dark", "eyes": "brown", "parts": {
		"hair": ["hair_braid", "#16130f"], "top": ["top_trail", "#4f7d6e"], "bottom": ["bottom_trail", "#5b5346"],
		"shoes": ["shoes_xc", "#3a3a40"], "helmet": ["helmet_trail", "#4f7d6e"]}},
	{"name": "Grandad", "body": "male", "skin": "older", "eyes": "grey", "parts": {
		"hair": ["hair_short_a", "#e8e4dc"], "beard": ["beard_full", "#e8e4dc"], "top": ["top_sweater", "#1e2a5a"],
		"bottom": ["bottom_cargo", "#6a6e76"], "shoes": ["shoes_smart", "#5e3c22"], "glasses": ["glasses_frames", "#1a1a1e"]}},
	{"name": "Summer", "body": "female", "skin": "light", "eyes": "green", "parts": {
		"hair": ["hair_long", "#c9a67d"], "top": ["top_tank", "#1aa6a0"], "bottom": ["bottom_shorts", "#f2f2f2"],
		"shoes": ["shoes_trainers", "#f2f2f2"]}},
]

var look: Dictionary
var _opened: Dictionary           ## the look when the editor opened: what Reset goes back to
var _undo: Array[Dictionary] = []
var _view := "stand"              ## "stand" (hanging out) or "bike"
var _category := "body"
var _focus := "full"
var _zoom := 1.0                  ## the wheel's zoom on top of the framing (smaller is nearer)
var _yaw := FACING                ## how far round you the camera has gone (drag); 0 is straight on
var _pitch_add := 0.0             ## and the camera raised or lowered (drag up and down)
var _dragging := false

var _view_port: SubViewport
var _stage: Control
var _pivot: Node3D                ## where the rider stands, turned a little from the van
var _cam_yaw := FACING
var _key: DirectionalLight3D
var _cam: Camera3D
var _camp: Campsite
var _sun: DirectionalLight3D
var _cam_target := Vector3(0.0, 0.9, 0.0)
var _cam_dist := 3.5
var _cam_pitch := 0.1
var _lens := CameraAttributesPractical.new()   ## the camp behind you a little soft, softer the closer the camera
var _snap_cam := true             ## jump there (the first frame), else glide
var _stander: Node3D             ## MhCharacter, or a mod's ModPerson
var _idle: IdlePose
var _rider: Rider
var _dirty := {"stand": true, "bike": true}
var _full := AABB(Vector3(-0.4, 0.0, -0.3), Vector3(0.8, 1.8, 0.6))   ## the whole of who is shown (and the bike)
var _sk: Skeleton3D               ## the shown rider's skeleton, once found (_skeleton); forgotten when who is shown changes
var _measure_in := 0              ## frames until _full is measured again (a new rider needs one to pose)
var _rebuild_queued := false

var _side_list: VBoxContainer
var _side_scroll: ScrollContainer
var _view_buttons: Dictionary = {}   ## "stand"/"bike" -> Button
var _frame_buttons: Dictionary = {}  ## "full"/"face" -> Button
var _undo_b: Button
var _reset_b: Button


## The editor over `parent` (Home).
static func open(parent: Control) -> CharacterEditor:
	var e := CharacterEditor.new()
	e.name = "CharacterEditor"
	parent.add_child(e)
	return e


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	get_tree().call_group("menu_backdrop", "hold", self)     # Home's world stills while this one runs
	var app := _app()
	look = CharacterLook.sanitize(app.character if app else {})
	_opened = look.duplicate(true)
	var bg := ColorRect.new()
	bg.color = HudStyle.SCRIM
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	_build_stage()
	_build_sidebar()
	_build_overlay()
	_refresh_buttons()


# --- The live view -------------------------------------------------------------

func _build_stage() -> void:
	_stage = Control.new()
	_stage.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_stage.offset_right = -SIDEBAR
	_stage.clip_contents = true
	_stage.mouse_filter = Control.MOUSE_FILTER_STOP     # drag to go round, wheel to zoom
	_stage.mouse_default_cursor_shape = Control.CURSOR_DRAG
	_stage.gui_input.connect(_stage_input)
	add_child(_stage)
	var box := SubViewportContainer.new()
	box.stretch = true
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage.add_child(box)
	_view_port = SubViewport.new()
	_view_port.own_world_3d = true
	_view_port.msaa_3d = Viewport.MSAA_4X if RealQuality.tier != "low" else Viewport.MSAA_2X
	box.add_child(_view_port)
	var world := Node3D.new()
	_view_port.add_child(world)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.5, 0.56, 0.72)
	env.environment.ambient_light_energy = 0.75
	env.environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	world.add_child(env)
	_camp = Campsite.new()
	world.add_child(_camp)
	_camp.dress(env.environment)
	var key := DirectionalLight3D.new()       # on you alone, from over the camera's left shoulder: colours read true
	key.rotation_degrees = Vector3(-34, 35, 0)
	key.light_color = Color(1.0, 0.95, 0.88)
	key.light_energy = 0.95
	key.light_cull_mask = ~Campsite.LAYER
	key.shadow_enabled = true
	world.add_child(key)
	_key = key
	_sun = DirectionalLight3D.new()           # the last of the sun, low through the trees behind
	_sun.rotation_degrees = Vector3(-24, -148, 0)
	_sun.light_color = Color(1.0, 0.72, 0.5)
	_sun.light_energy = 0.8
	_sun.shadow_enabled = true
	world.add_child(_sun)
	# One small scene seen close up: all of the shadow maps on it, and a fine filter (a coarse
	# one leaves a mesh pattern on the neck). The filter is the whole game's: put back on closing.
	for l: DirectionalLight3D in [key, _sun]:
		l.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
		l.directional_shadow_max_distance = 12.0
	RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_HIGH)
	tree_exiting.connect(func() -> void:
		RenderingServer.directional_soft_shadow_filter_set_quality(int(ProjectSettings.get_setting(
			"rendering/lights_and_shadows/directional_shadow/soft_shadow_filter_quality", RenderingServer.SHADOW_QUALITY_SOFT_LOW))))
	_pivot = Node3D.new()
	_pivot.rotation.y = FACING
	world.add_child(_pivot)
	_cam = Camera3D.new()
	_cam.fov = 30.0
	_cam.near = 0.05
	_cam.far = 140.0
	_lens.dof_blur_far_enabled = RealQuality.tier != "low"
	_lens.dof_blur_amount = 0.028
	_cam.attributes = _lens
	world.add_child(_cam)
	var cover := ColorRect.new()              # it comes up out of the dark
	cover.color = HudStyle.SCRIM
	cover.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	cover.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage.add_child(cover)
	_arrive(cover)


## You and then the camp, a piece at a time: the sidebar works meanwhile.
func _arrive(cover: ColorRect) -> void:
	await _breathe()
	await _breathe()
	if _view == "stand" and CharacterLook.person_to_build(look).is_empty():
		MhCharacter.warm(look)
		while MhCharacter.is_warming(look):
			await _breathe()
	_show_view(_view)
	_snap_cam = true
	await _breathe()
	while not _camp.built:
		await _breathe()
	await _breathe()
	var up := cover.create_tween()
	up.tween_property(cover, "modulate:a", 0.0, 0.5).set_delay(0.1)
	up.tween_callback(cover.queue_free)


func _stage_input(e: InputEvent) -> void:
	if e is InputEventMouseButton:
		var mb := e as InputEventMouseButton
		match mb.button_index:
			MOUSE_BUTTON_LEFT:
				_dragging = mb.pressed
			MOUSE_BUTTON_WHEEL_UP:
				if mb.pressed:
					zoom_by(1.0 / 1.12)
			MOUSE_BUTTON_WHEEL_DOWN:
				if mb.pressed:
					zoom_by(1.12)
	elif e is InputEventMouseMotion and _dragging:
		var mm := e as InputEventMouseMotion
		_yaw += mm.relative.x * 0.01
		_pitch_add = clampf(_pitch_add + mm.relative.y * 0.004, -0.35, 0.8)
	elif e is InputEventMagnifyGesture:
		zoom_by(1.0 / (e as InputEventMagnifyGesture).factor)
	elif e is InputEventPanGesture:
		_yaw += (e as InputEventPanGesture).delta.x * 0.05


func zoom_by(k: float) -> void:
	_zoom = clampf(_zoom * k, 0.3, 2.2)


## "stand" or "bike": who is shown, built when it is out of date.
func _show_view(v: String) -> void:
	_view = v
	if _dirty[v]:
		_build_view(v)
	if _stander:
		_stander.visible = v == "stand"
	if _rider:
		_rider.visible = v == "bike"
	_sk = null
	_measure_in = 4                  # a mod's horse lifts its rider a frame or two later
	_refresh_buttons()


func _build_view(v: String) -> void:
	_dirty[v] = false
	if v == "stand":
		if _stander:
			_stander.queue_free()
		var person := CharacterLook.person_to_build(look)
		_stander = MhCharacter.new() if person.is_empty() else ModPerson.new()
		_stander.name = "Standing"
		_pivot.add_child(_stander)
		_idle = null
		var ok: bool = _stander.build(look if person.is_empty() else person)
		if not ok and not person.is_empty():       # that model cannot stand: the rider made here does
			_stander.queue_free()
			_stander = MhCharacter.new()
			_pivot.add_child(_stander)
			ok = _stander.build(look)
		if ok:
			_stander.position.y = _stander.ground_offset
			_idle = IdlePose.new(_stander.skeleton)
			_idle.time = 1.7         # start partway into the sway, not dead centre
			_idle.apply(0.0)
	else:
		if _rider:
			_rider.queue_free()
		_rider = Rider.new()
		_rider.name = "OnTheBike"
		_rider.look = look
		_pivot.add_child(_rider)
		OtherRiders.light_bike(_rider)
		BikeTrainer.fit(_rider)
	_sk = null
	_measure_in = 4


func _process(delta: float) -> void:
	if _view == "stand" and _idle:
		_idle.apply(delta)
	elif _view == "bike" and is_instance_valid(_rider):
		_rider.animate(70.0, 4.0, delta)
	_cam_yaw = lerp_angle(_cam_yaw, _yaw, clampf(delta * 12.0, 0.0, 1.0)) if not _snap_cam else _yaw
	if _measure_in > 0:
		_measure_in -= 1
		if _measure_in == 0:
			_sk = null               # (a mod's horse may have brought its rider by now)
			_measure()
	_place_camera(delta)


## Where the camera wants to be for the framing, and it glides there.
func _place_camera(delta: float) -> void:
	var target := _full.get_center()
	var dist := _fit_distance(_full)
	# Stand low in the picture, not in its middle, when there is height to spare (a bike).
	target.y = maxf(target.y, _full.position.y + dist * tan(deg_to_rad(_cam.fov * 0.5)) * 0.74)
	var sk := _skeleton()
	if _zoom < 1.0 and sk and sk.find_bone("spine_03") >= 0:
		# Zooming in goes to the chest, not the middle of you.
		var chest := sk.global_transform * sk.get_bone_global_pose(sk.find_bone("spine_03")).origin
		if CharacterLook.person_to_build(look).is_empty():
			chest = bone_at(sk, "spine_03", str(look.body))
		target = target.lerp(chest + Vector3.UP * 0.17, smoothstep(1.0, 0.55, _zoom))
	var pitch := HERO_PITCH
	var f: Dictionary = FOCUS.get(_focus, {})
	if not f.is_empty() and sk:
		var sum := Vector3.ZERO
		var n := 0
		for b: String in f.bones:
			if sk.find_bone(b) >= 0:
				sum += bone_at(sk, b, str(look.body)) if CharacterLook.person_to_build(look).is_empty() \
					else sk.global_transform * sk.get_bone_global_pose(sk.find_bone(b)).origin
				n += 1
		if n > 0:
			target = sum / n + Vector3.UP * float(f.up)
			dist = float(f.dist)
			pitch = float(f.pitch)
	if _view == "bike" and _focus == "face":
		pitch += 0.12            # leaning over the bars: see the face, not the crown
		dist *= 1.15
	dist *= _zoom
	var round := FACING - _cam_yaw       # 0: the van behind you; PI: from the van's side
	if dist > 2.5:
		# Over the chairs and the fire from back there, and never into the van or a tree.
		var back := smoothstep(0.1, 0.9, -cos(round))
		pitch += 0.3 * back
		dist = minf(dist, lerpf(Campsite.ROOM, Campsite.ROOM_BACK, back))
	pitch = clampf(pitch + _pitch_add, -0.4, 1.1)
	pitch = maxf(pitch, asin(clampf((LOWEST - target.y) / dist, -1.0, 1.0)))
	var k := 1.0 if _snap_cam else clampf(delta * 6.0, 0.0, 1.0)
	_snap_cam = false
	_cam_target = _cam_target.lerp(target, k)
	_cam_dist = lerpf(_cam_dist, dist, k)
	_cam_pitch = lerpf(_cam_pitch, pitch, k)
	var at := _cam_target + Vector3(0.0, sin(_cam_pitch), cos(_cam_pitch)).rotated(Vector3.UP, round) * _cam_dist
	_key.rotation.y = deg_to_rad(35.0) + round
	_cam.look_at_from_position(at, _cam_target)
	_lens.dof_blur_far_distance = _cam_dist + 1.2
	_lens.dof_blur_far_transition = _cam_dist * 1.6
	_camp.share(at, _sun.global_basis.z)
	_camp.ground_rider(FACING, _view == "bike")


## How far back the whole of `box` fits in the view.
func _fit_distance(box: AABB) -> float:
	var half := tan(deg_to_rad(_cam.fov * 0.5))
	var aspect := float(_view_port.size.x) / maxf(1.0, float(_view_port.size.y))
	var wide := maxf(box.size.x, box.size.z)
	return clampf(maxf(box.size.y * 0.56 / half, wide * 0.6 / (half * aspect)) + wide * 0.5, 2.0, 10.0)


## Where a bone of `sk` is, in the world, for framing. Both bodies share one
## rig, but the woman's mesh is drawn a little smaller than her bones say (it
## sits lower), so her points come down toward the ground to match.
static func bone_at(sk: Skeleton3D, bone: String, body: String) -> Vector3:
	var p := sk.get_bone_global_pose(sk.find_bone(bone)).origin
	var h := float(CharacterLook.body_info(body).get("height_m", 1.73))
	var k := 1.0 - (1.0 - h / 1.73) * 0.6
	var g := float(CharacterLook.body_info(body).get("ground_m", 0.82))
	p = Vector3(p.x * k, (p.y + g) * k - g, p.z * k)
	return sk.global_transform * p


## The shown rider's skeleton. Asked every frame by the camera: on the bike it
## is searched for through the rider and every piece of the bike, so the one
## found is kept until who is shown changes.
func _skeleton() -> Skeleton3D:
	var who: Node3D = _stander if _view == "stand" else _rider
	if not is_instance_valid(who):
		return null
	if who is MhCharacter or who is ModPerson:
		return who.skeleton
	if is_instance_valid(_sk) and who.is_ancestor_of(_sk):
		return _sk
	_sk = null
	for n in who.find_children("*", "Node3D", true, false):   # the rider's, not that of a mod's horse
		if n is MhCharacter or n is ModPerson:
			_sk = n.skeleton
			return _sk
	var found := who.find_children("*", "Skeleton3D", true, false)
	_sk = found[0] as Skeleton3D if not found.is_empty() else null
	return _sk


## The whole of who is shown, bike (or a mod's horse) and all, in the world,
## not turned: skinned meshes report where they stand at rest, so the bones say
## where the body is.
func _measure() -> void:
	var who: Node3D = _stander if _view == "stand" else _rider
	if not is_instance_valid(who):
		return
	var unturn := Transform3D(Basis(Vector3.UP, -_pivot.rotation.y), Vector3.ZERO)
	var box := AABB()
	var first := true
	for vi: MeshInstance3D in who.find_children("*", "MeshInstance3D", true, false):
		if not vi.is_visible_in_tree() or vi.skin != null or vi.mesh == null:
			continue
		var b := unturn * vi.global_transform * vi.get_aabb()
		box = b if first else box.merge(b)
		first = false
	var bones := who.find_children("*", "Skeleton3D", true, false)   # the rider's and a mod's horse's
	for sk: Skeleton3D in bones:
		if not sk.is_visible_in_tree():
			continue
		for i in sk.get_bone_count():
			var at := unturn * (sk.global_transform * sk.get_bone_global_pose(i)).origin
			box = AABB(at, Vector3.ZERO) if first else box.expand(at)
			first = false
	if first:
		return
	box = box.grow(0.08)            # bones are inside the body: give it its flesh back
	box.size.y += 0.14              # and the head above its last bone
	if bones.size() > 1:
		box.size.y += 0.2           # high up on a mod's horse, nearer the camera
	var top := box.end.y            # from the ground up: a rig's root can lie below it
	box.position.y = 0.0
	box.size.y = maxf(top, 0.5)
	_full = box


# --- On top of the view: the two views, the framings, undo, reset, dice --------

func _build_overlay() -> void:
	var views := HBoxContainer.new()
	views.add_theme_constant_override("separation", 8)
	views.position = Vector2(24, 22)
	_stage.add_child(views)
	_view_buttons.stand = HudStyle.icon_button(views, "person", func() -> void: _show_view("stand"), 22)
	_view_buttons.stand.tooltip_text = "Hanging out"
	_view_buttons.bike = HudStyle.icon_button(views, "bike", func() -> void: _show_view("bike"), 22)
	_view_buttons.bike.tooltip_text = "On the bike"
	var tools := HBoxContainer.new()
	tools.add_theme_constant_override("separation", 8)
	tools.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	tools.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	tools.offset_right = -24
	tools.offset_top = 22
	_stage.add_child(tools)
	_undo_b = HudStyle.icon_button(tools, "undo", undo, 20)
	_undo_b.tooltip_text = "Undo (Ctrl+Z)"
	_reset_b = HudStyle.icon_button(tools, "reset", reset, 20)
	_reset_b.tooltip_text = "Back to how you were"
	var dice := HudStyle.icon_button(tools, "dice", func() -> void: randomize_look(), 20)
	dice.tooltip_text = "Surprise me"
	var frames := HBoxContainer.new()
	frames.add_theme_constant_override("separation", 8)
	frames.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	frames.grow_horizontal = Control.GROW_DIRECTION_BOTH
	frames.grow_vertical = Control.GROW_DIRECTION_BEGIN
	frames.offset_bottom = -24
	_stage.add_child(frames)
	_frame_buttons.full = HudStyle.button(frames, "Full body", 14, func() -> void: frame("full"))
	_frame_buttons.face = HudStyle.button(frames, "Face", 14, func() -> void: frame("face"))


## Frame the rider: "full", "face" or one of FOCUS's, back at the framing's own zoom.
func frame(f: String) -> void:
	if f == "face" and _view == "bike" and CharacterLook.mod_bikes.has(look.bike):
		_show_view("stand")         # a mod's horse has its own head in the way
	_focus = f
	_zoom = 1.0
	_pitch_add = 0.0
	# Face on again (a little round), the way round the framing is best seen.
	var want := float(FOCUS.get(f, {}).get("yaw", FACING))
	_yaw = want + roundf((_yaw - want) / TAU) * TAU      # the short way round
	_refresh_buttons()


func _refresh_buttons() -> void:
	for v: String in _view_buttons:
		_style(_view_buttons[v], v == _view)
	for f: String in _frame_buttons:
		_style(_frame_buttons[f], f == _focus)
	if _undo_b:
		_undo_b.disabled = _undo.is_empty()
		_reset_b.disabled = look == _opened


func _style(b: Button, on: bool) -> void:
	if b.icon:
		HudStyle.style_button(b, "primary" if on else "ghost", 5, 3)
		for st in ["icon_normal_color", "icon_hover_color", "icon_pressed_color", "icon_focus_color"]:
			b.add_theme_color_override(st, HudStyle.INK_TEXT if on else HudStyle.TEXT)
	else:
		HudStyle.style_button(b, "primary" if on else "ghost")


# --- The sidebar ---------------------------------------------------------------

func _build_sidebar() -> void:
	var copy := BackBufferCopy.new()     # the glass frosts what is beside it (as ScenePicker's)
	copy.copy_mode = BackBufferCopy.COPY_MODE_VIEWPORT
	add_child(copy)
	var panel := HudStyle.panel(self, Color(0.004, 0.09, 0.2, 0.98), 0, 22, false)
	if panel is GlassPanel:
		var g := panel as GlassPanel
		g.surface = true
		g.set_radius(0.0)
		g.set_edges(true, false, false, false)
	panel.anchor_left = 1.0
	panel.anchor_right = 1.0
	panel.anchor_top = 0.0
	panel.anchor_bottom = 1.0
	panel.offset_left = -SIDEBAR
	panel.offset_right = 0.0
	panel.offset_top = 0.0
	panel.offset_bottom = 0.0
	panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	panel.add_child(v)
	HudStyle.label(v, "Character", 22, 800)
	_side_scroll = ScrollContainer.new()
	_side_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_side_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(_side_scroll)
	var inset := MarginContainer.new()         # clear of the scrollbar
	inset.add_theme_constant_override("margin_right", 12)
	inset.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_side_scroll.add_child(inset)
	_side_list = VBoxContainer.new()
	_side_list.add_theme_constant_override("separation", 6)
	_side_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inset.add_child(_side_list)
	var done := HudStyle.button(v, "Done", 16, close, "primary")
	done.custom_minimum_size.y = 44
	_fill_sidebar()


## The presets, then every category's header, the open one with its choices.
func _fill_sidebar() -> void:
	var keep := _side_scroll.scroll_vertical
	for c in _side_list.get_children():
		_side_list.remove_child(c)
		c.queue_free()
	var presets := HFlowContainer.new()
	presets.add_theme_constant_override("h_separation", 8)
	presets.add_theme_constant_override("v_separation", 8)
	_side_list.add_child(presets)
	for i in PRESETS.size():
		var p: Dictionary = PRESETS[i]
		var b := _picture(presets, THUMBS + "preset_%d.png" % i, str(p.name), _is_preset(i), func() -> void: apply_preset(i), 56.0)
		b.tooltip_text = str(p.name)
	var lucky := HudStyle.button(_side_list, "Random character", 16, func() -> void: randomize_look(), "primary")
	lucky.icon = HudStyle.icon_texture("dice")
	lucky.add_theme_constant_override("icon_max_width", 24)
	lucky.add_theme_constant_override("h_separation", 10)
	for st in ["icon_normal_color", "icon_hover_color", "icon_pressed_color"]:
		lucky.add_theme_color_override(st, HudStyle.INK_TEXT)
	lucky.custom_minimum_size.y = 48
	lucky.tooltip_text = "A whole new look. Undo brings the old one back."
	var gap := Control.new()
	gap.custom_minimum_size.y = 6
	_side_list.add_child(gap)
	var person := not CharacterLook.person_to_build(look).is_empty()
	if person and not _category in PERSON_CATEGORIES:
		_category = "body"
	for c: Dictionary in CATEGORIES:
		if person and not c.id in PERSON_CATEGORIES:
			continue                 # a mod's person comes dressed
		_category_header(c)
		if c.id == _category:
			var body := VBoxContainer.new()
			body.add_theme_constant_override("separation", 10)
			var pad := MarginContainer.new()
			pad.add_theme_constant_override("margin_left", 4)
			pad.add_theme_constant_override("margin_top", 4)
			pad.add_theme_constant_override("margin_bottom", 12)
			pad.add_child(body)
			_side_list.add_child(pad)
			_category_body(c, body)
	_side_scroll.set_deferred("scroll_vertical", keep)


func _category_header(c: Dictionary) -> void:
	var open: bool = c.id == _category
	var row := HudStyle.panel(_side_list, HudStyle.CARD, 10, 8)
	row.mouse_filter = Control.MOUSE_FILTER_STOP
	HudStyle.hover_item(row)
	HudStyle.mark_item(row, open)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(h)
	var t := HudStyle.label(h, str(c.title), 15, 700 if open else 600)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if open and c.id != "bike":
		var d := HudStyle.icon_button(h, "dice", func() -> void: randomize_look(c.id), 18)
		d.tooltip_text = "Surprise me: just the " + str(c.title).to_lower()
	else:
		HudStyle.icon(h, "chevron-right", 14, HudStyle.TEXT_DIM).mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			open_category(str(c.id)))


## Open a category (the others close) and frame what it changes.
func open_category(id: String) -> void:
	_category = id
	for c: Dictionary in CATEGORIES:
		if c.id == id:
			frame(str(c.focus))
	if id == "bike" and _view != "bike":
		_show_view("bike")
	_fill_sidebar.call_deferred()


func _category_body(c: Dictionary, box: VBoxContainer) -> void:
	match str(c.id):
		"body":
			var person := CharacterLook.person_to_build(look)
			var bodies := HFlowContainer.new()
			bodies.add_theme_constant_override("h_separation", 8)
			box.add_child(bodies)
			for b: String in CharacterLook.bodies():
				_picture(bodies, THUMBS + "body_%s.png" % b, {"male": "Man", "female": "Woman"}.get(b, b.capitalize()),
					look.body == b and person.is_empty(), func() -> void: _edit(func() -> void:
						look.body = b
						look.person = ""), THUMB, true)
			for id: String in CharacterLook.mod_people:
				var who := _picture(bodies, id, str(CharacterLook.mod_people[id].name), look.person == id,
					func() -> void: _edit(func() -> void: look.person = id), THUMB, true)
				who.tooltip_text = "%s (from a mod)" % CharacterLook.mod_people[id].name
			if not person.is_empty():
				return
			var skins := _swatch_row(box)
			for s: Dictionary in CharacterLook.skins(look.body):
				_swatch(skins, Color.from_string(str(s.get("swatch", "#c89070")), Color.TAN), look.skin == s.id, str(s.name),
					func() -> void: _edit(func() -> void: look.skin = s.id))
		"face":
			HudStyle.section_label(box, "Eye color", 13)
			var eyes := _swatch_row(box)
			for e: Dictionary in CharacterLook.eyes():
				_swatch(eyes, Color.from_string(str(e.get("swatch", "#5a3a22")), Color.BROWN), look.eyes == e.id, str(e.name),
					func() -> void: _edit(func() -> void: look.eyes = e.id))
			for slot: String in c.slots:
				if not CharacterLook.parts_of(slot, look.body).is_empty():
					HudStyle.section_label(box, slot.capitalize(), 13)
				_slot_choices(slot, box)
		"bike":
			var row := HFlowContainer.new()
			row.add_theme_constant_override("h_separation", 8)
			row.add_theme_constant_override("v_separation", 8)
			box.add_child(row)
			for b: Dictionary in CharacterLook.bikes():
				var text := str(b.name) + ("  (mod)" if str(b.get("mod", "")) != "" else "")
				HudStyle.button(row, text, 13, func() -> void: _edit(func() -> void: look.bike = b.id),
					"primary" if look.bike == b.id else "ghost")
			for b: Dictionary in CharacterLook.BIKES:
				if b.id == look.bike and b.get("paint", false):
					var paints := _swatch_row(box)
					for hex: String in BIKE_COLORS:
						_swatch(paints, Color(hex), look.bike_color == hex, "",
							func() -> void: _edit(func() -> void: look.bike_color = hex))
				if b.id == look.bike and b.get("bags", false):
					HudStyle.section_label(box, "Bags", 13)
					var bags := _swatch_row(box)
					HudStyle.button(bags, "None", 13, func() -> void: _edit(func() -> void: look.bags = ""),
						"primary" if look.bags == "" else "ghost")
					for hex: String in BAG_COLORS:
						_swatch(bags, Color(hex), look.bags == hex, "",
							func() -> void: _edit(func() -> void: look.bags = hex))
		_:
			for slot: String in c.slots:
				_slot_choices(slot, box)


## A slot's parts as pictures (and None where it may be empty), then its colours.
func _slot_choices(slot: String, box: VBoxContainer) -> void:
	if CharacterLook.parts_of(slot, look.body).is_empty():
		return                       # nothing of the kind for this body (no beards for the woman)
	var grid := HFlowContainer.new()
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	box.add_child(grid)
	var current := str(look.parts[slot].id)
	if not slot in CharacterLook.REQUIRED:
		var none := _picture(grid, "", "None", current == "", func() -> void:
			_edit(func() -> void: look.parts[slot] = {"id": "", "color": ""}))
		none.icon = HudStyle.icon_texture("close")
		none.add_theme_constant_override("icon_max_width", 28)
		for st in ["icon_normal_color", "icon_hover_color", "icon_pressed_color"]:
			none.add_theme_color_override(st, HudStyle.TEXT_DIM)
	for p: Dictionary in CharacterLook.parts_of(slot, look.body):
		_picture(grid, THUMBS + "%s/%s.png" % [look.body, p.id], str(p.name), current == p.id, func() -> void:
			_edit(func() -> void:
				var keep := str(look.parts[slot].color)
				look.parts[slot] = {"id": p.id, "color": keep if keep != "" else str(p.color)}))
	if current == "":
		return
	var colors := _swatch_row(box)
	var palette: Array = HAIR_COLORS if slot in ["hair", "beard"] else CLOTH_COLORS
	var now := CharacterLook.color_of(look, slot)
	for hex: String in palette:
		var col := Color(hex)
		_swatch(colors, col, col.is_equal_approx(now), "", func() -> void:
			_edit(func() -> void: look.parts[slot].color = "#" + col.to_html(false)))
	var pick := ColorPickerButton.new()     # any colour at all
	pick.color = now
	pick.edit_alpha = false
	pick.custom_minimum_size = Vector2(44, 30)
	pick.tooltip_text = "Any colour"
	pick.focus_mode = Control.FOCUS_NONE
	pick.popup_closed.connect(func() -> void:
		_edit(func() -> void: look.parts[slot].color = "#" + pick.color.to_html(false)))
	colors.add_child(pick)


## A picture to pick: the thumbnail, or its name when there is none yet.
func _picture(parent: Control, path: String, title: String, picked: bool, on_pressed: Callable, px := THUMB, caption := false) -> Button:
	var b := Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(px, px + (22.0 if caption else 0.0))
	b.tooltip_text = title
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.clip_text = true
	b.expand_icon = true
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP if caption else VERTICAL_ALIGNMENT_CENTER
	if path != "" and ResourceLoader.exists(path):
		b.icon = load(path)
		if caption:
			b.text = title
	elif path != "":
		b.text = title
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b.add_theme_font_override("font", HudStyle.font(600, 12))
	b.add_theme_font_size_override("font_size", HudStyle.snap_size(12))
	b.add_theme_constant_override("icon_max_width", int(px - 8))
	for st in ["normal", "hover", "pressed"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(HudStyle.CYAN, 0.16) if picked else (Color(1, 1, 1, 0.09) if st == "hover" else Color(1, 1, 1, 0.045))
		sb.set_corner_radius_all(12)
		sb.set_border_width_all(2 if picked else 1)
		sb.border_color = HudStyle.CYAN if picked else (Color(HudStyle.CYAN, 0.5) if st == "hover" else Color(1, 1, 1, 0.08))
		sb.set_content_margin_all(4)
		b.add_theme_stylebox_override(st, sb)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	for st in ["icon_normal_color", "icon_hover_color", "icon_pressed_color"]:
		b.add_theme_color_override(st, Color.WHITE)
	b.pressed.connect(on_pressed)
	parent.add_child(b)
	return b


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
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER     # round beside a taller button too
	b.focus_mode = Control.FOCUS_NONE
	b.tooltip_text = tip
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	for st in ["normal", "hover", "pressed"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = color
		sb.set_corner_radius_all(15)
		sb.set_border_width_all(3 if picked else (2 if st == "hover" else 1))
		sb.border_color = HudStyle.CYAN if picked or st == "hover" else color.lerp(Color.WHITE, 0.3)     # (solid: a see-through rim leaves a dotted seam)
		b.add_theme_stylebox_override(st, sb)
	b.pressed.connect(on_pressed)
	parent.add_child(b)
	return b


# --- Changing the look -----------------------------------------------------------

## Make a change (a Callable that edits `look`), keeping the look before it for undo.
func _edit(change: Callable) -> void:
	var before := look.duplicate(true)
	change.call()
	_commit(before)


## `look` has changed from `before`: remember, save, rebuild.
func _commit(before: Dictionary) -> void:
	look = CharacterLook.sanitize(look)
	if look == before:
		return
	_undo.append(before)
	if _undo.size() > 60:
		_undo.pop_front()
	_apply()


## Show and save `look` as it is now.
func _apply() -> void:
	var app := _app()
	if app:
		app.character = look
		app.save_settings()
	_dirty = {"stand": true, "bike": true}
	if not _rebuild_queued:          # several picks in one frame build once
		_rebuild_queued = true
		_rebuild.call_deferred()
	_fill_sidebar.call_deferred()
	_refresh_buttons()


func _rebuild() -> void:
	_rebuild_queued = false
	_show_view(_view)


## App, looked up when it is wanted (tools that run the editor load it before the autoloads are there).
func _app() -> Node:
	return get_node_or_null("/root/App")


func undo() -> void:
	if _undo.is_empty():
		return
	look = _undo.pop_back()
	_apply()


## Back to the look you came in with (and undo brings this one back).
func reset() -> void:
	var before := look.duplicate(true)
	look = _opened.duplicate(true)
	_commit(before)


func _is_preset(i: int) -> bool:
	return _preset_here(i) == look


## Preset `i` as a whole look, on `bike`.
static func preset_look(i: int, bike: String) -> Dictionary:
	var p: Dictionary = PRESETS[i]
	var l := CharacterLook.default_look()
	l.body = p.body
	l.skin = p.skin
	l.eyes = p.eyes
	l.bike = bike
	for slot: String in CharacterLook.SLOTS:
		var want: Array = p.parts.get(slot, ["", ""])
		l.parts[slot] = {"id": want[0], "color": want[1]}
	return CharacterLook.sanitize(l)


## The same on your own bike, in its colours.
func _preset_here(i: int) -> Dictionary:
	var l := preset_look(i, look.bike)
	l.bike_color = look.bike_color
	l.bags = look.bags
	return l


func apply_preset(i: int) -> void:
	var before := look.duplicate(true)
	look = _preset_here(i)
	_commit(before)


## Make up a look: all of it (but the bike), or just one category's choices.
func randomize_look(only := "") -> void:
	var before := look.duplicate(true)
	look = random_look(look, only)
	_commit(before)


## `from` with the dice rolled on everything (`only` "") or one category.
static func random_look(from: Dictionary, only := "", rng: RandomNumberGenerator = null) -> Dictionary:
	if rng == null:
		rng = RandomNumberGenerator.new()
		rng.randomize()
	var l := from.duplicate(true)
	var all := only == ""
	if all or only == "body":
		l.person = ""
		var bodies := CharacterLook.bodies()
		l.body = bodies[rng.randi() % bodies.size()]
		var skins := CharacterLook.skins(l.body)
		l.skin = skins[rng.randi() % skins.size()].id
	if all or only == "face":
		var eyes := CharacterLook.eyes()
		l.eyes = eyes[rng.randi() % eyes.size()].id
	# How often an optional slot is worn at all, when it is rolled.
	var wear := {"beard": 0.35 if l.body == "male" else 0.0, "glasses": 0.3, "gloves": 0.3, "helmet": 0.5}
	for c: Dictionary in CATEGORIES:
		if not (all or only == c.id):
			continue
		for slot: String in c.get("slots", []):
			var parts := CharacterLook.parts_of(slot, l.body)
			if parts.is_empty():
				continue
			if wear.has(slot) and rng.randf() >= float(wear[slot]):
				l.parts[slot] = {"id": "", "color": ""}
				continue
			var p: Dictionary = parts[rng.randi() % parts.size()]
			var palette: Array = HAIR_COLORS.slice(0, 9) if slot in ["hair", "beard"] else CLOTH_COLORS
			l.parts[slot] = {"id": p.id, "color": palette[rng.randi() % palette.size()]}
	# A beard matches the hair, most of the time.
	if str(l.parts.beard.id) != "" and str(l.parts.hair.id) != "" and (all or only == "hair"):
		l.parts.beard.color = l.parts.hair.color
	return CharacterLook.sanitize(l)


# --- Keys and leaving --------------------------------------------------------------

func _unhandled_key_input(e: InputEvent) -> void:
	var k := e as InputEventKey
	if k == null or not k.pressed or k.echo:
		return
	if k.keycode == KEY_ESCAPE:
		close()
	elif k.keycode == KEY_Z and (k.ctrl_pressed or k.meta_pressed):
		undo()
	else:
		return
	get_viewport().set_input_as_handled()


func close() -> void:
	closed.emit()
	get_tree().call_group_flags(SceneTree.GROUP_CALL_DEFERRED, "menu_backdrop", "resume", self)   # Home's world was stilled for this one
	# The skins tried on here and not kept: let go once the people wearing them are gone.
	get_tree().create_timer(0.5).timeout.connect(MhCharacter.forget_unused)
	queue_free()


## The next frame with this still on screen (one that is being left waits here to be freed:
## asked of a node out of the tree, the frame comes at once and a waiting loop never ends).
func _breathe() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	await tree.process_frame
	while not is_inside_tree():
		await tree.process_frame
