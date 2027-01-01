extends TestCase
## The built animals' fur (AnimalGen, real_animal.gdshader): its grain is laid out
## by where each point is on the animal at rest, so it stays on a leg that swings.


func test_a_built_animal_carries_each_points_resting_place() -> void:
	var m := AnimalGen._build("raccoon", "", "summer")      # (every animal has a fitted model; this is what a missing one falls back on)
	var arr := m.surface_get_arrays(0)
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var rest: PackedFloat32Array = arr[Mesh.ARRAY_CUSTOM0]
	assert_true(v.size() > 0)
	assert_eq(rest.size(), v.size() * 3)
	for i in [0, v.size() / 2, v.size() - 1]:
		assert_near(rest[i * 3], v[i].x, 1e-5)
		assert_near(rest[i * 3 + 1], v[i].y, 1e-5)
		assert_near(rest[i * 3 + 2], v[i].z, 1e-5)
	# The shader reads it only where told to: a fitted model has none.
	assert_eq(AnimalGen.material().get_shader_parameter("rest_place"), true)
