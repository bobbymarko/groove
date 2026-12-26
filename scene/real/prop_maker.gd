class_name PropMaker
extends RefCounted
## Builds small man-made things (camp chairs, a van's wheels and fittings) from
## boxes, tubes and turned shapes, coloured per vertex, into one mesh.

var st := SurfaceTool.new()
var xf := Transform3D()       ## where the next piece goes
var color := Color.WHITE


func _init() -> void:
	st.begin(Mesh.PRIMITIVE_TRIANGLES)


func _tri(a: Vector3, b: Vector3, c: Vector3, na: Vector3, nb: Vector3, nc: Vector3) -> void:
	var order := [[a, na], [c, nc], [b, nb]]       # (clockwise is the front in Godot)
	if (b - a).cross(c - a).dot(na + nb + nc) < 0.0:
		order = [[a, na], [b, nb], [c, nc]]
	for v in order:
		st.set_color(color)
		st.set_normal((xf.basis * (v[1] as Vector3)).normalized())
		st.add_vertex(xf * (v[0] as Vector3))


func _quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3) -> void:
	_tri(a, b, c, n, n, n)
	_tri(a, c, d, n, n, n)


## A box round `at`, `half` its half size, its edges cut at `bevel` so they catch the light.
func box(at: Vector3, half: Vector3, bevel := 0.0) -> void:
	var inner := half - Vector3.ONE * bevel
	for axis in 3:
		var u := (axis + 1) % 3
		var v := (axis + 2) % 3
		for s: float in [-1.0, 1.0]:
			var n := Vector3.ZERO
			n[axis] = s
			var p: Array[Vector3] = []
			for c: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
				var q := Vector3.ZERO
				q[axis] = s * half[axis]
				q[u] = c.x * inner[u] * s
				q[v] = c.y * inner[v]
				p.append(at + q)
			_quad(p[0], p[1], p[2], p[3], n)
	if bevel <= 0.0:
		return
	for axis in 3:
		var u := (axis + 1) % 3
		var v := (axis + 2) % 3
		for su: float in [-1.0, 1.0]:
			for sv: float in [-1.0, 1.0]:
				var a := Vector3.ZERO
				var b := Vector3.ZERO
				a[u] = su * half[u]
				a[v] = sv * inner[v]
				b[u] = su * inner[u]
				b[v] = sv * half[v]
				var e := Vector3.ZERO
				e[axis] = inner[axis] * su * sv
				var n := Vector3.ZERO
				n[u] = su
				n[v] = sv
				_quad(at + a - e, at + b - e, at + b + e, at + a + e, n.normalized())
	for sx: float in [-1.0, 1.0]:
		for sy: float in [-1.0, 1.0]:
			for sz: float in [-1.0, 1.0]:
				var s := Vector3(sx, sy, sz)
				var a := at + Vector3(half.x, inner.y, inner.z) * s
				var b := at + Vector3(inner.x, half.y, inner.z) * s
				var c := at + Vector3(inner.x, inner.y, half.z) * s
				if sx * sy * sz > 0.0:
					_tri(a, b, c, s, s, s)
				else:
					_tri(a, c, b, s, s, s)


