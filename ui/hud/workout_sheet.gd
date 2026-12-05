class_name WorkoutSheet
extends SideSheet
## Side sheet with one workout's details: plan graph, estimates, description,
## block list and the Ride buttons.

signal import_route_requested

var workout: Workout
var _pick_scene := ""         ## the picker's choice on each tab; saved when the ride starts
var _pick_route := ""
var _go: Button
var _ride: Button
var _devices_l: Label


func _ready() -> void:
	width = 940.0
	super._ready()
	Devices.trainer_changed.connect(func(_t: Trainer) -> void: _refresh_devices())
	Devices.status.connect(func(_s: String) -> void: _refresh_devices())


func open(w: Workout) -> void:
	workout = w
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	_build_content(v)
	show_content(v)
	_refresh_devices()


func _refresh_devices() -> void:
	if _ride == null or not is_instance_valid(_ride):
		return
	if Devices.real_trainer_ready():
		_ride.text = "RIDE"
		_ride.disabled = false
		_devices_l.text = "%s connected" % Devices.trainer.display_name()
	elif Devices.remembered.has("trainer"):
		_ride.text = "WAITING FOR TRAINER…"
		_ride.disabled = true
		_devices_l.text = "Looking for your trainer"
	else:
		_ride.text = "PAIR A TRAINER TO RIDE"
		_ride.disabled = true
		_devices_l.text = "No trainer paired"


func _start(simulator: bool) -> void:
	choose_scene(simulator)


## Step two: pick the world to ride in, then go. Two tabs: generic scenes and
## imported routes. Each keeps its own choice; the open tab's is the one ridden.
func choose_scene(simulator: bool) -> void:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	header(v, "Choose where to ride", func() -> void: open(workout))
	HudStyle.label(v, workout.name, 14, 500, HudStyle.TEXT_DIM)
	var routes: Array[Dictionary] = []
	for path in RouteLibrary.list():
		var r := RouteLibrary.load_route(path)
		if r != null:
			routes.append({"path": path, "route": r})
	var paths := routes.map(func(e: Dictionary) -> String: return e.path)
	var on_routes := paths.has(App.ride_route_path)
	if on_routes:
		_pick_route = App.ride_route_path
	elif not paths.has(_pick_route):
		_pick_route = paths[0] if not paths.is_empty() else ""
	_pick_scene = App.scene_preset
	if not _scene_offered(_pick_scene):
		_pick_scene = "summer"        # what such a ride falls back to
	var tab := [1 if on_routes else 0]
	var rows := [{}, {}]
	var pages: Array[Control] = []
	HudStyle.segmented(v, ["Scenes", "Routes"], tab[0], func(k: int) -> void:
		tab[0] = k
		for n in pages.size():
			pages[n].visible = n == k
		_mark_rows(rows)
		_go.disabled = k == 1 and _pick_route == "", 14)
	# Each list scrolls on its own; the Ride button stays pinned at the bottom of the sheet.
	var scene_list := _list_page(v, pages)
	for id: String in ScenePreset.ORDER:
		if not _scene_offered(id):
			continue
		var p := ScenePreset.get_preset(id)
		var thumb := TextureRect.new()
		if ResourceLoader.exists(ScenePreset.thumbnail_path(id)):
			thumb.texture = load(ScenePreset.thumbnail_path(id))
		thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		thumb.clip_contents = true
		rows[0][id] = _pick_row(scene_list, thumb, str(p.name), str(p.description), func() -> void:
			_pick_scene = id
			_mark_rows(rows))
	# Imported routes as worlds (R42): the workout on the route's real shape, hills and scenery.
	var route_list := _list_page(v, pages)
	for e in routes:
		var r: Route = e.route
		var path: String = e.path
		var prof := RouteProfile.new()
		prof.set_route(r)
		rows[1][path] = _pick_row(route_list, prof, r.name, _route_fit(r), func() -> void:
			_pick_route = path
			_mark_rows(rows))
	if routes.is_empty():
		var none := HudStyle.label(route_list, "No routes yet. Import a GPX file to ride your workout on real roads and trails.", 14, 500, HudStyle.TEXT_DIM)
		none.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		HudStyle.button(route_list, "Import GPX route", 14, func() -> void:
			close()
			import_route_requested.emit(), "secondary").size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	for n in pages.size():
		pages[n].visible = n == tab[0]
	_mark_rows(rows)
	time_of_day_row(v)
	_go = HudStyle.button(v, "Ride", 18, func() -> void:
		App.workout = workout
		App.route = null          # a generic scene, unless the Routes tab is open
		App.route_free = false
		App.ride_route_path = ""
		if tab[0] == 0:
			App.scene_preset = _pick_scene
		else:
			App.route = RouteLibrary.load_route(_pick_route)
			if App.route != null:
				App.ride_route_path = _pick_route
		App.save_settings()
		if simulator:
			Devices.use_simulated_devices()
		App.go_to("res://ui/screens/ride_screen.tscn"))
	_go.custom_minimum_size.y = 44
	HudStyle.style_button(_go, "primary")
	_go.disabled = tab[0] == 1 and _pick_route == ""
	replace_content(v)
	# Open with the current choices in view, once the lists have their sizes.
	await get_tree().process_frame
	await get_tree().process_frame
	for k in 2:
		var row: Control = rows[k].get(_pick_scene if k == 0 else _pick_route)
		if is_instance_valid(pages[k]) and row != null and is_instance_valid(row):
			(pages[k] as ScrollContainer).scroll_vertical = int(maxf(row.position.y - 60.0, 0.0))


