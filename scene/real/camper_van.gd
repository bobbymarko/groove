class_name CamperVan
extends Node3D
## The rider's van: a tall, long panel van made into a camper, its sliding door
## open on a lit wooden kitchen. In metres, standing on y 0, its nose toward +x and
## the open door on the +z side.
##
## The body is one skin drawn through cross-sections along the van (_top, _low,
## _wide); the windows, lamps, seams, stripes and black trim are painted on it by
## camper_van.gdshader from where each point is on the body, and the wheel
## arches and doorway are cut out there.

const AXLES := [1.98, -1.68]
const WHEEL := 0.375
const DOOR := Vector2(-0.8, 0.36)          ## the doorway, along the van
const DOOR_SLID := 1.22                    ## how far back the door has slid
const BLACK := Color(0.022, 0.023, 0.025)
const OAK := Color(0.42, 0.25, 0.12)
const CREAM := Color(0.72, 0.68, 0.6)

## (x, y): the roof line down over the windscreen and hood, and the sill.
const TOP := [Vector2(-2.97, 2.6), Vector2(-2.9, 2.7), Vector2(-2.6, 2.75), Vector2(0.7, 2.75), Vector2(1.0, 2.7), Vector2(1.2, 2.58),
		Vector2(1.36, 2.4), Vector2(2.1, 1.42), Vector2(2.2, 1.35), Vector2(2.6, 1.22), Vector2(2.82, 1.08), Vector2(2.93, 0.93), Vector2(2.98, 0.76)]
const LOW := [Vector2(-2.97, 0.52), Vector2(-2.9, 0.42), Vector2(2.7, 0.36), Vector2(2.92, 0.4), Vector2(2.98, 0.48)]
const WIDE := [Vector2(-2.97, 0.93), Vector2(-2.92, 0.985), Vector2(-2.7, 1.0), Vector2(1.2, 1.0), Vector2(2.1, 0.985), Vector2(2.6, 0.94), Vector2(2.85, 0.86), Vector2(2.98, 0.72)]


static var _made: Dictionary = {}          ## the van's meshes, built once a run (the Character screen makes a van each time it opens)


static func _along(t: Array, x: float) -> float:
	for i in t.size() - 1:
		if x <= t[i + 1].x:
			return lerpf(t[i].y, t[i + 1].y, clampf((x - t[i].x) / (t[i + 1].x - t[i].x), 0.0, 1.0))
	return t[-1].y


## The line eased a little round its corners.
static func _soft(t: Array, x: float, w := 0.07) -> float:
	return (_along(t, x - w) + 2.0 * _along(t, x) + _along(t, x + w)) * 0.25


## A point of the skin: x along, s round the section: 0-1 up the +z side, 1-2 its
## top corner, 2-3 across the roof, 3-4, 4-5 down the -z side, 5-6, 6-7 underneath, 7-8.
static func skin(x: float, s: float) -> Vector3:
	var hi := _soft(TOP, x, 0.045)
	var lo := _along(LOW, x)
	var w := _along(WIDE, x)
	var r := minf(lerpf(0.2, 0.13, smoothstep(1.2, 2.2, x)), (hi - lo) * 0.4)
	var k := int(s) % 8
	var f := s - floorf(s)
	var c := Vector2(w - r, hi - r)
	var p: Vector2
	match k:
		0: p = Vector2(w, lerpf(lo + r, hi - r, f))
		1: p = c + Vector2(cos(f * PI * 0.5), sin(f * PI * 0.5)) * r
		2: p = Vector2(lerpf(w - r, r - w, f), hi)
		3: p = Vector2(-c.x, c.y) + Vector2(-sin(f * PI * 0.5), cos(f * PI * 0.5)) * r
		4: p = Vector2(-w, lerpf(hi - r, lo + r, f))
		5: p = Vector2(r - w, lo + r) + Vector2(-cos(f * PI * 0.5), -sin(f * PI * 0.5)) * r
		6: p = Vector2(lerpf(r - w, w - r, f), lo)
		_: p = Vector2(w - r, lo + r) + Vector2(sin(f * PI * 0.5), -cos(f * PI * 0.5)) * r
	# The sides lean in above the waist, the roof is a little domed, and the nose is bowed.
	p.x *= 1.0 - 0.1 * pow(clampf((p.y - 1.15) / 1.6, 0.0, 1.0), 1.4)
	if k == 2:
		p.y += 0.035 * (1.0 - pow(p.x / w, 2.0)) * smoothstep(-2.97, -2.6, x)
	var bow := pow(p.x / w, 2.0) * (0.2 * smoothstep(1.0, 2.2, x) + 0.06 * smoothstep(2.4, 2.98, x))
	return Vector3(x - bow, p.y, p.x)


