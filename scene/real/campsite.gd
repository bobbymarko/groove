class_name Campsite
extends Node3D
## Where the Character screen's rider hangs out: a clearing in the woods at
## dusk, their camper van parked behind with its door open, a fire going, two
## camp chairs beside it and lights strung from the van to a tree. The rider stands
## at the origin; the camera starts at +z, low, so the trees tower, and can go all the way round.
##
## The trees and undergrowth are the realistic look's own (RealFlora); the van is
## CamperVan. Everything is on LAYER, which the screen's own key light skips: the dusk,
## the fire and the lamps light the camp.

const LAYER := 2
const VAN_AT := Vector3(-0.95, 0.0, -8.0)
const VAN_TURN := -0.3
const FIRE_AT := Vector3(1.22, 0.0, -2.6)
const CHAIRS := [[Vector3(-1.45, 0.0, -2.9), 0.62], [Vector3(2.3, 0.0, -4.1), 2.3]]     ## where, and which way it faces (from +x)
const TABLE_AT := Vector3(-2.15, 0.0, -3.3)
const TREES := 74
const ROOM := 6.2             ## how far from the rider the camera may go,
const ROOM_BACK := 4.9        ## and towards the van
const WOODPILE_AT := Vector3(4.6, 0.0, 6.3)
const CANVAS := Color(0.62, 0.5, 0.33)
const BEECH := Color(0.45, 0.28, 0.14)

var _t := 0.0
var _fire_light: OmniLight3D
var _noise: NoiseTexture2D
var _floor: ShaderMaterial


signal finished
var built := false


## Built a piece a frame, its plants too: the screen it is on never freezes.
func _ready() -> void:
	name = "Campsite"
	_noise = NoiseTexture2D.new()
	_noise.width = 256
	_noise.height = 256
	_noise.seamless = true
	var fn := FastNoiseLite.new()
	fn.frequency = 0.022
	fn.fractal_octaves = 4
	_noise.noise = fn
	await RealFlora.prepare("summer", true)
	await _breathe()
	await CamperVan.prepare()
	var van := CamperVan.new()
	van.position = VAN_AT
	van.rotation.y = VAN_TURN
	add_child(van)
	_layer()
	await _breathe()
	_ground(van)
	_layer()
	await _breathe()
	_woods()
	_layer()
	await _breathe()
	for c: Array in CHAIRS:
		_chair(c[0], c[1])
	_table()
	_layer()
	await _breathe()
	_fire()
	_string_lights(van)
	_woodpile()
	_layer()
	await _breathe()
	built = true
	finished.emit()


func _layer() -> void:
	for n in find_children("*", "VisualInstance3D", true, false):
		if not n is Light3D:
			(n as VisualInstance3D).layers = LAYER


## The sky and air of the place, on the screen's environment.
func dress(env: Environment) -> void:
	var m := ShaderMaterial.new()
	m.shader = load("res://scene/real/camp_sky.gdshader")
	m.set_shader_parameter("noise_tex", _noise)
	var sky := Sky.new()
	sky.sky_material = m
	sky.radiance_size = Sky.RADIANCE_SIZE_64
	env.sky = sky
	env.background_mode = Environment.BG_SKY
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_depth_begin = 9.0
	env.fog_depth_end = 60.0
	env.fog_depth_curve = 1.0
	env.fog_density = 0.9
	env.fog_light_color = Color(0.5, 0.42, 0.42)
	env.fog_light_energy = 0.8
	env.fog_sky_affect = 0.0
	env.glow_enabled = true
	env.glow_intensity = 0.5
	env.glow_bloom = 0.0
	env.glow_hdr_threshold = 1.3
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	env.ssao_enabled = RealQuality.tier != "low"
	# The light under the skin is one setting for the whole game, left as the last ride or
	# menu backdrop had it (RealLook.setup): set here too, so this place never depends on them.
	RenderingServer.sub_surface_scattering_set_quality(RenderingServer.SUB_SURFACE_SCATTERING_QUALITY_MEDIUM if RealQuality.get_value("sss")
		else RenderingServer.SUB_SURFACE_SCATTERING_QUALITY_DISABLED)
	env.ssao_radius = 0.7
	env.ssao_intensity = 1.6


