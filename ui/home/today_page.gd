class_name TodayPage
extends Control
## Home's first tab: the workout to ride now, laid out like the ride screen.
## Its name and numbers on the left with Ride, the place and the company under
## them, what is planned next on the right, its groove along the foot.

const NEXT := 4                    ## planned rides listed on the right
const HERO := 92
const PLACE_MAX := 340.0
const COLUMN := 360.0              ## the right column's width

var home: Control                  ## HomeScreen
var workout: Workout
var _path := ""                    ## a planned ride the rider clicked; "" for today's
var _entry := {}
var _left: VBoxContainer
var _label: Label
var _name: Label
var _numbers: HBoxContainer
var _set: Label
var _ride: Button
var _place: Button
var _who: Button
var _problem: Label
var _next: VBoxContainer
var _graph: WorkoutGraph


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_graph = HomeCard.groove(null)
	_graph.line_width = 4.0
	_graph.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_graph.offset_top = -150.0
	_graph.offset_bottom = 4.0
	_graph.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_graph)
	_left = VBoxContainer.new()
	_left.add_theme_constant_override("separation", 0)
	_left.set_anchors_and_offsets_preset(Control.PRESET_CENTER_LEFT)
	_left.offset_left = HomeUI.MARGIN
	_left.offset_top = -196.0
	_left.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_left)
	_label = HomeUI.text(_left, "", 21, 650)
	_name = HomeUI.text(_left, "", HERO, 800)
	_numbers = HBoxContainer.new()
	_numbers.add_theme_constant_override("separation", 40)
	_numbers.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_left.add_child(_numbers)
	_set = HomeUI.text(_left, "", 21, 520, HudStyle.TEXT_DIM)
	HomeUI.space(_left, 30)
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 14)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_left.add_child(bar)
	_ride = HomeUI.pill(bar, "Ride", _on_ride, 26, true)
	_ride.size_flags_vertical = Control.SIZE_SHRINK_END
	_place = HomeUI.pill(_labelled(bar, "Trail"), "", _on_place)
	_who = HomeUI.pill(_labelled(bar, "Riders"), "", _on_who)
	HomeUI.pill(_labelled(bar, "Workout"), "Details", func() -> void: home.open_workout(workout))
	_problem = HomeUI.text(_left, "", 17, 520, Color(1, 0.6, 0.6))
	_next = VBoxContainer.new()
	_next.add_theme_constant_override("separation", 22)
	_next.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
	_next.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_next.offset_right = -HomeUI.MARGIN
	_next.offset_left = -HomeUI.MARGIN - COLUMN
	_next.offset_top = -180.0
	_next.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_next)
	resized.connect(_fit_name)
	refresh()


## What a button chooses, in small words over it.
static func _labelled(bar: Control, words: String) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	v.size_flags_vertical = Control.SIZE_SHRINK_END
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_child(v)
	var in_line := MarginContainer.new()      # with the words in the button
	in_line.add_theme_constant_override("margin_left", 21)
	in_line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(in_line)
	HomeUI.text(in_line, words, 15, 520, HudStyle.TEXT_DIM)
	return v


## Everything from what is planned now.
func refresh() -> void:
	var planned: Array = Sync.calendar.entries if Sync.intervals().is_configured() else []
	_entry = {}
	for e: Dictionary in planned:
		if str(e.path) == _path:
			_entry = e
	if _entry.is_empty():
		_path = ""
		for e: Dictionary in planned:
			if e.date == IntervalsCalendar.today():
				_entry = e
				break
	workout = WorkoutLoader.load_file(str(_entry.path), App.ftp) if not _entry.is_empty() else null
	if workout == null:
		_entry = {}
		workout = WorkoutLoader.load_file(suggestion(App.list_workout_files(), not planned.is_empty()), App.ftp)
	var day := IntervalsCalendar.day_label(str(_entry.date), IntervalsCalendar.today()) if not _entry.is_empty() else "Suggested"
	_label.text = day
	_label.add_theme_color_override("font_color", Color("ff8a2b") if day == "Today" else HudStyle.TEXT_DIM)
	if workout:
		_name.text = workout.name
		_fit_name()
		for c in _numbers.get_children():
			c.queue_free()
		HomeUI.figure(_numbers, "%d" % int(round(workout.total_duration() / 60.0)), "min")
		HomeUI.figure(_numbers, "%d" % int(round(WorkoutSummary.estimates(workout, App.ftp).tss)), "TSS")
		_set.text = WorkoutSummary.main_set(workout, App.ftp)
		_graph.set_workout(workout)
	_fill_next(planned)
	refresh_ride()


