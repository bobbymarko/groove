extends TestCase
## The realistic look's river lies in its valley: the land just past its banks
## is never under the water, so the water never hangs in the air, however the
## workout tilts the trail (an easy block runs it 10 % downhill).


func test_the_river_never_floats() -> void:
	for id in ["apocalypse", "summer"]:
		var t := Trail.new()
		# Long descents and climbs, as easy and hard blocks make them (Trail.grade_for_target).
		t.grade_provider = func(z: float) -> float: return -10.0 if fmod(z, 1400.0) < 800.0 else 14.0
		var ts := TerrainStreamer.new(t)
		ts.use_real_ground("grass", RealFlora.for_biome(id))
		assert_true(ts.water, id)
		var worst := 0.0
		var at := 0.0
		for i in 160:
			var z := 40.0 + i * 25.0
			if absf(z - ts.creek_near(z).x) < 40.0:
				continue                              # a side stream's mouth: its own water fills the gap
			var r := ts.river(z)
			for u: float in [-1.08, 1.08]:
				var x := t.x_at(z) + r.x + u * r.y
				var gap := r.z - ts.height(x, z)        # > 0: the water stands above the land beside it
				if gap > worst:
					worst = gap
					at = z
		assert_true(worst < 0.4, "%s: the water stands %.1f m over its bank at %.0f m" % [id, worst, at])
		ts.free()
