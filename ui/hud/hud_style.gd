class_name HudStyle
extends RefCounted
## Shared look for the ride HUD: pixel type, translucent bordered panels, and chunky
## progress bars, in the spirit of the reference layout.

# Type (Design.md): Pixel Operator for display sizes, Departure Mono for UI text.
const FONT_UI := "res://assets/fonts/DepartureMono-Regular.otf"
const FONT_SANS := "res://assets/fonts/DMSans-Variable.ttf"   ## glass mode (SIL OFL)
const FONT_DISPLAY := "res://assets/fonts/PixelOperator.ttf"
const FONT_DISPLAY_BOLD := "res://assets/fonts/PixelOperator-Bold.ttf"
const DISPLAY_FROM := 20        # labels this size and up use the display face
const SPRITE_SHEET := "res://assets/images/groove-icon-sprite-sheet-8x4-transparent.png"
## Icon name -> pixel region in the sprite sheet, trimmed to the glyph so icons
## centre and align like the vectors. Names not here fall back to assets/icons/*.svg.
const SPRITES := {
	"bluetooth": Rect2(110, 66, 109, 170),
	"heart": Rect2(338, 85, 157, 145),
	"signal": Rect2(588, 88, 158, 135),
	"gear": Rect2(827, 69, 160, 160),
	"pause": Rect2(1096, 88, 115, 128),
	"camera": Rect2(1311, 92, 163, 130),
	"sound": Rect2(1557, 88, 169, 128),
	"lock": Rect2(1814, 73, 125, 150),
	"check": Rect2(85, 302, 170, 146),
	"warning": Rect2(337, 302, 162, 152),
	"play": Rect2(606, 311, 119, 137),
	"trash": Rect2(837, 301, 130, 154),
	"bolt": Rect2(1099, 302, 100, 147),
	"rider": Rect2(1301, 298, 173, 153),
	"gauge": Rect2(1546, 311, 178, 139),
	"stopwatch": Rect2(1808, 290, 143, 171),
	"home": Rect2(79, 531, 153, 152),
	"bike": Rect2(320, 555, 190, 213),
	"history": Rect2(567, 571, 189, 100),
	"flag": Rect2(827, 531, 166, 237),
	"mountain": Rect2(1068, 520, 157, 183),
	"user": Rect2(1323, 539, 133, 146),
	"trophy": Rect2(1557, 546, 153, 137),
	"star": Rect2(1808, 539, 148, 144),
	"pizza": Rect2(84, 772, 171, 162),
	"bottle": Rect2(368, 768, 81, 173),
	"snowflake": Rect2(580, 776, 145, 157),
	"thermometer": Rect2(860, 768, 82, 172),
	"wrench": Rect2(1068, 777, 157, 163),
	"music": Rect2(1317, 777, 134, 150),
	"refresh": Rect2(1557, 784, 146, 149),
	"chevron-right": Rect2(1802, 801, 155, 113),
}
static var _sheet: Texture2D
# Groove tokens (Design.md). Change colours here, never per screen.
const INK := Color("000c18")
const SCRIM := Color("0c0a09")   ## the dark behind and over the menus: black, a breath warm (not the blue ink)
const NAVY := Color("012041")
const ICE := Color("f4f5f5")
const CYAN := Color("00b7f5")
const TEAL := Color("01b5cc")
const YELLOW := Color("feb801")
const ORANGE := Color("ef6a01")
const RED := Color("dc352d")
const GREEN := Color("3ccf6a")
const BORDER := Color(0.4, 0.52, 0.66, 0.35)
const INK_TEXT := Color("01040a")

