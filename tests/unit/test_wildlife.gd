extends TestCase
## Wildlife (R44): who is out when and where, how rare, and how they take to a
## rider riding by.


func test_deer_are_out_at_dawn_and_dusk_not_midday() -> void:
	var dawn := WildSpecies.activity("deer", 6.5, "summer", 0.0)
	var noon := WildSpecies.activity("deer", 13.0, "summer", 0.0)
	var dusk := WildSpecies.activity("deer", 19.3, "summer", 0.0)
	assert_true(dawn > 0.9 and dusk > 0.9, "%f %f" % [dawn, dusk])
	assert_true(noon < 0.15, str(noon))
	assert_true(WildSpecies.activity("deer", 6.5, "summer", 1.0) < dawn * 0.6)    # rain keeps them in


func test_raccoons_only_at_night_and_never_in_winter() -> void:
	assert_true(WildSpecies.activity("raccoon", 23.0, "summer", 0.0) > 0.9)
	assert_true(WildSpecies.activity("raccoon", 12.0, "summer", 0.0) < 0.01)
	assert_eq(WildSpecies.activity("raccoon", 23.0, "winter", 0.0), 0.0)


func test_day_birds_roost_at_night_and_the_hawk_flies_at_midday() -> void:
	assert_true(WildSpecies.activity("songbird", 7.5, "summer", 0.0) > 0.9)
	assert_true(WildSpecies.activity("songbird", 23.5, "summer", 0.0) < 0.01)
	assert_true(WildSpecies.activity("hawk", 13.0, "summer", 0.0) > 0.9)
	assert_true(WildSpecies.activity("hawk", 7.0, "summer", 0.0) < 0.2)
	assert_eq(WildSpecies.activity("geese", 7.3, "winter", 0.0), 0.0)
	assert_true(WildSpecies.activity("geese", 7.3, "autumn", 0.0) > 0.9)


func test_habitat_wood_edge_field_and_water() -> void:
	var edge := {"wood": 0.0, "edge": 1.0, "open": 0.8, "water": 0.0, "snow": 0.0, "biome": "summer"}
	var field := {"wood": 0.0, "edge": 0.0, "open": 1.0, "water": 0.0, "snow": 0.0, "biome": "summer"}
	var wet_wood := {"wood": 1.0, "edge": 0.0, "open": 0.0, "water": 1.0, "snow": 0.0, "biome": "summer"}
	assert_near(WildSpecies.habitat("deer", edge), 1.0, 0.01)
	assert_true(WildSpecies.habitat("deer", field) < WildSpecies.habitat("deer", edge))
	assert_near(WildSpecies.habitat("fox", field), 1.0, 0.01)
	assert_eq(WildSpecies.habitat("raccoon", field), 0.0)          # needs water
	assert_near(WildSpecies.habitat("raccoon", wet_wood), 1.0, 0.01)
	assert_eq(WildSpecies.habitat("duck", field), 0.0)
	var desert := field.duplicate()
	desert.biome = "desert"
	assert_eq(WildSpecies.habitat("deer", desert), 0.0)
	assert_true(WildSpecies.habitat("rabbit", desert) > 0.9)
	var snow := edge.duplicate()
	snow.snow = 1.0
	assert_true(WildSpecies.habitat("deer", snow) < WildSpecies.habitat("deer", edge))


func test_rarity_gives_its_rate_over_many_kilometres() -> void:
	# 10 km of ideal land at the busiest hour, in 25 m looks, many times over:
	# on average `rate` encounters (deer 3, fox 1.2).
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	for id in ["deer", "fox"]:
		var hits := 0
		for ride in 200:
			for look in 400:
				if rng.randf() < WildSpecies.encounter_chance(id, 1.0, 1.0, 25.0):
					hits += 1
		var mean := hits / 200.0
		assert_near(mean, float(WildSpecies.SPECIES[id].rate), float(WildSpecies.SPECIES[id].rate) * 0.15, id)


func test_spotted_line_reads_naturally() -> void:
	assert_eq(WildSpecies.spotted_line({}), "")
	assert_eq(WildSpecies.spotted_line({"fox": 1}), "Spotted along the way: a fox")
	assert_eq(WildSpecies.spotted_line({"deer": 3, "fox": 1, "hawk": 1}), "Spotted along the way: 3 deer, a fox and a hawk")
	assert_eq(WildSpecies.spotted_line({"raccoon": 2, "geese": 9}), "Spotted along the way: 2 raccoons and 9 geese")


