class_name WorkoutGraph
extends Control
## The groove: the workout drawn as one continuous path whose height is the
## target power and whose colour is the zone (WorkoutColors). While riding, a
## glowing marker travels along it, the part behind it brightens, the rider's
## own power runs as a thin ice line and heart rate as a thin red one.

var workout: Workout
var elapsed := 0.0
var bias := 100
var show_marker := true        ## false for cards and sheets (no ride in progress)
var line_width := 0.0          ## px; 0 follows the height
var show_background := true    ## the ride HUD draws it over its own gradient instead

var _hr_times: PackedFloat32Array = []
var _hr_values: PackedFloat32Array = []
var _pw_times: PackedFloat32Array = []
var _pw_values: PackedFloat32Array = []   # fraction of FTP
const HR_MIN := 60.0
const HR_MAX := 190.0
var _drawn_at := NAN           ## the elapsed time the picture on screen was drawn for


func set_workout(w: Workout) -> void:
	workout = w
	_hr_times.clear(); _hr_values.clear(); _pw_times.clear(); _pw_values.clear()
	queue_redraw()


## Called every frame of a ride. The picture is drawn again only when it would
## differ: the marker has moved half a pixel (it crawls: under a pixel a second
## in an hour's workout), the bias changed, or the marker crossed into another
## block (the block behind it brightens, and the marker may jump to a new height).
func set_progress(t: float, b: int) -> void:
	var same := b == bias and workout != null and not is_nan(_drawn_at)
	if same:
		var total := maxf(workout.total_duration(), 1.0)
		same = absf(t - _drawn_at) / total * size.x < 0.5 \
			and (t > 0.0) == (_drawn_at > 0.0) \
			and workout.segment_index_at(clampf(t, 0.0, total)) == workout.segment_index_at(clampf(_drawn_at, 0.0, total))
	elapsed = t
	bias = b
	if not same:
		queue_redraw()


## 0 is no reading (the strap is off, or dropped out): nothing is plotted, and
## the line stops there instead of running straight across to the next beat.
func add_heart_rate(t: float, bpm: int) -> void:
	if bpm > 0:
		_hr_times.append(t)
		_hr_values.append(float(bpm))
		queue_redraw()
	elif _hr_values.size() > 0 and not is_nan(_hr_values[-1]):
		_hr_times.append(t)           # one mark for the whole gap; it draws nothing, so no redraw
		_hr_values.append(NAN)


## Actual power as a fraction of FTP, once a second.
func add_power(t: float, fraction: float) -> void:
	_pw_times.append(t)
	_pw_values.append(fraction)
	queue_redraw()