static func _skin_normal(x: float, s: float) -> Vector3:
	var k := floorf(s)
	var a := maxf(s - 0.02, k + 0.0001)
	var b := minf(s + 0.02, k + 0.9999)
	var round_it := skin(x, b) - skin(x, a)
	var along := skin(minf(x + 0.03, 2.98), s) - skin(maxf(x - 0.03, -2.97), s)
	var n := round_it.cross(along).normalized()
	var p := skin(x, s)
	return n if n.y * (p.y - (_along(TOP, x) + _along(LOW, x)) * 0.5) + n.z * p.z > 0.0 else -n


static func _mesh_of(arrays: Array) -> ArrayMesh:
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return m


static func _body() -> Array:
	var xs := PackedFloat32Array()
	var x := -2.97
	while x < 2.98:
		xs.append(x)
		x += 0.05 if x > 0.6 or x < -2.6 else 0.2
	xs.append(2.98)
	var ss := PackedFloat32Array()
	for k in 8:
		for i in (8 if k % 2 == 0 else 6):
			ss.append(k + float(i) / (8 if k % 2 == 0 else 6))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_grid(st, xs, ss, true, 0.0, 0.0, 0.0)
	# Nose and tail close on their middles.
	for e in 2:
		var ex := xs[0] if e == 0 else xs[-1]
		var n := Vector3(-1.0 if e == 0 else 1.0, 0, 0)
		var mid := Vector3(ex - 0.01 if e == 0 else ex + 0.015, 1.5 if e == 0 else 0.62, 0)
		for j in ss.size():
			var p := skin(ex, ss[j])
			var q := skin(ex, ss[(j + 1) % ss.size()])
			for v: Vector3 in ([mid, p, q] if e == 1 else [mid, q, p]):
				st.set_normal(n)
				st.set_uv(Vector2(v.x, v.y))
				st.set_uv2(Vector2(v.z, 0.0))
				st.add_vertex(v)
	# The sliding door, back along the side on its rail.
	var dx := PackedFloat32Array()
	for i in 9:
		dx.append(lerpf(DOOR.x - 0.02, DOOR.y + 0.02, i / 8.0))
	var ds := PackedFloat32Array()
	for i in 13:
		ds.append(lerpf(0.02, 1.45, i / 12.0))
	_grid(st, dx, ds, false, -DOOR_SLID, 0.075, 1.0)
	return st.commit_to_arrays()


static func _grid(st: SurfaceTool, xs: PackedFloat32Array, ss: PackedFloat32Array, closed: bool, shift: float, out: float, part: float) -> void:
	for i in xs.size() - 1:
		for j in (ss.size() if closed else ss.size() - 1):
			var c := [[xs[i], ss[j]], [xs[i + 1], ss[j]], [xs[i + 1], ss[(j + 1) % ss.size()]], [xs[i], ss[(j + 1) % ss.size()]]]
			for t: int in [0, 2, 1, 0, 3, 2]:
				var p := skin(c[t][0], c[t][1])
				st.set_normal(_skin_normal(c[t][0], c[t][1]))
				st.set_uv(Vector2(p.x, p.y))           # where it is on the body, for the shader
				st.set_uv2(Vector2(p.z, part))
				st.add_vertex(p + Vector3(shift, 0, out))


const PARTS: Array[String] = ["body", "fittings", "wheels", "kitchen"]


