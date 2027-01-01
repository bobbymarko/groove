class_name ScenePicker
extends Control
## Where to ride: a live preview of the world, ridden just as it will be on the
## ride (the rider's look, the chosen hour), beside a sidebar that picks it, in
## tabs: a course made for the workout (realistic look), the endless scenery,
## imported routes. A course or route can be ridden in any season, and shows
## its whole map over the preview. Each change shows at once: a new choice
## builds its world behind a quick fade, a new time of day relights the one
## that is there. Back returns to the workout; Ride goes. Up and Down step
## through a tab's choices, Left and Right through the tabs; Esc goes back.

const FADE := 0.18            ## s: the world dims before the next one is built
const SETTLE := 0.45          ## s: the new world streams in under the cover before it shows
const UNVEIL := 0.5           ## s: and then comes up
const POWER := 180.0          ## W: how hard the preview rider pedals
const SIDEBAR := 540.0        ## px: the sidebar's width, room for its widest row (the tabs with Import route) on every tab
const MAP := 400.0            ## px: the whole route's map over the preview
const SEASONS: Array[String] = ["live", "spring", "summer", "autumn", "winter"]
const SEASON_NAMES := ["Live", "Spring", "Summer", "Autumn", "Winter"]
const TAB_NAMES := {"course": "Course", "scene": "Scenery", "route": "Routes"}

var sheet: WorkoutSheet       ## the workout's sheet, reopened on Back
var workout: Workout
var simulator := false
var choosing := false         ## from Home's Today: pick a place and come back, rather than ride
signal chosen
signal left                   ## gone back to Home, whether or not a place was chosen
signal import_route_requested
var _picks: Array[Dictionary] = []   ## {"scene": id}, {"route": path, "data": Route} or {"course": true, "data": Route}, in the sidebar's order; a route's or course's "season" is the one its data has
var _rows: Array[PanelContainer] = []   ## each pick's row, in the same order
var _pick := 0
var _stage: Control           ## the preview's place, left of the sidebar
var _scene: RideScene
var _cover: ColorRect         ## the dark between one world and the next
var _fit: Label               ## a route's length against the workout's
var _list: ScrollContainer
var _token := 0               ## the latest world asked for; older builds give way
var _course_l: Label          ## the course row's name, which says its season
var _tabs: Array[String] = []  ## "course", "scene", "route": the tabs there are
var _tab_lists: Array[VBoxContainer] = []
var _tab_bar: HBoxContainer
var _import: Button           ## Import route, beside the tabs on Routes
var _tab := 0
var _tab_pick := {}            ## tab -> the pick last shown in it
var _season := "live"          ## the season control's choice (saved when the ride starts)
var _season_box: Control       ## the season control and its label: for a course or a route
var _map: RouteMap            ## the whole route over the preview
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


## Pick a place for `w` and come back to `parent` (Home).
static func pick(parent: Control, w: Workout) -> ScenePicker:
	var p := ScenePicker.new()
	p.name = "ScenePicker"
	p.workout = w
	p.choosing = true
	parent.add_child(p)
	return p


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP      # nothing on Home underneath is clicked
	get_tree().call_group("menu_backdrop", "hold", self)   # one realistic world at a time (MenuBackdrop.hold)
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
	_map = RouteMap.new()
	_map.whole = true
	_map.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	_map.offset_left = 36.0
	_map.offset_right = 36.0 + MAP
	_map.offset_top = -MAP * 0.5
	_map.offset_bottom = MAP * 0.5
	_map.visible = false
	_stage.add_child(_map)
	_gather()
	_build_sidebar()
	_show(_pick)


