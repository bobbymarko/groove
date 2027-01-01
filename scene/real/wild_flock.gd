class_name WildFlock
extends Node3D
## Birds (R44): a flock of one species, drawn as one MultiMesh (real_bird.gdshader
## beats, glides and folds the wings). What they do by kind:
##  ground_birds: songbirds or crows feeding on the ground, hopping and pecking;
##    when the rider comes close they go up in a ripple, nearest bird first, and
##    fly off and away (forest-walk's flush, written afresh).
##  soar: a hawk circling slowly over open land, wings set, a few beats now and then.
##  v: geese crossing high over in a V, beating in a ripple down the line.
##  water_birds: ducks paddling on a lake or river; they flap off low over the water.

const SHAPES := {
	# body length, wingspan, beats a second, colours: back, belly, head, beak, wing
	"songbird": {"len": 0.14, "span": 0.24, "hz": 13.0, "back": Color(0.42, 0.33, 0.24), "belly": Color(0.78, 0.7, 0.58),
		"head": Color(0.38, 0.3, 0.22), "beak": Color(0.25, 0.22, 0.18), "wing": Color(0.36, 0.28, 0.2), "neck": 0.0},
	"crow": {"len": 0.44, "span": 0.95, "hz": 4.0, "back": Color(0.06, 0.06, 0.07), "belly": Color(0.07, 0.07, 0.08),
		"head": Color(0.05, 0.05, 0.06), "beak": Color(0.04, 0.04, 0.04), "wing": Color(0.05, 0.05, 0.06), "neck": 0.0},
	"hawk": {"len": 0.52, "span": 1.25, "hz": 3.0, "back": Color(0.36, 0.25, 0.17), "belly": Color(0.85, 0.8, 0.7),
		"head": Color(0.38, 0.27, 0.18), "beak": Color(0.9, 0.78, 0.3), "wing": Color(0.45, 0.33, 0.22), "tail": Color(0.66, 0.32, 0.16), "neck": 0.0},
	"geese": {"len": 0.75, "span": 1.65, "hz": 3.2, "back": Color(0.42, 0.38, 0.33), "belly": Color(0.82, 0.8, 0.76),
		"head": Color(0.06, 0.06, 0.06), "beak": Color(0.05, 0.05, 0.05), "wing": Color(0.38, 0.34, 0.3), "neck": 0.3},
	"duck": {"len": 0.5, "span": 0.85, "hz": 7.0, "back": Color(0.5, 0.5, 0.48), "belly": Color(0.72, 0.7, 0.66),
		"head": Color(0.05, 0.3, 0.12), "beak": Color(0.85, 0.75, 0.2), "wing": Color(0.45, 0.42, 0.38), "neck": 0.06},
}

static var _meshes: Dictionary = {}
static var _material: ShaderMaterial

var species := ""
var kind := ""
var gone := false
var terrain: TerrainStreamer
var away_dir := Vector3.RIGHT
var _mm: MultiMesh
var _mmi: MultiMeshInstance3D
var _rng := RandomNumberGenerator.new()
var _birds: Array[Dictionary] = []     ## {pos, vel, yaw, mode ("ground" "fly" "swim" "gone"), phase, timer, flush_at, peck}
var _centre := Vector3.ZERO
var _level := 0.0                      ## water level (ducks)
var _flushed := false
var _flushes := false                  ## a kind that goes up when the rider comes (on the ground or the water)
var _flush_at := 0.0                   ## how near the rider comes before they go (rolled once)
var _was_busy := true                  ## a bird moved last step: its place still needs writing
var _t := 0.0


