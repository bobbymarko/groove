extends Node3D
## Dev tool: every wild animal (R44), one at a time, doing whatever you pick.
##   tools/animals.sh [fox]
## Drag to look round, scroll to zoom. Space pauses, right steps a frame,
## up and down change the animal, 1-9 what it does. It moves by the game's own
## code (WildAnimal, WildFlock), over level ground.

const ANIMALS := [["Fox", "fox"], ["Deer", "deer"], ["Rabbit", "rabbit"], ["Raccoon", "raccoon"],
	["Songbird", "songbird"], ["Crow", "crow"], ["Hawk", "hawk"], ["Goose", "geese"], ["Duck", "duck"]]
const DOES := {
	"fox": ["Stand", "Alert", "Sniff", "Walk", "Trot", "Run", "Pounce"],
	"deer": ["Stand", "Alert", "Graze", "Walk", "Run"],
	"rabbit": ["Stand", "Alert", "Graze", "Hop", "Run"],
	"raccoon": ["Stand", "Alert", "Forage", "Walk", "Run"],
	"songbird": ["Feed", "Fly"], "crow": ["Feed", "Fly"], "hawk": ["Soar"], "geese": ["Fly"], "duck": ["Swim", "Fly"],
}
const SPEEDS := [0.1, 0.25, 0.5, 1.0]
const FRAME := 1.0 / 60.0

var which := 0
var doing := "Stand"
var paused := false
var speed_i := 3
var _animal: WildAnimal
var _flock: WildFlock
var _ground: TerrainStreamer
var _cam := Camera3D.new()
var _turn := 0.6                 ## the camera round the animal, up, and how far (in its own sizes)
var _up := 0.18
var _far := 5.0
var _at := Vector3.ZERO
var _names: VBoxContainer
var _bar: VBoxContainer
var _pause: Button
var _acts: Array[Button] = []
var _rates: Array[Button] = []


func _ready() -> void:
	_ground = Flat.new(Trail.new())
	_light()
	add_child(_cam)
	_cam.fov = 32.0
	_cam.near = 0.02
	_controls()
	for a in OS.get_cmdline_user_args():
		for i in ANIMALS.size():
			if a.to_lower() == str(ANIMALS[i][0]).to_lower():
				which = i
	show_animal(which)


func show_animal(i: int) -> void:
	which = posmod(i, ANIMALS.size())
	var does: Array = DOES[ANIMALS[which][1]]
	if not does.has(doing):
		doing = does[0]
	_build()
	_lists()


func do(what: String) -> void:
	doing = what
	if _animal != null:
		_ask()                       # on from whatever it was doing
	elif what == "Fly" and _flock.kind != "v" and _flock._birds[0].mode != "fly":
		_flock._take_off(_flock._birds[0], _flock.centre() - Vector3(1.0, 0.0, 0.0))
	else:
		_build()                     # (birds in the game never land)
	_mark()


## The animal afresh, already doing it (its feet in step from the first frame).
func _build() -> void:
	for n in [_animal, _flock]:
		if n != null:
			n.queue_free()
	_animal = null
	_flock = null
	var id := str(ANIMALS[which][1])
	if WildSpecies.SPECIES[id].kind == "quad":
		_animal = WildAnimal.new()
		add_child(_animal)
		_animal.setup(id, "", "summer", _ground, Vector3.ZERO, PI * 0.5, Vector3.RIGHT, 1.0, 3)
		_ask()
		_animal.speed = _animal._want_speed
		for k in 90:
			_step(FRAME)
	else:
		_flock = WildFlock.new()
		add_child(_flock)
		_flock.setup(id, _ground, Vector3.UP * (12.0 if id == "geese" else 0.0), 1, Vector3.RIGHT, 4, 0.0)
		if doing == "Fly" and id != "geese":
			_flock._take_off(_flock._birds[0], Vector3(-1.0, 0.0, 0.0))
	_at = _middle()