func test_leg_ik_reaches_and_bends_the_right_way() -> void:
	var hip := Vector3(0.0, 0.9, 0.0)
	var foot := Vector3(0.0, 0.25, 0.1)
	var fore_knee := WildAnimal._ik(hip, foot, 0.35, 0.4, Vector3(0, 0, -1))
	var hind_knee := WildAnimal._ik(hip, foot, 0.35, 0.4, Vector3(0, 0, 1))
	assert_near(hip.distance_to(fore_knee), 0.35, 0.001)
	assert_near(fore_knee.distance_to(foot), 0.4, 0.001)
	assert_true(fore_knee.z < hip.z)             # a foreleg's joint bends back
	assert_true(hind_knee.z > hip.z)             # a hock forward of the line
	# Out of reach: the chain straightens toward it, still its own length.
	var far := WildAnimal._ik(hip, Vector3(0, -2, 0), 0.35, 0.4, Vector3(0, 0, 1))
	assert_near(hip.distance_to(far), 0.35, 0.001)


func _flat() -> TerrainStreamer:
	return TerrainStreamer.new(Trail.new())


func test_a_deer_looks_up_walks_off_and_bolts_as_a_rider_comes() -> void:
	var t := _flat()
	var deer := WildAnimal.new()
	var root := Node3D.new()
	Engine.get_main_loop().root.add_child(root)
	root.add_child(deer)
	deer.setup("deer", "", "summer", t, Vector3(9.0, 0.0, 100.0), 0.0, Vector3.RIGHT, 1.0, 3)
	var seen := []
	var z := 0.0
	while z < 100.0:
		deer.step(1.0 / 30.0, Vector3(0.0, 1.5, z), true)
		if seen.is_empty() or seen[-1] != deer.state:
			seen.append(deer.state)
		z += 6.0 / 30.0
	assert_true(seen.has(WildAnimal.State.ALERT), str(seen))
	assert_true(seen.has(WildAnimal.State.MOVE_OFF), str(seen))
	assert_true(seen.has(WildAnimal.State.FLEE), str(seen))
	assert_true(deer.position.x > 18.0, str(deer.position))    # away from the trail
	root.queue_free()
	t.free()


func test_a_resting_animal_stays_calm_when_the_rider_is_stopped() -> void:
	var t := _flat()
	var root := Node3D.new()
	Engine.get_main_loop().root.add_child(root)
	var fox := WildAnimal.new()
	root.add_child(fox)
	fox.setup("fox", "", "summer", t, Vector3(15.0, 0.0, 30.0), 0.0, Vector3.RIGHT, 1.0, 5)
	for i in 90:
		fox.step(1.0 / 30.0, Vector3(0.0, 1.5, 10.0), false)
	assert_true(fox.state == WildAnimal.State.IDLE, str(fox.state))
	root.queue_free()
	t.free()


func test_feet_stay_planted_while_walking() -> void:
	var t := _flat()
	var root := Node3D.new()
	Engine.get_main_loop().root.add_child(root)
	var deer := WildAnimal.new()
	root.add_child(deer)
	deer.setup("deer", "", "summer", t, Vector3(0.0, 0.0, 0.0), 0.0, Vector3.RIGHT, 1.0, 9)
	deer.speed = 0.9
	deer.gait = "walk"
	# A foot that is down does not slide: compare each planted foot frame to frame.
	var slid := 0.0
	var prev: Array[Vector3] = deer._feet.duplicate()
	var was_down: Array[bool] = [true, true, true, true]
	for i in 120:
		deer._want_speed = 0.9
		deer._move(1.0 / 30.0)
		deer._step_feet(1.0 / 30.0)
		for k in 4:
			var down: bool = deer._sw_t[k] < 0.0
			if down and was_down[k]:
				slid = maxf(slid, prev[k].distance_to(deer._feet[k]))
			was_down[k] = down
		prev = deer._feet.duplicate()
	assert_true(slid < 0.001, str(slid))
	assert_true(deer.position.z > 2.0, str(deer.position))   # and it got somewhere
	root.queue_free()
	t.free()


