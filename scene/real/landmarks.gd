class_name Landmarks
extends Node3D
## The buildings a showcase route passes (its info.json's "landmarks"): real
## footprints, walls and gabled roofs from a few numbers each, standing on the
## route's ground and moved off the trail where the two would meet.
## {at: [lat, lon] of its middle, size: [long, wide], turn: degrees of the long
## side north of east, eave, ridge: metres, look: "lodge" or "hut", dormers: n a side}

const CLEAR := 2.6        ## metres of open ground between a wall and the trail's middle

var _mat := ShaderMaterial.new()


func build(list: Array, geo: Geo, land: MapTerrain) -> void:
	name = "Landmarks"
	_mat.shader = load("res://scene/real/landmark.gdshader")
	for l: Dictionary in list:
		var p := geo.to_local(Vector2(l.at[0], l.at[1]))
		var half := Vector2(l.size[0], l.size[1]) * 0.5
		var turn := deg_to_rad(float(l.turn))
		p = _off_trail(p, half, turn, land.rt)
		var low := INF
		var high := -INF
		for c: Vector2 in [Vector2.ZERO, half, -half, Vector2(half.x, -half.y), Vector2(-half.x, half.y)]:
			var q := p + c.rotated(-turn)
			var h := land.dem.height(q.x, q.y)
			low = minf(low, h)
			high = maxf(high, h)
		var mi := MeshInstance3D.new()
		mi.mesh = _mesh(half, float(l.eave), float(l.ridge), str(l.look) == "lodge", int(l.get("dormers", 0)), high - low + 2.0)
		mi.material_override = _mat
		mi.position = Vector3(p.x, lerpf(low, high, 0.6), p.y)
		mi.rotation.y = turn
		add_child(mi)


## Pushed straight away from the trail until every wall clears it.
static func _off_trail(p: Vector2, half: Vector2, turn: float, rt: RouteTrail) -> Vector2:
	for step in 40:
		var push := Vector2.ZERO
		var worst := CLEAR
		for i in range(-6, 7):
			for j in range(-4, 5):
				var q := p + Vector2(half.x * i / 6.0, half.y * j / 4.0).rotated(-turn)
				var n := rt.nearest(q.x, q.y, 6.0)
				if n.z > 0.0 and absf(n.y) < worst:
					worst = absf(n.y)
					var t := rt.position_at(n.x)
					push = p - Vector2(t.x, t.z)
		if push == Vector2.ZERO:
			break
		p += push.normalized() * 0.7
	return p


