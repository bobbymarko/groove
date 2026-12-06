class_name GlassPanel
extends PanelContainer
## A HudStyle panel in glass mode. Glass is one pane deep (Design.md, Glass):
## a panel is a sheet of glass over the world (glass.gdshader frosts and bends
## what is behind it) unless it sits on another glass panel, where it is an
## item on that surface instead: a quiet flat fill, no frost, no rim. A
## `surface` (a sheet, a menu, a modal) is always glass, even over other glass.

const SHADER := preload("res://ui/hud/glass.gdshader")

var surface := false           ## always glass, even on another pane (sheets, menus, modals)
var selected := false: set = set_selected   ## an item the user has picked (cyan)
var hovered := false: set = set_hovered
var _mat := ShaderMaterial.new()
var _radius := 22.0
var _pad := 16
var _pad_y := -1
var _nested := false


func _init(tint := Color(0.06, 0.09, 0.15, 0.38), radius := 22.0, pad := 16) -> void:
	_radius = radius
	_pad = pad
	_mat.shader = SHADER
	_mat.set_shader_parameter("tint", tint)
	_mat.set_shader_parameter("radius", radius)
	_mat.set_shader_parameter("rim_strength", HudStyle.GLASS_RIM)
	material = _mat
	_restyle()
	resized.connect(_fit)


func _notification(what: int) -> void:
	if what == NOTIFICATION_ENTER_TREE:
		var nested := not surface and on_pane(self)
		if nested != _nested:
			_nested = nested
			material = null if nested else _mat
			_restyle()


## Whether a node sits on a pane of glass (any GlassPanel above it).
static func on_pane(n: Node) -> bool:
	var p := n.get_parent()
	while p != null:
		if p is GlassPanel:
			return true
		p = p.get_parent()
	return false


func is_item() -> bool:
	return _nested


func set_tint(c: Color) -> void:
	_mat.set_shader_parameter("tint", c)


func set_selected(on: bool) -> void:
	selected = on
	_restyle()


func set_hovered(on: bool) -> void:
	hovered = on
	_restyle()


## Glass: an empty box (the shader draws it). Item: a flat fill, cyan when picked.
func _restyle() -> void:
	var sb: StyleBox
	if _nested:
		var f := StyleBoxFlat.new()
		f.bg_color = HudStyle.GLASS_ITEM_PICKED if selected else (HudStyle.GLASS_ITEM_HOVER if hovered else HudStyle.GLASS_ITEM)
		f.set_corner_radius_all(int(minf(_radius, 16.0)))
		f.corner_detail = 8
		f.anti_aliasing = true
		if selected:
			f.set_border_width_all(1)
			f.border_color = HudStyle.GLASS_ITEM_PICKED_LINE
		sb = f
	else:
		sb = StyleBoxEmpty.new()
		_mat.set_shader_parameter("tint_boost", 0.06 if hovered else 0.0)
		_mat.set_shader_parameter("picked", 1.0 if selected else 0.0)
	sb.content_margin_left = _pad
	sb.content_margin_right = _pad
	sb.content_margin_top = _pad * 0.75 if _pad_y < 0 else _pad_y
	sb.content_margin_bottom = sb.content_margin_top
	add_theme_stylebox_override("panel", sb)


## Square corners (a pane flush with the screen's edges).
func set_radius(r: float) -> void:
	_radius = r
	_mat.set_shader_parameter("radius", r)
	_restyle()


## Which sides catch the light at the rim (left, top, right, bottom): a sheet
## against the screen's edges has an edge only where it opens onto the screen.
func set_edges(left: bool, top: bool, right: bool, bottom: bool) -> void:
	_mat.set_shader_parameter("edges", Vector4(float(left), float(top), float(right), float(bottom)))


## Margins as the caller asks (a tighter or roomier box), kept through restyles.
func set_padding(x: int, y: int) -> void:
	_pad = x
	_pad_y = y
	_restyle()


func _fit() -> void:
	_mat.set_shader_parameter("rect_size", size)
	queue_redraw()


func _draw() -> void:
	if material == _mat:
		draw_rect(Rect2(Vector2.ZERO, size), Color.WHITE)
