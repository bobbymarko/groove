class_name WorkoutRunner
extends Node
## Runs a Workout as a timeline. Computes the target power each frame from the
## segment, the rider's FTP, and the intensity bias, and emits events the HUD,
## trainer, and recorder subscribe to. Knows nothing about devices or UI.

enum State { IDLE, READY, RUNNING, PAUSED, FINISHED }

signal state_changed(state: State)
signal ticked(snapshot: Dictionary)
signal target_changed(watts: int)
signal segment_changed(index: int, segment: WorkoutSegment)
signal text_event(message: String)
signal erg_changed(enabled: bool)
signal bias_changed(percent: int)
signal finished(completed: bool)

const BIAS_MIN := 50
const BIAS_MAX := 150
## Auto-pause (R33): the workout stops when the rider stops, and (R38) a
## ready workout starts by itself when the pedals turn. Zero watts for this
## long pauses it; the first watts after that resume it. A trainer that goes
## quiet for STALE_POWER_AFTER seconds counts as zero watts.
const AUTO_PAUSE_AFTER := 3.0
const STALE_POWER_AFTER := 5.0

var workout: Workout
var ftp: int = 200
var state := State.IDLE
var elapsed := 0.0
var bias := 100
var erg_enabled := true
var current_index := -1
var current_target := -1
var time_scale := 1.0  ## >1 fast-forwards; used by tests and demos
var auto_pause := true      ## pause on zero watts (Settings); off = only the Pause button pauses
var auto_paused := false    ## true while a pause was caused by zero watts, so pedalling resumes it

var _next_event := 0
var _last_power := -1       ## last reported watts; -1 until a trainer has spoken
var _zero_for := 0.0        ## seconds of zero watts while running
var _since_report := 0.0    ## seconds since the last power report
var _seeking_paused := false  ## true only inside a Skip pressed while paused
var _tick := {}             ## what `ticked` carries, filled anew each frame rather than made anew: read it there, do not keep it


func load_workout(w: Workout, ftp_watts: int) -> void:
	workout = w
	ftp = maxi(ftp_watts, 1)
	elapsed = 0.0
	bias = 100
	erg_enabled = true
	current_index = -1
	current_target = -1
	_next_event = 0
	auto_paused = false
	_zero_for = 0.0
	_set_state(State.READY)


func start() -> void:
	if state != State.READY:
		return
	_set_state(State.RUNNING)
	advance(0.0)
	# Start pressed from across the room: wait at 0:00 until the pedals turn.
	if auto_pause and _last_power == 0:
		_auto_pause()


## The Pause button. A manual pause stays paused until Resume, pedalling or not.
func pause() -> void:
	if state == State.RUNNING:
		auto_paused = false
		_set_state(State.PAUSED)


func resume() -> void:
	if state == State.PAUSED:
		auto_paused = false
		_zero_for = 0.0
		_set_state(State.RUNNING)


## Feed every power reading here; drives auto-start, auto-pause and auto-resume.
func report_power(watts: int) -> void:
	_last_power = maxi(watts, 0)
	_since_report = 0.0
	if _last_power > 0:
		_zero_for = 0.0
		# Auto-start: on the bike and pedalling without having pressed Start (as Zwift does).
		if auto_pause and state == State.READY:
			start()
		if auto_paused and state == State.PAUSED:
			auto_paused = false
			_set_state(State.RUNNING)


## Called every frame with real seconds: counts zero-watt time while running.
## Public so tests can drive it.
func check_auto_pause(delta: float) -> void:
	if not auto_pause or state != State.RUNNING or _last_power < 0:
		return
	_since_report += delta
	if _last_power == 0 or _since_report > STALE_POWER_AFTER:
		_zero_for += delta
		if _zero_for >= AUTO_PAUSE_AFTER:
			_auto_pause()
	else:
		_zero_for = 0.0


func _auto_pause() -> void:
	auto_paused = true
	_zero_for = 0.0
	_set_state(State.PAUSED)


func toggle_pause() -> void:
	if state == State.RUNNING:
		pause()
	elif state == State.PAUSED:
		resume()
	elif state == State.READY:
		start()


## Jump to the start of the next segment. Text events in the skipped span are dropped.
func skip_segment() -> void:
	if not _is_active() or current_index < 0:
		return
	var target_time := workout.segment_end(current_index)
	_seek(target_time)


