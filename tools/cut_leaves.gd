extends SceneTree
## Cuts the photographed leaves out of the ambientCG leaf sheets that
## tools/fetch-textures.sh leaves in build/textures/ambientcg/<id>/ (color,
## opacity, nor) and writes one combined sheet for the leaf atlas bake (R43):
##   assets/textures/leaves/albedo.png   rgb colour, a opacity (each set a 512 px quarter)
##   assets/textures/leaves/normal.jpg   tangent-space normal, OpenGL (Y+)
##   assets/textures/leaves/leaves.json  per set: its mean colour and each leaf's box
## Every sheet stands its leaves upright (tip up, stalk down) in rows with clear
## ground between, so a leaf is found by the empty rows and columns round it.
##   godot --headless --path . -s tools/cut_leaves.gd

const SETS := ["LeafSet004", "LeafSet014", "LeafSet022", "LeafSet024"]   ## PlantGen.PHOTO_* in this order
const QUARTER := 512
const OUT := "res://assets/textures/leaves/"


func _initialize() -> void:
	var root := ProjectSettings.globalize_path("res://build/textures/ambientcg/")
	var albedo := Image.create(QUARTER * 2, QUARTER * 2, false, Image.FORMAT_RGBA8)
	var normal := Image.create(QUARTER * 2, QUARTER * 2, false, Image.FORMAT_RGB8)
	normal.fill(Color(0.5, 0.5, 1.0))
	var sets := []
	for s in SETS.size():
		var id: String = SETS[s]
		var col := Image.load_from_file(root + id + "/color.jpg")
		var op := Image.load_from_file(root + id + "/opacity.jpg")
		var nor := Image.load_from_file(root + id + "/nor.jpg")
		if col == null or op == null or nor == null:
			push_error("%s: run tools/fetch-textures.sh first" % id)
			quit(1)
			return
		for img: Image in [col, op, nor]:
			img.resize(QUARTER, QUARTER, Image.INTERPOLATE_LANCZOS)
		op.convert(Image.FORMAT_L8)
		var at := Vector2i((s % 2) * QUARTER, (s / 2) * QUARTER)
		var mean := Vector3.ZERO
		var count := 0.0
		for y in QUARTER:
			for x in QUARTER:
				var a := op.get_pixel(x, y).r
				var c := col.get_pixel(x, y)
				albedo.set_pixel(at.x + x, at.y + y, Color(c.r, c.g, c.b, a))
				normal.set_pixel(at.x + x, at.y + y, nor.get_pixel(x, y))
				if a > 0.5:
					mean += Vector3(c.r, c.g, c.b)
					count += 1.0
		mean /= maxf(count, 1.0)
		var leaves := []
		for band in _runs(op, Rect2i(0, 0, QUARTER, QUARTER), true):
			for cols in _runs(op, band, false):
				for rows in _runs(op, cols, true):
					if rows.size.x < 12 or rows.size.y < 24:
						continue          # a speck, not a leaf
					var r := Rect2(Vector2(at + rows.position) - Vector2.ONE * 2.0, Vector2(rows.size) + Vector2.ONE * 4.0)
					leaves.append([r.position.x / (QUARTER * 2.0), r.position.y / (QUARTER * 2.0), r.size.x / (QUARTER * 2.0), r.size.y / (QUARTER * 2.0)])
		print("%s: %d leaves, mean colour %s" % [id, leaves.size(), mean])
		sets.append({"id": id, "mean": [mean.x, mean.y, mean.z], "leaves": leaves})
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	albedo.save_png(OUT + "albedo.png")
	normal.save_jpg(OUT + "normal.jpg", 0.9)
	var f := FileAccess.open(OUT + "leaves.json", FileAccess.WRITE)
	f.store_string(JSON.stringify({"source": "ambientCG (CC0), cut by tools/cut_leaves.gd", "sets": sets}, "\t"))
	f.close()
	quit(0)


## The runs of non-empty rows (along_y) or columns inside `area`, as rects.
func _runs(op: Image, area: Rect2i, along_y: bool) -> Array[Rect2i]:
	var out: Array[Rect2i] = []
	var n := area.size.y if along_y else area.size.x
	var start := -1
	for i in n + 1:
		var full := false
		if i < n:
			var m := area.size.x if along_y else area.size.y
			for j in m:
				var x := area.position.x + (j if along_y else i)
				var y := area.position.y + (i if along_y else j)
				if op.get_pixel(x, y).r > 0.3:
					full = true
					break
		if full and start < 0:
			start = i
		elif not full and start >= 0:
			if along_y:
				out.append(Rect2i(area.position.x, area.position.y + start, area.size.x, i - start))
			else:
				out.append(Rect2i(area.position.x + start, area.position.y, i - start, area.size.y))
			start = -1
	return out
