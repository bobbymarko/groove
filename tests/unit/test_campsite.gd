extends TestCase
## The Character screen's campsite: the van is a closed, sensible shape, nothing
## grows where the rider, the van or the fire are, and the ground is flat under them.


func test_van_is_van_sized() -> void:
	var m := CamperVan._mesh_of(CamperVan._body())
	var box := m.get_aabb()
	assert_true(box.size.x > 5.5 and box.size.x < 6.5, "length %.2f" % box.size.x)
	assert_true(box.size.y > 2.0 and box.size.y < 3.0, "height %.2f" % box.size.y)
	assert_true(box.size.z > 1.8 and box.size.z < 2.4, "width %.2f" % box.size.z)


func test_van_skin_faces_out() -> void:
	for x: float in [-2.0, 0.0, 1.5]:
		for s: float in [0.2, 0.4, 0.6, 0.8]:
			var p := CamperVan.skin(x, s)
			var n := CamperVan._skin_normal(x, s)
			assert_true(n.dot(Vector3(0.0, p.y - 1.4, p.z)) > 0.0, "out at %.1f, %.1f" % [x, s])


func test_clearing_is_clear_and_level() -> void:
	for p: Vector3 in [Vector3.ZERO, Campsite.VAN_AT, Campsite.FIRE_AT, Campsite.CHAIRS[0][0], Campsite.CHAIRS[1][0], Campsite.TABLE_AT]:
		assert_true(Campsite._open(p.x, p.z), "open at %s" % p)
		assert_near(Campsite.height(p.x, p.z), 0.0, 0.06, "level at %s" % p)


func test_camera_can_go_all_the_way_round() -> void:
	var van := Transform3D(Basis(Vector3.UP, Campsite.VAN_TURN), Campsite.VAN_AT).affine_inverse()
	for i in 72:
		var round := TAU * i / 72.0
		var room := lerpf(Campsite.ROOM, Campsite.ROOM_BACK, smoothstep(0.1, 0.9, -cos(round)))
		var p := Vector3(sin(round), 0.0, cos(round)) * room
		var v := van * p
		assert_true(absf(v.x) > 3.2 or absf(v.z) > 1.3, "clear of the van at %.2f" % round)
		assert_true(p.distance_to(Campsite.WOODPILE_AT) > 1.0, "clear of the woodpile at %.2f" % round)