## The choices, and which is picked: the route ridden last if it was one, else the saved scene.
func _gather() -> void:
	_season = App.ride_season if SEASONS.has(App.ride_season) else "live"
	if App.look_mode == "real" and workout != null:
		_picks.append({"course": true, "season": _season, "data": Course.make(workout, App.ftp, App.weight_kg + App.BIKE_KG, Course.season_of(_season))})
	for id: String in ScenePreset.ORDER:
		if offered(id):
			_picks.append({"scene": id})
	for path in RouteLibrary.all():
		var r := RouteLibrary.load_route(path)
		if r != null:
			if _season != "live":
				RouteLibrary.set_season(r, _season)
			_picks.append({"route": path, "season": _season, "data": r})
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
	for p in _picks:
		var t := _tab_of(p)
		if not _tabs.has(t):
			_tabs.append(t)
	if not _tabs.has("route"):
		_tabs.append("route")       # there to import one
	var names: Array = []
	for t in _tabs:
		names.append(TAB_NAMES[t])
	_tab = maxi(_tabs.find(_tab_of(_picks[_pick])), 0)
	var head := HBoxContainer.new()       # the tabs, and Import route at their right on Routes
	head.add_theme_constant_override("separation", 10)
	v.add_child(head)
	_tab_bar = HudStyle.segmented(head, names, _tab, _open_tab, 14)
	var head_gap := Control.new()
	head_gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(head_gap)
	_import = HudStyle.button(head, "Import route", 13, func() -> void:
		_leave()
		import_route_requested.emit()
		if sheet:
			sheet.import_route_requested.emit())
	_import.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_list = ScrollContainer.new()
	_list.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(_list)
	var inset := MarginContainer.new()        # keeps the rows clear of the scrollbar
	inset.add_theme_constant_override("margin_right", 12)
	inset.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_child(inset)
	var stack := VBoxContainer.new()
	inset.add_child(stack)
	for t in _tabs:
		var items := VBoxContainer.new()
		items.add_theme_constant_override("separation", 6)
		stack.add_child(items)
		_tab_lists.append(items)
	for i in _picks.size():
		var p := _picks[i]
		var items := _tab_lists[_tabs.find(_tab_of(p))]
		if p.has("course"):
			var r: Route = p.data
			_rows.append(_row(items, _course_title(), "%s %s" % [App.distance_text(r.length), App.distance_unit().to_lower()], i))
			_course_l = _rows[-1].get_child(0).get_child(0)
			continue
		var title := str(ScenePreset.get_preset(p.scene).name) if p.has("scene") else (p.data as Route).name
		var length := "%s %s" % [App.distance_text((p.data as Route).length), App.distance_unit().to_lower()] if p.has("route") else ""
		_rows.append(_row(items, title, length, i))
	_fit = HudStyle.label(_tab_lists[_tabs.find("route")], "", 12, 500, HudStyle.TEXT_DIM)
	_fit.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	for k in _tab_lists.size():
		_tab_lists[k].visible = k == _tab
	# Pinned below the list.
	_season_box = VBoxContainer.new()
	_season_box.add_theme_constant_override("separation", 14)
	v.add_child(_season_box)
	HudStyle.section_label(_season_box, "Season", 13)
	HudStyle.segmented(_season_box, SEASON_NAMES, SEASONS.find(_season), func(k: int) -> void:
		_season = SEASONS[k]
		_show(_pick), 13)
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
	var go := HudStyle.button(bar, "Choose" if choosing else "Ride", 16, choose if choosing else ride, "primary")
	go.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	go.custom_minimum_size.y = 44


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


static func _tab_of(p: Dictionary) -> String:
	return "course" if p.has("course") else ("route" if p.has("route") else "scene")


func _course_title() -> String:
	return "%s course" % ScenePreset.get_preset(Course.season_of(_season)).name


## Tab `k`: its list, and the choice last shown in it (its first the first time).
func _open_tab(k: int) -> void:
	_tab = k
	for j in _tab_lists.size():
		_tab_lists[j].visible = j == k
	var t := _tabs[k]
	var want := int(_tab_pick.get(t, -1))
	if want < 0:
		for i in _picks.size():
			if _tab_of(_picks[i]) == t:
				want = i
				break
	if want >= 0 and want != _pick:
		_show(want)
	else:
		_update_side()


## The season control and the route's fit show only where they mean something.
func _update_side() -> void:
	_import.visible = _tabs[_tab] == "route"
	var p := _picks[_pick]
	var here := _tab_of(p) == _tabs[_tab]
	_season_box.visible = here and (p.has("course") or (p.has("route") and RouteLibrary.has_scenery(str(p.route))))
	_fit.text = route_fit(workout, p.data) if p.has("route") else ""
	_fit.visible = here and p.has("route")


