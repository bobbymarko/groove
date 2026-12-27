extends TestCase
## The realistic look's second and third person cameras.

const WAY := Vector3.BACK      # riding toward +z


func test_third_person_is_behind_and_looks_ahead() -> void:
	var s := HandheldCamera.chase_spot(Vector3.ZERO, WAY, false)
	assert_true(s[0].z < -3.0, "behind the rider")
	assert_true(s[0].y > 1.5, "over their shoulder")
	assert_true((s[1] - s[0]).normalized().dot(WAY) > 0.9, "looking the way they ride")


func test_second_person_is_in_front_and_looks_back() -> void:
	var s := HandheldCamera.chase_spot(Vector3.ZERO, WAY, true)
	assert_true(s[0].z > 3.0, "in front of the rider")
	assert_true((s[1] - s[0]).normalized().dot(WAY) < -0.9, "looking back at them")


func test_first_person_is_the_default() -> void:
	assert_eq(load("res://app/app.gd").RIDE_VIEWS[0], "first")