## The plants' shaders share the ride's settings (eye, sun, shade): this place's own.
func share(eye: Vector3, toward_sun: Vector3) -> void:
	RenderingServer.global_shader_parameter_set("eye_pos", eye)
	RenderingServer.global_shader_parameter_set("sun_dir", toward_sun)
	RenderingServer.global_shader_parameter_set("rain_wet", 0.0)
	RenderingServer.global_shader_parameter_set("shade_amount", Vector4.ZERO)
	RenderingServer.global_shader_parameter_set("shade_hills_at", Vector4.ZERO)


## Who stands there, for the dark under them: turned by `yaw`, on a bike or on their feet.
func ground_rider(yaw: float, bike: bool) -> void:
	if _floor == null:
		return                     # (still being built)
	_floor.set_shader_parameter("rider", Vector4(sin(yaw), cos(yaw), 0.62, 0.17) if bike else Vector4(cos(yaw), -sin(yaw), 0.16, 0.25))


func _process(delta: float) -> void:
	_t += delta
	if _fire_light:
		var k := 0.5 * sin(_t * 9.1) + 0.3 * sin(_t * 17.3 + 1.0) + 0.2 * sin(_t * 31.7 + 2.0)
		_fire_light.light_energy = 2.5 * (1.0 + 0.16 * k)
		_fire_light.position = FIRE_AT + Vector3(0.03 * sin(_t * 7.0), 0.55 + 0.04 * k, 0.03 * sin(_t * 11.0))


static func height(x: float, z: float) -> float:
	var out := smoothstep(5.0, 14.0, Vector2(x, z + 3.0).length())
	return out * (0.35 * sin(x * 0.31 + 1.0) * cos(z * 0.27) + 0.12 * sin(x * 0.9 + z * 0.7)) + 0.9 * smoothstep(12.0, 34.0, -z)


func _show(m: Mesh, at: Transform3D, shadow := true, mat: Material = null) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.transform = at
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mi


func _ground(van: Node3D) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := 60
	var rows := 84
	for i in n + 1:
		for j in rows + 1:
			var x := (i - n * 0.5) * 1.5
			var z := 44.0 - j * 1.4
			var e := 0.2
			st.set_normal(Vector3(height(x - e, z) - height(x + e, z), 2.0 * e, height(x, z - e) - height(x, z + e)).normalized())
			st.set_tangent(Plane(1, 0, 0, 1))
			st.set_uv(Vector2(x, z))
			st.add_vertex(Vector3(x, height(x, z), z))
	for i in n:
		for j in rows:
			var a := i * (rows + 1) + j
			for k: int in [a, a + 1, a + rows + 1, a + 1, a + rows + 2, a + rows + 1]:
				st.add_index(k)
	var m := ShaderMaterial.new()
	m.shader = load("res://scene/real/camp_ground.gdshader")
	m.set_shader_parameter("noise_tex", _noise)
	var wood := SurfaceTex.tex_set("forest_floor", ["albedo", "normal"])
	var dirt := SurfaceTex.tex_set("trail_gravel", ["albedo", "normal"])
	if not wood.is_empty() and not dirt.is_empty():
		m.set_shader_parameter("scanned", true)
		m.set_shader_parameter("floor_albedo", wood.albedo)
		m.set_shader_parameter("floor_normal", wood.normal)
		m.set_shader_parameter("dirt_albedo", dirt.albedo)
		m.set_shader_parameter("dirt_normal", dirt.normal)
	m.set_shader_parameter("fire", Vector4(FIRE_AT.x, FIRE_AT.z, 0.62, 0.0))
	m.set_shader_parameter("van_inv", Projection(van.transform.affine_inverse()))
	_floor = m
	_show(st.commit(), Transform3D(), false, m)


