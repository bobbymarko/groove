extends TestCase
## MapTerrain's own work: the tiles, the ribbon and what happens to tiles on
## their way when the ground is asked for again.

var route: Route


func setup() -> void:
	route = GpxParser.parse_file("res://tests/fixtures/sample.gpx")   # 2.2 km due north at 7° E


func _terrain(r: Route) -> MapTerrain:
	var geo := Geo.for_route(r)
	var dem := RouteDem.new()
	dem.geo = geo
	var terrain := MapTerrain.new(RouteTrail.new(r, geo), dem)
	terrain.biome_map = BiomeMap.single("summer")
	return terrain


func test_ground_is_fine_from_where_the_plants_begin() -> void:
	var terrain := _terrain(route)
	assert_eq(terrain._lod_for(100.0), 2.0)
	assert_eq(terrain._lod_for(300.0), 4.0)
	assert_eq(terrain._lod_for(MapTerrain.FLORA_REACH - 1.0), 4.0)     # (no build for the plants and another for the ground)
	assert_eq(terrain._lod_for(MapTerrain.FLORA_REACH + 1.0), 8.0)
	terrain.free()


## One search for the trail per corner gives what three gave.
func test_a_tile_is_the_ground_under_the_ribbon_and_knows_the_trail() -> void:
	var terrain := _terrain(route)
	var t := terrain.rt
	var p := t.position_at(t.start + 700.0)
	var key := Vector2i(floori(p.x / MapTerrain.TILE), floori(p.z / MapTerrain.TILE))
	for lod: float in [2.0, 8.0]:
		var r := terrain._build_tile(key, lod, false)
		var n := int(MapTerrain.TILE / lod)
		var sunk := 0
		for j in n + 1:
			for i in n + 1:
				var v: Vector3 = r.verts[j * (n + 1) + i]
				var dip := terrain._under_ribbon(v.x, v.z)
				sunk += int(dip > 0.0)
				assert_near(v.y, terrain.height(v.x, v.z) - dip, 1e-4)       # (a mesh holds 32-bit heights)
				var near := t.nearest(v.x, v.z, 60.0)
				assert_eq((r.uvs[j * (n + 1) + i] as Vector2).x, minf(absf(near.y), 60.0) if near.z > 0.0 else 60.0)
		assert_true(sunk > 0, "the trail runs through this tile")
	terrain.free()


func test_a_tile_begun_before_a_rebuild_is_not_put_up() -> void:
	var terrain := _terrain(route)
	var p := terrain.rt.position_at(terrain.rt.start + 700.0)
	var key := Vector2i(floori(p.x / MapTerrain.TILE), floori(p.z / MapTerrain.TILE))
	var old := terrain._build_tile(key, 8.0, false, {}, terrain._round)      # on a worker when the ground is asked for again
	terrain._building[key] = Vector2(8.0, 0.0)
	terrain.rebuild()
	assert_true(terrain._building.is_empty())
	terrain._building[key] = Vector2(8.0, 0.0)                                # asked for again
	terrain._apply_job(old)
	assert_false(terrain._tiles.has(key))
	assert_true(terrain._building.has(key), "the new one is still expected")
	terrain._apply_job(terrain._build_tile(key, 8.0, false, {}, terrain._round))
	assert_true(terrain._tiles.has(key))
	assert_false(terrain._building.has(key))
	terrain.free()


## A tile waited for (too coarse, or bare) brings a new look at what is wanted when it lands.
func test_an_awaited_tile_asks_for_a_new_scan() -> void:
	var terrain := _terrain(route)
	var key := Vector2i(3, 4)
	terrain._scan_at = Vector2(1.0, 2.0)
	terrain._apply_job(terrain._build_tile(key, 8.0, false, {}, terrain._round))
	assert_eq(terrain._scan_at, Vector2(1.0, 2.0))
	terrain._awaited[key] = true
	terrain._apply_job(terrain._build_tile(key, 8.0, false, {}, terrain._round))
	assert_eq(terrain._scan_at, Vector2(INF, INF))
	terrain.free()