## Its meshes ahead of time, one a frame, for a screen that must not freeze meanwhile.
static func prepare() -> void:
	for part: String in PARTS:
		if not _made.has(part):
			if part == "body":             # the long one: worked out beside the game
				var out: Array = [null]
				var job := WorkerThreadPool.add_task(func() -> void: out[0] = _body())
				while not WorkerThreadPool.is_task_completed(job):
					await (Engine.get_main_loop() as SceneTree).process_frame
				WorkerThreadPool.wait_for_task_completion(job)
				if not _made.has(part):
					_made.body = _mesh_of(out[0])
				continue
			_make(part)
			await (Engine.get_main_loop() as SceneTree).process_frame


static func _make(part: String) -> void:
	if _made.has(part):
		return
	match part:
		"body": _made.body = _mesh_of(_body())
		"fittings": _made.fittings = _fittings().mesh(PropMaker.material(0.55))
		"wheels": _made.wheels = _wheels().mesh(PropMaker.material(0.6))
		"kitchen": _made.kitchen = _kitchen().mesh(PropMaker.material(0.6))


func _init() -> void:
	name = "CamperVan"
	var skin_mat := ShaderMaterial.new()
	skin_mat.shader = load("res://scene/real/camper_van.gdshader")
	skin_mat.set_shader_parameter("door", DOOR)
	skin_mat.set_shader_parameter("axles", Vector2(AXLES[0], AXLES[1]))
	for part: String in PARTS:
		_make(part)
	_part(_made.body, skin_mat)
	_part(_made.fittings)
	_part(_made.wheels)
	_part(_made.kitchen)
	_inside_lights()


func _part(m: Mesh, mat: Material = null) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.material_override = mat
	add_child(mi)
	return mi


static func _fittings() -> PropMaker:
	var m := PropMaker.new()
	m.color = BLACK
	# Roof rack: two rails on feet, bars across, a light bar over the cab.
	for s: float in [-0.74, 0.74]:
		m.rod(Vector3(-2.7, 2.9, s), Vector3(0.75, 2.9, s), 0.022)
		for i in 5:
			m.box(Vector3(lerpf(-2.6, 0.65, i / 4.0), 2.82, s), Vector3(0.03, 0.08, 0.018))
	for i in 7:
		m.box(Vector3(lerpf(-2.6, 0.65, i / 6.0), 2.9, 0), Vector3(0.03, 0.012, 0.74))
	m.box(Vector3(0.86, 2.86, 0), Vector3(0.035, 0.035, 0.6), 0.01)
	# Up there: a solar panel, a vent and a rolled bag.
	m.color = Color(0.02, 0.03, 0.07)
	m.box(Vector3(-1.0, 2.935, 0.1), Vector3(0.75, 0.018, 0.5))
	m.color = Color(0.5, 0.5, 0.5)
	m.box(Vector3(-2.15, 2.88, 0), Vector3(0.2, 0.08, 0.2), 0.03)
	m.color = Color(0.36, 0.2, 0.07)
	m.tube(PackedVector3Array([Vector3(0.25, 3.03, -0.6), Vector3(0.27, 3.05, 0), Vector3(0.25, 3.03, 0.6)]), 0.13, 14)
	m.color = BLACK
	for z: float in [-0.35, 0.35]:
		m.box(Vector3(0.26, 3.04, z), Vector3(0.14, 0.14, 0.02), 0.03)
	# The awning, rolled in its case along the open side.
	m.color = Color(0.05, 0.052, 0.055)
	m.box(Vector3(-0.9, 2.66, 0.98), Vector3(1.7, 0.06, 0.07), 0.025)
	m.color = BLACK
	# Mirrors on their arms.
	for s: float in [-1.0, 1.0]:
		m.rod(Vector3(1.62, 1.5, s * 0.96), Vector3(1.7, 1.56, s * 1.14), 0.025)
		m.box(Vector3(1.72, 1.66, s * 1.2), Vector3(0.05, 0.19, 0.1), 0.03)
	# The door's rail, the step under the doorway, wipers, mud flaps.
	m.box(Vector3(-1.85, 1.24, 1.0), Vector3(1.05, 0.018, 0.02))
	m.box(Vector3(-0.22, 0.4, 1.06), Vector3(0.5, 0.02, 0.13), 0.01)
	for z: float in [-0.35, 0.3]:
		m.rod(Vector3(2.09, 1.45, z), Vector3(1.86, 1.74, z + 0.42), 0.008, 6)
	for a: float in AXLES:
		for s: float in [-1.0, 1.0]:
			m.box(Vector3(a - 0.5, 0.36, s * 0.86), Vector3(0.012, 0.18, 0.12))
			# Inside the arches it is dark.
			m.box(Vector3(a, 0.62, s * 0.62), Vector3(0.5, 0.42, 0.01))
	m.box(Vector3(0.1, 0.42, 0), Vector3(2.5, 0.08, 0.8))
	return m


