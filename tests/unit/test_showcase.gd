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


## Mount Rainier: Paradise to Camp Muir, then round the rest of the Skyline loop.
func test_rainier_climbs_to_camp_muir_and_closes_its_loop() -> void:
	var path := "res://assets/routes/mount-rainier/route.gpx"
	assert_eq(RouteLibrary.all()[1], path)
	var r := RouteLibrary.load_route(path)
	assert_eq(r.main_biome(), "alpine")
	assert_true(ScenePreset.PRESETS.has("alpine"))
	assert_true(r.length > 15500.0 and r.length < 16800.0)
	var g := Geo.for_route(r)
	var dem := RouteDem.load_for(path, g)
	assert_eq(dem.sheets.size(), 3)                      # and the ranges to the horizon
	var t := RouteTrail.new(r, g, dem)
	assert_true(t.is_loop)
	assert_near(t.h_at(t.start), 1655.0, 15.0)           # Paradise: 5,400 ft
	var terrain := MapTerrain.new(t, dem)
	terrain.alpine = true
	terrain.bed_in = 1.7
	terrain.blend_out = 7.0
	var top := 0.0
	var worst := 0.0
	var off := 0.0
	for i in 1600:
		var p := t.position_at(t.start + i * 10.0)
		top = maxf(top, p.y)
		worst = maxf(worst, absf(t.h_at(t.start + i * 10.0 + 1.0) - p.y))
		off = maxf(off, absf(terrain.surface(p.x, p.z) - p.y))
	assert_near(top, 3072.0, 25.0)                       # Camp Muir: 10,080 ft
	assert_true(worst < 0.9)
	assert_true(off < 0.35)
	var ll := g.to_local(Vector2(46.8800, -121.7269))    # north of the summit, off the fine sheet
	assert_true(dem.height(ll.x, ll.y) > 1000.0)
	var white := g.to_local(Vector2(46.8300, -121.7285)) # the Muir Snowfield
	assert_true(dem.growth(white.x, white.y).b > 0.5)
	terrain.free()


## No building of a showcase stands in its trail.
func test_landmarks_keep_off_the_trail() -> void:
	for path in Showcase.list():
		var list: Array = Showcase.info(path).get("landmarks", [])
		if list.is_empty():
			continue
		var r := RouteLibrary.load_route(path)
		var g := Geo.for_route(r)
		var t := RouteTrail.new(r, g, RouteDem.load_for(path, g))
		for l: Dictionary in list:
			var turn := deg_to_rad(float(l.turn))
			var p := Landmarks._off_trail(g.to_local(Vector2(l.at[0], l.at[1])), Landmarks._spots(l.parts), turn, t)
			for c in Landmarks._spots(l.parts):
				var q := p + c.rotated(-turn)
				var n := t.nearest(q.x, q.y, 6.0)
				assert_true(n.z == 0.0 or absf(n.y) > 1.8)


## Rainier's creeks run downhill in their beds, and every crossing has a deck clear
## of the water, with the ground open underneath it.
func test_creeks_and_footbridges() -> void:
	var path := Showcase.DIR.path_join("mount-rainier/route.gpx")
	var r := RouteLibrary.load_route(path)
	var g := Geo.for_route(r)
	var dem := RouteDem.load_for(path, g)
	assert_true(dem.streams.size() > 20)
	var wet := 0
	var all := 0
	var up := 0
	for s in dem.streams:
		for i in range(1, s.size()):
			up += int(s[i].y > s[i - 1].y + 0.02)
			all += 1
			wet += int(dem.height(s[i].x, s[i].z) < s[i].y + 0.3)
	assert_true(wet > all * 0.8)
	assert_true(up < 4)                                 # (a bank too tall to cut through)
	var t := RouteTrail.new(r, g, dem)
	assert_eq(dem.crossings.size(), 8)
	assert_eq(t.bridges.size(), 9)                       # Pebble Creek is crossed going up and coming down
	for b in t.bridges:
		var z := (float(b.from) + float(b.to)) * 0.5 + t.start
		assert_true(t.h_at(z) > float(b.level) + 0.45)
		assert_true(t.bridge_depth(z) >= 3.0)
