extends TestCase
## The cloud panorama's layout and which tiles it marches (R43; RealClouds).


func test_elevation_runs_from_under_the_horizon_to_straight_up() -> void:
	assert_near(RealClouds.elevation(1.0), RealClouds.PANO_LOW, 1e-5)
	assert_near(RealClouds.elevation(0.0), PI * 0.5, 1e-5)
	var last := RealClouds.elevation(1.0)
	for k in range(1, 11):
		var e := RealClouds.elevation(1.0 - k / 10.0)
		assert_true(e > last)
		last = e


func test_rows_are_packed_toward_the_horizon() -> void:
	var rows := float(RealClouds.SIZE.y)
	var near_horizon := RealClouds.elevation((rows - 100.0) / rows) - RealClouds.elevation((rows - 99.0) / rows)
	var overhead := RealClouds.elevation(1.0 / rows) - RealClouds.elevation(2.0 / rows)
	assert_true(near_horizon < overhead * 0.7)


func test_the_stalest_tiles_go_first_and_tiles_in_view_sooner() -> void:
	var age := PackedFloat32Array([10.0, 3.0, 50.0, 2.0, 7.0])
	var seen := PackedByteArray([0, 1, 0, 1, 0])
	# Scores: 10, 24, 50, 16, 7.
	assert_eq(RealClouds.choose(age, seen, 3), [2, 1, 3] as Array[int])
	assert_eq(RealClouds.choose(age, seen, 1), [2] as Array[int])


func test_tiles_in_view_are_marched_far_more_often() -> void:
	var n := 128
	var age := PackedFloat32Array()
	var seen := PackedByteArray()
	var count := PackedInt32Array()
	age.resize(n)
	seen.resize(n)
	count.resize(n)
	for i in 28:
		seen[i] = 1
	for f in 2000:
		for i in n:
			age[i] += 1.0
		for i in RealClouds.choose(age, seen, RealClouds.PER_FRAME):
			age[i] = 0.0
			count[i] += 1
	# Every tile is marched, those in view at least five times as often.
	for i in n:
		assert_true(count[i] > 0)
	assert_true(count[0] > 5 * count[n - 1])



func test_the_sky_is_told_only_what_moved_enough_to_see() -> void:
	assert_true(RealLook.sky_moved(null, 0.5, 0.002))                      # never sent
	assert_false(RealLook.sky_moved(0.5, 0.5, 0.002))
	assert_false(RealLook.sky_moved(0.5, 0.501, 0.002))
	assert_true(RealLook.sky_moved(0.5, 0.503, 0.002))
	assert_true(RealLook.sky_moved(0.001, 0.0, 0.002))                     # fading out: all the way off
	assert_false(RealLook.sky_moved(0.0, 0.0, 0.002))
	assert_false(RealLook.sky_moved(Vector3(0, 0.25, 0), Vector3(0.005, 0.25, 0), 0.01))
	assert_true(RealLook.sky_moved(Vector3(0, 0.25, 0), Vector3(0, 0.27, 0), 0.01))   # 20 m higher
	assert_true(RealLook.sky_moved(32, 48, 0.002))                         # anything else: changed at all
	assert_false(RealLook.sky_moved(48, 48, 0.002))
	assert_true(RealLook.sky_moved(Color.RED, Color.BLUE, 0.002))


func test_with_no_camera_the_clouds_still_march_a_few_tiles_a_frame() -> void:
	var c := RealClouds.new()
	c.update(null)                     # the first frame marches them all
	c.update(null)
	var shown := 0
	for r in c._rects:
		shown += int(r.visible)
	assert_eq(shown, RealClouds.PER_FRAME)
	c.free()
