class_name ScenePicker
extends Control
## Where to ride: a live preview of the world, ridden just as it will be on the
## ride (the rider's look, the chosen hour), beside a sidebar that picks it: the
## a course made for the workout (realistic look, prototype), the endless
## scenery, then imported routes, then the time of day. Each change shows
## at once: a new choice builds its world behind a quick fade, a new time of day
## relights the one that is there. Back returns to the workout; Ride goes.
## Up and Down (or Left and Right) step through the choices; Esc goes back.

const FADE := 0.18            ## s: the world dims before the next one is built
const SETTLE := 0.45          ## s: the new world streams in under the cover before it shows
const UNVEIL := 0.5           ## s: and then comes up
const POWER := 180.0          ## W: how hard the preview rider pedals
const SIDEBAR := 460.0        ## px: the sidebar's width (Home's sheets are wider; this one only lists)

var sheet: WorkoutSheet       ## the workout's sheet, reopened on Back
var workout: Workout
var simulator := false
var _picks: Array[Dictionary] = []   ## {"scene": id}, {"route": path, "data": Route} or {"course": biome, "data": Route}, in the sidebar's order
var _rows: Array[PanelContainer] = []   ## each pick's row, in the same order
var _pick := 0
var _stage: Control           ## the preview's place, left of the sidebar
var _scene: RideScene
var _cover: ColorRect         ## the dark between one world and the next
var _fit: Label               ## a route's length against the workout's
var _list: ScrollContainer
var _token := 0               ## the latest world asked for; older builds give way
var _course_l: Label          ## the course row's name, which says its season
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
	_stage = Control.new()
	_stage.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_stage.offset_right = -SIDEBAR
	_stage.clip_contents = true
	_stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_stage)
	_cover = ColorRect.new()
	_cover.color = HudStyle.SCRIM
	_cover.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_cover.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage.add_child(_cover)
	_gather()
	_build_sidebar()
	_show(_pick)


## The choices, and which is picked: the route ridden last if it was one, else the saved scene.
func _gather() -> void:
	if App.look_mode == "real" and workout != null:
		var season := App.course_season if Course.SEASONS.has(App.course_season) else "summer"
		_picks.append({"course": season, "data": Course.make(workout, App.ftp, App.weight_kg + App.BIKE_KG, season)})
	for id: String in ScenePreset.ORDER:
		if offered(id):
			_picks.append({"scene": id})
	for path in RouteLibrary.list():
		var r := RouteLibrary.load_route(path)
		if r != null:
			_picks.append({"route": path, "data": r})
	var scene := App.scene_preset if offered(App.scene_preset) else "summer"   # what such a ride falls back to
	for i in _picks.size():
		if _picks[i].has("course") and App.ride_route_path == "course" \
				or str(_picks[i].get("route", "")) == App.ride_route_path and App.ride_route_path != "" \
				or str(_picks[i].get("scene", "")) == scene and App.ride_route_path == "":
			_pick = i


## Coasts are offered only in the realistic look, the one that draws the sea.
static func offered(id: String) -> bool:
	return ScenePreset.ORDER.has(id) and (App.look_mode == "real" or not bool(ScenePreset.get_preset(id).get("real_only", false)))


## On the right, as Home's sheets are: the choices in a list that scrolls, the
## time of day, Back and Ride pinned below it.
func _build_sidebar() -> void:
	var copy := BackBufferCopy.new()     # the glass frosts the world beside it (as SideSheet does)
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
	panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN   # anything wider grows in from the screen's edge, never off it
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	panel.add_child(v)
	HudStyle.label(v, "Where to ride", 22, 800)
	_list = ScrollContainer.new()
	_list.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(_list)
	var inset := MarginContainer.new()        # keeps the rows clear of the scrollbar
	inset.add_theme_constant_override("margin_right", 12)
	inset.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_child(inset)
	var items := VBoxContainer.new()
	items.add_theme_constant_override("separation", 6)
	inset.add_child(items)
	var routes_started := false
	var scenes_started := false
	for i in _picks.size():
		var p := _picks[i]
		if p.has("course"):
			HudStyle.section_label(items, "Made for this workout", 13)
			var r: Route = p.data
			_rows.append(_row(items, "%s course" % ScenePreset.get_preset(p.course).name,
				"%s %s" % [App.distance_text(r.length), App.distance_unit().to_lower()], i))
			_course_l = _rows[-1].get_child(0).get_child(0)
			var names: Array = []
			for id in Course.SEASONS:
				names.append(ScenePreset.get_preset(id).name)
			HudStyle.segmented(items, names, Course.SEASONS.find(p.course), _set_season.bind(i), 13)
			continue
		if not scenes_started:
			scenes_started = true
			if i > 0:
				_gap(items)
			HudStyle.section_label(items, "Endless scenery", 13)
		if p.has("route") and not routes_started:
			routes_started = true
			_routes_head(items)
		var title := str(ScenePreset.get_preset(p.scene).name) if p.has("scene") else (p.data as Route).name
		var length := "%s %s" % [App.distance_text((p.data as Route).length), App.distance_unit().to_lower()] if p.has("route") else ""
		_rows.append(_row(items, title, length, i))
	if not routes_started:
		_routes_head(items)
	HudStyle.button(items, "Import route", 13, func() -> void:
		_leave()
		sheet.import_route_requested.emit()).size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_fit = HudStyle.label(items, "", 12, 500, HudStyle.TEXT_DIM)
	_fit.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# Pinned below the list.
	HudStyle.section_label(v, "Time of day", 13)
	var times := Daylight.MODES.keys()
	HudStyle.segmented(v, Daylight.MODE_NAMES, maxi(times.find(App.time_of_day), 0), func(i: int) -> void:
		App.time_of_day = times[i]
		App.save_settings()
		if _scene:
			_scene.set_time_mode(App.time_of_day), 13)
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 10)
	v.add_child(bar)
	HudStyle.button(bar, "Back", 15, back)
	var go := HudStyle.button(bar, "Ride", 16, ride, "primary")
	go.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	go.custom_minimum_size.y = 44


