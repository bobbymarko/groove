extends TestCase
## The realistic look's quality tiers and the render-scale governor's rule (R15, R43).


func test_gpu_names_pick_the_default_tier() -> void:
	assert_eq(RealQuality.default_for_gpu("Apple M4 Pro"), "high")
	assert_eq(RealQuality.default_for_gpu("Apple M2 Max"), "high")
	assert_eq(RealQuality.default_for_gpu("Apple M1 Ultra"), "high")
	assert_eq(RealQuality.default_for_gpu("Apple M1"), "medium")
	assert_eq(RealQuality.default_for_gpu("Apple M3"), "medium")
	assert_eq(RealQuality.default_for_gpu("NVIDIA GeForce RTX 4090"), "medium")
	assert_eq(RealQuality.default_for_gpu(""), "medium")


func test_tiers_get_cheaper_downwards() -> void:
	var lo: Dictionary = RealQuality.TABLE.low
	var med: Dictionary = RealQuality.TABLE.medium
	var hi: Dictionary = RealQuality.TABLE.high
	assert_true(float(lo.scale_max) < float(med.scale_max) and float(med.scale_max) < float(hi.scale_max))
	assert_true(float(lo.scale_max_pc) < float(med.scale_max_pc) and float(med.scale_max_pc) <= float(hi.scale_max_pc))
	assert_true(float(hi.scale_max_pc) <= 1.0 and float(hi.scale_max) <= float(hi.scale_max_pc))
	assert_true(RealQuality.scale_start() <= RealQuality.scale_max())
	assert_true(int(lo.shadow_splits) < int(hi.shadow_splits) and float(lo.shadow_dist) < float(med.shadow_dist) and float(med.shadow_dist) < float(hi.shadow_dist))
	assert_true(float(lo.forest_density) < float(med.forest_density) and float(med.forest_density) < float(hi.forest_density))
	assert_eq(RealQuality.normalize("bogus"), "high")


func test_grass_rings_thin_with_the_tier() -> void:
	var base := RealGrass.RINGS
	RealQuality.set_tier("high")
	assert_eq(RealQuality.grass_rings(base).size(), 3)
	assert_eq(float(RealQuality.grass_rings(base)[2].out), 56.0)
	RealQuality.set_tier("low")
	assert_eq(RealQuality.grass_rings(base).size(), 2)
	RealQuality.set_tier("medium")
	assert_true(float(RealQuality.grass_rings(base)[2].out) < 56.0)
	RealQuality.set_tier("high")


func _st(scale: float, since := 10.0, calm := 0.0, fast := 0.0, wait := 20.0, probing := false, probe_t := 0.0) -> Dictionary:
	var st := RealQuality.new_state(scale)
	st.merge({"since_change": since, "calm": calm, "fast": fast, "wait": wait, "probing": probing, "probe_t": probe_t}, true)
	return st


func test_steps_down_over_budget() -> void:
	assert_near(float(RealQuality.govern(_st(0.67), 19.0, 0.016, 0.67).scale), 0.62, 0.001)
	assert_near(float(RealQuality.govern(_st(0.67), 17.5, 0.016, 0.67).scale), 0.67, 0.001)   # inside the 6 % margin
	assert_near(float(RealQuality.govern(_st(0.4), 40.0, 0.016, 0.67).scale), 0.4, 0.001)      # the floor


func test_waits_between_changes() -> void:
	assert_near(float(RealQuality.govern(_st(0.67, 1.0), 30.0, 0.016, 0.67).scale), 0.67, 0.001)
	assert_near(float(RealQuality.govern(_st(0.5, 1.0, 0.0, 9.0), 9.0, 0.016, 0.67).scale), 0.5, 0.001)


func test_steps_up_when_headroom_is_visible() -> void:
	assert_near(float(RealQuality.govern(_st(0.5, 10.0, 0.0, 4.0), 9.0, 0.016, 0.67).scale), 0.55, 0.001)
	assert_near(float(RealQuality.govern(_st(0.5, 10.0, 0.0, 1.0), 9.0, 0.016, 0.67).scale), 0.5, 0.001)   # not long enough


func test_failed_fast_step_does_not_ping_pong_or_prevent_recovery() -> void:
	var s := RealQuality.govern(_st(0.57), 11.0, 4.1, 0.77)
	assert_near(float(s.scale), 0.62, 0.001)
	s = RealQuality.govern(s, 14.0, 3.5, 0.77, true)
	s = RealQuality.govern(s, 11.0, 4.1, 0.77)
	assert_near(float(s.scale), 0.57, 0.001)
	s = RealQuality.govern(s, 19.0, 0.02, 0.77)
	assert_near(float(s.scale), 0.52, 0.001)
	s = RealQuality.govern(s, 11.0, 4.1, 0.77)
	assert_near(float(s.scale), 0.57, 0.001)
	s = RealQuality.govern(s, 11.0, 12.0, 0.77)
	assert_near(float(s.scale), 0.62, 0.001)


