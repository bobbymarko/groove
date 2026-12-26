class_name MenuBackdrop
extends Control
## Behind the menus: a still moment in the realistic world, not a ride. One of
## a few hand-picked shots (a scene, an hour of soft light, an animal at ease
## in it) is built, the camera stands a little way off the animal, and on the
## home screen it opens dark, then pivots gently into the view while the
## picture comes up; the menus arrive as it settles (`reveal`), and a wash comes
## over the world so they stay legible. Nobody rides past, so the animal
## grazes on undisturbed (WildAnimal only takes notice of a moving rider).

signal reveal                 ## the menus may come in now

## The shots: scene, hour, animal, and how far the camera stands from it (m).
const CARDS := [
	{"preset": "summer", "hour": 7.4, "animal": "deer", "back": 12.0, "at": 300.0},
	{"preset": "autumn", "hour": 17.4, "animal": "deer", "back": 12.0, "at": 300.0},
	{"preset": "spring", "hour": 17.8, "animal": "deer", "back": 12.0, "at": 700.0},
	{"preset": "birchwood", "hour": 8.2, "animal": "fox", "back": 8.0, "at": 1100.0},
	{"preset": "winter", "hour": 15.6, "animal": "deer", "back": 12.0, "at": 1500.0},
]
## Sceneries with no animal to show, for when the rider's place is one of them.
const PLACES := {
	"desert": {"preset": "desert", "hour": 17.2, "animal": "", "back": 12.0, "at": 600.0},
	"coast": {"preset": "coast", "hour": 17.6, "animal": "", "back": 12.0, "at": 900.0},
	"dunes": {"preset": "dunes", "hour": 16.8, "animal": "", "back": 12.0, "at": 600.0},
	"tropical": {"preset": "tropical", "hour": 9.5, "animal": "", "back": 12.0, "at": 600.0},
	"canyon": {"preset": "canyon", "hour": 16.6, "animal": "", "back": 12.0, "at": 650.0, "route": "res://assets/routes/angels-landing/route.gpx"},
	"alpine": {"preset": "alpine", "hour": 15.3, "animal": "", "back": 12.0, "at": 700.0, "route": "res://assets/routes/mount-rainier/route.gpx"},
	"apocalypse": {"preset": "apocalypse", "hour": 16.0, "animal": "", "back": 12.0, "at": 600.0},
}
const WASH := 0.5
const SWAP := 0.35            ## s: to dark before another place is built
const OPEN := 1.4             ## s: the picture comes up out of the dark
const PIVOT := 6.5            ## s: the camera turns and drifts into its view
const REVEAL_AT := 2.6        ## s after the picture starts: the menus come in
const TURN := 0.42            ## rad: how far round the camera starts from its view
const TILT := 0.09            ## rad: and how much higher it starts looking
const DRIFT := 2.5            ## m: and how much further back
const OFF_CENTRE := 0.17      ## rad: the animal sits to one side of the middle, not dead centre
const NEAR := Vector2(3.4, 5.2)   ## m off the trail the animal stands
const EYE := 2.1              ## m: the camera's height, a little over the grass heads
const WAIT := 2.5             ## s: the most to wait for the world before showing whatever is there

static var force_card := -1   ## tooling: always this shot
static var force_at := -1.0   ## tooling: from here along the trail

var wash := WASH              ## how much ink lies over the world once the menus are up (set before it enters the tree)
var intro := true             ## false: no pivot, the picture just fades up (the summary)
var place := ""               ## the scenery to show; "" for any of the shots
var scene: RideScene
var _still: TextureRect       ## what hold() left
var _token := 0               ## the latest place asked for
var _ink: ColorRect
var _cover: ColorRect
var _card: Dictionary
var _eye := Vector3.ZERO      ## the camera's resting place and what it looks at
var _look := Vector3.FORWARD
var _clock := -1.0            ## s since the picture started coming up (-1: still building)
var _waited := 0.0
var _revealed := false


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_to_group("menu_backdrop")
	var bg := ColorRect.new()
	bg.color = HudStyle.SCRIM
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	_ink = ColorRect.new()                 # the wash under the menus
	_ink.color = Color(HudStyle.SCRIM, wash)
	_ink.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_ink.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ink.modulate.a = 0.0 if intro else 1.0
	add_child(_ink)
	_cover = ColorRect.new()               # the dark the picture comes up out of
	_cover.color = HudStyle.SCRIM
	_cover.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_cover.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_cover)
	# The world is built a moment later: when Home is the first screen, the
	# window is still setting up its children now, and the realistic look's
	# bakes (leaf atlas, rock detail) need to add viewports to it.
	_build_world.call_deferred()


## Another place: dark, then up out of it again as on arriving. Nothing to do
## when it is already there and live.
func show_place(id: String) -> void:
	if id == place and scene != null:
		return
	place = id
	_token += 1
	var token := _token
	if _clock < 0.0 and scene == null and _still == null:
		return                       # not built yet: _build_world will find the new place
	set_process(false)
	var t := create_tween()
	t.tween_property(_cover, "modulate:a", 1.0, SWAP)
	await t.finished
	if token != _token:
		return
	if scene:
		scene.queue_free()
		scene = null
	if _still:
		_still.queue_free()
		_still = null
	# As in ScenePicker: the old world's shared settings are free a frame after it goes.
	await get_tree().process_frame
	await get_tree().process_frame
	if token != _token or not is_inside_tree():
		return
	_clock = -1.0
	_waited = 0.0
	_build_world()
	set_process(true)


