class_name SideSheet
extends Control
## A panel that slides in from the right over the current screen, with a scrim
## behind it that dismisses on click. Subclasses or callers put content in it
## with show_content().

signal closed

var width := 520.0
var _panel: PanelContainer
var _holder: Control         # plain Control: children cannot widen the sheet, overflow is clipped
var _scrim: ColorRect
var _tween: Tween
var _closing := false        # sliding out: still visible (is_open), but on its way


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_scrim = ColorRect.new()
	_scrim.color = Color(HudStyle.SCRIM, 0.45)
	_scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_scrim.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:   # (the wheel is a button too)
			close())
	add_child(_scrim)
	# Glass frosts the screen as it was drawn before it: copy it here, so the
	# sheet frosts the cards under it, not only the world behind them.
	var copy := BackBufferCopy.new()
	copy.copy_mode = BackBufferCopy.COPY_MODE_VIEWPORT
	add_child(copy)
	_panel = HudStyle.panel(self, Color(0.004, 0.09, 0.2, 0.98), 0, 22, false)
	if _panel is GlassPanel:
		var g := _panel as GlassPanel
		g.surface = true              # a sheet is a pane of its own; what is on it is items
		g.set_radius(0.0)             # flush with the screen on three sides: square, and
		g.set_edges(true, false, false, false)   # an edge only on the side it opens onto
	var sb := _panel.get_theme_stylebox("panel")
	if sb is StyleBoxFlat:          # glass panels (the ride HUD) draw their own rim
		sb.border_width_left = 1
		sb.border_color = HudStyle.BORDER
	_panel.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	_panel.custom_minimum_size.x = width
	_panel.offset_top = 0.0
	_panel.offset_bottom = 0.0
	_holder = Control.new()
	_holder.clip_contents = true
	_holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_panel.add_child(_holder)
	visible = false


func is_open() -> bool:
	return visible


## Sliding out after close(): is_open() still says yes for that fifth of a
## second, and what is in the sheet goes when it ends.
func is_closing() -> bool:
	return visible and _closing


## Replace the sheet's content and slide it in.
func show_content(content: Control) -> void:
	_mount(content)
	visible = true
	_closing = false
	_scrim.modulate.a = 0.0
	_panel.offset_left = 0.0
	_panel.offset_right = width
	if _tween:
		_tween.kill()
	_tween = create_tween().set_parallel(true).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	_tween.tween_property(_panel, "offset_left", -width, 0.25)
	_tween.tween_property(_panel, "offset_right", 0.0, 0.25)
	_tween.tween_property(_scrim, "modulate:a", 1.0, 0.25)


func close() -> void:
	if not visible or _closing:      # (again while it slides out: each click used to start the slide over)
		return
	_closing = true
	if _tween:
		_tween.kill()
	_tween = create_tween().set_parallel(true).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_CUBIC)
	_tween.tween_property(_panel, "offset_left", 0.0, 0.2)
	_tween.tween_property(_panel, "offset_right", width, 0.2)
	_tween.tween_property(_scrim, "modulate:a", 0.0, 0.2)
	_tween.chain().tween_callback(func() -> void: visible = false; _closing = false; closed.emit())


func _unhandled_key_input(event: InputEvent) -> void:
	if visible and event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		close()


## Let the content go (after `closed`): what is in a shut sheet is built again
## the next time it opens, and can be as big as Settings' preview world.
func clear() -> void:
	if visible:
		return
	for c in _holder.get_children():
		c.queue_free()


## Swap the content without the slide-in (navigating within the sheet).
func replace_content(content: Control) -> void:
	_mount(content)
	visible = true


func _mount(content: Control) -> void:
	for c in _holder.get_children():
		c.queue_free()
	_holder.add_child(content)
	content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


## Standard header row: optional back arrow, title and a close button.
func header(parent: Control, title: String, on_back := Callable(), link := "", on_link := Callable()) -> void:
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	parent.add_child(head)
	if on_back.is_valid():
		HudStyle.icon_button(head, "chevron-left", on_back, 22).size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var t := HudStyle.label(head, title, 24, 900)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL if link == "" else Control.SIZE_SHRINK_BEGIN
	t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if link == "" else TextServer.AUTOWRAP_OFF
	if link != "":
		var l := HudStyle.link(head, link, on_link)
		l.size_flags_vertical = Control.SIZE_SHRINK_END
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	HudStyle.icon_button(head, "close", close, 20).size_flags_vertical = Control.SIZE_SHRINK_CENTER


## The time of day the ride is set at (the same choice as in Settings), for
## the sheets that start rides: saved as soon as it is picked. No caption:
## the buttons say what they are (Design.md, Copy).
func time_of_day_row(parent: Control) -> void:
	var times := Daylight.MODES.keys()
	HudStyle.segmented(parent, Daylight.MODE_NAMES, maxi(times.find(App.time_of_day), 0),
		func(i: int) -> void:
			App.time_of_day = times[i]
			App.save_settings())
