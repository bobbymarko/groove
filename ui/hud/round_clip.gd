class_name RoundClip
extends Control
## Clips what is in it to a box with rounded top corners: a picture running
## full bleed across the top of a card or pane, inside the pane's own corners.

var radius := 24.0


func _init() -> void:
	clip_children = CanvasItem.CLIP_CHILDREN_ONLY
	mouse_filter = Control.MOUSE_FILTER_IGNORE


## The corner of a HudStyle.panel (glass: 24; pixel: its stepped corner).
static func card_radius() -> float:
	return 24.0 if HudStyle.glass else float(HudStyle.RADIUS)


func _draw() -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color.WHITE
	sb.corner_radius_top_left = int(radius)
	sb.corner_radius_top_right = int(radius)
	sb.corner_detail = 8 if HudStyle.glass else 1
	sb.anti_aliasing = HudStyle.glass
	draw_style_box(sb, Rect2(Vector2.ZERO, size))
