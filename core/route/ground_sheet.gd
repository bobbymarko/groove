class_name GroundSheet
extends RefCounted
## A block of real ground bundled with a showcase route (tools/build_showcase.py):
## heights on an even grid, 16 bits split over a PNG's red and green, sampled in
## the route's flat metre frame. Read-only once loaded (terrain workers sample it).

const EDGE := 60.0        ## metres over which a finer sheet hands over to the one under it

var box := Rect2()        ## where it lies, metres in the route's frame
var w := 0
var h := 0
var base := 0.0
var step := 0.04
var image: Image          ## the packed heights, for shaders that read them too
var _b := PackedByteArray()
var _kx := 1.0
var _kz := 1.0


static func load_from(path: String, geo: Geo) -> GroundSheet:
	if not FileAccess.file_exists(path):
		return null
	var info: Variant = JSON.parse_string(FileAccess.get_file_as_string(path.get_basename() + ".json"))
	var img := Image.new()
	if not info is Dictionary or img.load_png_from_buffer(FileAccess.get_file_as_bytes(path)) != OK:
		return null
	img.convert(Image.FORMAT_RGB8)
	var s := GroundSheet.new()
	s.w = img.get_width()
	s.h = img.get_height()
	s.base = float(info.base)
	s.step = float(info.step)
	s.image = img
	s._b = img.get_data()
	var nw := geo.to_local(Vector2(info.north, info.west))
	s.box = Rect2(nw, geo.to_local(Vector2(info.south, info.east)) - nw)
	s._kx = s.w / s.box.size.x
	s._kz = s.h / s.box.size.y
	return s


## 1 well inside, 0 at the edge and beyond.
func share(x: float, z: float) -> float:
	var d := minf(minf(x - box.position.x, box.end.x - x), minf(z - box.position.y, box.end.y - z))
	return clampf(d / EDGE, 0.0, 1.0)


func height(x: float, z: float) -> float:
	var fx := clampf((x - box.position.x) * _kx - 0.5, 0.0, w - 1.001)
	var fz := clampf((z - box.position.y) * _kz - 0.5, 0.0, h - 1.001)
	var ix := int(fx)
	var iz := int(fz)
	fx -= ix
	fz -= iz
	var k := (iz * w + ix) * 3
	var j := k + w * 3
	var a := _b[k] * 256.0 + _b[k + 1]
	var b := _b[k + 3] * 256.0 + _b[k + 4]
	var c := _b[j] * 256.0 + _b[j + 1]
	var d := _b[j + 3] * 256.0 + _b[j + 4]
	return base + step * lerpf(lerpf(a, b, fx), lerpf(c, d, fx), fz)
