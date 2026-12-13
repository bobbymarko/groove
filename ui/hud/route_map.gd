class_name RouteMap
extends Control
## The land round the rider from above, north up, in the ride's top-right
## corner (R51): the road still to come faint, the road ridden bright, and a
## dot where the rider is, with the map moving under it. On a made course
## (R50) its lakes, rivers and summits show too. A soft dark disc behind it
## keeps it readable over the scenery, and everything fades out at its edge.

const FAR := Color(1, 1, 1, 0.42)
const DONE := HudStyle.TEXT
const EDGE := Color(HudStyle.SCRIM, 0.6)
const WATER := Color(0.42, 0.68, 0.92, 0.55)
const ROAD_W := 2.5
const SPAN := 1800.0             ## metres from the centre to the edge of the map
const FADE := 0.72               ## things fade out from this share of the radius
const RIVER_SHOWN := 2000.0      ## metres of a river either side of its bridge
const PAD := 6.0
const THIN := 8.0                ## keep a road point every this many metres

var at := 0.0                    ## metres along the route
var _xz := PackedVector2Array()  ## the road in the route's metre frame, thinned
var _d := PackedFloat64Array()   ## distance along the route at each of those points
var _lakes: Array[PackedVector2Array] = []
var _rivers: Array[PackedVector2Array] = []
var _peaks := PackedVector2Array()
var _disc: GradientTexture2D


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.6, 1.0])
	g.colors = PackedColorArray([Color(HudStyle.SCRIM, 0.5), Color(HudStyle.SCRIM, 0.38), Color(HudStyle.SCRIM, 0.0)])
	_disc = GradientTexture2D.new()
	_disc.gradient = g
	_disc.fill = GradientTexture2D.FILL_RADIAL
	_disc.fill_from = Vector2(0.5, 0.5)
	_disc.fill_to = Vector2(1.0, 0.5)
	_disc.width = 128
	_disc.height = 128
	resized.connect(queue_redraw)


func set_route(r: Route) -> void:
	_xz.clear()
	_d.clear()
	_lakes.clear()
	_rivers.clear()
	_peaks.clear()
	var geo := r.frame if r.frame != null else Geo.for_route(r)
	for i in r.lats.size():
		var p := geo.to_local(Vector2(r.lats[i], r.lons[i]))
		if _xz.is_empty() or p.distance_to(_xz[_xz.size() - 1]) >= THIN or i == r.lats.size() - 1:
			_xz.append(p)
			_d.append(r.dist[i] if i < r.dist.size() else 0.0)
	if r.land is CourseLand:
		var land := r.land as CourseLand
		for l in land.lakes:
			var ring := PackedVector2Array()
			for k in 48:
				var a := TAU * k / 48.0
				ring.append((l.c as Vector2) + Vector2.from_angle(a) * CourseLand.lake_r(l, a))
			_lakes.append(ring)
		for rv in land.rivers:
			var line := PackedVector2Array()
			var o: Vector2 = rv.p
			var dir: Vector2 = rv.d
			for k in 81:
				var t := lerpf(-RIVER_SHOWN, RIVER_SHOWN, k / 80.0)
				line.append(o + dir * t + dir.orthogonal() * CourseLand.river_wander(rv, t))
			_rivers.append(line)
		for m in land.mountains:
			_peaks.append(m.c)
	queue_redraw()


func set_at(d: float) -> void:
	if absf(d - at) < 2.0:
		return
	at = d
	queue_redraw()


## Where distance d is in the route's metre frame.
func point_at(d: float) -> Vector2:
	if _xz.is_empty():
		return Vector2.ZERO
	var j := _d.bsearch(d) - 1
	if j < 0:
		return _xz[0]
	if j >= _xz.size() - 1:
		return _xz[_xz.size() - 1]
	var span := _d[j + 1] - _d[j]
	return _xz[j].lerp(_xz[j + 1], (d - _d[j]) / span if span > 0.0 else 0.0)


func _draw() -> void:
	if _xz.size() < 2:
		return
	var c := size * 0.5
	var radius := minf(size.x, size.y) * 0.5 - PAD
	var k := radius / SPAN
	var me := point_at(at)
	draw_texture_rect(_disc, Rect2(c - Vector2(radius, radius) / 0.9, Vector2(radius, radius) * 2.0 / 0.9), false)
	var to_px := func(p: Vector2) -> Vector2: return c + (p - me) * k
	var fade := func(q: Vector2) -> float: return 1.0 - smoothstep(FADE * radius, radius, q.distance_to(c))
	for ring in _lakes:
		var poly := PackedVector2Array()
		var cols := PackedColorArray()
		for p in ring:
			var q: Vector2 = to_px.call(p)
			poly.append(q)
			cols.append(Color(WATER, WATER.a * fade.call(q)))
		draw_polygon(poly, cols)
	for line in _rivers:
		_faded_line(line, to_px, fade, WATER, 2.0)
	# The road: a dark edge under it, faint ahead, bright where ridden.
	var j := _d.bsearch(at)
	var done := _xz.slice(0, j)
	done.append(me)
	var ahead := PackedVector2Array([me])
	ahead.append_array(_xz.slice(j))
	_faded_line(ahead, to_px, fade, EDGE, ROAD_W + 3.0)
	_faded_line(done, to_px, fade, EDGE, ROAD_W + 3.0)
	_faded_line(ahead, to_px, fade, FAR, ROAD_W)
	_faded_line(done, to_px, fade, DONE, ROAD_W)
	for p in _peaks:
		var q: Vector2 = to_px.call(p)
		var a: float = fade.call(q)
		if a <= 0.0:
			continue
		draw_colored_polygon(PackedVector2Array([q + Vector2(0, -7), q + Vector2(7, 5), q + Vector2(-7, 5)]), Color(EDGE, EDGE.a * a))
		draw_colored_polygon(PackedVector2Array([q + Vector2(0, -4.5), q + Vector2(4.5, 3.2), q + Vector2(-4.5, 3.2)]), Color(DONE, a))
	draw_circle(c, 10.0, Color(1, 1, 1, 0.18), true, -1.0, true)
	draw_circle(c, 6.0, HudStyle.ORANGE, true, -1.0, true)
	draw_circle(c, 6.0, HudStyle.TEXT, false, 1.5, true)


## A line in metres drawn in runs that stay on the map, fading at its edge.
func _faded_line(line: PackedVector2Array, to_px: Callable, fade: Callable, color: Color, width: float) -> void:
	var pts := PackedVector2Array()
	var cols := PackedColorArray()
	for p in line:
		var q: Vector2 = to_px.call(p)
		var a: float = fade.call(q)
		if a <= 0.0:
			if pts.size() >= 2:
				pts.append(q)
				cols.append(Color(color, 0.0))
				draw_polyline_colors(pts, cols, width, true)
			pts.clear()
			cols.clear()
			pts.append(q)       # the run's first point sits just off the edge, invisible
			cols.append(Color(color, 0.0))
			continue
		pts.append(q)
		cols.append(Color(color, color.a * a))
	if pts.size() >= 2:
		draw_polyline_colors(pts, cols, width, true)