static func _wheels() -> PropMaker:
	var m := PropMaker.new()
	for a: float in AXLES:
		for s: float in [-1.0, 1.0]:
			# (turned shapes run along +z: the near side's faces out as it is, the far side's turned round)
			m.xf = Transform3D(Basis(Vector3.UP, 0.0 if s > 0.0 else PI), Vector3(a, WHEEL, s * 0.86))
			m.color = Color(0.018, 0.018, 0.019)
			m.turned(Vector3.ZERO, PackedVector2Array([Vector2(0.23, -0.12), Vector2(0.33, -0.125), Vector2(WHEEL - 0.012, -0.105), Vector2(WHEEL, -0.08),
					Vector2(WHEEL, 0.08), Vector2(WHEEL - 0.012, 0.105), Vector2(0.335, 0.125), Vector2(0.26, 0.122), Vector2(0.232, 0.1)]), 40)
			for i in 40:                          # tread blocks
				var t := TAU * i / 40.0
				var keep := m.xf
				m.xf = keep * Transform3D(Basis(Vector3(0, 0, 1), t), Vector3.ZERO)
				m.box(Vector3(WHEEL + 0.004, 0, 0.065 if i % 2 == 0 else -0.065), Vector3(0.01, 0.018, 0.052))
				m.xf = keep
			m.color = Color(0.16, 0.115, 0.06)    # bronze rims
			m.turned(Vector3.ZERO, PackedVector2Array([Vector2(0.23, -0.1), Vector2(0.215, 0.02), Vector2(0.232, 0.1), Vector2(0.222, 0.108), Vector2(0.205, 0.095), Vector2(0.198, 0.03)]), 40)
			m.color = Color(0.03, 0.03, 0.03)
			m.turned(Vector3.ZERO, PackedVector2Array([Vector2(0.205, 0.0), Vector2(0.0, 0.0)]), 24)
			m.color = Color(0.17, 0.12, 0.062)
			for i in 6:
				var t := TAU * i / 6.0
				var keep := m.xf
				m.xf = keep * Transform3D(Basis(Vector3(0, 0, 1), t), Vector3.ZERO)
				m.box(Vector3(0.125, 0, 0.055), Vector3(0.09, 0.022, 0.022), 0.008)
				m.xf = keep
			m.turned(Vector3.ZERO, PackedVector2Array([Vector2(0.075, 0.03), Vector2(0.07, 0.085), Vector2(0.05, 0.1), Vector2(0.0, 0.102)]), 20)
	return m


