extends TestCase
## Fitted models (tools/import_animal.gd): the fox hangs on the same skeleton as
## the built animals, its brush moving apart from its hind legs.


func test_the_foxs_brush_never_hangs_on_its_legs() -> void:
	var m := AnimalGen.model("fox")
	assert_true(m != null)
	assert_eq(AnimalGen.binds("fox").size(), AnimalGen.BONES)
	var arr := m.surface_get_arrays(0)
	var bones: PackedInt32Array = arr[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = arr[Mesh.ARRAY_WEIGHTS]
	var torn := 0
	var tail := 0
	for v in weights.size() / 4:
		var t := 0.0
		var leg := 0.0
		for k in 4:
			var b := bones[v * 4 + k]
			if b == AnimalGen.TAIL2:
				t += weights[v * 4 + k]
			elif b >= AnimalGen.LEG0 and b < AnimalGen.LEG0 + 12:
				leg += weights[v * 4 + k]
		tail += int(t > 0.5)
		torn += int(t > 0.05 and leg > 0.05)
	assert_true(tail > 500, str(tail))
	assert_eq(torn, 0)
