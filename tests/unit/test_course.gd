extends TestCase
## Courses made for a workout (prototype): hard blocks climb mountains, the
## road never runs into itself, its grades stay rideable and water lies below it.


func _course(file: String) -> Route:
	var w := WorkoutLoader.load_file("res://workouts/%s" % file, 250)
	return Course.make(w, 250.0, 85.0)


func test_hard_blocks_climb() -> void:
	var w := WorkoutLoader.load_file("res://workouts/threshold_3x10.zwo", 250)
	var plan := Course.plan_for(w, 250.0, 85.0)
	var hills := plan.filter(func(b: Dictionary) -> bool: return b.kind == "mountain")
	assert_true(hills.size() >= 1, "threshold 3x10 climbs: %s" % [plan.map(func(b: Dictionary) -> String: return "%s %.0f" % [b.kind, b.len])])
	var easy := Course.plan_for(WorkoutLoader.load_file("res://workouts/recovery_spin_30.zwo", 250), 250.0, 85.0)
	assert_eq(easy.filter(func(b: Dictionary) -> bool: return b.kind == "mountain").size(), 0, "a recovery spin stays in the valley")


func test_the_road_is_rideable() -> void:
	for file in ["threshold_3x10.zwo", "sweet_spot_2x20.zwo", "vo2_5x4.zwo", "endurance_60.zwo"]:
		var r := _course(file)
		var land := r.land as CourseLand
		var rt := RouteTrail.new(r, r.frame, land, r.land_cover)
		var steep := 0.0
		var at := 0.0
		var z := 0.0
		while z < r.length - 50.0:
			var g := absf(rt.grade_at(z + rt.start))
			if g > steep:
				steep = g
				at = z
			z += 10.0
		print("[course] %s: %.1f km, %d mountains, %d lakes, %d rivers, %d bridges, climb %.0f m, steepest %.1f %% at %.0f" % [file, r.length / 1000.0,
			land.mountains.size(), land.lakes.size(), land.rivers.size(), rt.bridges.size(), r.climb, steep, at])
		for b in rt.bridges:
			print("[course]   bridge %.0f-%.0f" % [b.from, b.to])
		for l in land.lakes:
			print("[course]   lake r %.0f" % l.r)
		assert_true(steep < 18.0, "%s: %.1f %% at %.0f m" % [file, steep, at])
		# Never back onto itself: points far apart along the road stay apart on the ground.
		var pts := PackedVector2Array()
		var dd := 0.0
		while dd < r.length:
			pts.append(r.frame.to_local(r.latlon_at(dd)))
			dd += 10.0
		var close := INF
		var where := Vector2.ZERO
		for i in pts.size():
			for j in range(i + 25, pts.size(), 1):
				var q := pts[i].distance_squared_to(pts[j])
				if q < close:
					close = q
					where = Vector2(i * 10.0, j * 10.0)
		assert_true(sqrt(close) > 14.0, "%s: the road passes %.1f m from itself (%.0f m and %.0f m along)" % [file, sqrt(close), where.x, where.y])
		# Lakes lie below the road beside them.
		for l in land.lakes:
			for p in pts:
				if p.distance_to(l.c) < float(l.r) * 1.4 + 60.0:
					assert_true(land.height(p.x, p.y) > float(l.level) + 1.0, "%s: road under a lake's level" % file)
					break


## Ridden at its targets with the ride's own physics, the climb starts as the
## first hard block does and the summit comes as the last one ends.
func test_climbs_meet_the_intervals() -> void:
	for file in ["threshold_3x10.zwo", "vo2_5x4.zwo", "sweet_spot_2x20.zwo"]:
		var w := WorkoutLoader.load_file("res://workouts/%s" % file, 250)
		var c := Course.build(w, 250.0, 85.0)
		var rt := RouteTrail.new(c.route, c.route.frame, c.land, c.route.land_cover)
		var ph := RidePhysics.new()
		ph.grade_effect = 1.0
		ph.crr = RidePhysics.GRAVEL_CRR
		ph.cda = RidePhysics.GRAVEL_CDA
		ph.mass = 85.0
		var first_hard := -1.0
		var last_hard := -1.0
		for i in w.segments.size():
			var s := w.segments[i]
			if s.has_target() and (s.power_low + s.power_high) * 0.5 >= Course.HARD:
				if first_hard < 0.0:
					first_hard = w.segment_start(i)
				last_hard = w.segment_end(i)
		var climb := -1.0
		var summit := -1.0
		for m in c.marks:
			if m.what == "climb" and climb < 0.0:
				climb = m.at
			if m.what == "summit":
				summit = m.at
		var z := 0.0
		var at_first := 0.0
		var at_last := 0.0
		var t := 0.0
		while t < last_hard + 1.0:
			if t <= first_hard:
				at_first = z
			at_last = z
			var p := w.target_fraction_at(t) * 250.0
			z += ph.step(p, rt.grade_at(z + rt.start), 0.5) * 0.5
			t += 0.5
		print("[course] %s: climb at %.0f m, reached %.0f; summit at %.0f m, reached %.0f" % [file, climb, at_first, summit, at_last])
		# Skipping to a block puts the rider where the plan has them then.
		var skip_first := Course.distance_at(c.route, w, first_hard, 250.0, 85.0)
		var skip_last := Course.distance_at(c.route, w, last_hard, 250.0, 85.0)
		print("[course] %s: skipping lands at %.0f m and %.0f m" % [file, skip_first, skip_last])
		assert_true(absf(skip_first - climb) < 400.0, "%s: a skip to the first hard block lands %.0f m from the climb" % [file, skip_first - climb])
		assert_true(absf(skip_last - summit) < 0.12 * summit, "%s: a skip past the last hard block lands %.0f m from the summit" % [file, skip_last - summit])
		assert_true(absf(at_first - climb) < 400.0, "%s: the climb starts %.0f m from the first hard block" % [file, at_first - climb])
		assert_true(absf(at_last - summit) < 0.12 * summit, "%s: the summit is %.0f m from the last hard block's end" % [file, at_last - summit])


func test_asking_again_gives_the_same_course_in_its_own_copy() -> void:
	var w := WorkoutLoader.load_file("res://workouts/vo2_5x4.zwo", 250)
	var a := Course.make(w, 250.0, 85.0, "summer")
	var b := Course.make(w, 250.0, 85.0, "autumn")
	assert_true(a != b)
	assert_eq(a.lats, b.lats)
	assert_near(a.length, b.length, 0.001)
	assert_eq(a.biomes[0].id, "summer")            # the second ask did not repaint the first
	assert_eq(b.biomes[0].id, "autumn")
	var harder := Course.make(w, 330.0, 85.0, "summer")
	assert_eq(harder.biomes[0].id, "summer")
	assert_true(Course.plan_for(w, 330.0, 85.0) == Course.plan_for(w, 250.0, 85.0) or harder.lats != a.lats, "another rider's climbs are laid afresh")