func test_the_ribbon_stops_at_the_end_of_a_loop() -> void:
	# A lap that stops 33 m short of where it began (see test_route_map).
	var pts := [[45.0003, 7.0005], [45.003, 7.0005], [45.003, 7.004], [45.0, 7.004], [45.0, 7.0005]]
	var body := ""
	for q: Array in pts:
		body += '<trkpt lat="%.4f" lon="%.4f"><ele>100</ele></trkpt>' % q
	var lap := GpxParser.parse_bytes(('<?xml version="1.0"?><gpx version="1.1"><trk><trkseg>%s</trkseg></trk></gpx>' % body).to_utf8_buffer())
	assert_true(lap != null, GpxParser.last_error)
	var terrain := _terrain(lap)
	var t := terrain.rt
	assert_true(t.is_loop)
	var end := t.position_at(t.start + lap.length)
	var ribbon := terrain._build_ribbon(Vector2(end.x, end.z))
	var stride := 19                                   # 18 across
	var rows: int = ribbon.verts.size() / stride
	assert_true(rows > 100)
	var longest := 0.0
	for row in rows - 1:
		longest = maxf(longest, (ribbon.verts[row * stride + 9] as Vector3).distance_to(ribbon.verts[(row + 1) * stride + 9]))
	assert_true(longest < 2.6, "no row jumps back to the start: %.1f m" % longest)
	var last: Vector3 = ribbon.verts[(rows - 1) * stride + 9]
	assert_near(Vector2(last.x, last.z).distance_to(Vector2(end.x, end.z)), 0.0, 0.05)
	terrain.free()


## After a jump (Skip) every tile is for the old place and the workers need a
## few frames: the rider's own tile is put up at once, coarse and bare.
func test_there_is_ground_under_the_rider_straight_after_a_jump() -> void:
	var terrain := _terrain(route)
	var t := terrain.rt
	terrain.update_around(t.start + 100.0)
	var p := t.position_at(t.start + 1900.0)
	var key := Vector2i(floori(p.x / MapTerrain.TILE), floori(p.z / MapTerrain.TILE))
	assert_false(terrain._tiles.has(key))
	terrain.update_around(t.start + 1900.0)
	assert_true(terrain._tiles.has(key), "the tile under the rider is up in the same frame")
	assert_eq(float(terrain._tiles[key].lod), 4.0)
	assert_false(terrain._tiles[key].flora)
	# ...and it only stands in: the real one (finer, with plants) is asked for, and takes its place.
	var asked := terrain._building.has(key) and (terrain._building[key] as Vector2).x < 4.0
	for q: Dictionary in terrain._queue:
		asked = asked or (q.key == key and float(q.lod) < 4.0 and q.flora)
	assert_true(asked, "the rider's tile is on its way at its real detail")
	var stand_in: Node = terrain._tiles[key].node
	var until := Time.get_ticks_msec() + 20000
	while float(terrain._tiles[key].lod) >= 4.0 and Time.get_ticks_msec() < until:
		terrain._applied_frame = -1        # (no frames pass inside a test: let each call put one up)
		terrain._pump_tiles()
		OS.delay_msec(1)
	assert_eq(float(terrain._tiles[key].lod), 2.0)
	assert_true(terrain._tiles[key].flora)
	assert_true(terrain._tiles[key].node != stand_in)
	assert_true(stand_in.is_queued_for_deletion())
	terrain._exit_tree()               # (not in the tree: take the workers in by hand)
	terrain.free()


## Tiles the workers had begun for the old place land after a jump: they are
## not put up there (the rider may stand still, and no scan would clear them).
func test_a_tile_begun_before_a_jump_is_not_put_up_at_the_old_place() -> void:
	var terrain := _terrain(route)
	var t := terrain.rt
	terrain.update_around(t.start + 100.0)
	terrain._pump_tiles()                                    # (the far hills and the ribbon take the first workers)
	var begun := terrain._building.keys()
	assert_true(begun.size() >= 1, "a tile is on its way for here")
	terrain.update_around(t.start + 1900.0)                  # Skip: 1.8 km on, out of reach of them all
	var until := Time.get_ticks_msec() + 20000
	while not begun.is_empty() and Time.get_ticks_msec() < until:
		terrain._applied_frame = -1        # (no frames pass inside a test: let each call put one up)
		terrain._pump_tiles()
		begun = begun.filter(func(k: Vector2i) -> bool: return terrain._building.has(k))
		OS.delay_msec(1)
	assert_true(begun.is_empty(), "they have landed")
	var stray := 0
	for k: Vector2i in terrain._tiles:
		stray += int(((Vector2(k) + Vector2(0.5, 0.5)) * MapTerrain.TILE).distance_to(terrain._rider) > MapTerrain.REACH + MapTerrain.TILE)
	assert_eq(stray, 0)
	# One the rider is still in reach of is put up as ever.
	var far := Vector2i(floori(terrain._rider.x / MapTerrain.TILE) + 9, floori(terrain._rider.y / MapTerrain.TILE))
	terrain._apply_job(terrain._build_tile(far, 8.0, false, {}, terrain._round))
	assert_true(terrain._tiles.has(far))
	terrain._exit_tree()
	terrain.free()


