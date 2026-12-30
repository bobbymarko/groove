extends TestCase
## True-map route rides (R42): the local frame, elevation tiles and the trail
## along the route's real shape.

var route: Route


func setup() -> void:
	route = GpxParser.parse_file("res://tests/fixtures/sample.gpx")   # 2.2 km due north at 7° E


func test_frame_round_trip_and_north_is_minus_z() -> void:
	var g := Geo.for_route(route)
	var p := g.to_local(Vector2(45.015, 7.001))
	var back := g.to_latlon(p)
	assert_near(back.x, 45.015, 1e-5)              # Vector2 is 32-bit: ~0.4 m
	assert_near(back.y, 7.001, 1e-5)
	assert_true(g.to_local(Vector2(45.02, 7.0)).y < g.to_local(Vector2(45.0, 7.0)).y)
	assert_near(g.to_local(Vector2(45.0, 7.001)).x - g.to_local(Vector2(45.0, 7.0)).x, 78.7, 0.5)   # 0.001° of longitude at 45°


func test_tile_maths_round_trip() -> void:
	var t := Geo.tile_xy(Vector2(44.836, -93.154), 14)
	assert_eq(int(t.x), 3952)
	var ll := Geo.tile_latlon(t, 14)
	assert_near(ll.x, 44.836, 1e-5)
	assert_near(ll.y, -93.154, 1e-5)


func test_dem_decodes_terrarium_heights() -> void:
	var g := Geo.for_route(route)
	var dem := RouteDem.new()
	dem.geo = g
	var t := Geo.tile_xy(Vector2(45.01, 7.0), RouteDem.NEAR_ZOOM)
	var bytes := PackedByteArray()
	bytes.resize(256 * 256 * 3)
	for i in 256 * 256:                       # 300.5 m: (128*256 + 300) + 128/256 - 32768
		bytes[i * 3] = 129
		bytes[i * 3 + 1] = 44
		bytes[i * 3 + 2] = 128
	dem._tiles[Vector3i(RouteDem.NEAR_ZOOM, int(t.x), int(t.y))] = bytes
	var p := g.to_local(Vector2(45.01, 7.0))
	assert_near(dem.height(p.x, p.y), 300.5, 0.01)


## A tile that came down cut short (256 wide, too few rows) is left out like
## any other bad tile: sampling it would read past its end.
func test_dem_leaves_out_a_tile_of_the_wrong_height() -> void:
	var geo := Geo.for_route(route)
	var dir := "user://test_dem_tiles/short.terrain"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	var t := Geo.tile_xy(Vector2(45.01, 7.0), RouteDem.NEAR_ZOOM)
	var whole := Image.create(256, 256, false, Image.FORMAT_RGB8)
	whole.fill(Color8(131, 232, 0))            # 131 * 256 + 232 - 32768 = 1000 m
	whole.save_png(dir.path_join("%d_%d_%d.png" % [RouteDem.NEAR_ZOOM, int(t.x), int(t.y)]))
	var short := Image.create(256, 100, false, Image.FORMAT_RGB8)
	short.fill(Color8(131, 232, 0))
	short.save_png(dir.path_join("%d_%d_%d.png" % [RouteDem.NEAR_ZOOM, int(t.x), int(t.y) + 1]))
	var dem := RouteDem.load_for("user://test_dem_tiles/short.gpx", geo)
	assert_eq(dem.tile_count(), 1)
	var p := geo.to_local(Geo.tile_latlon(Vector2(int(t.x) + 0.5, int(t.y) + 0.5), RouteDem.NEAR_ZOOM))
	assert_near(dem.height(p.x, p.y), 1000.0, 0.01)
	# the bottom rows of where the short tile would be: no tile, so no height (and no reading past its end)
	var low := geo.to_local(Geo.tile_latlon(Vector2(int(t.x) + 0.5, int(t.y) + 1.9), RouteDem.NEAR_ZOOM))
	assert_near(dem.height(low.x, low.y), 0.0, 0.01)
	_remove_dir("user://test_dem_tiles")


## Takes a folder the test made (and all in it) away again.
func _remove_dir(dir: String) -> void:
	for f in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(dir.path_join(f)))
	for d in DirAccess.get_directories_at(dir):
		_remove_dir(dir.path_join(d))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(dir))


