class_name GrooveHud
extends Control
## The ride HUD in Groove's own style (Design.md, Ride HUD): no panels, the
## numbers that matter over a gradient falling from the top of the screen.
## Left, the block (its name, the time left in it, what comes next, the time
## ridden and the time left); centre, your power over a gauge against the target;
## right, cadence, heart rate and speed. The workout graph and the coach's subtitle
## stay low (RideScreen draws those). Four type styles only: hero, stat,
## caption, body. Text is drawn, not laid out by containers, so every line
## sits exactly where its cap top or baseline belongs: the top row hangs from
## one line (the tops of its capitals and figures), 0:38 and the cadence share
## a baseline, and the left column keeps an even rhythm.

const SCRIM := HudStyle.SCRIM
const MARGIN := 58.0
const TOP := 36.0                  ## cap top of the top row
const CAP := 0.70                  ## DM Sans: capitals and figures stand 0.70 of the size (measured)
const HERO := {"size": 157, "weight": 820}
const STAT := {"size": 59, "weight": 720}
const CAPTION := {"size": 17, "weight": 650}
const BODY := {"size": 21, "weight": 520}
const GAP := 19.0                  ## between lines in the left column: baseline to the next cap top
const PAIR_GAP := 17.0             ## between the two body lines, which read as a pair
const UNIT_GAP := 8.0
const GAUGE_W := 357.0
const GAUGE_H := 6.0
const GAUGE_RANGE := 0.4           ## the gauge spans target ± 40 %
const GAUGE_BAND := 0.05           ## the green band: within 5 % of target
const GRADIENT_H := 345.0
const DASH_W := 0.42               ## the dash for "no reading yet", as parts of the text size
const DASH_H := 0.045

## What the ride screen tells it. Empty strings hide a line.
var block := ""
var block_color := HudStyle.TEXT
var countdown := ""
var countdown_unit := ""                  ## a free ride's "km", small and dim beside the distance
var next_parts: Array[String] = []        ## e.g. ["Next", "2:00", "124 W"]
var remain_parts: Array[String] = []      ## e.g. ["12:04", "ridden", "20:38", "left"]
var power := -1                           ## < 0: no reading yet
var target := 0                           ## W; 0: no target (no gauge)
var target_rpm := 0
var bias := 100
var cadence := -1
var cadence_color := HudStyle.TEXT
var heart := -1
var speed := ""                           ## as shown, with its unit ("km/h")
var speed_unit := ""

static var _fonts: Dictionary = {}
var _gradient: GradientTexture2D
var _dot := 0.5                           ## the gauge dot, eased toward where the power is
var _dot_layer: Control                   ## the dot alone: it moves most frames, the words about once a second
var _drawn: Array = []                    ## the fields as they were when the picture on screen was drawn
var _pill_box := StyleBoxFlat.new()       ## the one box every pill is drawn with


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.32, 0.64, 1.0])
	g.colors = PackedColorArray([Color(SCRIM, 0.9), Color(SCRIM, 0.7), Color(SCRIM, 0.32), Color(SCRIM, 0.0)])
	_gradient = GradientTexture2D.new()
	_gradient.gradient = g
	_gradient.fill_from = Vector2(0, 0)
	_gradient.fill_to = Vector2(0, 1)
	_gradient.width = 4
	_gradient.height = 128
	# The dot is drawn on a layer of its own, over the rest: easing it redraws
	# two circles, not the whole HUD (nothing else is drawn where it moves).
	_dot_layer = Control.new()
	_dot_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_dot_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dot_layer.draw.connect(_draw_dot)
	add_child(_dot_layer)


func _process(delta: float) -> void:
	var want := _gauge_frac()
	if absf(want - _dot) > 0.0005:
		_dot = lerpf(_dot, want, 1.0 - exp(-delta * 8.0))
		_dot_layer.queue_redraw()


## Ask for a redraw after changing any of the fields. The ride screen calls
## this every frame, and the words change about once a second: nothing is drawn
## again (some fifteen strings measured and laid out) while every field is as
## it was drawn.
func refresh() -> void:
	if _fields() != _drawn:
		queue_redraw()
		_dot_layer.queue_redraw()      # (the gauge comes and goes with the target)


## Everything _draw reads from the ride screen.
func _fields() -> Array:
	return [block, block_color, countdown, countdown_unit, next_parts, remain_parts,
		power, target, target_rpm, bias, cadence, cadence_color, heart, speed, speed_unit]


static func font(style: Dictionary) -> Font:
	var w := int(style.weight)
	if not _fonts.has(w):
		var fv := FontVariation.new()
		fv.base_font = load(HudStyle.FONT_SANS)
		var ts := TextServerManager.get_primary_interface()
		fv.variation_opentype = {ts.name_to_tag("wght"): w, ts.name_to_tag("opsz"): 14}
		_fonts[w] = fv
	return _fonts[w]


static func cap_height(style: Dictionary) -> float:
	return float(style.size) * CAP


static func text_width(text: String, style: Dictionary) -> float:
	return font(style).get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, int(style.size)).x


func _text(text: String, x: float, baseline: float, style: Dictionary, color: Color) -> float:
	draw_string(font(style), Vector2(x, baseline), text, HORIZONTAL_ALIGNMENT_LEFT, -1, int(style.size), color)
	return text_width(text, style)


## Words in a row set apart by space alone (Design.md, Copy: no separator dots).
func _row(parts: Array[String], x: float, baseline: float, style: Dictionary, colors: Array) -> void:
	var gap := float(style.size) * 0.67
	for i in parts.size():
		var c: Color = colors[mini(i, colors.size() - 1)]
		x += _text(parts[i], x, baseline, style, c) + gap


