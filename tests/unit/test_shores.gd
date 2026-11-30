extends TestCase
## The coasts' shores (R45): every kind meets the sea, below the land and clear of the trail.


func test_shores_meet_the_sea() -> void:
	for id in ["coast", "dunes", "tropical"]:
		var t := Trail.new()
		t.grade_provider = func(z: float) -> float: return 8.0 * sin(z / 260.0)
		var ts := TerrainStreamer.new(t)
		ts.use_real_ground("grass", RealFlora.for_biome(id))
		assert_true(ts.coast, id)
		for i in 120:
			var z := i * 25.0
			var x := t.x_at(z)
			var sh := ts.shore_at(z)
			var sea := t.sea_at(z)
			assert_true(sh.x > sh.y and sh.y >= 12.0, "%s shore at %.0f" % [id, z])
			assert_true(ts.height(x, z) > sea + 1.0, "%s trail over the sea at %.0f" % [id, z])
			assert_true(ts.height(x + sh.x + 40.0, z) < sea + 12.5, "%s sea bed at %.0f" % [id, z])
			if sh.w > 0.99:
				assert_true(ts.height(x + sh.x + 40.0, z) < sea, "%s bed off the beach at %.0f" % [id, z])
			# The dunes never shut the sea off: nothing stands over the rider's eye.
			if id == "dunes":
				for d in [20.0, 35.0, sh.y - 9.0]:
					assert_true(ts.height(x + d, z) < t.h_at(z) + 2.6, "dune at %.0f, %.0f out" % [z, d])
		# Animals find somewhere to live on it (R44).
		var who := "songbird" if id == "tropical" else "deer"
		var best := 0.0
		for i in 60:
			for lat: float in [-30.0, -15.0, 15.0]:
				var z := i * 25.0
				best = maxf(best, WildSpecies.habitat(who, ts.cover_at(t.x_at(z) + lat, z)))
		assert_true(best > 0.3, "%s habitat for %s: %.2f" % [who, id, best])
		ts.free()