func test_fast_display_cannot_probe_past_the_headroom_check() -> void:
	var s := RealQuality.govern(_st(0.67, 30.0, 30.0), 12.7, 0.02, 0.77, false, false)
	assert_near(float(s.scale), 0.67, 0.001)
	assert_false(s.probing)


func test_probe_after_calm_and_back_off_when_it_fails() -> void:
	var s := RealQuality.govern(_st(0.5, 10.0, 20.0), 16.7, 0.016, 0.67)
	assert_near(float(s.scale), 0.55, 0.001)
	assert_true(s.probing)
	# Over budget after the probe: undone, and the wait doubles.
	s.since_change = 4.0
	s = RealQuality.govern(s, 19.0, 0.016, 0.67)
	assert_near(float(s.scale), 0.5, 0.001)
	assert_false(s.probing)
	assert_near(float(s.wait), 40.0, 0.001)
	# The wait is capped.
	var capped := _st(0.55, 10.0, 0.0, 0.0, 250.0, true, 1.0)
	assert_near(float(RealQuality.govern(capped, 19.0, 0.016, 0.67).wait), 300.0, 0.001)


func test_probe_that_holds_resets_the_wait() -> void:
	var s := _st(0.55, 8.0, 0.0, 0.0, 80.0, true, 5.99)
	s = RealQuality.govern(s, 16.7, 0.02, 0.67)
	assert_false(s.probing)
	assert_near(float(s.wait), 20.0, 0.001)
	assert_near(float(s.scale), 0.55, 0.001)


func test_tier_change_clamps_at_once() -> void:
	assert_near(float(RealQuality.govern(_st(0.67, 0.0), 14.0, 0.016, 0.5).scale), 0.5, 0.001)
	assert_near(float(RealQuality.govern(_st(0.3, 0.0), 14.0, 0.016, 0.5).scale), 0.4, 0.001)
	assert_near(float(RealQuality.govern(_st(0.62, 10.0, 0.0, 20.0), 5.0, 0.016, 0.59).scale), 0.59, 0.001)


## One simulated ride: a GPU with frame cost a + b * scale^2 on a display with the
## given refresh interval; the displayed frame time is max(cost, refresh) and is
## smoothed over 2 s like RealLook does. Returns {scale, changes: [[time, scale]...]}.
func _simulate(a: float, b: float, refresh_ms: float, ceiling: float, seconds: float) -> Dictionary:
	var dt := 1.0 / 60.0
	var st := RealQuality.new_state(minf(0.5, ceiling))
	var avg := 0.0
	var log: Array = []
	var t := 0.0
	while t < seconds:
		var cost := maxf(a + b * st.scale * st.scale, refresh_ms)
		avg = cost if avg <= 0.0 else lerpf(avg, cost, 1.0 - exp(-dt / 2.0))
		var before: float = st.scale
		st = RealQuality.govern(st, avg, dt, ceiling)
		if not is_equal_approx(before, float(st.scale)):
			log.append([t, float(st.scale)])
		t += dt
	return {"scale": st.scale, "changes": log}


func test_60hz_display_with_a_heavy_scene_settles_and_only_probes() -> void:
	# 22 ms at 0.67, 16.1 ms at 0.55, 18.4 ms at 0.6: 0.55 is the best that holds.
	var r := _simulate(4.0, 40.0, 16.67, 0.67, 900.0)
	var log: Array = r.changes
	assert_true(float(r.scale) <= 0.56, "ends at %.2f" % float(r.scale))
	var late := 0
	var above := 0
	for c: Array in log:
		if float(c[0]) > 120.0:
			late += 1
		if float(c[1]) > 0.56:
			above += 1
	# After settling, changes come only as probe pairs (up, then back down) at backed-off intervals.
	assert_true(late <= 8, "%d changes after 120 s" % late)
	assert_true(above <= 6, "%d probes above the settled scale" % above)
	var gaps: Array[float] = []
	var last_up := -1.0
	for c: Array in log:
		if float(c[1]) > 0.56 and float(c[0]) > 120.0:
			if last_up >= 0.0:
				gaps.append(float(c[0]) - last_up)
			last_up = float(c[0])
	for i in range(1, gaps.size()):
		assert_true(gaps[i] > gaps[i - 1], "probe gaps grow: %s" % str(gaps))