func _gauge_frac() -> float:
	if target <= 0 or power < 0:
		return 0.5
	return clampf(0.5 + (float(power) / target - 1.0) / (GAUGE_RANGE * 2.0), 0.0, 1.0)


func _draw() -> void:
	_drawn = _fields()
	_drawn[4] = next_parts.duplicate()     # copies: the ride screen may change its lists in place
	_drawn[5] = remain_parts.duplicate()
	draw_texture_rect(_gradient, Rect2(0, 0, size.x, GRADIENT_H), false)
	var dim := HudStyle.TEXT_DIM
	# --- left: the block ---
	var y := TOP
	if block != "":
		_text(block, MARGIN, y + cap_height(CAPTION), CAPTION, block_color)
		y += cap_height(CAPTION) + GAP
	var stat_top := y                      # the right column's first stat shares this line
	if countdown != "":
		var cw := _text(countdown, MARGIN, y + cap_height(STAT), STAT, HudStyle.TEXT)
		if countdown_unit != "":
			_text(countdown_unit, MARGIN + cw + UNIT_GAP, y + cap_height(STAT), BODY, dim)
		y += cap_height(STAT) + GAP
	if not next_parts.is_empty():
		_row(next_parts, MARGIN, y + cap_height(BODY), BODY, [dim])
		y += cap_height(BODY) + PAIR_GAP
	if not remain_parts.is_empty():
		_row(remain_parts, MARGIN, y + cap_height(BODY), BODY, [HudStyle.TEXT, dim, HudStyle.TEXT, dim])
	# --- centre: your power, the gauge, the target ---
	var cx := size.x * 0.5
	var hero_base := TOP + cap_height(HERO)
	var watts := str(power) if power >= 0 else ""
	var hw := number_width(watts, HERO)
	var uw := text_width("W", BODY)
	var x0 := cx - (hw + UNIT_GAP + uw) * 0.5
	_number(watts, x0, hero_base, HERO, HudStyle.TEXT)
	_text("W", x0 + hw + UNIT_GAP, hero_base - 1.0, BODY, dim)     # optical: the small W reads low against the digits
	var under := hero_base + 25.0
	if target > 0:
		var g := Rect2(cx - GAUGE_W * 0.5, under, GAUGE_W, GAUGE_H)
		_pill(g, Color(1, 1, 1, 0.14))
		var band_w := GAUGE_W * GAUGE_BAND / GAUGE_RANGE
		_pill(Rect2(cx - band_w * 0.5, under, band_w, GAUGE_H), Color(HudStyle.GREEN, 0.55))
		# (the dot: _draw_dot)
		var parts: Array[String] = ["Target %d W" % target]
		if target_rpm > 0:
			parts.append("%d rpm" % target_rpm)
		if bias != 100:
			parts.append("%d%%" % bias)
		var tw := 0.0
		for i in parts.size():
			tw += text_width(parts[i], CAPTION) + (float(CAPTION.size) * 1.3 if i > 0 else 0.0)
		var tx := cx - tw * 0.5
		for i in parts.size():
			tx += _text(parts[i], tx, under + GAUGE_H + 21.0 + cap_height(CAPTION), CAPTION, dim) + float(CAPTION.size) * 1.3
	# --- right: cadence, heart rate and speed, the first on the left column's stat line ---
	var right := size.x - MARGIN
	var base := stat_top + cap_height(STAT)
	_stat_right(str(cadence) if cadence >= 0 else "", "rpm", right, base, cadence_color)
	_stat_right(str(heart) if heart > 0 else "", "bpm", right, base + GAP + cap_height(STAT), Color("ff5c7a"))
	if speed_unit != "":
		_stat_right(speed, speed_unit, right, base + (GAP + cap_height(STAT)) * 2.0, HudStyle.TEXT)


## The gauge's dot, on its own layer over the gauge.
func _draw_dot() -> void:
	if target <= 0:
		return
	var under := TOP + cap_height(HERO) + 25.0
	var dot := Vector2((size.x - GAUGE_W) * 0.5 + GAUGE_W * _dot, under + GAUGE_H * 0.5)
	_dot_layer.draw_circle(dot, 13.0, Color(1, 1, 1, 0.12), true, -1.0, true)
	_dot_layer.draw_circle(dot, 8.5, HudStyle.TEXT, true, -1.0, true)


func _stat_right(value: String, unit: String, right: float, baseline: float, color: Color) -> void:
	var uw := text_width(unit, BODY)
	_text(unit, right - uw, baseline, BODY, HudStyle.TEXT_DIM)
	_number(value, right - uw - UNIT_GAP - number_width(value, STAT), baseline, STAT, color)


## A reading, or a slim dim dash while there is none ("" as the text). The font's
## own dash is as heavy as the digits: at the hero size it is a solid white block.
func _number(text: String, x: float, baseline: float, style: Dictionary, color: Color) -> void:
	if text != "":
		_text(text, x, baseline, style, color)
		return
	var h := maxf(roundf(float(style.size) * DASH_H), 3.0)
	_pill(Rect2(x, baseline - (cap_height(style) + h) * 0.5, number_width("", style), h), HudStyle.TEXT_DIM)


static func number_width(text: String, style: Dictionary) -> float:
	return text_width(text, style) if text != "" else roundf(float(style.size) * DASH_W)


func _pill(r: Rect2, color: Color) -> void:
	var sb := _pill_box               # drawn at once, so the one box serves every pill
	sb.bg_color = color
	sb.set_corner_radius_all(int(r.size.y * 0.5))
	sb.anti_aliasing = true
	draw_style_box(sb, r)
