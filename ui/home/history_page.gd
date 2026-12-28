class_name HistoryPage
extends Control
## Home's History tab: this month in three numbers, then the rides by week,
## newest first. Ride files are read in the background, once each; short
## tries (under SHORT) are left out here but stay in the folder.

const SHORT := 300                 ## s
const WEEKS := 6                   ## shown at first, and more with each Older
const POINTS := 240                ## a card's trace

static var _known := {}            ## journal path -> {size, name, started, seconds, tss, ftp, trace}: read once per launch

var home: Control
var _list: VBoxContainer
var _weeks := WEEKS
var _task := -1
var _read := {}                    ## filled by the task
var _stop := false


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_list = HomeUI.scroller(self)
	_task = WorkerThreadPool.add_task(_read_all.bind(_known.duplicate()))


func _process(_delta: float) -> void:
	if _task >= 0 and WorkerThreadPool.is_task_completed(_task):
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		_known = _read
		refresh()
		set_process(false)             # the one answer is in: nothing more to wait for


func _exit_tree() -> void:
	_stop = true
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1


## On a worker thread: touches nothing but its own data and the files.
func _read_all(known: Dictionary) -> void:
	var out := {}
	var d := DirAccess.open(RideRecorder.RIDES_DIR)
	if d:
		for f in d.get_files():
			if _stop:
				return
			if not f.ends_with(".jsonl"):
				continue
			var path := RideRecorder.RIDES_DIR.path_join(f)
			var at := FileAccess.get_modified_time(path)
			if known.has(path) and known[path].modified == at:
				out[path] = known[path]
				continue
			var j := RideRecorder.load_journal(path)
			if not j.is_empty() and not j.samples.is_empty():
				out[path] = summary(j)
				out[path].modified = at
	_read = out


static func summary(j: Dictionary) -> Dictionary:
	var ftp := int(j.meta.get("ftp", 200))
	var m := RideMetrics.compute(j.samples, ftp)
	var trace: Array[Dictionary] = []
	var n: int = j.samples.size()
	for i in mini(POINTS, n):
		var a := i * n / mini(POINTS, n)
		var b := maxi((i + 1) * n / mini(POINTS, n), a + 1)
		var sum := 0.0
		for k in range(a, b):
			sum += float(j.samples[k].get("p", 0))
		trace.append({"p": sum / (b - a)})
	return {"name": str(j.meta.get("workout", "Ride")), "started": int(j.meta.get("started_at", 0)), "ftp": ftp,
		"seconds": int(m.duration_s), "tss": float(m.tss), "trace": trace}


## The local date a ride started, and the Monday of its week, as days since 1970.
static func local_day(unix: int, bias_minutes: int) -> int:
	return floori((unix + bias_minutes * 60) / 86400.0)


static func monday(day: int) -> int:
	return day - posmod(day + 3, 7)        # day 0 was a Thursday


static func week_label(start: int, today: int) -> String:
	var weeks := (monday(today) - start) / 7
	if weeks == 0:
		return "This week"
	if weeks == 1:
		return "Last week"
	var d := Time.get_date_dict_from_unix_time(start * 86400)
	return "%d %s" % [d.day, IntervalsCalendar.MONTH_NAMES[int(d.month) - 1]]


func refresh() -> void:
	for c in _list.get_children():
		_list.remove_child(c)
		c.queue_free()
	if _task >= 0:
		return
	var rides: Array = []
	for path: String in _known:
		if _known[path].seconds >= SHORT:
			rides.append([path, _known[path]])
	rides.sort_custom(func(a: Array, b: Array) -> bool: return a[1].started > b[1].started)
	var bias: int = Time.get_time_zone_from_system().bias
	var today := local_day(int(Time.get_unix_time_from_system()), bias)
	var now := Time.get_date_dict_from_unix_time(today * 86400)
	_totals(rides, now, bias)
	if rides.is_empty():
		HomeUI.text(_list, "No rides yet", 21, 520, HudStyle.TEXT_DIM)
		return
	var week := -1
	var shown := 0
	var g: GridContainer
	for r: Array in rides:
		var day := local_day(r[1].started, bias)
		if monday(day) != week:
			if shown == _weeks:
				var older := HomeUI.pill(_list, "Older", func() -> void:
					_weeks += WEEKS
					refresh())
				older.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
				break
			shown += 1
			week = monday(day)
			HomeUI.fill(g)
			HomeUI.space(_list, 8)
			HomeUI.section(_list, week_label(week, today))
			g = HomeUI.grid(_list)
		_card(g, r[0], r[1], IntervalsCalendar.DAY_NAMES[posmod(day + 4, 7)].left(3))
	HomeUI.fill(g)
	HomeUI.space(_list, 90)


func _totals(rides: Array, now: Dictionary, bias: int) -> void:
	var n := 0
	var seconds := 0
	var tss := 0.0
	for r: Array in rides:
		var d := Time.get_date_dict_from_unix_time(local_day(r[1].started, bias) * 86400)
		if d.month == now.month and d.year == now.year:
			n += 1
			seconds += r[1].seconds
			tss += r[1].tss
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 44)
	_list.add_child(h)
	HomeUI.figure(h, str(n), "%s in %s" % ["ride" if n == 1 else "rides", MONTHS[int(now.month) - 1]])
	HomeUI.figure(h, "%d:%02d" % [seconds / 3600, seconds / 60 % 60], "hours")
	HomeUI.figure(h, str(int(round(tss))), "TSS")
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(gap)
	HomeUI.pill(h, HudStyle.file_manager_label(), func() -> void: OS.shell_open(RideRecorder.rides_dir_abs()))


const MONTHS := ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]


func _card(g: GridContainer, path: String, r: Dictionary, day: String) -> void:
	var c := HomeCard.new()
	g.add_child(c)
	c.figure(str(int(round(r.seconds / 60.0))), "min")
	c.title(r.name)
	c.corner(day)
	var t := RideTrace.new()
	t.show_background = false
	t.show_hr = false
	t.soft = true
	t.set_samples(r.trace, r.ftp)
	c.foot(t)
	c.pressed.connect(func() -> void: home.open_ride(path))