const PANEL := Color(0.008, 0.055, 0.12, 0.82)
const PANEL_ROW := Color(0.043, 0.165, 0.32, 0.75)
const ACCENT := ORANGE
const BAR_BG := Color(0.024, 0.094, 0.18, 0.95)
const BAR_FG := CYAN
const TEXT := ICE
const TEXT_DIM := Color(0.957, 0.961, 0.961, 0.6)
const CARD := Color(0.024, 0.094, 0.18, 0.9)
const INPUT := Color(0.0, 0.047, 0.094, 0.92)
const BUTTON := Color(0.043, 0.165, 0.32, 0.9)
const BUTTON_HOVER := Color(0.086, 0.29, 0.525, 1.0)
const BUTTON_PRESSED := Color(0.024, 0.125, 0.25, 1.0)
const OK_GREEN := GREEN
const WARN_RED := RED
const RADIUS := 6   # the size of the corner step
# Glass (Design.md, Glass). Edges are quiet: a pane reads by its frost, not its outline.
const GLASS_RIM := 0.4                                   ## strength of a pane's rim highlight (glass.gdshader)
const GLASS_LINE := Color(1, 1, 1, 0.1)                  ## hairlines: input edges, dividers between groups
const GLASS_PILL_RIM := Color(1, 1, 1, 0.12)             ## a glass button's edge
const GLASS_ITEM := Color(1, 1, 1, 0.045)                ## an item on a pane (a row, a bubble): a flat fill, never glass
const GLASS_ITEM_HOVER := Color(1, 1, 1, 0.08)
const GLASS_ITEM_PICKED := Color(0.0, 0.718, 0.961, 0.16)
const GLASS_ITEM_PICKED_LINE := Color(0.0, 0.718, 0.961, 0.45)

static var _fonts: Dictionary = {}

## Glass mode: DM Sans at real weights, "liquid glass" panels, pill buttons,
## line icons, sentence case. The whole game uses it, so the menus and the ride
## look like one thing; false brings back the pixel type and stepped panels.
static var glass := true
## True while the ride screen is up: its HUD asks for the exact sizes it wants.
## The menus were laid out around the pixel faces' TV floor (22 px and up), so
## outside a ride glass text is scaled up by MENU_SCALE and never below MENU_FLOOR.
static var ride := false
const MENU_SCALE := 1.45
const MENU_FLOOR := 17


## UI face for everything small; display face (bold at 700+) from DISPLAY_FROM up.
static func font(weight: int = 500, size: int = 0) -> Font:
	if glass:
		return _sans(weight)
	var path := FONT_UI
	if size >= DISPLAY_FROM:
		path = FONT_DISPLAY_BOLD if weight >= 700 else FONT_DISPLAY
	if not _fonts.has(path):
		var f: FontFile = load(path)
		# Pixel faces: no smoothing, whole-pixel positioning.
		f.antialiasing = TextServer.FONT_ANTIALIASING_NONE
		f.hinting = TextServer.HINTING_NONE
		f.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_DISABLED
		_fonts[path] = f
	return _fonts[path]


## Sizes snap UP to each face's native grid so the pixels stay square, and never
## below the TV floor: UI text is 22 px (33 for larger UI), display text 32 px and up.
const UI_FLOOR := 22
const DISPLAY_FLOOR := 32

static func snap_size(size: int) -> int:
	if glass:
		return size if ride else maxi(MENU_FLOOR, int(round(size * MENU_SCALE)))
	if size < DISPLAY_FROM:
		return maxi(UI_FLOOR, int(ceil(size / 11.0)) * 11)
	return maxi(DISPLAY_FLOOR, int(ceil(size / 16.0)) * 16)


## For text whose pixel-mode size is used as given (fields, segmented controls):
## the same size there, the menu scale in glass mode.
static func ui_size(size: int) -> int:
	return snap_size(size) if glass else size


## DM Sans (the variable font's wght axis): Medium for all HUD text, Black for
## the numbers asked for at 1000 (target and current watts), Bold for headings
## asked for at 800. Bob, 2026-11-21: Regular read too light over the scene.
static func _sans(weight: int) -> Font:
	weight = 1000 if weight >= 1000 else (760 if weight >= 800 else 500)
	var key := "sans:%d" % weight
	if not _fonts.has(key):
		var fv := FontVariation.new()
		fv.base_font = load(FONT_SANS)
		var ts := TextServerManager.get_primary_interface()
		fv.variation_opentype = {ts.name_to_tag("wght"): weight, ts.name_to_tag("opsz"): 14}
		_fonts[key] = fv
	return _fonts[key]


## Sentence case in glass mode ("REP 2 OF 6" -> "Rep 2 of 6"); unchanged otherwise.
static func caps(text: String) -> String:
	if not glass or text.is_empty():
		return text
	return text.substr(0, 1).to_upper() + text.substr(1).to_lower()


