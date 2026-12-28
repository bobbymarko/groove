extends TestCase
## Land cover along a route from an OpenStreetMap answer, and the climate
## that turns it into scenery (R41). No network: a saved Overpass answer.

var route: Route
var elements: Array


func setup() -> void:
	route = GpxParser.parse_file("res://tests/fixtures/sample.gpx")
	elements = JSON.parse_string(FileAccess.get_file_as_string("res://tests/fixtures/overpass_sample.json")).elements


func test_stretches_cover_the_route_with_a_margin() -> void:
	var st := RouteLandCover.stretches_for(route)
	assert_eq(st.size(), 1)
	var box: Rect2 = st[0].bbox
	assert_true(box.position.y < 45.0 - 0.003 and box.end.y > 45.02 + 0.003, str(box))
	assert_true(box.has_point(Vector2(7.0, 45.01)))
	var q := RouteLandCover.query_for(box)
	assert_true(q.contains("[out:json]") and q.contains("leaf") == false and q.contains("waterway"))
	assert_true(q.contains("%.6f" % box.position.y))


func test_forest_then_fields_by_a_lake() -> void:
	var samples := RouteLandCover.classify(route, elements, 0.0, route.length)
	assert_eq(samples[0].kind, "forest_conifer")
	assert_eq(samples[12].kind, "open")
	var cover := RouteLandCover.cover_from_samples(samples, route.length)
	assert_eq(cover.size(), 2, str(cover))      # the 200 m scrub patch joined the field
	assert_eq(cover[0].kind, "forest_conifer")
	assert_near(float(cover[1].from), 900.0, 1.0)
	assert_false(cover[0].water)
	assert_true(cover[1].water)                 # the lake lies within 250 m of the route
	assert_near(float(cover[1].to), route.length)


func test_climate_turns_cover_into_scenery() -> void:
	assert_eq(RouteLandCover.climate_biome("forest_conifer", 45.0, 120.0, 7).id, "summer")
	assert_eq(RouteLandCover.climate_biome("forest_conifer", 45.0, 120.0, 7).mix, "conifer")
	assert_eq(RouteLandCover.climate_biome("scrub", 32.2, 750.0, 3).id, "desert")      # Tucson
	assert_eq(RouteLandCover.climate_biome("open", 46.5, 3300.0, 7).id, "winter")      # above the snow line
	assert_eq(RouteLandCover.climate_biome("open", 60.0, 80.0, 1).id, "winter")        # a Nordic January
	assert_eq(RouteLandCover.climate_biome("open", 45.0, 200.0, 1).id, "autumn")       # a mild lowland January
	assert_eq(RouteLandCover.climate_biome("forest_broad", 62.0, 100.0, 6).id, "birchwood")
	assert_true(RouteLandCover.climate_biome("open", 45.0, 100.0, 7).trees < 0.3)
	assert_eq(RouteLandCover.season(-40.0, 7), "winter")                               # southern hemisphere
	assert_eq(RouteLandCover.season(5.0, 1), "summer")                                 # tropics


func test_a_chosen_season_wins_over_the_month() -> void:
	assert_eq(RouteLandCover.climate_biome("open", 45.0, 200.0, 7, "winter").id, "winter")       # Winter picked: snow, even low down in July
	assert_eq(RouteLandCover.climate_biome("forest_broad", 45.0, 100.0, 1, "spring").id, "spring")
	assert_eq(RouteLandCover.climate_biome("forest_mixed", -40.0, 100.0, 7, "autumn").id, "autumn")
	assert_eq(RouteLandCover.climate_biome("scrub", 32.2, 750.0, 7, "summer").id, "desert")      # a desert stays one


func test_biomes_merge_neighbours_that_look_the_same() -> void:
	var cover := [{"from": 0.0, "to": 900.0, "kind": "open", "water": false},
		{"from": 900.0, "to": 1500.0, "kind": "unknown", "water": false},
		{"from": 1500.0, "to": 2224.0, "kind": "open", "water": false}]
	var b := RouteLandCover.biomes_from_cover(route, cover, 7)
	assert_eq(b.size(), 3)                      # unknown has more trees than open: kept apart
	var same := [{"from": 0.0, "to": 900.0, "kind": "open", "water": false}, {"from": 900.0, "to": 2224.0, "kind": "open", "water": false}]
	assert_eq(RouteLandCover.biomes_from_cover(route, same, 7).size(), 1)


func test_a_timed_out_answer_is_not_empty_land() -> void:
	assert_eq(RouteLandCover.answer_problem({"elements": []}), "")
	assert_true(RouteLandCover.answer_problem({"elements": [], "remark": "runtime error: Query timed out in \"query\" at line 1 after 61 seconds."}) != "")
	assert_true(RouteLandCover.answer_problem("<html>502</html>") != "")