## What the open door shows: oak cupboards under a worktop, a shelf of things, a
## bed's edge and the backs of the front seats.
static func _kitchen() -> PropMaker:
	var m := PropMaker.new()
	m.color = Color(0.3, 0.19, 0.1)
	m.box(Vector3(-0.8, 0.52, 0), Vector3(1.7, 0.02, 0.88))
	m.color = OAK
	m.box(Vector3(-0.25, 0.98, -0.62), Vector3(0.85, 0.44, 0.24))
	m.color = OAK.lightened(0.1)
	for i in 4:
		m.box(Vector3(-0.88 + i * 0.42, 0.98, -0.37), Vector3(0.195, 0.4, 0.012), 0.004)
	m.color = BLACK
	for i in 4:
		m.box(Vector3(-0.88 + i * 0.42, 1.3, -0.35), Vector3(0.05, 0.008, 0.01))
	m.color = CREAM
	m.box(Vector3(-0.25, 1.44, -0.6), Vector3(0.88, 0.022, 0.27), 0.006)
	# On it: a kettle, a pot plant and a board.
	m.color = Color(0.45, 0.12, 0.06)
	m.xf = Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), Vector3(-0.55, 1.46, -0.55))
	m.turned(Vector3.ZERO, PackedVector2Array([Vector2(0.09, 0.0), Vector2(0.1, 0.05), Vector2(0.075, 0.14), Vector2(0.03, 0.17), Vector2(0.0, 0.18)]), 16)
	m.color = Color(0.55, 0.5, 0.42)
	m.xf.origin = Vector3(0.28, 1.46, -0.6)
	m.turned(Vector3.ZERO, PackedVector2Array([Vector2(0.05, 0.0), Vector2(0.07, 0.12), Vector2(0.0, 0.12)]), 14)
	m.xf = Transform3D()
	m.color = Color(0.07, 0.17, 0.05)
	for i in 14:
		var a := i * 2.4
		m.rod(Vector3(0.28, 1.57, -0.6), Vector3(0.28 + cos(a) * 0.13, 1.72 + 0.05 * sin(i * 1.7), -0.6 + sin(a) * 0.12), 0.012, 5)
	m.color = OAK.lightened(0.18)
	m.box(Vector3(-0.1, 1.6, -0.82), Vector3(0.12, 0.15, 0.01))
	# Cupboards overhead and a shelf with mugs and books.
	m.color = OAK
	m.box(Vector3(-0.25, 2.33, -0.66), Vector3(0.85, 0.16, 0.18), 0.01)
	m.box(Vector3(-0.25, 1.98, -0.74), Vector3(0.7, 0.012, 0.1))
	var cols := [Color(0.5, 0.14, 0.06), Color(0.6, 0.4, 0.1), Color(0.1, 0.22, 0.24), Color(0.65, 0.6, 0.5), Color(0.16, 0.24, 0.12)]
	for i in 11:
		m.color = cols[(i * 3) % 5]
		m.box(Vector3(-0.8 + i * 0.045, 2.08, -0.74), Vector3(0.017, 0.08 + 0.015 * sin(i * 2.0), 0.07))
	for i in 3:
		m.color = cols[(i + 1) % 5]
		m.box(Vector3(0.05 + i * 0.13, 2.04, -0.74), Vector3(0.035, 0.045, 0.035), 0.012)
	# The bed across the back, with a blanket; the seats in front.
	m.color = Color(0.62, 0.58, 0.5)
	m.box(Vector3(-1.95, 1.12, 0), Vector3(0.85, 0.12, 0.85), 0.05)
	m.color = Color(0.45, 0.16, 0.07)
	m.box(Vector3(-1.4, 1.2, 0), Vector3(0.32, 0.06, 0.87), 0.04)
	m.color = Color(0.09, 0.09, 0.1)
	for z: float in [-0.42, 0.42]:
		m.box(Vector3(0.85, 1.25, z), Vector3(0.09, 0.42, 0.23), 0.05)
		m.box(Vector3(0.83, 1.78, z), Vector3(0.05, 0.1, 0.13), 0.04)
	return m


## Warm lights over the worktop, seen and shining out of the door.
func _inside_lights() -> void:
	var m := PropMaker.new()
	m.color = Color.WHITE
	m.box(Vector3(-0.25, 2.165, -0.55), Vector3(0.8, 0.008, 0.015))
	var glow := StandardMaterial3D.new()
	glow.emission_enabled = true
	glow.emission = Color(1.0, 0.72, 0.4)
	glow.emission_energy_multiplier = 5.0
	_part(m.mesh(glow))
	for spot: Array in [[Vector3(-0.2, 2.05, -0.1), 1.5, 2.6], [Vector3(-0.2, 1.9, 1.3), 0.7, 3.2]]:
		var l := OmniLight3D.new()
		l.position = spot[0]
		l.light_color = Color(1.0, 0.72, 0.42)
		l.light_energy = spot[1]
		l.omni_range = spot[2]
		l.light_specular = 0.3
		add_child(l)