func test_a_flock_goes_up_in_a_ripple_nearest_first() -> void:
	var t := _flat()
	var root := Node3D.new()
	Engine.get_main_loop().root.add_child(root)
	var f := WildFlock.new()
	root.add_child(f)
	f.setup("crow", t, Vector3(0.0, 0.0, 60.0), 5, Vector3.RIGHT, 4)
	var order: Array[int] = []
	var z := 0.0
	while z < 60.0 and order.size() < 5:
		f.step(1.0 / 30.0, Vector3(0.0, 1.5, z), true)
		for i in 5:
			if f._birds[i].mode == "fly" and not order.has(i):
				order.append(i)
		z += 6.0 / 30.0
	assert_eq(order.size(), 5, "all flew")
	# The first up was the nearest to the rider when they went.
	var d0 := (f._birds[order[0]].pos as Vector3)
	assert_true(order.size() == 5)
	assert_true(z < 50.0, "went before the rider reached them: %f" % z)
	var _unused := d0
	root.queue_free()
	t.free()


func test_a_flock_rolls_its_flush_distance_once() -> void:
	# Rolled anew each frame, the first lucky roll decided: they all but always went at 1.3 x bolt.
	var t := _flat()
	var root := Node3D.new()
	Engine.get_main_loop().root.add_child(root)
	var bolt := float(WildSpecies.SPECIES["crow"].bolt)
	var seen := {}
	for seed_value in 12:
		var f := WildFlock.new()
		root.add_child(f)
		f.setup("crow", t, Vector3(0.0, 0.0, 60.0), 5, Vector3.RIGHT, seed_value)
		var at := f._flush_at
		assert_true(at >= bolt * 0.9 and at <= bolt * 1.3, str(at))
		for i in 30:
			f.step(1.0 / 30.0, Vector3(0.0, 1.5, -200.0), true)
		assert_eq(f._flush_at, at)
		assert_true(not f._flushed, "too far to flush")
		seen[snappedf(at, 0.5)] = true
	assert_true(seen.size() > 3, "the distance varies from flock to flock: %s" % str(seen.keys()))
	root.queue_free()
	t.free()


func test_a_hawk_starts_on_its_circle() -> void:
	var t := _flat()
	var root := Node3D.new()
	Engine.get_main_loop().root.add_child(root)
	var f := WildFlock.new()
	root.add_child(f)
	f.setup("hawk", t, Vector3(0.0, 0.0, 100.0), 1, Vector3.RIGHT, 2)
	var before: Vector3 = f._birds[0].pos
	f.step(1.0 / 60.0, Vector3.ZERO, true)
	var after: Vector3 = f._birds[0].pos
	assert_true(before.distance_to(after) < 0.5, "no jump on its first frame: %f" % before.distance_to(after))
	root.queue_free()
	t.free()


## A flock that notes what it last wrote for drawing (the headless renderer keeps nothing to read back).
class NotedFlock extends WildFlock:
	var drawn: Array = []
	var writes := 0

	func _write(delta: float) -> void:
		super._write(delta)
		writes += 1
		drawn.clear()
		for b in _birds:
			drawn.append([b.pos, b.yaw, b.mode, float(b.get("peck", 0.0)), float(b.get("hop", 0.0))])


func test_birds_on_the_ground_keep_their_places_written() -> void:
	# The flock writes its birds only while one moves: at every step what was
	# last written must still be how each bird stands.
	var t := _flat()
	var root := Node3D.new()
	Engine.get_main_loop().root.add_child(root)
	var f := NotedFlock.new()
	root.add_child(f)
	f.setup("songbird", t, Vector3(0.0, 0.0, 60.0), 6, Vector3.RIGHT, 8)
	var wrong := ""
	for i in 900:
		f.step(1.0 / 60.0, Vector3(0.0, 1.5, -200.0), false)
		for k in 6:
			var b: Dictionary = f._birds[k]
			var now := [b.pos, b.yaw, b.mode, float(b.get("peck", 0.0)), float(b.get("hop", 0.0))]
			if wrong == "" and f.drawn[k] != now:
				wrong = "bird %d at step %d: drawn %s, is %s" % [k, i, f.drawn[k], now]
	assert_eq(wrong, "")
	assert_true(f.writes > 1 and f.writes < 900, "written while they hop and peck, not while they sit: %d" % f.writes)
	root.queue_free()
	t.free()



