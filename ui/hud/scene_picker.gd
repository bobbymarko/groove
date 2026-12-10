class_name ScenePicker
extends Control
## Where to ride: the world fills the screen, ridden just as it will be on the
## ride (the rider's look, the chosen hour), and a bar along the bottom picks the
## scenery (the scenes, then imported routes) and the time of day. Each change
## shows at once: a new scenery builds its world behind a quick fade, a new time
## of day relights the one that is there. Back returns to the workout; Ride goes.
## Left and Right step through the scenery; Esc goes back.

const FADE := 0.18            ## s: the world dims before the next one is built
const SETTLE := 0.45          ## s: the new world streams in under the cover before it shows
const UNVEIL := 0.5           ## s: and then comes up
const POWER := 180.0          ## W: how hard the preview rider pedals
const SHADE := 0.85           ## the dark at the bottom edge, under the bar
const SHADE_HEIGHT := 320.0   ## px it rises

var sheet: WorkoutSheet       ## the workout's sheet, reopened on Back
var workout: Workout
var simulator := false
var _picks: Array[Dictionary] = []   ## {"scene": id} or {"route": path, "data": Route}, in the bar's order
var _pick := 0
var _scene: RideScene
var _cover: ColorRect         ## the dark between one world and the next
var _fit: Label               ## a route's length against the workout's
var _scenery: HBoxContainer   ## the scenery choices (HudStyle.segmented)
var _scroll: ScrollContainer  ## which scrolls sideways when they do not all fit
var _token := 0               ## the latest world asked for; older builds give way
var _shown_at := -1.0         ## s since the latest world was built (-1: none yet)


## The picker over `parent` (Home) for `w`; the sheet closes while it is up.
static func open(parent: Control, from: WorkoutSheet, w: Workout, sim: bool) -> ScenePicker:
	var p := ScenePicker.new()
	p.name = "ScenePicker"
	p.sheet = from
	p.workout = w
	p.simulator = sim
	parent.add_child(p)
	return p


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP      # nothing on Home underneath is clicked
	get_tree().call_group("menu_backdrop", "hold")   # one realistic world at a time (MenuBackdrop.hold)
	App.route = null          # a scene pick must not ride the last route (RideScene takes App's); Ride sets it again
	var bg := ColorRect.new()
	bg.color = HudStyle.SCRIM
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	_cover = ColorRect.new()
	_cover.color = HudStyle.SCRIM
	_cover.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_cover.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_cover)
	_gather()
	_build_bar()
	_show(_pick)


## The choices, and which is picked: the route ridden last if it was one, else the saved scene.
func _gather() -> void:
	for id: String in ScenePreset.ORDER:
		if offered(id):
			_picks.append({"scene": id})
	for path in RouteLibrary.list():
		var r := RouteLibrary.load_route(path)
		if r != null:
			_picks.append({"route": path, "data": r})
	var scene := App.scene_preset if offered(App.scene_preset) else "summer"   # what such a ride falls back to
	for i in _picks.size():
		if str(_picks[i].get("route", "")) == App.ride_route_path and App.ride_route_path != "" \
				or str(_picks[i].get("scene", "")) == scene and App.ride_route_path == "":
			_pick = i


## Coasts are offered only in the realistic look, the one that draws the sea.
static func offered(id: String) -> bool:
	return ScenePreset.ORDER.has(id) and (App.look_mode == "real" or not bool(ScenePreset.get_preset(id).get("real_only", false)))


func _build_bar() -> void:
	# A soft dark rising from the bottom edge, so the glass bar reads over snow and sand too.
	var shade := Control.new()
	shade.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	shade.offset_top = -SHADE_HEIGHT
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	shade.draw.connect(func() -> void:
		var w := shade.size.x
		var h := shade.size.y
		var clear := Color(HudStyle.SCRIM, 0.0)
		var mid := Color(HudStyle.SCRIM, SHADE * 0.7)
		var dark := Color(HudStyle.SCRIM, SHADE)
		var k := h * 0.45                  # most of the dark is reached by where the bar starts
		shade.draw_polygon(PackedVector2Array([Vector2(0, 0), Vector2(w, 0), Vector2(w, k), Vector2(0, k)]),
			PackedColorArray([clear, clear, mid, mid]))
		shade.draw_polygon(PackedVector2Array([Vector2(0, k), Vector2(w, k), Vector2(w, h), Vector2(0, h)]),
			PackedColorArray([mid, mid, dark, dark])))
	shade.resized.connect(shade.queue_redraw)
	add_child(shade)
	var copy := BackBufferCopy.new()     # the glass frosts the world with the shade on it (as SideSheet does)
	copy.copy_mode = BackBufferCopy.COPY_MODE_VIEWPORT
	add_child(copy)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	margin.grow_vertical = Control.GROW_DIRECTION_BEGIN
	for side in ["left", "right", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 24)
	add_child(margin)
	var bar := HudStyle.panel(margin, HudStyle.PANEL, HudStyle.RADIUS, 12)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	bar.add_child(v)
	# The scenery: scenes, then routes. It scrolls sideways when there are more than fit.
	var scroll := ScrollContainer.new()
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	v.add_child(scroll)
	var names: Array[String] = []
	for p in _picks:
		names.append(str(ScenePreset.get_preset(p.scene).name) if p.has("scene") else (p.data as Route).name)
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 10)
	scroll.add_child(line)
	_scenery = HudStyle.segmented(line, names, _pick, _show, 14)
	scroll.custom_minimum_size.y = 40
	_scroll = scroll
	# The time of day, a route's fit, Back and Ride.
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	v.add_child(row)
	var times := Daylight.MODES.keys()
	HudStyle.segmented(row, Daylight.MODE_NAMES, maxi(times.find(App.time_of_day), 0), func(i: int) -> void:
		App.time_of_day = times[i]
		App.save_settings()
		if _scene:
			_scene.set_time_mode(App.time_of_day), 14)
	_fit = HudStyle.label(row, "", 13, 500, HudStyle.TEXT_DIM)
	_fit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_fit.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_fit.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_fit.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	HudStyle.button(row, "Import route", 15, func() -> void:
		_leave()
		sheet.import_route_requested.emit())
	HudStyle.button(row, "Back", 15, back)
	var go := HudStyle.button(row, "Ride", 16, ride, "primary")
	go.custom_minimum_size.x = 140


