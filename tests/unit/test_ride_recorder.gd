extends TestCase

var rec: RideRecorder


func setup() -> void:
	RideRecorder.RIDES_DIR = "user://test-rides"     # never the folder real rides are in
	rec = RideRecorder.new()


func teardown() -> void:
	if rec.ride_id != "":
		DirAccess.remove_absolute(ProjectSettings.globalize_path(rec.journal_path()))
	rec.free()
	RideRecorder.RIDES_DIR = "user://rides"


## The summary and Recent rides show the rider's own clock, not UTC's (0.0.17
## showed an 8:43 pm ride in Chicago as 02:43 the next day).
func test_started_text_is_local_time() -> void:
	var t := 1797820980                      # 2026-12-21 02:43 UTC
	assert_eq(RideRecorder.started_text(t, 0), "2026-12-21 02:43")
	assert_eq(RideRecorder.started_text(t, -360), "2026-12-20 20:43", "Chicago in winter: UTC-6, the day before")
	assert_eq(RideRecorder.started_text(t, 60), "2026-12-21 03:43", "Paris in winter: UTC+1")
	assert_eq(RideRecorder.started_text(t, 330), "2026-12-21 08:13", "India: half-hour offsets too")


func test_journal_roundtrip() -> void:
	rec.begin("Test workout", 250, 1756800000)
	rec.on_power(200)
	rec.on_cadence(90)
	rec.on_heart_rate(140)
	rec.on_speed(30.0)
	for i in 5:
		rec.record_sample(float(i), 1756800000 + i)
	rec.finish(true, 1756800005)
	var j := RideRecorder.load_journal(rec.journal_path())
	assert_eq(j.meta.workout, "Test workout")
	assert_eq(int(j.meta.ftp), 250)
	assert_eq(j.samples.size(), 5)
	assert_eq(int(j.samples[2].p), 200)
	assert_eq(int(j.samples[2].t), 1756800002)
	assert_true(j.has("end"))
	assert_true(bool(j.end.completed))


func test_unfinished_journal_is_detected_and_readable() -> void:
	rec.begin("Crash test", 200, 1756800000)
	rec.on_power(150)
	for i in 3:
		rec.record_sample(float(i), 1756800000 + i)
	# No finish(): simulate a crash. Data must already be on disk.
	var j := RideRecorder.load_journal(rec.journal_path())
	assert_eq(j.samples.size(), 3)
	assert_true(not j.has("end"))
	assert_true(rec.journal_path() in RideRecorder.unfinished_journals())
	rec.finish(false)


func test_tick_samples_once_per_second_only_while_running() -> void:
	rec.begin("Tick", 200)
	var running := {"state": WorkoutRunner.State.RUNNING, "elapsed": 0.0}
	for e in [0.0, 0.3, 0.9, 1.0, 1.5, 2.2]:
		running.elapsed = e
		rec._on_tick(running)
	assert_eq(rec.samples.size(), 3)   # seconds 0, 1, 2
	rec._on_tick({"state": WorkoutRunner.State.PAUSED, "elapsed": 3.0})
	assert_eq(rec.samples.size(), 3)
	rec.finish(false)


func test_samples_carry_the_cadence_target() -> void:
	rec.begin("C", 200, 1800000000)
	rec.on_cadence(93)
	var a := rec.record_sample(0.0, 1800000000)
	assert_false(a.has("ct"), "no target, no field")
	rec.set_cadence_target(95)
	var b := rec.record_sample(1.0, 1800000001)
	assert_eq(int(b.ct), 95)
	assert_eq(int(b.c), 93)


## A finished workout's last tick lands on its final second: an hour is 3,600 samples, not 3,601.
func test_the_end_of_a_workout_is_not_one_more_second() -> void:
	rec.begin("End", 200)
	for e in [0.0, 1.0, 2.0]:
		rec._on_tick({"state": WorkoutRunner.State.RUNNING, "elapsed": e, "remaining": 3.0 - e})
	rec._on_tick({"state": WorkoutRunner.State.RUNNING, "elapsed": 3.0, "remaining": 0.0})
	assert_eq(rec.samples.size(), 3)
	rec.finish(true)


## Home asks for unfinished journals on every visit; a finished one is told by its last line.
func test_finished_journals_are_not_unfinished() -> void:
	rec.begin("Done", 200, 1756800000)
	for i in 400:
		rec.record_sample(float(i), 1756800000 + i)
	assert_true(rec.journal_path() in RideRecorder.unfinished_journals(), "still going")
	assert_false(RideRecorder._ends_cleanly(rec.journal_path()))
	rec.finish(true, 1756800400)
	assert_true(RideRecorder._ends_cleanly(rec.journal_path()))
	assert_false(rec.journal_path() in RideRecorder.unfinished_journals())
	# As Home's recovery writes it, with one more key.
	var f := FileAccess.open(rec.journal_path(), FileAccess.WRITE)
	f.store_line(JSON.stringify({"meta": rec.meta}))
	f.store_line(JSON.stringify({"s": {"t": 1, "p": 100}}))
	f.store_line(JSON.stringify({"end": {"ended_at": 1, "completed": false, "recovered": true}}))
	f.close()
	assert_true(RideRecorder._ends_cleanly(rec.journal_path()))
	assert_false(RideRecorder._ends_cleanly("user://test-rides/not-there.jsonl"))
