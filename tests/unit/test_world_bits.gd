extends TestCase


## The track as it was first drawn, vertex by vertex: the last MAX_POINTS
## points, each quad as two triangles and the same two wound the other way.
## (`gone` points have dropped off the front: a point keeps its lug or gap.)
func _track_by_hand(pts: Array[Vector3], rights: Array[Vector3], gone := 0) -> Array:
	var ground := Palette.TRAIL_DARK
	var lug := ground.darkened(0.38)
	var gap := ground.darkened(0.18)
	if bool(ScenePreset.get_preset(Palette.preset_id).get("snow", false)):
		lug = ground.lerp(Palette.SNOW_SHADOW, 0.55)
		gap = ground.lerp(Palette.SNOW_SHADOW, 0.25)
	var verts: Array[Vector3] = []
	var cols: Array[Color] = []
	var n := pts.size()
	for i in range(1, n):
		var age := 1.0 - float(i) / float(n)
		var is_lug := (i + gone) % 2 == 0
		var col := (lug if is_lug else gap).lerp(ground, age * age)
		var half := TreadMarks.WIDTH * 0.5 * (1.0 if is_lug else 0.85)
		var p0 := pts[i - 1] - rights[i - 1] * half
		var p1 := pts[i - 1] + rights[i - 1] * half
		var p2 := pts[i] + rights[i] * half
		var p3 := pts[i] - rights[i] * half
		# Four corners a piece, drawn once (the shader shows both sides itself).
		for v: Vector3 in [p0, p1, p2, p3]:
			verts.append(v)
			cols.append(col)
	return [verts, cols]


func test_tread_marks_draw_the_same_track_however_long_the_ride() -> void:
	var marks := TreadMarks.new()
	var pts: Array[Vector3] = []
	var rights: Array[Vector3] = []
	var flat := func(x: float, z: float) -> float: return 0.02 * x + 0.01 * z
	# Past two full lengths of track, so the oldest points have been dropped
	# both one at a time and in a batch.
	for i in 1000:
		var p := Vector3(sin(i * 0.05) * 2.0, 0.0, i * 0.2)
		var r := Vector3(cos(i * 0.05), 0.3, -0.1)
		marks.add(p, r, flat)
		p.y = float(flat.call(p.x, p.z)) + TreadMarks.LIFT
		pts.append(p)
		rights.append(Vector3(r.x, 0.0, r.z).normalized())
		if pts.size() > TreadMarks.MAX_POINTS:
			pts.pop_front()
			rights.pop_front()
		if i not in [0, 1, 5, 359, 360, 361, 719, 720, 721, 999]:
			continue
		var mesh := marks.mesh as ArrayMesh
		if i == 0:
			assert_eq(mesh.get_surface_count(), 0)     # one point is no track yet
			continue
		var want := _track_by_hand(pts, rights, maxi(i + 1 - TreadMarks.MAX_POINTS, 0))
		var got := mesh.surface_get_arrays(0)
		var verts: PackedVector3Array = got[Mesh.ARRAY_VERTEX]
		var cols: PackedColorArray = got[Mesh.ARRAY_COLOR]
		var norms: PackedVector3Array = got[Mesh.ARRAY_NORMAL]
		assert_eq(verts.size(), (want[0] as Array).size(), "vertices at point %d" % i)
		var off := 0.0
		var tint := 0.0
		var up := 0.0
		for k in mini(verts.size(), (want[0] as Array).size()):
			off = maxf(off, verts[k].distance_to(want[0][k]))
			var c: Color = want[1][k]
			tint = maxf(tint, maxf(absf(cols[k].r - c.r), maxf(absf(cols[k].g - c.g), absf(cols[k].b - c.b))))
			up = maxf(up, norms[k].distance_to(Vector3.UP))
		assert_true(off < 1e-4, "a vertex is %f m off at point %d" % [off, i])
		assert_true(tint < 0.005, "a colour is %f off at point %d" % [tint, i])     # colours are kept as bytes
		assert_true(up < 0.01, "a normal is not up at point %d" % i)
		# Two triangles over each piece's four corners, and no more.
		var idx: PackedInt32Array = got[Mesh.ARRAY_INDEX]
		assert_eq(idx.size(), verts.size() / 4 * 6, "triangles at point %d" % i)
		var wrong := 0
		for q in idx.size() / 6:
			for k in 6:
				if idx[q * 6 + k] != q * 4 + [0, 1, 2, 0, 2, 3][k]:
					wrong += 1
		assert_eq(wrong, 0, "corners out of order at point %d" % i)
	marks.clear()
	assert_eq((marks.mesh as ArrayMesh).get_surface_count(), 0)
	marks.add(Vector3.ZERO, Vector3.RIGHT, flat)
	marks.add(Vector3(0.0, 0.0, 1.0), Vector3.RIGHT, flat)
	assert_eq(((marks.mesh as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size(), 4)
	marks.free()


func test_live_hour_is_the_wall_clock_four_times_faster() -> void:
	var t := Time.get_time_dict_from_system()
	var got := Daylight.live_hour()
	var secs := float(t.hour) * 3600.0 + float(t.minute) * 60.0 + float(t.second)
	var want := fmod(secs * Daylight.DAY_SPEED / 3600.0, 24.0)
	var d := fposmod(got - want, 24.0)     # the clock moved on a little between the two readings
	assert_true(d < 2.5 * Daylight.DAY_SPEED / 3600.0, "live hour %f, wall clock says %f" % [got, want])
	assert_true(got >= 0.0 and got < 24.0)


## After a jump (Skip, fast-forward) the chunks listed for the old place are
## not built, and one the worker had begun there is not put up.
func test_chunks_for_the_place_left_behind_are_not_put_up() -> void:
	var ts := TerrainStreamer.new(Trail.new())
	ts.update_around(0.0)
	assert_true(ts._chunks.has(0) and ts._chunks.has(1))
	assert_true(ts._thread != null, "the worker is on a chunk near the start")
	ts.update_around(5000.0)
	var c := int(5000.0 / TerrainStreamer.CHUNK_LEN)
	for i in ts._pending:
		assert_true(i >= c - ts.behind_chunks and i <= c + ts.ahead_chunks, "chunk %d is still listed" % i)
	for k in 500:
		if ts._thread == null and ts._pending.is_empty():
			break
		OS.delay_msec(10)
		ts._pump()
	for i: int in ts._chunks:
		assert_true(i >= c - ts.behind_chunks and i <= c + ts.ahead_chunks, "chunk %d is up" % i)
	assert_eq(ts._chunks.size(), ts.behind_chunks + ts.ahead_chunks + 1)
	ts._exit_tree()
	ts.free()
