class_name IdlePose
extends RefCounted
## Standing about, off the bike: a relaxed idle for a MakeHuman rider
## (MhCharacter), driven from outside its Skeleton3D every frame. The weight
## rests on one leg, that hip up and the shoulders tipped the other way, and now
## and then moves over to the other; the feet stay planted. The arms hang, the
## chest breathes, and the head glances about, often to the camera. The rig's
## rest is an A-pose; everything here is absolute, from that rest, so nothing
## builds up from frame to frame.
##
##   var idle := IdlePose.new(character.skeleton)
##   func _process(delta): idle.apply(delta)

const BREATH := 0.23         ## Hz: one breath every four seconds or so
## Which leg the weight is on, -1 the right and +1 the left (+X), and for how many seconds.
const WEIGHT := [[-1.0, 9.0], [-0.7, 6.0], [0.85, 8.0], [-0.9, 7.0], [-0.35, 5.0], [1.0, 9.0], [0.6, 5.0]]
const WEIGHT_MOVE := 1.7     ## seconds to move it over
## Where the head looks: turn (radians, + to the rider's left), nod (+ down), seconds.
const GLANCE := [[-0.34, 0.02, 5.5], [-0.1, 0.05, 3.0], [0.3, -0.02, 3.5], [-0.3, 0.0, 6.0], [-0.42, 0.16, 2.5], [0.05, -0.05, 4.0]]
const GLANCE_MOVE := 0.8
const STANCE := 0.115        ## metres from the middle to each ankle
const REACH := 0.996         ## of a leg's length: a standing knee is never quite locked
const ASIDE := 0.175         ## metres from the hip joint out to the wrist, at least
## A hand at rest: how far each joint is bent toward the palm (knuckle, middle, tip) and how far the
## finger leans to the thumb's side, in degrees. The bend grows from the index to the little finger.
const HAND := {"index": [24.0, 30.0, 14.0, 2.0], "middle": [30.0, 35.0, 17.0, 0.0],
	"ring": [34.0, 38.0, 19.0, -2.0], "pinky": [37.0, 38.0, 19.0, -5.0]}
## The thumb rests beside the index: where each of its bones points (along the hand, to the thumb's side, out of the palm).
const THUMB := [Vector3(0.52, 0.52, 0.66), Vector3(0.84, 0.24, 0.48), Vector3(0.95, -0.02, 0.32)]

var skeleton: Skeleton3D
var time := 0.0
var _b: Dictionary = {}          ## name -> bone index
var _child_dir: Dictionary = {}  ## bone -> unit direction to its child, in the bone's rest space
var _len: Dictionary = {}
var _feet: Dictionary = {}       ## side -> Transform3D: how the feet stand, skeleton space
var _fingers: Dictionary = {}    ## finger or thumb bone -> how it is turned at rest, in its parent


func _init(sk: Skeleton3D) -> void:
	skeleton = sk
	for n in ["pelvis", "spine_01", "spine_02", "spine_03", "neck_01", "head"]:
		_b[n] = sk.find_bone(n)
	for s in ["_l", "_r"]:
		for n in ["clavicle", "upperarm", "lowerarm", "hand", "thigh", "calf", "foot", "ball"]:
			_b[n + s] = sk.find_bone(n + s)
		_relax_hand(s)
	for pair in [["upperarm", "lowerarm"], ["lowerarm", "hand"], ["thigh", "calf"], ["calf", "foot"]]:
		for s in ["_l", "_r"]:
			var a: int = _b[pair[0] + s]
			var c: int = _b[pair[1] + s]
			if a >= 0 and c >= 0:
				_child_dir[a] = sk.get_bone_rest(c).origin.normalized()
	var rest := func(n: String) -> Vector3: return sk.get_bone_global_rest(_b[n]).origin
	if ok():
		_len["thigh"] = rest.call("thigh_l").distance_to(rest.call("calf_l"))
		_len["shin"] = rest.call("calf_l").distance_to(rest.call("foot_l"))
		_len["arm"] = rest.call("upperarm_l").distance_to(rest.call("lowerarm_l"))
		_len["fore"] = rest.call("lowerarm_l").distance_to(rest.call("hand_l"))
		for s in ["_l", "_r"]:
			# Closer than the A-pose, toes out; the left foot a little ahead.
			var side := 1.0 if s == "_l" else -1.0
			var foot := skeleton.get_bone_global_rest(_b["foot" + s])
			var out := Basis(Vector3.UP, side * (0.2 if s == "_l" else 0.1))
			_feet[s] = Transform3D(out * foot.basis, Vector3(side * STANCE, foot.origin.y, foot.origin.z + (0.045 if s == "_l" else -0.03)))


