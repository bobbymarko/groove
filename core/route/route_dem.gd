class_name RouteDem
extends RefCounted
## Real ground heights around a route, from cached elevation tiles (AWS
## Terrain Tiles, "terrarium" PNGs: height = R*256 + G + B/256 - 32768 m).
## Zoom 14 (~7 m a pixel) near the route, zoom 10 (~110 m) out to the horizon.
## Read-only once loaded, so terrain workers may sample it freely.

const NEAR_ZOOM := 14
const FAR_ZOOM := 10

var geo: Geo
var sheets: Array[GroundSheet] = []   ## a showcase's own ground, finest first (its tiles stay empty)
var plants: Image = null        ## and how green each square of the finest is (one byte)
var streams: Array[PackedVector4Array] = []   ## its creeks, downstream: x, water level, z, half width
var crossings: Array = []       ## where the trail meets them: {at: Vector2, half: the bridge's, level, rails}
var _tiles: Dictionary = {}     ## Vector3i(zoom, x, y) -> PackedByteArray (256 * 256 RGB), decoded per sample


## All cached tiles for the route at gpx_path (none yet: every height is 0).
static func load_for(gpx_path: String, g: Geo) -> RouteDem:
	var dem := RouteDem.new()
	dem.geo = g
	if Showcase.is_showcase(gpx_path):
		for n in ["near.dem", "far.dem", "horizon.dem"]:
			var s := GroundSheet.load_from(gpx_path.get_base_dir().path_join(n), g)
			if s != null:
				dem.sheets.append(s)
		var img := Image.new()
		var b := FileAccess.get_file_as_bytes(gpx_path.get_base_dir().path_join("plants.dem"))
		if not b.is_empty() and (img.load_jpg_from_buffer(b) if b[0] == 0xff else img.load_png_from_buffer(b)) == OK:
			img.convert(Image.FORMAT_RGB8)
			dem.plants = img
		dem._load_streams(gpx_path.get_base_dir().path_join("streams.json"))
		return dem
	var dir := RouteElevation.dem_dir(gpx_path)
	var d := DirAccess.open(dir)
	if d == null:
		return dem
	var names := PackedStringArray()
	for f in d.get_files():
		if f.ends_with(".png"):
			names.append(f)
	if names.is_empty():
		return dem
	# A long route has a few hundred tiles: read them on every core at once
	# (each into its own slot; nothing else sees them until all are in).
	var folder := ProjectSettings.globalize_path(dir)
	var read := []
	read.resize(names.size())
	var job := WorkerThreadPool.add_group_task(func(i: int) -> void:
		var img := Image.load_from_file(folder.path_join(names[i]))
		# (a tile cut short on its way down is left out too: every sample reads 256 rows of 256)
		if img == null or img.get_width() != 256 or img.get_height() != 256:
			return
		if img.get_format() != Image.FORMAT_RGB8:
			img.convert(Image.FORMAT_RGB8)
		read[i] = img.get_data(), names.size())
	WorkerThreadPool.wait_for_group_task_completion(job)
	for i in names.size():
		if read[i] == null:
			continue
		var parts := names[i].get_basename().split("_")
		if parts.size() != 3:
			continue                   # (not one of ours: tiles are zoom_x_y.png)
		dem._tiles[Vector3i(int(parts[0]), int(parts[1]), int(parts[2]))] = read[i]
	return dem


func _load_streams(path: String) -> void:
	if not FileAccess.file_exists(path):
		return
	var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	for s: Dictionary in d.streams:
		var line := PackedVector4Array()
		for i in range(0, s.p.size(), 4):
			var p := geo.to_local(Vector2(s.p[i], s.p[i + 1]))
			line.append(Vector4(p.x, s.p[i + 2], p.y, s.p[i + 3]))
		streams.append(line)
	for c: Dictionary in d.crossings:
		crossings.append({"at": geo.to_local(Vector2(c.at[0], c.at[1])), "half": float(c.half), "level": float(c.level), "rails": bool(c.rails)})


func has_data() -> bool:
	return not _tiles.is_empty() or not sheets.is_empty()


func tile_count() -> int:
	return _tiles.size()