func setup(sp_id: String, t: TerrainStreamer, at: Vector3, n: int, away: Vector3, seed_value: int, water_level := NAN) -> void:
	species = sp_id
	kind = str(WildSpecies.SPECIES[sp_id].kind)
	terrain = t
	away_dir = Vector3(away.x, 0.0, away.z).normalized()
	_rng.seed = seed_value
	_centre = at
	_level = water_level
	_flushes = kind == "ground_birds" or kind == "water_birds"
	var mmi := MultiMeshInstance3D.new()
	_mm = MultiMesh.new()
	_mm.transform_format = MultiMesh.TRANSFORM_3D
	_mm.use_custom_data = true
	_mm.mesh = mesh(sp_id)
	_mm.instance_count = n
	mmi.multimesh = _mm
	# (no shadows from geese high overhead, nor from songbirds: 14 cm, a shadow of a few pixels)
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if kind != "v" and sp_id != "songbird" else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mmi = mmi
	add_child(mmi)
	var heading := atan2(away_dir.x, away_dir.z)
	for i in n:
		var b := {"phase": _rng.randf(), "timer": _rng.randf_range(0.2, 1.5), "peck": 0.0, "yaw": _rng.randf() * TAU, "vel": Vector3.ZERO}
		match kind:
			"ground_birds":
				var r := (1.8 if sp_id == "songbird" else 4.0) * sqrt(_rng.randf())
				var p := off_trail(at + Vector3(cos(i * 2.4) * r, 0.0, sin(i * 2.4) * r), _rng.randf_range(0.0, 0.8))
				b.pos = Vector3(p.x, terrain.surface(p.x, p.z), p.z)
				b.mode = "ground"
			"water_birds":
				var p := at + Vector3(cos(i * 2.4), 0.0, sin(i * 2.4)) * 3.0 * sqrt(float(i) + 0.5)
				b.pos = Vector3(p.x, _level, p.z)
				b.mode = "swim"
			"soar":
				# (on its circle from the start: step() puts it at this angle and radius)
				var up := _rng.randf_range(28.0, 45.0)
				b.radius = _rng.randf_range(32.0, 50.0)
				b.pos = at + Vector3(float(b.radius), up, 0.0)
				b.mode = "fly"
				b.angle = 0.0
				b.life = _rng.randf_range(80.0, 140.0)
			"v":
				# In a V behind the leader, crossing the trail.
				var rank := (i + 1) / 2
				var side := 1.0 if i % 2 == 1 else -1.0
				var fwd := Vector3(sin(heading), 0.0, cos(heading))
				var right := Vector3(fwd.z, 0.0, -fwd.x)
				b.pos = at - fwd * rank * 4.2 + right * side * rank * 3.2 + Vector3.UP * _rng.randf_range(-0.4, 0.4)
				b.vel = fwd * 15.0
				b.phase = rank * 0.13
				b.mode = "fly"
		b.flush_at = INF
		_birds.append(b)
	# (rolled here, once: rolled anew every frame they all but always went at the far end of it)
	_flush_at = float(WildSpecies.SPECIES[sp_id].bolt) * _rng.randf_range(0.9, 1.3)
	_write(0.0)


## The trail is the riders': a bird on the ground this near its middle is moved
## out to the verge on its own side (`more` metres further still), never far:
## at most the trail's half width and a little.
const KEEP_OFF := TerrainStreamer.TRAIL_HALF_WIDTH + 0.6


func off_trail(p: Vector3, more := 0.0) -> Vector3:
	if terrain == null or terrain.trail == null:
		return p
	var tr := terrain.trail
	# How far along the trail it is: on the generated strip that is its world z;
	# a map route winds any way, so there it is the nearest point of the path.
	var along := p.z
	var lat := 0.0
	if tr is RouteTrail:
		var n := (tr as RouteTrail).nearest(p.x, p.z, KEEP_OFF + 1.0)
		if n.z <= 0.0:
			return p                   # nowhere near the trail
		along = n.x
		lat = n.y
	else:
		lat = p.x - tr.x_at(p.z)
	if absf(lat) >= KEEP_OFF:
		return p
	# Out along the trail's own sideways there, on the side it is already on
	# (dead on the middle: the flock's side).
	var mid := tr.position_at(along)
	var hd := tr.heading_at(along)
	var out := Vector3(hd.z, 0.0, -hd.x).normalized()
	var off := Vector3(p.x - mid.x, 0.0, p.z - mid.z).dot(out)
	var side := signf(off) if absf(off) > 0.01 else signf(Vector3(_centre.x - mid.x, 0.0, _centre.z - mid.z).dot(out))
	if side == 0.0:
		side = 1.0
	var q := p + out * (side * (KEEP_OFF + 0.03 + more) - off)
	return Vector3(q.x, p.y, q.z)