## Clear of the van, the clearing and the view of them (the woods on the first view's side).
static func _open(x: float, z: float) -> bool:
	if z > -4.0 and absf(x) < 3.4 + maxf(z + 4.0, 0.0) * 0.25:
		return true
	for c: Array in CHAIRS:
		if Vector2(x - c[0].x, z - c[0].z).length() < 0.9:
			return true
	var v := Vector2(x - VAN_AT.x, z - VAN_AT.z).rotated(VAN_TURN)
	return absf(v.x) < 3.7 and absf(v.y) < 2.0 or z > 5.0


func _woods() -> void:
	var f := RealFlora.for_scene("summer")
	var rng := RandomNumberGenerator.new()
	rng.seed = 41
	var near := RealFlora.near_range()
	var stood: Array[Vector2] = []
	var trees := TREES if RealQuality.tier != "low" else TREES / 2
	var tries := 0
	while stood.size() < trees and tries < 4000:
		tries += 1
		var z := -7.0 - 40.0 * pow(rng.randf(), 1.3) if tries % 5 else rng.randf_range(-9.0, 1.0)
		var x := rng.randf_range(-1.0, 1.0) * (7.0 + absf(z) * 0.55)
		var p := Vector2(x, z)
		if _open(x, z) or Vector2(x, z + 3.0).length() < 6.0:
			continue
		var close := false
		for q in stood:
			if q.distance_to(p) < 2.3:
				close = true
				break
		if close:
			continue
		stood.append(p)
		# A fir whose trunk stands within 1.5 m of the van's body (2.98 m by 1.0 m each way) puts its
		# boughs through the wall and into the doorway's view. Left out here, after the spot is taken
		# and with its dice still thrown in _tree, so every other tree and plant stays where it is.
		var by_van := Vector2(x - VAN_AT.x, z - VAN_AT.z).rotated(VAN_TURN)     # as _open: x along the van, y across it
		var off_van := absf(by_van.x) > 4.48 or absf(by_van.y) > 2.5
		_tree(f, rng, x, z, Vector2(x, z - 5.0).length(), near, (z < -6.0 or p.length() > ROOM + 2.6) and off_van)     # room for the camera to go round
	_undergrowth(f, rng)
	# Behind the first view: seen once the camera goes round.
	rng.seed = 97
	tries = 0
	var more := stood.size() + trees
	while stood.size() < more and tries < 3000:
		tries += 1
		var a := rng.randf_range(-0.45, PI + 0.45)
		var p := Vector2(cos(a), sin(a)) * (ROOM + 3.0 + 27.0 * pow(rng.randf(), 0.9))
		if Vector2(p.x - WOODPILE_AT.x, p.y - WOODPILE_AT.z).length() < 1.8 or stood.any(func(q: Vector2) -> bool: return q.distance_to(p) < 2.5):
			continue
		stood.append(p)
		_tree(f, rng, p.x, p.y, p.length(), near)
	_undergrowth_behind(f, rng)


## One tree, `far` from where it is seen.
func _tree(f: RealFlora, rng: RandomNumberGenerator, x: float, z: float, far: float, near: float, there := true) -> void:
	var pool := f._spruce if rng.randf() < 0.72 and not f._spruce.is_empty() else f._broad
	if pool.is_empty():
		pool = f._trees
	var mi: int = pool[rng.randi() % pool.size()]
	var at := Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * rng.randf_range(0.85, 1.35)), Vector3(x, height(x, z) - 0.05, z))
	if there and far < near + 12.0:
		_show(f.meshes[mi], at, false)
	if there and far > near - 14.0 and f.mid_meshes[mi] != null:
		_show(f.mid_meshes[mi], at, false)


## What grows and lies about: name, how many, sizes.
const UNDER := [["fern", 46, 0.8, 1.3], ["bracken", 16, 0.7, 1.1], ["bush", 14, 0.7, 1.2], ["herb", 40, 0.6, 1.1], ["shrub", 10, 0.7, 1.1],
			["young", 9, 0.7, 1.4], ["rock", 5, 0.5, 0.9], ["stone", 40, 0.035, 0.1], ["log", 2, 0.9, 1.1], ["stick", 14, 0.6, 1.0], ["litter", 40, 0.8, 1.2]]