func test_ponds_and_marshes_are_not_water_to_ride_beside() -> void:
	var pond := {"type": "way", "tags": {"natural": "water"}, "geometry": [
		{"lat": 45.005, "lon": 7.0015}, {"lat": 45.005, "lon": 7.0021}, {"lat": 45.0055, "lon": 7.0021},
		{"lat": 45.0055, "lon": 7.0015}, {"lat": 45.005, "lon": 7.0015}]}          # ~47 x 55 m, 120 m off the route
	var marsh := {"type": "way", "tags": {"natural": "wetland"}, "geometry": [
		{"lat": 45.010, "lon": 6.999}, {"lat": 45.010, "lon": 7.001}, {"lat": 45.012, "lon": 7.001},
		{"lat": 45.012, "lon": 6.999}, {"lat": 45.010, "lon": 6.999}]}
	var samples := RouteLandCover.classify(route, [pond, marsh], 0.0, route.length)
	for x in samples:
		assert_false(x.water, "water at %.0f m" % x.d)
	assert_eq(samples[11].kind, "open")                                           # the marsh is open ground


func test_an_unmapped_road_takes_the_land_around_it() -> void:
	# Woods either side of a 400 m-wide unmapped strip along the route.
	var west := {"type": "way", "tags": {"natural": "wood"}, "geometry": [
		{"lat": 44.99, "lon": 6.990}, {"lat": 44.99, "lon": 6.9985}, {"lat": 45.03, "lon": 6.9985},
		{"lat": 45.03, "lon": 6.990}, {"lat": 44.99, "lon": 6.990}]}
	var east := {"type": "way", "tags": {"natural": "wood"}, "geometry": [
		{"lat": 44.99, "lon": 7.0015}, {"lat": 44.99, "lon": 7.010}, {"lat": 45.03, "lon": 7.010},
		{"lat": 45.03, "lon": 7.0015}, {"lat": 44.99, "lon": 7.0015}]}
	var samples := RouteLandCover.classify(route, [west, east], 0.0, route.length)
	assert_eq(samples[5].kind, "forest_mixed")


func test_an_answer_is_read_whole_or_not_at_all() -> void:
	# What the lookup hands its worker: the same samples and squares as the two steps on their own.
	var body := FileAccess.get_file_as_bytes("res://tests/fixtures/overpass_sample.json")
	var cur: Dictionary = RouteLandCover.stretches_for(route)[0]
	var geo := Geo.for_route(route)
	var grid := CoverGrid.new()
	var got := RouteLandCover.digest(body, route, grid, geo, cur)
	assert_eq(got.problem, "")
	assert_eq(got.samples, RouteLandCover.classify(route, elements, 0.0, route.length))
	var direct := CoverGrid.new()
	RouteLandCover.rasterize(direct, elements, geo, RouteLandCover.local_box(geo, cur.bbox))
	assert_false(grid.is_empty())
	assert_eq(grid._blocks, direct._blocks)
	# A server that ran out of time paints nothing and adds no samples.
	var none := CoverGrid.new()
	var late := RouteLandCover.digest('{"elements": [], "remark": "runtime error: Query timed out"}'.to_utf8_buffer(), route, none, geo, cur)
	assert_eq(late.problem, RouteLandCover.RAN_OUT)
	assert_false(late.has("samples"))
	assert_true(none.is_empty())


func _date_line_route() -> Route:
	var r := Route.new()         # Taveuni, Fiji: 4 km east across the 180° line
	for i in 41:
		var lon := 179.98 + i * 0.001
		r.lats.append(-16.8)
		r.lons.append(lon if lon <= 180.0 else lon - 360.0)
		r.eles.append(20.0)
	r.finish()
	return r


func test_a_route_across_the_date_line_stays_one_line() -> void:
	var r := _date_line_route()
	assert_near(r.length, 40.0 * 0.001 * 111320.0 * cos(deg_to_rad(16.8)), 60.0)
	var geo := Geo.for_route(r)
	var a := geo.to_local(r.latlon_at(0.0))
	var b := geo.to_local(r.latlon_at(r.length))
	assert_near(b.x - a.x, r.length, 30.0)               # 4 km wide, not the width of the world
	assert_near(geo.to_local(Vector2(-16.8, -179.99)).x, geo.to_local(Vector2(-16.8, 180.01)).x, 0.01)   # a map point given the usual way lands in the same place
	var tiles := RouteElevation.tiles_for(r)
	assert_true(tiles.size() < 200, str(tiles.size()))    # not a band of tiles right round the world
	for t in tiles:
		assert_true(t.y >= 0 and t.y < (1 << t.x), str(t))
	var st := RouteLandCover.stretches_for(r)
	var q := RouteLandCover.query_for(st[0].bbox)
	assert_true(q.contains(",180.000000)") and q.contains(",-180.000000,"), q.left(200))