## With nothing planned today: an easy one when the plan has rides on other
## days, else a different one of the library's each day (never the test).
static func suggestion(files: Array[String], easy: bool) -> String:
	var pool := files.filter(func(f: String) -> bool: return not f.contains("ramp_test") and LibraryPage.shown_workout(f, 200) != null)
	if pool.is_empty():
		return files[0] if not files.is_empty() else ""
	if easy:
		var loads := {}          # worked out once each: the sort asked for both, read from their files, at every comparison
		for f in pool:
			loads[f] = _load(f)
		pool.sort_custom(func(a: String, b: String) -> bool: return loads[a] < loads[b])
		return pool[0]
	return pool[int(Time.get_unix_time_from_datetime_string(IntervalsCalendar.today()) / 86400) % pool.size()]


static func _load(path: String) -> float:
	return float(WorkoutSummary.estimates(LibraryPage.shown_workout(path, 200), 200).tss)


func _fill_next(planned: Array) -> void:
	for c in _next.get_children():
		c.queue_free()
	if not Sync.intervals().is_configured():
		var b := HomeUI.pill(_next, "Connect intervals.icu", home.open_settings)
		b.size_flags_horizontal = Control.SIZE_SHRINK_END
		return
	var n := 0
	for e: Dictionary in planned:
		if e == _entry or n >= NEXT:
			continue
		n += 1
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", 0)
		v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_next.add_child(v)
		var day := IntervalsCalendar.day_label(str(e.date), IntervalsCalendar.today())
		var d := HomeUI.text(v, day, 18, 520, HudStyle.TEXT_DIM)
		d.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		var path := str(e.path)
		var b := HomeUI.bare(v, str(e.name), func() -> void:
			_path = path
			refresh(), 25)
		b.alignment = HORIZONTAL_ALIGNMENT_RIGHT
		b.clip_text = true
		b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	if Sync.calendar.status.begins_with("Calendar"):       # an error, not just fetching
		var l := HomeUI.text(_next, Sync.calendar.status.trim_prefix("Calendar: "), 17, 520, HudStyle.TEXT_DIM)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART


## The name as large as it fits beside the right column.
func _fit_name() -> void:
	if workout == null:
		return
	var room := size.x - HomeUI.MARGIN * 2.0 - COLUMN - 40.0
	var f := GrooveHud.font({"weight": 800})
	var s := HERO
	while s > 44 and f.get_string_size(workout.name, HORIZONTAL_ALIGNMENT_LEFT, -1, s).x > room:
		s -= 4
	_name.add_theme_font_size_override("font_size", s)
	_name.custom_minimum_size.x = 0.0
	_name.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	if s <= 44:
		_name.custom_minimum_size.x = room
		_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS


## The trainer, the place and the company.
func refresh_ride() -> void:
	if Devices.real_trainer_ready():
		_ride.text = "Ride"
	elif Devices.remembered.has("trainer"):
		_ride.text = "Waiting for trainer…"
	else:
		_ride.text = "Connect trainer"
	_place.disabled = Group.joined()      # the server's: everyone is on the same one
	_place.text = RidePlace.title()
	_place.clip_text = false
	_place.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	_place.custom_minimum_size.x = 0.0
	if _place.get_minimum_size().x > PLACE_MAX:      # a route can have a very long name
		_place.clip_text = true
		_place.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		_place.custom_minimum_size.x = PLACE_MAX
	_who.text = who_text()
	_problem.text = Group.problem
	_problem.visible = Group.problem != ""


static func who_text() -> String:
	match Group.state:
		Group.State.CONNECTING: return "Joining…"
		Group.State.LOST: return "Reconnecting…"
		Group.State.JOINED:
			var n := ServerPeek.count_text(Group.riding(), Group.riders.size())
			var t := Group.title if Group.title != "" else Group.address
			return t if n == "" else "%s   %s" % [t, n]
	return "Solo"


func _on_ride() -> void:
	if not Devices.real_trainer_ready():
		home.open_devices()
		return
	start()


## Off we go: in the group's scenery with others, else to the place chosen.
func start(simulator := false) -> void:
	RidePlace.prepare(workout)
	if simulator:
		Devices.use_simulated_devices()
	App.go_to("res://ui/screens/ride_screen.tscn")


func _on_place() -> void:
	home.choose_place(workout)


func _on_who() -> void:
	var menu := GlassMenu.new()
	var off := Group.state == Group.State.OFF
	menu.add_radio_check_item("Solo", 0, off)
	for i in App.group_servers.size():
		var s: Dictionary = App.group_servers[i]
		var info: Dictionary = home.peek.answers.get(s.address, {})
		var mine: bool = not off and Group.address == s.address
		var here: Array = info.get("riders", [])
		var n: String = ServerPeek.count_text(here.filter(func(r: Dictionary) -> bool: return r.riding).size(), here.size()) if not mine else ""
		menu.add_radio_check_item(TogetherPage.title_of(s) + ("   " + n if n != "" else ""), i + 1, mine)
	menu.add_separator()
	menu.add_item("Add server", 1000)
	menu.id_pressed.connect(func(id: int) -> void:
		if id == 0:
			App.leave_group()
		elif id == 1000:
			home.show_tab("Together")
			home.open_server({})
		else:
			home.join(App.group_servers[id - 1].address))
	menu.popup_below(_who)
