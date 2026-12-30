extends TestCase
## The rider on the bike: posed while anyone can see it, left alone while nobody
## can (first person), and with nobody on the bike at all behind the menus.

const IN_TREE := true


func _foot(r: Rider) -> Vector3:
	var sk := r._mixamo.skeleton
	return sk.get_bone_global_pose(sk.find_bone("foot_r")).origin


func test_an_unseen_rider_is_not_posed_unless_asked() -> void:
	if not RiderBody.available():
		skip("the rider model is not here")
		return
	var r := Rider.new()
	(Engine.get_main_loop() as SceneTree).root.add_child(r)      # a skeleton only moves in the tree
	r.animate(90.0, 5.0, 0.02)
	var seen := _foot(r)
	r.animate(90.0, 5.0, 0.02)
	assert_true(_foot(r) != seen, "seen: the legs turn")
	seen = _foot(r)
	r.visible = false
	var crank := r.crank_angle
	r.animate(90.0, 5.0, 0.02)
	assert_true(_foot(r) == seen, "unseen: the bones stay")
	assert_true(r.crank_angle != crank, "unseen: the cranks still turn")
	r.force_pose = true
	r.animate(90.0, 5.0, 0.02)
	assert_true(_foot(r) != seen, "unseen, force_pose: posed all the same")
	r.force_pose = false
	seen = _foot(r)
	r.visible = true
	r.animate(90.0, 5.0, 0.02)
	assert_true(_foot(r) != seen, "shown again: posed afresh")
	r.free()


func test_the_same_pose_twice_leaves_the_bones_alone() -> void:
	if not RiderBody.available():
		skip("the rider model is not here")
		return
	var r := Rider.new()
	(Engine.get_main_loop() as SceneTree).root.add_child(r)
	r.animate(0.0, 0.0, 0.02)
	var body := r._mixamo
	var hand := body.skeleton.find_bone("hand_l")
	var held := body.skeleton.get_bone_pose(hand)
	# Something else moves a bone (a mod turning the bars poses the rider itself, through pose()):
	body.pose(Vector3(0.0, 1.0, -0.14), 0.75, Vector3(0.16, 0.2, 0.1), Vector3(-0.16, 0.4, -0.1), Vector3(0.3, 1.0, 0.5), Vector3(-0.3, 1.0, 0.4))
	assert_true(body.skeleton.get_bone_pose(hand) != held, "another pose moves the hand")
	r.animate(0.0, 0.0, 0.02)       # the game's own pose again: not skipped, as the bones hold the other one
	assert_true(body.skeleton.get_bone_pose(hand) == held, "and the game's pose puts it back exactly")
	r.free()


func test_a_bare_rider_gets_its_person_when_first_shown() -> void:
	if not RiderBody.available():
		skip("the rider model is not here")
		return
	var r := Rider.new()
	r.bare = true
	(Engine.get_main_loop() as SceneTree).root.add_child(r)
	r.visible = false
	r.animate(80.0, 4.0, 0.02)
	assert_true(r._mixamo == null, "nobody on the bike while unseen")
	r.visible = true
	assert_true(r._mixamo != null and r._mixamo.is_ready(), "shown: the person is there")
	r.animate(80.0, 4.0, 0.02)
	r.free()


func test_wheels_stay_true_over_a_long_ride() -> void:
	var r := Rider.new()
	r.look = {"bike": "fat"}
	(Engine.get_main_loop() as SceneTree).root.add_child(r)
	for i in 20000:
		r._roll_wheels(0.11)
	var b := r._rear_wheel.basis
	assert_near(b.x.dot(b.y), 0.0, 0.0001, "axes square")
	assert_near(b.y.dot(b.z), 0.0, 0.0001, "axes square")
	assert_near(b.x.length(), 1.0, 0.0001, "no stretch")
	r.free()