func adjust_bias(delta_percent: int) -> void:
	var b := clampi(bias + delta_percent, BIAS_MIN, BIAS_MAX)
	if b == bias:
		return
	bias = b
	bias_changed.emit(bias)
	_refresh_target()


func set_erg(enabled: bool) -> void:
	if erg_enabled == enabled:
		return
	erg_enabled = enabled
	erg_changed.emit(enabled)


## A free ride on a route is done when the route is: finish as completed.
func complete() -> void:
	if state == State.FINISHED or state == State.IDLE:
		return
	_set_state(State.FINISHED)
	finished.emit(true)


func end_early() -> void:
	if state == State.FINISHED or state == State.IDLE:
		return
	_set_state(State.FINISHED)
	finished.emit(false)


## The workout clock runs on the frame time the engine hands out, the same one
## the bike (RideScene) moves by and so the one the recorder's seconds come
## from: the time on screen, the saved duration and the distance always agree.
## The engine shortens `delta` on a frame longer than about 0.13 s, so after a
## long hitch all three fall the same bit behind the wall clock. Do not correct
## the clock alone here: the ride file would come out shorter than the screen.
func _process(delta: float) -> void:
	if state == State.RUNNING:
		advance(delta * time_scale)
	check_auto_pause(delta)


## Move the timeline forward by dt seconds. Public so tests can drive it.
func advance(dt: float) -> void:
	if state != State.RUNNING:
		return
	elapsed += dt
	var total := workout.total_duration()
	if elapsed >= total:
		elapsed = total
		_fire_events_through(total)
		ticked.emit(_fill(_tick))
		_set_state(State.FINISHED)
		finished.emit(true)
		return
	var idx := workout.segment_index_at(elapsed)
	if idx != current_index:
		current_index = idx
		segment_changed.emit(idx, workout.segments[idx])
	_fire_events_through(elapsed)
	_refresh_target()
	ticked.emit(_fill(_tick))


## Where the workout stands, as a Dictionary of the caller's own.
func snapshot() -> Dictionary:
	return _fill({})


func _fill(d: Dictionary) -> Dictionary:
	var total := workout.total_duration() if workout else 0.0
	var seg_start := workout.segment_start(current_index) if current_index >= 0 else 0.0
	var seg_dur := workout.segments[current_index].duration if current_index >= 0 else 0.0
	d["state"] = State.PAUSED if _seeking_paused and state == State.RUNNING else state
	d["elapsed"] = elapsed
	d["remaining"] = maxf(total - elapsed, 0.0)
	d["total"] = total
	d["segment_index"] = current_index
	d["segment_elapsed"] = elapsed - seg_start
	d["segment_remaining"] = maxf(seg_start + seg_dur - elapsed, 0.0)
	d["target_watts"] = maxi(current_target, 0)
	d["target_cadence"] = workout.segments[current_index].cadence if workout and current_index >= 0 else 0
	d["bias"] = bias
	d["erg"] = erg_enabled
	d["auto_paused"] = auto_paused
	return d


func current_segment() -> WorkoutSegment:
	return workout.segments[current_index] if workout and current_index >= 0 else null


func next_segment() -> WorkoutSegment:
	if workout and current_index >= 0 and current_index + 1 < workout.segments.size():
		return workout.segments[current_index + 1]
	return null


func target_watts_at(t: float) -> int:
	return int(round(workout.target_fraction_at(t) * ftp * bias / 100.0))


func _is_active() -> bool:
	return state == State.RUNNING or state == State.PAUSED


func _seek(t: float) -> void:
	elapsed = t
	# Drop text events that fall before the new position.
	while _next_event < workout.text_events.size() and workout.text_events[_next_event].time < t:
		_next_event += 1
	var was_paused := state == State.PAUSED
	if was_paused:
		state = State.RUNNING
	# (Listeners are told it is paused all the same: a Skip while paused is not a
	# second ridden, and the recorder must not write one.)
	_seeking_paused = was_paused
	advance(0.0)
	_seeking_paused = false
	if was_paused and state == State.RUNNING:
		state = State.PAUSED


func _fire_events_through(t: float) -> void:
	while _next_event < workout.text_events.size() and workout.text_events[_next_event].time <= t:
		text_event.emit(workout.text_events[_next_event].message)
		_next_event += 1


func _refresh_target() -> void:
	if current_index < 0:
		return
	var t := target_watts_at(elapsed)
	if t != current_target:
		current_target = t
		target_changed.emit(t)


func _set_state(s: State) -> void:
	if state == s:
		return
	state = s
	state_changed.emit(s)
