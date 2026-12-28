class_name Landmarks
extends Node3D
## The buildings a showcase route passes (its info.json's "landmarks"), standing
## on the route's ground and moved off the trail where the two would meet.
## {at: [lat, lon], turn: degrees of the long side north of east, look: "inn",
## "house", "hall" or "hut", parts: [...], chimneys: [[u, v, top]]}. A part is one gabled
## block: u: [from, to] along, v: [from, to] to the left of that (metres), eave, ridge,
## across: its ridge runs along v, dormers: n a side, porch: 1 or -1 (the side whose
## eave stands on leaning logs over an open front), glazed: glass gable ends.

const CLEAR := 2.6        ## metres of open ground between a wall and the trail's middle
const LOOKS: Array[String] = ["hut", "inn", "house", "hall"]
enum {WALL, ROOF, STONE, TRIM, GLASS, LOG, LAMP, DOOR}

var _mat := ShaderMaterial.new()


func build(list: Array, geo: Geo, land: MapTerrain) -> void:
	name = "Landmarks"
	_mat.shader = load("res://scene/real/landmark.gdshader")
	for l: Dictionary in list:
		var turn := deg_to_rad(float(l.turn))
		var spots := _spots(l.parts)
		var p := _off_trail(geo.to_local(Vector2(l.at[0], l.at[1])), spots, turn, land.rt)
		var low := INF
		var high := -INF
		for c in spots:
			var q := p + c.rotated(-turn)
			var h := land.dem.height(q.x, q.y)
			low = minf(low, h)
			high = maxf(high, h)
		var mi := MeshInstance3D.new()
		var up := lerpf(low, high, 0.75)
		if str(l.look) == "hut":
			up = minf(up, low + 0.9)              # dug into the slope
		for part: Dictionary in l.parts:
			if part.has("porch"):                 # its open front stands level with the ground there
				up = low
				for i in 9:
					var c := Vector2(lerpf(part.u[0], part.u[1], i / 8.0), -(part.v[1] if part.porch > 0 else part.v[0]))
					var q := p + c.rotated(-turn)
					up = maxf(up, land.dem.height(q.x, q.y) - 0.05)
		mi.mesh = _mesh(l, up - low + 1.0)
		mi.material_override = _mat
		mi.position = Vector3(p.x, up, p.y)
		mi.rotation.y = turn
		add_child(mi)


