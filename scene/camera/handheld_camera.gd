class_name HandheldCamera
extends Camera3D
## Third-person follow camera with smoothed motion. (The handheld shake and
## its off/low/high setting were removed on 2026-09-03: nobody turned it on.)

var follow_distance := 7.8
var follow_height := 2.7
var look_ahead := 4.5
var orbit := 0.0            ## debug: yaw offset around the rider (radians), 0 = behind
var fpv_yaw := 0.0          ## debug: first person head turn (radians, + = left)
var ground_height: Callable ## func(x, z) -> float; terrain height, for clearance
const CLEARANCE := 1.0      ## metres the lens stays above the ground

var _punch := 0.0           ## hit camera: 1 right after a zombie hit, eases back to 0
var _base_fov := -1.0
var _punch_side := 1.0      ## which side the camera swings to
const PUNCH_SECONDS := 1.4
var _smooth_pos := Vector3.ZERO
var _initialized := false


const NEAR := 0.3

func _init() -> void:
	fov = 56.0
	near = NEAR
	far = 3000.0


func _ground(at: Vector3, fallback: float) -> float:
	if ground_height.is_valid():
		var h: Variant = ground_height.call(at.x, at.z)
		if h is float:
			return h
	return fallback


## anchor: a point on the trail behind the rider; ground_y: terrain height under it.
func update_follow(rider_pos: Vector3, heading: Vector3, anchor: Vector3, ground_y: float, speed: float, delta: float) -> void:
	var flat := Vector3(heading.x, 0.0, heading.z).normalized()
	var target := anchor + Vector3.UP * follow_height
	if absf(orbit) > 0.001:
		target = rider_pos + (Basis(Vector3.UP, orbit) * (-flat)) * follow_distance + Vector3.UP * follow_height
	# Hit camera: swing to the side, drop and close in on the rider, then ease back.
	if _punch > 0.0:
		_punch = maxf(_punch - delta / PUNCH_SECONDS, 0.0)
		var k := sin(PI * _punch)                       # 0 -> 1 -> 0 over the punch
		var right := flat.cross(Vector3.UP).normalized() * _punch_side
		var toward := (rider_pos - target)
		toward.y = 0.0
		target += toward * 0.5 * k + right * 2.6 * k + Vector3.DOWN * 0.7 * k
	# Lens zoom rides along with the punch (and restores the user's fov after).
	if _base_fov < 0.0:
		_base_fov = fov
	var k_zoom := sin(PI * _punch) if _punch > 0.0 else 0.0
	var want_fov := _base_fov * (1.0 - 0.22 * k_zoom)
	if fov != want_fov:          # (the same number every frame but in a punch)
		fov = want_fov
	target.y = maxf(target.y, _ground(target, ground_y) + CLEARANCE)
	if not _initialized:
		_smooth_pos = target
		_initialized = true
	_smooth_pos = _smooth_pos.lerp(target, clampf(delta * 4.0, 0.0, 1.0))
	# Never let smoothing carry the lens into a rising slope.
	_smooth_pos.y = maxf(_smooth_pos.y, _ground(_smooth_pos, ground_y) + CLEARANCE)
	global_position = _smooth_pos
	var k_look := sin(PI * _punch) if _punch > 0.0 else 0.0
	var look := rider_pos + Vector3.UP * 0.9 + (flat * look_ahead * (1.0 - 0.8 * k_look) if absf(orbit) <= 0.001 else Vector3.ZERO)
	look_at(look, Vector3.UP)


## Start the hit camera; `side` is +1 or -1 for which way to swing.
func punch(side: float = 1.0) -> void:
	_punch = 1.0
	_punch_side = 1.0 if side >= 0.0 else -1.0


## First person (the realistic look): the eye sits on the bike; `forward` is where
## the bike is heading a moment ahead. The view eases toward it (about a third of a
## second) so it turns with the bike through bends, and never rolls or sways with the
## pedal strokes, so bends and bumps do not rock the screen (Bob, 2026-11-21: the
## swaying made him motion sick).
func update_fpv(eye: Vector3, forward: Vector3, delta: float) -> void:
	if not _initialized:
		_smooth_pos = forward
		_initialized = true
	if _smooth_pos.dot(forward) < -0.95:
		_smooth_pos = forward        # turned right round in one frame: halfway between is nowhere to look
	_smooth_pos = _smooth_pos.lerp(forward, 1.0 - exp(-delta / 0.3)).normalized()
	global_position = eye
	look_at(eye + _smooth_pos, Vector3.UP)
	if fpv_yaw + look_turn != 0.0:
		global_rotate(Vector3.UP, fpv_yaw + look_turn)
	if look_tip != 0.0:
		rotate_object_local(Vector3.RIGHT, look_tip)


const CHASE_BACK := 4.4      ## metres behind the rider in third person,
const CHASE_UP := 2.1        ## and above the ground there
const FACE_AHEAD := 4.0      ## metres in front in second person
const FACE_UP := 1.6
const SIDE_OUT := 4.6        ## metres beside the rider in the side view
const SIDE_UP := 1.35
const SIDE_RISE := 1.2       ## the ground there this much higher than across the trail: go over to the other side
const SIDE_WAIT := 1.5       ## seconds it has to stay so
const DRONE_BACK := 11.0
const DRONE_UP := 8.0