## Units read lower case in glass mode ("KM/H" -> "km/h").
static func unit(text: String) -> String:
	return text.to_lower() if glass and text != "ET" else text


## Icon texture: a cell of the sprite sheet, or the SVG of that name (the line
## set in glass mode, when it has one).
static func icon_texture(icon_name: String) -> Texture2D:
	if glass and ResourceLoader.exists("res://assets/icons/line/%s.svg" % icon_name):
		return load("res://assets/icons/line/%s.svg" % icon_name)
	if SPRITES.has(icon_name):
		if _sheet == null:
			_sheet = load(SPRITE_SHEET)
		var at := AtlasTexture.new()
		at.atlas = _sheet
		at.region = SPRITES[icon_name]
		return at
	return load("res://assets/icons/%s.svg" % icon_name)


static func is_sprite(icon_name: String) -> bool:
	return SPRITES.has(icon_name)


static func label(parent: Control, text: String, size: int, weight: int = 500, color := TEXT) -> Label:
	var l := Label.new()
	l.text = text
	size = snap_size(size)
	l.add_theme_font_override("font", font(weight, size))
	l.add_theme_font_size_override("font_size", size)
	# Pixel faces carry generous line height; pull wrapped lines together a little.
	l.add_theme_constant_override("line_spacing", 0 if glass else (-4 if size >= DISPLAY_FROM else -3))
	l.add_theme_color_override("font_color", color)
	parent.add_child(l)
	return l


## Put `small` on the same text baseline as `big`. Godot containers align
## boxes, not baselines; a label's box bottom sits one font descent below the
## baseline, so the smaller label is lifted by the difference in descents.
static func share_baseline(row: BoxContainer, big: Label, small: Label) -> void:
	row.alignment = row.alignment   # no-op; documents that children are bottom-aligned below
	big.size_flags_vertical = Control.SIZE_SHRINK_END
	var big_font := big.get_theme_font("font")
	var small_font := small.get_theme_font("font")
	var d_big := big_font.get_descent(big.get_theme_font_size("font_size"))
	var d_small := small_font.get_descent(small.get_theme_font_size("font_size"))
	var lift := maxf(d_big - d_small, 0.0)
	# Re-parent the small label into a margin box that raises it by `lift`.
	var idx := small.get_index()
	row.remove_child(small)
	var m := MarginContainer.new()
	m.size_flags_vertical = Control.SIZE_SHRINK_END
	m.add_theme_constant_override("margin_bottom", int(round(lift)))
	m.add_child(small)
	row.add_child(m)
	row.move_child(m, idx)


static func panel(parent: Control, color := PANEL, radius := RADIUS, pad := 12, border := true) -> PanelContainer:
	if glass:
		var g := GlassPanel.new(Color(color.r, color.g, color.b, clampf(color.a * 0.45, 0.18, 0.5)), 24.0 if radius >= RADIUS else 16.0, pad + 4)
		parent.add_child(g)
		return g
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = color
	pixel_corners(sb, radius)
	sb.content_margin_left = pad
	sb.content_margin_right = pad
	sb.content_margin_top = pad * 0.6
	sb.content_margin_bottom = pad * 0.6
	if border:
		sb.set_border_width_all(1)
		sb.border_color = BORDER
	p.add_theme_stylebox_override("panel", sb)
	parent.add_child(p)
	return p


static func bar(parent: Control, height := 12, radius := 6, fg := BAR_FG) -> ProgressBar:
	var b := ProgressBar.new()
	b.min_value = 0.0
	b.max_value = 1.0
	b.value = 0.0
	b.show_percentage = false
	b.custom_minimum_size.y = height
	var bg := StyleBoxFlat.new()
	bg.bg_color = BAR_BG
	pixel_corners(bg, radius)
	var fill := StyleBoxFlat.new()
	fill.bg_color = fg
	pixel_corners(fill, radius)
	b.add_theme_stylebox_override("background", bg)
	b.add_theme_stylebox_override("fill", fill)
	parent.add_child(b)
	return b