func _undergrowth(f: RealFlora, rng: RandomNumberGenerator) -> void:
	for want: Array in UNDER:
		var pool: Array = f._pools.get(want[0], [])
		if pool.is_empty():
			continue
		var low: bool = want[0] in ["stone", "stick", "litter"]
		var put := 0
		var tries := 0
		while put < int(want[1]) and tries < 900:
			tries += 1
			var a := rng.randf() * TAU
			var r := rng.randf_range(2.6, 13.0) if not low else rng.randf_range(1.2, 9.0)
			var x := cos(a) * r * 1.15
			var z := -3.4 + sin(a) * r
			if z > 1.5 or (not low and _open(x, z)) or Vector2(x - FIRE_AT.x, z - FIRE_AT.z).length() < 0.9 \
					or (want[0] != "litter" and Vector2(x, z).length() < 1.5):
				continue
			put += 1
			var m: Mesh = f.meshes[pool[rng.randi() % pool.size()]]
			var turn := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * rng.randf_range(want[2], want[3]))
			if not low and z > -5.5 and Vector2(x, z).length() < ROOM + 0.9:      # the camera's way round
				continue
			_show(m, Transform3D(turn, Vector3(x, height(x, z) - 0.02, z)), false)


## And on the other side, round the edge of the clearing.
func _undergrowth_behind(f: RealFlora, rng: RandomNumberGenerator) -> void:
	for want: Array in UNDER:
		var pool: Array = f._pools.get(want[0], [])
		if pool.is_empty():
			continue
		var low: bool = want[0] in ["stone", "stick", "litter"]
		var put := 0
		while put < int(want[1]) * 4 / 5:
			put += 1
			var a := rng.randf_range(-0.25, PI + 0.25)
			var r := rng.randf_range(2.0, 9.5) if low else rng.randf_range(ROOM + 0.9, ROOM + 8.0)
			var p := Vector3(cos(a) * r, 0.0, sin(a) * r)
			if p.distance_to(WOODPILE_AT) < 1.4:
				continue
			_show(f.meshes[pool[rng.randi() % pool.size()]], Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * rng.randf_range(want[2], want[3])),
					Vector3(p.x, height(p.x, p.z) - 0.02, p.z)), false)


## Split logs stacked between two stakes, at the edge of the clearing.
func _woodpile() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 12
	var m := PropMaker.new()
	for row in 6:
		for i in 11 - row % 2:
			var x := (i - 5.0 + 0.5 * (row % 2)) * 0.135
			var r := rng.randf_range(0.055, 0.068)
			var k := rng.randf_range(0.7, 1.15)
			var at := Vector3(x, 0.07 + row * 0.117, rng.randf_range(-0.03, 0.03))
			m.color = Color(0.13, 0.09, 0.055) * k
			m.rod(at - Vector3(0, 0, 0.2), at + Vector3(0, 0, 0.2), r, 9)
			m.color = Color(0.5, 0.34, 0.18) * k                  # sawn ends
			m.rod(at - Vector3(0, 0, 0.204), at + Vector3(0, 0, 0.204), r * 0.86, 9)
	m.color = Color(0.12, 0.085, 0.055)
	for s: float in [-0.8, 0.8]:
		m.rod(Vector3(s, 0.0, 0.0), Vector3(s * 1.04, 0.95, 0.0), 0.032, 9)
	_show(m.mesh(PropMaker.material(0.9)), Transform3D(Basis(Vector3.UP, -2.5), WOODPILE_AT))


