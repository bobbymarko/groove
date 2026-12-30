class_name CoachDialog
extends GlassPanel
## Coach notes as a centred dialog box with a portrait on the left, the way
## characters talk in Star Fox: text types in, holds, then fades. Uses
## assets/images/coach-avatar.png as the portrait when present, else a drawn placeholder.

const PORTRAIT_PATH := "res://assets/images/coach-avatar.png"
const CHARS_PER_SECOND := 45.0
const HOLD_SECONDS := 6.0
const FADE_SECONDS := 0.6

var label: Label
var subtitle := false     ## set before adding: a centred line over the world, no box or portrait (the Groove HUD)
var _portrait: Control
var _shadow: Array[Label] = []   ## subtitle mode: the soft shadow's layers
const SHADOW_WIDTHS := [14, 40]   ## outline widths, px: a near and a far layer make the soft falloff (each width is its own glyph drawing, so two, not four)
const SHADOW_ALPHA := 0.13
var _time := 0.0
var _hold_until := 0.0
var _hold_forever := false
var _full_text := ""


func _ready() -> void:
	if subtitle:
		_subtitle_layout()
		return
	if HudStyle.glass:
		_glass_layout()
		return
	material = null     # the pixel HUD's box, not glass
	var sb := StyleBoxFlat.new()
	sb.bg_color = HudStyle.PANEL
	sb.corner_detail = 1
	sb.anti_aliasing = false
	sb.set_corner_radius_all(12)
	sb.content_margin_left = 18
	sb.content_margin_right = 26
	sb.content_margin_top = 14
	sb.content_margin_bottom = 14
	sb.border_width_bottom = 3
	sb.border_width_top = 3
	sb.border_width_left = 3
	sb.border_width_right = 3
	sb.border_color = Color(HudStyle.CYAN, 0.7)
	add_theme_stylebox_override("panel", sb)
	custom_minimum_size = Vector2(880, 0)
	_layout(150, 30)


## Glass mode: the HUD's glass with room around the text, a smaller portrait.
func _glass_layout() -> void:
	var sb := StyleBoxEmpty.new()
	sb.content_margin_left = 16
	sb.content_margin_right = 28
	sb.content_margin_top = 16
	sb.content_margin_bottom = 16
	add_theme_stylebox_override("panel", sb)
	custom_minimum_size = Vector2(840, 0)
	_layout(112, 28)


## Groove HUD: the coach speaks in subtitles, body type over a soft shadow, shown whole.
## Labels have no blurred shadow, so the shadow is built from copies of the line drawn
## as ever wider, fainter outlines stacked under it (the container overlays its children).
func _subtitle_layout() -> void:
	material = null
	add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	custom_minimum_size = Vector2(900, 0)
	for w in SHADOW_WIDTHS:
		var h := _subtitle_label()
		h.add_theme_color_override("font_color", Color(0, 0, 0, 0))
		h.add_theme_color_override("font_outline_color", Color(0, 0, 0, SHADOW_ALPHA))
		h.add_theme_constant_override("outline_size", w)
		_shadow.append(h)
	label = _subtitle_label()
	modulate.a = 0.0
	visible = false


func _subtitle_label() -> Label:
	var l := Label.new()
	l.add_theme_font_override("font", GrooveHud.font(GrooveHud.BODY))
	l.add_theme_font_size_override("font_size", int(GrooveHud.BODY.size))
	l.add_theme_color_override("font_color", HudStyle.TEXT)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(l)
	return l


func _layout(portrait: int, text_size: int) -> void:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 20)
	add_child(h)
	if ResourceLoader.exists(PORTRAIT_PATH):
		var tr := TextureRect.new()
		tr.texture = load(PORTRAIT_PATH)
		tr.custom_minimum_size = Vector2(portrait, portrait)
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		_portrait = tr
	else:
		_portrait = CoachPortrait.new()
		_portrait.custom_minimum_size = Vector2(portrait, portrait)
	h.add_child(_portrait)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	h.add_child(v)
	label = HudStyle.label(v, "", text_size, 600 if HudStyle.glass else 700)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.visible_characters_behavior = TextServer.VC_CHARS_AFTER_SHAPING
	modulate.a = 0.0
	visible = false


## Show a note. hold_seconds <= 0 keeps it on screen.
func say(text: String, hold_seconds: float = HOLD_SECONDS) -> void:
	_full_text = text
	label.text = text
	label.visible_characters = -1 if subtitle else 0
	for h in _shadow:
		h.text = text
	_time = 0.0
	_hold_forever = hold_seconds <= 0.0
	_hold_until = text.length() / CHARS_PER_SECOND + hold_seconds   # typing time, or reading time for a subtitle
	visible = true
	modulate.a = 1.0


## Still typing the line out.
func is_typing() -> bool:
	return not subtitle and visible and label.visible_characters < _full_text.length() and label.visible_characters != -1


## Show the whole line now.
func finish_typing() -> void:
	_time = maxf(_time, _full_text.length() / CHARS_PER_SECOND)
	label.visible_characters = -1


func dismiss() -> void:
	_hold_forever = false
	_hold_until = 0.0


func _process(delta: float) -> void:
	if not visible:
		return
	_time += delta
	if not subtitle:
		label.visible_characters = mini(int(_time * CHARS_PER_SECOND), _full_text.length())
	if _hold_forever or _time < _hold_until:
		return
	modulate.a = move_toward(modulate.a, 0.0, delta / FADE_SECONDS)
	if modulate.a <= 0.001:
		visible = false


## Placeholder portrait drawn from shapes: helmet, face, goggles. Replace by
## dropping a square PNG at res://assets/coach.png.
class CoachPortrait:
	extends Control

	func _draw() -> void:
		var s := size
		var c := s * 0.5
		var r := minf(s.x, s.y) * 0.5
		draw_rect(Rect2(Vector2.ZERO, s), Color(0.12, 0.14, 0.2, 0.9))
		# Face
		draw_circle(c + Vector2(0, r * 0.12), r * 0.62, Palette.RIDER_SKIN)
		# Helmet: dome plus a brim
		draw_circle(c - Vector2(0, r * 0.22), r * 0.68, Palette.RIDER_RED)
		draw_rect(Rect2(c.x - r * 0.72, c.y - r * 0.02, r * 1.44, r * 0.16), Palette.RIDER_RED)
		draw_rect(Rect2(c.x - r * 0.72, c.y + r * 0.08, r * 1.44, r * 0.09), Color(0.55, 0.13, 0.16))
		# Goggles
		draw_rect(Rect2(c.x - r * 0.62, c.y + r * 0.2, r * 1.24, r * 0.34), Color(0.1, 0.11, 0.16))
		draw_rect(Rect2(c.x - r * 0.55, c.y + r * 0.25, r * 0.5, r * 0.22), Color(0.45, 0.75, 0.95))
		draw_rect(Rect2(c.x + r * 0.05, c.y + r * 0.25, r * 0.5, r * 0.22), Color(0.45, 0.75, 0.95))
		# Mouth
		draw_rect(Rect2(c.x - r * 0.18, c.y + r * 0.72, r * 0.36, r * 0.07), Color(0.45, 0.25, 0.22))
