extends SceneTree
## Writes assets/images/app-icon.ico from app-icon.png: the Windows icon for
## Groove.exe (export preset) and its installer (tools/windows-installer.nsi).
## Small sizes as 32-bit bitmaps, 256 px as PNG, as Windows expects.
##   godot --headless --path . -s tools/make_icon.gd

const SRC := "res://assets/images/app-icon.png"
const OUT := "res://assets/images/app-icon.ico"
const SIZES := [16, 24, 32, 48, 64, 128, 256]


func _initialize() -> void:
	var src := Image.load_from_file(ProjectSettings.globalize_path(SRC))
	if src == null:
		push_error("no " + SRC)
		quit(1)
		return
	src.convert(Image.FORMAT_RGBA8)
	var blobs: Array[PackedByteArray] = []
	for s: int in SIZES:
		var img := src.duplicate() as Image
		img.resize(s, s, Image.INTERPOLATE_LANCZOS)
		blobs.append(img.save_png_to_buffer() if s >= 256 else _bitmap(img))
	var out := StreamPeerBuffer.new()
	out.big_endian = false
	out.put_u16(0)                 # reserved
	out.put_u16(1)                 # icon
	out.put_u16(SIZES.size())
	var offset := 6 + 16 * SIZES.size()
	for i in SIZES.size():
		var s: int = SIZES[i]
		out.put_u8(s % 256)            # 0 means 256
		out.put_u8(s % 256)
		out.put_u8(0)                  # no palette
		out.put_u8(0)
		out.put_u16(1)                 # planes
		out.put_u16(32)                # bits per pixel
		out.put_u32(blobs[i].size())
		out.put_u32(offset)
		offset += blobs[i].size()
	for b in blobs:
		out.put_data(b)
	var f := FileAccess.open(OUT, FileAccess.WRITE)
	f.store_buffer(out.data_array)
	f.close()
	print("wrote %s (%d bytes)" % [OUT, out.data_array.size()])
	quit(0)


## A 32-bit icon bitmap: header, BGRA rows bottom-up, then an empty AND mask.
func _bitmap(img: Image) -> PackedByteArray:
	var s := img.get_width()
	var b := StreamPeerBuffer.new()
	b.big_endian = false
	b.put_u32(40)
	b.put_32(s)
	b.put_32(s * 2)                # colour and mask stacked
	b.put_u16(1)
	b.put_u16(32)
	b.put_u32(0)                   # uncompressed
	b.put_u32(0)
	b.put_32(0)
	b.put_32(0)
	b.put_u32(0)
	b.put_u32(0)
	for y in range(s - 1, -1, -1):
		for x in s:
			var c := img.get_pixel(x, y)
			b.put_u8(c.b8)
			b.put_u8(c.g8)
			b.put_u8(c.r8)
			b.put_u8(c.a8)
	var mask_row := ((s + 31) / 32) * 4
	for i in mask_row * s:
		b.put_u8(0)
	return b.data_array