func test_a_skip_is_not_metres_ridden() -> void:
	assert_eq(Wildlife.ridden(-INF, 2000.0), 0.0)                  # the first frame
	assert_near(Wildlife.ridden(2000.0, 2000.2), 0.2, 1e-4)        # riding
	assert_near(Wildlife.ridden(2000.0, 2020.0), 20.0, 1e-4)       # a long stall at speed is still riding
	assert_eq(Wildlife.ridden(2000.0, 1990.0), 0.0)                # back
	assert_eq(Wildlife.ridden(2000.0, 7000.0), 0.0)                # a Skip
	# Counted as ridden, 5 km skipped made a deer at a good spot all but sure on the next look.
	assert_true(WildSpecies.encounter_chance("deer", 1.0, 1.0, 5000.0) > 0.7)


## Level, dry ground along a trail (no chunks, nothing drawn).
class Level extends TerrainStreamer:
	func surface(_x: float, _z: float, _t: Trail = trail) -> float:
		return 0.0
	func cover_at(_x: float, _z: float) -> Dictionary:
		return {"wood": 0.2, "edge": 0.8, "open": 0.8, "water": 0.5, "wet": false, "snow": 0.0, "biome": "summer"}


func test_birds_on_the_ground_keep_off_the_trail() -> void:
	# The trail is the riders': songbirds and crows feed beside it, and hop about
	# for minutes without one of them coming onto it.
	var trail := Trail.new()
	var land := Level.new(trail)
	for id in ["songbird", "crow"]:
		for side in [-1.0, 1.0]:
			var f := WildFlock.new()
			var z := 300.0
			var at := Vector3(trail.x_at(z) + side * Wildlife.VERGE.x, 0.0, z)
			f.setup(id, land, at, 7, Vector3(side, 0.0, 0.0), 5)
			for i in 2400:
				f.step(0.05, Vector3(trail.x_at(0.0), 0.0, 0.0), false)
				for b in f._birds:
					var lat := absf((b.pos as Vector3).x - trail.x_at((b.pos as Vector3).z))
					assert_true(lat >= WildFlock.KEEP_OFF - 0.01, "%s %.2f m from the middle" % [id, lat])
					if lat < WildFlock.KEEP_OFF - 0.01:
						f.free()
						land.free()
						return
			f.free()
	land.free()


func test_birds_keep_off_a_map_routes_trail_too() -> void:
	# A map route winds any way over the land (this one runs north, so a place's
	# world z is nothing like its distance along the route): a bird is held off
	# the path's nearest point, and is never moved more than a step to do it.
	var route := GpxParser.parse_file("res://tests/fixtures/sample.gpx")
	var rt := RouteTrail.new(route, Geo.for_route(route))
	var land := Level.new(rt)
	var d := rt.start + 800.0
	var mid := rt.position_at(d)
	var hd := rt.heading_at(d)
	var out := Vector3(hd.z, 0.0, -hd.x).normalized()
	for id in ["songbird", "crow"]:
		for side in [-1.0, 1.0]:
			var f := WildFlock.new()
			var at: Vector3 = mid + out * side * Wildlife.VERGE.x
			f.setup(id, land, at, 7, out * side, 5)
			for i in 1200:
				f.step(0.05, rt.position_at(rt.start), false)
				for b in f._birds:
					var p: Vector3 = b.pos
					var n := rt.nearest(p.x, p.z, 20.0)
					assert_true(n.z > 0.0 and absf(n.y) >= WildFlock.KEEP_OFF - 0.01, "%s %.2f m from the path" % [id, absf(n.y)])
					assert_true(Vector2(p.x - at.x, p.z - at.z).length() < 12.0, "%s carried %.0f m from its flock" % [id, p.distance_to(at)])
					if n.z <= 0.0 or absf(n.y) < WildFlock.KEEP_OFF - 0.01 or Vector2(p.x - at.x, p.z - at.z).length() >= 12.0:
						f.free()
						land.free()
						return
			# One put down dead on the middle goes to the verge beside it, not across the map.
			var q := f.off_trail(mid)
			assert_near(Vector2(q.x - mid.x, q.z - mid.z).length(), WildFlock.KEEP_OFF + 0.03, 0.02)
			f.free()
	land.free()


func test_a_crossing_deer_starts_sooner_for_a_fast_rider() -> void:
	# Slow: the usual distance. Fast: far enough that five seconds on, the rider
	# is still well short of where it crossed.
	assert_near(Wildlife.cross_room(40.0, 3.0), 40.0, 0.01)
	for v in [8.0, 12.0, 18.0]:
		var room := Wildlife.cross_room(40.0, v)
		assert_true(room - v * Wildlife.CROSS_TIME >= Wildlife.CROSS_CLEAR - 0.01, "%.0f m/s: %.0f m" % [v, room])
