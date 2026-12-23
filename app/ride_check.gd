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
			await _group(home, sheet, a.trim_prefix("group="))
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
	await _frames(10)
	var end := _button(rs, "End")
	if end:
		end.pressed.emit()
	await _frames(60)
	print("[ridecheck] ok: %d tabs, %d seasons, Skip jumped %.0f m, %s after End" % [tabs.size(), seasons.size(), jumped, get_tree().current_scene.name])
	get_tree().quit(0)


## Until joining has worked or not (a refusal takes the server a second).
func _settled() -> void:
	for i in 150:
		await get_tree().create_timer(0.1).timeout
		if Group.state != Group.State.CONNECTING:
			await _frames(5)
			return


## "group=<server>" (and "password=<it>"): join through the real controls, ride, see the others, leave (R52).
func _group(home: Node, sheet: WorkoutSheet, server: String) -> void:
	var open := _button(home, "Ride together")
	if open == null:
		_fail("no Ride together button")
		return
	open.pressed.emit()
	await _frames(30)
	var panel := home.find_children("*", "GroupPanel", true, false)[0] as GroupPanel
	panel._name.text = "Check"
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
	if not Group.joined() or _button(panel, "Leave") == null:
		_fail("could not join %s: %s" % [server, Group.problem])
		return
	sheet.choose_scene(true, WorkoutLoader.load_file(WORKOUT, App.ftp))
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
	await _key(KEY_H)
	await _key(KEY_H)
	var end := _button(rs, "End")
	if end:
		end.pressed.emit()
	await _frames(60)
	Group.leave()
	print("[ridecheck] ok: rode %s with %d others in sight" % [App.group_server, drawn])
	get_tree().quit(0)
