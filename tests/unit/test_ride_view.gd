extends TestCase
## The realistic look's second and third person cameras.

const IN_TREE := true         # a camera only turns in the tree
const WAY := Vector3.BACK      # riding toward +z


func test_third_person_is_behind_and_looks_ahead() -> void:
	var s := HandheldCamera.view_spot("third", Vector3.ZERO, WAY)
	assert_true(s[0].z < -3.0, "behind the rider")
	assert_true(s[0].y > 1.5, "over their shoulder")
	assert_true((s[1] - s[0]).normalized().dot(WAY) > 0.9, "looking the way they ride")


func test_second_person_is_in_front_and_looks_back() -> void:
	var s := HandheldCamera.view_spot("second", Vector3.ZERO, WAY)
	assert_true(s[0].z > 3.0, "in front of the rider")
	assert_true((s[1] - s[0]).normalized().dot(WAY) < -0.9, "looking back at them")


func test_first_person_is_the_default() -> void:
	assert_eq(load("res://app/app.gd").RIDE_VIEWS[0], "first")


func test_side_is_beside_and_drone_is_above() -> void:
	for side: float in [1.0, -1.0]:
		var s := HandheldCamera.view_spot("side", Vector3.ZERO, WAY, side)
		assert_true(absf(s[0].x) > 3.0 and absf(s[0].z) < 0.1, "beside the rider")
		assert_true(s[0].x * WAY.cross(Vector3.UP).x * side > 0.0, "on the side asked for")
	var d := HandheldCamera.view_spot("drone", Vector3.ZERO, WAY)
	assert_true(d[0].y > 6.0 and d[0].z < -6.0, "high behind")


func test_the_side_view_leaves_a_hillside_by_way_of_behind() -> void:
	var c := HandheldCamera.new()
	(Engine.get_main_loop() as SceneTree).root.add_child(c)
	var right := WAY.cross(Vector3.UP).x
	var hill := [0.0]
	c.ground_height = func(x: float, _z: float) -> float: return maxf(x * right, 0.0) * hill[0]
	c.update_view("side", Vector3.ZERO, WAY, 1.0 / 60.0)
	assert_true(c.global_position.x * right > 3.0, "starts on the right")
	hill[0] = 1.0
	var ahead := -INF
	for i in 300:
		c.update_view("side", Vector3.ZERO, WAY, 1.0 / 60.0)
		ahead = maxf(ahead, c.global_position.z)
	assert_true(c.global_position.x * right < -3.0, "goes to the lower side")
	assert_true(ahead < 0.2, "never round the front")
	c.free()
