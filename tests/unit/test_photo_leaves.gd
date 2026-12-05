extends TestCase
## The photographed leaves the leaf atlas draws from (R43; tools/cut_leaves.gd).


func test_every_set_has_its_leaves_on_the_sheet() -> void:
	var sets := PlantGen.photo_sets()
	assert_eq(sets.size(), 4)
	var counts := [6, 6, 6, 9]
	for i in sets.size():
		var leaves: Array[Rect2] = sets[i].leaves
		assert_eq(leaves.size(), counts[i])
		# Each leaf lies in its own set's quarter of the sheet, and stands upright (taller than wide).
		var quarter := Rect2(Vector2(i % 2, i / 2) * 0.5, Vector2(0.5, 0.5)).grow(0.01)
		for r in leaves:
			assert_true(quarter.encloses(r))
			assert_true(r.size.y > r.size.x)
		var mean: Color = sets[i].mean
		assert_true(mean.g > mean.r and mean.g > mean.b)     # green leaves


func test_leaf_cells_take_photos_and_the_rest_do_not() -> void:
	var cells := PlantGen.atlas_cells()
	var photo := func(cell: int) -> bool:
		var uv2: PackedVector2Array = (cells[cell] as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_TEX_UV2]
		for v in uv2:
			if v.length() > 0.5:
				return true
		return false
	assert_true(photo.call(PlantGen.LEAF_A))
	assert_true(photo.call(PlantGen.BIRCH_A))
	assert_true(photo.call(PlantGen.HERB_C))
	assert_false(photo.call(PlantGen.FERN_A))
	assert_false(photo.call(PlantGen.SPRUCE_A))
