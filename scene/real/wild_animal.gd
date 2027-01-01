class_name WildAnimal
extends Node3D
## One four-legged animal (R44): its body from AnimalGen on a code-built
## skeleton, its legs walking, trotting, bounding or hopping with every foot
## planted on the ground until it lifts (two-bone IK from hip to ankle), its
## head, ears and tail easing between poses, and what it does about a rider:
## graze or potter about, look up, walk off, bolt. A deer may cross the trail.
## Written afresh in the manner of forest-walk's deer. It lives under Wildlife,
## at the world origin, so its position is its place in the world.

enum State { IDLE, ALERT, MOVE_OFF, FLEE, CROSS }

const SWING := 1.3                ## how far a hind foot tips forward with its leg
const ROUND := 1.1                ## how wide a lifted hock passes the belly, of its half width
const FOLD := 0.72               ## how short a running leg folds, of its length to the ankle

## Gaits: when each leg (fore left, fore right, hind left, hind right) lifts in
## the cycle, the share of it a foot is down, how high it lifts and how far a
## cycle carries the animal (leg lengths), body bob (leg lengths) and whether
## the body arcs up off the ground (a bound or a hop).
const GAITS := {
	"walk": {"off": [0.25, 0.75, 0.0, 0.5], "duty": 0.62, "lift": 0.1, "stride": 1.5, "bob": 0.012, "hump": false},
	"trot": {"off": [0.0, 0.5, 0.5, 0.0], "duty": 0.45, "lift": 0.16, "stride": 2.6, "bob": 0.025, "hump": false},
	"bound": {"off": [0.45, 0.55, 0.0, 0.1], "duty": 0.3, "lift": 0.24, "stride": 4.6, "bob": 0.16, "hump": true},
	"hop": {"off": [0.3, 0.34, 0.0, 0.03], "duty": 0.32, "lift": 0.3, "stride": 3.6, "bob": 0.2, "hump": true},
}

const TURNS := {"fox": 1.1, "rabbit": 0.85, "raccoon": 0.85}      ## rad

## Each species' pace (m/s): pottering, leaving, fleeing; the gaits for leaving
## and fleeing; how fast it turns (rad/s); its idle doings with weights; "reach":
## how long its strides are for its legs.
const MOVES := {
	"deer": {"walk": 0.9, "away": 1.5, "flee": 8.0, "away_gait": "walk", "flee_gait": "bound", "turn": 2.2,
		"idle": {"graze": 5.0, "look": 2.0, "step": 1.5}},
	"fox": {"walk": 1.4, "away": 3.0, "flee": 6.5, "away_gait": "trot", "flee_gait": "bound", "turn": 3.0,
		"idle": {"trot": 4.0, "look": 1.5, "pounce": 1.0, "sniff": 1.5}},
	"rabbit": {"walk": 0.8, "away": 2.2, "flee": 5.5, "away_gait": "hop", "flee_gait": "hop", "turn": 6.0, "reach": 1.5,
		"idle": {"graze": 5.0, "look": 2.0, "hop": 1.5}},
	"raccoon": {"walk": 0.5, "away": 0.9, "flee": 2.4, "away_gait": "walk", "flee_gait": "trot", "turn": 2.0, "reach": 0.72,
		"idle": {"forage": 5.0, "step": 3.0, "look": 1.0}},
}

## Head carriage: [neck pitch above level, head pitch] in radians.
const POSES := {"graze": [-1.0, -0.9], "stand": [0.0, -0.2], "alert": [0.35, 0.05], "run": [-0.25, -0.15], "sniff": [-0.85, -0.75]}
## How far a fitted hunter lets its shoulders down to get its nose to the ground: a tilt (rad) and a drop (of its leg).
const BOW := {"fox": Vector2(0.38, 0.17), "raccoon": Vector2(0.34, 0.12)}

const SPINE_BEND := [0.36, 0.53, 0.7, 0.91, 1.0]    ## how much of the neck's pitch each part of its spine takes
const SPINE_TURN := [0.17, 0.33, 0.5, 0.67, 0.83]   ## and of a turn of the head
const STRAIGHT := 0.985            ## a leg at full reach still has a little bend in it

static var _skins: Dictionary = {}       ## species -> Skin: the binds are the same for every one of a kind

var species := ""
var state := State.IDLE
var owed := 0.0                    ## seconds not yet stepped (Wildlife steps a far, slow one every few frames)
var gone := false                  ## fled out of sight: the manager may remove it
var group := 0                     ## which encounter it belongs to
var terrain: TerrainStreamer
var away_dir := Vector3.RIGHT      ## the way from the trail out into its land (it leaves this way)
var yaw := 0.0
var speed := 0.0
var gait := "walk"