## Where the flock is now (the middle of its birds still about).
func centre() -> Vector3:
	var c := Vector3.ZERO
	var k := 0
	for b in _birds:
		if b.mode != "gone":
			c += b.pos as Vector3
			k += 1
	return c / k if k > 0 else _centre


static func material() -> ShaderMaterial:
	if _material == null:
		_material = ShaderMaterial.new()
		_material.shader = load("res://scene/real/real_bird.gdshader")
	return _material


func step(delta: float, rider: Vector3, rider_moving: bool) -> void:
	_t += delta
	var sh: Dictionary = SHAPES[species]
	var alive := 0
	var busy := false
	# Flush: once the nearest is within bolt range, each goes up in turn, nearest first.
	if not _flushed and _flushes and rider_moving:
		var nearest := INF
		for b in _birds:
			nearest = minf(nearest, (b.pos as Vector3).distance_squared_to(rider))
		if nearest < _flush_at * _flush_at:
			_flushed = true
			# (sorted only now, the once it is needed)
			var order: Array = range(_birds.size())
			order.sort_custom(func(a: int, b: int) -> bool: return (_birds[a].pos as Vector3).distance_to(rider) < (_birds[b].pos as Vector3).distance_to(rider))
			for k in order.size():
				_birds[order[k]].flush_at = _t + k * 0.09 + _rng.randf_range(0.0, 0.05)
	for b in _birds:
		if b.mode == "gone":
			continue
		alive += 1
		var p: Vector3 = b.pos
		match b.mode:
			"ground":
				b.timer -= delta
				if b.timer <= 0.0:
					# A hop to a new spot, or a peck.
					if _rng.randf() < 0.45:
						b.yaw = float(b.yaw) + _rng.randf_range(-1.5, 1.5)
						var hop := Vector3(sin(b.yaw), 0.0, cos(b.yaw)) * (0.15 if species == "songbird" else 0.5)
						var np := p + hop
						if np.distance_to(_centre) > (2.5 if species == "songbird" else 6.0):
							np = p - hop
						np = off_trail(np)
						p = Vector3(np.x, terrain.surface(np.x, np.z), np.z)
						b.hop = 0.18
					else:
						b.peck = 0.25
					b.timer = _rng.randf_range(0.3, 1.6) * (1.0 if species == "songbird" else 2.0)
					busy = true
				b.peck = maxf(float(b.peck) - delta, 0.0)
				b.hop = maxf(float(b.get("hop", 0.0)) - delta, 0.0)
				if _t >= float(b.flush_at):
					_take_off(b, rider)
			"swim":
				b.timer -= delta
				if b.timer <= 0.0:
					b.yaw = float(b.yaw) + _rng.randf_range(-1.0, 1.0)
					b.timer = _rng.randf_range(2.0, 5.0)
				var np := p + Vector3(sin(b.yaw), 0.0, cos(b.yaw)) * 0.25 * delta
				if np.distance_to(_centre) < 14.0:
					p = np
				p.y = _level + 0.02 * sin(_t * 1.7 + float(b.phase) * TAU)
				if _t >= float(b.flush_at):
					_take_off(b, rider)
			"fly":
				match kind:
					"soar":
						b.life = float(b.life) - delta
						var r := float(b.radius)
						b.angle = float(b.angle) + 9.0 / r * delta
						var c := _centre + Vector3(0.0, p.y - _centre.y, 0.0)
						if float(b.life) < 0.0:
							c += away_dir * (-float(b.life)) * 9.0          # drifts off on the wind
							if -float(b.life) > 40.0:
								b.mode = "gone"
						var np := c + Vector3(cos(b.angle), 0.0, sin(b.angle)) * r
						b.vel = (np - p) / maxf(delta, 1e-4)
						p = np
						b.yaw = atan2(b.vel.x, b.vel.z)
						# Wings set; a few lazy beats now and then.
						b.flap = 0.25 if fposmod(_t * 0.13 + float(b.phase), 1.0) < 0.12 else 0.0
					"v":
						p += b.vel * delta
						b.yaw = atan2(b.vel.x, b.vel.z)
						b.flap = 0.65
						if p.distance_to(rider) > 700.0 and (p - rider).dot(b.vel) > 0.0:
							b.mode = "gone"
					_:
						# Off and away, climbing, then gone among the trees or over the rise.
						var v: Vector3 = b.vel
						var climb := 0.6 if species == "songbird" else (0.35 if species == "crow" else 0.15)
						v = v.lerp(Vector3(v.x, (climb if p.y < float(b.top) else -0.1) * v.length(), v.z), 1.0 - exp(-2.0 * delta))
						b.vel = v
						p += v * delta
						b.yaw = atan2(v.x, v.z)
						b.flap = 1.0 if (species != "crow" or fposmod(_t * 0.6 + float(b.phase), 1.0) < 0.6) else 0.0
						if p.distance_to(rider) > 110.0:
							b.mode = "gone"
		b.pos = p
		b.phase = fposmod(float(b.phase) + delta * float(sh.hz) * (1.0 if b.mode == "fly" else 0.0), 1.0)
		if b.mode != "ground" or float(b.peck) > 0.0 or float(b.get("hop", 0.0)) > 0.0:
			busy = true
	if alive == 0:
		gone = true
	# (birds sitting still on the ground are where they were last written; one more
	# write after the last of them moved, to leave its hop or peck finished)
	if busy or _was_busy:
		_write(delta)
	_was_busy = busy