const LOOK_ROUND := 2.6      ## first person: the head turns this far either way (radians),
const LOOK_DOWN := -1.35     ## down to the pedals
const LOOK_UP := 0.9         ## and up at the sky
var look_turn := 0.0         ## first person: the head turned by the mouse (radians, + = left)
var look_tip := 0.0          ## and tipped (+ = up)

const ORBIT_NEAR := 1.6      ## the orbit view zooms between these (metres from the rider)
const ORBIT_FAR := 40.0
const ORBIT_LOW := -0.2      ## and tips between these (radians above level)
const ORBIT_HIGH := 1.45
var orbit_turn := 0.0        ## the orbit view: radians round the rider, 0 = behind, + = round to their right
var orbit_tip := 0.32        ## radians above level
var orbit_reach := 5.5       ## metres from the rider

var _side := 1.0             ## the side view is on the rider's right (1) or left (-1)
var _swing := 1.0            ## where the camera is on its way there, by way of behind the rider
var _side_clock := 0.0


## The realistic look's views from outside (App.RIDE_VIEWS). Like first person they ease
## round bends and never roll; the drone turns more slowly.
func update_view(id: String, rider_pos: Vector3, heading: Vector3, delta: float) -> void:
	var flat := Vector3(heading.x, 0.0, heading.z).normalized()
	if id == "side":
		_pick_side(rider_pos, flat, delta)
	if not _initialized:
		_smooth_pos = flat
		_swing = _side
		_initialized = true
	if _smooth_pos.dot(flat) < -0.95:
		_smooth_pos = flat           # (as in first person)
	_smooth_pos = _smooth_pos.lerp(flat, 1.0 - exp(-delta / (0.9 if id == "drone" else 0.3))).normalized()
	_swing = move_toward(_swing, _side, delta * 0.9)
	var spot := orbit_spot(rider_pos, _smooth_pos, orbit_turn, orbit_tip, orbit_reach) if id == "orbit" \
			else view_spot(id, rider_pos, _smooth_pos, sin(_swing * PI * 0.5))
	var at: Vector3 = spot[0]
	at.y = maxf(at.y, _ground(at, rider_pos.y) + CLEARANCE)
	global_position = at
	look_at(spot[1], Vector3.UP)


## Where that camera stands and what it looks at, for a rider heading `flat`.
## side: 1 on the rider's right, -1 on the left, between them on the way round behind.
static func view_spot(id: String, rider_pos: Vector3, flat: Vector3, side := 1.0) -> Array[Vector3]:
	match id:
		"second":
			return [rider_pos + flat * FACE_AHEAD + Vector3.UP * FACE_UP, rider_pos + Vector3.UP * 1.05]
		"side":
			var out := flat.cross(Vector3.UP) * side - flat * sqrt(maxf(1.0 - side * side, 0.0))
			return [rider_pos + out * SIDE_OUT + Vector3.UP * SIDE_UP, rider_pos + Vector3.UP + flat * 0.5]
		"drone":
			return [rider_pos - flat * DRONE_BACK + Vector3.UP * DRONE_UP, rider_pos + flat * 5.0]
	return [rider_pos - flat * CHASE_BACK + Vector3.UP * CHASE_UP, rider_pos + Vector3.UP * 1.25 + flat * 2.0]


## The orbit view: `reach` metres from the rider, `turn` radians round from behind them
## and `tip` radians above level, looking at them.
static func orbit_spot(rider_pos: Vector3, flat: Vector3, turn: float, tip: float, reach: float) -> Array[Vector3]:
	var centre := rider_pos + Vector3.UP * 1.0
	var out := (-flat).rotated(Vector3.UP, turn) * cos(tip) + Vector3.UP * sin(tip)
	return [centre + out * reach, centre]


## A drag of the mouse in first person, in pixels: the view goes with the hand, as if the
## picture were pulled round. It stays where it is left (look_forward puts it back).
func look_drag(by: Vector2) -> void:
	look_turn = clampf(look_turn + by.x * 0.005, -LOOK_ROUND, LOOK_ROUND)
	look_tip = clampf(look_tip + by.y * 0.005, LOOK_DOWN, LOOK_UP)


func look_forward() -> void:
	look_turn = 0.0
	look_tip = 0.0


## A drag of the mouse in the orbit view, in pixels.
func orbit_drag(by: Vector2) -> void:
	orbit_turn = wrapf(orbit_turn - by.x * 0.008, -PI, PI)
	orbit_tip = clampf(orbit_tip + by.y * 0.006, ORBIT_LOW, ORBIT_HIGH)


## The wheel in the orbit view: each step in (+) or out (-) is an eighth of the way.
func orbit_zoom(steps: float) -> void:
	orbit_reach = clampf(orbit_reach * pow(0.88, steps), ORBIT_NEAR, ORBIT_FAR)


## The side view keeps to the lower side of the trail, so a hillside doesn't come between.
func _pick_side(rider_pos: Vector3, flat: Vector3, delta: float) -> void:
	var out := flat.cross(Vector3.UP) * SIDE_OUT * _side
	var here := rider_pos + out
	var there := rider_pos - out
	var rise := _ground(here, rider_pos.y) - maxf(_ground(there, rider_pos.y), rider_pos.y)
	if rise < SIDE_RISE:
		_side_clock = 0.0
		return
	_side_clock += delta
	if not _initialized or _side_clock > SIDE_WAIT:
		_side = -_side
		_side_clock = 0.0


## The view changes: start afresh instead of easing over from the old one.
func cut() -> void:
	_initialized = false