## What WildAnimal is told for each button (as its own behaviour would set it).
func _ask() -> void:
	var a := _animal
	var mv: Dictionary = WildAnimal.MOVES[a.species]
	a.state = WildAnimal.State.IDLE
	a._action = "look"
	a._want_speed = 0.0
	a._want_yaw = a.yaw
	match doing:
		"Alert":
			a.state = WildAnimal.State.ALERT
		"Graze":
			a._action = "graze"
		"Sniff":
			a._action = "sniff"
		"Forage":
			a._action = "forage"
			a._want_speed = float(mv.walk) * 0.5
			a.gait = "walk"
		"Walk", "Hop":
			a._want_speed = float(mv.walk)
			a.gait = "hop" if doing == "Hop" else "walk"
		"Trot":
			a.state = WildAnimal.State.MOVE_OFF
			a._want_speed = float(mv.away)
			a.gait = str(mv.away_gait)
		"Run":
			a.state = WildAnimal.State.FLEE
			a._want_speed = float(mv.flee)
			a.gait = str(mv.flee_gait)
		"Pounce":
			a._action = "pounce"
			a._timer = 2.2


func _step(delta: float) -> void:
	if _animal != null:
		var a := _animal
		if doing == "Pounce" and a.speed < 0.05:      # (once it has pulled up)
			a._timer -= delta
			if a._timer < -0.8 or a._timer > 2.2:      # again, after a moment's rest
				a._timer = 2.2
			if a._timer >= 0.0:
				a._idle(delta)
			else:
				a._crouch = 0.0
				a._leap = 0.0
		a._move(delta)
		a._animate(delta, a.position + Vector3(0.0, 0.0, 30.0), 100.0)
		a._pose()
	elif _flock != null:
		for b in _flock._birds:
			if b.has("life"):
				b.life = 100.0
		_flock.step(delta, _flock.centre(), false)


func _process(delta: float) -> void:
	if not paused:
		_step(minf(delta, 0.05) * float(SPEEDS[speed_i]))
	_look()


func _size() -> float:
	if _animal != null:
		var sh := _animal._sh
		return maxf(float(sh.hip), (float(sh.len) + float(sh.neck[0]) + float(sh.head[0])) * 0.42)
	return float(WildFlock.SHAPES[_flock.species].span) * 0.5


func _middle() -> Vector3:
	if _animal != null:
		return _animal.position + Vector3.UP * _size() * 0.6
	return _flock.centre() + Vector3.UP * _size() * 0.25


func _look() -> void:
	var to := _middle()
	_at = Vector3(to.x, lerpf(_at.y, to.y, 0.3) if _animal != null else to.y, to.z)
	var s := _size() * _far
	var from := _at + Vector3(sin(_turn) * cos(_up), sin(_up), cos(_turn) * cos(_up)) * s
	from.y = maxf(from.y, 0.04)
	_cam.look_at_from_position(from, _at)


func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventMouseMotion and e.button_mask & MOUSE_BUTTON_MASK_LEFT:
		_turn -= e.relative.x * 0.008
		_up = clampf(_up + e.relative.y * 0.006, -0.25, 1.5)
	elif e is InputEventMouseButton and e.pressed and e.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		_zoom(0.93 if e.button_index == MOUSE_BUTTON_WHEEL_UP else 1.07)
	elif e is InputEventPanGesture:
		_zoom(1.0 + e.delta.y * 0.03)
	elif e is InputEventMagnifyGesture:
		_zoom(1.0 / e.factor)
	elif e is InputEventKey and e.pressed:
		match e.keycode:
			KEY_SPACE:
				_set_paused(not paused)
			KEY_RIGHT:
				_frame(1)
			KEY_UP:
				show_animal(which - 1)
			KEY_DOWN:
				show_animal(which + 1)
			_:
				var n: int = e.keycode - KEY_1
				var does: Array = DOES[ANIMALS[which][1]]
				if n >= 0 and n < does.size():
					do(does[n])


func _zoom(by: float) -> void:
	_far = clampf(_far * by, 1.6, 16.0)


func _set_paused(on: bool) -> void:
	paused = on
	_pause.text = "Play" if paused else "Pause"


func _frame(n: int) -> void:
	_set_paused(true)
	for i in n:
		_step(FRAME)


# --- the room -----------------------------------------------------------------

