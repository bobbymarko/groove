extends TestCase
## Routes that come with Groove (assets/routes): they load with their own
## scenery and ground, ride out and back, and can't be deleted or looked up.

const PATH := "res://assets/routes/angels-landing/route.gpx"


func test_listed_first_with_its_own_scenery() -> void:
	assert_eq(RouteLibrary.all()[0], PATH)
	assert_false(PATH in RouteLibrary.list())            # the lookup at launch goes through list()
	var r := RouteLibrary.load_route(PATH)
	assert_eq(r.name, "Angels Landing")
	assert_eq(r.main_biome(), "canyon")
	assert_true(Showcase.info(PATH).virtual)
	assert_true(ScenePreset.PRESETS.has("canyon"))


func test_not_deleted_and_no_season() -> void:
	assert_false(RouteLibrary.delete(PATH))
	assert_true(RouteElevation.has_dem(PATH))
	var r := RouteLibrary.load_route(PATH)
	RouteLibrary.set_season(r, "winter")
	assert_eq(r.main_biome(), "canyon")


func test_out_and_back_over_real_ground() -> void:
	var r := RouteLibrary.load_route(PATH)
	assert_true(r.length > 6500.0 and r.length < 7600.0)
	var g := Geo.for_route(r)
	assert_true(g.to_local(r.latlon_at(0.0)).distance_to(g.to_local(r.latlon_at(r.length))) < 60.0)
	assert_near(r.ele_at(0.0), 1765.0, 12.0)             # Angels Landing: 5,790 ft
	assert_true(r.ele_at(r.length * 0.5) < 1330.0)       # the Grotto, by the river


func test_height_never_jumps_under_the_wheel() -> void:
	var r := RouteLibrary.load_route(PATH)
	var g := Geo.for_route(r)
	var dem := RouteDem.load_for(PATH, g)
	var t := RouteTrail.new(r, g, dem)
	var terrain := MapTerrain.new(t, dem)
	var worst := 0.0
	var off := 0.0
	for i in 700:
		var p := t.position_at(t.start + i * 10.0)
		var q := t.position_at(t.start + i * 10.0 + 1.0)
		worst = maxf(worst, absf(q.y - p.y))
		off = maxf(off, absf(terrain.surface(p.x, p.z) - p.y))
	assert_true(worst < 0.9)                             # the chain section's steps, no steeper
	assert_true(off < 0.3)                               # just the wheels' groove, also between switchbacks
	var fastest := 0.0
	for i in 700:
		var z := t.start + i * 10.0
		var v := t.brake_speed(z)
		assert_true(v >= 1.8)
		fastest = maxf(fastest, v)
		if absf(t.curvature_at(z)) > 0.3:                # a hairpin
			assert_true(v < 4.0)
	assert_true(fastest > 9.0)
	terrain.free()
