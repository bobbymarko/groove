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


## On drop bars both bodies reach the brake hoods: a wrist held short hangs in the air over them.
func test_hands_reach_the_hoods() -> void:
	if not RiderBody.available():
		skip("the rider model is not here")
		return
	for body: String in ["male", "female"]:
		var r: Rider = Rider.new()
		r.look = CharacterLook.default_look(body)
		r.look.bike = "gravel"
		(Engine.get_main_loop() as SceneTree).root.add_child(r)
		r.force_pose = true
		r.animate(0.001, 0.001, 0.016)
		var skel: Skeleton3D = r._mixamo.skeleton
		var wrist: Vector3 = r.global_transform.affine_inverse() * (skel.global_transform * skel.get_bone_global_pose(r._mixamo._bones["LeftHand"]).origin)
		var want: Vector3 = r._bar_at + Vector3(r._grip_x, 0.0, 0.0) + Rider.HOOD_WRIST[body]
		assert_true(wrist.distance_to(want) < 0.01, "%s: the hand is on the hood (%.3f m off)" % [body, wrist.distance_to(want)])
		# The fingers go down the hood's outside and the thumb its inside, close to it (the hood is 2 cm to each side).
		var out := func(bone: String) -> float:
			return (r.global_transform.affine_inverse() * (skel.global_transform * skel.get_bone_global_pose(skel.find_bone(bone)).origin)).x - r._grip_x
		assert_true(out.call("index_01_l") > 0.0, "%s: the fingers are outside" % body)
		var thumb: float = out.call("thumb_03_l")
		assert_true(thumb < -0.02 and thumb > -0.04, "%s: the thumb lies on the inside (%.3f)" % [body, thumb])
		r.free()


func test_bags_come_off_the_bikepacker() -> void:
	for bags: String in ["#2b3c55", ""]:
		var r := Rider.new()
		r.bare = true
		r.look = CharacterLook.default_look()
		r.look.bike = "packer"
		r.look.bags = bags
		(Engine.get_main_loop() as SceneTree).root.add_child(r)
		for part: String in ["FrameBags", "SteerBags", "SaddleBags"]:
			assert_eq(r.find_child(part, true, false) != null, bags != "", part)
		assert_eq(r.find_child("Bottles", true, false) != null, bags == "", "a bottle in their place")
		r.free()


## In the snow the fat bike stands in for the city bike, and for no other.
func test_the_city_bike_goes_fat_in_the_snow() -> void:
	for want: Array in [["city", true, true], ["city", false, false], ["fat", false, true], ["gravel", true, false]]:
		var r := Rider.new()
		r.bare = true
		r.look = {"bike": want[0]}
		r.fat_bike = want[1]
		(Engine.get_main_loop() as SceneTree).root.add_child(r)
		assert_eq(r.tyre_width > 0.09, want[2], "%s, snow %s" % [want[0], want[1]])
		assert_eq(r.fat_bike, want[2])
		r.free()
