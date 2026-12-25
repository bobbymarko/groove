class_name IdlePose
extends RefCounted
## Standing about, off the bike: a relaxed idle for a MakeHuman rider
## (MhCharacter), driven from outside its Skeleton3D every frame. Arms hang
## by the sides with the elbows a little soft, the weight drifts slowly from
## foot to foot with the feet planted, the chest breathes and the head looks
## around a bit. The rig's rest is an A-pose; everything here is absolute, from
## that rest, so nothing builds up from frame to frame.
##
##   var idle := IdlePose.new(character.skeleton)
##   func _process(delta): idle.apply(delta)

const BREATH := 0.23         ## Hz: one breath every four seconds or so
const SHIFT := 0.07          ## Hz: weight from one foot to the other and back
const LOOK := 0.045          ## Hz: the head's slow look around

var skeleton: Skeleton3D
var time := 0.0
var _b: Dictionary = {}          ## name -> bone index
var _child_dir: Dictionary = {}  ## bone -> unit direction to its child, in the bone's rest space
var _len: Dictionary = {}
var _feet: Dictionary = {}       ## side -> {ankle, toe}: where the feet stand, skeleton space
var _fingers: Array[int] = []
var _finger_sign: Array[float] = []   ## the right hand mirrors the left: it curls the other way


func _init(sk: Skeleton3D) -> void:
	skeleton = sk
	for n in ["pelvis", "spine_01", "spine_02", "spine_03", "neck_01", "head"]:
		_b[n] = sk.find_bone(n)
	for s in ["_l", "_r"]:
		for n in ["upperarm", "lowerarm", "hand", "thigh", "calf", "foot", "ball"]:
			_b[n + s] = sk.find_bone(n + s)
		for f in ["index", "middle", "ring", "pinky"]:
			for j in range(1, 4):
				var i := sk.find_bone("%s_%02d%s" % [f, j, s])
				if i >= 0:
					_fingers.append(i)
					_finger_sign.append(1.0 if s == "_l" else -1.0)
	for pair in [["upperarm", "lowerarm"], ["lowerarm", "hand"], ["thigh", "calf"], ["calf", "foot"], ["foot", "ball"]]:
		for s in ["_l", "_r"]:
			var a: int = _b[pair[0] + s]
			var c: int = _b[pair[1] + s]
			if a >= 0 and c >= 0:
				_child_dir[a] = sk.get_bone_rest(c).origin.normalized()
	var rest := func(n: String) -> Vector3: return sk.get_bone_global_rest(_b[n]).origin
	if ok():
		_len["thigh"] = rest.call("thigh_l").distance_to(rest.call("calf_l"))
		_len["shin"] = rest.call("calf_l").distance_to(rest.call("foot_l"))
		for s in ["_l", "_r"]:
			_feet[s] = {"ankle": rest.call("foot" + s), "toe": rest.call("ball" + s)}


## True when the rig has the bones this needs.
func ok() -> bool:
	for k in _b:
		if int(_b[k]) < 0 and k != "spine_02":
			return false
	return skeleton != null


## Pose for this frame, `delta` seconds after the last.
func apply(delta: float) -> void:
	if not ok() or not is_instance_valid(skeleton):
		return
	time += delta
	var breath := sin(time * TAU * BREATH)
	var shift := sin(time * TAU * SHIFT)                # -1 on the right foot, +1 on the left (+X)
	skeleton.reset_bone_poses()
	# Hips: all but still; more than this reads as a wiggle.
	var hips := skeleton.get_bone_global_rest(_b.pelvis)
	var hip_at := hips.origin + Vector3(0.005 * shift, -0.006, 0.0)
	skeleton.set_bone_global_pose(_b.pelvis, Transform3D(Basis(Vector3.BACK, -0.006 * shift) * hips.basis, hip_at))
	# The spine leans back over the hips so the shoulders stay level, and breathes.
	_turn("spine_01", Basis(Vector3.BACK, 0.003 * shift))
	_turn("spine_03", Basis(Vector3.BACK, 0.003 * shift) * Basis(Vector3.RIGHT, -0.018 * breath))
	# The head looks about slowly, a little down and toward the camera side now and then.
	var look := sin(time * TAU * LOOK) * 0.22 + sin(time * TAU * LOOK * 2.7 + 1.3) * 0.06
	_turn("neck_01", Basis(Vector3.UP, look * 0.4))
	_turn("head", Basis(Vector3.UP, look * 0.6) * Basis(Vector3.RIGHT, 0.04 + 0.015 * breath) * Basis(Vector3.BACK, -0.03 * shift))
	# Legs: the feet stay where they stand; the knee of the free leg softens.
	for s in ["_l", "_r"]:
		var free := clampf(-shift if s == "_l" else shift, 0.0, 1.0)
		var foot: Dictionary = _feet[s]
		var ankle: Vector3 = foot.ankle + Vector3(0.0, 0.003 * free, 0.0)
		_leg(s, ankle, foot.toe + Vector3(0.0, 0.001 * free, 0.0))
	# Arms hang by the sides, elbows soft, swinging a hair with the breath.
	for s in ["_l", "_r"]:
		var side := 1.0 if s == "_l" else -1.0
		var shoulder := skeleton.get_bone_global_pose(_b["upperarm" + s]).origin
		_aim(_b["upperarm" + s], shoulder, shoulder + Vector3(side * 0.4, -1.0, 0.03 + 0.01 * breath))
		var elbow := skeleton.get_bone_global_pose(_b["lowerarm" + s]).origin
		_aim(_b["lowerarm" + s], elbow, elbow + Vector3(side * 0.2, -1.0, 0.24))
		var wrist := skeleton.get_bone_global_pose(_b["hand" + s]).origin
		_aim_hand(_b["hand" + s], wrist, Vector3(side * 0.06, -1.0, 0.1))
	# Fingers curl a little, as hands at rest do.
	var axes: Dictionary = skeleton.get_meta("curl_axis", {})      # a mod's person has its own
	for i in _fingers.size():
		var b := _fingers[i]
		var rest_rot := skeleton.get_bone_rest(b).basis.get_rotation_quaternion()
		skeleton.set_bone_pose_rotation(b, rest_rot * Quaternion(axes.get(skeleton.get_bone_name(b), Vector3.BACK * _finger_sign[i]), [0.25, 0.35, 0.25][i % 3]))


## Turn a bone by `by` (in skeleton space) about where it is.
func _turn(n: String, by: Basis) -> void:
	var b: int = _b.get(n, -1)
	if b < 0:
		return
	var cur := skeleton.get_bone_global_pose(b)
	skeleton.set_bone_global_pose(b, Transform3D(by * cur.basis, cur.origin))


func _leg(s: String, ankle: Vector3, toe: Vector3) -> void:
	var hip := skeleton.get_bone_global_pose(_b["thigh" + s]).origin
	var knee := two_bone(hip, ankle, _len.thigh, _len.shin, Vector3(0.0, 0.0, 1.0))
	_aim(_b["thigh" + s], hip, knee)
	_aim(_b["calf" + s], skeleton.get_bone_global_pose(_b["calf" + s]).origin, ankle)
	_aim(_b["foot" + s], skeleton.get_bone_global_pose(_b["foot" + s]).origin, toe)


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
