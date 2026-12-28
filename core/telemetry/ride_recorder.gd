class_name RideRecorder
extends Node
## Records one sample per second of the ride and journals each sample to disk
## as it happens, so a crash loses at most a second. The journal is a JSON
## Lines file: first line {"meta": …}, then one {"s": …} per sample, and
## finally {"end": …} when the ride finishes cleanly.

signal sample_added(sample: Dictionary)

## Where rides are kept. Never changed by the game; the tests point it at a
## folder of their own, so a test run that is killed leaves nothing for Home to
## offer as a ride to recover.
static var RIDES_DIR := "user://rides"

var ride_id := ""
var meta: Dictionary = {}
var samples: Array[Dictionary] = []

var _file: FileAccess
var _last_second := -1
var _power := 0
var _cadence := 0
var _heart_rate := 0
var _speed_kph := 0.0
var _target := 0
var _segment := -1
var _cadence_target := 0      # rpm the current block asks for, 0 for none
var _finished := false


static func rides_dir_abs() -> String:
	return ProjectSettings.globalize_path(RIDES_DIR)


func begin(workout_name: String, ftp: int, now_unix: int = int(Time.get_unix_time_from_system())) -> void:
	DirAccess.make_dir_recursive_absolute(rides_dir_abs())
	ride_id = Time.get_datetime_string_from_unix_time(now_unix, false).replace(":", "-")
	# "tz": this computer's offset from UTC now, in minutes, so the ride's own
	# clock can be shown later whatever the season or place it is read in.
	meta = {"workout": workout_name, "ftp": ftp, "started_at": now_unix, "version": 1, "tz": int(Time.get_time_zone_from_system().bias)}
	samples.clear()
	_last_second = -1
	_finished = false
	_file = FileAccess.open(journal_path(), FileAccess.WRITE)
	if _file:
		_file.store_line(JSON.stringify({"meta": meta}))
		_file.flush()


func journal_path() -> String:
	return RIDES_DIR.path_join(ride_id + ".jsonl")


func fit_path() -> String:
	return RIDES_DIR.path_join(ride_id + ".fit")


func attach_runner(runner: WorkoutRunner) -> void:
	runner.ticked.connect(_on_tick)
	runner.target_changed.connect(func(w: int) -> void: _target = w)
	runner.segment_changed.connect(func(i: int, s: WorkoutSegment) -> void:
		_segment = i
		_cadence_target = s.cadence)


func attach_trainer(t: Trainer) -> void:
	t.power_changed.connect(on_power)
	t.cadence_changed.connect(on_cadence)
	t.speed_changed.connect(on_speed)


func attach_heart_rate(h: HeartRateSensor) -> void:
	h.heart_rate_changed.connect(on_heart_rate)


func on_power(w: int) -> void:
	_power = w


func on_cadence(c: int) -> void:
	_cadence = c


func on_heart_rate(b: int) -> void:
	_heart_rate = b


## Tests and tooling: set the cadence target without a runner.
func set_cadence_target(rpm: int) -> void:
	_cadence_target = rpm


func on_speed(kph: float) -> void:
	_speed_kph = kph


## What the recorder currently believes (for tooling and tests).
func live_values() -> Dictionary:
	return {"power": _power, "cadence": _cadence, "heart_rate": _heart_rate, "speed_kph": _speed_kph}


func _on_tick(snap: Dictionary) -> void:
	if snap.state != WorkoutRunner.State.RUNNING:
		return
	# The last tick of a finished workout lands on its final second exactly: that
	# is the end, not one more second ridden (an hour is 3,600 samples, not 3,601).
	if float(snap.get("remaining", 1.0)) <= 0.0:
		return
	var sec := int(floor(snap.elapsed))
	if sec != _last_second:
		_last_second = sec
		record_sample(snap.elapsed, int(Time.get_unix_time_from_system()))