## A low folding chair: two crossed beech frames with armrests, a canvas sling between them.
func _chair(at: Vector3, face: float) -> void:
	var m := PropMaker.new()
	m.color = BEECH
	for s: float in [-0.27, 0.27]:
		m.rod(Vector3(0.3, 0.012, s), Vector3(-0.27, 0.47, s), 0.014)
		m.rod(Vector3(-0.3, 0.012, s * 0.93), Vector3(0.29, 0.44, s * 0.93), 0.014)
		m.rod(Vector3(-0.17, 0.25, s * 0.93), Vector3(-0.44, 0.93, s * 0.93), 0.013)
		m.box(Vector3(0.0, 0.485, s * 1.04), Vector3(0.32, 0.011, 0.032), 0.006)
	for p: Vector3 in [Vector3(0.29, 0.44, 0), Vector3(-0.44, 0.92, 0), Vector3(-0.29, 0.03, 0), Vector3(0.27, 0.035, 0)]:
		m.rod(p - Vector3(0, 0, 0.27), p + Vector3(0, 0, 0.27), 0.012)
	m.color = Color(0.35, 0.33, 0.3)
	for s: float in [-0.285, 0.285]:
		m.rod(Vector3(0.0, 0.24, s), Vector3(0.0, 0.24, s * 1.04), 0.022)
	var xf := Transform3D(Basis(Vector3.UP, face), at)
	_show(m.mesh(PropMaker.material(0.55)), xf)
	var c := PropMaker.new()
	c.color = CANVAS
	var rows := []
	var line := [Vector2(0.305, 0.43), Vector2(0.29, 0.456), Vector2(0.2, 0.41), Vector2(0.06, 0.335), Vector2(-0.08, 0.29), Vector2(-0.17, 0.3), Vector2(-0.25, 0.42),
			Vector2(-0.33, 0.62), Vector2(-0.405, 0.82), Vector2(-0.44, 0.935), Vector2(-0.462, 0.915)]
	for p: Vector2 in line:
		rows.append([Vector3(p.x, p.y, -0.235), Vector3(p.x, p.y, 0.235)])
	c.sheet(rows)
	var cloth := PropMaker.material(0.95)
	cloth.backlight_enabled = true
	cloth.backlight = Color(0.16, 0.12, 0.07)
	_show(c.mesh(cloth), xf)


## Between the chair and the van: a slatted table with a lantern and a mug, a cool box and split logs.
func _table() -> void:
	var m := PropMaker.new()
	m.color = BEECH
	for i in 6:
		m.box(Vector3(-0.25 + i * 0.1, 0.4, 0), Vector3(0.044, 0.009, 0.22), 0.003)
	m.color = CamperVan.BLACK
	for s: float in [-0.18, 0.18]:
		m.rod(Vector3(-0.27, 0.01, s), Vector3(0.24, 0.39, s), 0.01)
		m.rod(Vector3(0.27, 0.01, s), Vector3(-0.24, 0.39, s), 0.01)
	var up := Basis(Vector3.RIGHT, -PI * 0.5)
	m.xf = Transform3D(up, Vector3(-0.1, 0.41, 0.0))         # the lantern: foot, cap, bail
	m.turned(Vector3.ZERO, PackedVector2Array([Vector2(0.0, 0.0), Vector2(0.065, 0.0), Vector2(0.065, 0.05), Vector2(0.045, 0.06)]), 20)
	m.turned(Vector3.ZERO, PackedVector2Array([Vector2(0.055, 0.17), Vector2(0.06, 0.18), Vector2(0.03, 0.225), Vector2(0.0, 0.23)]), 20)
	m.xf = Transform3D(up, Vector3(0.16, 0.41, 0.08))        # an enamel mug
	m.color = Color(0.5, 0.13, 0.06)
	m.turned(Vector3.ZERO, PackedVector2Array([Vector2(0.036, 0.0), Vector2(0.04, 0.005), Vector2(0.041, 0.085), Vector2(0.036, 0.085), Vector2(0.034, 0.01)]), 20)
	m.xf = Transform3D()
	m.color = Color(0.16, 0.25, 0.25)                        # the cool box
	m.box(Vector3(-0.75, 0.19, -0.05), Vector3(0.28, 0.17, 0.18), 0.03)
	m.color = Color(0.68, 0.65, 0.58)
	m.box(Vector3(-0.75, 0.39, -0.05), Vector3(0.29, 0.035, 0.19), 0.02)
	var xf := Transform3D(Basis(Vector3.UP, 0.3), TABLE_AT)
	_show(m.mesh(PropMaker.material(0.5)), xf)
	var g := PropMaker.new()
	g.xf = Transform3D(up, Vector3(-0.1, 0.41, 0.0))
	g.color = Color.WHITE
	g.turned(Vector3.ZERO, PackedVector2Array([Vector2(0.045, 0.06), Vector2(0.052, 0.09), Vector2(0.052, 0.14), Vector2(0.045, 0.17)]), 20)
	_show(g.mesh(_glow(Color(1.0, 0.66, 0.32), 4.0)), xf, false)
	_lamp(xf * Vector3(-0.1, 0.56, 0.1), Color(1.0, 0.68, 0.36), 0.8, 2.4)


