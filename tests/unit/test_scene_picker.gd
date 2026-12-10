extends TestCase
## The full-screen scene picker (ScenePicker): which scenes it offers in each look.


func test_coasts_only_in_the_realistic_look() -> void:
	var was: String = App.look_mode
	App.look_mode = "real"
	assert_true(ScenePicker.offered("coast"), "the realistic look draws the sea")
	App.look_mode = "16bit"
	assert_false(ScenePicker.offered("coast"), "the pixel look has no sea")
	assert_true(ScenePicker.offered("summer"))
	assert_false(ScenePicker.offered("nowhere"))
	App.look_mode = was


func test_every_scene_has_a_name_for_the_bar() -> void:
	for id: String in ScenePreset.ORDER:
		assert_true(str(ScenePreset.get_preset(id).get("name", "")) != "", id)
