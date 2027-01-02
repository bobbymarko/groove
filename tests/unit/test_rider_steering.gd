extends TestCase
## The handlebars turn into the bend, hands and front wheel with them.


func _rider(bike: String) -> Rider:
	var r := Rider.new()
	r.look = {"bike": bike}
	r._ready()          # the tree is not running yet, so nothing else calls it
	return r


func test_bars_turn_the_front_wheel_into_the_bend() -> void:
	for bike: String in ["hardtail", "packer", "gravel", "city", "fat", "bmx"]:
		var r := _rider(bike)
		assert_true(r._steer != null and r._steer.is_ancestor_of(r._front_wheel), "front wheel on the steering (%s)" % bike)
		assert_false(r._steer.is_ancestor_of(r._rear_wheel), "back wheel is not (%s)" % bike)
		var hub := BikeTrainer._hub(r, r._front_wheel)
		var grip := r._with_bars(r._bar_at + Vector3(r._grip_x, 0.0, 0.0))
		assert_near(grip.distance_to(r._bar_at + Vector3(r._grip_x, 0.0, 0.0)), 0.0, 0.001, "straight ahead the grips stay put (%s)" % bike)
		r.steer = 0.4       # left, toward +X
		for i in 60:
			r.animate(0.0, 0.0, 0.05)
		assert_near(r._steered, 0.4, 0.01, "bars turned (%s)" % bike)
		assert_true(r._with_bars(r._bar_at + Vector3(r._grip_x, 0.0, 0.0)).z < grip.z - 0.02, "the inside grip comes back (%s)" % bike)
		assert_true((r._steer.basis * Vector3.BACK).x > 0.3, "the wheel points into the bend (%s)" % bike)
		assert_true(BikeTrainer._hub(r, r._front_wheel).distance_to(hub) < 0.12, "the wheel stays in its fork (%s)" % bike)
		r.free()


func test_the_split_bike_keeps_all_its_triangles() -> void:
	var box := BoxMesh.new()
	var arr := box.get_mesh_arrays()
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	m.surface_set_material(0, StandardMaterial3D.new())
	var two := Rider._split(m, func(_m: Material, v: Vector3) -> bool: return v.z > 0.0)
	var n := 0
	for part: ArrayMesh in two:
		n += part.surface_get_arrays(0)[Mesh.ARRAY_INDEX].size()
	assert_eq(n, (arr[Mesh.ARRAY_INDEX] as PackedInt32Array).size(), "nothing lost")


class Flat extends TerrainStreamer:
	func surface(_x: float, _z: float, _t: Trail = trail) -> float:
		return 0.0


## Ridden round a bend, the back tyre only ever rolls the way it points.
func test_the_back_tyre_never_slides() -> void:
	var t := Trail.new()
	var g := Flat.new(t)
	var r := Rider.new()
	var last := Vector3.INF
	var steered := 0.0
	var d := 20.0
	while d < 600.0:
		r.ride_along(t, g, d, 0.0, 6.0)
		r.rotation.x = 0.0
		steered = maxf(steered, absf(r.steer))
		var tyre := r.transform * Vector3(0.0, 0.0, -0.55)
		tyre.y = 0.0
		if last != Vector3.INF:
			assert_true(absf((tyre - last).dot(r.basis.x)) < 0.01 * tyre.distance_to(last) + 0.0005, "no sideways slip at %.1f m" % d)
		last = tyre
		d += 0.25
	assert_true(steered > 0.001, "the trail bends")
	r.free()
	g.free()


## Where a path doubles back on the spot (Angels Landing's switchbacks), the bike swings
## round; it never jumps to face the other way.
func test_the_bike_swings_round_a_switchback() -> void:
	var route := RouteLibrary.load_route("res://assets/routes/angels-landing/route.gpx")
	var geo := Geo.for_route(route)
	var t := RouteTrail.new(route, geo, RouteDem.load_for(route.source, geo), null)
	var g := Flat.new(t)
	var r := Rider.new()
	for at: float in [905.0, 995.0, 1095.0, 1880.0, 4975.0, 5190.0, 6160.0]:
		var d := at - 6.0
		r.ride_along(t, g, d, 0.0, 2.0)
		while d < at + 12.0:
			var was := r.rotation.y
			d += 0.05
			r.ride_along(t, g, d, 0.0, 2.0)
			assert_true(absf(angle_difference(was, r.rotation.y)) < 0.15, "no jump at %.2f m" % d)
	r.free()
	g.free()
