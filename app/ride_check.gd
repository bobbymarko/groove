extends Node
## `Groove --headless -- ridecheck`: presses Where to ride's and the ride's new
## controls in the exported game, as a rider would: every tab and season, the
## arrow keys, Ride on a course made for the workout (simulated trainer), then
## Start, Skip (the rider jumps along the course), H and End. A script error
## that only prints in the editor closes an exported game (0.0.13), so a crash
## shows as no answer. Dry run: nothing is recorded or saved. Prints
## "[ridecheck] ok: …" and quits 0, or "[ridecheck] failed: …" and quits 1.
## release.sh runs it on the Mac build.

const WORKOUT := "res://workouts/threshold_3x10.zwo"


func _ready() -> void:
	_run.call_deferred()


func _fail(m: String) -> void:
	print("[ridecheck] failed: " + m)
	get_tree().quit(1)


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


## `ridecheck showcase`: a free ride on each route that comes with Groove, on the
## ground and scenery packed in the app.
func _showcase() -> void:
	for path in Showcase.list():
		var r := RouteLibrary.load_route(path)
		if r == null:
			_fail("%s did not load: %s" % [path, RouteLibrary.last_error])
			return
		App.route = r
		App.route_free = true
		App.workout = r.free_ride_workout()
		Devices.use_simulated_devices()
		get_tree().change_scene_to_file("res://ui/screens/ride_screen.tscn")
		await _frames(120)
		var rs := get_tree().current_scene
		var scene: RideScene = rs._scene
		var land := scene.terrain as MapTerrain
		if land == null or land.dem.sheets.is_empty():
			_fail("%s has no ground of its own" % r.name)
			return
		var start := _button(rs, "Start")
		if start:
			start.pressed.emit()
		var before := scene.distance
		await get_tree().create_timer(8.0).timeout
		if scene.distance < before + 5.0:
			_fail("%s: the rider did not move" % r.name)
			return
		var ridden := scene.distance - before
		# Pause: the bike rolls to a stop, and the readout says so.
		var pause := _button(rs, "Pause")
		if pause == null:
			_fail("%s: no Pause button" % r.name)
			return
		pause.pressed.emit()
		var until := Time.get_ticks_msec() + 15000
		while scene.physics.speed > 0.0 and Time.get_ticks_msec() < until:
			await get_tree().process_frame
		await _frames(2)
		if scene.physics.speed > 0.0 or rs._speed_l.text != App.speed_text(0.0):
			_fail("%s: paused, but still at %.1f m/s, showing %s" % [r.name, scene.physics.speed, rs._speed_l.text])
			return
		print("[ridecheck] ok: %s, %.0f m ridden, %d tiles of ground, stopped when paused" % [r.name, ridden, land._tiles.size()])
	get_tree().quit(0)


func _key(code: Key) -> void:
	var e := InputEventKey.new()
	e.keycode = code
	e.pressed = true
	get_viewport().push_input(e)
	await get_tree().process_frame
	e = e.duplicate()
	e.pressed = false
	get_viewport().push_input(e)
	await get_tree().process_frame


static func _button(under: Node, text: String) -> Button:
	for b in under.find_children("*", "Button", true, false):
		if (b as Button).text == text and (b as Button).is_visible_in_tree():
			return b
	return null


