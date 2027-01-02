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


func test_orbit_starts_behind_and_goes_where_it_is_dragged() -> void:
	var s := HandheldCamera.orbit_spot(Vector3.ZERO, WAY, 0.0, 0.3, 5.0)
	assert_true(s[0].z < -4.0 and s[0].y > 1.0, "behind and a little above")
	assert_true(is_equal_approx((s[0] - s[1]).length(), 5.0), "as far off as asked")
	var front := HandheldCamera.orbit_spot(Vector3.ZERO, WAY, PI, 0.0, 5.0)
	assert_true(front[0].z > 4.0, "half way round is in front")
	var c := HandheldCamera.new()
	c.orbit_drag(Vector2(-100.0, 0.0))
	var right := WAY.cross(Vector3.UP).x
	assert_true(HandheldCamera.orbit_spot(Vector3.ZERO, WAY, c.orbit_turn, 0.0, 5.0)[0].x * right > 0.0, "dragging left brings the camera round to the right")
	c.orbit_drag(Vector2(0.0, 100000.0))
	assert_eq(c.orbit_tip, HandheldCamera.ORBIT_HIGH)
	c.orbit_drag(Vector2(0.0, -100000.0))
	assert_eq(c.orbit_tip, HandheldCamera.ORBIT_LOW)
	c.free()


func test_first_person_looks_round_and_back_ahead() -> void:
	var c := HandheldCamera.new()
	(Engine.get_main_loop() as SceneTree).root.add_child(c)
	c.update_fpv(Vector3.UP, WAY, 1.0)
	assert_true((-c.global_basis.z).dot(WAY) > 0.99, "ahead to begin with")
	c.look_drag(Vector2(0.0, -100000.0))
	c.update_fpv(Vector3.UP, WAY, 1.0)
	assert_true((-c.global_basis.z).y < -0.9, "dragged up: the view comes down to the pedals")
	assert_true(absf(c.global_basis.x.y) < 0.001, "and never rolls")
	c.look_forward()
	c.look_drag(Vector2(100000.0, 0.0))
	c.update_fpv(Vector3.UP, WAY, 1.0)
	assert_true((-c.global_basis.z).dot(WAY) < 0.0, "dragged across: looking behind")
	c.look_forward()
	c.update_fpv(Vector3.UP, WAY, 1.0)
	assert_true((-c.global_basis.z).dot(WAY) > 0.99, "ahead again")
	c.free()


func test_orbit_zooms_between_its_ends() -> void:
	var c := HandheldCamera.new()
	var was := c.orbit_reach
	c.orbit_zoom(1.0)
	assert_true(c.orbit_reach < was, "a step in is nearer")
	c.orbit_zoom(1000.0)
	assert_eq(c.orbit_reach, HandheldCamera.ORBIT_NEAR)
	c.orbit_zoom(-1000.0)
	assert_eq(c.orbit_reach, HandheldCamera.ORBIT_FAR)
	c.free()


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