var _sh: Dictionary
var _mv: Dictionary
var _skel: Skeleton3D
var _mesh: MeshInstance3D
var _rng := RandomNumberGenerator.new()
var _want_yaw := 0.0
var _want_speed := 0.0
var _timer := 0.0
var _action := "graze"
var _phase := 0.0
var _feet: Array[Vector3] = []
var _sw_from: Array[Vector3] = []
var _sw_to: Array[Vector3] = []
var _sw_t := PackedFloat32Array()        ## -1: planted; else 0..1 through a step
var _sw_rate := PackedFloat32Array()     ## steps a second when stepping on the spot
var _turn := 1.3                         ## how far round it looks (a short thick neck turns less)
var _neck := Vector2.ZERO                ## pitch, yaw (eased)
var _head := 0.0
var _tail := -0.6
var _sway := Vector2.ZERO                ## a long tail swinging: its root, then its tip following
var _sway_t := 0.0
var _ears := Vector2.ZERO
var _ear_flick := 0.0
var _crouch := 0.0
var _leap := 0.0                         ## a pounce's arc, 0..1
var _cross_to := Vector3.ZERO
var _fled := 0.0
var _calm := 0.0
var _water_check := 0.0
var _leg := 1.0
var _last_d := INF
var _k := 1.0                            ## its size (a fawn or kit is smaller)
var _foot_m: Array[Vector3] = []         ## the feet in its own space (kept: _pose runs every frame)
var _wide := PackedFloat32Array([0.0, 0.0, 0.0, 0.0])   ## how far each leg is held out to pass the belly
var _since := 0.0                ## the last step's time
var _g: Dictionary = {}          ## the gait it moves by now, easing over to the one asked for
var _go := -1.0                  ## 1 on the move, 0 standing, eased between
var _drift: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]   ## what is left of a foot's jump, easing away
var _curl := PackedFloat32Array([0.0, 0.0, 0.0, 0.0])
var _ground_sent := NAN                  ## the last `ground_y` handed to the shader
var _rest_at := Vector3.INF              ## where it stood, and how turned, when every foot was last found under its hip
var _rest_yaw := NAN


## Build it standing at pos facing yaw0 (variant "buck" for antlers; size < 1 for young).
func setup(sp_id: String, variant: String, biome: String, t: TerrainStreamer, pos: Vector3, yaw0: float, away: Vector3, size := 1.0, seed_value := 0) -> void:
	species = sp_id
	terrain = t
	away_dir = Vector3(away.x, 0.0, away.z).normalized()
	_rng.seed = seed_value
	_sh = AnimalGen.shape(sp_id)
	_mv = MOVES[sp_id]
	_leg = float(_sh.leg_len)
	_k = size
	scale = Vector3.ONE * size
	yaw = yaw0
	_want_yaw = yaw0
	_skel = Skeleton3D.new()
	for i in AnimalGen.BONES:
		_skel.add_bone("b%d" % i)
	add_child(_skel)
	_mesh = MeshInstance3D.new()
	_mesh.mesh = AnimalGen.mesh(sp_id, variant, biome)
	_mesh.skin = _skin(sp_id)
	_skel.add_child(_mesh)
	_mesh.skeleton = NodePath("..")
	var reach := float(_sh.len) + float(_sh.tail[0]) + float(_sh.neck[0]) + float(_sh.head[0])
	var tone := _rng.randf_range(0.88, 1.1)
	var tint := Vector3(tone, tone * _rng.randf_range(0.97, 1.03), tone * _rng.randf_range(0.95, 1.04))
	_mesh.custom_aabb = AABB(Vector3(-reach, -0.2, -reach), Vector3(reach * 2.0, float(_sh.hip) + 1.2, reach * 2.0))
	_mesh.set_instance_shader_parameter("tint", tint)
	_place(pos)
	for i in AnimalGen.LEGS:
		var f := _rest_foot(i, position, yaw)
		_feet.append(f)
		_sw_from.append(f)
		_sw_to.append(f)
	_sw_t.resize(AnimalGen.LEGS)
	_sw_t.fill(-1.0)
	_sw_rate.resize(AnimalGen.LEGS)
	_sw_rate.fill(4.0)
	_choose_idle()
	_turn = float(TURNS.get(species, 1.3))
	_neck = Vector2(float(POSES.graze[0]) if _action in ["graze", "forage"] else 0.0, 0.0)
	_pose()


## One skin a kind (and one for its grazing self), shared by every animal of it.
static func _skin(sp_id: String) -> Skin:
	if not _skins.has(sp_id):
		var skin := Skin.new()
		var binds := AnimalGen.binds(sp_id)    # identity: a code-built part's vertices are in its bone's own space
		for i in AnimalGen.BONES:
			skin.add_bind(i, binds[i])
		_skins[sp_id] = skin
	return _skins[sp_id]


## A deer bursting across the trail: from where it stands to `to` on the far side.
func cross(to: Vector3) -> void:
	state = State.CROSS
	_cross_to = to


func _place(pos: Vector3) -> void:
	position = Vector3(pos.x, terrain.surface(pos.x, pos.z), pos.z)
	rotation = Vector3(0.0, yaw, 0.0)


## Where leg i's foot rests (world) with the body at origin facing yaw.
func _rest_foot(i: int, origin: Vector3, y: float) -> Vector3:
	var hip: Vector3 = (_sh.hips as Array)[i]
	var at := Vector3(hip.x * 0.9, 0.0, hip.z + float(_sh.len) * 0.03)
	if _sh.has("feet"):
		var f: Vector2 = (_sh.feet as Array)[i]     # a fitted model's feet where it stands
		at = Vector3(f.x, 0.0, f.y)
	var p := origin + Basis(Vector3.UP, y) * (at * _k)
	return Vector3(p.x, terrain.surface(p.x, p.z), p.z)


# --- behaviour ----------------------------------------------------------------