## Ground height at local (x, z) metres: zoom 14 where cached, else zoom 10, else 0.
func height(x: float, z: float) -> float:
	if not sheets.is_empty():
		var k := sheets[0].share(x, z)
		if k >= 1.0 or sheets.size() == 1:
			return sheets[0].height(x, z)
		var k1 := sheets[1].share(x, z) if sheets.size() > 2 else 1.0
		var far := sheets[1].height(x, z) if k1 > 0.0 else 0.0
		if k1 < 1.0:
			far = lerpf(sheets[2].height(x, z), far, k1)
		return far if k <= 0.0 else lerpf(far, sheets[0].height(x, z), k)
	var ll := geo.to_latlon(Vector2(x, z))
	var h: Variant = _sample(ll, NEAR_ZOOM)
	if h == null:
		h = _sample(ll, FAR_ZOOM)
	return 0.0 if h == null else float(h)


func _sample(ll: Vector2, zoom: int) -> Variant:
	var t := Geo.tile_xy(ll, zoom) * 256.0 - Vector2(0.5, 0.5)    # pixel centres
	var px := floorf(t.x)
	var py := floorf(t.y)
	var fx := t.x - px
	var fy := t.y - py
	var ix := posmod(int(px), 256 << zoom)      # (longitude runs on past 180° on a route by the date line)
	var iy := int(py)
	if (ix & 255) < 255 and (iy & 255) < 255:
		# All four pixels lie in one tile (255 times in 256): look it up once.
		var tile: Variant = _tiles.get(Vector3i(zoom, ix >> 8, iy >> 8))
		if tile == null:
			return null
		var b := tile as PackedByteArray
		var k := ((iy & 255) * 256 + (ix & 255)) * 3
		var a00 := b[k] * 256.0 + b[k + 1] + b[k + 2] / 256.0 - 32768.0
		var a10 := b[k + 3] * 256.0 + b[k + 4] + b[k + 5] / 256.0 - 32768.0
		var a01 := b[k + 768] * 256.0 + b[k + 769] + b[k + 770] / 256.0 - 32768.0
		var a11 := b[k + 771] * 256.0 + b[k + 772] + b[k + 773] / 256.0 - 32768.0
		return lerpf(lerpf(a00, a10, fx), lerpf(a01, a11, fx), fy)
	var h00: Variant = _px(zoom, ix, iy)
	if h00 == null:
		return null
	var ix1 := posmod(ix + 1, 256 << zoom)
	var h10: Variant = _px(zoom, ix1, iy)
	var h01: Variant = _px(zoom, ix, iy + 1)
	var h11: Variant = _px(zoom, ix1, iy + 1)
	if h10 == null: h10 = h00
	if h01 == null: h01 = h00
	if h11 == null: h11 = h10
	return lerpf(lerpf(h00, h10, fx), lerpf(h01, h11, fx), fy)


func _px(zoom: int, gx: int, gy: int) -> Variant:
	var tile: Variant = _tiles.get(Vector3i(zoom, gx >> 8, gy >> 8))
	if tile == null:
		return null
	var b := tile as PackedByteArray
	var k := ((gy & 255) * 256 + (gx & 255)) * 3
	return b[k] * 256.0 + b[k + 1] + b[k + 2] / 256.0 - 32768.0


## How green the ground is at (x, z), 0 bare .. 1 a full crown (showcases only).
func green(x: float, z: float) -> float:
	return growth(x, z).r


## The same square's r green, and in an alpine showcase g woods and b snow.
func growth(x: float, z: float) -> Color:
	if plants == null:
		return Color.BLACK
	var b := sheets[0].box
	var ix := int((x - b.position.x) / b.size.x * plants.get_width())
	var iz := int((z - b.position.y) / b.size.y * plants.get_height())
	if ix < 0 or iz < 0 or ix >= plants.get_width() or iz >= plants.get_height():
		return Color.BLACK
	return plants.get_pixel(ix, iz)


## Rise over run.
func steepness(x: float, z: float) -> float:
	return Vector2(height(x + 2.0, z) - height(x - 2.0, z), height(x, z + 2.0) - height(x, z - 2.0)).length() / 4.0