func _take_off(b: Dictionary, rider: Vector3) -> void:
	var away := Vector3(b.pos.x - rider.x, 0.0, b.pos.z - rider.z).normalized()
	var dir := (away + away_dir * 0.8 + Vector3(_rng.randf_range(-0.4, 0.4), 0.0, _rng.randf_range(-0.4, 0.4))).normalized()
	var spd: float = {"songbird": 7.0, "crow": 9.0, "duck": 11.0}.get(species, 8.0)
	b.vel = dir * spd + Vector3.UP * spd * 0.5
	b.top = float(b.pos.y) + {"songbird": _rng.randf_range(4.0, 9.0), "crow": _rng.randf_range(10.0, 20.0), "duck": _rng.randf_range(3.0, 6.0)}.get(species, 8.0)
	b.mode = "fly"


func _write(_delta: float) -> void:
	for i in _birds.size():
		var b: Dictionary = _birds[i]
		if b.mode == "gone":
			_mm.set_instance_transform(i, Transform3D(Basis().scaled(Vector3.ZERO), Vector3.ZERO))
			continue
		var flying: bool = b.mode == "fly"
		var bank := 0.0
		var pitch := 0.0
		if flying:
			var v: Vector3 = b.vel
			pitch = -atan2(v.y, Vector2(v.x, v.z).length()) * 0.6
			if kind == "soar":
				bank = -0.35
		elif float(b.get("peck", 0.0)) > 0.0:
			pitch = 0.7 * sin(PI * float(b.peck) / 0.25)
		var rot := Basis(Vector3.UP, float(b.yaw)) * Basis(Vector3.RIGHT, pitch) * Basis(Vector3.FORWARD, bank)
		var p: Vector3 = b.pos
		if float(b.get("hop", 0.0)) > 0.0:
			p.y += 0.06 * sin(PI * float(b.hop) / 0.18)
		_mm.set_instance_transform(i, Transform3D(rot, p))
		var amp := 0.0
		var spread := 0.0
		var glide := 0.0
		if flying:
			spread = 1.0
			amp = 0.95 * float(b.get("flap", 1.0))
			glide = 0.12 if kind == "soar" else 0.05
		_mm.set_instance_custom_data(i, Color(float(b.phase), spread, amp, glide))


