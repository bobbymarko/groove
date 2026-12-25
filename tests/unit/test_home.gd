extends TestCase
## Home's own rules (R53): what is suggested, how rides fall into weeks, what
## the Library's filter lets through.


func _w(path: String) -> Workout:
	return WorkoutLoader.load_file(path, 200)


func test_main_set_is_the_work_not_the_warmup() -> void:
	assert_eq(WorkoutSummary.main_set(_w("res://workouts/threshold_3x10.zwo"), 200).left(3), "3 ×")
	var spin := ""
	for f in DirAccess.get_files_at("res://workouts"):
		if f.contains("recovery"):
			spin = WorkoutSummary.main_set(_w("res://workouts/" + f), 200)
	assert_true(spin.contains(" at ") and not spin.contains("up to"), spin)


func test_suggestion() -> void:
	var files: Array[String] = []
	for f in DirAccess.get_files_at("res://workouts"):
		if f.ends_with(".zwo"):
			files.append("res://workouts/" + f)
	var easy := TodayPage.suggestion(files, true)
	for f in files:
		if not f.contains("ramp_test"):
			assert_true(TodayPage._load(easy) <= TodayPage._load(f), "the easiest on a rest day, not " + easy)
	assert_true(not TodayPage.suggestion(files, false).contains("ramp_test"), "never the test")
	assert_eq(TodayPage.suggestion([] as Array[String], true), "")


func test_weeks() -> void:
	var day := HistoryPage.local_day(int(Time.get_unix_time_from_datetime_string("2026-12-25T12:00:00")), 0)   # a Friday
	var mon := HistoryPage.monday(day)
	assert_eq(Time.get_date_string_from_unix_time(mon * 86400), "2026-12-21")
	assert_eq(HistoryPage.monday(mon), mon)
	assert_eq(HistoryPage.monday(mon - 1), mon - 7)
	assert_eq(HistoryPage.week_label(mon, day), "This week")
	assert_eq(HistoryPage.week_label(mon - 7, day), "Last week")
	assert_eq(HistoryPage.week_label(mon - 14, day), "7 Dec")
	# Late evening west of Greenwich is still that day.
	assert_eq(HistoryPage.local_day(int(Time.get_unix_time_from_datetime_string("2026-12-26T03:00:00")), -360), day)


func test_filter() -> void:
	assert_true(LibraryPage.passes(29.0, false, 1, 0) and not LibraryPage.passes(30.0, false, 1, 0))
	assert_true(LibraryPage.passes(60.0, false, 2, 0) and not LibraryPage.passes(60.0, false, 3, 0))
	assert_true(LibraryPage.passes(45.0, true, 0, 1) and not LibraryPage.passes(45.0, false, 0, 1))
	assert_true(LibraryPage.passes(45.0, false, 0, 2) and not LibraryPage.passes(45.0, true, 0, 2))


func test_counts() -> void:
	assert_eq(ServerPeek.count_text(2, 3), "2 riding")
	assert_eq(ServerPeek.count_text(0, 1), "1 here")
	assert_eq(ServerPeek.count_text(0, 0), "")


func test_every_scenery_has_a_picture_and_a_backdrop() -> void:
	for id: String in ScenePreset.PRESETS:
		assert_true(RidePlace.picture(id) != null, "no picture of " + id)
		assert_eq(MenuBackdrop.card_for(id).preset, id)