func test_120hz_display_with_headroom_climbs_to_the_ceiling_and_stays() -> void:
	var r := _simulate(3.0, 15.0, 8.33, 0.67, 300.0)
	assert_near(float(r.scale), 0.67, 0.001)
	for c: Array in r.changes:
		assert_true(float(c[0]) < 60.0, "no change after the climb (change at %.0f s)" % float(c[0]))


func test_repeated_misses_lower_scale_even_when_the_mean_is_good() -> void:
	var w := RealQuality.FrameWindow.new()
	for i in 120:
		w.sample(18.0 if i % 10 == 0 else 15.0)
	assert_true(w.overloaded(15.3))
	var next := RealQuality.govern(_st(0.67), 15.3, 0.016, 0.77, w.overloaded(15.3))
	assert_near(float(next.scale), 0.62, 0.001)
	for i in 120:
		w.sample(15.0)
	assert_false(w.overloaded(15.0))


func test_near_budget_frames_hold_resolution_until_they_expire() -> void:
	var w := RealQuality.FrameWindow.new()
	for i in 120:
		w.sample(15.5 if i % 40 == 0 else 11.0)
	assert_false(w.has_headroom())
	assert_false(w.overloaded(11.1))
	w.sample(11.0)
	assert_true(w.has_headroom())
	w.reset()
	for i in 120:
		w.sample(11.0)
	assert_true(w.has_headroom())


func test_refresh_jitter_and_one_stall_do_not_lower_scale() -> void:
	var w := RealQuality.FrameWindow.new()
	for i in 120:
		w.sample(16.4 if i % 2 == 0 else 16.94)
	assert_false(w.overloaded(16.67))
	for i in 120:
		w.sample(17.1)
	assert_true(w.overloaded(17.1))
	w.reset()
	for i in 119:
		w.sample(17.1)
	assert_false(w.overloaded(17.1))
	w.reset()
	for i in 120:
		w.sample(38.0 if i == 80 else 14.0)
	assert_false(w.overloaded(14.2))


func test_strip_uses_signed_grass_offsets_and_shared_vertices() -> void:
	var t := Trail.new()
	var ts := TerrainStreamer.new(t)
	ts.use_real_ground("grass", RealFlora.for_biome("summer"))
	var z := 96.0
	var x := t.x_at(z)
	var left := ts.grass_at(floorf(x), z)
	var right := ts.grass_at(floorf(x) + 1.0, z)
	assert_near(lerpf(left.y, right.y, x - floorf(x)), 0.0, 0.0001)
	var cols := ts._fine_columns
	var grid := ts._grid_arrays(z, cols, 0.5, t)
	var rows := int(TerrainStreamer.CHUNK_LEN / 0.5)
	assert_eq(grid.verts.size(), (rows + 1) * cols.size())
	assert_eq(grid.indices.size(), rows * (cols.size() - 1) * 6)
	assert_eq(grid.wear.size(), grid.verts.size())
	assert_eq(grid.indices[-2], grid.verts.size() - 1)
	var next := ts._grid_arrays(z + TerrainStreamer.CHUNK_LEN, cols, 0.5, t)
	for i in cols.size():
		assert_eq(grid.verts[rows * cols.size() + i], next.verts[i])
		assert_eq(grid.wear[rows * cols.size() + i], next.wear[i])
	ts.free()


func test_rock_cut_leaves_the_wheel_line_and_downhill_bank_unchanged() -> void:
	var t := Trail.new()
	var ts := TerrainStreamer.new(t)
	ts.use_real_ground("grass", RealFlora.for_biome("summer"))
	var z := 1070.0
	var x := t.x_at(z)
	var trail := ts.surface(x, z)
	var downhill := ts.height(x + 6.0, z)
	var face := ts.height(x - 6.0, z)
	assert_near(ts.grass_at(x - 6.0, z).z, 0.0, 0.0001)
	ts.real_ground = false
	assert_near(ts.surface(x, z), trail, 0.0001)
	assert_near(ts.height(x + 6.0, z), downhill, 0.0001)
	assert_true(face > ts.height(x - 6.0, z) + 2.0)
	ts.free()


func test_grove_is_repeatable_and_keeps_trunks_off_the_track() -> void:
	var t := Trail.new()
	var ts := TerrainStreamer.new(t)
	var fl := RealFlora.for_biome("summer")
	ts.use_real_ground("grass", fl)
	var woods := fl.scatter(648.0, 24.0, 70.0, 1.45, t, ts.height, ts.water_depth_u)
	var again := fl.scatter(648.0, 24.0, 70.0, 1.45, t, ts.height, ts.water_depth_u)
	var close := 0
	for id: int in fl._broad:
		if not woods.has(id):
			continue
		assert_eq(woods[id][0], again[id][0])
		for tree: Transform3D in woods[id][0]:
			var d := absf(tree.origin.x - t.x_at(tree.origin.z))
			assert_true(d > 2.6)
			if d < 3.9:
				close += 1
	assert_true(close >= 4)
	ts.free()


