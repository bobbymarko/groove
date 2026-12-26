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