## True when the rig has the bones this needs.
func ok() -> bool:
	for k in _b:
		if int(_b[k]) < 0 and not k in ["spine_02", "clavicle_l", "clavicle_r"]:
			return false
	return skeleton != null


## Pose for this frame, `delta` seconds after the last.
func apply(delta: float) -> void:
	if not ok() or not is_instance_valid(skeleton):
		return
	time += delta
	var breath := sin(time * TAU * BREATH)
	var w := _held(WEIGHT, 0, WEIGHT_MOVE, time) + 0.05 * sin(time * 0.9) + 0.03 * sin(time * 2.1 + 1.0)
	var late := _held(WEIGHT, 0, WEIGHT_MOVE, time - 0.25)       # what hangs follows a moment later
	skeleton.reset_bone_poses()
	# Hips: over the standing leg, that side up, as low as the legs need to reach the ground.
	var hips := skeleton.get_bone_global_rest(_b.pelvis)
	var tilt := Basis(Vector3.UP, -0.05 * w) * Basis(Vector3.BACK, 0.055 * w)
	var hip_at := hips.origin + Vector3(0.042 * w, 0.0, 0.004 * sin(time * 0.7))
	for s in ["_l", "_r"]:
		var hip := hip_at + tilt * (skeleton.get_bone_global_rest(_b["thigh" + s]).origin - hips.origin)
		var foot: Vector3 = _feet[s].origin
		var reach: float = (_len.thigh + _len.shin) * REACH
		var across := Vector2(hip.x - foot.x, hip.z - foot.z).length()
		hip_at.y += minf(0.0, foot.y + sqrt(maxf(reach * reach - across * across, 0.0)) - hip.y)
	skeleton.set_bone_global_pose(_b.pelvis, Transform3D(tilt * hips.basis, hip_at))
	# The spine curves back over the feet, the shoulders tipped against the hips.
	_turn("spine_01", Basis(Vector3.BACK, -0.045 * w))
	_turn("spine_02", Basis(Vector3.BACK, -0.03 * w) * Basis(Vector3.RIGHT, 0.02))
	var look := _held(GLANCE, 0, GLANCE_MOVE, time) + 0.02 * sin(time * 0.8)
	var nod := _held(GLANCE, 1, GLANCE_MOVE, time)
	_turn("spine_03", Basis(Vector3.UP, look * 0.12 + 0.05 * w) * Basis(Vector3.BACK, -0.015 * w) * Basis(Vector3.RIGHT, -0.018 * breath))
	# The head stays level and turns to what it looks at.
	_turn("neck_01", Basis(Vector3.UP, look * 0.35) * Basis(Vector3.BACK, 0.015 * w))
	_turn("head", Basis(Vector3.UP, look * 0.53) * Basis(Vector3.RIGHT, 0.02 + nod + 0.01 * breath) * Basis(Vector3.BACK, 0.02 * w - 0.05 * look))
	# Legs: the feet stay where they stand; the free knee bends by itself, as its hip is lower.
	for s in ["_l", "_r"]:
		_leg(s, _feet[s])
	# Arms hang from loose shoulders, one elbow softer than the other.
	for s in ["_l", "_r"]:
		var side := 1.0 if s == "_l" else -1.0
		var sway := 0.02 * sin(time * 1.1 + side) - 0.05 * (w - late)
		_turn("clavicle" + s, Basis(Vector3.BACK, side * (-0.07 + 0.012 * breath)))
		var shoulder := skeleton.get_bone_global_pose(_b["upperarm" + s]).origin
		# Out to the side by a fifth of its length, or more when the hip comes over: the hand clears the thigh.
		var clear: float = (skeleton.get_bone_global_pose(_b["thigh" + s]).origin.x - shoulder.x) * side + ASIDE
		var out := maxf(side * sway + 0.2, (clear - 0.05 * _len.fore) / _len.arm)
		_aim(_b["upperarm" + s], shoulder, shoulder + Vector3(side * out, -1.0, -0.06 + 0.01 * breath))
		var elbow := skeleton.get_bone_global_pose(_b["lowerarm" + s]).origin
		_aim(_b["lowerarm" + s], elbow, elbow + Vector3(side * 0.05 + sway, -1.0, (0.34 if s == "_l" else 0.22) + 0.015 * breath))
		var wrist := skeleton.get_bone_global_pose(_b["hand" + s]).origin
		_aim_hand(_b["hand" + s], wrist, Vector3(side * -0.02 + sway, -1.0, 0.2))
	for b: int in _fingers:
		skeleton.set_bone_pose_rotation(b, _fingers[b])