## A fetched tile is written under another name and renamed: it is under its
## real name whole or not at all, and nothing is left over either way.
func test_a_fetched_tile_is_saved_whole_or_not_at_all() -> void:
	var dir := "user://test_tile_save.terrain"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	var file := dir.path_join("14_1_2.png")
	# A half-written one from a run that was closed part-way is never read as a tile, and is written over.
	var part := FileAccess.open(file + ".part", FileAccess.WRITE)
	part.store_buffer(PackedByteArray([1, 2]))
	part.close()
	assert_eq(RouteDem.load_for("user://test_tile_save.gpx", Geo.for_route(route)).tile_count(), 0)
	var bytes := PackedByteArray([0x89, 0x50, 0x4E, 0x47, 1, 2, 3, 4, 5])
	assert_true(RouteElevation.save_tile(file, bytes))
	assert_eq(FileAccess.get_file_as_bytes(file), bytes)
	assert_eq(Array(DirAccess.get_files_at(dir)), ["14_1_2.png"])            # no .part left beside it
	# Over one that is there already (a rename onto a file fails on Windows).
	var newer := PackedByteArray([0x89, 0x50, 0x4E, 0x47, 9, 9])
	assert_true(RouteElevation.save_tile(file, newer))
	assert_eq(FileAccess.get_file_as_bytes(file), newer)
	assert_eq(Array(DirAccess.get_files_at(dir)), ["14_1_2.png"])
	# Where it cannot be written (the folder is gone) it says so and leaves nothing.
	assert_false(RouteElevation.save_tile("user://test_tile_save_none.terrain/14_1_2.png", bytes))
	assert_false(DirAccess.dir_exists_absolute(ProjectSettings.globalize_path("user://test_tile_save_none.terrain")))
	_remove_dir(dir)
	assert_false(DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(dir)))


func test_route_trail_follows_the_route() -> void:
	var g := Geo.for_route(route)
	var t := RouteTrail.new(route, g)
	var a := t.position_at(t.start)
	var b := t.position_at(t.start + 1000.0)
	var want := g.to_local(route.latlon_at(1000.0))
	assert_near(b.x, want.x, 0.5)
	assert_near(b.z, want.y, 0.5)
	assert_true(b.z < a.z)                    # riding north
	assert_near(t.heading_at(t.start + 500.0).z, -1.0, 0.01)
	assert_near(t.h_at(t.start + 2000.0), 150.0, 0.5)
	var n := t.nearest(b.x + 6.0, b.z, 20.0)
	assert_near(n.x, t.start + 1000.0, 0.5)
	assert_near(absf(n.y), 6.0, 0.05)
	assert_eq(t.nearest(b.x + 60.0, b.z, 20.0).z, 0.0)


func test_a_point_to_point_route_turns_back_after_its_end() -> void:
	var t := RouteTrail.new(route, Geo.for_route(route))
	assert_false(t.is_loop)
	var L := route.length
	var before := t.position_at(t.start + L - 100.0)
	var after := t.position_at(t.start + L + 100.0)
	assert_near(before.distance_to(after), 0.0, 0.5)
	assert_true(t.heading_at(t.start + L + 100.0).z > 0.9)          # heading south again
	assert_true(t.grade_at(t.start + 300.0) > 2.0)
	assert_true(t.grade_at(t.start + 2.0 * L - 300.0) < -2.0)       # the climb is a descent on the way back