## Show choice `i`: mark it, dim the world that is there, let it go, build the next.
func _show(i: int) -> void:
	_pick = i
	for k in _rows.size():
		HudStyle.mark_item(_rows[k], k == i)
	var p := _picks[i]
	_tab_pick[_tab_of(p)] = i
	# A course or route in the season the control says (the same road, its scenery changed).
	if p.has("data") and p.season != _season:
		p.season = _season
		if p.has("course"):
			Course.set_season(p.data, _season)
			_course_l.text = _course_title()
		else:
			RouteLibrary.set_season(p.data, _season)
	_update_side()
	_map.visible = p.has("data")
	if _map.visible:
		_map.set_route(p.data)
		_map.at = 0.0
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
	s.gentle = true                   # the list beside it stays alive meanwhile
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
	_shown_at = -1.0                  # it comes up once it is built


## Scroll the list so the picked row shows.
func _reveal_pick() -> void:
	if is_instance_valid(_list) and _pick < _rows.size():
		_list.ensure_control_visible(_rows[_pick])


func _process(delta: float) -> void:
	if _shown_at < 0.0 and is_instance_valid(_scene) and _scene.built:
		_shown_at = 0.0
	if _map.visible and is_instance_valid(_scene) and _scene.route != null:
		_map.set_at(clampf(_scene.distance - _scene.route_start, 0.0, _scene.route.length))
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
		KEY_UP, KEY_DOWN:
			var here: Array[int] = []
			for i in _picks.size():
				if _tab_of(_picks[i]) == _tabs[_tab]:
					here.append(i)
			if not here.is_empty():
				var at := maxi(here.find(_pick), 0) if here.has(_pick) else -1
				var step := -1 if (e as InputEventKey).keycode == KEY_UP else 1
				_show(here[wrapi(at + step, 0, here.size()) if at >= 0 else 0])
		KEY_LEFT, KEY_RIGHT:
			var k := wrapi(_tab + (-1 if (e as InputEventKey).keycode == KEY_LEFT else 1), 0, _tabs.size())
			(_tab_bar.get_child(k) as Button).pressed.emit()
		_:
			return
	get_viewport().set_input_as_handled()


func back() -> void:
	_leave()
	if sheet:
		sheet.open(workout)


func choose() -> void:
	_keep_pick()
	App.route = null              # RidePlace makes it when the ride starts
	_leave()
	chosen.emit()


func ride() -> void:
	_keep_pick()
	if simulator:
		Devices.use_simulated_devices()
	App.go_to("res://ui/screens/ride_screen.tscn")


func _keep_pick() -> void:
	var p := _picks[_pick]
	App.workout = workout
	App.route = null
	App.route_free = false
	App.ride_route_path = ""
	if p.has("data"):
		App.ride_season = _season
	if p.has("course"):
		App.route = p.data
		App.ride_route_path = "course"
	elif p.has("route"):
		App.route = p.data
		App.ride_route_path = str(p.route)
	else:
		App.scene_preset = str(p.scene)
	App.save_settings()


func _leave() -> void:
	_token += 1
	left.emit()
	# Opened from a workout sheet nobody else wakes Home's world again; deferred,
	# so a listener that asks for a place itself (Home.choose_place) goes first.
	get_tree().call_group_flags(SceneTree.GROUP_CALL_DEFERRED, "menu_backdrop", "resume", self)
	queue_free()


## "~38 km at your pace", and what happens past the route's end when that is further.
static func route_fit(w: Workout, r: Route) -> String:
	var g := Geo.for_route(r)
	var loop := RouteTrail.loops(r, g)      # (an out-and-back ends where it began too, and turns back)
	var km := Course.distance_at(r, w, w.total_duration(), App.ftp, App.weight_kg + App.BIKE_KG, true, loop, not RideScene.on_true_map(r, App.look_mode))
	var text := "~%s %s at your pace" % [App.distance_text(km), App.distance_unit().to_lower()]
	if km > r.length:
		text += ", carrying on round" if loop else ", turning back at the end"
	return text
