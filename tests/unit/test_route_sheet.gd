extends TestCase
## The route's side sheet (RouteSheet): what the rider chose on it stays chosen
## when the sheet builds itself again.

const IN_TREE := true            ## the sheet slides in on a tween, and builds itself in _ready
const GPX := "res://tests/fixtures/sample.gpx"


func test_the_workout_picked_survives_a_rebuild() -> void:
	var root: Window = (Engine.get_main_loop() as SceneTree).root
	var sheet := RouteSheet.new()
	root.add_child(sheet)                 # (in the tree: the sheet slides in on a tween)
	sheet.open(GPX)
	assert_true(sheet.is_open(), "the sheet opened on the route")
	assert_true(sheet._workout_files.size() >= 3, "workouts to choose from")
	var last := sheet._workout_files.size() - 1
	sheet._workout_pick.select(last)
	var picked: String = sheet._workout_files[last]
	var before := sheet._workout_pick
	# The scenery lookup finishing does this (and so does "Look up again").
	App.route_scenery_ready.emit(GPX)
	assert_true(sheet._workout_pick != before, "the sheet was built again")
	assert_eq(sheet._workout_pick.selected, last)
	assert_eq(sheet._workout_files[sheet._workout_pick.selected], picked)
	# Another route's lookup is not this sheet's business.
	App.route_scenery_ready.emit("user://routes/another.gpx")
	assert_eq(sheet._workout_pick.selected, last)
	root.remove_child(sheet)
	sheet.free()
