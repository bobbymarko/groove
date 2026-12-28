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


## The Library's cards and Today's suggestion read each workout once, not at
## every build of the page; each FTP asked for keeps its own.
func test_a_workout_is_read_once_for_its_card() -> void:
	var path := "res://workouts/threshold_3x10.zwo"
	var a := LibraryPage.shown_workout(path, 200)
	assert_true(a != null)
	assert_true(LibraryPage.shown_workout(path, 200) == a, "the same one again")
	var b := LibraryPage.shown_workout(path, 250)
	assert_true(b != a, "another FTP is another reading")
	assert_true(LibraryPage.shown_workout(path, 200) == a, "and does not push the first out")
	assert_true(LibraryPage.shown_workout("res://workouts/none.zwo", 200) == null)


## The ride's clocks past the hour read 1:15:00, not 75:00.
func test_ride_clock_past_the_hour() -> void:
	var ride: Control = load("res://ui/screens/ride_screen.gd").new()
	assert_eq(ride._fmt(59.2), "1:00")
	assert_eq(ride._fmt(3599.0), "59:59")
	assert_eq(ride._fmt(4500.0), "1:15:00")
	assert_eq(ride._fmt(3661.0), "1:01:01")
	ride.free()


## A workout file brought in under a name already kept sits beside it (it used
## to replace it without a word).
func test_free_path_keeps_both_files() -> void:
	var dir := "user://test_free_path"
	DirAccess.make_dir_recursive_absolute(dir)
	var first := dir.path_join("sweet spot.zwo")
	for f in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(f))
	assert_eq(App.free_path(first), first)
	FileAccess.open(first, FileAccess.WRITE).store_string("a")
	assert_eq(App.free_path(first), dir.path_join("sweet spot (2).zwo"))
	FileAccess.open(dir.path_join("sweet spot (2).zwo"), FileAccess.WRITE).store_string("b")
	assert_eq(App.free_path(first), dir.path_join("sweet spot (3).zwo"))
	assert_eq(FileAccess.get_file_as_string(first), "a")
	for f in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(f))
	DirAccess.remove_absolute(dir)


## Climbing is said in feet to a rider on miles (it stayed in metres).
func test_climb_follows_the_units() -> void:
	var was: String = App.units
	App.units = "imperial"
	assert_eq(App.climb_unit(), "FT")
	assert_eq(int(round(App.climb(1000.0))), 3281)
	App.units = "metric"
	assert_eq(App.climb_unit(), "M")
	assert_eq(int(round(App.climb(1000.0))), 1000)
	App.units = was