static func _glow(c: Color, k: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color.BLACK
	m.emission_enabled = true
	m.emission = c
	m.emission_energy_multiplier = k
	return m


func _lamp(at: Vector3, c: Color, energy: float, reach: float) -> OmniLight3D:
	var l := OmniLight3D.new()
	l.position = at
	l.light_color = c
	l.light_energy = energy
	l.omni_range = reach
	add_child(l)
	return l


func _fire() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	# A ring of stones.
	var stone := ShaderMaterial.new()
	stone.shader = load("res://scene/real/real_rock.gdshader")
	SurfaceTex.rock(stone)
	stone.set_shader_parameter("shade_own", 0.0)
	var forms: Array[Mesh] = []
	for i in 4:
		forms.append(PlantGen.rock(740 + i, stone, Color(0.3, 0.28, 0.26), 0, 1))
	for i in 12:
		var a := TAU * (i + rng.randf_range(-0.2, 0.2)) / 12.0
		var m := forms[i % 4]
		var size := rng.randf_range(0.2, 0.27) / maxf(m.get_aabb().get_longest_axis_size(), 0.01)
		_show(m, Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * size), FIRE_AT + Vector3(cos(a) * 0.47, 0.03, sin(a) * 0.47)))
	# Logs leaning together, charred and glowing where they meet.
	var logs := PropMaker.new()
	for i in 6:
		var a := TAU * i / 6.0 + 0.3
		var foot := Vector3(cos(a) * 0.33, 0.04, sin(a) * 0.33)
		var top := Vector3(cos(a + 2.6) * 0.07, 0.34 + 0.05 * sin(i * 2.0), sin(a + 2.6) * 0.07)
		logs.color = Color(0.13, 0.085, 0.05)
		logs.rod(foot, foot.lerp(top, 0.55), 0.042, 9)
		logs.color = Color(0.02, 0.018, 0.016)
		logs.rod(foot.lerp(top, 0.5), top, 0.04, 9)
	_show(logs.mesh(PropMaker.material(0.95)), Transform3D(Basis(), FIRE_AT))
	var ember := PropMaker.new()
	ember.color = Color.WHITE
	for i in 34:
		var a := rng.randf() * TAU
		var r := 0.24 * sqrt(rng.randf())
		ember.box(Vector3(cos(a) * r, 0.03 + rng.randf() * 0.05, sin(a) * r), Vector3.ONE * rng.randf_range(0.012, 0.03), 0.006)
	_show(ember.mesh(_glow(Color(1.0, 0.24, 0.04), 3.0)), Transform3D(Basis(), FIRE_AT), false)
	# The flames: sheets one behind another.
	var quad := QuadMesh.new()
	quad.size = Vector2(1, 1)
	quad.center_offset = Vector3(0, 0.5, 0)
	for f: Array in [[Vector3(0, 0.02, -0.08), Vector2(0.72, 0.98), 0.13, 0.9], [Vector3(-0.09, 0.02, 0.02), Vector2(0.5, 0.72), 0.52, 0.8], [Vector3(0.1, 0.02, 0.08), Vector2(0.46, 0.6), 0.81, 0.8]]:
		var m := ShaderMaterial.new()
		m.shader = load("res://scene/real/camp_flame.gdshader")
		m.set_shader_parameter("noise_tex", _noise)
		m.set_shader_parameter("seed", f[2])
		m.set_shader_parameter("strength", f[3])
		var mi := _show(quad, Transform3D(Basis().scaled(Vector3(f[1].x, f[1].y, 1.0)), FIRE_AT + f[0]), false, m)
		mi.custom_aabb = AABB(Vector3(-1, 0, -1), Vector3(2, 1.2, 2))
	# Sparks going up.
	var sparks := GPUParticles3D.new()
	sparks.position = FIRE_AT + Vector3(0, 0.35, 0)
	sparks.amount = 22
	sparks.lifetime = 2.4
	sparks.preprocess = 3.0
	sparks.visibility_aabb = AABB(Vector3(-2, -0.5, -2), Vector3(4, 5, 4))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.16
	pm.direction = Vector3.UP
	pm.spread = 14.0
	pm.initial_velocity_min = 0.6
	pm.initial_velocity_max = 1.5
	pm.gravity = Vector3(0.05, 0.25, 0)
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 0.5
	pm.turbulence_noise_scale = 2.0
	pm.scale_min = 0.5
	pm.scale_max = 1.2
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 1))
	fade.set_color(1, Color(1, 0.3, 0.1, 0))
	var ramp := GradientTexture1D.new()
	ramp.gradient = fade
	pm.color_ramp = ramp
	sparks.process_material = pm
	var dot := QuadMesh.new()
	dot.size = Vector2(0.012, 0.012)
	var dm := StandardMaterial3D.new()
	dm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	dm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	dm.vertex_color_use_as_albedo = true
	dm.albedo_color = Color(5.0, 2.0, 0.6)
	dot.material = dm
	sparks.draw_pass_1 = dot
	add_child(sparks)
	_fire_light = _lamp(FIRE_AT + Vector3(0, 0.55, 0), Color(1.0, 0.56, 0.28), 2.5, 8.0)
	_fire_light.shadow_enabled = true
	_fire_light.shadow_blur = 2.0


