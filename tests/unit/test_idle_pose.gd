extends TestCase
## Standing about at camp (IdlePose): the feet stay where they stand and
## nothing jumps, all the way round the loop, on both bodies.

const IN_TREE := true


func test_feet_planted_and_no_jumps() -> void:
	for body: String in CharacterLook.bodies():
		var look := CharacterLook.default_look()
		look.body = body
		var who := MhCharacter.new()
		assert_true(who.build(look), body)
		(Engine.get_main_loop() as SceneTree).root.add_child(who)      # a skeleton only moves in the tree
		var idle := IdlePose.new(who.skeleton)
		var last := {}
		var feet := {}
		var fastest := 0.0
		var slid := 0.0
		var low := INF
		var high := -INF
		for k in 52 * 15:
			idle.apply(1.0 / 15.0)
			for b: String in ["pelvis", "head", "hand_l", "hand_r", "calf_l", "calf_r"]:
				var at := who.skeleton.get_bone_global_pose(who.skeleton.find_bone(b)).origin
				fastest = maxf(fastest, at.distance_to(last.get(b, at)) * 15.0)
				last[b] = at
			for b: String in ["foot_l", "foot_r"]:
				var at := who.skeleton.get_bone_global_pose(who.skeleton.find_bone(b)).origin
				slid = maxf(slid, at.distance_to(feet.get_or_add(b, at)))
			low = minf(low, last.pelvis.x)
			high = maxf(high, last.pelvis.x)
		assert_true(slid < 0.001, body + " feet slide %.4f m" % slid)
		assert_true(fastest < 0.3, body + " jumps: %.2f m/s" % fastest)
		assert_true(low < -0.02 and high > 0.02, body + " never moves the weight over")
		who.free()


## Fingers fold straight in toward the palm: never sideways, never backward.
func test_fingers_bend_like_fingers() -> void:
	for body: String in CharacterLook.bodies():
		var look := CharacterLook.default_look()
		look.body = body
		var who := MhCharacter.new()
		assert_true(who.build(look), body)
		(Engine.get_main_loop() as SceneTree).root.add_child(who)
		var sk := who.skeleton
		IdlePose.new(sk).apply(0.1)
		var at := func(n: String) -> Vector3: return sk.get_bone_global_pose(sk.find_bone(n)).origin
		for s: String in ["_l", "_r"]:
			var along: Vector3 = (at.call("middle_01" + s) - at.call("hand" + s)).normalized()
			var across: Vector3 = at.call("index_01" + s) - at.call("pinky_01" + s)
			across = (across - along * across.dot(along)).normalized()
			var palm := along.cross(across) if s == "_l" else across.cross(along)
			for f: String in ["index", "middle", "ring", "pinky"]:
				var first: Vector3 = (at.call(f + "_02" + s) - at.call(f + "_01" + s)).normalized()
				var second: Vector3 = (at.call(f + "_03" + s) - at.call(f + "_02" + s)).normalized()
				var knuckle := rad_to_deg(along.signed_angle_to(first, along.cross(palm)))
				var middle := rad_to_deg(first.signed_angle_to(second, along.cross(palm)))
				assert_true(knuckle > 10.0 and knuckle < 60.0, "%s %s%s knuckle bends %d" % [body, f, s, knuckle])
				assert_true(middle > 10.0 and middle < 60.0, "%s %s%s middle joint bends %d" % [body, f, s, middle])
				assert_true(absf(first.dot(across)) < 0.15 and absf(second.dot(across)) < 0.15, "%s %s%s bends sideways" % [body, f, s])
		who.free()
