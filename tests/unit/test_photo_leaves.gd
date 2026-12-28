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


## Cells ask for a set by its number, so an empty set in the middle
## must keep its place (its own cells fall back to drawn leaves, the others
## keep their own photos), and a file with too few sets must not be read past its end.
func test_an_empty_or_missing_set_falls_back_to_drawn_leaves() -> void:
	var real := PlantGen.photo_sets().duplicate()
	var was_read := PlantGen._photo_read
	var tags := func(cells: Array, cell: int) -> Dictionary:
		var found := {}
		var uv2: PackedVector2Array = (cells[cell] as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_TEX_UV2]
		for v in uv2:
			found[roundi(v.length())] = true     # the set's number plus one; 0 for a drawn leaf
		found.erase(0)
		return found
	var none: Array[Rect2] = []
	var some: Array[Rect2] = [Rect2(0.1, 0.1, 0.1, 0.2)]
	var made_up := []
	for i in 4:
		made_up.append({"mean": Color(0.2, 0.5, 0.1), "leaves": none if i == PlantGen.PHOTO_SERRATE else some})
	PlantGen._photo_read = true
	PlantGen._photo_sets = made_up
	var cells := PlantGen.atlas_cells()
	assert_eq(tags.call(cells, PlantGen.BIRCH_A).keys(), [])                              # the empty set's cell: drawn
	assert_eq(tags.call(cells, PlantGen.LEAF_C).keys(), [PlantGen.PHOTO_HEART + 1])
	assert_eq(tags.call(cells, PlantGen.HERB_C).keys(), [PlantGen.PHOTO_NARROW + 1])      # not shifted down one
	assert_eq(tags.call(cells, PlantGen.LEAF_A).keys(), [PlantGen.PHOTO_ROUND + 1])
	# Only two sets in the file: the cells of the third and fourth are drawn.
	PlantGen._photo_sets = made_up.slice(0, 2)
	cells = PlantGen.atlas_cells()
	assert_eq(tags.call(cells, PlantGen.LEAF_C).keys(), [PlantGen.PHOTO_HEART + 1])
	assert_eq(tags.call(cells, PlantGen.HERB_C).keys(), [])
	assert_eq(tags.call(cells, PlantGen.LEAF_A).keys(), [])
	PlantGen._photo_sets = real
	PlantGen._photo_read = was_read
