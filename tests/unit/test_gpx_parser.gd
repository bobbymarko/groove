extends TestCase
## GPX import and the Route model (R41).

const FIXTURE := "res://tests/fixtures/sample.gpx"
var r: Route


func setup() -> void:
	r = GpxParser.parse_file(FIXTURE)


func test_reads_points_across_segments_and_name() -> void:
	assert_true(r != null, GpxParser.last_error)
	assert_eq(r.lats.size(), 21)
	assert_eq(r.name, "Sample Climb")
	assert_true(r.has_elevation)


func test_length_is_haversine() -> void:
	# 0.02° of latitude ≈ 2224 m.
	assert_near(r.length, 2223.9, 2.0)


func test_profile_climbs_then_flattens() -> void:
	assert_near(r.climb, 50.0, 3.0)
	assert_near(r.grade_at(500.0), 4.5, 0.4)      # 5 m per 111 m
	assert_near(r.grade_at(1800.0), 0.0, 0.2)
	assert_near(r.ele_at(0.0), 100.0, 4.0)        # smoothing barely moves the ends
	assert_near(r.ele_at(2000.0), 150.0, 0.5)


func test_latlon_interpolates() -> void:
	var p := r.latlon_at(r.length * 0.5)
	assert_near(p.x, 45.01, 0.0002)
	assert_near(p.y, 7.0, 0.00001)
	assert_near(r.latlon_at(-5.0).x, 45.0, 1e-6)
	assert_near(r.latlon_at(r.length + 50.0).x, 45.02, 1e-6)


func test_no_elevation_is_flat() -> void:
	var gpx := '<gpx><rte><rtept lat="10.0" lon="20.0"/><rtept lat="10.002" lon="20.0"/><rtept lat="10.004" lon="20.0"/></rte></gpx>'
	var flat := GpxParser.parse_bytes(gpx.to_utf8_buffer())
	assert_true(flat != null, GpxParser.last_error)
	assert_false(flat.has_elevation)
	assert_eq(flat.grade_at(200.0), 0.0)
	assert_eq(flat.lats.size(), 3)


func test_rejects_files_without_points() -> void:
	assert_true(GpxParser.parse_bytes("<gpx><trk></trk></gpx>".to_utf8_buffer()) == null)
	assert_true(GpxParser.last_error != "")
	assert_true(GpxParser.parse_bytes("not xml at all".to_utf8_buffer()) == null)


func test_biome_lookup_and_main_biome() -> void:
	r.biomes = [{"from": 0.0, "to": 600.0, "id": "summer", "trees": 1.0, "water": false},
		{"from": 600.0, "to": 2300.0, "id": "winter", "trees": 0.2, "water": true}]
	assert_eq(r.biome_at(100.0).id, "summer")
	assert_eq(r.biome_at(700.0).id, "winter")
	assert_eq(r.biome_at(9999.0).id, "winter")
	assert_eq(r.main_biome(), "winter")


func test_sidecar_cover_becomes_seasonal_scenery() -> void:
	var data: Dictionary = JSON.parse_string(JSON.stringify({"estimated": true, "cover": [
		{"from": 0.0, "to": 1000.0, "kind": "forest_broad", "water": false},
		{"from": 1000.0, "to": 2300.0, "kind": "open", "water": true}]}))
	var r2 := GpxParser.parse_file(FIXTURE)
	RouteLibrary.apply_sidecar(r2, data, 7)          # July at 45° N
	assert_eq(r2.biomes.size(), 2)
	assert_eq(r2.biomes[0].id, "summer")
	assert_true(float(r2.biomes[0].trees) > 1.0)
	assert_true(r2.biomes[1].water)
	assert_true(r2.estimated)
	RouteLibrary.apply_sidecar(r2, data, 10)         # October: the same woods in autumn
	assert_eq(r2.biomes[0].id, "autumn")


func _gpx(body: String) -> Route:
	return GpxParser.parse_bytes(('<?xml version="1.0"?><gpx version="1.1">%s</gpx>' % body).to_utf8_buffer())


