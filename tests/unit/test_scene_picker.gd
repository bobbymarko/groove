extends TestCase
## The full-screen scene picker (ScenePicker): which scenes it offers.


func test_offers_the_scenes_it_knows() -> void:
	assert_true(ScenePicker.offered("coast"))
	assert_true(ScenePicker.offered("summer"))
	assert_false(ScenePicker.offered("nowhere"))


func test_every_scene_has_a_name_for_the_bar() -> void:
	for id: String in ScenePreset.ORDER:
		assert_true(str(ScenePreset.get_preset(id).get("name", "")) != "", id)


## F speeds the ride up on the simulator, never with a real trainer.
func test_speeding_up_is_for_the_simulator() -> void:
	var sim := SimulatedTrainer.new()
	var screen: GDScript = load("res://ui/screens/ride_screen.gd")
	assert_true(screen.can_speed_up(sim))
	var real := Trainer.new()
	assert_false(screen.can_speed_up(real))
	assert_false(screen.can_speed_up(null))
	sim.free()
