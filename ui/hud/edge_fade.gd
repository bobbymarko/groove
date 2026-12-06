class_name EdgeFade
extends Control
## Fades whatever is inside it out toward the bottom edge, so a scrolling list
## melts away instead of ending on a hard line. The control draws a mask
## (opaque, then clear over the last `fade` pixels) and its children are
## clipped to that mask's alpha.

var fade := 120.0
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


func _fit() -> void:
	var start := clampf(1.0 - fade / maxf(size.y, 1.0), 0.0, 0.99)
	_mask.gradient.offsets = PackedFloat32Array([0.0, start, 1.0])
	_mask.gradient.colors = PackedColorArray([Color.WHITE, Color.WHITE, Color(1, 1, 1, 0)])
	queue_redraw()


func _draw() -> void:
	draw_texture_rect(_mask, Rect2(Vector2.ZERO, size), false)