## n points 0.001° (111 m) apart going north, each with what `inside` gives for its number.
func _points(n: int, inside: Callable) -> String:
	var out := ""
	for i in n:
		out += '<trkpt lat="%.4f" lon="7.0000">%s</trkpt>' % [45.0 + i * 0.001, inside.call(i)]
	return out


func test_a_point_without_a_place_is_left_out() -> void:
	var good := _points(6, func(i: int) -> String: return "<ele>%d</ele>" % (100 + i))
	var broken := '<trkpt lat="" lon="7.0"><ele>1</ele></trkpt><trkpt><ele>2</ele></trkpt><trkpt lat="95.0" lon="7.0"/><trkpt lat="x" lon="y"/>'
	var got := _gpx("<trk><trkseg>%s%s</trkseg></trk>" % [broken, good])
	assert_true(got != null, GpxParser.last_error)
	assert_eq(got.lats.size(), 6)
	assert_near(got.length, 556.0, 2.0)            # not a leg to 0° N 0° E
	assert_near(got.eles[0], 100.0, 0.001)


func test_the_name_is_the_ride_s_not_a_waypoint_s() -> void:
	var pts := _points(6, func(_i: int) -> String: return "")
	var got := _gpx('<metadata><author><name>Some Body</name></author></metadata><wpt lat="45.0" lon="7.0"><name>Water fountain</name></wpt><trk><name>Evening loop</name><trkseg>%s</trkseg></trk>' % pts)
	assert_true(got != null, GpxParser.last_error)
	assert_eq(got.name, "Evening loop")
	assert_eq(got.lats.size(), 6)                  # (the waypoint is not on the route)


func test_a_missing_height_is_filled_from_its_neighbours() -> void:
	var got := _gpx("<trk><trkseg>%s</trkseg></trk>" % _points(6, func(i: int) -> String:
		if i == 2:
			return ""
		if i == 4:
			return "<ele>unknown</ele>"
		return "<ele>%d</ele>" % (100 + 2 * i)))
	assert_true(got != null, GpxParser.last_error)
	assert_true(got.has_elevation)
	assert_near(got.eles[2], 104.0, 0.001)
	assert_near(got.eles[4], 108.0, 0.001)
	var filled := GpxParser.fill_gaps(PackedFloat64Array([NAN, 5.0, NAN, NAN, 11.0, NAN]))
	assert_eq(filled, PackedFloat64Array([5.0, 5.0, 7.0, 9.0, 11.0, 11.0]))
	assert_eq(GpxParser.fill_gaps(PackedFloat64Array([NAN, NAN])), PackedFloat64Array([0.0, 0.0]))
	var flat := _gpx("<trk><trkseg>%s</trkseg></trk>" % _points(6, func(_i: int) -> String: return ""))
	assert_false(flat.has_elevation)


func test_height_runs_smoothly_into_the_route_s_end() -> void:
	# 778 m of steady climb: the last sample of the profile is 8 m on, not 10.
	var got := _gpx("<trk><trkseg>%s</trkseg></trk>" % _points(8, func(i: int) -> String: return "<ele>%d</ele>" % (100 + 10 * i)))
	var top := got.ele_at(got.length)
	assert_near(top, got._profile[got._profile.size() - 1], 0.000001)
	var before := got.ele_at(got.length - 12.0)
	for k in 24:
		var here := got.ele_at(got.length - 12.0 + (k + 1) * 0.5)
		assert_true(here >= before - 0.0001 and here - before < 0.12, "a step of %.3f m in half a metre at %d" % [here - before, k])
		before = here