## A bridge still waiting for its worker when a jump lands the rider on it is made there and then.
func test_a_waiting_bridge_is_made_on_the_spot_when_the_rider_lands_at_it() -> void:
	var terrain := _terrain(route)
	var t := terrain.rt
	t._add_bridge({"from": 500.0, "to": 520.0, "level": 0.0, "repeat": false})
	terrain._rider = Vector2(t.position_at(t.start).x, t.position_at(t.start).z)
	terrain._update_bridges()
	assert_true(terrain._bridges.has(0) and terrain._bridges[0] == null)       # 510 m off: a worker's
	terrain._rider = Vector2(t.position_at(t.start + 505.0).x, t.position_at(t.start + 505.0).z)
	terrain._update_bridges()
	assert_true(terrain._bridges[0] is MeshInstance3D, "the deck is there in the same frame")
	assert_true(terrain._bridge_wait.is_empty())
	# The worker's copy, landing late, does not put a second deck up.
	var deck: Node = terrain._bridges[0]
	terrain._apply_job(terrain._build_bridge(0))
	assert_eq(terrain._bridges[0], deck)
	var decks := 0
	for c in terrain.get_children():
		decks += int(c is MeshInstance3D and (c as MeshInstance3D).material_override == terrain._wood_material)
	assert_eq(decks, 1)
	terrain.free()


## A bridge well up the trail at the start of a ride is a worker's to make, as it is after a jump.
func test_a_far_bridge_at_the_start_waits_for_a_worker() -> void:
	var terrain := _terrain(route)
	var t := terrain.rt
	t._add_bridge({"from": 500.0, "to": 520.0, "level": 0.0, "repeat": false})
	terrain._rider = Vector2(t.position_at(t.start).x, t.position_at(t.start).z)
	terrain._update_bridges()
	assert_true(terrain._bridges.has(0) and terrain._bridges[0] == null)
	assert_eq(terrain._bridge_wait, [0] as Array[int])
	terrain.free()


## Plants do not depend on how fine the ground is, so a tile hands them on to
## its finer build. On a showcase the finest is 1 m: a 2 m tile keeps them too.
func test_a_tile_keeps_its_plants_while_a_finer_build_can_follow() -> void:
	var path: String = Showcase.list()[0]
	var r := RouteLibrary.load_route(path)
	var g := Geo.for_route(r)
	var show := MapTerrain.new(RouteTrail.new(r, g, RouteDem.load_for(path, g)), RouteDem.load_for(path, g))
	var plain := _terrain(route)
	for terrain: MapTerrain in [show, plain]:
		var finest := terrain._lod_for(0.0)
		assert_eq(finest, 1.0 if terrain == show else 2.0)
		var p := terrain.rt.position_at(terrain.rt.start + 300.0)
		var key := Vector2i(floori(p.x / MapTerrain.TILE), floori(p.z / MapTerrain.TILE))
		for lod: float in [4.0, 2.0, 1.0]:
			var tile := terrain._build_tile(key, lod, false)
			tile["plants"] = {}
			tile["bands"] = {}
			tile["shade"] = PackedFloat32Array()
			terrain._finish_tile(tile)
			assert_eq(terrain._tiles[key].has("plants"), lod > finest, "%s at %.0f m" % ["showcase" if terrain == show else "plain", lod])
		terrain.free()


## A route whose looked-up scenery changes ground: grass, then snow from `at` m.
func _two_grounds(at: float) -> MapTerrain:
	var r := GpxParser.parse_file("res://tests/fixtures/sample.gpx")
	r.biomes = [{"from": 0.0, "to": at, "id": "summer", "trees": 1.0, "water": false},
		{"from": at, "to": r.length, "id": "winter", "trees": 1.0, "water": false}]
	var terrain := _terrain(r)
	terrain.biome_map = BiomeMap.for_route(r, terrain.rt.start)
	terrain._material = ShaderMaterial.new()
	return terrain


## How much snow a tile's or ribbon piece's vertex shows, from its share and its pair of grounds.
func _snow(share: float, pair: Vector2i) -> float:
	var snow: int = TerrainStreamer.GROUND_IDS.snow
	return lerpf(float(pair.x == snow), float(pair.y == snow), share)


