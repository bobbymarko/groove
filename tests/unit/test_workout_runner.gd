extends TestCase

const FIXTURE := "res://workouts/cadence_today.zwo"
const FTP := 250

var r: WorkoutRunner
var targets: Array[int] = []
var segments: Array[int] = []
var messages: Array[String] = []
var finished_with: Array[bool] = []


func setup() -> void:
	r = WorkoutRunner.new()
	r.target_changed.connect(func(w: int): targets.append(w))
	r.segment_changed.connect(func(i: int, _s: WorkoutSegment): segments.append(i))
	r.text_event.connect(func(m: String): messages.append(m))
	r.finished.connect(func(c: bool): finished_with.append(c))
	r.load_workout(ZwoParser.parse_file(FIXTURE), FTP)
	targets.clear(); segments.clear(); messages.clear(); finished_with.clear()


func teardown() -> void:
	r.free()


func test_initial_state() -> void:
	assert_eq(r.state, WorkoutRunner.State.READY)
	assert_eq(r.bias, 100)
	assert_true(r.erg_enabled)


func test_start_emits_first_segment_and_target() -> void:
	r.start()
	assert_eq(r.state, WorkoutRunner.State.RUNNING)
	assert_eq(segments, [0])
	assert_eq(targets, [int(round(0.45 * FTP))])  # 112 or 113


func test_ramp_target_changes_over_time() -> void:
	r.start()
	r.advance(300.0)
	assert_eq(r.current_target, int(round(0.575 * FTP)))
	assert_true(targets.size() >= 2)


func test_segment_boundaries_and_text_events() -> void:
	r.start()
	for i in 61:
		r.advance(10.0)  # to 610 s
	assert_eq(r.current_index, 1)
	assert_eq(r.current_target, int(round(1.06 * FTP)))
	assert_eq(messages.size(), 5)  # 4 warmup messages + "Rep 1"
	assert_true(messages[4].begins_with("Rep 1"))


func test_pause_freezes_time() -> void:
	r.start()
	r.advance(5.0)
	r.pause()
	r.advance(100.0)
	assert_near(r.elapsed, 5.0)
	assert_eq(r.state, WorkoutRunner.State.PAUSED)
	r.resume()
	r.advance(1.0)
	assert_near(r.elapsed, 6.0)


func test_skip_moves_to_next_segment_and_drops_its_messages() -> void:
	r.start()
	r.advance(20.0)          # past the 10 s warmup message
	assert_eq(messages.size(), 1)
	r.skip_segment()
	assert_eq(r.current_index, 1)
	assert_near(r.elapsed, 600.0)
	# Skipped warmup messages at 300/480/560 are dropped; "Rep 1" at 600 fires.
	assert_eq(messages.size(), 2)
	assert_true(messages[1].begins_with("Rep 1"))


func test_skip_while_paused_stays_paused() -> void:
	r.start()
	r.pause()
	r.skip_segment()
	assert_eq(r.state, WorkoutRunner.State.PAUSED)
	assert_eq(r.current_index, 1)


func test_bias_scales_target_and_clamps() -> void:
	r.start()
	r.skip_segment()  # into rep 1, 1.06 × FTP
	var base := int(round(1.06 * FTP))
	assert_eq(r.current_target, base)
	r.adjust_bias(10)
	assert_eq(r.current_target, int(round(1.06 * FTP * 1.10)))
	r.adjust_bias(1000)
	assert_eq(r.bias, WorkoutRunner.BIAS_MAX)
	r.adjust_bias(-1000)
	assert_eq(r.bias, WorkoutRunner.BIAS_MIN)


func test_erg_toggle() -> void:
	var seen: Array[bool] = []
	r.erg_changed.connect(func(e: bool): seen.append(e))
	r.set_erg(false)
	r.set_erg(false)
	r.set_erg(true)
	assert_eq(seen, [false, true])


func test_runs_to_completion() -> void:
	r.start()
	var total := r.workout.total_duration()
	var t := 0.0
	while t < total + 5.0:
		r.advance(1.0)
		t += 1.0
	assert_eq(r.state, WorkoutRunner.State.FINISHED)
	assert_eq(finished_with, [true])
	assert_eq(messages.size(), 13)
	assert_eq(segments.size(), 15)
	assert_near(r.elapsed, total)