## Out 1 km north and back on the same road, the GPS line home 1 m to the east
## (a loop's shared start and finish): the two passes become one road with one
## height, so the wheels never hop between them.
func test_a_road_ridden_twice_is_one_road() -> void:
	var r := Route.new()
	var east := 1.0 / (111320.0 * cos(deg_to_rad(45.0)))      # 1 m of longitude
	for i in 11:
		r.lats.append(45.0 + i * 0.0009)
		r.lons.append(7.0)
	for i in range(10, -1, -1):
		r.lats.append(45.0 + i * 0.0009)
		r.lons.append(7.0 + east)
	r.eles.resize(r.lats.size())
	r.finish()
	var g := Geo.for_route(r)
	var dem := RouteDem.new()
	dem.geo = g
	# Ground rising 0.3 m a pixel northward, over every tile the route touches.
	var t0 := Geo.tile_xy(Vector2(45.0, 7.0), RouteDem.NEAR_ZOOM)
	var t1 := Geo.tile_xy(Vector2(45.0095, 7.0), RouteDem.NEAR_ZOOM)
	var base := int(t0.y * 256.0) + 300
	for ty in range(int(t1.y), int(t0.y) + 1):
		for tx in range(int(t0.x) - 1, int(t0.x) + 2):
			var bytes := PackedByteArray()
			bytes.resize(256 * 256 * 3)
			for row in 256:
				var h := 32768.0 + 100.0 + (base - (ty * 256 + row)) * 0.3
				for col in 256:
					var k := (row * 256 + col) * 3
					bytes[k] = int(h) / 256
					bytes[k + 1] = int(h) % 256
					bytes[k + 2] = int((h - floorf(h)) * 256.0)
			dem._tiles[Vector3i(RouteDem.NEAR_ZOOM, tx, ty)] = bytes
	var t := RouteTrail.new(r, g, dem)
	var L := r.length
	var terrain := MapTerrain.new(t, dem)
	for d in [300.0, 500.0, 700.0]:
		var out := t.position_at(t.start + d)
		var back := t.position_at(t.start + L - d)
		assert_near(Vector2(out.x, out.z).distance_to(Vector2(back.x, back.z)), 0.0, 0.05)
		assert_near(out.y, back.y, 0.02)
		# Riding home, the ground under the wheel is the trail's own bed.
		assert_near(terrain.surface(back.x, back.z), back.y - MapTerrain.GROOVE_DEPTH, 0.02)
	assert_true(t.grade_at(t.start + 300.0) > 1.0)
	assert_true(t.grade_at(t.start + L - 300.0) < -1.0)              # downhill home
	terrain.free()


func test_ribbon_normals_and_field_follow_the_trail() -> void:
	var geo := Geo.for_route(route)
	var dem := RouteDem.new()
	dem.geo = geo
	var t := RouteTrail.new(route, geo)
	var terrain := MapTerrain.new(t, dem)
	terrain.biome_map = BiomeMap.single("summer")
	var p := t.position_at(t.start + 500.0)
	var west := terrain.grass_at(p.x - 0.5, p.z)
	var east := terrain.grass_at(p.x + 0.5, p.z)
	assert_true(west.y * east.y < 0.0)
	assert_near((west.y + east.y) * 0.5, 0.0, 0.01)
	var ribbon := terrain._build_ribbon(Vector2(p.x, p.z))
	assert_eq(ribbon.wear.size(), ribbon.verts.size())
	assert_eq(ribbon.norms.size(), ribbon.verts.size())
	var tilted := false
	for normal: Vector3 in ribbon.norms:
		if normal.y > 0.1 and normal.y < 0.99:
			tilted = true
			break
	assert_true(tilted, "the banks have sloping normals")
	terrain.free()


func test_a_rebuild_from_before_a_jump_is_dropped() -> void:
	var geo := Geo.for_route(route)
	var dem := RouteDem.new()
	dem.geo = geo
	var t := RouteTrail.new(route, geo)
	var terrain := MapTerrain.new(t, dem)
	terrain.biome_map = BiomeMap.single("summer")
	var a := t.position_at(t.start + 200.0)
	var b := t.position_at(t.start + 1800.0)
	var old := terrain._build_ribbon(Vector2(a.x, a.z))         # on its way when Skip is pressed
	terrain._ribbon_at = Vector2(b.x, b.z)
	terrain._apply_job(terrain._build_ribbon(terrain._ribbon_at))
	var here: Mesh = terrain._ribbon.mesh
	assert_true(here != null)
	terrain._apply_job(old)
	assert_eq(terrain._ribbon.mesh, here)
	terrain.free()


## RouteTrail.nearest as it was before it looked only in the cells its reach
## can touch: kept here only to be compared with.
class TrailBefore extends RouteTrail:
	func nearest_before(x: float, z: float, reach: float) -> Vector3:
		var p := Vector2(x, z)
		var best := reach
		var out := Vector3.ZERO
		var r := int(ceil((reach + STEP_R) / CELL))
		var cx := floori(x / CELL)
		var cz := floori(z / CELL)
		var last := _px.size() - 1
		for gx in range(cx - r, cx + r + 1):
			for gz in range(cz - r, cz + r + 1):
				var cell: Variant = _grid.get(Vector2i(gx, gz))
				if cell == null:
					continue
				for j in cell as PackedInt32Array:
					if j >= last:
						continue
					var dx := _px[j] - x
					var dz := _pz[j] - z
					if dx * dx + dz * dz > (best + STEP_R) * (best + STEP_R):
						continue                   # its segment cannot be nearer
					var hit := _on_segment(j, p)
					if absf(hit.y) < best:
						best = absf(hit.y)
						out = hit
		return out


