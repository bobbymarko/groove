extends TestCase


## The game's own bikes stand on both tyres, their own length, with the saddle where riders sit.
func test_made_bikes_stand_on_the_ground() -> void:
	for bike: String in Rider.MADE:
		var r := Rider.new()
		r.look = CharacterLook.default_look()
		r.look.bike = bike
		r._ready()
		for w: MeshInstance3D in [r._front_wheel, r._rear_wheel]:
			assert_near(BikeTrainer._hub(r, w).y - BikeTrainer._radius(w), 0.0, 0.006, "%s on the ground" % w.name)
		assert_near(BikeTrainer._hub(r, r._front_wheel).z - BikeTrainer._hub(r, r._rear_wheel).z, r._wheelbase, 0.001, "its wheelbase")
		assert_near((r.find_child("Saddle", true, false) as Node3D).position.y, Rider.SADDLE_TOP - r._saddle_drop(), 0.001, "saddle height")
		r.free()


## Riding forward (+Z), the tops of the wheels roll forward, on both bikes.


func test_wheels_roll_forward() -> void:
	for bike: String in ["hardtail", "packer", "gravel", "city", "fat", "bmx"]:
		var r := Rider.new()
		r.look = {"bike": bike}
		r._ready()          # the tree is not running yet, so nothing else calls it
		for wheel: Node3D in [r._front_wheel, r._rear_wheel]:
			var top: Vector3 = wheel.basis.inverse() * Vector3.UP
			r._roll_wheels(0.05)
			assert_true((wheel.basis * top).z > 0.0, "wheel top moves forward (%s)" % bike)
		r.free()


func test_on_a_trainer_only_the_back_wheel_turns() -> void:
	for bike: String in ["hardtail", "packer", "gravel", "city", "fat", "bmx"]:
		var r := Rider.new()
		r.look = {"bike": bike}
		r._ready()
		var t := BikeTrainer.fit(r)
		var front := r._front_wheel.basis
		var rear := r._rear_wheel.basis
		r._roll_wheels(0.05)
		assert_true(r._front_wheel.basis.is_equal_approx(front), "front wheel still (%s)" % bike)
		assert_false(r._rear_wheel.basis.is_equal_approx(rear), "back wheel turns (%s)" % bike)
		assert_true(t.axle.y - t.tyre_r > 0.02, "back tyre off the ground (%s)" % bike)
		var hub := r.transform * BikeTrainer._hub(r, r._front_wheel)
		assert_near(hub.y - BikeTrainer._radius(r._front_wheel), 0.0, 0.002, "front tyre on the ground (%s)" % bike)
		assert_true((r.transform * t.transform).is_equal_approx(Transform3D()), "trainer level (%s)" % bike)
		assert_near(t.tyre_r, r._wheel_r, 0.02, "tyre measured (%s)" % bike)
		assert_near(t.axle.distance_to(t.roller), t.tyre_r + BikeTrainer.ROLLER_R, 0.005, "tyre on the roller (%s)" % bike)
		r.free()


## Their chains: joined up at every step, its lower run moving to the back and a
## whole number of steps bringing it round to where it was.
func test_the_chain_moves_with_the_cranks() -> void:
	for bike: String in Rider.MADE:
		var r := Rider.new()
		r.look = CharacterLook.default_look()
		r.look.bike = bike
		r._ready()
		assert_eq(r._links.size(), 2, "both kinds of link")
		var was := r._links[0].multimesh
		r.crank_angle += TAU / float(r._chain.teeth)
		r._move_chain()
		assert_true(r._links[0].multimesh != was, "a tooth on, the links have moved")
		var steps := int(r._chain.sub) * 2
		var before := Rider.chain_links(r._chain, 0, 0)
		for step in steps + 1:
			var outer := Rider.chain_links(r._chain, 0, step)
			var inner := Rider.chain_links(r._chain, 1, step)
			for n in outer.size():
				var gap := outer[n].origin.distance_to(inner[n].origin)
				assert_true(gap > 0.010 and gap < 0.0135, "link %d is %.4f m from the next" % [n, gap])
				if step == 1 and outer[n].origin.y < 0.22:
					assert_true(outer[n].origin.z < before[n].origin.z + 0.0001 or outer[n].origin.z < -0.33, "the lower run goes back")
			if step == steps:
				assert_near(outer[0].origin.distance_to(before[1].origin), 0.0, 0.0001, "round to the next of its kind")
		r.free()