## Long side along x. UV: metres along and up each face; COLOR r 0 wall, 0.5 roof,
## 1 stone; g the lodge's look; b windows may stand here.
static func _mesh(half: Vector2, eave: float, ridge: float, lodge: bool, dormers: int, foot: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var g := 1.0 if lodge else 0.0
	_house(st, Vector3.ZERO, half, eave, ridge, foot, g, 1.0, 0.9 if lodge else 0.35)
	for side: float in [-1.0, 1.0]:
		for i in dormers:
			# A small gabled window house on the roof's slope, its ridge running into it.
			var x := lerpf(-half.x, half.x, (i + 0.5) / dormers)
			var y := lerpf(eave, ridge, 0.26)
			var z := side * half.y * 0.74
			var deep := half.y * 0.3
			_house(st, Vector3(x, y, z - side * deep), Vector2(deep, 1.25), 1.7, 3.0, 0.4, g, 0.6, 0.35, true)
	if lodge:
		for x: float in [-half.x * 0.45, half.x * 0.5]:
			_box(st, Vector3(x, ridge * 0.6, half.y * 0.18), Vector3(1.1, ridge * 0.4 + 1.8, 0.8), Color(1.0, g, 0.0))
	st.generate_tangents()
	return st.commit()


static func _house(st: SurfaceTool, o: Vector3, half: Vector2, eave: float, ridge: float, foot: float, g: float, windows: float, over: float, across := false) -> void:
	# (across: its ridge runs along z instead)
	var at := func(x: float, y: float, z: float) -> Vector3:
		return o + (Vector3(z, y, x) if across else Vector3(x, y, z))
	var wall := Color(0.0 if g > 0.5 else 1.0, g, windows)
	for s: float in [-1.0, 1.0]:
		_quad(st, [at.call(-half.x, -foot, s * half.y), at.call(half.x, -foot, s * half.y), at.call(half.x, eave, s * half.y), at.call(-half.x, eave, s * half.y)],
				[Vector2(-half.x, -foot), Vector2(half.x, -foot), Vector2(half.x, eave), Vector2(-half.x, eave)], wall, at.call(0, 0, s) - o)
		_quad(st, [at.call(s * half.x, -foot, -half.y), at.call(s * half.x, -foot, half.y), at.call(s * half.x, eave, half.y), at.call(s * half.x, eave, -half.y)],
				[Vector2(-half.y, -foot), Vector2(half.y, -foot), Vector2(half.y, eave), Vector2(-half.y, eave)], wall, at.call(s, 0, 0) - o)
		_tri(st, [at.call(s * half.x, eave, -half.y), at.call(s * half.x, eave, half.y), at.call(s * half.x, ridge, 0.0)],
				[Vector2(-half.y, eave), Vector2(half.y, eave), Vector2(0.0, ridge)], wall, at.call(s, 0, 0) - o)
		# The roof, out past the walls, with its underside and edge.
		var fall := (ridge - eave) / half.y
		var ze := half.y + over
		var ye := eave - fall * over
		var xe := half.x + over
		var run := Vector2(ze, ridge - ye).length()
		var up: Vector3 = (at.call(0.0, half.y, s * (ridge - eave)) - o).normalized()
		for lift: float in [0.28, 0.0]:
			var n := up if lift > 0.0 else -up
			_quad(st, [at.call(-xe, ye + lift, s * ze), at.call(xe, ye + lift, s * ze), at.call(xe, ridge + lift, 0.0), at.call(-xe, ridge + lift, 0.0)],
					[Vector2(-xe, 0.0), Vector2(xe, 0.0), Vector2(xe, run), Vector2(-xe, run)], Color(0.5, g, 0.0), n)
		_quad(st, [at.call(-xe, ye, s * ze), at.call(xe, ye, s * ze), at.call(xe, ye + 0.28, s * ze), at.call(-xe, ye + 0.28, s * ze)],
				[Vector2(-xe, 0.0), Vector2(xe, 0.0), Vector2(xe, 0.28), Vector2(-xe, 0.28)], Color(0.5, g, 0.0), at.call(0, 0, s) - o)
		for e: float in [-1.0, 1.0]:
			_quad(st, [at.call(e * xe, ye, s * ze), at.call(e * xe, ridge, 0.0), at.call(e * xe, ridge + 0.28, 0.0), at.call(e * xe, ye + 0.28, s * ze)],
					[Vector2(0.0, 0.0), Vector2(run, 0.0), Vector2(run, 0.28), Vector2(0.0, 0.28)], Color(0.5, g, 0.0), at.call(e, 0, 0) - o)


static func _box(st: SurfaceTool, c: Vector3, h: Vector3, col: Color) -> void:
	for a in 3:
		for s: float in [-1.0, 1.0]:
			var n := Vector3.ZERO
			n[a] = s
			var u := Vector3.ZERO
			u[(a + 1) % 3 if a != 0 else 2] = 1.0
			var v := n.cross(u).abs()
			if a != 1 and u.y > 0.5:
				var t := u; u = v; v = t
			var q := c + n * h
			var du := u * h
			var dv := v * h
			_quad(st, [q - du - dv, q + du - dv, q + du + dv, q - du + dv],
					[Vector2(-du.length(), -dv.length()), Vector2(du.length(), -dv.length()), Vector2(du.length(), dv.length()), Vector2(-du.length(), dv.length())], col, n)


static func _quad(st: SurfaceTool, p: Array, uv: Array, col: Color, n: Vector3) -> void:
	_tri(st, [p[0], p[1], p[2]], [uv[0], uv[1], uv[2]], col, n)
	_tri(st, [p[0], p[2], p[3]], [uv[0], uv[2], uv[3]], col, n)


static func _tri(st: SurfaceTool, p: Array, uv: Array, col: Color, n: Vector3) -> void:
	n = n.normalized()
	var flip: bool = ((p[1] - p[0]) as Vector3).cross(p[2] - p[0]).dot(n) > 0.0       # (Godot's front is clockwise)
	for i: int in ([0, 2, 1] if flip else [0, 1, 2]):
		st.set_color(col)
		st.set_normal(n)
		st.set_uv(uv[i])
		st.add_vertex(p[i])