func _routes_head(items: Control) -> void:
	_gap(items)
	HudStyle.section_label(items, "Imported routes", 13)


func _gap(items: Control) -> void:
	var gap := Control.new()
	gap.custom_minimum_size.y = 10
	items.add_child(gap)


## One choice: its name, and a route's length on the right.
func _row(list: Control, title: String, length: String, i: int) -> PanelContainer:
	var row := HudStyle.panel(list, HudStyle.CARD, 10, 10)
	row.mouse_filter = Control.MOUSE_FILTER_STOP
	HudStyle.hover_item(row)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(h)
	var name_l := HudStyle.label(h, title, 15, 600)
	name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if length != "":
		var len_l := HudStyle.label(h, length, 13, 500, HudStyle.TEXT_DIM)
		len_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT and i != _pick:
			_show(i))
	return row


## The course in another season: the same road, its scenery rebuilt.
func _set_season(k: int, i: int) -> void:
	var p := _picks[i]
	p.course = Course.SEASONS[k]
	Course.set_season(p.data, p.course)
	_course_l.text = "%s course" % ScenePreset.get_preset(p.course).name
	_show(i)


## Show choice `i`: mark it, dim the world that is there, let it go, build the next.
func _show(i: int) -> void:
	_pick = i
	for k in _rows.size():
		HudStyle.mark_item(_rows[k], k == i)
	var p := _picks[i]
	_fit.text = route_fit(workout, p.data) if p.has("route") else ""
	_fit.visible = p.has("route")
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
	if p.has("route") or p.has("course"):
		s.route = p.data
	else:
		s.preset_override = str(p.scene)
	s.riding = true
	s.power = POWER
	s.cadence = 88.0
	s.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	s.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage.add_child(s)
	_stage.move_child(s, 0)           # under the cover
	_scene = s
	_shown_at = 0.0


## Scroll the list so the picked row shows.
func _reveal_pick() -> void:
	if is_instance_valid(_list) and _pick < _rows.size():
		_list.ensure_control_visible(_rows[_pick])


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
		KEY_UP, KEY_LEFT:
			_show(wrapi(_pick - 1, 0, _picks.size()))
		KEY_DOWN, KEY_RIGHT:
			_show(wrapi(_pick + 1, 0, _picks.size()))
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
	if p.has("course"):
		App.route = p.data
		App.ride_route_path = "course"
		App.course_season = str(p.course)
	elif p.has("route"):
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


## "~38 km at your pace", and what happens past the route's end when that is further.
static func route_fit(w: Workout, r: Route) -> String:
	var est := WorkoutSummary.estimates(w, App.ftp)
	var avg_w := float(est.kj) * 1000.0 / maxf(w.total_duration(), 1.0)
	var km := RidePhysics.steady_speed(maxf(avg_w, 60.0), 0.0, App.weight_kg + App.BIKE_KG,
		RidePhysics.GRAVEL_CRR, RidePhysics.GRAVEL_CDA) * w.total_duration()
	var text := "~%s %s at your pace" % [App.distance_text(km), App.distance_unit().to_lower()]
	if km > r.length:
		var g := Geo.for_route(r)
		var loop := g.to_local(r.latlon_at(0.0)).distance_to(g.to_local(r.latlon_at(r.length))) < 60.0
		text += ", carrying on round" if loop else ", turning back at the end"
	return text