func test_nearest_finds_what_it_found_before() -> void:
	var w := WorkoutLoader.load_file("res://workouts/vo2_5x4.zwo", 250)
	var course := Course.make(w, 250.0, 85.0)                  # switchbacks: legs a few metres apart
	var trails: Array[TrailBefore] = [TrailBefore.new(route, Geo.for_route(route)),
		TrailBefore.new(course, course.frame, course.land, course.land_cover)]
	var rng := RandomNumberGenerator.new()
	rng.seed = 9
	for t in trails:
		var wrong := 0
		var wide := 0
		var n := t.sample_count()
		for k in 6000:
			var at := t.sample_xz(rng.randi() % n)
			var reach: float = [3.0, 6.0, 12.0, 30.0, 70.0, 160.0][k % 6]
			var spread := reach * 1.6 if k % 3 else 6.0
			var x := at.x + rng.randf_range(-spread, spread)
			var z := at.y + rng.randf_range(-spread, spread)
			var was := t.nearest_before(x, z, reach)
			if t.nearest(x, z, reach) != was:
				wrong += 1
			# (and the ring by ring search, at its long reach too)
			if t.nearest_wide(x, z, reach) != was or t.nearest_wide(x, z, 400.0) != t.nearest_before(x, z, 400.0):
				wide += 1
		assert_eq(wrong, 0)
		assert_eq(wide, 0)


func test_the_end_of_a_loop_is_not_a_hairpin() -> void:
	# A lap that stops 33 m short of where it began, heading west; it began heading north.
	var pts := [[45.0003, 7.0005], [45.003, 7.0005], [45.003, 7.004], [45.0, 7.004], [45.0, 7.0005]]
	var body := ""
	for p: Array in pts:
		body += '<trkpt lat="%.4f" lon="%.4f"><ele>100</ele></trkpt>' % p
	var lap := GpxParser.parse_bytes(('<?xml version="1.0"?><gpx version="1.1"><trk><trkseg>%s</trkseg></trk></gpx>' % body).to_utf8_buffer())
	assert_true(lap != null, GpxParser.last_error)
	var t := RouteTrail.new(lap, Geo.for_route(lap))
	assert_true(t.is_loop)
	var end := t.start + lap.length
	assert_true(t.heading_at(end - 0.5).x < -0.9, "still heading west: %s" % t.heading_at(end - 0.5))
	assert_near(t.curvature_at(end - 1.0), 0.0, 0.01)
	assert_true(t.brake_speed(end - 20.0) > 12.0, "no braking for the finish: %.1f" % t.brake_speed(end - 20.0))



func test_an_out_and_back_is_not_a_loop() -> void:
	# 1.5 km out along a bending road and home along it again: the ends meet, as a loop's do.
	var out := [[45.0, 7.0], [45.004, 7.001], [45.008, 7.004], [45.012, 7.005]]
	var pts := out.duplicate()
	for i in range(out.size() - 2, -1, -1):
		pts.append(out[i])
	var body := ""
	for p: Array in pts:
		body += '<trkpt lat="%.4f" lon="%.4f"><ele>100</ele></trkpt>' % p
	var r := GpxParser.parse_bytes(('<?xml version="1.0"?><gpx version="1.1"><trk><trkseg>%s</trkseg></trk></gpx>' % body).to_utf8_buffer())
	assert_true(r != null, GpxParser.last_error)
	var t := RouteTrail.new(r, Geo.for_route(r))
	assert_false(t.is_loop)          # past the end the rider turns round; a loop would jump them to the start, facing the wrong way


func _lap() -> Route:
	# A lap that stops 33 m short of where it began, heading west; it began heading north.
	var pts := [[45.0003, 7.0005], [45.003, 7.0005], [45.003, 7.004], [45.0, 7.004], [45.0, 7.0005]]
	var body := ""
	for p: Array in pts:
		body += '<trkpt lat="%.4f" lon="%.4f"><ele>100</ele></trkpt>' % p
	return GpxParser.parse_bytes(('<?xml version="1.0"?><gpx version="1.1"><trk><trkseg>%s</trkseg></trk></gpx>' % body).to_utf8_buffer())