func step(delta: float, rider: Vector3, rider_moving: bool) -> void:
	var to_rider := Vector3(rider.x - position.x, 0.0, rider.z - position.z)
	var d := to_rider.length()
	var sp: Dictionary = WildSpecies.SPECIES[species]
	_timer -= delta
	var noticed := rider_moving and d < float(sp.notice)
	# How fast the rider is closing in: something coming on fast is fled from sooner.
	var closing := 0.0
	if _last_d < INF and delta > 0.0:
		closing = maxf((_last_d - d) / delta, 0.0)
	_last_d = d
	var bolt := float(sp.bolt) + closing * 1.6
	match state:
		State.IDLE:
			_idle(delta)
			if noticed:
				state = State.ALERT
				_calm = 0.0
				_timer = _rng.randf_range(0.8, 2.5)
				_want_speed = 0.0
		State.ALERT:
			_want_speed = 0.0
			_crouch = move_toward(_crouch, 0.08 if species == "rabbit" else 0.0, delta * 0.3)
			# It stands and watches until the rider is near (a wary fox slips away sooner).
			var leave := float(sp.move_off) * (1.3 if species == "fox" and _timer < 0.0 else 1.0)
			if rider_moving and d < bolt:
				state = State.FLEE
				_fled = 0.0
			elif rider_moving and d < leave:
				state = State.MOVE_OFF
			elif d > float(sp.notice) * 1.3 or not rider_moving:
				_calm += delta
				if _calm > 4.0:
					_calm = 0.0
					state = State.IDLE
					_choose_idle()
			else:
				_calm = 0.0          # (only an unbroken quiet spell settles it)
		State.MOVE_OFF:
			_flee_heading(rider, 0.6)
			_want_speed = float(_mv.away)
			gait = str(_mv.away_gait)
			if d < bolt:
				state = State.FLEE
				_fled = 0.0
			elif d > float(sp.move_off) * 1.8:
				state = State.ALERT
				_calm = 0.0
				_timer = 3.0
		State.FLEE:
			_flee_heading(rider, 1.0)
			_want_speed = float(_mv.flee)
			gait = str(_mv.flee_gait)
			_fled += speed * delta
			if species == "rabbit" and _timer < 0.0:
				_want_yaw += _rng.randf_range(-0.7, 0.7)     # zig and zag
				_timer = _rng.randf_range(0.35, 0.7)
			if _fled > 45.0 and d > float(sp.notice) * 1.1:
				if species == "deer":
					state = State.ALERT                      # stops and looks back
					_calm = 0.0
					_timer = 4.0
				else:
					gone = true
			if d > 140.0:
				gone = true
		State.CROSS:
			var to := _cross_to - position
			to.y = 0.0
			_want_yaw = atan2(to.x, to.z)
			_want_speed = float(_mv.flee)
			gait = str(_mv.flee_gait)
			if to.length() < 2.0:
				state = State.FLEE
				_fled = 0.0
				away_dir = Vector3(sin(yaw), 0.0, cos(yaw))
	_move(delta)
	_animate(delta, rider, d)
	_pose()


func _choose_idle() -> void:
	var w: Dictionary = _mv.idle
	var total := 0.0
	for k in w:
		total += float(w[k])
	var r := _rng.randf() * total
	for k in w:
		r -= float(w[k])
		if r <= 0.0:
			_action = k
			break
	_timer = {"graze": _rng.randf_range(3.0, 8.0), "forage": _rng.randf_range(3.0, 7.0), "look": _rng.randf_range(1.0, 3.0),
		"step": _rng.randf_range(1.0, 2.5), "trot": _rng.randf_range(2.0, 6.0), "pounce": 2.2, "sniff": _rng.randf_range(1.5, 3.0),
		"hop": _rng.randf_range(0.6, 1.2)}.get(_action, 2.0)
	if _action in ["step", "trot", "hop"]:
		# Potter about, but stay out in its land (never onto the trail).
		_want_yaw = yaw + _rng.randf_range(-1.2, 1.2)
		var f := Vector3(sin(_want_yaw), 0.0, cos(_want_yaw))
		if f.dot(away_dir) < -0.2:
			_want_yaw = atan2(away_dir.x, away_dir.z) + _rng.randf_range(-0.8, 0.8)


func _idle(delta: float) -> void:
	match _action:
		"step", "hop":
			_want_speed = float(_mv.walk)
			gait = "hop" if species == "rabbit" else "walk"
		"trot":
			_want_speed = float(_mv.walk)
			gait = "trot"
		"forage":
			_want_speed = float(_mv.walk) * 0.5
			gait = "walk"
		"pounce":
			_want_speed = 0.0
			# Crouch, spring in an arc onto the mouse, nose in the grass.
			if _timer < 1.7 and _timer > 1.3 and (speed > 0.05 or not _settled()):
				_timer = 1.7                      # (not before its feet are under it)
			var t := 2.2 - _timer
			_crouch = 0.09 * smoothstep(0.0, 0.6, t) * (1.0 - smoothstep(0.9, 1.0, t))
			_leap = clampf((t - 0.9) / 0.45, 0.0, 1.0) if t < 1.6 else 0.0
			if t > 0.9 and t < 1.35:
				var leapt := Vector3(sin(yaw), 0.0, cos(yaw)) * 2.6 * delta
				position += leapt
				for i in AnimalGen.LEGS:             # all four feet are off the ground and come along
					_feet[i] += leapt
					_sw_from[i] += leapt
					_sw_to[i] += leapt
		_:
			_want_speed = 0.0
	if _timer < 0.0:
		_crouch = 0.0
		_leap = 0.0
		_choose_idle()


## Head away from the rider and out from the trail; round water.
func _flee_heading(rider: Vector3, urgency: float) -> void:
	var away := Vector3(position.x - rider.x, 0.0, position.z - rider.z).normalized()
	var dir := (away * (0.6 + 0.4 * urgency) + away_dir * 0.9).normalized()
	var target := atan2(dir.x, dir.z)
	if species == "rabbit" and state == State.FLEE:
		target = _want_yaw if absf(angle_difference(_want_yaw, target)) < 0.8 else target
	_want_yaw = target


