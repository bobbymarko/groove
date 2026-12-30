extends TestCase
## What a wheel leaves behind: dust (WheelDust) and a tyre track (TreadMarks),
## in the pixel looks and the realistic one, for us and the riders of a group.


func _level(_x: float, _z: float) -> float:
	return 0.0


func test_a_track_follows_the_wheel_and_forgets_its_oldest() -> void:
	var m := TreadMarks.new()
	m.keep = 50
	for i in 200:
		m.add(Vector3(0.0, 0.0, i * 0.2), Vector3.RIGHT, _level)
	assert_eq(m._pts.size() - m._first, 50)
	assert_near(m._pts[-1].z, 199 * 0.2, 0.001)
	m.free()


func test_a_rider_moved_far_starts_a_new_track() -> void:
	# A group ride's correction or a skip: no stripe drawn across the gap.
	var m := TreadMarks.new(true)
	for i in 40:
		m.add(Vector3(0.0, 0.0, i * 0.35), Vector3.RIGHT, _level)
	assert_eq(m._pts.size(), 40)
	m.add(Vector3(0.0, 0.0, 60.0), Vector3.RIGHT, _level)
	assert_eq(m._pts.size(), 1)
	m.free()


func test_the_realistic_track_fades_out_rather_than_into_a_colour() -> void:
	var m := TreadMarks.new(true)
	# It only multiplies what is under it, so the ground keeps its own grain.
	assert_true((m.material_override as ShaderMaterial).shader.code.contains("blend_mul"))
	for i in 40:
		m.snow = 1.0 if i >= 20 else 0.0
		m.add(Vector3(0.0, 0.0, i * 0.35), Vector3.RIGHT, _level)
	assert_eq(m._cols.size(), 80)
	assert_true(m._cols[0].a < 0.05 and m._cols[79].a > 0.95)      # oldest gone, newest whole
	assert_near(m._cols[2].r, 0.0, 0.01)                            # each sample its own ground
	assert_near(m._cols[79].r, 1.0, 0.01)
	var pixel := TreadMarks.new()
	assert_true(pixel.material_override is ShaderMaterial)
	m.free()
	pixel.free()


func test_dust_rolls_with_the_wheel_and_takes_the_scenes_light_in_the_realistic_look() -> void:
	var d := WheelDust.new()
	d.local_coords = true        # (out of the tree here: starting puffs that stay behind asks where it is)
	d.set_ground(false)
	assert_true(d.material_override is StandardMaterial3D)       # the pixel looks: its own colour
	var few := d.amount
	d.set_real(true)
	assert_true(d.material_override is ShaderMaterial)           # lit
	assert_true(d.amount > few)                                  # fuller: seen from further back
	d.update(0.5)
	assert_true(not d.emitting)
	d.update(6.0)
	assert_true(d.emitting)
	d.update(6.0, 1.0)                                           # a shower lays the dust
	assert_true(not d.emitting)
	for i in 60:
		d.update(6.0, 1.0, 1.0)                                  # but not the snow
	assert_true(d.emitting)
	d.free()