## Carrying on round: just past the finish, and at the finish of every later
## lap, the jump back to the start is still not a bend to brake or look for.
func test_a_later_lap_s_end_is_not_a_hairpin_either() -> void:
	var lap := _lap()
	var t := RouteTrail.new(lap, Geo.for_route(lap))
	assert_true(t.is_loop)
	var L := lap.length
	for n: int in [1, 2, 3]:
		var end := t.start + L * n
		assert_true(t.heading_at(end - 0.5).x < -0.9, "lap %d, still heading west: %s" % [n, t.heading_at(end - 0.5)])
		assert_near(t.curvature_at(end - 1.0), 0.0, 0.01)
		assert_true(t.brake_speed(end - 20.0) > 12.0, "lap %d, no braking for the finish: %.1f" % [n, t.brake_speed(end - 20.0)])
		# ...and over the line the rider is at the start, heading north, on a straight
		assert_true(t.heading_at(end + 0.5).z < -0.9, "lap %d, heading north again: %s" % [n, t.heading_at(end + 0.5)])
		assert_near(t.curvature_at(end + 1.0), 0.0, 0.01)
		assert_true(t.brake_speed(end + 0.5) > 12.0, "lap %d, no braking just over the line: %.1f" % [n, t.brake_speed(end + 0.5)])
	# Away from the line a later lap is the first lap again.
	for d: float in [40.0, 333.0, L * 0.5, L - 40.0]:
		assert_near(t.brake_speed(t.start + d + L * 2.0), t.brake_speed(t.start + d), 0.01)
		assert_near(t.curvature_at(t.start + d + L * 2.0), t.curvature_at(t.start + d), 0.0005)


## To the digit on a later lap's line the trail already reads as the route's
## start: from there the look is ahead along the new lap, never back across.
func test_on_a_later_lap_s_line_nothing_looks_across() -> void:
	var lap := _lap()
	var t := RouteTrail.new(lap, Geo.for_route(lap))
	var L := lap.length
	var found := 0
	for n in range(2, 60):
		var z := t.start + L * n
		if (z - t.start) / L != float(n) or t._route_s(z).x > 1.0:
			continue                                    # (rounded to a hair before the line: reads as the end, as it should)
		found += 1
		assert_eq(t._to_end(z + 3.0, z), z + 3.0)
		assert_eq(t._from_seam(z - 3.0, z), z)
		assert_true(t.heading_at(z).dot(t.heading_at(z + 0.5)) > 0.9999, "lap %d: %s" % [n, t.heading_at(z)])
		assert_near(t.curvature_at(z), t.curvature_at(z + 0.01), 0.002)
		# A hair either side is as it was.
		assert_eq(t._to_end(z + 3.0, z - 0.01), maxf(z - RouteTrail.SEAM, z - 0.01))
		assert_eq(t._from_seam(z - 3.0, z + 0.01), t.start + L * n + RouteTrail.SEAM)
	assert_true(found > 0, "no lap line that reads as the start to test with")
	# A route that turns back has no such line.
	var back := RouteTrail.new(route, Geo.for_route(route))
	assert_false(back._on_later_line(back.start + route.length * 2.0))


## A loop's ends need not be at one height. The step between them is not a
## slope the rider climbs: the trainer must not feel it before or after the line.
func test_the_grade_does_not_look_across_a_loop_s_seam() -> void:
	var lap := _lap()
	var t := RouteTrail.new(lap, Geo.for_route(lap))
	assert_true(t.is_loop)
	var L := lap.length
	var n := t.sample_count()
	# Ground that climbs a steady 1 % all the way round: the end is some 12 m above the start.
	t._h.resize(n)
	for i in n:
		t._h[i] = 100.0 + 0.01 * (t.sample_z(i) - t.start)
	assert_true(t.h_at(t.start + L) - t.h_at(t.start) > 4.0, "ends at different heights to test with")
	for lap_n: int in [1, 2, 3]:
		var seam := t.start + L * lap_n
		for d: float in [-25.0, -10.0, -9.9, -5.0, -1.0, -0.01, 0.0, 0.01, 1.0, 5.0, 9.9, 10.0, 25.0]:
			assert_near(t.grade_at(seam + d), 1.0, 0.02, "lap %d, %.2f m from the line" % [lap_n, d])
	# Away from the line the answer is the plain 20 m difference, as it always was.
	for z: float in [t.start + 333.0, t.start + L * 0.5, t.start + L * 2.0 + 333.0]:
		assert_eq(t.grade_at(z), clampf((t.h_at(z + 10.0) - t.h_at(z - 10.0)) / 20.0 * 100.0, -Route.MAX_GRADE, Route.MAX_GRADE))
	# A route that turns back at its end is left as it was: easing through level at the turn.
	var back := RouteTrail.new(route, Geo.for_route(route))
	assert_false(back.is_loop)
	back._h.resize(back.sample_count())
	for i in back.sample_count():
		back._h[i] = 100.0 + 0.01 * (back.sample_z(i) - back.start)
	assert_near(back.grade_at(back.start + route.length), 0.0, 0.02)
	assert_near(back.grade_at(back.start + route.length + 30.0), -1.0, 0.02)