func _move(delta: float) -> void:
	# Turn, then go, no faster than the turn allows (a sharp turn slows it).
	var dy := angle_difference(yaw, _want_yaw)
	yaw += clampf(dy, -float(_mv.turn) * delta, float(_mv.turn) * delta)
	var accel := 6.0 if state in [State.FLEE, State.CROSS] else (2.0 if _want_speed > speed else maxf(2.0, speed * 0.9))
	speed = move_toward(speed, _want_speed * (1.0 - 0.5 * clampf(absf(dy) - 0.6, 0.0, 1.0)), accel * delta)
	if speed > 0.01:
		var fwd := Vector3(sin(yaw), 0.0, cos(yaw))
		_water_check -= delta
		if _water_check <= 0.0:
			_water_check = 0.4
			var probe := position + fwd * maxf(3.0, speed * 0.8)
			if bool(terrain.cover_at(probe.x, probe.z).get("wet", false)):
				_want_yaw = yaw + PI * 0.6 * (1.0 if _rng.randf() < 0.5 else -1.0)
				speed *= 0.5
		_place(position + fwd * speed * delta)
	else:
		rotation = Vector3(0.0, yaw, 0.0)


# --- the body -----------------------------------------------------------------

func _animate(delta: float, rider: Vector3, d: float) -> void:
	# Head carriage for what it is doing.
	var pose := "stand"
	match state:
		State.IDLE:
			pose = "graze" if _action in ["graze", "forage"] else ("sniff" if _action in ["sniff", "pounce"] else "stand")
		State.ALERT:
			pose = "alert"
		State.MOVE_OFF:
			pose = "stand"
		State.FLEE, State.CROSS:
			pose = "run"
	if pose in ["graze", "sniff"] and speed > float(_mv.walk) * 1.3:
		pose = "stand"                   # (its head goes down once it has pulled up)
	var target: Array = POSES[pose]
	var look := 0.0
	if state == State.ALERT or (state == State.MOVE_OFF and d < 40.0):
		var to := rider - position
		look = clampf(angle_difference(yaw, atan2(to.x, to.z)), -_turn, _turn)
	var rate := 3.0 if state in [State.ALERT, State.FLEE] else 1.6
	var up := float(_sh.get("graze_up", _sh.neck_up)) if pose in ["graze", "sniff"] else float(_sh.neck_up)
	_neck.x = lerpf(_neck.x, minf(float(target[0]) + up, 1.6), 1.0 - exp(-rate * delta))
	_neck.y = lerpf(_neck.y, look, 1.0 - exp(-rate * delta))
	_head = lerpf(_head, _head_for(pose, minf(float(target[0]) + up, 1.6)), 1.0 - exp(-rate * delta))
	# Tail: a deer flags its white tail when it runs; a fox's streams out behind.
	var tail_want := -0.9
	if species == "deer" and state in [State.FLEE, State.CROSS]:
		tail_want = 1.1
	elif species == "fox":
		tail_want = -0.35 if speed > 2.0 else -0.75
	elif species == "rabbit":
		tail_want = 0.5
	_tail = lerpf(_tail, tail_want, 1.0 - exp(-4.0 * delta))
	if _sh.has("sway"):
		_sway_t += delta * (1.1 + speed * 1.6)
		var swing := float(_sh.sway) * (0.45 if state == State.ALERT else 1.0)
		_sway = Vector2(sin(_sway_t) * swing, sin(_sway_t - 1.1) * swing * 1.4)
	# Ears: pricked when alert, flicking now and then otherwise.
	_ear_flick -= delta
	if _ear_flick <= 0.0 and state == State.IDLE:
		_ear_flick = _rng.randf_range(1.5, 5.0)
		_ears = Vector2(_rng.randf_range(-0.6, 0.6), _rng.randf_range(-0.6, 0.6))
	_ears = _ears.lerp(Vector2.ZERO, 1.0 - exp(-3.0 * delta))
	# A pounce or a crouch broken off is finished, not dropped (nor held in mid-air).
	var pouncing := state == State.IDLE and _action == "pounce"
	if _leap > 0.0 and not pouncing:
		_leap += delta / 0.45
		if _leap >= 1.0:
			_leap = 0.0
	if not pouncing and state != State.ALERT:
		_crouch = move_toward(_crouch, 0.0, delta * 0.4)
	_step_feet(delta)


## The gait for how fast it is really going: it breaks into a run, and slows out
## of one, through the gait between.
func _pace() -> String:
	var fast := str(_mv.flee_gait)
	var middle := (float(_mv.away) + float(_mv.flee)) * 0.4
	if gait == fast and speed < middle:
		return str(_mv.away_gait)
	if gait != fast and speed > middle:
		return fast
	return gait


func _ease_gait(delta: float) -> void:
	var to: Dictionary = GAITS[_pace()]
	if _g.is_empty():
		_g = {"off": (to.off as Array).duplicate(), "hump": 1.0 if bool(to.hump) else 0.0}
		for k in ["duty", "lift", "stride", "bob"]:
			_g[k] = float(to[k])
		return
	var by := 1.0 - exp(-7.0 * delta)
	for k in ["duty", "lift", "stride", "bob"]:
		_g[k] = lerpf(float(_g[k]), float(to[k]), by)
	_g.hump = lerpf(float(_g.hump), 1.0 if bool(to.hump) else 0.0, by)
	for i in AnimalGen.LEGS:
		var d := fposmod(float(to.off[i]) - float(_g.off[i]) + 0.5, 1.0) - 0.5
		_g.off[i] = float(_g.off[i]) + clampf(d * by, -0.9 * delta, 0.9 * delta)      # (faster and a leg skips half its step)


