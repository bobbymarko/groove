extends TestCase
## A biome's plants are made once and kept for the whole run; the quality tier
## can change between rides. What they say about ranges must follow the tier.


func test_undergrowth_ends_follow_a_change_of_tier() -> void:
	var was := RealQuality.tier
	RealQuality.set_tier("high")
	var fl := RealFlora.for_biome("summer")
	var fern: int = fl._pools["fern"][0]
	var herb: int = fl._pools["herb"][0]
	assert_near(float(fl.small_versions(fern, true)[0].end), RealFlora.UNDER_FAR)
	RealQuality.set_tier("low")
	fl = RealFlora.for_biome("summer")
	assert_true(RealFlora.under_far() < RealFlora.UNDER_FAR)
	# The tile is hidden where the material has faded the plant out, not where the last tier's did.
	assert_near(float(fl.small_versions(fern, true)[0].end), RealFlora.under_far())
	assert_near(float(fl.small_versions(herb, false)[0].end), RealFlora.under_low_far())
	var mat := fl.meshes[fern].surface_get_material(0) as ShaderMaterial
	assert_near(float(mat.get_shader_parameter("far_end")), RealFlora.under_far())
	# A bush's close-up hands over where this tier says, in its tile and in its material alike.
	var bush: int = fl._pools["bush"][0]
	var near: Dictionary = fl.small_versions(bush, true)[1]
	assert_near(float(near.end), RealFlora.small_near() + RealFlora.NEAR_FADE * 0.5)
	var near_mat := fl.meshes[bush].surface_get_material(0) as ShaderMaterial
	assert_near(float(near_mat.get_shader_parameter("lod_out")), RealFlora.small_near())
	RealQuality.set_tier(was)
	RealFlora.for_biome("summer")


func test_small_versions_are_kept_until_the_tier_changes() -> void:
	var was := RealQuality.tier
	RealQuality.set_tier("high")
	var fl := RealFlora.for_biome("summer")
	var rock: int = fl._pools["rock"][0]
	var first := fl.small_versions(rock, true)
	assert_eq(first.size(), 3)                    # cheap version, close-up, shadow caster
	assert_true(is_same(first, fl.small_versions(rock, true)))
	assert_eq(fl.small_versions(rock, false).size(), 1)
	RealQuality.set_tier("medium")
	assert_false(is_same(first, fl.small_versions(rock, true)))
	RealQuality.set_tier(was)


func test_a_small_scenes_plants_follow_the_tier_too() -> void:
	var was := RealQuality.tier
	RealQuality.set_tier("high")
	RealFlora.for_scene("summer")
	RealQuality.set_tier("low")
	var f := RealFlora.for_scene("summer")
	var seen := 0
	for lm: Array in f._lod_mats:
		var m := lm[0] as ShaderMaterial
		if lm[1] == "near":
			assert_near(float(m.get_shader_parameter("lod_out")), RealFlora.near_range())
			seen += 1
		elif lm[1] == "mid":
			assert_near(float(m.get_shader_parameter("lod_in")), RealFlora.near_range())
			# No pictures here: the middle version carries on, and sways, all the way out.
			assert_near(float(m.get_shader_parameter("lod_out")), 100000.0)
			assert_near(float(m.get_shader_parameter("far_end")), 100000.0)
			assert_near(float(m.get_shader_parameter("sway_end")), 100000.0)
			seen += 1
	assert_true(seen >= 2)
	RealQuality.set_tier(was)
	RealFlora.for_scene("summer")


func test_rocks_share_their_corners() -> void:
	for lod in 2:
		var m := PlantGen.rock(700, null, Color(0.4, 0.39, 0.37), 0, lod)
		var a: Array = m.surface_get_arrays(0)
		var verts: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var idx: PackedInt32Array = a[Mesh.ARRAY_INDEX]
		assert_true(idx.size() > 0 and idx.size() % 3 == 0)
		assert_true(verts.size() < idx.size())
		var top := 0
		for i in idx:
			top = maxi(top, i)
		assert_eq(top, verts.size() - 1)


func test_tree_kinds_are_picked_by_the_biomes_shares() -> void:
	var fl := RealFlora.for_biome("summer")
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var spruce := 0
	for i in 2000:
		if fl._spruce.has(fl._pick_tree(rng)):
			spruce += 1
	assert_near(float(spruce) / 2000.0, 0.25, 0.04)      # summer: a quarter spruce
	# A map's conifer wood is nearly all spruce.
	spruce = 0
	for i in 2000:
		if fl._spruce.has(fl._pick_tree(rng, 1)):
			spruce += 1
	assert_true(spruce > 1700)