func _run() -> void:
	App.dry_run = true             # nothing recorded, uploaded or saved (App.save_settings)
	App.look_mode = "real"
	App.ride_view = "first"
	App.ride_route_path = "course"
	get_tree().change_scene_to_file("res://ui/screens/home_screen.tscn")
	await _frames(30)
	var home := get_tree().current_scene
	var sheet: WorkoutSheet = home.find_child("WorkoutSheet", true, false) if home else null
	if sheet == null:
		_fail("Home has no workout sheet")
		return
	for a in OS.get_cmdline_user_args():
		if a.begins_with("group="):
			await _group(home, a.trim_prefix("group="))
			return
	if OS.get_cmdline_user_args().has("showcase"):
		await _showcase()
		return
	if not await _tabs(home):
		return
	sheet.choose_scene(true, WorkoutLoader.load_file(WORKOUT, App.ftp))
	await _frames(30)
	var picker: ScenePicker = home.find_child("ScenePicker", true, false)
	if picker == null:
		_fail("Where to ride did not open")
		return
	# Every tab, then every season on the course.
	var tabs := picker._tab_bar.get_children()
	for b in tabs:
		(b as Button).pressed.emit()
		await _frames(20)
	(tabs[0] as Button).pressed.emit()
	await _frames(20)
	if not picker._picks[picker._pick].has("course"):
		_fail("the Course tab did not pick the course")
		return
	var seasons := picker._season_box.find_children("*", "Button", true, false)
	if seasons.size() != ScenePicker.SEASONS.size():
		_fail("the Season control has %d buttons" % seasons.size())
		return
	for b in seasons:
		(b as Button).pressed.emit()
		await _frames(20)
	for code: Key in [KEY_DOWN, KEY_UP, KEY_RIGHT, KEY_LEFT, KEY_RIGHT, KEY_DOWN, KEY_LEFT, KEY_LEFT]:
		await _key(code)
		await _frames(10)
	(tabs[0] as Button).pressed.emit()
	await _frames(30)
	var ride := _button(picker, "Ride")
	if ride == null:
		_fail("no Ride button")
		return
	ride.pressed.emit()
	await _frames(90)
	var rs := get_tree().current_scene
	if rs == null or rs.scene_file_path != "res://ui/screens/ride_screen.tscn":
		_fail("Ride did not open the ride")
		return
	if rs._map == null:
		_fail("the ride has no route map")
		return
	var start := _button(rs, "Start")
	if start:
		start.pressed.emit()
	await _frames(60)
	var before: float = rs._scene.distance
	var skip := _button(rs, "Skip")
	if skip == null:
		_fail("no Skip button")
		return
	skip.pressed.emit()
	await _frames(30)
	var jumped: float = rs._scene.distance - before
	if jumped < 500.0:
		_fail("Skip moved the rider %.0f m along the course" % jumped)
		return
	await _key(KEY_H)
	await _key(KEY_H)
	for id: String in App.RIDE_VIEWS.slice(1) + ["first"]:
		await _key(KEY_V)
		await _frames(20)
		if rs._scene.view != id or rs._scene.rider.visible != (id != "first"):
			_fail("V did not change to the %s view" % id)
			return
	await _frames(10)
	var end := _button(rs, "End")
	if end:
		end.pressed.emit()
	await _frames(60)
	print("[ridecheck] ok: %d tabs, %d seasons, Skip jumped %.0f m, %s after End" % [tabs.size(), seasons.size(), jumped, get_tree().current_scene.name])
	get_tree().quit(0)


## Every tab of Home and what opens from it: a workout, the filter, the rider's
## menu, a place picked for Today, a past ride when there is one.
func _tabs(home: Node) -> bool:
	for id: String in home.TABS:
		(home._tab_buttons[id] as Button).pressed.emit()
		await get_tree().create_timer(1.0).timeout
		if home._tab != id:
			_fail("the %s tab did not open" % id)
			return false
		var cards := home.find_children("*", "HomeCard", true, false)
		if id == "Library" and cards.size() < 8:
			_fail("the Library shows %d cards" % cards.size())
			return false
		if id != "Together" and not cards.is_empty():
			(cards[0] as HomeCard).pressed.emit()
			await _frames(20)
			home._sheet.close()
			home._side.close()
			await _frames(20)
		if id == "Library":
			home._content._open_filter()
			await _frames(5)
			await _click_menu(home, "Under 30 min")
			await _click_menu(home, "")
			home._content._open_filter()
			await _frames(5)
			await _click_menu(home, "Any length")
	(home._tab_buttons["Today"] as Button).pressed.emit()
	await _frames(10)
	home._open_you()
	await _click_menu(home, "Settings")
	await _frames(20)
	if not home._side.is_open():
		_fail("the rider's menu did not open Settings")
		return false
	home._side.close()
	if not await _character(home):
		return false
	home._content._who.pressed.emit()
	await _click_menu(home, "Solo")
	home._content._place.pressed.emit()
	await _frames(60)
	var choose := _button(home, "Choose")
	if choose == null:
		_fail("Today's place did not open")
		return false
	choose.pressed.emit()
	await _frames(60)
	if home.get_node_or_null("ScenePicker") != null:
		_fail("Choose did not come back to Today")
		return false
	return true