## Work out a hand at rest. Every joint is aimed, not turned by a fixed amount about an axis of its
## bone: the bones' own axes differ from finger to finger and hand to hand, and the modelled hand
## is spread flat, some joints a little backwards.
func _relax_hand(s: String) -> void:
	var at := func(n: String) -> Vector3: return skeleton.get_bone_global_rest(skeleton.find_bone(n + s)).origin
	for n in ["hand", "index_01", "middle_01", "pinky_01"]:
		if skeleton.find_bone(n + s) < 0:
			return
	var along: Vector3 = (at.call("middle_01") - at.call("hand")).normalized()
	var across: Vector3 = at.call("index_01") - at.call("pinky_01")      # to the thumb's side
	across = (across - along * across.dot(along)).normalized()
	var palm := along.cross(across) if s == "_l" else across.cross(along)
	for f: String in HAND:
		var lean := deg_to_rad(HAND[f][3])
		var straight := along * cos(lean) + across * sin(lean)
		var bend := 0.0
		var parent := Basis.IDENTITY          # how far the joint before has turned from its rest
		for j in 3:
			var b := skeleton.find_bone("%s_%02d%s" % [f, j + 1, s])
			if b < 0:
				break
			bend += deg_to_rad(HAND[f][j])
			parent = _point(b, _finger_way(b, f, j, s), (straight * cos(bend) + palm * sin(bend)).normalized(), parent)
	var thumb := Basis.IDENTITY
	for j in 3:
		var b := skeleton.find_bone("thumb_%02d%s" % [j + 1, s])
		if b < 0:
			break
		thumb = _point(b, _finger_way(b, "thumb", j, s), (Basis(along, across, palm) * THUMB[j]).normalized(), thumb)


## Which way a finger's joint points at rest: to the next, or on past the last as its bone does.
func _finger_way(b: int, f: String, j: int, s: String) -> Vector3:
	var rest := skeleton.get_bone_global_rest(b)
	var next := skeleton.find_bone("%s_%02d%s" % [f, j + 2, s]) if j < 2 else -1
	if next >= 0:
		return (skeleton.get_bone_global_rest(next).origin - rest.origin).normalized()
	var before := skeleton.get_bone_global_rest(skeleton.get_bone_parent(b))
	var way := (rest.origin - before.origin).normalized()
	var on := (rest.basis.orthonormalized() * (before.basis.orthonormalized().inverse() * way)).normalized()
	return on if on.dot(way) > 0.7 else way       # a mod's bones may each have axes of their own


## Remember bone `b` turned so that what points `from` at rest points `to`; `parent` is how its
## parent has turned. Gives how this one has.
func _point(b: int, from: Vector3, to: Vector3, parent: Basis) -> Basis:
	var turn := Basis(Quaternion(parent * from, to)) * parent
	var up := skeleton.get_bone_global_rest(skeleton.get_bone_parent(b)).basis.orthonormalized()
	_fingers[b] = ((parent * up).inverse() * (turn * skeleton.get_bone_global_rest(b).basis.orthonormalized())).get_rotation_quaternion()
	return turn