func _light() -> void:
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.2, 0.25, 0.3)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.6, 0.65, 0.7)
	env.environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.environment.fog_enabled = true          # the ground's far edge melts into the sky
	env.environment.fog_light_color = Color(0.2, 0.25, 0.3)
	env.environment.fog_density = 0.02
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-0.8, 0.6, 0.0)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 30.0
	add_child(sun)
	var plane := PlaneMesh.new()
	plane.size = Vector2(4000, 4000)
	var sh := Shader.new()
	sh.code = """shader_type spatial;
varying vec3 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
float lines(vec2 p, float every, float wide) {
	vec2 w = fwidth(p) + wide;
	vec2 d = abs(fract(p / every - 0.5) - 0.5) * every;
	vec2 l = (1.0 - smoothstep(w * 0.5, w, d)) * min(vec2(1.0), wide * 3.0 / w);
	return max(l.x, l.y);
}
void fragment() {
	vec3 c = vec3(0.075, 0.1, 0.055);
	c = mix(c, vec3(0.12, 0.15, 0.09), lines(wp.xz, 0.5, 0.004) * 0.7);
	c = mix(c, vec3(0.18, 0.21, 0.14), lines(wp.xz, 5.0, 0.012));
	ALBEDO = c; ROUGHNESS = 0.95; SPECULAR = 0.1;
}"""
	var m := ShaderMaterial.new()
	m.shader = sh
	plane.material = m
	var floor_ := MeshInstance3D.new()
	floor_.mesh = plane
	add_child(floor_)


func _controls() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var all := MarginContainer.new()
	all.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	all.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side in ["left", "right", "top", "bottom"]:
		all.add_theme_constant_override("margin_" + side, 24)
	layer.add_child(all)
	_names = VBoxContainer.new()
	_names.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_names.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_names.add_theme_constant_override("separation", 6)
	all.add_child(_names)
	_bar = VBoxContainer.new()
	_bar.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_bar.size_flags_vertical = Control.SIZE_SHRINK_END
	_bar.add_theme_constant_override("separation", 12)
	all.add_child(_bar)


func _lists() -> void:
	for box in [_names, _bar]:
		for c in box.get_children():
			box.remove_child(c)
			c.queue_free()
	_acts.clear()
	_rates.clear()
	for i in ANIMALS.size():
		var b := HudStyle.button(_names, ANIMALS[i][0], 14, show_animal.bind(i), "primary" if i == which else "ghost")
		b.focus_mode = Control.FOCUS_NONE
	var acts := HBoxContainer.new()
	acts.alignment = BoxContainer.ALIGNMENT_CENTER
	_bar.add_child(acts)
	for d in DOES[ANIMALS[which][1]]:
		var b := HudStyle.button(acts, d, 14, do.bind(d))
		b.focus_mode = Control.FOCUS_NONE
		_acts.append(b)
	var time := HBoxContainer.new()
	time.alignment = BoxContainer.ALIGNMENT_CENTER
	_bar.add_child(time)
	_pause = HudStyle.button(time, "Play" if paused else "Pause", 14, func() -> void: _set_paused(not paused))
	_pause.focus_mode = Control.FOCUS_NONE
	HudStyle.button(time, "Next frame", 14, _frame.bind(1)).focus_mode = Control.FOCUS_NONE
	for i in SPEEDS.size():
		var b := HudStyle.button(time, "%s×" % str(SPEEDS[i]).trim_suffix(".0"), 14, func() -> void:
			speed_i = i
			_set_paused(false)
			_mark())
		b.focus_mode = Control.FOCUS_NONE
		_rates.append(b)
	_mark()


## Lights what is picked (the buttons stay put, so a click is never lost to a rebuild).
func _mark() -> void:
	for b in _acts:
		HudStyle.style_button(b, "primary" if b.text == doing else "ghost")
	for i in _rates.size():
		HudStyle.style_button(_rates[i], "primary" if i == speed_i else "ghost")


## Level ground everywhere.
class Flat extends TerrainStreamer:
	func surface(_x: float, _z: float, _t: Trail = trail) -> float:
		return 0.0

	func cover_at(_x: float, _z: float) -> Dictionary:
		return {}