## The speed the rider sees on screen, in km/h. When set, samples carry it
## instead of the trainer's own flywheel speed, so the summary and the ride
## file agree with the distance shown during the ride.
var speed_fn: Callable


## Route rides (R41): func() -> {lat, lon, alt, d} for where the rider is on
## the real route, added to every sample (the FIT then carries the map).
var position_fn: Callable


## Append one sample. Public so tests can drive it without a runner.
func record_sample(elapsed: float, now_unix: int) -> Dictionary:
	var s := {
		"t": now_unix, "e": int(floor(elapsed)),
		"p": _power, "c": _cadence, "h": _heart_rate,
		"v": snappedf(float(speed_fn.call()) if speed_fn.is_valid() else _speed_kph, 0.1), "tg": _target, "sg": _segment,
	}
	if _cadence_target > 0:
		s["ct"] = _cadence_target
	if position_fn.is_valid():
		var pos: Dictionary = position_fn.call()
		for k in pos:
			s[k] = pos[k]
	samples.append(s)
	if _file:
		_file.store_line(JSON.stringify({"s": s}))
		_file.flush()
	sample_added.emit(s)
	return s


func finish(completed: bool, now_unix: int = int(Time.get_unix_time_from_system())) -> void:
	if _finished:
		return
	_finished = true
	meta["ended_at"] = now_unix
	meta["completed"] = completed
	if _file:
		_file.store_line(JSON.stringify({"end": {"ended_at": now_unix, "completed": completed}}))
		_file.close()
		_file = null


## Journals that never got an end line: rides cut short by a crash or quit.
static func unfinished_journals() -> Array[String]:
	var out: Array[String] = []
	var d := DirAccess.open(RIDES_DIR)
	if d == null:
		return out
	for f in d.get_files():
		if not f.ends_with(".jsonl"):
			continue
		# Home asks this on every visit: a finished ride is told by its last
		# line, without reading the hour of samples above it.
		if _ends_cleanly(RIDES_DIR.path_join(f)):
			continue
		var j := load_journal(RIDES_DIR.path_join(f))
		if not j.is_empty() and not j.has("end") and j.samples.size() > 0:
			out.append(RIDES_DIR.path_join(f))
	return out


## Whether the journal's last line is its end line, from the file's tail alone.
static func _ends_cleanly(path: String) -> bool:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return false
	var size := f.get_length()
	f.seek(maxi(size - 512, 0))
	# (As ASCII: the tail may start mid-letter of a name, and the end line is plain.)
	var lines := f.get_buffer(size - f.get_position()).get_string_from_ascii().strip_edges().split("\n")
	return lines.size() > 0 and lines[-1].strip_edges().begins_with("{\"end\"")


## When a ride started, as the rider's own clock showed it: "2026-12-20 20:43".
## Unix time counts from UTC, and Time turns it into a date and hour at UTC, so
## the time zone's offset (minutes; this computer's by default) goes on first.
static func started_text(unix: int, bias_minutes: Variant = null) -> String:
	var bias: int = Time.get_time_zone_from_system().bias if bias_minutes == null else int(bias_minutes)
	return Time.get_datetime_string_from_unix_time(unix + bias * 60, true).left(16)


## Read a journal back: {meta, samples, end?}. Tolerates a truncated last line.
static func load_journal(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var out := {"meta": {}, "samples": []}
	var samples: Array[Dictionary] = []
	while not f.eof_reached():
		var line := f.get_line().strip_edges()
		if line == "":
			continue
		var parsed: Variant = JSON.parse_string(line)
		if not (parsed is Dictionary):
			continue
		# (a damaged line can hold anything: only well-shaped parts are taken)
		if parsed.get("meta") is Dictionary:
			out["meta"] = parsed.meta
		elif parsed.get("s") is Dictionary:
			samples.append(parsed.s)
		elif parsed.get("end") is Dictionary:
			out["end"] = parsed.end
	out["samples"] = samples
	return out