## A round bar through `pts`.
func tube(pts: PackedVector3Array, r: float, sides := 10) -> void:
	var rings: Array = []
	var ref := Vector3.UP
	for i in pts.size():
		var dir := (pts[mini(i + 1, pts.size() - 1)] - pts[maxi(i - 1, 0)]).normalized()
		if absf(dir.dot(ref)) > 0.95:
			ref = Vector3.RIGHT
		var a := dir.cross(ref).normalized()
		var b := dir.cross(a)
		ref = -b if absf(b.y) > 0.3 else ref
		var ring: Array[Vector3] = []
		for k in sides:
			var t := TAU * k / sides
			ring.append(a * cos(t) + b * sin(t))
		rings.append(ring)
	for i in pts.size() - 1:
		for k in sides:
			var k2 := (k + 1) % sides
			var n0: Vector3 = rings[i][k]
			var n1: Vector3 = rings[i][k2]
			var m0: Vector3 = rings[i + 1][k]
			var m1: Vector3 = rings[i + 1][k2]
			_tri(pts[i] + n0 * r, pts[i] + n1 * r, pts[i + 1] + m1 * r, n0, n1, m1)
			_tri(pts[i] + n0 * r, pts[i + 1] + m1 * r, pts[i + 1] + m0 * r, n0, m1, m0)
	for e in 2:
		var i := 0 if e == 0 else pts.size() - 1
		var n := ((pts[0] - pts[1]) if e == 0 else (pts[i] - pts[i - 1])).normalized()
		for k in sides:
			var p0: Vector3 = pts[i] + (rings[i][k] as Vector3) * r
			var p1: Vector3 = pts[i] + (rings[i][(k + 1) % sides] as Vector3) * r
			if e == 0:
				_tri(pts[i], p1, p0, n, n, n)
			else:
				_tri(pts[i], p0, p1, n, n, n)


func rod(a: Vector3, b: Vector3, r: float, sides := 10) -> void:
	tube(PackedVector3Array([a, b]), r, sides)


## A turned shape about the z axis: `prof` is (radius, z) from one side to the other.
func turned(at: Vector3, prof: PackedVector2Array, sides := 32) -> void:
	for i in prof.size() - 1:
		var d := prof[i + 1] - prof[i]
		if d.length() < 1e-6:
			continue
		var n2 := Vector2(d.y, -d.x).normalized()        # (out from the axis for a profile running toward +z)
		for k in sides:
			var a0 := TAU * k / sides
			var a1 := TAU * (k + 1) / sides
			var c0 := Vector3(cos(a0), sin(a0), 0.0)
			var c1 := Vector3(cos(a1), sin(a1), 0.0)
			var p := at + c0 * prof[i].x + Vector3(0, 0, prof[i].y)
			var q := at + c1 * prof[i].x + Vector3(0, 0, prof[i].y)
			var r := at + c1 * prof[i + 1].x + Vector3(0, 0, prof[i + 1].y)
			var s := at + c0 * prof[i + 1].x + Vector3(0, 0, prof[i + 1].y)
			var n0 := c0 * n2.x + Vector3(0, 0, n2.y)
			var n1 := c1 * n2.x + Vector3(0, 0, n2.y)
			_tri(p, q, r, n0, n1, n1)
			_tri(p, r, s, n0, n1, n0)


## A sheet between two edges (cloth), seen from both sides: rows of [left, right].
func sheet(rows: Array) -> void:
	for i in rows.size() - 1:
		var a: Vector3 = rows[i][0]
		var b: Vector3 = rows[i][1]
		var c: Vector3 = rows[i + 1][1]
		var d: Vector3 = rows[i + 1][0]
		var n := (b - a).cross(d - a).normalized()
		var n0 := n
		var n1 := n
		if i > 0:
			n0 = (n + (b - a).cross(a - (rows[i - 1][0] as Vector3)).normalized()).normalized()
		if i < rows.size() - 2:
			n1 = (n + (c - d).cross((rows[i + 2][0] as Vector3) - d).normalized()).normalized()
		_tri(a, b, c, n0, n0, n1)
		_tri(a, c, d, n0, n1, n1)
		var o := n * -0.006
		_tri(b + o, a + o, d + o, -n0, -n0, -n1)
		_tri(b + o, d + o, c + o, -n0, -n1, -n1)


func mesh(mat: Material) -> ArrayMesh:
	st.index()
	var m := st.commit()
	m.surface_set_material(0, mat)
	return m


## Painted, wooden or metal things in their vertex colours.
static func material(rough := 0.7, metal := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.roughness = rough
	m.metallic = metal
	return m
