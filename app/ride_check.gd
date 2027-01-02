extends Node
## `Groove --headless -- ridecheck`: presses Where to ride's and the ride's new
## controls in the exported game, as a rider would: every tab and season, the
## arrow keys, Settings' Look tab and back (Home's world must wake), Ride on a
## course made for the workout (simulated trainer), then Start, Skip (the rider
## jumps along the course), H and End, and the Summary of a small ride written
## for the check (outside the rider's rides, and deleted after). A script error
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


## Frames go by until `done` says yes (true), or `seconds` have passed (false).
func _until(done: Callable, seconds: float) -> bool:
	var stop := Time.get_ticks_msec() + int(seconds * 1000.0)
	while not done.call():
		if Time.get_ticks_msec() > stop:
			return false
		await get_tree().process_frame
	return true


## Start the ride as the rider would, with the Start button (pedalling may have
## started it already, R38: then the button says Pause). False, and said, when
## there is no such button or the ride does not run after it.
func _start(rs: Node) -> bool:
	if rs._runner.state != WorkoutRunner.State.RUNNING:
		var start := _button(rs, "Start")
		if start == null:
			_fail("no Start button")
			return false
		start.pressed.emit()
		await _frames(2)
	if rs._runner.state != WorkoutRunner.State.RUNNING:
		_fail("Start did not start the ride")
		return false
	return true


## End the ride with the End button. False, and said, when there is none or the ride goes on.
func _end(rs: Node) -> bool:
	var end := _button(rs, "End")
	if end == null:
		_fail("no End button")
		return false
	end.pressed.emit()
	await _frames(60)
	if rs._runner.state != WorkoutRunner.State.FINISHED:
		_fail("End did not end the ride")
		return false
	return true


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
		if not await _start(rs):
			return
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
	if not await _start(rs):
		return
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
	# H hides every part of the HUD, and H again brings back the ones that were up.
	var shown: Array = rs._hud_parts.filter(func(part: CanvasItem) -> bool: return part.visible)
	await _key(KEY_H)
	if shown.is_empty() or not rs._hud_hidden or rs._hud_parts.any(func(part: CanvasItem) -> bool: return part.visible):
		_fail("H did not hide the HUD (%d parts were up)" % shown.size())
		return
	await _key(KEY_H)
	if rs._hud_hidden or rs._hud_parts.filter(func(part: CanvasItem) -> bool: return part.visible) != shown:
		_fail("H again did not bring the HUD back")
		return
	for id: String in App.RIDE_VIEWS.slice(1) + ["first"]:
		await _key(KEY_V)
		await _frames(20)
		if rs._scene.view != id or not rs._scene.rider.visible or rs._scene.fpv != (id == "first"):
			_fail("V did not change to the %s view" % id)
			return
	await _frames(10)
	if not await _end(rs):
		return
	if not await _summary():
		return
	print("[ridecheck] ok: %d tabs, %d seasons, Settings' kg and lbs, Look and back, Skip jumped %.0f m, H hid %d parts of the HUD and showed them again, End, then the Summary" % [tabs.size(), seasons.size(), jumped, shown.size()])
	get_tree().quit(0)


## The Summary. A dry run records nothing, so End leaves the ride screen up: the
## Summary is opened on a two-minute ride and one screenshot written for the
## check in the computer's temporary folder (never among the rider's rides),
## its picture is opened in the viewer, and the files are deleted.
func _summary() -> bool:
	var dir := OS.get_temp_dir().path_join("groove-ridecheck-%d" % OS.get_process_id())
	DirAccess.make_dir_recursive_absolute(dir)
	var journal := dir.path_join("check.jsonl")
	var shot := dir.path_join("check-finish.png")
	var now := int(Time.get_unix_time_from_system())
	var f := FileAccess.open(journal, FileAccess.WRITE)
	if f == null:
		_fail("could not write the check's ride to %s" % dir)
		return false
	f.store_line(JSON.stringify({"meta": {"workout": "Ride check", "ftp": 200, "started_at": now - 120, "version": 1, "tz": 0}}))
	for i in 120:
		f.store_line(JSON.stringify({"s": {"t": now - 120 + i, "e": i, "p": 150 + i % 40, "c": 85, "h": 130, "v": 28.0, "tg": 160, "sg": 0}}))
	f.store_line(JSON.stringify({"end": {"ended_at": now, "completed": false}}))
	f.close()
	var img := Image.create(320, 180, false, Image.FORMAT_RGB8)
	img.fill(Color(0.1, 0.3, 0.5))
	img.save_png(shot)
	App.last_ride_journal = journal
	get_tree().change_scene_to_file("res://ui/screens/summary_screen.tscn")
	await _frames(30)
	var problem := await _summary_problem(shot)
	# Its thumbnail is read by a worker: the screen goes (and waits for it) before the files do.
	get_tree().change_scene_to_file("res://ui/screens/home_screen.tscn")
	await _frames(5)
	App.last_ride_journal = ""
	for file: String in [journal, shot]:
		DirAccess.remove_absolute(file)
	DirAccess.remove_absolute(dir)
	if problem != "":
		_fail(problem)
		return false
	return true