func test_end_early() -> void:
	r.start()
	r.advance(30.0)
	r.end_early()
	assert_eq(r.state, WorkoutRunner.State.FINISHED)
	assert_eq(finished_with, [false])
	r.advance(10.0)
	assert_near(r.elapsed, 30.0)


func test_snapshot_fields() -> void:
	r.start()
	r.advance(100.0)
	var s := r.snapshot()
	assert_near(s.elapsed, 100.0)
	assert_near(s.remaining, r.workout.total_duration() - 100.0)
	assert_eq(s.segment_index, 0)
	assert_near(s.segment_remaining, 500.0)
	assert_eq(s.target_watts, r.current_target)


# --- auto-pause (R33) ---------------------------------------------------------

func test_start_with_zero_watts_waits_for_pedalling() -> void:
	r.report_power(0)
	r.start()
	assert_eq(r.state, WorkoutRunner.State.PAUSED)
	assert_true(r.auto_paused)
	assert_eq(r.elapsed, 0.0)
	assert_eq(segments, [0])              # the first target is already out to the trainer
	r.report_power(120)
	assert_eq(r.state, WorkoutRunner.State.RUNNING)
	assert_false(r.auto_paused)


func test_start_without_any_power_report_runs() -> void:
	r.start()                              # no trainer has spoken yet: nothing to pause on
	assert_eq(r.state, WorkoutRunner.State.RUNNING)
	r.check_auto_pause(10.0)
	assert_eq(r.state, WorkoutRunner.State.RUNNING)


func test_three_seconds_of_zero_watts_pauses() -> void:
	r.report_power(150)
	r.start()
	r.advance(20.0)
	r.report_power(0)
	r.check_auto_pause(2.9)
	assert_eq(r.state, WorkoutRunner.State.RUNNING)
	r.check_auto_pause(0.2)
	assert_eq(r.state, WorkoutRunner.State.PAUSED)
	assert_true(r.auto_paused)
	r.advance(60.0)                        # paused: the clock does not move
	assert_eq(r.elapsed, 20.0)
	r.report_power(90)
	assert_eq(r.state, WorkoutRunner.State.RUNNING)


func test_brief_zero_does_not_pause() -> void:
	r.report_power(150)
	r.start()
	r.report_power(0)
	r.check_auto_pause(2.0)
	r.report_power(150)
	r.check_auto_pause(2.0)
	assert_eq(r.state, WorkoutRunner.State.RUNNING)


func test_silent_trainer_counts_as_zero() -> void:
	r.report_power(150)
	r.start()
	for i in 9:
		r.check_auto_pause(1.0)            # 5 s stale, then 3 s counting
	assert_eq(r.state, WorkoutRunner.State.PAUSED)
	assert_true(r.auto_paused)


func test_manual_pause_is_not_resumed_by_pedalling() -> void:
	r.report_power(150)
	r.start()
	r.pause()
	assert_false(r.auto_paused)
	r.report_power(200)
	assert_eq(r.state, WorkoutRunner.State.PAUSED)
	r.resume()
	assert_eq(r.state, WorkoutRunner.State.RUNNING)


func test_auto_pause_off_never_pauses() -> void:
	r.auto_pause = false
	r.report_power(0)
	r.start()
	assert_eq(r.state, WorkoutRunner.State.RUNNING)
	r.check_auto_pause(30.0)
	assert_eq(r.state, WorkoutRunner.State.RUNNING)


func test_pedalling_starts_a_ready_workout() -> void:
	r.report_power(0)
	assert_eq(r.state, WorkoutRunner.State.READY)
	r.report_power(140)
	assert_eq(r.state, WorkoutRunner.State.RUNNING)


func test_no_auto_start_with_auto_pause_off() -> void:
	r.auto_pause = false
	r.report_power(140)
	assert_eq(r.state, WorkoutRunner.State.READY)


func test_complete_finishes_as_completed() -> void:
	r.start()
	r.advance(10.0)
	r.complete()
	assert_eq(r.state, WorkoutRunner.State.FINISHED)
	assert_eq(finished_with, [true])
	r.complete()
	assert_eq(finished_with, [true])                 # only once


# --- the clock, the recorder and the bike keep the same time ----------------------