## Bulbs on a wire, sagging from the van's roof rack out to poles and back into the trees.
func _string_lights(van: Node3D) -> void:
	var wire := PropMaker.new()
	wire.color = Color(0.015, 0.015, 0.015)
	var bulbs: Array[Vector3] = []
	var from := van.transform * Vector3(-2.6, 2.95, 0.8)
	var mid := van.transform * Vector3(0.75, 2.95, 0.8)
	for span: Array in [[Vector3(-5.6, 3.3, -3.6), from, 0.35], [from, mid, 0.28], [mid, Vector3(4.9, 3.6, -4.2), 0.5]]:
		var pts := PackedVector3Array()
		for i in 17:
			var k := i / 16.0
			var p: Vector3 = (span[0] as Vector3).lerp(span[1], k) - Vector3(0, float(span[2]) * 4.0 * k * (1.0 - k), 0)
			pts.append(p)
			if i % 2 == 1:
				bulbs.append(p - Vector3(0, 0.05, 0))
		wire.tube(pts, 0.006, 5)
	_show(wire.mesh(PropMaker.material(0.8)), Transform3D(), false)
	var ball := SphereMesh.new()
	ball.radius = 0.032
	ball.height = 0.075
	ball.radial_segments = 12
	ball.rings = 6
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = ball
	mm.instance_count = bulbs.size()
	for i in bulbs.size():
		mm.set_instance_transform(i, Transform3D(Basis(), bulbs[i]))
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.material_override = _glow(Color(1.0, 0.68, 0.34), 5.0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	_lamp(van.transform * Vector3(0.0, 2.5, 1.7), Color(1.0, 0.68, 0.38), 0.7, 4.0)


## The next frame with this still on screen (one that is being left waits here to be freed:
## asked of a node out of the tree, the frame comes at once and a waiting loop never ends).
func _breathe() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	await tree.process_frame
	while not is_inside_tree():
		await tree.process_frame