func test_plant_visibility_pad_covers_off_centre_and_single_plants() -> void:
	var mesh := BoxMesh.new()
	mesh.size = Vector3(2.0, 10.0, 2.0)
	var trees: Array[Transform3D] = []
	for x: float in [-30.0, 11.0, 19.0]:
		trees.append(Transform3D(Basis.IDENTITY, Vector3(x, 0.0, 0.0)))
	var pad := TerrainStreamer._plant_pad(mesh, trees, [0, 1, 2], Vector3.ZERO)
	assert_true(pad >= 30.0)
	assert_true(TerrainStreamer._plant_pad(mesh, trees, [0], trees[0].origin) < 5.0)


func test_creek_bed_and_ledge_masks_match_the_coarse_bank() -> void:
	var t := Trail.new()
	var ts := TerrainStreamer.new(t)
	ts.use_real_ground("grass", RealFlora.for_biome("summer"))
	var width := ts._fine_columns.size()
	for z0: float in [408.0, 1056.0]:
		var fine := ts._grid_arrays(z0, ts._fine_columns, 0.5, t)
		var coarse := ts._grid_arrays(z0, ts._coarse_columns_l, TerrainStreamer.RES, t)
		var stride := ts._coarse_columns_l.size()
		for row in 12:
			var lo: float = coarse.wear[(row + 1) * stride - 1].y
			var hi: float = coarse.wear[(row + 2) * stride - 1].y
			for step in 4:
				assert_near(fine.wear[(4 * row + step) * width].y, lerpf(lo, hi, step * 0.25), 0.0001)
		var centre := ts._fine_columns.bsearch(-0.01)
		if z0 == 408.0:
			assert_true(fine.wear[24 * width + centre].y < -0.95)
		else:
			assert_near(fine.wear[24 * width + centre].y, 0.0, 0.0001)
			assert_true(fine.wear[24 * width].y > 0.95)
	ts.free()


func test_short_blades_keep_the_same_shape_across_rings() -> void:
	var a: Dictionary = RealGrass.RINGS[0].duplicate()
	var b: Dictionary = RealGrass.RINGS[1].duplicate()
	a.flower = 0.0
	b.flower = 0.0
	var mat := StandardMaterial3D.new()
	var fine := RealGrass._tuft(a, mat, true, 7, 7)
	var mid := RealGrass._tuft(b, mat, false, 7, 7)
	var fv := fine.surface_get_arrays(0)
	var mv := mid.surface_get_arrays(0)
	assert_eq(fv[Mesh.ARRAY_VERTEX], mv[Mesh.ARRAY_VERTEX])
	assert_eq(fv[Mesh.ARRAY_INDEX], mv[Mesh.ARRAY_INDEX])
	assert_true(fv[Mesh.ARRAY_VERTEX].size() < 7 * 5)


func test_grove_opens_downhill_and_keeps_crossings_clear() -> void:
	for block in range(-3, 9):
		var z := 676.0 + block * 690.0
		var span := RealFlora._grove_span(z)
		var centre := (span.x + span.y) * 0.5
		var opening := span.y + 26.0
		assert_eq(RealFlora._grove_span(opening), span)
		assert_near(RealFlora._overlook(centre, 8.0, INF), 0.0, 0.0001)
		assert_near(RealFlora._overlook(opening, 8.0, INF), 1.0, 0.0001)
		assert_near(RealFlora._overlook(opening, -8.0, INF), 0.0, 0.0001)
		assert_near(RealFlora._overlook(opening, 70.0, INF), 0.0, 0.0001)
		assert_near(RealFlora._overlook(opening, 8.0, opening), 0.0, 0.0001)


func test_canopy_follows_the_trunk_while_contact_stays_at_the_root() -> void:
	var fl := RealFlora.for_biome("summer")
	var foot := Vector3(8.0, 2.0, 372.0)
	var lean := Basis(Vector3.BACK, 0.14).scaled(Vector3.ONE * 1.1)
	var placed := {}
	RealFlora._put(placed, fl._broad[0], Transform3D(lean, foot), Color.WHITE)
	var blobs := RealShade.blobs({"summer": placed}, {}, fl)
	assert_eq(blobs.size(), 2 * RealShade.BLOB_FLOATS)
	assert_near(blobs[8], foot.x + lean.y.x * 7.0, 0.0001)
	assert_near(blobs[9], foot.z, 0.0001)
	assert_true(blobs[11] > 0.0)
	assert_near(blobs[20], foot.x, 0.0001)
	assert_near(blobs[21], foot.z, 0.0001)
	assert_true(blobs[23] < 0.0)


