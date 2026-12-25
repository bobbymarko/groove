class_name HomeCard
extends Control
## A card on Home (Design.md, Home): a big figure and its unit, a white name, and
## a picture: the workout's groove along the foot, or a scenery filling the
## card. No outline; the ground darkens a little under the pointer.

signal pressed

const HEIGHT := 200.0
const FOOT := 88.0                 ## how tall the groove along the foot is

var _hover := false
var _ground := StyleBoxFlat.new()
var _clip: Control
var _head: VBoxContainer
var _corner: HBoxContainer


func _init(height := HEIGHT) -> void:
	custom_minimum_size.y = height
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mouse_filter = Control.MOUSE_FILTER_PASS       # the wheel still scrolls the page
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_ground.set_corner_radius_all(HomeUI.RADIUS)
	_ground.corner_detail = 8
	_ground.bg_color = HomeUI.CARD
	_clip = Control.new()
	_clip.clip_contents = true
	_clip.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_clip)
	_head = VBoxContainer.new()
	_head.add_theme_constant_override("separation", -2)
	_head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_head.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	_head.offset_left = 20.0
	_head.offset_right = -20.0
	_head.offset_top = 10.0
	add_child(_head)
	_corner = HBoxContainer.new()
	_corner.add_theme_constant_override("separation", 10)
	_corner.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_corner.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_corner.offset_right = -16.0
	_corner.offset_top = 16.0
	_corner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_corner)
	mouse_entered.connect(_set_hover.bind(true))
	mouse_exited.connect(_set_hover.bind(false))


func _set_hover(on: bool) -> void:
	_hover = on
	_ground.bg_color = HomeUI.CARD_HOVER if on else HomeUI.CARD
	queue_redraw()


func _draw() -> void:
	draw_style_box(_ground, Rect2(Vector2.ZERO, size))


func _gui_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
		accept_event()
		pressed.emit()


func figure(value: String, unit: String) -> void:
	HomeUI.figure(_head, value, unit, 40)


func title(words: String, size := 20) -> Label:
	var l := HomeUI.text(_head, words, size, 600)
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	return l


## Small dim words under the title.
func note(words: String) -> Label:
	var l := HomeUI.text(_head, words, 17, 520, HudStyle.TEXT_DIM)
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	return l


## Small dim words in the top right corner.
func corner(words: String) -> void:
	HomeUI.text(_corner, words, 17, 520, HudStyle.TEXT_DIM).size_flags_vertical = Control.SIZE_SHRINK_CENTER


## The groove, a ride's trace or a route's profile along the foot.
func foot(picture: Control) -> void:
	picture.custom_minimum_size = Vector2.ZERO
	picture.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	picture.offset_top = -FOOT
	picture.offset_bottom = 0.0
	picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_clip.add_child(picture)
	_round.call_deferred()


## A scenery filling the card, darker at the top where the words are.
func scenery(tex: Texture2D) -> void:
	for c in _clip.get_children():
		if c is TextureRect:
			_clip.remove_child(c)
			c.queue_free()
	if tex == null:
		return
	var t := TextureRect.new()
	t.texture = tex
	t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	t.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_clip.add_child(t)
	_clip.move_child(t, 0)
	var shade := HomeUI.gradient(Vector2(0, 0), Vector2(0, 1), [[0.0, 0.8], [0.7, 0.15], [1.0, 0.35]])
	_clip.add_child(shade)
	_clip.move_child(shade, 1)
	_round.call_deferred()


## Pictures stop at the card's round corners. (A clip mask can't be used: the
## page is already masked by its EdgeFade, and Godot doesn't nest those.)
func _round() -> void:
	for c in _clip.get_children():
		if c.material == null:
			var m := ShaderMaterial.new()
			m.shader = preload("res://ui/home/round_corners.gdshader")
			m.set_shader_parameter("radius", float(HomeUI.RADIUS))
			(c as CanvasItem).material = m
		_fit(c as Control)
	if not resized.is_connected(_refit):
		resized.connect(_refit)


func _refit() -> void:
	for c in _clip.get_children():
		_fit(c as Control)


func _fit(c: Control) -> void:
	if c.material is ShaderMaterial:
		(c.material as ShaderMaterial).set_shader_parameter("card", size)
		(c.material as ShaderMaterial).set_shader_parameter("at", c.position)


## The "…" menu in the corner; `fill` puts the items in a fresh menu.
func menu(fill: Callable) -> void:
	var b := HudStyle.icon_button(_corner, "more", func() -> void: pass, 18)
	b.pressed.connect(func() -> void:
		var m := GlassMenu.new()
		fill.call(m)
		m.popup_below(b, true))


static func workout(parent: Control, w: Workout) -> HomeCard:
	var c := HomeCard.new()
	parent.add_child(c)
	c.figure("%d" % int(round(w.total_duration() / 60.0)), "min")
	c.title(w.name)
	c.foot(groove(w))
	return c


static func groove(w: Workout) -> WorkoutGraph:
	var g := WorkoutGraph.new()
	g.show_background = false
	g.show_marker = false
	g.line_width = 3.0
	g.set_workout(w)
	return g