## Some exporters write every element with a namespace prefix.
func test_elements_with_a_namespace_prefix_are_read() -> void:
	var gpx := '<?xml version="1.0"?><gpx:gpx xmlns:gpx="http://www.topografix.com/GPX/1/1" version="1.1"><gpx:metadata><gpx:name>Round the lake</gpx:name></gpx:metadata><gpx:trk><gpx:trkseg>'
	for i in 4:
		gpx += '<gpx:trkpt lat="%.4f" lon="7.0"><gpx:ele>%d</gpx:ele><gpx:extensions><x:name>not this</x:name></gpx:extensions></gpx:trkpt>' % [45.0 + i * 0.001, 100 + i * 5]
	gpx += '</gpx:trkseg></gpx:trk></gpx:gpx>'
	var got := GpxParser.parse_bytes(gpx.to_utf8_buffer())
	assert_true(got != null, GpxParser.last_error)
	if got == null:
		return
	assert_eq(got.lats.size(), 4)
	assert_eq(got.name, "Round the lake")
	assert_true(got.has_elevation)
	assert_near(got.eles[3], 115.0, 0.01)


## An empty <ele/> or <name/> has no closing tag: what follows it is not its text.
func test_an_empty_height_or_name_does_not_take_the_next_text() -> void:
	var pts := ""
	for i in 4:
		pts += '<trkpt lat="%.4f" lon="7.0"><ele/><time>2024-05-01T10:00:0%dZ</time><extensions><gpxtpx:TrackPointExtension><gpxtpx:hr>142</gpxtpx:hr><gpxtpx:cad>85</gpxtpx:cad></gpxtpx:TrackPointExtension></extensions></trkpt>' % [45.0 + i * 0.001, i]
	var got := _gpx('<trk><name/><type>Ride</type><trkseg>%s</trkseg></trk><wpt lat="45.0" lon="7.0"><ele>12</ele><name>Hut</name></wpt>' % pts)
	assert_true(got != null, GpxParser.last_error)
	if got == null:
		return
	assert_false(got.has_elevation, "cadence or a waypoint's height was read as a track point's")
	assert_eq(got.eles, PackedFloat64Array([0.0, 0.0, 0.0, 0.0]))
	assert_eq(got.name, "")
	# The same with the long form of an empty element, and a real height after an empty one.
	var mixed := _gpx("<trk><name></name><desc>Not the name</desc><trkseg>%s</trkseg></trk>" % _points(5, func(i: int) -> String:
		return "<ele></ele><hr>150</hr>" if i == 1 else ("<ele/><hr>150</hr>" if i == 3 else "<ele>%d</ele><hr>150</hr>" % (100 + 2 * i))))
	assert_true(mixed != null, GpxParser.last_error)
	if mixed == null:
		return
	assert_true(mixed.has_elevation)
	assert_eq(mixed.name, "")
	assert_near(mixed.eles[1], 102.0, 0.001)        # (filled in from its neighbours, not 150)
	assert_near(mixed.eles[3], 106.0, 0.001)
	assert_near(mixed.eles[4], 108.0, 0.001)


## AllTrails and Wikiloc write the name as <![CDATA[...]]>; others escape an "&".
func test_a_name_in_cdata_or_with_an_escaped_sign_is_read() -> void:
	var pts := _points(6, func(_i: int) -> String: return "")
	var cdata := _gpx('<metadata><name><![CDATA[ Tom & Jerry <loop> ]]></name></metadata><trk><name><![CDATA[not this]]></name><trkseg>%s</trkseg></trk>' % pts)
	assert_true(cdata != null, GpxParser.last_error)
	if cdata != null:
		assert_eq(cdata.name, "Tom & Jerry <loop>")
	# A waypoint's or author's CDATA name is still not the ride's.
	var other := _gpx('<wpt lat="45.0" lon="7.0"><name><![CDATA[Hut]]></name></wpt><trk><trkseg>%s</trkseg></trk>' % pts)
	assert_true(other != null, GpxParser.last_error)
	if other != null:
		assert_eq(other.name, "")
	# Escaped signs come back as the signs themselves, once (not "&amp;", and "&amp;lt;" is "&lt;").
	var amp := _gpx('<trk><name>Coffee &amp; cake &lt;loop&gt; &amp;lt;</name><trkseg>%s</trkseg></trk>' % pts)
	assert_true(amp != null, GpxParser.last_error)
	if amp != null:
		assert_eq(amp.name, "Coffee & cake <loop> &lt;")