func _step_feet(delta: float) -> void:
	_since = delta
	_ease_gait(delta)
	var g := _g
	var was: Array[Vector3] = []
	var air: Array[bool] = []
	for i in AnimalGen.LEGS:
		was.append(_feet[i] + _drift[i])
		air.append(_sw_t[i] >= 0.0)
	# (pulled up, it is still moving until its feet are all back under it)
	var go := 1.0 if speed > 0.05 or _leap > 0.0 or not _settled() else 0.0
	_go = go if _go < 0.0 else move_toward(_go, go, delta * (15.0 if go > _go else 5.0))
	var stride := float(g.stride) * _leg * _k * float(_mv.get("reach", 1.0))
	var fwd := Vector3(sin(yaw), 0.0, cos(yaw))
	if speed > 0.05:
		_rest_yaw = NAN                  # (once it stops, its feet are to be looked at)
		var prev := _phase
		_phase = fposmod(_phase + delta * speed / stride, 1.0)
		var duty := float(g.duty)
		for i in AnimalGen.LEGS:
			var off := float((g.off as Array)[i])
			var p0 := fposmod(prev + off, 1.0)
			var p1 := fposmod(_phase + off, 1.0)
			if p1 >= duty:
				if _sw_t[i] < 0.0 or p0 < duty and p1 >= duty:
					if _sw_t[i] < 0.0:
						# Lifts: aims to land ahead of where its hip will be.
						var dur := (1.0 - duty) * stride / speed
						var ahead := position + fwd * speed * dur
						_sw_from[i] = _feet[i]
						_sw_to[i] = _rest_foot(i, ahead, yaw) + fwd * stride * duty * 0.5
						_sw_to[i].y = terrain.surface(_sw_to[i].x, _sw_to[i].z)
				_sw_t[i] = (p1 - duty) / (1.0 - duty)
			elif _sw_t[i] >= 0.0:
				_feet[i] = _sw_to[i]
				_sw_t[i] = -1.0
	else:
		# Standing: a foot left out of place steps back under its hip, one at a time.
		var stepping := false
		for i in AnimalGen.LEGS:
			if _sw_t[i] >= 0.0:
				_sw_t[i] += delta * _sw_rate[i]
				stepping = true
				if _sw_t[i] >= 1.0:
					_feet[i] = _sw_to[i]
					_sw_t[i] = -1.0
		# (not looked at again until it moves or turns: four heights of the land a frame otherwise)
		if not stepping and not (position == _rest_at and yaw == _rest_yaw):
			_rest_at = position
			_rest_yaw = yaw
			for i in AnimalGen.LEGS:
				var rest := _rest_foot(i, position, yaw)
				if _feet[i].distance_to(rest) > 0.12 * _leg * _k:
					_sw_from[i] = _feet[i]
					_sw_to[i] = rest
					_sw_t[i] = 0.0
					_sw_rate[i] = 4.0
					_rest_yaw = NAN          # one at a time: look again once this one is down
					break
	for i in AnimalGen.LEGS:
		if _sw_t[i] >= 0.0:
			var t := clampf(_sw_t[i], 0.0, 1.0)
			var lift := float(g.lift) * _leg * _k * sin(PI * t)
			_feet[i] = _sw_from[i].lerp(_sw_to[i], smoothstep(0.0, 1.0, t)) + Vector3.UP * lift
	# A foot that lifts or lands early, its gait changing under it, eases to where it should be.
	for i in AnimalGen.LEGS:
		_drift[i] *= exp(-14.0 * delta)
		if air[i] != (_sw_t[i] >= 0.0):
			_drift[i] = was[i] - _feet[i]