## kind: "ghost" (row fill, ice text; HUD and toolbars), "primary" (cyan fill,
## ink text), "secondary" (cyan outline). Button text is uppercase per Design.md.
static func button(parent: Control, text: String, size: int, on_pressed: Callable, kind := "ghost") -> Button:
	var b := Button.new()
	b.text = text if glass else text.to_upper()
	b.focus_mode = Control.FOCUS_NONE   # keys go to the screen's shortcuts, never to a lingering focused button
	b.add_theme_font_override("font", font(700, size))
	b.add_theme_font_size_override("font_size", snap_size(size))
	style_button(b, kind)
	b.pressed.connect(on_pressed)
	parent.add_child(b)
	return b


static func style_button(b: Button, kind := "ghost", pad_x := 14, pad_y := 7) -> void:
	if glass:
		_glass_button(b, kind, pad_x + 6, pad_y + 2)
		return
	match kind:
		"primary":
			b.add_theme_stylebox_override("normal", flat(CYAN, RADIUS, pad_x, pad_y))
			b.add_theme_stylebox_override("hover", flat(CYAN.lightened(0.15), RADIUS, pad_x, pad_y))
			b.add_theme_stylebox_override("pressed", flat(CYAN.darkened(0.2), RADIUS, pad_x, pad_y))
			b.add_theme_stylebox_override("disabled", flat(Color(CYAN, 0.3), RADIUS, pad_x, pad_y))
			for st in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
				b.add_theme_color_override(st, INK_TEXT)
			b.add_theme_color_override("font_disabled_color", Color(INK_TEXT, 0.5))
		"secondary":
			b.add_theme_stylebox_override("normal", flat(Color(0, 0, 0, 0), RADIUS, pad_x, pad_y, CYAN))
			b.add_theme_stylebox_override("hover", flat(Color(CYAN, 0.15), RADIUS, pad_x, pad_y, CYAN))
			b.add_theme_stylebox_override("pressed", flat(Color(CYAN, 0.3), RADIUS, pad_x, pad_y, CYAN))
			b.add_theme_stylebox_override("disabled", flat(Color(0, 0, 0, 0), RADIUS, pad_x, pad_y, Color(CYAN, 0.3)))
			for st in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
				b.add_theme_color_override(st, CYAN)
			b.add_theme_color_override("font_disabled_color", Color(CYAN, 0.4))
		_:
			b.add_theme_stylebox_override("normal", flat(BUTTON, RADIUS, pad_x, pad_y, BORDER))
			b.add_theme_stylebox_override("hover", flat(BUTTON_HOVER, RADIUS, pad_x, pad_y, Color(CYAN, 0.6)))
			b.add_theme_stylebox_override("pressed", flat(BUTTON_PRESSED, RADIUS, pad_x, pad_y, CYAN))
			b.add_theme_stylebox_override("disabled", flat(Color(BUTTON, 0.35), RADIUS, pad_x, pad_y, Color(BORDER, 0.2)))
			for st in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
				b.add_theme_color_override(st, TEXT)
			b.add_theme_color_override("font_disabled_color", Color(1, 1, 1, 0.35))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())


## Frosted pill buttons: white glass, a brighter rim, cyan glass for primary.
static func _glass_button(b: Button, kind: String, pad_x: int, pad_y: int) -> void:
	var base := Color(CYAN, 0.8) if kind == "primary" else Color(1, 1, 1, 0.14)
	var rim := Color(1, 1, 1, 0.2) if kind == "primary" else GLASS_PILL_RIM
	b.add_theme_stylebox_override("normal", _pill(base, rim, pad_x, pad_y))
	b.add_theme_stylebox_override("hover", _pill(Color(base, base.a + 0.1).lightened(0.1), rim, pad_x, pad_y))
	b.add_theme_stylebox_override("pressed", _pill(Color(base, base.a + 0.18), Color(rim, rim.a + 0.12), pad_x, pad_y))
	# Disabled: a clear pill with dim ice text, whatever its kind (dark text on faded cyan read poorly).
	b.add_theme_stylebox_override("disabled", _pill(Color(1, 1, 1, 0.06), GLASS_PILL_RIM, pad_x, pad_y))
	var text := INK_TEXT if kind == "primary" else TEXT
	for st in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(st, text)
	b.add_theme_color_override("font_disabled_color", Color(TEXT, 0.5))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())