## The ribbon is one mesh, but the shader blends the two grounds of a material:
## it is cut where the pair changes, or the trail past a change of ground is
## drawn as the ground the rider is on.
func test_the_ribbon_is_cut_where_the_ground_changes() -> void:
	var terrain := _two_grounds(1000.0)
	var t := terrain.rt
	var grass: int = TerrainStreamer.GROUND_IDS.grass
	var snow: int = TerrainStreamer.GROUND_IDS.snow
	var p := t.position_at(t.start + 700.0)             # well before the change: the rider's own pair is grass alone
	var ribbon := terrain._build_ribbon(Vector2(p.x, p.z))
	var parts: Array = ribbon.parts
	var pairs := []
	for q: Dictionary in parts:
		pairs.append(q.pair)
	assert_eq(pairs, [Vector2i(grass, grass), Vector2i(grass, snow), Vector2i(snow, grass), Vector2i(snow, snow)])
	var stride := 19
	var before := -1.0
	for k in parts.size():
		var v0: int = parts[k].v
		var v1: int = parts[k + 1].v if k + 1 < parts.size() else ribbon.verts.size()
		var i0: int = parts[k].i
		var i1: int = parts[k + 1].i if k + 1 < parts.size() else ribbon.idx.size()
		assert_true(i1 > i0 and (v1 - v0) % stride == 0)
		var inside := true
		for q in range(i0, i1):
			inside = inside and ribbon.idx[q] >= v0 and ribbon.idx[q] < v1
		assert_true(inside, "piece %d's triangles use its own vertices only" % k)
		if k > 0:
			# No gap: it begins on the row the last one ended on, showing the same snow, lit the same.
			assert_eq(ribbon.verts.slice(v0, v0 + stride), ribbon.verts.slice(v0 - stride, v0))
			assert_eq(ribbon.norms.slice(v0, v0 + stride), ribbon.norms.slice(v0 - stride, v0))
			assert_near(_snow(ribbon.uvs[v0].y, parts[k].pair), _snow(ribbon.uvs[v0 - 1].y, parts[k - 1].pair), 0.001)
		# Along the trail the snow only ever grows, from none to all.
		var rising := true
		for v in range(v0, v1, stride):
			var s := _snow(ribbon.uvs[v].y, parts[k].pair)
			rising = rising and s >= before - 0.001
			before = s
		assert_true(rising, "piece %d" % k)
	assert_near(_snow(ribbon.uvs[0].y, parts[0].pair), 0.0, 0.001)
	assert_near(before, 1.0, 0.001)
	# Put up: a surface for each piece, with the material of its pair.
	terrain._finish_ribbon(ribbon)
	var mesh := terrain._ribbon.mesh
	assert_eq(mesh.get_surface_count(), 4)
	if mesh.get_surface_count() == 4:
		for k in 4:
			assert_eq(mesh.surface_get_material(k), terrain._chunk_ground_material(pairs[k]))
		assert_true(mesh.surface_get_material(0) != mesh.surface_get_material(3))
	assert_true(terrain._ribbon.material_override == null)
	# A route with one ground stays in one piece.
	var plain := _terrain(route)
	var one := plain._build_ribbon(Vector2(p.x, p.z))
	assert_eq(one.parts.size(), 1)
	plain.free()
	terrain.free()


## Across a change of ground the tiles agree along their shared edges and the
## change-over is smooth, also away from the trail (it used to step from tile
## to tile there, each taking the share at its own middle).
func test_tiles_change_ground_smoothly_and_agree_at_their_edges() -> void:
	var terrain := _two_grounds(1000.0)
	var t := terrain.rt
	var n := int(MapTerrain.TILE / 4.0)
	var worst_edge := 0.0
	var worst_step := 0.0
	var least := 1.0
	var most := 0.0
	for off: float in [0.0, 150.0]:                     # the tiles the trail runs through, and a column 150 m east
		var tiles := {}
		var d := 700.0
		while d <= 1300.0:
			var p := t.position_at(t.start + d)
			var key := Vector2i(floori((p.x + off) / MapTerrain.TILE), floori(p.z / MapTerrain.TILE))
			if not tiles.has(key):
				tiles[key] = terrain._build_tile(key, 4.0, false)
			d += 16.0
		assert_true(tiles.size() >= 9)
		for key: Vector2i in tiles:
			var a: Dictionary = tiles[key]
			for j in n + 1:
				for i in n + 1:
					var s := _snow(a.uvs[j * (n + 1) + i].y, a.pair)
					least = minf(least, s)
					most = maxf(most, s)
					if i < n:
						worst_step = maxf(worst_step, absf(s - _snow(a.uvs[j * (n + 1) + i + 1].y, a.pair)))
					if j < n:
						worst_step = maxf(worst_step, absf(s - _snow(a.uvs[(j + 1) * (n + 1) + i].y, a.pair)))
			var next := key + Vector2i(0, 1)
			if tiles.has(next):
				var b: Dictionary = tiles[next]
				for i in n + 1:
					assert_eq(a.verts[n * (n + 1) + i].x, b.verts[i].x)
					worst_edge = maxf(worst_edge, absf(_snow(a.uvs[n * (n + 1) + i].y, a.pair) - _snow(b.uvs[i].y, b.pair)))
	assert_near(least, 0.0, 0.001)                      # (the stretch runs from all grass to all snow)
	assert_near(most, 1.0, 0.001)
	assert_true(worst_edge < 0.001, "tiles differ by %.2f along a shared edge" % worst_edge)
	# The blend's steepest is 1 % a metre: 4 % between points 4 m apart.
	assert_true(worst_step < 0.08, "a step of %.2f between two points 4 m apart" % worst_step)
	terrain.free()