## Set every bone from the feet and the head carriage.
func _pose() -> void:
	var inv := transform.affine_inverse()
	if _g.is_empty():
		_ease_gait(0.0)
	var g := _g
	var hump := float(g.hump)
	var R := float(_sh.r)
	var foot_m := _foot_m
	foot_m.resize(AnimalGen.LEGS)
	var fore_y := 0.0
	var hind_y := 0.0
	for i in AnimalGen.LEGS:
		var f := inv * (_feet[i] + _drift[i])
		foot_m[i] = f
		if i < 2:
			fore_y += f.y * 0.5
		else:
			hind_y += f.y * 0.5
	# Ground under the body (from the planted feet), the body's bob or arc.
	var ground := (fore_y + hind_y) * 0.5
	var moving := clampf(speed / maxf(float(_mv.walk), 0.1), 0.0, 1.0)
	var bob := float(g.bob) * _leg * moving
	var arc := lerpf(0.5 + 0.5 * cos(TAU * _phase * 2.0), maxf(sin(TAU * (_phase - 0.15)), 0.0), hump)
	var body_y := float(_sh.hip) + R * AnimalGen.HIP_IN + ground + bob * arc - _crouch + _leap_arc()
	var span := float(_sh.len) * 0.67
	var pitch := clampf(atan2(fore_y - hind_y, span), -0.35, 0.35)
	pitch += 0.18 * sin(TAU * (_phase - 0.05)) * hump * smoothstep(0.3, 1.2, speed)
	if _leap > 0.0:
		pitch += 0.5 * sin(TAU * _leap)                   # a pounce: up, over and nose first into the grass
	if _sh.has("squat"):
		var sit := smoothstep(0.7, 0.1, speed)            # settled on its haunches
		pitch += 0.12 * sit
		body_y -= float(_sh.squat) * sit
	elif species == "rabbit" and not _sh.has("feet"):
		pitch += 0.22 * smoothstep(0.7, 0.1, speed)       # sitting up at the front
	if _sh.has("sway") or BOW.has(species):
		# A short-necked hunter puts its nose to the ground by letting its shoulders down.
		var low := smoothstep(0.15, 0.9, float(_sh.neck_up) - _neck.x)
		var bow: Vector2 = BOW.get(species, Vector2(0.26, 0.06))
		pitch -= bow.x * low
		body_y -= bow.y * _leg * low
	var tb := Transform3D(Basis(Vector3.RIGHT, -pitch), Vector3(0.0, body_y, 0.0))
	_bone(AnimalGen.BODY, tb)
	# Legs: two-bone IK from hip to ankle; the foot bone from ankle to toe.
	for i in AnimalGen.LEGS:
		var lens: Array = _sh.fore if i < 2 else _sh.hind
		var hip := tb * ((_sh.hips as Array)[i] as Vector3)
		var lift := clampf(_sw_t[i], 0.0, 1.0) if _sw_t[i] >= 0.0 else 0.0
		_curl[i] = lerpf(_curl[i], sin(PI * lift) * (1.1 if i < 2 else 0.6), 1.0 - exp(-_since * 40.0))
		var curl := _curl[i]
		var fa := (float((_sh.foot_angles as Array)[i]) if _sh.has("foot_angles") else float(_sh.foot_angle)) - curl
		var fdir := Vector3(0.0, -cos(fa), sin(fa))
		var toe: Vector3 = foot_m[i]
		if _leap > 0.0:
			# A pounce: the hind legs push off and trail, the forelegs tuck, then reach
			# down and land first.
			var off := smoothstep(0.0, 0.25, _leap) if i < 2 else smoothstep(0.1, 0.4, _leap)
			off *= 1.0 - (smoothstep(0.75, 0.95, _leap) if i < 2 else smoothstep(0.82, 1.0, _leap))
			var l := float(lens[0]) + float(lens[1]) + float(lens[2])
			var from := Vector3(0.0, -0.62, 0.3) if i < 2 else Vector3(0.0, -0.78, -0.5)
			var to := Vector3(0.0, -0.84, 0.42) if i < 2 else Vector3(0.0, -0.72, 0.02)
			toe = toe.lerp(hip + tb.basis * from.lerp(to, smoothstep(0.25, 0.8, _leap)) * l, off)
			fa -= (0.7 if i < 2 else 0.5) * off
			fdir = Vector3(0.0, -cos(fa), sin(fa))
		# (at once if its foot is out of its reach: bolting, or the land dropping away)
		var go := maxf(_go, clampf((toe.distance_to(hip) / (float(lens[0]) + float(lens[1]) + float(lens[2])) - 1.0) / 0.05, 0.0, 1.0))
		var keep_len := go > 0.0 and _sh.has("feet")      # (the built bodies stand flat-footed, past their legs' reach)
		if keep_len:
			# On the move a leg reaches with its shoulder (or hip) first, then its foot
			# comes along: no part of it is ever drawn longer than it is.
			var whole := (float(lens[0]) + float(lens[1]) + float(lens[2])) * STRAIGHT
			var to := toe - hip
			var over := to.length() - whole
			if over > 0.0:
				hip += to.normalized() * minf(over, _leg * (0.16 if i < 2 else 0.1)) * go
				toe = toe.lerp(hip + (toe - hip).limit_length(whole), go)
			if i > 1:
				# A hind foot brought forward tips with the leg, its hock left behind and
				# low (tipped back, the hock went up into the belly).
				var ahead := atan2(toe.z - hip.z, maxf(hip.y - toe.y, 0.01))
				fa += maxf(ahead, 0.0) * SWING * go
				fdir = Vector3(0.0, -cos(fa), sin(fa))
		foot_m[i] = toe
		var ankle := toe - fdir * float(lens[2])
		if keep_len:
			ankle = ankle.lerp(_ankle(hip, toe, ankle, (float(lens[0]) + float(lens[1])) * STRAIGHT, float(lens[2])), go)
		var pole := Vector3(0.0, 0.0, -1.0) if i < 2 else Vector3(0.0, 0.0, 1.0)
		if keep_len:
			# A leg swung through under the body: not folded up into the belly, and
			# (hind legs) past the outside of the flank.
			var reach := float(lens[0]) + float(lens[1])
			var down := ankle - hip
			if down.length() < reach * FOLD:
				var push := down.normalized() * (reach * FOLD - down.length()) * go
				ankle += push
				toe += push
			# (a hock lifted as high as the belly swings round the outside of it)
			var at := tb.affine_inverse() * ankle
			var out := R * float(_sh.w) * ROUND * smoothstep(1.9, 1.3, -at.y / R)
			var room := 0.0 if i < 2 else maxf(out - absf(at.x), 0.0) * signf(hip.x) * smoothstep(0.0, 0.25 * _leg, absf(at.z - (tb.affine_inverse() * hip).z)) * go
			_wide[i] = lerpf(_wide[i], room, 1.0 - exp(-_since * 30.0))      # (eased, or the leg twitches)
			room = _wide[i]
			ankle.x += room
			ankle = ankle.lerp(hip + (ankle - hip).limit_length(reach * STRAIGHT), go)
			toe.x += room * sin(PI * lift)            # a planted foot stays where it is
			foot_m[i] = toe
			pole = (pole + Vector3(signf(hip.x) * absf(room) / _leg * 5.0, 0.0, 0.0)).normalized()
		var knee := _ik(hip, ankle, float(lens[0]), float(lens[1]), pole)
		var b := AnimalGen.LEG0 + i * 3
		_bone(b, _seg(hip, knee))
		_bone(b + 1, _seg(knee, ankle))
		_bone(b + 2, _seg(ankle, toe))
	# Neck and head.
	var nb := tb * (_sh.neck_at as Vector3)
	var turn := Basis(Vector3.UP, _neck.y)
	var side := turn * Vector3.RIGHT
	var hb: Vector3
	if _sh.has("spine"):
		hb = _pose_spine(tb)
		nb = hb
	elif _sh.has("feet"):
		# A fitted model's neck in two, bending along its length.
		var bend := neck_bend(_neck.x, float(_sh.neck_up))
		var half := float(_sh.neck[0]) * 0.5
		# (turning to look, each part of it takes a share, or its throat tears)
		var d1 := Basis(Vector3.UP, _neck.y * 0.33) * Vector3(0.0, sin(bend.x), cos(bend.x))
		var d2 := Basis(Vector3.UP, _neck.y * 0.67) * Vector3(0.0, sin(bend.y), cos(bend.y))
		_bone(AnimalGen.NECK, _seg_dir(nb, d1, Basis(Vector3.UP, _neck.y * 0.33) * Vector3.RIGHT))
		_bone(AnimalGen.NECK2, _seg_dir(nb + d1 * half, d2, Basis(Vector3.UP, _neck.y * 0.67) * Vector3.RIGHT))
		hb = nb + d1 * half + d2 * half
	else:
		var ndir := turn * Vector3(0.0, sin(_neck.x), cos(_neck.x))
		_bone(AnimalGen.NECK, _seg_dir(nb, ndir, side))
		_bone(AnimalGen.NECK2, _seg_dir(nb, ndir, side))
		hb = nb + ndir * float(_sh.neck[0])
	var hp := _neck.x * 0.35 + _head
	var hdir := turn * Vector3(0.0, sin(hp), cos(hp))
	var th := _seg_dir(hb, hdir, side)
	if _sh.has("spine"):
		th.origin = hb - th.basis * (_sh.skull_at as Vector3)      # (it turns about where the spine ends)
	_bone(AnimalGen.HEAD, th)
	for e in 2:
		var at: Vector3 = (_sh.ear_at as Array)[e]
		var s := 1.0 if e == 0 else -1.0
		var flick := _ears.x if e == 0 else _ears.y
		var up := 0.9 if state == State.ALERT else 0.55
		var edir := th.basis * Vector3(s * 0.55, up, -0.35 + flick * 0.5).normalized()
		_bone(AnimalGen.EAR_L + e, _seg_dir(th * at, edir, th.basis * Vector3(0.0, 0.0, -1.0) * s))
	var tdir := Vector3(0.0, sin(_tail), -cos(_tail))
	var tail_t := _seg_dir(tb * (_sh.tail_at as Vector3), (tb.basis * tdir).rotated(Vector3.UP, _sway.x), Vector3.RIGHT)
	_bone(AnimalGen.TAIL, tail_t)
	var tail_mid := tail_t * Vector3(0.0, 0.0, float(_sh.tail[0]) * 0.5)
	_bone(AnimalGen.TAIL2, _seg_dir(tail_mid, tail_t.basis.z.rotated(Vector3.UP, _sway.y), Vector3.RIGHT))
	var moved := position.y != _ground_sent       # (true the first time: nothing equals NAN)
	_ground_sent = position.y
	if _mesh != null and moved:
		_mesh.set_instance_shader_parameter(&"ground_y", position.y)


