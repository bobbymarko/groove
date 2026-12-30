class_name GlassMenu
extends Control
## A dropdown menu as a pane of glass (Design.md, Glass), hung off the control
## that opened it, over everything on the screen. Its rows are items on that
## pane: no box until the pointer is on one; a check marks the picked choice.
## One-shot: build it, popup_below(), and it frees itself when it closes.
##   var m := GlassMenu.new()
##   m.add_radio_check_item("Under 30 min", 1, true)
##   m.id_pressed.connect(func(id: int) -> void: ...)
##   m.popup_below(button)

signal id_pressed(id: int)

const FONT_SIZE := 13                   ## as the menus' other text (HudStyle scales it)
const ROW_PAD := Vector2i(12, 7)

var columns := 1                        ## more than 1 lays a long list out in columns (no separators then)
var _items: Array[Dictionary] = []      ## {text, id, radio, checked} or {sep: true}
var _panel: GlassPanel
var _closing := false


func add_item(text: String, id: int) -> void:
	_items.append({"text": text, "id": id, "radio": false, "checked": false})


func add_radio_check_item(text: String, id: int, checked := false) -> void:
	_items.append({"text": text, "id": id, "radio": true, "checked": checked})


func add_separator() -> void:
	_items.append({"sep": true})


## Open just below `anchor` (left edges flush, or right edges with align_right).
func popup_below(anchor: Control, align_right := false) -> void:
	var host := _screen_of(anchor)
	host.add_child(self)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP          # a click anywhere else closes it
	var copy := BackBufferCopy.new()                  # frost what is really under it (cards, sheets)
	copy.copy_mode = BackBufferCopy.COPY_MODE_VIEWPORT
	add_child(copy)
	_panel = GlassPanel.new(Color(0.02, 0.06, 0.13, 0.55), 16.0, 6)
	_panel.surface = true
	_panel.set_padding(6, 6)
	add_child(_panel)
	var list: Container = VBoxContainer.new()
	list.add_theme_constant_override("separation", 0)
	if columns > 1:
		list = GridContainer.new()
		(list as GridContainer).columns = columns
		list.add_theme_constant_override("h_separation", 2)
		list.add_theme_constant_override("v_separation", 0)
	_panel.add_child(list)
	var any_radio := _items.any(func(it: Dictionary) -> bool: return bool(it.get("radio", false)))
	for it in _items:
		if it.get("sep", false):
			var m := MarginContainer.new()
			m.add_theme_constant_override("margin_top", 4)
			m.add_theme_constant_override("margin_bottom", 4)
			m.add_theme_constant_override("margin_left", 10)
			m.add_theme_constant_override("margin_right", 10)
			var line := ColorRect.new()
			line.color = HudStyle.GLASS_LINE
			line.custom_minimum_size.y = 1
			line.mouse_filter = Control.MOUSE_FILTER_IGNORE
			m.add_child(line)
			list.add_child(m)
		else:
			_row(list, it, any_radio)
	# Place it once its size is known: below the anchor, kept on screen.
	var r := anchor.get_global_rect()
	r.position -= global_position
	_panel.reset_size()
	var sz := _panel.get_combined_minimum_size()
	var at := Vector2(r.end.x - sz.x if align_right else r.position.x, r.end.y + 6.0)
	at.x = clampf(at.x, 8.0, maxf(size.x - sz.x - 8.0, 8.0))
	if at.y + sz.y > size.y - 8.0:
		at.y = r.position.y - sz.y - 6.0          # no room below: open upward
	_panel.position = at
	_panel.size = sz
	_panel.pivot_offset = Vector2(sz.x * (1.0 if align_right else 0.0), 0.0)
	_panel.modulate.a = 0.0
	_panel.scale = Vector2(0.96, 0.96)
	var tw := create_tween().set_parallel(true).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tw.tween_property(_panel, "modulate:a", 1.0, 0.14)
	tw.tween_property(_panel, "scale", Vector2.ONE, 0.16)


func close() -> void:
	if _closing:
		return
	_closing = true
	var tw := create_tween().set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_CUBIC)
	tw.tween_property(_panel, "modulate:a", 0.0, 0.1)
	tw.tween_callback(queue_free)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		accept_event()
		if event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE]:   # a click closes it; the wheel rolling off its edge does not
			close()


func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		close()


func _row(list: Control, it: Dictionary, check_slot: bool) -> void:
	var row := PanelContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_STOP
	row.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var idle := _row_box(Color(0, 0, 0, 0))
	var lit := _row_box(HudStyle.GLASS_ITEM_HOVER)
	row.add_theme_stylebox_override("panel", idle)
	list.add_child(row)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(h)
	if check_slot:
		var mark := _Check.new()
		mark.on = bool(it.checked)
		mark.custom_minimum_size = Vector2(16, 16)
		mark.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
		h.add_child(mark)
	var l := HudStyle.label(h, str(it.text), FONT_SIZE, 500, HudStyle.CYAN if bool(it.checked) else HudStyle.TEXT)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.custom_minimum_size.x = 150
	row.mouse_entered.connect(func() -> void: row.add_theme_stylebox_override("panel", lit))
	row.mouse_exited.connect(func() -> void: row.add_theme_stylebox_override("panel", idle))
	var id := int(it.id)
	row.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			row.accept_event()
			id_pressed.emit(id)
			close())


func _row_box(fill: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = fill
	sb.set_corner_radius_all(10)
	sb.corner_detail = 8
	sb.anti_aliasing = true
	sb.content_margin_left = ROW_PAD.x
	sb.content_margin_right = ROW_PAD.x + 6
	sb.content_margin_top = ROW_PAD.y
	sb.content_margin_bottom = ROW_PAD.y
	return sb


## The screen the anchor is on: its topmost Control (menus draw over all of it).
static func _screen_of(anchor: Control) -> Control:
	var c: Control = anchor
	while c.get_parent() is Control:
		c = c.get_parent() as Control
	return c


## The check beside the picked choice.
class _Check:
	extends Control
	var on := false

	func _draw() -> void:
		if not on:
			return
		var s := size
		draw_polyline(PackedVector2Array([Vector2(s.x * 0.18, s.y * 0.52), Vector2(s.x * 0.42, s.y * 0.76), Vector2(s.x * 0.84, s.y * 0.26)]),
			HudStyle.CYAN, 2.0, true)