## Show choice `i`: dim the world that is there, let it go, build the next.
func _show(i: int) -> void:
	_pick = i
	var p := _picks[i]
	_fit.text = route_fit(workout, p.data) if p.has("route") else ""
	_reveal_pick.call_deferred()
	_token += 1
	var token := _token
	if _scene:
		var t := create_tween()
		t.tween_property(_cover, "modulate:a", 1.0, FADE * (1.0 - _cover.modulate.a))
		await t.finished
		if token != _token:
			return
		_scene.queue_free()
		_scene = null
	# The old world's nodes go at the end of this frame; its shared settings (the
	# realistic look's sun and shade) are free a frame after that.
	await get_tree().process_frame
	await get_tree().process_frame
	if token != _token or not is_inside_tree():
		return
	var s := RideScene.new()
	s.look_override = App.look_mode
	s.time_mode = App.time_of_day
	if p.has("route"):
		s.route = p.data
	else:
		s.preset_override = str(p.scene)
	s.riding = true
	s.power = POWER
	s.cadence = 88.0
	s.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	s.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(s)
	move_child(s, 1)                  # over the dark ground, under the cover and the bar
	_scene = s
	_shown_at = 0.0


## Scroll the bar so the picked scenery shows.
func _reveal_pick() -> void:
	if is_instance_valid(_scroll) and _pick < _scenery.get_child_count():
		_scroll.ensure_control_visible(_scenery.get_child(_pick) as Control)


func _process(delta: float) -> void:
	if _shown_at < 0.0:
		return
	_shown_at += delta
	_cover.modulate.a = 1.0 - smoothstep(SETTLE, SETTLE + UNVEIL, _shown_at)


func _unhandled_key_input(e: InputEvent) -> void:
	if not (e is InputEventKey and e.pressed and not e.echo):
		return
	match (e as InputEventKey).keycode:
		KEY_ESCAPE:
			back()
		KEY_LEFT, KEY_RIGHT:
			var i := wrapi(_pick + (1 if (e as InputEventKey).keycode == KEY_RIGHT else -1), 0, _picks.size())
			(_scenery.get_child(i) as Button).pressed.emit()   # the bar shows the pick, then _show
		_:
			return
	get_viewport().set_input_as_handled()


func back() -> void:
	_leave()
	sheet.open(workout)


func ride() -> void:
	var p := _picks[_pick]
	App.workout = workout
	App.route = null
	App.route_free = false
	App.ride_route_path = ""
	if p.has("route"):
		App.route = p.data
		App.ride_route_path = str(p.route)
	else:
		App.scene_preset = str(p.scene)
	App.save_settings()
	if simulator:
		Devices.use_simulated_devices()
	App.go_to("res://ui/screens/ride_screen.tscn")


func _leave() -> void:
	_token += 1
	queue_free()


## "~38 km at your pace; the route is 101 km (it carries on round)."
static func route_fit(w: Workout, r: Route) -> String:
	var est := WorkoutSummary.estimates(w, App.ftp)
	var avg_w := float(est.kj) * 1000.0 / maxf(w.total_duration(), 1.0)
	var km := RidePhysics.steady_speed(maxf(avg_w, 60.0), 0.0, App.weight_kg + App.BIKE_KG,
		RidePhysics.GRAVEL_CRR, RidePhysics.GRAVEL_CDA) * w.total_duration()
	var unit := App.distance_unit().to_lower()
	var text := "~%s %s at your pace; the route is %s %s" % [App.distance_text(km), unit, App.distance_text(r.length), unit]
	if km > r.length:
		var g := Geo.for_route(r)
		var loop := g.to_local(r.latlon_at(0.0)).distance_to(g.to_local(r.latlon_at(r.length))) < 60.0
		text += " (it carries on round)" if loop else " (you turn back at the end)"
	return text + "."