func test_overlook_shelf_belongs_to_one_chunk_and_keeps_clear_of_the_trail() -> void:
	var t := Trail.new()
	var fl := RealFlora.for_biome("summer")
	var ground := func(_x: float, _z: float) -> float: return 2.0
	var dry := func(_x: float, _z: float) -> float: return 9.0
	var count := 0
	for z0: float in [720.0, 732.0]:
		var placed := {}
		fl._shelf(placed, z0, 12.0, t, ground, dry, INF)
		assert_true(not placed.is_empty())
		for mi: int in placed:
			for rock: Transform3D in placed[mi][0]:
				count += 1
				assert_true(rock.origin.z >= z0 and rock.origin.z < z0 + 12.0)
				assert_true(rock.origin.x - t.x_at(rock.origin.z) > 2.7)
	assert_eq(count, 11)
	var crossing := {}
	fl._shelf(crossing, 720.0, 24.0, t, ground, dry, 730.0)
	assert_true(crossing.is_empty())


func test_fast_average_with_slow_frames_holds_scale_until_they_clear() -> void:
	var w := RealQuality.FrameWindow.new()
	w.sample(18.0)
	for i in 118:
		w.sample(11.6)
	w.sample(17.1)
	assert_true(not w.overloaded(12.0))
	assert_true(not w.has_headroom())
	var st := RealQuality.govern(_st(0.52, 10.0, 1.0, 3.99), 12.0, 0.02, 0.77, false, w.has_headroom())
	assert_near(st.scale, 0.52, 0.001)
	assert_near(st.fast, 0.0, 0.001)
	w.sample(11.6)
	assert_true(w.has_headroom())
	for i in 250:
		st = RealQuality.govern(st, 12.0, 0.0161, 0.77, false, w.has_headroom())
	assert_near(st.scale, 0.57, 0.001)


func test_meadow_drifts_repeat_and_avoid_water_and_trail() -> void:
	var fl := RealFlora.for_biome("summer")
	var t := Trail.new()
	var ground := func(_x: float, _z: float) -> float: return 0.0
	var dry := func(_x: float, _z: float) -> float: return 9.0
	var wet := func(_x: float, _z: float) -> float: return 1.0
	var first := {}
	fl._wildflowers(first, 240.0, 24.0, 1.45, t, ground, dry, INF)
	var second := {}
	fl._wildflowers(second, 240.0, 24.0, 1.45, t, ground, dry, INF)
	assert_eq(first, second)
	assert_true(first.has(fl._pools["butterfly"][0]))
	assert_true(first.has(fl._pools["fireweed"][0]))
	for mi: int in first:
		for xf: Transform3D in first[mi][0]:
			assert_true(xf.origin.z >= 240.0 and xf.origin.z < 264.0)
			assert_true(absf(xf.origin.x - t.x_at(xf.origin.z)) > 1.45)
	var excluded := {}
	fl._wildflowers(excluded, 240.0, 24.0, 1.45, t, ground, dry, 260.0)
	fl._wildflowers(excluded, 240.0, 24.0, 1.45, t, ground, wet, INF)
	assert_true(excluded.is_empty())