## The Character screen: every category, look and both views, then Done.
func _character(home: Node) -> bool:
	home._open_you()
	await _click_menu(home, "Character")
	await _frames(20)
	var ed := home.get_node_or_null("CharacterEditor") as CharacterEditor
	if ed == null:
		_fail("the rider's menu did not open Character")
		return false
	var before: Dictionary = App.character.duplicate(true)
	for i in CharacterEditor.PRESETS.size():
		ed.apply_preset(i)
		await _frames(5)
	for v: String in ed._view_buttons:
		(ed._view_buttons[v] as Button).pressed.emit()
		await _frames(20)
	ed.undo()
	await _frames(5)
	ed.close()
	App.character = before
	await _frames(20)
	if home.get_node_or_null("CharacterEditor") != null:
		_fail("the Character screen did not close")
		return false
	return true


## Pick a menu's row by its words ("" just closes any menu there is).
func _click_menu(home: Node, text: String) -> void:
	await _frames(5)
	for m in home.find_children("*", "GlassMenu", true, false):
		if text != "":
			for it: Dictionary in (m as GlassMenu)._items:
				if it.get("text", "") == text:
					(m as GlassMenu).id_pressed.emit(it.id)
		if is_instance_valid(m) and not m.is_queued_for_deletion():
			m.queue_free()
	await _frames(5)


## Until joining has worked or not (a refusal takes the server a second).
func _settled() -> void:
	for i in 150:
		await get_tree().create_timer(0.1).timeout
		if Group.state != Group.State.CONNECTING:
			await _frames(5)
			return


## "group=<server>" (and "password=<it>"): add it on Together through the real
## controls, join, ride from Today, see the others, leave (R52).
func _group(home: Node, server: String) -> void:
	App.group_servers = []
	App.rider_name = ""
	(home._tab_buttons["Together"] as Button).pressed.emit()
	await _frames(30)
	var add := _button(home, "Add server")
	if add == null:
		_fail("no Add server button")
		return
	add.pressed.emit()
	await _frames(30)
	var field := home.find_child("RiderName", true, false) as LineEdit   # a first group ride asks for it
	if field == null:
		_fail("did not ask for a name")
		return
	field.text = "Check"
	_button(home, "Next").pressed.emit()
	await _frames(30)
	var panel := home.find_children("*", "GroupPanel", true, false)[0] as GroupPanel
	panel._server.text = server
	_button(panel, "Join").pressed.emit()
	await _settled()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("password="):      # the server asks for it; then it goes in
			if Group.joined() or not panel._password_row.is_visible_in_tree():
				_fail("the server did not ask for its password (%s)" % Group.problem)
				return
			panel._password.text = a.trim_prefix("password=")
			_button(panel, "Join").pressed.emit()
			await _settled()
	if not Group.joined() or _button(home, "Leave") == null or App.group_servers.size() != 1:
		_fail("could not join %s: %s" % [server, Group.problem])
		return
	(home._tab_buttons["Today"] as Button).pressed.emit()
	await _frames(30)
	home._content.start(true)
	await _frames(90)
	var rs := get_tree().current_scene
	var start := _button(rs, "Start")
	if start:
		start.pressed.emit()
	await get_tree().create_timer(6.0).timeout
	var drawn: int = rs._scene.others._shown.size()
	if drawn == 0:
		_fail("nobody else on the trail")
		return
	var known: int = Group.riders.values().filter(func(r: Dictionary) -> bool: return not r.look.is_empty()).size()
	await _key(KEY_H)
	await _key(KEY_H)
	var end := _button(rs, "End")
	if end:
		end.pressed.emit()
	await _frames(60)
	Group.leave()
	print("[ridecheck] ok: rode %s with %d others in sight, %d looks known" % [App.group_server, drawn, known])
	get_tree().quit(0)
