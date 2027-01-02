extends SceneTree
## Render the Character editor's pictures (CharacterEditor) with the game
## itself: every part on each body, framed on where it is worn, plus the two
## bodies and the presets' faces, into assets/character/mh/thumbs/.
##   godot --path . -s tools/render_char_thumbs.gd
## Needs a window (not --headless): the pictures are rendered. Run it again
## after tools/build_mh_parts.py or tools/build_kit.py adds or changes a part, then let
## Godot import. Name parts (or "presets") after -- to do only those.

const OUT := "res://assets/character/mh/thumbs/"
const SIZE := 128
## Per slot: what the camera looks at (CharacterEditor.FOCUS names), and from
## how far round (radians; 0 is face on).
const SHOT := {
	"hair": ["hair", 0.55], "beard": ["face", 0.35], "glasses": ["face", 0.3], "top": ["chest", 0.35],
	"bottom": ["legs", 0.35], "shoes": ["feet", 0.7], "gloves": ["hand", 0.75], "helmet": ["hair", 0.7],
}
## Tighter framings than the editor's, to fill a small square.
const FRAMES := {
	"hair": {"bones": ["head"], "up": 0.1, "dist": 0.85, "pitch": 0.12},
	"face": {"bones": ["head"], "up": 0.06, "dist": 0.62, "pitch": 0.04},
	"chest": {"bones": ["spine_03"], "up": 0.0, "dist": 1.45, "pitch": 0.05},
	"legs": {"bones": ["calf_l", "calf_r", "thigh_l", "thigh_r"], "up": -0.05, "dist": 1.85, "pitch": 0.1},
	"feet": {"bones": ["foot_l", "foot_r"], "up": 0.0, "dist": 0.85, "pitch": 0.35},
	"hand": {"bones": ["hand_l"], "up": -0.06, "dist": 0.8, "pitch": 0.15},
	"full": {"bones": ["head", "foot_l", "foot_r"], "up": 0.02, "dist": 4.6, "pitch": 0.05},
}

var _vp: SubViewport
var _cam: Camera3D
var _stage: Node3D


func _initialize() -> void:
	create_timer(600.0).timeout.connect(func() -> void:
		push_error("render_char_thumbs timed out")
		quit(3))
	_run()


func _run() -> void:
	await process_frame
	_build_stage()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var count := 0
	for body: String in CharacterLook.bodies():
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT + body))
		var base := _plain(body)
		var only := Array(OS.get_cmdline_user_args()).filter(func(a: String) -> bool: return not a.begins_with("no-"))
		if only.is_empty():
			await _shoot(base, "full", 0.35, OUT + "body_%s.png" % body)
			count += 1
		for slot: String in CharacterLook.SLOTS:
			for p: Dictionary in CharacterLook.parts_of(slot, body):
				if not only.is_empty() and not p.id in only:
					continue
				var l := base.duplicate(true)
				l.parts[slot] = {"id": p.id, "color": str(p.color)}
				if slot in ["beard", "glasses"]:
					l.parts.hair = {"id": "hair_crop", "color": "#3a2a1e"}
				if slot == "gloves":
					l.parts.top = {"id": "top_sweater", "color": "#6a6e76"}
				await _shoot(l, SHOT[slot][0], SHOT[slot][1], OUT + "%s/%s.png" % [body, p.id])
				count += 1
	for i in CharacterEditor.PRESETS.size():
		if OS.get_cmdline_user_args().size() > 0 and not "presets" in OS.get_cmdline_user_args():
			break
		await _shoot(CharacterEditor.preset_look(i, CharacterLook.DEFAULT_BIKE), "face", 0.3, OUT + "preset_%d.png" % i)
		count += 1
	print("render_char_thumbs: %d pictures in %s" % [count, OUT])
	quit()


## A body in plain things, so the part being shown stands out.
func _plain(body: String) -> Dictionary:
	var l := CharacterLook.default_look()
	l.body = body
	l = CharacterLook.sanitize(l)
	l.parts.top.color = "#8a8e96"
	l.parts.bottom.color = "#3a3e46"
	l.parts.shoes.color = "#6a6e76"
	return l


func _build_stage() -> void:
	_vp = SubViewport.new()
	_vp.size = Vector2i(SIZE * 2, SIZE * 2)     # drawn at twice the size, then halved: smooth edges
	_vp.own_world_3d = true
	_vp.transparent_bg = true
	_vp.msaa_3d = Viewport.MSAA_8X
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(_vp)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_CLEAR_COLOR
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.62, 0.66, 0.74)
	env.environment.ambient_light_energy = 1.0
	env.environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	_vp.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-35, 30, 0)
	sun.light_energy = 1.2
	_vp.add_child(sun)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-15, -150, 0)
	fill.light_energy = 0.5
	_vp.add_child(fill)
	_cam = Camera3D.new()
	_cam.fov = 30.0
	_cam.near = 0.02
	_vp.add_child(_cam)


func _shoot(look: Dictionary, frame: String, yaw: float, path: String) -> void:
	if _stage:
		_stage.free()
	_stage = Node3D.new()
	_vp.add_child(_stage)
	var c := MhCharacter.new()
	_stage.add_child(c)
	if not c.build(look):
		push_error("could not build " + path)
		return
	c.position.y = c.ground_offset
	_stage.rotation.y = yaw
	var idle := IdlePose.new(c.skeleton)
	idle.time = 0.0
	idle.apply(0.0)
	var f: Dictionary = FRAMES[frame]
	var sum := Vector3.ZERO
	var lo := INF
	var hi := -INF
	for b: String in f.bones:
		var at := CharacterEditor.bone_at(c.skeleton, b, str(look.body))
		sum += at
		lo = minf(lo, at.y)
		hi = maxf(hi, at.y)
	var target: Vector3 = sum / float(f.bones.size()) + Vector3.UP * float(f.up)
	if frame == "full":
		target = Vector3(target.x, (lo + hi) * 0.5 + 0.05, target.z)
	var pitch := float(f.pitch)
	_cam.look_at_from_position(target + Vector3(0.0, sin(pitch), cos(pitch)) * float(f.dist), target)
	for i in 4:
		await process_frame
	await RenderingServer.frame_post_draw
	var img := _vp.get_texture().get_image()
	img.resize(SIZE, SIZE, Image.INTERPOLATE_LANCZOS)
	img.save_png(ProjectSettings.globalize_path(path))
