extends SceneTree
## Draws the macOS disk image's window background (tools/dmg/background.png and
## @2x): the wordmark on the warm-black scrim over a pane holding the app and
## the Applications folder, with an arrow between them. The pane is mid-tone so
## Finder's icon labels read in both light mode (black) and dark mode (white).
##   Godot --headless --path . -s tools/dmg_art.gd
## Run it again only when the wordmark or the layout in tools/make-dmg.sh changes.

const W := 640                       ## window content, points (make-dmg.sh)
const H := 460                       ## room for Finder's path and tab bars, which some people keep on
const PANE := Rect2(60, 124, 520, 222)
const ICON_Y := 216.0                ## icon centres (make-dmg.sh positions)
const APP_X := 190.0
const APPS_X := 450.0
const SCRIM := Color("0c0a09")
const PANE_FILL := Color("6f7782")   ## black and white text both clear 4.5 : 1 on it
const CYAN := Color("00b7f5")


func _initialize() -> void:
	var mark := Image.load_from_file(ProjectSettings.globalize_path("res://assets/images/groove-wordmark-transparent.png"))
	for s in [1, 2]:
		var img := _draw(s, mark)
		var out := "tools/dmg/background%s.png" % ("" if s == 1 else "@2x")
		img.save_png(ProjectSettings.globalize_path("res://" + out))
		print("wrote ", out)
	quit(0)


func _draw(s: int, mark: Image) -> Image:
	var img := Image.create(W * s, H * s, false, Image.FORMAT_RGBA8)
	var pane := Rect2(PANE.position * s, PANE.size * s)
	var r := 22.0 * s
	var arrow_a := Vector2(APP_X + 78, ICON_Y) * s
	var arrow_b := Vector2(APPS_X - 78, ICON_Y) * s
	var head := 12.0 * s
	var line_w := 1.6 * s
	for y in H * s:
		for x in W * s:
			var p := Vector2(x + 0.5, y + 0.5)
			# The scrim, a breath lighter toward the top.
			var c := SCRIM.lerp(Color("1a1715"), clampf(1.0 - p.y / (H * s * 0.7), 0.0, 1.0) * 0.6)
			# The pane: a rounded box, its top rim lit a little.
			var d := _sd_round(p - pane.get_center(), pane.size * 0.5, r)
			var inside := clampf(0.5 - d, 0.0, 1.0)
			if inside > 0.0:
				var fill := PANE_FILL.lerp(Color("7d8590"), clampf(1.0 - (p.y - pane.position.y) / pane.size.y, 0.0, 1.0) * 0.5)
				c = c.lerp(fill, inside)
				var rim := clampf(1.0 - absf(d + 0.75 * s) / (0.9 * s), 0.0, 1.0) * clampf(1.0 - (p.y - pane.position.y) / (pane.size.y * 0.6), 0.0, 1.0)
				c = c.lerp(Color(1, 1, 1), rim * 0.35)
			# The arrow from the app to Applications.
			var ad := _sd_segment(p, arrow_a, arrow_b)
			ad = minf(ad, _sd_segment(p, arrow_b, arrow_b + Vector2(-head, -head)))
			ad = minf(ad, _sd_segment(p, arrow_b, arrow_b + Vector2(-head, head)))
			c = c.lerp(CYAN, clampf(line_w - ad + 0.5, 0.0, 1.0))
			img.set_pixel(x, y, c)
	var m := mark.duplicate() as Image
	var mw := 236 * s
	m.resize(mw, int(round(float(mark.get_height()) * mw / mark.get_width())), Image.INTERPOLATE_LANCZOS)
	img.blend_rect(m, Rect2i(Vector2i.ZERO, m.get_size()), Vector2i((W * s - mw) / 2, int(38 * s)))
	img.convert(Image.FORMAT_RGB8)
	return img


func _sd_round(p: Vector2, b: Vector2, r: float) -> float:
	var q := p.abs() - b + Vector2(r, r)
	return Vector2(maxf(q.x, 0.0), maxf(q.y, 0.0)).length() + minf(maxf(q.x, q.y), 0.0) - r


func _sd_segment(p: Vector2, a: Vector2, b: Vector2) -> float:
	var pa := p - a
	var ba := b - a
	var h := clampf(pa.dot(ba) / ba.dot(ba), 0.0, 1.0)
	return (pa - ba * h).length()