## Coasts are offered only in the realistic look, the one that draws the sea.
func _scene_offered(id: String) -> bool:
	return ScenePreset.ORDER.has(id) and (App.look_mode == "real" or not bool(ScenePreset.get_preset(id).get("real_only", false)))


func _list_page(v: Control, pages: Array[Control]) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(scroll)
	pages.append(scroll)
	var inset := MarginContainer.new()        # keeps the rows clear of the scrollbar
	inset.add_theme_constant_override("margin_right", 14)
	inset.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(inset)
	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 8)
	inset.add_child(list)
	return list


## One choice in a list: its picture on the left, its name and a line about it beside.
func _pick_row(list: Control, picture: Control, title: String, about: String, on_pick: Callable) -> PanelContainer:
	var row := HudStyle.panel(list, HudStyle.CARD, 10, 10)
	row.mouse_filter = Control.MOUSE_FILTER_STOP
	row.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 18)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(h)
	picture.custom_minimum_size = Vector2(176, 100)
	picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(picture)
	var text := VBoxContainer.new()
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text.alignment = BoxContainer.ALIGNMENT_CENTER
	text.add_theme_constant_override("separation", 4)
	text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(text)
	var name_l := HudStyle.label(text, title, 15, 700, HudStyle.CYAN)
	name_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var d := HudStyle.label(text, about, 12, 500, HudStyle.TEXT_DIM)
	d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	d.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			on_pick.call())
	row.mouse_entered.connect(func() -> void: row.modulate = Color(1.15, 1.15, 1.2))
	row.mouse_exited.connect(func() -> void: row.modulate = Color.WHITE)
	return row


func _mark_rows(rows: Array) -> void:
	for k in 2:
		for key: String in rows[k]:
			(rows[k][key] as PanelContainer).add_theme_stylebox_override("panel", HudStyle.flat(HudStyle.CARD, HudStyle.RADIUS, 10, 8,
				HudStyle.CYAN if key == (_pick_scene if k == 0 else _pick_route) else HudStyle.BORDER))


