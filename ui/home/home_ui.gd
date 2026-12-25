class_name HomeUI
extends RefCounted
## Home's type and pieces, in the ride HUD's style (Design.md, Home): sizes as
## given, white figures, dim words, no outlines.

const MARGIN := 58.0
const TOP := 128.0                 ## where a tab's page starts
const GAP := 18
const CARD := Color(HudStyle.SCRIM, 0.62)
const CARD_HOVER := Color(HudStyle.SCRIM, 0.8)
const RADIUS := 16


static func text(parent: Control, words: String, size: int, weight := 520, color := HudStyle.TEXT) -> Label:
	var l := Label.new()
	l.text = words
	l.add_theme_font_override("font", GrooveHud.font({"weight": weight}))
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l


## A figure and its small unit on one baseline.
static func figure(parent: Control, value: String, unit: String, size := 59) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 7)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(h)
	var big := text(h, value, size, 720)
	var small := text(h, unit, 21 if size > 50 else 17, 520, HudStyle.TEXT_DIM)
	HudStyle.share_baseline(h, big, small)
	(small.get_parent() as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
	return h


## A pill button at an exact size.
static func pill(parent: Control, words: String, on_pressed: Callable, size := 19, primary := false) -> Button:
	var b := HudStyle.button(parent, words, size, on_pressed, "primary" if primary else "ghost")
	b.add_theme_font_override("font", GrooveHud.font({"weight": 700 if primary else 600}))
	b.add_theme_font_size_override("font_size", size)
	HudStyle.style_button(b, "primary" if primary else "ghost", int(size * (1.6 if primary else 0.85)), int(size * 0.42))
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return b


## Words that act as a button, with no box: the tabs, the trainer, a planned day.
static func bare(parent: Control, words: String, on_pressed: Callable, size := 21, weight := 600, color := HudStyle.TEXT) -> Button:
	var b := Button.new()
	b.text = words
	b.flat = true
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_override("font", GrooveHud.font({"weight": weight}))
	b.add_theme_font_size_override("font_size", size)
	for st in ["normal", "hover", "pressed", "focus", "disabled"]:
		b.add_theme_stylebox_override(st, StyleBoxEmpty.new())
	tint(b, color)
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.pressed.connect(on_pressed)
	parent.add_child(b)
	return b


static func tint(b: Button, color: Color) -> void:
	b.add_theme_color_override("font_color", color)
	for st in ["font_hover_color", "font_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(st, HudStyle.TEXT)


## A section's small dim title, with room for buttons at its right end.
static func section(parent: Control, words: String) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	h.custom_minimum_size.y = 40
	parent.add_child(h)
	var l := text(h, words, 21, 520, HudStyle.TEXT_DIM)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return h


static func grid(parent: Control, columns := 4) -> GridContainer:
	var g := GridContainer.new()
	g.columns = columns
	g.add_theme_constant_override("h_separation", GAP)
	g.add_theme_constant_override("v_separation", GAP)
	g.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(g)
	return g


## Empty cells to the end of the first row, so a card is as wide alone as in company.
static func fill(g: GridContainer) -> void:
	if g == null:
		return
	for i in range(g.get_child_count(), g.columns):
		var c := Control.new()
		c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
		g.add_child(c)


static func space(parent: Control, height: float) -> void:
	var c := Control.new()
	c.custom_minimum_size.y = height
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(c)


## A scrolling page that melts away toward the bottom; returns what goes in it.
static func scroller(parent: Control) -> VBoxContainer:
	var fade := EdgeFade.new()
	fade.fade = 90.0
	fade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	parent.add_child(fade)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	fade.add_child(scroll)
	# Melt away at the top too, once scrolled.
	scroll.get_v_scroll_bar().value_changed.connect(func(y: float) -> void: fade.top = clampf(y, 0.0, 40.0))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(v)
	return v


static func gradient(from: Vector2, to: Vector2, stops: Array) -> TextureRect:
	var g := Gradient.new()
	var at := PackedFloat32Array()
	var colors := PackedColorArray()
	for s: Array in stops:
		at.append(s[0])
		colors.append(Color(HudStyle.SCRIM, s[1]))
	g.offsets = at
	g.colors = colors
	var tex := GradientTexture2D.new()
	tex.gradient = g
	tex.fill_from = from
	tex.fill_to = to
	tex.width = 4 if from.x == to.x else 256
	tex.height = 4 if from.y == to.y else 256
	var t := TextureRect.new()
	t.texture = tex
	t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	t.stretch_mode = TextureRect.STRETCH_SCALE
	t.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return t