static func _pill(fill: Color, rim: Color, pad_x: int, pad_y: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = fill
	sb.set_corner_radius_all(999)
	sb.corner_detail = 12
	sb.anti_aliasing = true
	sb.set_border_width_all(1)
	sb.border_color = rim
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	return sb


## Icon-only button (24-unit SVG from assets/icons), tinted ice.
static func icon_button(parent: Control, icon_name: String, on_pressed: Callable, size := 16, kind := "ghost") -> Button:
	var b := Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.icon = icon_texture(icon_name)
	b.expand_icon = true
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER       # Godot parks a lone icon at the left otherwise
	b.vertical_icon_alignment = VERTICAL_ALIGNMENT_CENTER
	b.custom_minimum_size = Vector2(size + 14, size + 10)
	b.add_theme_constant_override("icon_max_width", size)
	style_button(b, kind, 5, 3)   # slim padding so the icon has room to draw
	var tint := INK_TEXT if kind == "primary" else (CYAN if kind == "secondary" else TEXT)
	if is_sprite(icon_name):
		tint = Color.WHITE
	for st in ["icon_normal_color", "icon_hover_color", "icon_pressed_color", "icon_focus_color"]:
		b.add_theme_color_override(st, tint)
	b.pressed.connect(on_pressed)
	parent.add_child(b)
	return b


## Tinted vector icon.
static func icon(parent: Control, icon_name: String, size := 16, color := TEXT) -> TextureRect:
	var t := TextureRect.new()
	t.texture = icon_texture(icon_name)
	t.custom_minimum_size = Vector2(size, size)
	t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	# Sprites carry their own colours and stay crisp; SVGs are tinted.
	t.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS if is_sprite(icon_name) else CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	t.modulate = Color.WHITE if is_sprite(icon_name) else color
	t.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	parent.add_child(t)
	return t


## Text link: cyan, no box, underlined on hover.
static func link(parent: Control, text: String, on_pressed: Callable, size := 13) -> LinkButton:
	var l := LinkButton.new()
	l.text = text
	l.focus_mode = Control.FOCUS_NONE
	l.underline = LinkButton.UNDERLINE_MODE_ON_HOVER
	l.add_theme_font_override("font", font(500, size))
	l.add_theme_font_size_override("font_size", snap_size(size))
	l.add_theme_color_override("font_color", CYAN)
	l.add_theme_color_override("font_hover_color", CYAN.lightened(0.2))
	l.add_theme_color_override("font_pressed_color", CYAN)
	l.add_theme_color_override("font_focus_color", CYAN)
	l.pressed.connect(on_pressed)
	parent.add_child(l)
	return l


## "Show in Finder" on macOS, Explorer on Windows, Files elsewhere.
static func file_manager_label() -> String:
	match OS.get_name():
		"macOS": return "Show in Finder"
		"Windows": return "Show in Explorer"
	return "Show in Files"


## Small uppercase section label in cyan.
## Uppercase in the pixel look; glass is sentence case, as written (Design.md, Glass).
static func section_label(parent: Control, text: String, size := 12, color := CYAN, weight := 700) -> Label:
	return label(parent, text if glass else text.to_upper(), size, weight, color)


## Corners are a single 45° step (corner_detail 1), not a curve: blocky like the type.
static func pixel_corners(sb: StyleBoxFlat, radius: int) -> void:
	if glass:
		sb.set_corner_radius_all(radius * 3)
		sb.corner_detail = 8
		sb.anti_aliasing = true
		return
	sb.set_corner_radius_all(radius)
	sb.corner_detail = 1
	sb.anti_aliasing = false


static func flat(color: Color, radius := 6, pad_x := 10, pad_y := 6, border := Color(0, 0, 0, 0)) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = color
	pixel_corners(sb, radius)
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	if border.a > 0.0:
		sb.set_border_width_all(1)
		sb.border_color = border
	return sb


## Text field in the HUD style. Expands horizontally unless the caller says otherwise.
static func input(parent: Control, text: String, placeholder := "", secret := false, size := 14) -> LineEdit:
	var e := LineEdit.new()
	e.text = text
	e.placeholder_text = placeholder
	e.secret = secret
	e.add_theme_font_override("font", font(500))
	e.add_theme_font_size_override("font_size", ui_size(size))
	var edge := GLASS_LINE if glass else BORDER
	var fill := Color(0, 0, 0, 0.28) if glass else INPUT
	e.add_theme_stylebox_override("normal", flat(fill, RADIUS, 10, 7, edge))
	e.add_theme_stylebox_override("focus", flat(fill, RADIUS, 10, 7, Color(CYAN, 0.6) if glass else CYAN))
	e.add_theme_stylebox_override("read_only", flat(fill, RADIUS, 10, 7, edge))
	e.add_theme_color_override("font_color", TEXT)
	e.add_theme_color_override("font_placeholder_color", Color(1, 1, 1, 0.35))
	e.add_theme_color_override("caret_color", TEXT)
	e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(e)
	return e


## Segmented control: one button per option, the selected one lit. Calls
## on_change(index) when the user picks another. Returns the button row.
static func segmented(parent: Control, options: Array, selected: int, on_change: Callable, size := 13) -> HBoxContainer:
	var wrap := panel(parent, INPUT, RADIUS + 1, 3)
	wrap.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 2)
	wrap.add_child(row)
	var on_sb := flat(CYAN, RADIUS - 1, 11, 4)
	var off_sb := flat(Color(0, 0, 0, 0), RADIUS - 1, 11, 4)
	var off_hover := flat(Color(CYAN, 0.12), RADIUS - 1, 11, 4)
	var buttons: Array[Button] = []
	for opt in options:
		var b := Button.new()
		b.text = str(opt)
		b.toggle_mode = true
		b.focus_mode = Control.FOCUS_NONE
		b.add_theme_font_override("font", font(700))
		b.add_theme_font_size_override("font_size", ui_size(size))
		b.add_theme_color_override("font_pressed_color", INK_TEXT)
		b.add_theme_color_override("font_hover_pressed_color", INK_TEXT)
		b.add_theme_color_override("font_hover_color", TEXT)
		row.add_child(b)
		buttons.append(b)
	var apply := func(sel: int) -> void:
		for i in buttons.size():
			var b := buttons[i]
			b.set_pressed_no_signal(i == sel)
			b.add_theme_stylebox_override("normal", on_sb if i == sel else off_sb)
			b.add_theme_stylebox_override("hover", on_sb if i == sel else off_hover)
			b.add_theme_stylebox_override("pressed", on_sb)
			b.add_theme_stylebox_override("hover_pressed", on_sb)
			b.add_theme_color_override("font_color", INK_TEXT if i == sel else TEXT_DIM)
	for i in buttons.size():
		buttons[i].pressed.connect(func() -> void:
			apply.call(i)
			on_change.call(i))
	apply.call(selected)
	return row


