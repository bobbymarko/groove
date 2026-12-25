class_name EdgeFade
extends Control
## Fades whatever is inside it out toward the bottom edge (and `top` px of the
## top one), so a scrolling list
## melts away instead of ending on a hard line. The control draws a mask
## (opaque, then clear over the last `fade` pixels) and its children are
## clipped to that mask's alpha.

var fade := 120.0
var top := 0.0: set = set_top
var _mask := GradientTexture2D.new()


func _init() -> void:
	clip_children = CanvasItem.CLIP_CHILDREN_ONLY
	mouse_filter = Control.MOUSE_FILTER_PASS
	_mask.width = 4
	_mask.height = 256
	_mask.fill_from = Vector2(0, 0)
	_mask.fill_to = Vector2(0, 1)
	_mask.gradient = Gradient.new()
	resized.connect(_fit)


func set_top(px: float) -> void:
	if not is_equal_approx(px, top):
		top = px
		_fit()


func _fit() -> void:
	var start := clampf(1.0 - fade / maxf(size.y, 1.0), 0.0, 0.99)
	var clear := Color(1, 1, 1, 0)
	if top > 0.0:
		_mask.gradient.offsets = PackedFloat32Array([0.0, minf(top / maxf(size.y, 1.0), start * 0.9), start, 1.0])
		_mask.gradient.colors = PackedColorArray([clear, Color.WHITE, Color.WHITE, clear])
	else:
		_mask.gradient.offsets = PackedFloat32Array([0.0, start, 1.0])
		_mask.gradient.colors = PackedColorArray([Color.WHITE, Color.WHITE, clear])
	queue_redraw()


func _draw() -> void:
	draw_texture_rect(_mask, Rect2(Vector2.ZERO, size), false)