## "~38 km at your pace; the route is 101 km (it carries on round)."
func _route_fit(r: Route) -> String:
	var est := WorkoutSummary.estimates(workout, App.ftp)
	var avg_w := float(est.kj) * 1000.0 / maxf(workout.total_duration(), 1.0)
	var km := RidePhysics.steady_speed(maxf(avg_w, 60.0), 0.0, App.weight_kg + App.BIKE_KG,
		RidePhysics.GRAVEL_CRR, RidePhysics.GRAVEL_CDA) * workout.total_duration()
	var unit := App.distance_unit().to_lower()
	var text := "~%s %s at your pace; the route is %s %s" % [App.distance_text(km), unit, App.distance_text(r.length), unit]
	if km > r.length:
		var g := Geo.for_route(r)
		var loop := g.to_local(r.latlon_at(0.0)).distance_to(g.to_local(r.latlon_at(r.length))) < 60.0
		text += " (it carries on round)" if loop else " (you turn back at the end)"
	return text + "."


func _build_content(v: VBoxContainer) -> void:
	var w := workout
	var ftp := App.ftp
	header(v, w.name)

	var graph := WorkoutGraph.new()
	graph.custom_minimum_size.y = 130
	graph.show_marker = false
	graph.set_workout(w)
	v.add_child(graph)

	var est := WorkoutSummary.estimates(w, ftp)
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 28)
	grid.add_theme_constant_override("v_separation", 0)
	v.add_child(grid)
	_stat(grid, WorkoutSummary.duration(w.total_duration()), "duration")
	_stat(grid, "%d" % int(round(est.kj)), "kJ at %d W FTP" % ftp)
	_stat(grid, "%d" % int(round(est.tss)), "TSS")
	_stat(grid, "%.2f" % float(est.intensity_factor), "intensity")
	var kcal := RideMetrics.kcal_from_kj(float(est.kj))
	_stat(grid, "%d" % int(round(kcal)), "kcal")
	_stat(grid, "%.1f" % RideMetrics.pizza_slices(kcal), "slices of pizza")

	var gap := Control.new()
	gap.custom_minimum_size.y = 10   # breathing room between the stats and the columns below
	v.add_child(gap)
	# Two columns: the coach's description (two thirds) beside the block list (one third).
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(scroll)
	var body := HBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 20)
	scroll.add_child(body)
	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 2.0
	left.add_theme_constant_override("separation", 8)
	body.add_child(left)
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.size_flags_stretch_ratio = 1.0
	right.add_theme_constant_override("separation", 8)
	body.add_child(right)
	if w.description != "":
		_coach_note(left, w.description)
	if w.author != "":
		HudStyle.label(left, "by %s" % w.author, 13, 500, HudStyle.TEXT_DIM)
	# The block rows stand on their own: no title, no container.
	right.add_theme_constant_override("separation", 4)
	for r in WorkoutSummary.rows(w, ftp):
		HudStyle.block_row(right, r, 24, 16, Color(0.20, 0.23, 0.31, 0.9))

	_devices_l = HudStyle.label(v, "", 13, 500, HudStyle.TEXT_DIM)
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 10)
	v.add_child(bar)
	_ride = HudStyle.button(bar, "Ride", 18, _start.bind(false), "primary")
	_ride.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ride.clip_text = true
	_ride.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_ride.custom_minimum_size.y = 44
	HudStyle.button(bar, "Simulator", 15, _start.bind(true), "secondary")


## The workout description, presented as the coach's briefing: avatar on the
## left, speech bubble on the right.
func _coach_note(parent: Control, text: String) -> void:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	parent.add_child(h)
	var face := TextureRect.new()
	face.texture = load(CoachDialog.PORTRAIT_PATH)
	face.custom_minimum_size = Vector2(56, 56)
	face.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	face.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	face.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	h.add_child(face)
	var bubble := HudStyle.panel(h, HudStyle.CARD, 10, 14)
	bubble.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var desc := HudStyle.label(bubble, text, 26, 500)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART


func _stat(parent: Control, value: String, unit: String) -> void:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 6)
	parent.add_child(h)
	var val := HudStyle.label(h, value, 22, 900)
	var u := HudStyle.label(h, unit, 13, 700, HudStyle.TEXT_DIM)
	HudStyle.share_baseline(h, val, u)