## Horizontal slider with a thin track and a round grabber.
static func slider(parent: Control) -> HSlider:
	var s := HSlider.new()
	var track := flat(BAR_BG, 3, 0, 3)
	var fill := flat(CYAN, 3, 0, 3)
	s.add_theme_stylebox_override("slider", track)
	s.add_theme_stylebox_override("grabber_area", fill)
	s.add_theme_stylebox_override("grabber_area_highlight", fill)
	s.add_theme_icon_override("grabber", _grabber(Color(0.93, 0.93, 0.96)))
	s.add_theme_icon_override("grabber_highlight", _grabber(Color.WHITE))
	s.add_theme_icon_override("grabber_disabled", _grabber(Color(0.5, 0.5, 0.55)))
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(s)
	return s


static var _grabbers: Dictionary = {}

static func _grabber(color: Color) -> Texture2D:
	if _grabbers.has(color):
		return _grabbers[color]
	var n := 14
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var c := (n - 1) * 0.5
	for y in n:
		for x in n:
			var d := Vector2(x - c, y - c).length()
			var a := clampf(c - d + 0.5, 0.0, 1.0)
			img.set_pixel(x, y, Color(color.r, color.g, color.b, a))
	var tex := ImageTexture.create_from_image(img)
	_grabbers[color] = tex
	return tex