## A route that crosses the line and carries on: its later stretches lie wholly
## past 180° as the route counts (180.3), and the map's shapes come back the
## usual way round (-179.7).
func test_a_stretch_wholly_past_the_date_line() -> void:
	var r := Route.new()         # 60 km east along 16.8° S, from 179.9°
	for i in 601:
		var lon := 179.9 + i * 0.001
		r.lats.append(-16.8)
		r.lons.append(lon if lon <= 180.0 else lon - 360.0)
		r.eles.append(20.0)
	r.finish()
	var st := RouteLandCover.stretches_for(r)
	var last: Dictionary = st[-1]
	assert_true((last.bbox as Rect2).position.x > 180.0, str(last.bbox))
	var q := RouteLandCover.query_for(last.bbox)
	assert_eq(q.count("out geom"), 1, q.left(200))                  # one ordinary box, not two halves
	assert_false(q.contains(",18"), q.left(200))                     # no longitude past 180
	assert_true(q.contains(",-179."), q.left(200))
	# A wood over that stretch, given as the map gives it.
	var b: Rect2 = last.bbox
	var wood := []
	for c: Array in [[b.position.y, b.position.x], [b.position.y, b.end.x], [b.end.y, b.end.x], [b.end.y, b.position.x], [b.position.y, b.position.x]]:
		wood.append({"lat": c[0], "lon": c[1] - 360.0})
	var samples := RouteLandCover.classify(r, [{"type": "way", "tags": {"natural": "wood"}, "geometry": wood}], float(last.from), float(last.to))
	assert_true(samples.size() > 10)
	for s in samples:
		assert_eq(s.kind, "forest_mixed")


## cover_from_samples as it was: after every join it started over from the
## first run and walked the whole list again. Kept here only to be compared with.
func _cover_before(samples: Array[Dictionary], length: float) -> Array[Dictionary]:
	var runs: Array[Dictionary] = []
	for s in samples:
		var a := maxf(float(s.d) - RouteLandCover.SAMPLE * 0.5, 0.0)
		var b := minf(float(s.d) + RouteLandCover.SAMPLE * 0.5, length)
		if not runs.is_empty() and runs[-1].kind == s.kind:
			runs[-1].to = b
			runs[-1].wet += (b - a) * (1.0 if s.water else 0.0)
		else:
			runs.append({"from": a, "to": b, "kind": s.kind, "wet": (b - a) * (1.0 if s.water else 0.0)})
	var merged := true
	while merged and runs.size() > 1:
		merged = false
		for i in runs.size():
			var r: Dictionary = runs[i]
			if r.to - r.from >= RouteLandCover.MIN_RUN:
				continue
			var j := i - 1 if i > 0 else i + 1
			if i > 0 and i < runs.size() - 1:
				var left: Dictionary = runs[i - 1]
				var right: Dictionary = runs[i + 1]
				j = i - 1 if left.to - left.from >= right.to - right.from else i + 1
			var into: Dictionary = runs[j]
			into.from = minf(into.from, r.from)
			into.to = maxf(into.to, r.to)
			into.wet += r.wet
			runs.remove_at(i)
			merged = true
			break
		var k := 1
		while k < runs.size():
			if runs[k].kind == runs[k - 1].kind:
				runs[k - 1].to = runs[k].to
				runs[k - 1].wet += runs[k].wet
				runs.remove_at(k)
			else:
				k += 1
	var out: Array[Dictionary] = []
	for r in runs:
		out.append({"from": r.from, "to": r.to, "kind": r.kind, "water": r.wet > 0.3 * (r.to - r.from)})
	if not out.is_empty():
		out[0].from = 0.0
		out[-1].to = length
	return out


func test_patchy_country_merges_as_it_did() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 41
	var kinds := ["open", "forest_mixed", "scrub", "unknown", "barren"]
	for round in 300:
		var n := rng.randi_range(1, 400)
		var samples: Array[Dictionary] = []
		var kind: String = kinds[0]
		for i in n:
			if rng.randf() < [0.1, 0.4, 0.8][round % 3]:
				kind = kinds[rng.randi() % kinds.size()]
			samples.append({"d": (i + 0.5) * RouteLandCover.SAMPLE, "kind": kind, "water": rng.randf() < 0.3})
		var length := n * RouteLandCover.SAMPLE - rng.randf() * 40.0
		var got := RouteLandCover.cover_from_samples(samples, length)
		var was := _cover_before(samples, length)
		if got != was:
			assert_eq(got, was, "round %d" % round)
			return
	assert_true(true)


func test_no_connection_is_not_called_busy() -> void:
	assert_true(RouteLandCover.retry_text(true, 16).begins_with("No connection"))
	assert_true(RouteLandCover.retry_text(true, 16).contains("16 s"))
	assert_true(RouteLandCover.retry_text(false, 8).begins_with("OpenStreetMap is busy"))