## Points all over its floor (x along, y = z across).
static func _spots(parts: Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for part: Dictionary in parts:
		for i in 13:
			for j in 7:
				out.append(Vector2(lerpf(part.u[0], part.u[1], i / 12.0), -lerpf(part.v[0], part.v[1], j / 6.0)))
	return out


## Pushed straight away from the trail until every wall clears it.
static func _off_trail(p: Vector2, spots: PackedVector2Array, turn: float, rt: RouteTrail) -> Vector2:
	for step in 40:
		var push := Vector2.ZERO
		var worst := CLEAR
		for c in spots:
			var q := p + c.rotated(-turn)
			var n := rt.nearest(q.x, q.y, 6.0)
			if n.z > 0.0 and absf(n.y) < worst:
				worst = absf(n.y)
				var t := rt.position_at(n.x)
				push = p - Vector2(t.x, t.z)
		if push == Vector2.ZERO:
			break
		p += push.normalized() * 0.7
	return p


static func _mesh(l: Dictionary, foot: float) -> ArrayMesh:
	var m := Maker.new()
	m.look = maxi(LOOKS.find(str(l.look)), 0)
	m.st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for part: Dictionary in l.parts:
		var mid := Vector3((part.u[0] + part.u[1]) * 0.5, 0.0, -(part.v[0] + part.v[1]) * 0.5)
		var half := Vector2(part.u[1] - part.u[0], part.v[1] - part.v[0]) * 0.5
		var turned := bool(part.get("across", false))
		m.xf = Transform3D(Basis(Vector3.UP, PI * 0.5) if turned else Basis(), mid)
		m.house(Vector2(half.y, half.x) if turned else half, float(part.eave), float(part.ridge), foot, part)
	m.xf = Transform3D()
	for c: Array in l.get("chimneys", []):
		m.chimney(Vector3(c[0], 0.0, -c[1]), float(c[2]))
	return m.st.commit()


## Builds in metres in its own frame xf. COLOR r: material / 8, g: look / 4, b: a number of the piece's own.
class Maker:
	var st := SurfaceTool.new()
	var xf := Transform3D()
	var look := 0
	var _n := 0

	func house(half: Vector2, eave: float, ridge: float, foot: float, o: Dictionary) -> void:
		var hut := look == 0
		var over := 0.3 if hut else 1.0
		var fall := (ridge - eave) / half.y
		var porch := -float(o.get("porch", 0))            # (v runs against z)
		var glazed := bool(o.get("glazed", false))
		_walls(half, eave, ridge, foot, porch, fall)
		# A stone foot, standing a little proud.
		if not hut:
			var top := 0.18 if porch != 0.0 else 0.95
			box(Vector3(0, (top - foot) * 0.5, 0), Vector3(half.x + 0.12, (top + foot) * 0.5, half.y + 0.12), STONE)
		_roof(half, eave, ridge, over, fall)
		if glazed:
			for s: float in [-1.0, 1.0]:
				_glass_gable(half, eave, ridge, s)
		_windows(half, eave, ridge, porch, fall, glazed)
		if not hut:
			for sx: float in [-1.0, 1.0]:
				for sz: float in [-1.0, 1.0]:
					if sz != porch:
						box(Vector3(sx * half.x, (eave + 0.9) * 0.5, sz * half.y), Vector3(0.13, (eave - 0.9) * 0.5, 0.13), TRIM)
		if look == 2:
			# Timbers over the plaster: a band at every floor, braces in the gables.
			var y := 3.6
			while y < ridge - 2.0:
				var w := half.y if y <= eave else half.y * (ridge - y) / (ridge - eave)
				for s: float in [-1.0, 1.0]:
					box(Vector3(s * half.x, y, 0), Vector3(0.07, 0.11, w), TRIM)
					if y < eave:
						box(Vector3(0, y, s * half.y), Vector3(half.x, 0.11, 0.07), TRIM)
				y += 2.9
		if porch != 0.0:
			_porch(half, eave, fall, porch)
		if look == 3 and not o.has("entry"):
			# Its long roof comes down on great leaning timbers.
			var k := maxi(int(half.x * 2.0 / 5.0), 1)      # (a hall under 5 m still gets its two end timbers)
			for i in k + 1:
				var x := lerpf(-half.x + 0.8, half.x - 0.8, float(i) / k)
				for s: float in [-1.0, 1.0]:
					stick(Vector3(x, -0.4, s * (half.y + 1.7)), Vector3(x, eave + 0.1, s * (half.y - 0.1)), 0.19, LOG)
					box(Vector3(x, 0.0, s * (half.y + 1.65)), Vector3(0.45, 0.6, 0.45), STONE)
		var n := int(o.get("dormers", 0))
		var home := xf
		for s: float in [-1.0, 1.0]:
			for i in n:
				var x := lerpf(-half.x, half.x, (i + 0.5) / n)
				var face := half.y * 0.7
				var y := eave + fall * (half.y - face)
				var deep := 2.7 / maxf(fall, 0.05)       # (a flat roof has no fall to divide by)
				xf = home * Transform3D(Basis(Vector3(0, 0, s), Vector3.UP, Vector3(-s, 0, 0)), Vector3(x, y, s * (face - deep * 0.5)))
				_dormer(deep * 0.5)
		xf = home
		if hut:
			_hut_bits(half, eave, ridge)

	func _walls(half: Vector2, eave: float, ridge: float, foot: float, porch: float, fall: float) -> void:
		for s: float in [-1.0, 1.0]:
			var z := half.y
			var top := eave
			if s == porch:
				z -= 3.4
				top += fall * 3.4
			quad([Vector3(-half.x, -foot, s * z), Vector3(half.x, -foot, s * z), Vector3(half.x, top, s * z), Vector3(-half.x, top, s * z)],
					[Vector2(-half.x, -foot), Vector2(half.x, -foot), Vector2(half.x, top), Vector2(-half.x, top)], WALL, Vector3(0, 0, s))
			# The gable end, stopping short where the porch is open.
			var a := -half.y
			var b := half.y
			var ya := eave
			var yb := eave
			if porch < 0.0:
				a += 3.4
				ya += fall * 3.4
			elif porch > 0.0:
				b -= 3.4
				yb += fall * 3.4
			var x := s * half.x
			var out := Vector3(s, 0, 0)
			quad([Vector3(x, -foot, a), Vector3(x, -foot, 0), Vector3(x, ridge, 0), Vector3(x, ya, a)], [Vector2(a, -foot), Vector2(0, -foot), Vector2(0, ridge), Vector2(a, ya)], WALL, out)
			quad([Vector3(x, -foot, 0), Vector3(x, -foot, b), Vector3(x, yb, b), Vector3(x, ridge, 0)], [Vector2(0, -foot), Vector2(b, -foot), Vector2(b, yb), Vector2(0, ridge)], WALL, out)

	func _roof(half: Vector2, eave: float, ridge: float, over: float, fall: float) -> void:
		var thick := 0.16 if look == 0 else 0.3
		var ze := half.y + over
		var ye := eave - fall * over
		var xe := half.x + over * 0.9
		var run := Vector2(ze, ridge - ye).length()
		for s: float in [-1.0, 1.0]:
			var up := Vector3(0, half.y, s * (ridge - eave)).normalized()
			for lift: float in [thick, 0.0]:
				quad([Vector3(-xe, ye + lift, s * ze), Vector3(xe, ye + lift, s * ze), Vector3(xe, ridge + lift, 0), Vector3(-xe, ridge + lift, 0)],
						[Vector2(-xe, 0), Vector2(xe, 0), Vector2(xe, run), Vector2(-xe, run)], ROOF if lift > 0.0 else TRIM, up if lift > 0.0 else -up)
			quad([Vector3(-xe, ye, s * ze), Vector3(xe, ye, s * ze), Vector3(xe, ye + thick, s * ze), Vector3(-xe, ye + thick, s * ze)],
					[Vector2(-xe, 0), Vector2(xe, 0), Vector2(xe, thick), Vector2(-xe, thick)], TRIM, Vector3(0, 0, s))
			for e: float in [-1.0, 1.0]:
				# Barge boards along the gable's edge.
				var d := 0.1 if look == 0 else 0.34
				for face: float in [1.0, -1.0]:
					var x := e * (xe + 0.03 * face)
					quad([Vector3(x, ye - d + thick, s * ze), Vector3(x, ridge - d + thick, 0), Vector3(x, ridge + thick + 0.02, 0), Vector3(x, ye + thick + 0.02, s * ze)],
							[Vector2(0, 0), Vector2(run, 0), Vector2(run, d), Vector2(0, d)], TRIM, Vector3(e * face, 0, 0))
			if look != 0 and half.x > 4.0:
				# Rafter tails under the eave.
				var k := int(half.x * 2.0 / 1.3)
				for i in k + 1:
					var x := lerpf(-half.x, half.x, float(i) / k)
					stick(Vector3(x, ye - 0.12, s * (ze - 0.12)), Vector3(x, ye - 0.12 + fall * (over + 0.1), s * (half.y - 0.2)), 0.075, TRIM)
		if look != 0:
			box(Vector3(0, ridge + thick, 0), Vector3(xe, 0.09, 0.2), ROOF)

	func _windows(half: Vector2, eave: float, ridge: float, porch: float, fall: float, glazed: bool) -> void:
		if look == 0:
			window(Vector3(half.x * 0.35, eave * 0.62, half.y), Vector3(0, 0, 1), 0.7, 0.6)
			window(Vector3(-half.x * 0.4, eave * 0.62, -half.y), Vector3(0, 0, -1), 0.6, 0.5)
			return
		var gap := 2.7 if look != 3 else 3.4
		for s: float in [-1.0, 1.0]:
			var z := half.y - (3.4 if s == porch else 0.0)
			var top := eave + (fall * 3.4 if s == porch else 0.0)
			var n := maxi(int((half.x * 2.0 - 1.4) / gap), 1)
			var y := 1.15 if s != porch else 0.75
			while y + 1.6 < top and (s != porch or y < 2.0):
				var tall := 1.9 if s == porch else 1.45
				for i in n:
					var x := (i - (n - 1) * 0.5) * gap
					if s == porch and i == n / 2:
						door(Vector3(x, 1.35, s * z), Vector3(0, 0, s), 2.2, 2.4)
					else:
						window(Vector3(x, y + tall * 0.5, s * z), Vector3(0, 0, s), 1.5 if s == porch else 1.05, tall)
				y += 2.9
			if glazed:
				continue
			y = 1.15
			while y + 1.5 < ridge - 1.0:
				var t := y + 1.6
				var w := (half.y if t <= eave else half.y * (ridge - t) / (ridge - eave)) - 0.5
				var k := int(w * 2.0 / 2.5)
				for i in k:
					var at := (i - (k - 1) * 0.5) * 2.5
					if porch * at > half.y - 4.4:
						continue
					window(Vector3(s * half.x, y + 0.72, at), Vector3(s, 0, 0), 1.05, 1.45)
				if k == 0 and w > 0.2:
					window(Vector3(s * half.x, y + 0.6, 0), Vector3(s, 0, 0), 0.8, 1.1)
				y += 2.9

	func _porch(half: Vector2, eave: float, fall: float, s: float) -> void:
		var k := maxi(int(half.x * 2.0 / 3.6), 1)       # (a short porch is one bay)
		var span := half.x * 2.0 / k
		for i in k + 1:
			var x := -half.x + 0.3 + i * (span - 0.6 / k)
			# Whole cedar logs, leaning in to carry the roof.
			stick(Vector3(x, -0.1, s * (half.y + 0.75)), Vector3(x, eave + fall * 1.7, s * (half.y - 1.8)), 0.24, LOG)
			box(Vector3(x, 0.1, s * (half.y + 0.72)), Vector3(0.42, 0.32, 0.42), STONE)
			if i < k and i % 2 == 1:
				box(Vector3(x + span * 0.5, 0.62, s * (half.y - 1.0)), Vector3(1.0, 0.05, 0.24), LOG)      # benches
				box(Vector3(x + span * 0.5, 0.38, s * (half.y - 1.0)), Vector3(0.7, 0.22, 0.12), LOG)
		stick(Vector3(-half.x, eave + 0.1, s * (half.y - 0.1)), Vector3(half.x, eave + 0.1, s * (half.y - 0.1)), 0.2, LOG)

	func _dormer(half: float) -> void:
		var w := 1.15
		var eave := 1.75
		var ridge := 2.95
		for s: float in [-1.0, 1.0]:
			quad([Vector3(-half, -0.6, s * w), Vector3(half, -0.6, s * w), Vector3(half, eave, s * w), Vector3(-half, eave, s * w)],
					[Vector2(-half, -0.6), Vector2(half, -0.6), Vector2(half, eave), Vector2(-half, eave)], WALL, Vector3(0, 0, s))
		quad([Vector3(half, -0.6, -w), Vector3(half, -0.6, w), Vector3(half, eave, w), Vector3(half, eave, -w)],
				[Vector2(-w, -0.6), Vector2(w, -0.6), Vector2(w, eave), Vector2(-w, eave)], WALL, Vector3.RIGHT)
		tri([Vector3(half, eave, -w), Vector3(half, eave, w), Vector3(half, ridge, 0)], [Vector2(-w, eave), Vector2(w, eave), Vector2(0, ridge)], WALL, Vector3.RIGHT)
		var keep := look
		look = 0                                      # (its roof is thin, without rafter tails)
		var home := xf
		_roof(Vector2(half, w), eave, ridge, 0.35, (ridge - eave) / w)
		xf = home
		look = keep
		window(Vector3(half, 0.95, 0), Vector3.RIGHT, 1.35, 1.25)

	func _glass_gable(half: Vector2, eave: float, ridge: float, s: float) -> void:
		var x := s * (half.x + 0.06)
		var w := half.y - 1.3
		var low := 1.3
		var e := eave + 0.2
		var t := e + (ridge - eave) * (w / half.y) - 0.4
		var out := Vector3(s, 0, 0)
		quad([Vector3(x, low, -w), Vector3(x, low, 0), Vector3(x, t, 0), Vector3(x, e, -w)], [Vector2(-w, 0), Vector2(0, 0), Vector2(0, t - low), Vector2(-w, e - low)], GLASS, out)
		quad([Vector3(x, low, 0), Vector3(x, low, w), Vector3(x, e, w), Vector3(x, t, 0)], [Vector2(0, 0), Vector2(w, 0), Vector2(w, e - low), Vector2(0, t - low)], GLASS, out)
		for i in range(-3, 4):
			var z := w * i / 3.0
			var top := lerpf(t, e, absf(z) / maxf(w, 0.05))
			box(Vector3(x, (low + top) * 0.5, z), Vector3(0.14, (top - low) * 0.5, 0.13), LOG)
		var y := low
		while y < t - 1.5:
			var ww := w if y <= e else w * (t - y) / (t - e)
			box(Vector3(x, y, 0), Vector3(0.12, 0.11, ww), LOG)
			y += 3.0
		for d: float in [-1.0, 1.0]:
			stick(Vector3(x, e, d * w), Vector3(x, t, 0), 0.16, LOG)

	func _hut_bits(half: Vector2, eave: float, ridge: float) -> void:
		door(Vector3(-half.x * 0.35, 0.95, half.y), Vector3(0, 0, 1), 0.85, 1.85)
		# Rocks hold the roof down; a stove pipe.
		var k := int(half.x * 2.0 / 0.8)
		for i in k:
			for s: float in [-1.0, 1.0]:
				var r := _rand()
				var z := half.y * lerpf(0.45, 0.95, _rand())
				box(Vector3(lerpf(-half.x, half.x, (i + 0.2 + 0.6 * r) / k), ridge - (ridge - eave) * z / half.y + 0.24, s * z), Vector3(0.13 + 0.12 * r, 0.09 + 0.05 * r, 0.12 + 0.08 * _rand()), STONE)
		if half.x > 3.0:
			stick(Vector3(half.x * 0.6, eave, 0), Vector3(half.x * 0.6, ridge + 1.0, 0), 0.08, DOOR)
			stick(Vector3(half.x * 0.6, ridge + 0.95, 0), Vector3(half.x * 0.6, ridge + 1.1, 0), 0.14, DOOR)

	func chimney(at: Vector3, top: float) -> void:
		box(at + Vector3(0, top * 0.5 - 0.5, 0), Vector3(1.15, top * 0.5, 0.8), STONE)
		box(at + Vector3(0, top - 0.4, 0), Vector3(1.3, 0.12, 0.95), STONE)
		for x: float in [-0.5, 0.5]:
			box(at + Vector3(x, top - 0.1, 0), Vector3(0.24, 0.22, 0.24), DOOR)

	## Glass in a frame standing proud of the wall, with a sill. at: its middle; out: away from the wall.
	func window(at: Vector3, out: Vector3, w: float, h: float) -> void:
		_pane(at, out, w, h, GLASS)
		var side := Vector3.UP.cross(out)
		_board(at + Vector3.UP * (h * 0.5 + 0.08), side * (w * 0.5 + 0.18), Vector3.UP * 0.09, out * 0.09)
		_board(at - Vector3.UP * (h * 0.5 + 0.06), side * (w * 0.5 + 0.22), Vector3.UP * 0.06, out * 0.16)
		for s: float in [-1.0, 1.0]:
			_board(at + side * s * (w * 0.5 + 0.07), side * 0.08, Vector3.UP * h * 0.5, out * 0.08)

	func door(at: Vector3, out: Vector3, w: float, h: float) -> void:
		_pane(at, out, w, h, DOOR)
		var side := Vector3.UP.cross(out)
		_board(at + Vector3.UP * (h * 0.5 + 0.08), side * (w * 0.5 + 0.2), Vector3.UP * 0.1, out * 0.1)
		for s: float in [-1.0, 1.0]:
			_board(at + side * s * (w * 0.5 + 0.07), side * 0.08, Vector3.UP * h * 0.5, out * 0.09)
			if look != 0:
				_board(at + side * s * (w * 0.5 + 0.5) + Vector3.UP * h * 0.32, side * 0.09, Vector3.UP * 0.16, out * 0.2, LAMP)

	func _pane(at: Vector3, out: Vector3, w: float, h: float, mat: int) -> void:
		var side := Vector3.UP.cross(out) * w * 0.5
		var up := Vector3.UP * h * 0.5
		var c := at + out * 0.03
		quad([c - side - up, c + side - up, c + side + up, c - side + up], [Vector2(0, 0), Vector2(w, 0), Vector2(w, h), Vector2(0, h)], mat, out)

	func _board(c: Vector3, a: Vector3, b: Vector3, d: Vector3, mat := TRIM) -> void:
		box(c, (a.abs() + b.abs() + d.abs()), mat)

	## A round timber from a to b.
	func stick(a: Vector3, b: Vector3, r: float, mat: int) -> void:
		var ax := (b - a).normalized()
		var u := ax.cross(Vector3.RIGHT if absf(ax.x) < 0.8 else Vector3.UP).normalized()
		var w := ax.cross(u)
		var sides := 7 if r > 0.1 else 4
		var long := a.distance_to(b)
		var col := _col(mat)
		for i in sides:
			var na := u * cos(TAU * i / sides) + w * sin(TAU * i / sides)
			var nb := u * cos(TAU * (i + 1) / sides) + w * sin(TAU * (i + 1) / sides)
			var pts := [a + na * r, a + nb * r, b + nb * r, b + na * r]
			var ns := [na, nb, nb, na]
			var uv := [Vector2(0, r * i), Vector2(0, r * (i + 1)), Vector2(long, r * (i + 1)), Vector2(long, r * i)]
			for t: Array in [[0, 1, 2], [0, 2, 3]]:
				_face([pts[t[0]], pts[t[1]], pts[t[2]]], [uv[t[0]], uv[t[1]], uv[t[2]]], [ns[t[0]], ns[t[1]], ns[t[2]]], col, na + nb)
		for e: Array in [[a, -ax], [b, ax]]:
			for i in range(1, sides - 1):
				var f := func(k: int) -> Vector3: return e[0] + (u * cos(TAU * k / sides) + w * sin(TAU * k / sides)) * r
				_face([f.call(0), f.call(i), f.call(i + 1)], [Vector2.ZERO, Vector2(r, 0), Vector2(r, r)], [e[1], e[1], e[1]], col, e[1])

	func box(c: Vector3, h: Vector3, mat: int) -> void:
		for a in 3:
			for s: float in [-1.0, 1.0]:
				var n := Vector3.ZERO
				n[a] = s
				var u := Vector3.ZERO
				var v := Vector3.ZERO
				u[2 if a == 0 else 0] = 1.0
				v[2 if a == 1 else 1] = 1.0
				var q := c + n * h
				var du := u * h
				var dv := v * h
				var o := Vector2(c.dot(u), c.dot(v))
				var su := du.length()
				var sv := dv.length()
				quad([q - du - dv, q + du - dv, q + du + dv, q - du + dv],
						[o + Vector2(-su, -sv), o + Vector2(su, -sv), o + Vector2(su, sv), o + Vector2(-su, sv)], mat, n)

	func quad(p: Array, uv: Array, mat: int, n: Vector3) -> void:
		n = n.normalized()
		var col := _col(mat)
		_face([p[0], p[1], p[2]], [uv[0], uv[1], uv[2]], [n, n, n], col, n)
		_face([p[0], p[2], p[3]], [uv[0], uv[2], uv[3]], [n, n, n], col, n)

	func tri(p: Array, uv: Array, mat: int, n: Vector3) -> void:
		_face(p, uv, [n, n, n], _col(mat), n)

	func _rand() -> float:
		_n += 1
		return fposmod(sin(_n * 12.9898) * 43758.5453, 1.0)

	func _col(mat: int) -> Color:
		return Color(mat / 8.0, look / 4.0, _rand())

	func _face(p: Array, uv: Array, ns: Array, col: Color, n: Vector3) -> void:
		var flip: bool = ((p[1] - p[0]) as Vector3).cross(p[2] - p[0]).dot(n) > 0.0       # (Godot's front is clockwise)
		for i: int in ([0, 2, 1] if flip else [0, 1, 2]):
			st.set_color(col)
			st.set_normal(xf.basis * (ns[i] as Vector3))
			st.set_uv(uv[i])
			st.add_vertex(xf * (p[i] as Vector3))