## A bird's mesh, its wings marked for the shader; +z forward, y up, feet at 0.
static func mesh(sp_id: String) -> ArrayMesh:
	if _meshes.has(sp_id):
		return _meshes[sp_id]
	var s: Dictionary = SHAPES[sp_id]
	var L := float(s.len)
	var span := float(s.span)
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var c := PackedColorArray()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var idx := PackedInt32Array()
	var R := L * 0.2
	var y0 := R * 1.1
	var add := func(p: Vector3, nrm: Vector3, col: Color, sh: float, wing: float, k: float) -> void:
		v.append(p)
		n.append(nrm)
		c.append(col.srgb_to_linear())
		uv.append(Vector2(sh, 0.0))
		uv2.append(Vector2(k, wing))
	# Body: an egg along z with the head at the front.
	var rings := 8
	var sides := 8
	var first := v.size()
	for i in rings + 1:
		var t := float(i) / rings
		var e := pow(sin(PI * clampf(t * 0.96 + 0.02, 0.0, 1.0)), 0.6)
		var r := R * e * lerpf(0.75, 1.0, t)
		var z := lerpf(-L * 0.45, L * 0.3, t)
		for k in sides + 1:
			var a := TAU * k / sides
			var dir := Vector3(cos(a), sin(a), 0.0)
			var col: Color = (s.back as Color).lerp(s.belly, smoothstep(0.1, -0.6, dir.y))
			add.call(Vector3(dir.x * r, y0 + dir.y * r * 0.9, z), dir, col, 0.0, 0.0, 0.0)
	for i in rings:
		for k in sides:
			var a0 := first + i * (sides + 1) + k
			var a1 := a0 + sides + 1
			idx.append_array([a0, a0 + 1, a1, a0 + 1, a1 + 1, a1])
	# Head (on a neck for geese), beak.
	var neck := float(s.neck)
	var hc := Vector3(0.0, y0 + R * 0.55 + neck * 0.8, L * 0.32 + neck * 0.5)
	if neck > 0.0:
		_tube(v, n, c, uv, uv2, idx, Vector3(0.0, y0 + R * 0.3, L * 0.22), hc, R * 0.35, s.head)
	var hr := R * (0.62 if sp_id != "songbird" else 0.75)
	_ball(v, n, c, uv, uv2, idx, hc, hr, s.head)
	_tube(v, n, c, uv, uv2, idx, hc + Vector3(0.0, -hr * 0.1, hr * 0.7), hc + Vector3(0.0, -hr * 0.2, hr * (2.2 if sp_id == "duck" else 1.7)), hr * 0.35, s.beak)
	if sp_id == "geese":
		_ball(v, n, c, uv, uv2, idx, hc + Vector3(0.0, -hr * 0.2, 0.0), hr * 0.85, Color(0.9, 0.9, 0.88))   # the white chinstrap
		_ball(v, n, c, uv, uv2, idx, hc + Vector3(0.0, hr * 0.15, hr * 0.15), hr * 0.88, s.head)
	# Legs: two thin shanks down to the ground (tucked out of sight in flight by the body).
	var leg_col := Color(0.3, 0.26, 0.22) if sp_id != "duck" else Color(0.9, 0.55, 0.15)
	for side in [-1.0, 1.0]:
		_tube(v, n, c, uv, uv2, idx, Vector3(side * R * 0.3, y0 - R * 0.5, -L * 0.02), Vector3(side * R * 0.35, 0.0, L * 0.02), R * 0.09, leg_col)
	# Tail: a fan behind.
	var tail_col: Color = s.get("tail", s.back)
	var tb := v.size()
	var tz := -L * 0.42
	var tw := L * 0.16
	add.call(Vector3(0.0, y0 + R * 0.1, tz + L * 0.1), Vector3.UP, tail_col, 0.0, 0.0, 0.0)
	add.call(Vector3(-tw, y0 + R * 0.05, tz - L * 0.3), Vector3.UP, tail_col, 0.0, 0.0, 0.0)
	add.call(Vector3(tw, y0 + R * 0.05, tz - L * 0.3), Vector3.UP, tail_col, 0.0, 0.0, 0.0)
	idx.append_array([tb, tb + 1, tb + 2])
	# Wings: a strip each side from the shoulder out, broad at the arm, tapering to the tip.
	var shx := R * 0.7
	var half := span * 0.5 - shx
	var chord := L * 0.42
	for side in [-1.0, 1.0]:
		var wb := v.size()
		var steps := 5
		for i in steps + 1:
			var k := float(i) / steps
			var x: float = side * (shx + half * k)
			var ch := chord * lerpf(1.0, 0.35, k * k)
			var zc := L * 0.05 - k * k * L * 0.12              # swept a little back toward the tip
			var col: Color = (s.wing as Color).darkened(0.25 * smoothstep(0.6, 1.0, k))
			add.call(Vector3(x, y0 + R * 0.4, zc + ch * 0.45), Vector3.UP, col, shx, 1.0, k)
			add.call(Vector3(x, y0 + R * 0.4, zc - ch * 0.55), Vector3.UP, col, shx, 1.0, k)
		for i in steps:
			var a0 := wb + i * 2
			idx.append_array([a0, a0 + 2, a0 + 1, a0 + 1, a0 + 2, a0 + 3])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = v
	arr[Mesh.ARRAY_NORMAL] = n
	arr[Mesh.ARRAY_COLOR] = c
	arr[Mesh.ARRAY_TEX_UV] = uv
	arr[Mesh.ARRAY_TEX_UV2] = uv2
	arr[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	m.surface_set_material(0, material())
	_meshes[sp_id] = m
	return m


static func _ball(v: PackedVector3Array, n: PackedVector3Array, c: PackedColorArray, uv: PackedVector2Array, uv2: PackedVector2Array,
		idx: PackedInt32Array, o: Vector3, r: float, col: Color) -> void:
	var first := v.size()
	for i in 5:
		for k in 9:
			var th := PI * i / 4.0
			var ph := TAU * k / 8.0
			var d := Vector3(sin(th) * cos(ph), cos(th), sin(th) * sin(ph))
			v.append(o + d * r)
			n.append(d)
			c.append(col.srgb_to_linear())
			uv.append(Vector2.ZERO)
			uv2.append(Vector2.ZERO)
	for i in 4:
		for k in 8:
			var a0 := first + i * 9 + k
			idx.append_array([a0, a0 + 9, a0 + 1, a0 + 1, a0 + 9, a0 + 10])


static func _tube(v: PackedVector3Array, n: PackedVector3Array, c: PackedColorArray, uv: PackedVector2Array, uv2: PackedVector2Array,
		idx: PackedInt32Array, a: Vector3, b: Vector3, r: float, col: Color) -> void:
	var first := v.size()
	var tg := (b - a).normalized()
	var side := tg.cross(Vector3.UP if absf(tg.y) < 0.9 else Vector3.RIGHT).normalized()
	var up := side.cross(tg)
	for i in 2:
		var p := a if i == 0 else b
		var rr := r if i == 0 else r * 0.25
		for k in 7:
			var ang := TAU * k / 6.0
			var d := side * cos(ang) + up * sin(ang)
			v.append(p + d * rr)
			n.append(d)
			c.append(col.srgb_to_linear())
			uv.append(Vector2.ZERO)
			uv2.append(Vector2.ZERO)
	for k in 6:
		idx.append_array([first + k, first + 7 + k, first + k + 1, first + k + 1, first + 7 + k, first + 8 + k])