## A neck's spine, curved from the shoulders to the skull (Bob, 2027-01-01: a neck in
## two parts folded like a hose by the time a deer's nose was in the grass). Where it ends.
## A deer's has a second line, measured for grazing ("spine_low"): going down, each part
## turns and moves its share of the way there, so its crest opens out and no part of
## it is drawn long.
func _pose_spine(tb: Transform3D) -> Vector3:
	var line: Array = _sh.spine
	var off := _neck.x - float(_sh.neck_up)
	var low: Array = _sh.get("spine_low", line)
	var down := clampf(off / (float(_sh.graze_low) - float(_sh.neck_up)), 0.0, 1.0) if _sh.has("spine_low") else 0.0
	var at := tb * (line[0] as Vector3).lerp(low[0], down)
	for i in AnimalGen.SPINE:
		var part := (line[i + 1] as Vector3) - (line[i] as Vector3)
		var drawn := atan2(part.y, part.z)
		var bend := off * float(SPINE_BEND[i])       # how far this part is turned from how it was drawn
		var on := drawn                              # the way to the next joint, were it not turned,
		var length := part.length()                  # and how far
		if down > 0.0:
			var lying := (low[i + 1] as Vector3) - (low[i] as Vector3)
			var most := float(_sh.spine_bend[i])
			bend = most * down
			on = lerp_angle(drawn, atan2(lying.y, lying.z) - most, down)
			length = lerpf(length, lying.length(), down * down)     # (it reaches last: held out level it is still short)
		var turn := Basis(Vector3.UP, _neck.y * float(SPINE_TURN[i]))
		var joint := _seg_dir(at, turn * Vector3(0.0, sin(drawn + bend), cos(drawn + bend)), turn * Vector3.RIGHT)
		if down > 0.0 and _sh.has("rail_turn"):
			# The skin's own joints, along the front and the crest: each leaves the spine's for its line.
			for k: int in [i, i + AnimalGen.SPINE]:
				var about: Vector3 = _sh.rail_at[k]          # (it turns about its own place on the line)
				var out := Basis(Vector3.RIGHT, -float(_sh.rail_turn[k]) * down)
				_bone(AnimalGen.SPINE0 + k, joint * Transform3D(out, about + (_sh.rail_move[k] as Vector3) * down - out * about))
		else:
			_bone(AnimalGen.SPINE0 + i, joint)
			_bone(AnimalGen.CREST0 + i, joint)
		at += turn * Vector3(0.0, sin(on + bend), cos(on + bend)) * length
	return at