## One workout block as in the ride HUD: intervals show "6 x" with the on/off
## lines, other blocks a single right-aligned line. `g` is a WorkoutSummary row.
static func block_row(parent: Control, g: Dictionary, big := 26, small := 16, bg := PANEL_ROW) -> PanelContainer:
	var row := PanelContainer.new()
	var effort := WorkoutColors.for_fraction(float(g.get("peak", 0.0)), bool(g.get("has_target", true)))
	var tinted := WorkoutColors.row_background(bg, effort)
	row.set_meta("bg", tinted)   # the ride HUD restores this after the active highlight moves on
	style_block_row(row, tinted)
	row.set_meta("effort", effort)
	parent.add_child(row)
	if g.kind == "intervals":
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 12)
		row.add_child(h)
		var count_l := label(h, "%d x" % int(g.count), big, 700)
		count_l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var lines := VBoxContainer.new()
		lines.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lines.add_theme_constant_override("separation", 0)
		h.add_child(lines)
		label(lines, "%s @ %dw%s" % [duration(g.on_dur), int(g.on_w), rpm_suffix(int(g.get("on_rpm", 0)))], small, 700).horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		label(lines, "%s @ %dw%s" % [duration(g.off_dur), int(g.off_w), rpm_suffix(int(g.get("off_rpm", 0)))], small, 700).horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	else:
		label(row, g.text, small, 700).horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	return row


static func rpm_suffix(rpm: int) -> String:
	return "   %drpm" % rpm if rpm > 0 else ""


## How far off a cadence target still counts as on it (rpm either side).
const CADENCE_TOLERANCE := 5

## Live cadence colour: green on target, orange off it, plain with no target.
static func cadence_color(rpm: int, target: int) -> Color:
	if target <= 0 or rpm <= 0:
		return TEXT
	return GREEN if absi(rpm - target) <= CADENCE_TOLERANCE else ORANGE


static func style_block_row(row: PanelContainer, bg: Color) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	pixel_corners(sb, RADIUS)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	row.add_theme_stylebox_override("panel", sb)


## Settings card: title, optional one-line help, optional action button on the
## title row. Returns the box to fill.
## In glass mode a section is a group on its pane, not a card: its title and
## rows, with a hairline above it when another group comes before.
static func section(parent: Control, title: String, help := "", action_text := "", action := Callable()) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	if glass:
		if parent.get_child_count() > 0:
			divider(parent)
		parent.add_child(v)
	else:
		panel(parent, CARD, RADIUS, 16).add_child(v)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	v.add_child(head)
	section_label(head, title, 12).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if action_text != "":
		button(head, action_text, 12, action)
	if help != "":
		var h := label(v, help, 12, 500, Color(1, 1, 1, 0.5))
		h.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return v


## A hairline across a pane, between groups.
static func divider(parent: Control) -> Control:
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_top", 8)
	m.add_theme_constant_override("margin_bottom", 8)
	var line := ColorRect.new()
	line.color = GLASS_LINE if glass else BORDER
	line.custom_minimum_size.y = 1
	m.add_child(line)
	parent.add_child(m)
	return m


## A picked item in a list (a scene, a route): cyan fill on a pane, or the
## cyan outline of the pixel look.
static func mark_item(row: PanelContainer, picked: bool) -> void:
	if row is GlassPanel:
		(row as GlassPanel).selected = picked
	else:
		row.add_theme_stylebox_override("panel", flat(CARD, RADIUS, 10, 8, CYAN if picked else BORDER))


## Rows that open or pick something light up under the pointer.
static func hover_item(row: Control) -> void:
	row.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	if row is GlassPanel:
		row.mouse_entered.connect(func() -> void: (row as GlassPanel).hovered = true)
		row.mouse_exited.connect(func() -> void: (row as GlassPanel).hovered = false)
	else:
		row.mouse_entered.connect(func() -> void: row.modulate = Color(1.15, 1.15, 1.2))
		row.mouse_exited.connect(func() -> void: row.modulate = Color.WHITE)


## Labelled form row: a fixed-width caption, then whatever the caller adds.
static func row(parent: Control, caption: String, caption_width := 110) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	parent.add_child(h)
	h.set_meta("caption", caption)   # for the coach's guide (SettingsPanel.guide_target)
	var l := label(h, caption, 13, 500, TEXT_DIM)
	l.custom_minimum_size.x = caption_width
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return h


## Human duration like the reference: "10min", "1min", "30s", "1:30".
static func duration(seconds: float) -> String:
	var s := int(round(seconds))
	if s % 60 == 0:
		return "%dmin" % (s / 60)
	if s < 60:
		return "%ds" % s
	return "%d:%02d" % [s / 60, s % 60]