## What is wrong with the Summary that is up ("" when nothing is).
func _summary_problem(shot: String) -> String:
	var sm := get_tree().current_scene
	if sm == null or sm.scene_file_path != "res://ui/screens/summary_screen.tscn":
		return "the Summary did not open"
	if int(sm._ride.samples) != 120 or not bool(sm._ride.finished):
		return "the Summary read %d of the ride's 120 samples" % int(sm._ride.samples)
	if sm.find_children("*", "RideTrace", true, false).is_empty() or _button(sm, "Home") == null:
		return "the Summary has no trace of the ride, or no Home button"
	var worlds := sm.find_children("*", "MenuBackdrop", true, false)
	if worlds.is_empty() or not await _until(func() -> bool: return (worlds[0] as MenuBackdrop).is_revealed() and (worlds[0] as MenuBackdrop).scene != null, 10.0):
		return "the Summary has no world behind it"
	# The screenshot's thumbnail (the one picture that can be clicked), then the viewer on it.
	var thumb: TextureRect = null
	for t in sm.find_children("*", "TextureRect", true, false):
		if (t as TextureRect).mouse_default_cursor_shape == Control.CURSOR_POINTING_HAND:
			thumb = t
	if thumb == null or not await _until(func() -> bool: return is_instance_valid(thumb) and thumb.texture != null, 10.0):
		return "the Summary did not show the ride's screenshot"
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	thumb.gui_input.emit(click)
	await _frames(10)
	var viewers := sm.find_children("*", "Lightbox", true, false)
	if viewers.is_empty() or (viewers[0] as Lightbox)._image.texture == null or not (viewers[0] as Lightbox)._caption.text.begins_with(shot.get_file()):
		return "the screenshot did not open in the viewer"
	# Space, the viewer's other way out: with no window the engine itself takes the
	# first Escape (the second closes it; in a window the first does).
	await _key(KEY_SPACE)
	await _frames(5)
	if not sm.find_children("*", "Lightbox", true, false).is_empty():
		return "Space did not close the screenshot viewer"
	return ""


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
	if not await _units(home):
		return false
	home._side.close()
	if not await _look(home):
		return false
	if not await _character(home):
		return false
	if not await _awake(home):
		_fail("Home's world did not come back after the Character screen")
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


## Settings' Look tab: its preview is a world of its own, so Home's is stilled
## while it is up (MenuBackdrop.hold) and must come back once the sheet has shut.
func _look(home: Node) -> bool:
	if not await _until(func() -> bool: return not home._side.is_open(), 5.0):
		_fail("Settings did not close")
		return false
	var panel: SettingsPanel = home.open_settings()
	await _frames(5)
	panel.show_page(1)
	if not await _until(func() -> bool: return is_instance_valid(panel) and panel._preview != null and panel._preview.is_node_ready(), 30.0):
		_fail("Settings' Look tab did not build its preview")
		return false
	if not home._backdrop.is_held() or home._backdrop.scene != null:
		_fail("Home's world went on running behind the Look tab's preview")
		return false
	await _frames(20)
	home._side.close()
	if not await _awake(home):
		_fail("Home's world did not come back after Settings' Look tab closed")
		return false
	return true


## Home's world, live again: nobody holds it, it is built and has framed its shot.
func _awake(home: Node) -> bool:
	var world: MenuBackdrop = home._backdrop
	return await _until(func() -> bool: return not world.is_held() and world.scene != null and world._clock >= 0.0, 15.0)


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


## Settings' kg / lbs switch: the weight in its box and the speed's unit change,
## and switching back puts both as they were. (A dry run: nothing is saved.)
func _units(home: Node) -> bool:
	var panels: Array = home._side.find_children("*", "SettingsPanel", true, false)
	var other := _button(home._side, "kg" if App.imperial() else "lbs")
	var back := _button(home._side, "lbs" if App.imperial() else "kg")
	if panels.is_empty() or other == null or back == null:
		_fail("Settings has no kg / lbs switch")
		return false
	var box: LineEdit = panels[0]._weight
	var was := [App.units, App.weight_kg, box.text, App.speed_unit()]
	other.pressed.emit()
	await _frames(2)
	var changed: bool = App.units != was[0] and box.text != was[2] and App.speed_unit() != was[3]
	back.pressed.emit()
	await _frames(2)
	var restored: bool = App.units == was[0] and box.text == was[2] and App.speed_unit() == was[3]
	App.weight_kg = was[1]             # (there and back rounds it to a whole pound)
	if not changed or not restored:
		_fail("the kg / lbs switch %s" % ("changed nothing" if not changed else "did not switch back"))
		return false
	return true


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
	if not await _start(rs):
		return
	await get_tree().create_timer(6.0).timeout
	var drawn: int = rs._scene.others._shown.size()
	if drawn == 0:
		_fail("nobody else on the trail")
		return
	var known: int = Group.riders.values().filter(func(r: Dictionary) -> bool: return not r.look.is_empty()).size()
	await _key(KEY_H)
	await _key(KEY_H)
	if not await _end(rs):
		Group.leave()
		return
	Group.leave()
	print("[ridecheck] ok: rode %s with %d others in sight, %d looks known" % [App.group_server, drawn, known])
	get_tree().quit(0)
