extends TestCase


func test_steady_speed_orders() -> void:
	var flat_200 := RidePhysics.steady_speed(200.0, 0.0)
	var flat_300 := RidePhysics.steady_speed(300.0, 0.0)
	var climb_200 := RidePhysics.steady_speed(200.0, 14.0)
	assert_true(flat_300 > flat_200)
	# Visual grade must not change speed (GRADE_EFFECT 0) so hills stay in step with intervals.
	assert_near(climb_200, flat_200, 0.01)
	assert_true(flat_200 > 4.5 and flat_200 < 7.0, "flat 200 W = %f m/s" % flat_200)   # ~16–25 km/h on snow


func test_step_converges_and_coasts() -> void:
	var p := RidePhysics.new()
	for i in 600:
		p.step(250.0, 0.0, 0.1)
	assert_near(p.speed, RidePhysics.steady_speed(250.0, 0.0), 0.2)
	var v := p.speed
	p.step(0.0, 0.0, 1.0)
	assert_true(p.speed < v)
	for i in 300:
		p.step(0.0, 8.0, 1.0)
	assert_eq(p.speed, RidePhysics.MIN_SPEED)


func test_paused_rolls_to_a_stop() -> void:
	var p := RidePhysics.new()
	p.speed = 7.0
	var went := 0.0
	for i in 40:
		went += p.roll_out(0.1) * 0.1
	assert_eq(p.speed, 0.0)
	assert_true(went > 5.0 and went < 15.0, "rolled %.1f m" % went)


func test_not_riding_can_stop() -> void:
	var p := RidePhysics.new()
	for i in 200:
		p.step(0.0, 0.0, 1.0, false)
	assert_near(p.speed, 0.0, 0.01)


func test_free_ride_feels_the_hill() -> void:
	var p := RidePhysics.new()
	p.grade_effect = 1.0
	p.crr = 0.008
	p.cda = 0.4
	for i in 600:
		p.step(220.0, 0.0, 0.1)
	var flat := p.speed
	for i in 600:
		p.step(220.0, 8.0, 0.1)
	var climb := p.speed
	assert_true(flat > 8.0 and flat < 11.0, "flat %.1f m/s" % flat)     # ~30-38 km/h on gravel
	assert_true(climb < flat * 0.5, "climb %.1f vs %.1f" % [climb, flat])
	var q := RidePhysics.new()
	for i in 600:
		q.step(220.0, 8.0, 0.1)
	assert_near(q.speed, RidePhysics.steady_speed(220.0, 0.0), 0.2)    # off a route: hills are scenery


func test_few_watts_creep_up_a_wall() -> void:
	var p := RidePhysics.new()
	p.grade_effect = 1.0
	p.crr = 0.008
	p.cda = 0.4
	for i in 600:
		p.step(60.0, 20.0, 0.1)
	assert_true(p.speed > 0.2 and p.speed < 0.5, "%.2f m/s" % p.speed)
	for i in 100:
		p.step(0.0, 20.0, 0.1)
	assert_near(p.speed, 0.0, 0.01, "no watts, no climbing")


func test_a_workout_on_a_mountain_gets_as_far_as_its_watts() -> void:
	var r := RouteLibrary.load_route("res://assets/routes/mount-rainier/route.gpx")
	var w := WorkoutLoader.load_file("res://workouts/threshold_3x10.zwo", 200)
	var far := {}
	for ftp: float in [150.0, 300.0]:
		far[ftp] = Course.distance_at(r, w, w.total_duration(), ftp, 94.0)
	assert_true(far[150.0] < 7000.0, "150 W FTP is still climbing: %.0f m" % far[150.0])
	assert_true(far[300.0] > far[150.0] * 1.5, "twice the watts go much further: %.0f m" % far[300.0])


func test_past_the_end_the_estimate_carries_on() -> void:
	var r := RouteLibrary.load_route("res://assets/routes/angels-landing/route.gpx")
	var w := WorkoutLoader.load_file("res://workouts/endurance_60.zwo", 300)
	assert_near(Course.distance_at(r, w, w.total_duration(), 300.0, 94.0), r.length, 0.1)
	assert_true(Course.distance_at(r, w, w.total_duration(), 300.0, 94.0, true, true) > r.length + 500.0)


func test_past_the_end_is_level_off_the_true_map() -> void:
	var r := RouteLibrary.load_route("res://assets/routes/angels-landing/route.gpx")
	var w := WorkoutLoader.load_file("res://workouts/endurance_60.zwo", 300)
	assert_true(RideScene.on_true_map(r, "real"))
	assert_false(RideScene.on_true_map(r, "16bit"), "the pixel look has no true map")
	var t := w.total_duration()
	var hills := Course.distance_at(r, w, t, 300.0, 94.0, true, true)
	var level := Course.distance_at(r, w, t, 300.0, 94.0, true, true, true)
	assert_true(level > hills + 100.0, "level %.0f m, hills %.0f m" % [level, hills])
	# Before the end it is the same ride.
	assert_near(Course.distance_at(r, w, 300.0, 300.0, 94.0, true, true, true), Course.distance_at(r, w, 300.0, 300.0, 94.0), 0.1)


func test_a_route_with_no_length_goes_nowhere() -> void:
	var w := WorkoutLoader.load_file("res://workouts/endurance_60.zwo", 200)
	assert_near(Course.distance_at(Route.new(), w, 600.0, 200.0, 94.0, true, true), 0.0, 0.01)