## Turn a bone by `by` (in skeleton space) about where it is.
func _turn(n: String, by: Basis) -> void:
	var b: int = _b.get(n, -1)
	if b < 0:
		return
	var cur := skeleton.get_bone_global_pose(b)
	skeleton.set_bone_global_pose(b, Transform3D(by * cur.basis, cur.origin))


func _leg(s: String, foot: Transform3D) -> void:
	var hip := skeleton.get_bone_global_pose(_b["thigh" + s]).origin
	var ahead := Vector3(0.25 if s == "_l" else -0.15, 0.0, 1.0)
	var knee := two_bone(hip, foot.origin, _len.thigh, _len.shin, ahead)
	_aim(_b["thigh" + s], hip, knee)
	_aim(_b["calf" + s], skeleton.get_bone_global_pose(_b["calf" + s]).origin, foot.origin)
	skeleton.set_bone_global_pose(_b["foot" + s], foot)


## Column `col` of a list whose rows end in how long they hold, at time `t`: easing
## from one row to the next over `move` seconds, round and round.
static func _held(rows: Array, col: int, move: float, t: float) -> float:
	var whole := 0.0
	for r: Array in rows:
		whole += float(r[-1])
	t = fposmod(t, whole)
	for i in rows.size():
		var hold := float(rows[i][-1])
		if t < hold:
			return lerpf(float(rows[i][col]), float(rows[(i + 1) % rows.size()][col]), smoothstep(hold - move, hold, t))
		t -= hold
	return float(rows[0][col])


## The hand follows its forearm, its palm toward the thigh: the shortest turn
## from its rest direction, as the other bones, would leave it twisted.
func _aim_hand(b: int, at: Vector3, dir: Vector3) -> void:
	var cur := skeleton.get_bone_global_pose(b)
	var fore := skeleton.get_bone_global_pose(skeleton.get_bone_parent(b))
	# Start from the forearm's own turn, as if the wrist were straight, then aim.
	var straight := fore.basis * skeleton.get_bone_rest(b).basis
	skeleton.set_bone_global_pose(b, Transform3D(straight, cur.origin))
	_aim_dir(b, at, (straight * Vector3.UP).normalized(), dir.normalized())


## Turn a bone so the way to its child points from `from` to `to`.
func _aim(bone: int, from: Vector3, to: Vector3) -> void:
	var cur := skeleton.get_bone_global_pose(bone)
	var local_dir: Vector3 = _child_dir.get(bone, Vector3.UP)
	_aim_dir(bone, from, (cur.basis * local_dir).normalized(), (to - from).normalized())


func _aim_dir(bone: int, from: Vector3, current: Vector3, desired: Vector3) -> void:
	var cur := skeleton.get_bone_global_pose(bone)
	if desired.length() < 0.001:
		return
	var axis := current.cross(desired)
	var basis := cur.basis
	if axis.length() > 0.0005:
		basis = Basis(axis.normalized(), acos(clampf(current.dot(desired), -1.0, 1.0))) * cur.basis
	skeleton.set_bone_global_pose(bone, Transform3D(basis, from))


## The middle joint of a two-bone chain from a to c, bending toward `hint`.
static func two_bone(a: Vector3, c: Vector3, l1: float, l2: float, hint: Vector3) -> Vector3:
	var to := c - a
	var d := clampf(to.length(), 0.02, l1 + l2 - 0.002)
	var dir := to / maxf(to.length(), 0.0001)
	var ang := acos(clampf((l1 * l1 + d * d - l2 * l2) / (2.0 * l1 * d), -1.0, 1.0))
	var side := hint - dir * hint.dot(dir)
	side = side.normalized() if side.length() > 0.001 else Vector3.FORWARD
	return a + (dir * cos(ang) + side * sin(ang)).normalized() * l1