func _draw() -> void:
	_drawn_at = elapsed
	var r := Rect2(Vector2.ZERO, size)
	# Glass mode draws it smooth: soft-edged lines with rounded joins, a fill
	# that fades toward the floor, and a rounded backing instead of a hard box.
	var smooth := HudStyle.glass
	var inset := 0.0
	var pad := 4.0
	if show_background:
		if smooth:
			var sb := StyleBoxFlat.new()
			sb.bg_color = Color(HudStyle.INK, 0.32)
			sb.set_corner_radius_all(12)
			sb.corner_detail = 8
			sb.anti_aliasing = true
			draw_style_box(sb, r)
			inset = 10.0
			pad = 10.0
		else:
			draw_rect(r, Color(HudStyle.INK, 0.45))
	if workout == null or workout.total_duration() <= 0.0:
		return
	var total := workout.total_duration()
	var peak := maxf(workout.peak_fraction(), 1.0) * 1.12
	var h := r.size.y - pad * 2.0
	var w := r.size.x - inset * 2.0
	var y_of := func(frac: float) -> float: return pad + h - clampf(frac / peak, 0.0, 1.0) * h
	var x_of := func(t: float) -> float: return inset + t / total * w
	var line_w := line_width if line_width > 0.0 else clampf(r.size.y * 0.06, 2.0, 6.0)
	if smooth and not show_marker:
		line_w = clampf(r.size.y * 0.028, 2.0, 3.5)   # cards and sheets: a finer line
	# FTP guide.
	var ftp_y: float = y_of.call(1.0)
	draw_dashed_line(Vector2(inset, ftp_y), Vector2(inset + w, ftp_y), Color(HudStyle.ICE, 0.18), 1.0, 6.0, true, smooth)
	# Soft fill under the groove, then the path itself, segment by segment.
	var riding := show_marker and elapsed > 0.0
	var prev_end := Vector2(-1, -1)
	var floor_y := pad + h
	var strokes: Array = []       # [from, to, colour], drawn after every fill so no fill covers a line
	for i in workout.segments.size():
		var s := workout.segments[i]
		var t0 := workout.segment_start(i)
		var t1 := workout.segment_end(i)
		var lo := s.power_low if s.has_target() else 0.3
		var hi := s.power_high if s.has_target() else 0.3
		var a := Vector2(x_of.call(t0), y_of.call(lo))
		var b := Vector2(x_of.call(t1), y_of.call(hi))
		var col := WorkoutColors.for_segment(s)
		var done := riding and t1 <= elapsed
		var ahead := riding and t0 > elapsed
		var alpha := 1.0 if not riding else (0.55 if ahead else 1.0)
		var quad := PackedVector2Array([Vector2(a.x, floor_y), a, b, Vector2(b.x, floor_y)])
		if smooth:
			var top := Color(col, 0.34 * alpha)
			var low := Color(col, 0.03 * alpha)
			if b.x - a.x > 0.01:
				draw_polygon(quad, PackedColorArray([low, top, top, low]))
		else:
			draw_colored_polygon(quad, Color(col, 0.16 * alpha))
		# Dimmed toward the dark, not see-through: where two see-through pieces of the
		# line meet they overlap, and every corner showed as a brighter spot.
		var stroke := HudStyle.SCRIM.lerp(col, alpha)
		stroke.a = 1.0
		if done:
			stroke = col.lightened(0.15)
		# Vertical riser from the previous block to this one, in this block's colour.
		if prev_end.x >= 0.0 and absf(prev_end.y - a.y) > 0.5:
			strokes.append([Vector2(a.x, prev_end.y), a, stroke])
		strokes.append([a, b, stroke])
		prev_end = b
	for st in strokes:
		draw_line(st[0], st[1], st[2], line_w, smooth)
		if smooth:                # round the ends, so corners join cleanly
			draw_circle(st[0], line_w * 0.5, st[2], true, -1.0, true)
			draw_circle(st[1], line_w * 0.5, st[2], true, -1.0, true)
	# Rider's power, then heart rate, as thin lines.
	if _pw_times.size() > 1:
		var pts := PackedVector2Array()
		for i in _pw_times.size():
			pts.append(Vector2(x_of.call(_pw_times[i]), y_of.call(_pw_values[i])))
		draw_polyline(pts, Color(WorkoutColors.POWER, 0.85), 1.5, true)
	if _hr_times.size() > 1:
		var pts := PackedVector2Array()
		for i in _hr_times.size():
			if is_nan(_hr_values[i]):     # a gap: what came before it is one line, what comes after another
				if pts.size() > 1:
					draw_polyline(pts, Color(WorkoutColors.HR, 0.9), 1.5, true)
				pts = PackedVector2Array()
				continue
			pts.append(Vector2(x_of.call(_hr_times[i]), pad + h - clampf((_hr_values[i] - HR_MIN) / (HR_MAX - HR_MIN), 0.0, 1.0) * h))
		if pts.size() > 1:
			draw_polyline(pts, Color(WorkoutColors.HR, 0.9), 1.5, true)
	# The marker: a white glow sitting on the groove at the current target.
	if riding:
		var t := clampf(elapsed, 0.0, total)
		var frac := workout.target_fraction_at(t) * bias / 100.0
		var m := Vector2(x_of.call(t), y_of.call(frac))
		draw_line(Vector2(m.x, pad), Vector2(m.x, pad + h), Color(HudStyle.ICE, 0.25), 1.0)
		var rad := line_w * 1.1
		draw_circle(m, rad * 3.2, Color(WorkoutColors.GLOW, 0.10))
		draw_circle(m, rad * 2.1, Color(WorkoutColors.GLOW, 0.22))
		draw_circle(m, rad * 1.35, Color(WorkoutColors.GLOW, 0.55))
		draw_circle(m, rad * 0.8, WorkoutColors.GLOW)