## The last path sample sits at the route's end, less than a whole step on from
## the one before: the end of the trail is the end of the route, and a point
## beside the last metre belongs to the last metre (on a loop anything past the
## end reads as the start, up to 60 m away and at another height).
func test_the_last_step_is_as_long_as_what_is_left() -> void:
	var lap := _lap()
	var t := RouteTrail.new(lap, Geo.for_route(lap))
	var L := lap.length
	var n := t.sample_count()
	var left := L - (n - 2) * RouteTrail.STEP_R
	assert_true(left > 0.05 and left < 1.9, "a short last step to test with: %.2f m" % left)
	assert_near(t.sample_z(n - 1), t.start + L, 1e-4)
	var end := t.position_at(t.start + L)
	assert_near(Vector2(end.x, end.z).distance_to(t.sample_xz(n - 1)), 0.0, 1e-3)      # at the end, not short of it
	var before := t.sample_xz(n - 2)
	var half := t.position_at(t.start + L - left * 0.5)
	assert_near(Vector2(half.x, half.z).distance_to(before.lerp(t.sample_xz(n - 1), 0.5)), 0.0, 1e-3)
	for k in 9:
		var along := k / 8.0
		var p := before.lerp(t.sample_xz(n - 1), along) + Vector2(0.0, 1.5)        # 1.5 m to the side of the last step
		var hit := t.nearest(p.x, p.y, 6.0)
		assert_true(hit.z > 0.0)
		assert_true(hit.x <= t.start + L + 1e-3, "never past the end: %.3f over" % (hit.x - t.start - L))
		assert_near(hit.x, t.start + L - left * (1.0 - along), 0.01)
	# Everywhere else a sample is a whole step from the last.
	var mid := t.position_at(t.start + 501.0)
	assert_near(Vector2(mid.x, mid.z).distance_to(t.sample_xz(250).lerp(t.sample_xz(251), 0.5)), 0.0, 1e-3)


## What the route picker says a ride will do past the end is what the trail does.
func test_loops_says_what_the_trail_does() -> void:
	var lap := _lap()
	assert_true(RouteTrail.loops(lap, Geo.for_route(lap)))
	assert_false(RouteTrail.loops(route, Geo.for_route(route)))             # point to point
	var out := [[45.0, 7.0], [45.004, 7.001], [45.008, 7.004], [45.012, 7.005]]
	var pts := out.duplicate()
	for i in range(out.size() - 2, -1, -1):
		pts.append(out[i])
	var body := ""
	for p: Array in pts:
		body += '<trkpt lat="%.4f" lon="%.4f"><ele>100</ele></trkpt>' % p
	var back := GpxParser.parse_bytes(('<?xml version="1.0"?><gpx version="1.1"><trk><trkseg>%s</trkseg></trk></gpx>' % body).to_utf8_buffer())
	assert_false(RouteTrail.loops(back, Geo.for_route(back)))               # out and back: turns round
	for path in RouteLibrary.all().slice(0, 2):                             # the two showcases
		var r := RouteLibrary.load_route(path)
		var g := Geo.for_route(r)
		# (built as the ride builds it, with its ground: that decides how far the path is smoothed)
		assert_eq(RouteTrail.loops(r, g), RouteTrail.new(r, g, RouteDem.load_for(path, g)).is_loop, path)
		assert_eq(RouteTrail.loops(r, g), RouteTrail.new(r, g).is_loop, path)