static func card_for(id: String) -> Dictionary:
	for c: Dictionary in CARDS:
		if c.preset == id:
			return c
	return PLACES.get(id, CARDS[0])


func _build_world() -> void:
	_card = CARDS[force_card] if force_card >= 0 else (card_for(place) if place != "" else CARDS[randi() % CARDS.size()])
	scene = RideScene.new()
	scene.ambient = true
	scene.look_override = "real"
	scene.preset_override = str(_card.preset)
	if _card.has("route"):
		scene.route = RouteLibrary.load_route(str(_card.route))
	scene.hour_override = float(_card.hour)
	scene.rain_override = 0.0
	scene.distance = force_at if force_at >= 0.0 else float(_card.at)   # (the animals are placed the same way every time: Wildlife.reseed)
	if _card.animal != "":
		scene.debug_animals.append(str(_card.animal))
	scene.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scene.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(scene)
	move_child(scene, 1)                   # over the dark ground, under the wash and the cover
	if scene.wildlife:
		scene.wildlife.force_lat = NEAR          # at the verge, where the grass is short: in plain view


func _process(delta: float) -> void:
	if scene == null or not scene.is_node_ready():
		return
	if _clock < 0.0:
		_waited += delta
		var animal := _animal()
		if animal == null and _card.animal != "" and _waited < WAIT:
			_aim()                         # keep the camera somewhere sensible meanwhile
			return
		_frame(animal)
		_clock = 0.0
		if not intro:
			_clock = PIVOT
	else:
		_clock += delta
	var t := clampf(_clock / PIVOT, 0.0, 1.0)
	var k := 1.0 - pow(1.0 - t, 3.0)       # quick at first (still in the dark), settling softly
	_cover.modulate.a = 1.0 - smoothstep(0.0, OPEN, _clock if intro else _clock - PIVOT + OPEN)
	if intro:
		_ink.modulate.a = smoothstep(REVEAL_AT - 0.2, REVEAL_AT + 1.0, _clock)
	if not _revealed and (_clock >= REVEAL_AT or not intro):
		_revealed = true
		reveal.emit()
	var yaw := TURN * (1.0 - k)
	var pitch := TILT * (1.0 - k)
	var dir := _look.rotated(Vector3.UP, yaw)
	dir = dir.rotated(dir.cross(Vector3.UP).normalized(), pitch)
	var back := Vector3(_look.x, 0.0, _look.z).normalized() * DRIFT * (1.0 - k)
	scene.debug_eye = _eye - back + Vector3.UP * 0.3 * (1.0 - k)
	scene.debug_target = scene.debug_eye + dir * 10.0


## Another realistic scene is about to be built (Settings → Look's preview):
## two at once fight over the realistic look's shared settings (the sun, the
## eye, the canopy shade), so the world here becomes a still of its last frame
## and lets its scene go.
func hold() -> void:
	if scene == null:
		return
	_token += 1                    # a place still on its way gives up
	set_process(true)
	var still := TextureRect.new()
	_still = still
	still.texture = ImageTexture.create_from_image(scene._viewport.get_texture().get_image())
	still.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	still.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	still.stretch_mode = TextureRect.STRETCH_SCALE
	still.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(still)
	move_child(still, scene.get_index())
	scene.queue_free()
	scene = null
	_cover.modulate.a = 0.0
	_ink.modulate.a = 1.0
	if not _revealed:
		_revealed = true
		reveal.emit()


func is_revealed() -> bool:
	return _revealed


## The animal the shot is of, once the world has placed it.
func _animal() -> Node3D:
	if scene.wildlife == null:
		return null
	for c in scene.wildlife.get_children():
		if c is WildAnimal:
			return c as Node3D
	return null


## Before the animal is there: stand where the rider would, looking along the trail.
func _aim() -> void:
	if scene.rider == null or scene.trail == null:
		return
	var eye := scene.rider.global_position + Vector3.UP * 1.48
	scene.debug_eye = eye
	scene.debug_target = eye + scene.trail.heading_at(scene.distance) * 10.0


## Stand on the trail `back` metres short of the animal, at eye height, and
## look at it with it a little to one side, the trail leading in beside it.
func _frame(animal: Node3D) -> void:
	var rider := scene.rider.global_position
	var ahead := scene.trail.heading_at(scene.distance)
	if animal == null:
		_eye = rider + Vector3.UP * 1.48
		_look = Vector3(ahead.x, -0.04, ahead.z).normalized()
		return
	var at := animal.global_position
	var along := Vector3(at.x - rider.x, 0.0, at.z - rider.z).dot(Vector3(ahead.x, 0.0, ahead.z).normalized())
	var stand := scene.trail.position_at(scene.distance + along - float(_card.back))
	var eye := Vector3(stand.x, scene.terrain.surface(stand.x, stand.z) + EYE, stand.z)
	_eye = eye
	var aim := (at + Vector3.UP * 0.5 - eye).normalized()
	# The animal sits off the middle, toward the side it stands on.
	var side := signf(Vector3(ahead.x, 0.0, ahead.z).cross(at - eye).y)
	_look = aim.rotated(Vector3.UP, -side * OFF_CENTRE)