## A two-part neck's pitches (lower, upper) for an overall pitch: away from
## the model's carriage the upper part bends further, so the neck curves.
static func neck_bend(pitch: float, drawn: float) -> Vector2:
	var d := pitch - drawn
	return Vector2(drawn + d * 0.75, maxf(drawn + d * 1.25, -1.3))


## The head's pitch (against the neck's) for a pose. A fitted model holds its
## head as drawn when standing and, grazing, nose down whatever its neck does.
func _head_for(pose: String, neck: float) -> float:
	if not _sh.has("head_rest"):
		return float(POSES[pose][1])
	var drawn := float(_sh.head_rest) + 0.35 * float(_sh.neck_up)
	var grazing := float(_sh.get("graze_head", -1.35))
	var level := drawn
	match pose:
		"graze":
			level = grazing
		"sniff":
			level = lerpf(drawn, grazing, 0.7)
		"alert":
			level = drawn + 0.1
		"run":
			level = drawn - 0.15
	return level - 0.35 * neck


## A fitted model's bones at rest: standing four-square on flat ground with its
## neck, head and tail as the model has them (tools/import_animal.gd binds to these).
static func rest_bones(sp_id: String, rig: Dictionary, neck := NAN, head := NAN) -> Array[Transform3D]:
	var a := WildAnimal.new()
	a.species = sp_id
	a._sh = AnimalGen.shape_from(sp_id, rig)
	a._mv = MOVES[sp_id]
	a._leg = float(a._sh.leg_len)
	a._skel = Skeleton3D.new()
	for i in AnimalGen.BONES:
		a._skel.add_bone("b%d" % i)
	for i in AnimalGen.LEGS:
		var f: Vector2 = (a._sh.feet as Array)[i]      # on level ground, where the model stands
		a._feet.append(Vector3(f.x, 0.0, f.y))
	a._sw_t.resize(AnimalGen.LEGS)
	a._sw_t.fill(-1.0)
	a._neck = Vector2(float(rig.neck_up) if is_nan(neck) else neck, 0.0)
	a._head = float(rig.head_rest) if is_nan(head) else head
	a._tail = float(rig.tail_rest)
	a._pose()
	var out: Array[Transform3D] = []
	for i in AnimalGen.BONES:
		out.append(a._skel.get_bone_pose(i))
	a._skel.free()
	a.free()
	return out


## Standing with every foot where it belongs.
func _settled() -> bool:
	return not is_nan(_rest_yaw) and maxf(maxf(_sw_t[0], _sw_t[1]), maxf(_sw_t[2], _sw_t[3])) < 0.0


func _leap_arc() -> float:
	return 0.35 * sin(PI * _leap) if _leap > 0.0 else 0.0


func _bone(bone: int, t: Transform3D) -> void:
	_skel.set_bone_pose_position(bone, t.origin)
	_skel.set_bone_pose_rotation(bone, t.basis.get_rotation_quaternion())


## Where the ankle goes: as asked if the leg above reaches it, else with the heel
## lifted (the foot turned about its toe) just far enough that it does.
static func _ankle(hip: Vector3, toe: Vector3, asked: Vector3, leg: float, foot: float) -> Vector3:
	if asked.distance_to(hip) <= leg:
		return asked
	var to := toe - hip
	var d := maxf(to.length(), 1e-4)
	var dir := to / d
	var x := clampf((leg * leg - foot * foot + d * d) / (2.0 * d), -leg, leg)
	var off := asked - hip
	off -= dir * off.dot(dir)
	return hip + dir * x + off.normalized() * sqrt(maxf(leg * leg - x * x, 0.0))


## A bone from a to b: its z along the bone, x across (the body's side).
static func _seg(a: Vector3, b: Vector3) -> Transform3D:
	return _seg_dir(a, b - a, Vector3.RIGHT)


static func _seg_dir(a: Vector3, dir: Vector3, side: Vector3) -> Transform3D:
	var z := dir.normalized()
	var x := side - z * side.dot(z)
	if x.length_squared() < 1e-6:
		x = Vector3.UP.cross(z)
	x = x.normalized()
	return Transform3D(Basis(x, z.cross(x), z), a)


## Two-bone IK: the middle joint for a chain of lengths a and b from root to
## target, bent toward pole (the target pulled in if out of reach).
static func _ik(root: Vector3, target: Vector3, a: float, b: float, pole: Vector3) -> Vector3:
	var to := target - root
	var d := clampf(to.length(), absf(a - b) + 1e-4, a + b - 1e-4)
	var dir := to.normalized() if to.length_squared() > 1e-8 else Vector3.DOWN
	var cos_a := clampf((a * a + d * d - b * b) / (2.0 * a * d), -1.0, 1.0)
	var perp := pole - dir * pole.dot(dir)
	if perp.length_squared() < 1e-8:
		perp = Vector3.FORWARD
	perp = perp.normalized()
	return root + dir * a * cos_a + perp * a * sqrt(1.0 - cos_a * cos_a)