func test_autumn_leaves_have_a_broadleaf_anchor_and_do_not_cast_shadows() -> void:
	var fl := RealFlora.for_biome("autumn")
	assert_false(fl._has("butterfly"))
	var t := Trail.new()
	var ts := TerrainStreamer.new(t)
	ts.use_real_ground("grass", fl)
	var woods := fl.scatter(648.0, 24.0, 70.0, 1.45, t, ts.height, ts.water_depth_u)
	var fall: int = fl._pools["fall"][0]
	assert_eq(fl.small_versions(fall, true)[0].cast, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	var trunks := {}
	for mi: int in fl._broad:
		if woods.has(mi):
			for tree: Transform3D in woods[mi][0]:
				trunks[Vector2(tree.origin.x, tree.origin.z)] = true
	assert_true(woods.has(fall))
	for leaf: Transform3D in woods[fall][0]:
		assert_true(trunks.has(Vector2(leaf.origin.x, leaf.origin.z)))
	ts.free()


func test_bank_trees_lean_toward_water_and_clear_the_bridge() -> void:
	var t := Trail.new()
	var ts := TerrainStreamer.new(t)
	var fl := RealFlora.for_biome("summer")
	ts.use_real_ground("grass", fl)
	var c := ts.creek_near(419.0)
	var placed := {}
	ts._creek_rocks(c, t, placed, fl)
	var count := 0
	for mi: int in fl._broad:
		if not placed.has(mi):
			continue
		for tree: Transform3D in placed[mi][0]:
			var offset := tree.origin.x - t.x_at(tree.origin.z)
			var bank := tree.origin.z - ts._creek_z(offset, c)
			assert_true(offset < -8.0)
			assert_true(absf(bank) > ts._creek_half(offset))
			assert_true(tree.basis.y.z * bank < 0.0)
			count += 1
	assert_eq(count, 6)
	ts.free()


func test_branch_occlusion_fades_out_from_the_socket() -> void:
	var b := PlantGen.Builder.new()
	PlantGen.tube(b, PackedVector3Array([Vector3.ZERO, Vector3.UP]), PackedFloat32Array([0.2, 0.1]), 5, Color.WHITE, 0.4, 0.0)
	assert_near(b.c[0].a, 0.4, 0.001)
	assert_near(b.c[-1].a, 1.0, 0.001)


func test_bounce_follows_daylight_and_shelters_from_rain() -> void:
	var grass: Color = RealLook.GROUND_ALBEDO["grass"]
	var noon := RealLook.bounce_light(grass, Color.WHITE, 1.0, 0.0, false)
	var autumn := RealLook.bounce_light(grass, Color.WHITE, 1.0, 0.0, true)
	assert_true(noon.y > noon.x)
	assert_true(autumn.x > autumn.y)
	assert_eq(RealLook.bounce_light(grass, Color.WHITE, 0.0, 0.0, false), Vector4.ZERO)
	assert_eq(RealLook.bounce_light(grass, Color.WHITE, 1.0, 1.0, true), Vector4.ZERO)
	assert_eq(RealLook.bounce_light(grass, Color.WHITE, 1.0, 0.5, false), noon * 0.5)


func test_trail_banks_repeat_clear_the_wheel_and_skip_bridges() -> void:
	var fl := RealFlora.for_biome("summer")
	var t := Trail.new()
	var trees := []
	for i in 12:
		var z := 649.0 + i * 1.8
		trees.append([t.x_at(z) + (3.0 if i % 2 else -3.0), z])
	var first := {}
	var second := {}
	fl._trail_banks(first, 648.0, 24.0, t, INF, trees)
	fl._trail_banks(second, 648.0, 24.0, t, INF, trees)
	assert_eq(first, second)
	var root: int = fl._pools["bank_root"][0]
	var stone: int = fl._pools["stone"][0]
	assert_true(first.has(root) and first.has(stone))
	for mi: int in first:
		var vertices: PackedVector3Array = fl.meshes[mi].surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		for xf: Transform3D in first[mi][0]:
			assert_true(xf.basis.determinant() > 0.0)
			for v: Vector3 in vertices:
				var world := xf * v
				assert_true(world.z >= 648.0 and world.z < 672.0)
				assert_true(absf(world.x - t.x_at(world.z)) > 0.21)
	var bridge := {}
	fl._trail_banks(bridge, 648.0, 24.0, t, 660.0, trees)
	assert_true(bridge.is_empty())


func test_exposed_root_tucks_into_the_bank_at_both_ends() -> void:
	var t := Trail.new()
	var roots := PlantGen.bank_root(null, Color.WHITE)
	var vertices: PackedVector3Array = roots.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	for side: float in [-1.0, 1.0]:
		var z := 654.0
		var xf := Transform3D(RealFlora._bank_frame(t, z, side, 1.4), Vector3(t.x_at(z), t.h_at(z), z))
		var exposed := false
		for v: Vector3 in vertices:
			var world := xf * v
			var d := absf(world.x - t.x_at(world.z))
			var height := world.y - t.h_at(world.z) - TerrainStreamer._groove(d)
			if v.x < 0.46 or v.x > 1.25:
				assert_true(height < 0.0)
			if height > 0.03:
				exposed = true
		assert_true(exposed)


func test_creek_steps_preserve_the_pool_and_never_flow_uphill() -> void:
	var last := 0.0
	var steep := 0
	for i in 501:
		var d := i * 0.05
		var step := TerrainStreamer._creek_steps(d)
		if d < 2.0 or d > 24.0:
			assert_near(step, 0.0, 0.00001)
		var h := d * 0.32 + step
		assert_true(h >= last)
		if h - last > 0.05:
			steep += 1
		last = h
	assert_true(steep > 12)


func test_creek_wake_splits_around_a_rock_then_closes_behind_it() -> void:
	var left := TerrainStreamer._wake(0.0, -0.86, 1.0)
	var right := TerrainStreamer._wake(0.0, 0.86, 1.0)
	assert_near(left.x, right.x, 0.001)
	assert_true(right.x > 0.9 and right.y > 0.0 and left.y < 0.0)
	assert_true(TerrainStreamer._wake(2.0, 0.45, 1.0).y < 0.0)
	assert_eq(TerrainStreamer._wake(-2.0, 0.5, 1.0), Vector2.ZERO)
	assert_eq(TerrainStreamer._wake(4.5, 0.5, 1.0), Vector2.ZERO)


func test_creek_mesh_keeps_flow_continuous_and_wakes_on_the_boulders() -> void:
	var t := Trail.new()
	var ts := TerrainStreamer.new(t)
	var fl := RealFlora.for_biome("summer")
	ts.use_real_ground("grass", fl)
	var c := ts.creek_near(420.0)
	var boulders := ts._creek_rocks(c, t, {}, fl)
	assert_true(boulders.size() > 0)
	var stream := ts._creek_arrays(c, t, boulders)
	var empty := ts._creek_arrays(c, t)
	assert_eq(stream.verts, empty.verts)
	assert_eq(stream.uvs, empty.uvs)
	var last := -INF
	var wakes := 0
	var falls := 0
	var count: int = stream.verts.size()
	assert_true(count < 16000)
	for i in count:
		var uv: Vector2 = stream.uvs[i]
		var paint: Color = stream.colors[i]
		if is_zero_approx(uv.x):
			assert_true(uv.y > last)
			last = uv.y
		if paint.g > (empty.colors[i] as Color).g + 0.1:
			wakes += 1
		if paint.a > 0.5:
			falls += 1
	assert_true(wakes > 0 and falls > 0)
	ts.free()


func test_distant_range_wraps_without_a_seam_and_leaves_the_sea_open() -> void:
	var horizon := FarRange.new()
	horizon.build(900.0, RealFlora.BIOMES["coast"])
	var data := horizon.mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = data[Mesh.ARRAY_NORMAL]
	var relief: PackedVector2Array = data[Mesh.ARRAY_TEX_UV]
	var highest := 0.0
	for row in FarRange.RING_COUNT:
		var start := row * (FarRange.AROUND + 1)
		var end := start + FarRange.AROUND
		assert_eq(vertices[start], vertices[end])
		assert_eq(normals[start], normals[end])
		assert_eq(relief[start], relief[end])
		assert_true(vertices[start].y < 0.0)
	for point in vertices:
		highest = maxf(highest, point.y)
		assert_true(point.length() < FarRange.REACH)
	assert_true(highest > 500.0)
	horizon.free()


func test_low_sun_keeps_mist_but_reduces_glare_across_the_valley() -> void:
	var look := RealLook.new()
	look.env = Environment.new()
	look.sun = DirectionalLight3D.new()
	look.sun.light_energy = 3.0
	look.mist = 0.6
	look._set_haze(0.26, 1.0, 0.0)
	var sunrise := look.sun.light_volumetric_fog_energy
	var haze := look.env.volumetric_fog_density
	var scatter := look.env.fog_sun_scatter
	assert_true(sunrise > 0.0 and sunrise < 0.5)
	assert_true(haze > 0.0 and look.env.fog_height_density > 0.0)
	assert_near(look.sun.light_energy, 3.0, 0.0001)
	look.mist = 0.0
	look._set_haze(0.48, 1.0, 0.0)
	assert_true(look.sun.light_volumetric_fog_energy > sunrise)
	assert_true(look.sun.light_volumetric_fog_energy < 1.0)
	assert_true(look.env.fog_sun_scatter > scatter)
	look._set_haze(0.8, 1.0, 0.0)
	assert_near(look.sun.light_volumetric_fog_energy, 1.0, 0.0001)
	assert_near(look.env.volumetric_fog_density, 0.0016, 0.000001)
	assert_near(look.env.fog_height_density, 0.0, 0.000001)
	look.sun.free()
	look.free()


func test_clear_sun_correction_resets_in_rain_and_at_night() -> void:
	var look := RealLook.new()
	look.env = Environment.new()
	look.sun = DirectionalLight3D.new()
	for rain in [0.0, 1.0]:
		look._set_haze(0.25, 1.0, 0.0)
		look._set_haze(0.25, 0.0, rain)
		assert_near(look.sun.light_volumetric_fog_energy, 1.0, 0.0001)
		assert_near(look.env.volumetric_fog_anisotropy, 0.48, 0.0001)
		assert_near(look.env.volumetric_fog_density, 0.0016 + 0.005 * rain, 0.000001)
		assert_near(look.env.fog_density, 0.00046 + RealLook.RAIN_FOG * rain, 0.000001)
	look.sun.free()
	look.free()


## TerrainStreamer._land as it was before it learned to answer early on the
## trail (and to work the river out once): kept here only to be compared with.
class LandBefore extends TerrainStreamer:
	func land_before(x: float, z: float, t: Trail = trail) -> float:
		var tx := t.x_at(z)
		var d := x - tx
		var ad := absf(d)
		var base := t.h_at(z)
		var groove := _groove(ad)
		var off := smoothstep(TRAIL_HALF_WIDTH + BANK_WIDTH, TRAIL_HALF_WIDTH + SHOULDER, ad)
		var rough_fade := smoothstep(SHOULDER, SHOULDER + 18.0, ad)
		var rough := (_noise.get_noise_2d(x, z) * 2.2 + _detail.get_noise_2d(x, z) * 0.12) * rough_fade
		var drifts := _drift.get_noise_2d(x, z) * 0.25 * smoothstep(TRAIL_HALF_WIDTH + BANK_WIDTH, SHOULDER, ad)
		base += groove + drifts
		var hillside := 0.0
		# The downhill side falls to the valley floor: the river's middle where it
		# runs here, else VALLEY_FLOOR out; past it the land climbs again, gently.
		var valley := VALLEY_FLOOR
		var rise := 0.0                   # (no river: the floor runs on flat, as it always has)
		if d > 0.0 and water and not coast and (biome_map == null or biome_map.segments.size() == 1 or biome_map.water_at(z) > 0.0):
			valley = minf(river(z, t).x, VALLEY_FLOOR)
			rise = VALLEY_RISE
		var down := -(minf(ad, valley) - TRAIL_HALF_WIDTH) * 0.18 + maxf(ad - valley, 0.0) * rise
		if d < 0.0:
			hillside = (ad - TRAIL_HALF_WIDTH) * 0.32 + pow(maxf(ad - 25.0, 0.0), 1.3) * 0.18   # uphill side
		else:
			hillside = down                                                                     # downhill side
		var hs := hill_scale
		var relief := far_relief
		var r_from := relief_from
		var ridged := 0.0
		if biome_map != null and biome_map.segments.size() > 1:
			hs = biome_map.param(z, "hills", 1.0)
			relief = biome_map.param(z, "relief", 70.0)
			r_from = biome_map.param(z, "relief_from", 70.0)
			ridged = biome_map.share_of(z, "desert")
		hillside *= hs
		if coast and d > 0.0:
			return _coast_land(x, z, d, base, off, rough, t)
		if ad > 70.0:
			# Beyond the near field: the downhill side levels into a valley floor, the
			# uphill side stops climbing at a ridge, and broad hills roll over both.
			var far := smoothstep(r_from, r_from + 190.0 + relief * 0.6, ad)
			if d < 0.0:
				hillside = minf(hillside, 70.0 + (ad - 70.0) * 0.25)
			else:
				hillside = down
			var fn := _far.get_noise_2d(x, z) * 0.5 + 0.5
			if ridged > 0.0:
				fn = lerpf(fn, _far_ridged.get_noise_2d(x, z) * 0.5 + 0.5, ridged)
			hillside += fn * relief * far
		# Two lips of exposed bedrock. The heel runs out into the hillside.
		# Use the same surface for the mesh, grass field and object placement.
		if d < -2.4 and ad < 23.0 and _has_cuts(t):
			var exposure := bluff(z)
			if exposure > 0.0:
				var seam := _crag_noise.get_noise_2d(x * 2.0, z * 2.0)
				var face := ad + seam * 1.45
				var ledges := 4.7 * smoothstep(3.0, 4.9, face) + 3.8 * smoothstep(5.9, 7.6, face)
				hillside += exposure * ledges * (0.95 + seam * 0.48) * (1.0 - smoothstep(9.0, 23.0, ad))
		var h := base + off * (rough + hillside)
		if water and not coast and d > 20.0 and (biome_map == null or biome_map.segments.size() == 1 or biome_map.water_at(z) > 0.0):
			h = _carve_to(h, d, river(z, t))
		return h


func test_land_height_is_what_it_was_everywhere() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 4
	for real in [false, true]:
		var t := Trail.new()
		var ts := LandBefore.new(t)
		if real:
			ts.use_real_ground("grass", RealFlora.for_biome("summer"))
		var wrong := 0
		for k in 6000:
			var z := rng.randf_range(0.0, 3000.0)
			var reach: float = [0.6, 1.45, 4.0, 40.0, 300.0][k % 5]     # the tread, its banks, the verge, the hillside, far out
			var x := t.x_at(z) + rng.randf_range(-reach, reach)
			if ts._land(x, z) != ts.land_before(x, z):
				wrong += 1
		assert_eq(wrong, 0, "real ground: %s" % real)
		ts.free()