## One frame as the ride runs it: the runner, then the bike, on the same delta
## (RideScene._process does the bike's half).
func _frame(delta: float, bike: RidePhysics, ridden: Array) -> void:
	r._process(delta)
	var paused := r.state != WorkoutRunner.State.RUNNING
	var v := bike.roll_out(delta * r.time_scale) if paused else bike.step(200.0, 0.0, delta * r.time_scale)
	ridden[0] += v * delta * r.time_scale


## Metres the samples add up to, as RideMetrics and the FIT file count them.
static func _recorded_metres(rec: RideRecorder) -> float:
	var m := 0.0
	for s in rec.samples:
		m += float(s.v) / 3.6
	return m


## A frame that really took 3 s (a scene loading, the window dragged) reaches
## _process as about 0.13 s: the engine shortens it. The clock on screen, the
## seconds in the ride file and the metres ridden must all still agree after
## it. (With the clock alone jumping by the real time, the file had
## fewer seconds than the screen showed, and the bike had not moved for them.)
func test_a_three_second_frame_keeps_clock_recorder_and_distance_together() -> void:
	var rec := RideRecorder.new()
	var bike := RidePhysics.new()
	bike.speed = RidePhysics.steady_speed(200.0, 0.0)
	rec.speed_fn = func() -> float: return bike.speed * 3.6
	rec.attach_runner(r)
	rec.on_power(200)
	r.auto_pause = false
	r.start()
	var ridden := [0.0]
	var given := 0.0                       # the frame time the engine handed out, summed
	for i in 300:                          # 5 s at 60 fps
		_frame(1.0 / 60.0, bike, ridden)
		given += 1.0 / 60.0
	OS.delay_msec(3000)                    # the hitch itself, in real time
	_frame(8.0 / 60.0, bike, ridden)       # what the engine hands out for it
	given += 8.0 / 60.0
	for i in 300:
		_frame(1.0 / 60.0, bike, ridden)
		given += 1.0 / 60.0
	assert_near(r.elapsed, given, 0.001, "the clock moved by the frame time, as the bike did")
	assert_eq(rec.samples.size(), int(floor(r.elapsed)) + 1, "one sample for every second the clock showed")
	for i in rec.samples.size():
		assert_eq(int(rec.samples[i].e), i, "no second missing from the file")
	# The file's distance is one speed reading a second: within one second's worth of the bike's.
	assert_near(_recorded_metres(rec), ridden[0], bike.speed * 1.05, "file and screen agree on the distance")
	assert_near(ridden[0], bike.speed * r.elapsed, 0.5, "and the bike rode for as long as the clock ran")
	rec.free()


## The same three in step through a pause, a Skip and a fast-forward.
func test_clock_recorder_and_distance_agree_through_pause_skip_and_fast_forward() -> void:
	var rec := RideRecorder.new()
	var bike := RidePhysics.new()
	bike.speed = RidePhysics.steady_speed(200.0, 0.0)
	var cruise := bike.speed
	rec.speed_fn = func() -> float: return bike.speed * 3.6
	rec.attach_runner(r)
	rec.on_power(200)
	r.auto_pause = false
	r.start()
	var ridden := [0.0]
	for i in 150:                          # 2.5 s ridden
		_frame(1.0 / 60.0, bike, ridden)
	r.pause()
	for i in 240:                          # 4 s paused: the bike rolls to a stop, no seconds pass
		_frame(1.0 / 60.0, bike, ridden)
	var at_pause := rec.samples.size()
	assert_eq(at_pause, 3, "seconds 0, 1 and 2")
	r.skip_segment()                       # Skip while paused: a jump, not a second ridden
	assert_eq(rec.samples.size(), at_pause, "a Skip while paused records nothing")
	assert_eq(r.state, WorkoutRunner.State.PAUSED)
	var jumped := r.elapsed
	r.resume()
	bike.speed = cruise
	r.time_scale = 20.0                    # dev fast-forward: clock and bike both 20 times as fast
	for i in 59:                           # just under 1 s of frames, just under 20 s of ride
		_frame(1.0 / 60.0, bike, ridden)
	r.time_scale = 1.0
	assert_near(r.elapsed - jumped, 59.0 / 3.0, 0.01)
	assert_eq(rec.samples.size(), at_pause + 20, "a sample for each of the 20 fast seconds")
	rec.free()
