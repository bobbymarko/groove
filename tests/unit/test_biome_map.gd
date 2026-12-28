extends TestCase
## BiomeMap: which biome a point along the trail shows, and the blends between.


func _three() -> BiomeMap:
	var m := BiomeMap.new()
	m.segments.append({"from": -INF, "to": 1000.0, "id": "summer", "trees": 1.0, "water": true, "mix": ""})
	m.segments.append({"from": 1000.0, "to": 2000.0, "id": "desert", "trees": 1.0, "water": false, "mix": ""})
	m.segments.append({"from": 2000.0, "to": INF, "id": "autumn", "trees": 1.0, "water": true, "mix": ""})
	return m


func test_blend_rises_to_half_at_a_boundary_and_swaps() -> void:
	var m := _three()
	assert_eq(float(m.at(500.0).t), 0.0)
	assert_eq(str(m.at(500.0).b.id), "summer")
	assert_near(float(m.at(999.99).t), 0.5, 0.001)
	assert_eq(str(m.at(999.0).a.id), "summer")
	assert_eq(str(m.at(999.0).b.id), "desert")
	assert_eq(str(m.at(1001.0).a.id), "desert")
	assert_eq(str(m.at(1001.0).b.id), "summer")
	assert_eq(float(m.at(1000.0 + BiomeMap.BLEND).t), 0.0)


func test_the_numbers_agree_with_at() -> void:
	# param, water_at, share_of and owner work it out without at()'s Dictionary: the same answers.
	var m := _three()
	var z := -200.0
	while z < 2400.0:
		var w := m.at(z)
		var t := float(w.t)
		assert_near(m.water_at(z), lerpf(1.0 if w.a.water else 0.0, 1.0 if w.b.water else 0.0, t), 1e-6, "water at %f" % z)
		assert_near(m.share_of(z, "desert"), lerpf(1.0 if w.a.id == "desert" else 0.0, 1.0 if w.b.id == "desert" else 0.0, t), 1e-6, "share at %f" % z)
		var va := float(RealFlora.BIOMES.get(w.a.id, {}).get("hills", 1.0))
		var vb := float(RealFlora.BIOMES.get(w.b.id, {}).get("hills", 1.0))
		assert_near(m.param(z, "hills", 1.0), lerpf(va, vb, t), 1e-6, "param at %f" % z)
		var own: Dictionary = m.owner(3.0, z)
		assert_true(own == w.a or own == w.b, "owner at %f" % z)
		if t <= 0.0:
			assert_true(own == w.a, "owner clear of a blend at %f" % z)
		z += 7.3


func test_one_segment_never_blends() -> void:
	var m := BiomeMap.single("summer")
	for z: float in [-5000.0, 0.0, 12345.0]:
		assert_eq(float(m.at(z).t), 0.0)
		assert_eq(m.share_of(z, "summer"), 1.0)
		assert_eq(str(m.owner(1.0, z).id), "summer")
