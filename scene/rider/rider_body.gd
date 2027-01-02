class_name RiderBody
extends Node3D
## A rigged character posed on the bike by inverse kinematics every frame:
## hips on the saddle, spine leaned to the bars, feet following the pedals,
## hands on the grips. Works in the parent Rider's local space (+Z forward,
## Y up, rig-left on +X). The model is Quaternius's Universal Base Character
## (Superhero male, CC0); logical bone names map to its Unreal-style rig below.
## When the MakeHuman parts are there (CharacterLook) the rider is instead the
## realistic person the player made in the Character screen (MhCharacter), on
## MakeHuman's game-engine rig, which uses the same bone names.

const SCENE_PATH := "res://assets/character/Superhero_Male_FullBody.gltf"
## Logical name -> rig bone. Sides: "Left" -> "_l", "Right" -> "_r".
const BONES := {
	"Hips": "pelvis", "Spine": "spine_01", "Spine1": "spine_02", "Spine2": "spine_03", "Neck": "neck_01", "Head": "Head",
	"Shoulder": "clavicle", "Arm": "upperarm", "ForeArm": "lowerarm", "Hand": "hand",
	"UpLeg": "thigh", "Leg": "calf", "Foot": "foot", "ToeBase": "ball",
}
const FINGERS := ["index", "middle", "ring", "pinky"]

const SEAT_LIFT := 0.07
const SEAT_BACK := 0.06
var skeleton: Skeleton3D
var _bones: Dictionary = {}          # short name -> index
var _child_dir: Dictionary = {}      # bone index -> unit vector to its child in bone-local rest space
var _len: Dictionary = {}            # "thigh_l", "shin_l", "upper_arm_l", "forearm_l", ... in metres
var _ready_ok := false
var lean_sign := 1.0   # positive rotation about X tilts the spine toward +Z (forward)
## Finger curl in radians per joint (knuckle, middle, tip), toward the palm.
var finger_curl := Vector3(0.95, 1.15, 0.75)
var _curl_axis: Dictionary = {}      # finger or thumb bone -> its own local axis that curls it toward the palm
var _hand_rest: Dictionary = {}      # "Left"/"Right" -> hand-local basis (to the thumb side, out of the back, along the fingers)
var sway_phase := 0.0                ## crank angle while pedalling; 0 when still (drives the elbows)
var sway_amount := 1.0
var _fingers: Array[int] = []       # finger joint bones, thumbs excluded
var _thumbs: Array[int] = []
const THUMB_CURL: Array[float] = [0.25, -0.55, -0.55]   # down behind the bar, then forward under it
# Found once, so a pose is not a string of lookups by name. Sides: 0 the rig's Left, 1 its Right.
var _hips := -1
var _spine := PackedInt32Array()
var _neck := -1
var _up_leg := PackedInt32Array([-1, -1])
var _leg_b := PackedInt32Array([-1, -1])
var _foot := PackedInt32Array([-1, -1])
var _arm_b := PackedInt32Array([-1, -1])
var _fore := PackedInt32Array([-1, -1])
const HOOD_HAND := Vector2(-0.35, 0.4)     # there: how far the fingers point down, and the palm turns down (0: flat against its side)
## Which way each joint of the thumb points there (x toward the other hand): over the hood, then down its inside.
const HOOD_THUMB: Array[Vector3] = [Vector3(0.8, 0.05, 0.6), Vector3(0.3, -0.75, 0.5), Vector3(-0.15, -0.95, 0.3)]
const HOOD_CURL := Vector3(0.95, 1.15, 0.7)           # down its outside and round under it, behind the lever
var hoods := false          ## the hands hold a drop bar's brake hoods (set before it is in the tree)
var _hand := PackedInt32Array([-1, -1])
var _thigh_m := 0.0
var _shin_m := 0.0
var _upper_arm_m := 0.0
var _forearm_m := 0.0
var _hips_rest: Transform3D
var _shoulder_rest: Vector3          # a shoulder from the hips, at rest
var _grip_sides := PackedInt32Array()   # the hands that have fingers to wrap round a grip,
var _grip_want: Array[Basis] = []       # and how each is turned on the bar
var _curl_bones := PackedInt32Array()   # finger and thumb joints, each with its turn on the grip
var _curl_rots: Array[Quaternion] = []
var _curled_for := Vector3.INF          # the finger_curl those were worked out for
# What the last pose() was asked for: asked the same again, the bones are left as they are.
var _held := false
var _was_saddle: Vector3
var _was_lean := 0.0
var _was_sway := 0.0
var _was_pedal_l: Vector3
var _was_pedal_r: Vector3
var _was_bar_l: Vector3
var _was_bar_r: Vector3
var _was_curl: Vector3
var _was_lift := 0.0
var _was_back := 0.0
var _was_sign := 0.0
var _was_reach := false
var _was_skel: Transform3D
var look: Dictionary = {}           ## the CharacterLook to build (set before _ready)
var character: MhCharacter          ## the realistic rider, when the MakeHuman parts are there
## Where the hip bone sits from the saddle point (up, back): MakeHuman's is in
## the middle of the pelvis, so without this the saddle pokes out through the seat.
var seat_lift := 0.0
var seat_back := 0.0
var reach_more := false             ## a mod's person: leans further when its arms are too short for the bars


static func available() -> bool:
	return CharacterLook.available() or ResourceLoader.exists(SCENE_PATH)


func _ready() -> void:
	var model: Node = null
	var person := CharacterLook.person_to_build(look)
	if not person.is_empty():
		var who := ModPerson.new()       # a mod's person, on the game's bones
		who.name = "ModPerson"
		add_child(who)
		if who.build(person):
			skeleton = who.skeleton
			seat_lift = who.seat_lift
			seat_back = who.seat_back
			reach_more = true
		else:
			push_warning("%s cannot ride: %s" % [person.name, who.problem])
			who.queue_free()
	if skeleton == null and CharacterLook.available():
		character = MhCharacter.new()
		character.seated = true
		character.name = "Character"
		add_child(character)
		if character.build(look):
			skeleton = character.skeleton
			var info := CharacterLook.body_info(character.look.body)
			seat_lift = float(info.get("seat_m", SEAT_LIFT))
			seat_back = float(info.get("seat_back_m", SEAT_BACK))
		else:
			character.queue_free()
			character = null
	if skeleton == null:
		var packed: PackedScene = load(SCENE_PATH) if ResourceLoader.exists(SCENE_PATH) else null
		if packed == null:
			return
		model = packed.instantiate()
		add_child(model)
		skeleton = _find_skeleton(model)
		if skeleton == null:
			return
		var ap := model.get_node_or_null("AnimationPlayer")
		if ap:
			ap.queue_free()        # we pose the rig ourselves
	for n in ["Hips", "Spine", "Spine1", "Spine2", "Neck", "Head"]:
		_bones[n] = skeleton.find_bone(BONES[n])
	if _bones["Head"] < 0:
		_bones["Head"] = skeleton.find_bone("head")   # MakeHuman's rig spells it in lower case
	for side in ["Left", "Right"]:
		var suffix := "_l" if side == "Left" else "_r"
		for n in ["Shoulder", "Arm", "ForeArm", "Hand", "UpLeg", "Leg", "Foot", "ToeBase"]:
			_bones[side + n] = skeleton.find_bone(BONES[n] + suffix)
	for k in _bones:
		if _bones[k] < 0:
			push_warning("RiderBody: bone missing for %s" % k)
	for pair in [["LeftUpLeg", "LeftLeg"], ["LeftLeg", "LeftFoot"], ["LeftFoot", "LeftToeBase"],
			["RightUpLeg", "RightLeg"], ["RightLeg", "RightFoot"], ["RightFoot", "RightToeBase"],
			["LeftArm", "LeftForeArm"], ["LeftForeArm", "LeftHand"], ["RightArm", "RightForeArm"], ["RightForeArm", "RightHand"],
			["Spine", "Spine1"], ["Spine1", "Spine2"], ["Spine2", "Neck"], ["Neck", "Head"]]:
		var b: int = _bones[pair[0]]
		var c: int = _bones[pair[1]]
		_child_dir[b] = skeleton.get_bone_rest(c).origin.normalized()
	for suffix in ["_l", "_r"]:
		for finger in FINGERS:
			for j in range(1, 4):
				var idx := skeleton.find_bone("%s_%02d%s" % [finger, j, suffix])
				if idx >= 0:
					_fingers.append(idx)
		for j in range(1, 4):
			var idx := skeleton.find_bone("thumb_%02d%s" % [j, suffix])
			if idx >= 0:
				_thumbs.append(idx)
	_find_palms()
	var rest := func(n: String) -> Vector3: return skeleton.get_bone_global_rest(_bones[n]).origin
	_len["thigh"] = rest.call("LeftUpLeg").distance_to(rest.call("LeftLeg"))
	_len["shin"] = rest.call("LeftLeg").distance_to(rest.call("LeftFoot"))
	_len["upper_arm"] = rest.call("LeftArm").distance_to(rest.call("LeftForeArm"))
	_len["forearm"] = rest.call("LeftForeArm").distance_to(rest.call("LeftHand"))
	_hips = _bones["Hips"]
	_spine = PackedInt32Array([_bones["Spine"], _bones["Spine1"], _bones["Spine2"]])
	_neck = _bones["Neck"]
	for i in 2:
		var side := "Left" if i == 0 else "Right"
		_up_leg[i] = _bones[side + "UpLeg"]
		_leg_b[i] = _bones[side + "Leg"]
		_foot[i] = _bones[side + "Foot"]
		_arm_b[i] = _bones[side + "Arm"]
		_fore[i] = _bones[side + "ForeArm"]
		_hand[i] = _bones[side + "Hand"]
	_thigh_m = _len["thigh"]
	_shin_m = _len["shin"]
	_upper_arm_m = _len["upper_arm"]
	_forearm_m = _len["forearm"]
	_hips_rest = skeleton.get_bone_global_rest(_hips)
	_shoulder_rest = rest.call("LeftArm") - rest.call("Hips")
	if model:
		_restyle(model)
	_ready_ok = true


func is_ready() -> bool:
	return _ready_ok


## Pose for this frame. All points in the Rider's local space.
## saddle: where the hips sit; lean_pitch: forward lean of the torso in radians;
## pedal_l/pedal_r and bar_l/bar_r are for the rig's Left/Right limbs, which in
## Mixamo's rest pose sit on +X and -X respectively (the character faces +Z).
func pose(saddle: Vector3, lean_pitch: float, pedal_l: Vector3, pedal_r: Vector3, bar_l: Vector3, bar_r: Vector3) -> void:
	if not _ready_ok:
		return
	var parent := get_parent() as Node3D
	var to_skel: Transform3D = skeleton.global_transform.affine_inverse() * parent.global_transform
	# The hips sit still on the saddle while the legs turn, as a good rider's do;
	# only the elbows flex in rhythm (see the arm hints below).
	var s := sin(sway_phase) * sway_amount
	# Asked for the pose it holds already (stopped, coasting, paused): bones keep theirs, so
	# there is nothing to do. (The rider's place in the world is in to_skel only as rounding.)
	if _held and saddle == _was_saddle and lean_pitch == _was_lean and s == _was_sway \
			and pedal_l == _was_pedal_l and pedal_r == _was_pedal_r and bar_l == _was_bar_l and bar_r == _was_bar_r \
			and finger_curl == _was_curl and seat_lift == _was_lift and seat_back == _was_back \
			and lean_sign == _was_sign and reach_more == _was_reach and to_skel.is_equal_approx(_was_skel):
		return
	_held = true
	_was_saddle = saddle
	_was_lean = lean_pitch
	_was_sway = s
	_was_pedal_l = pedal_l
	_was_pedal_r = pedal_r
	_was_bar_l = bar_l
	_was_bar_r = bar_r
	_was_curl = finger_curl
	_was_lift = seat_lift
	_was_back = seat_back
	_was_sign = lean_sign
	_was_reach = reach_more
	_was_skel = to_skel
	var hips_pos: Vector3 = to_skel * (saddle + Vector3(0.0, seat_lift, -seat_back))
	if reach_more:
		var arm: float = (_upper_arm_m + _forearm_m) * 0.96
		var bars: Vector3 = to_skel * ((bar_l + bar_r) * 0.5)
		var shoulder := _shoulder_rest
		var wide := absf(shoulder.x) - bar_l.distance_to(bar_r) * 0.5
		var most := lean_pitch + 0.6
		while lean_pitch < most:
			# The torso curls over from the hips up: about as if it all leaned six tenths as far.
			var at := hips_pos + Basis(Vector3.RIGHT, lean_pitch * 0.6) * Vector3(0.0, shoulder.y, shoulder.z)
			if Vector3(wide, at.y - bars.y, at.z - bars.z).length() <= arm:
				break
			lean_pitch += 0.05
	# Every frame starts from the rest pose; all rotations below are absolute.
	skeleton.reset_bone_poses()
	# Hips: rest orientation pitched forward, seated.
	# lean_pitch is the total forward lean of the torso; a quarter goes to the
	# hips and a quarter to each of the three spine bones (they inherit, so the
	# rotations add up along the chain). The neck brings the head back up.
	var pitch := Basis(Vector3.RIGHT, lean_sign * lean_pitch * 0.25)
	skeleton.set_bone_global_pose(_hips, Transform3D(pitch * _hips_rest.basis, hips_pos))
	for b in _spine:
		var cur := skeleton.get_bone_global_pose(b)
		skeleton.set_bone_global_pose(b, Transform3D(pitch * cur.basis, cur.origin))
	var neck := skeleton.get_bone_global_pose(_neck)
	skeleton.set_bone_global_pose(_neck, Transform3D(Basis(Vector3.RIGHT, -lean_sign * lean_pitch * 0.7) * neck.basis, neck.origin))

	# Legs: ankle sits just behind and above the pedal spindle; knees bend forward.
	_leg(0, to_skel * (pedal_l + Vector3(0.0, 0.07, -0.06)), to_skel * (pedal_l + Vector3(0.0, 0.0, 0.12)))
	_leg(1, to_skel * (pedal_r + Vector3(0.0, 0.07, -0.06)), to_skel * (pedal_r + Vector3(0.0, 0.0, 0.12)))
	# Arms: elbows drop outward and down.
	# Elbows out and slightly forward, like a rider covering the brakes.
	_arm(0, to_skel * bar_l, Vector3(1.4, -0.35 - 0.12 * s, 0.25 + 0.08 * s))
	_arm(1, to_skel * bar_r, Vector3(-1.4, -0.35 + 0.12 * s, 0.25 - 0.08 * s))
	_grip()


## Whatever the bones hold now is not what pose() left them (something else has moved
## them): the next pose() is worked out afresh, whatever it is asked for.
func forget_pose() -> void:
	_held = false


## Which way each palm faces, from where the knuckles are: the two hands mirror
## each other, and so do their bones' own axes, so neither can be assumed.
func _find_palms() -> void:
	for side in ["Left", "Right"]:
		var suffix := "_l" if side == "Left" else "_r"
		var index := skeleton.find_bone("index_01" + suffix)
		var middle := skeleton.find_bone("middle_01" + suffix)
		var pinky := skeleton.find_bone("pinky_01" + suffix)
		if index < 0 or middle < 0 or pinky < 0:
			continue
		var hand := skeleton.get_bone_global_rest(_bones[side + "Hand"])
		var along := (skeleton.get_bone_global_rest(middle).origin - hand.origin).normalized()
		var across := skeleton.get_bone_global_rest(index).origin - skeleton.get_bone_global_rest(pinky).origin
		across = (across - along * across.dot(along)).normalized()
		var palm := along.cross(across) if side == "Left" else across.cross(along)
		_hand_rest[side] = hand.basis.orthonormalized().inverse() * Basis(across, -palm, along)
		# On the bar (see _grip): the same for every pose, so worked out here.
		var on_along := Vector3(0.0, -0.55, 0.8).normalized()
		var on_inward := Vector3(-1.0 if side == "Left" else 1.0, 0.0, 0.0)
		if hoods:         # palm in and down, the thumb over the inside of the hood
			on_along = Vector3(0.0, HOOD_HAND.x, 1.0).normalized()
			on_inward = Vector3(on_inward.x, HOOD_HAND.y, 0.0)
			on_inward = (on_inward - on_along * on_inward.dot(on_along)).normalized()
		var on_palm := on_along.cross(on_inward) if side == "Left" else on_inward.cross(on_along)
		_grip_sides.append(0 if side == "Left" else 1)
		_grip_want.append(Basis(on_inward, -on_palm, on_along) * (_hand_rest[side] as Basis).inverse())
		var axis := along.cross(palm)
		for b in _fingers + _thumbs:
			if skeleton.get_bone_name(b).ends_with(suffix):
				_curl_axis[b] = (skeleton.get_bone_global_rest(b).basis.orthonormalized().inverse() * axis).normalized()


## Hands wrap the grips: palm down on the bar, thumb side inward, the fingers
## over the front and curled back under. The forearm takes half of the turn.
func _grip() -> void:
	for k in _grip_sides.size():
		var hand := _hand[_grip_sides[k]]
		var fore := _fore[_grip_sides[k]]
		var pose := skeleton.get_bone_global_pose(hand)
		var want := _grip_want[k]
		var fore_pose := skeleton.get_bone_global_pose(fore)
		var down_arm := (pose.origin - fore_pose.origin).normalized()
		var turn := Quaternion((want * pose.basis.orthonormalized().inverse()).orthonormalized())
		var twist := wrapf(2.0 * atan2(Vector3(turn.x, turn.y, turn.z).dot(down_arm), turn.w), -PI, PI)
		skeleton.set_bone_global_pose(fore, Transform3D(Basis(down_arm, twist * 0.5) * fore_pose.basis, fore_pose.origin))
		skeleton.set_bone_global_pose(hand, Transform3D(want, pose.origin))
	if finger_curl != _curled_for:
		_find_curls()
	for i in _curl_bones.size():
		skeleton.set_bone_pose_rotation(_curl_bones[i], _curl_rots[i])


## How every finger and thumb joint is turned round a grip: the same in every pose.
func _find_curls() -> void:
	_curled_for = finger_curl
	_curl_bones.clear()
	_curl_rots.clear()
	for i in _fingers.size():
		_add_curl(_fingers[i], finger_curl[i % 3])   # 0 knuckle, 1 middle, 2 tip
	if hoods:
		for k in _grip_sides.size():
			_lay_thumb(k)
		return
	for i in _thumbs.size():
		_add_curl(_thumbs[i], THUMB_CURL[i % 3])


## A thumb laid round the hood, each joint pointed along HOOD_THUMB from a hand that lies as _grip_want has it.
func _lay_thumb(k: int) -> void:
	var left := _grip_sides[k] == 0
	var hand := skeleton.get_bone_global_rest(_hand[_grip_sides[k]])
	var above := Basis.IDENTITY           # the bone before, from the hand
	var along := Vector3.ZERO
	for j in 3:
		var b := skeleton.find_bone("thumb_%02d%s" % [j + 1, "_l" if left else "_r"])
		if b < 0:
			return
		var rest := hand.affine_inverse() * skeleton.get_bone_global_rest(b)
		var next := skeleton.find_bone("thumb_%02d%s" % [j + 2, "_l" if left else "_r"])
		if next >= 0:
			along = ((hand.affine_inverse() * skeleton.get_bone_global_rest(next)).origin - rest.origin).normalized()
		var to := HOOD_THUMB[j] * Vector3(-1.0 if left else 1.0, 1.0, 1.0)
		var turned := Basis(Quaternion(along, (_grip_want[k].inverse() * to).normalized())) * rest.basis.orthonormalized()
		_curl_bones.append(b)
		_curl_rots.append((above.inverse() * turned).get_rotation_quaternion())
		above = turned


func _add_curl(b: int, angle: float) -> void:
	if _curl_axis.has(b):
		var rest_rot := skeleton.get_bone_rest(b).basis.get_rotation_quaternion()
		_curl_bones.append(b)
		_curl_rots.append(rest_rot * Quaternion(_curl_axis[b], angle))


func _leg(side: int, ankle: Vector3, toe: Vector3) -> void:
	var up_leg := _up_leg[side]
	var leg := _leg_b[side]
	var foot := _foot[side]
	var hip := skeleton.get_bone_global_pose(up_leg).origin
	var knee := _two_bone(hip, ankle, _thigh_m, _shin_m, Vector3(0.0, 0.15, 1.0))
	_aim(up_leg, hip, knee)
	var knee_now := skeleton.get_bone_global_pose(leg).origin
	_aim(leg, knee_now, ankle)
	var ankle_now := skeleton.get_bone_global_pose(foot).origin
	_aim(foot, ankle_now, toe)


func _arm(side: int, hand: Vector3, elbow_hint: Vector3) -> void:
	var arm := _arm_b[side]
	var fore := _fore[side]
	var shoulder := skeleton.get_bone_global_pose(arm).origin
	var elbow := _two_bone(shoulder, hand, _upper_arm_m, _forearm_m, elbow_hint)
	_aim(arm, shoulder, elbow)
	var elbow_now := skeleton.get_bone_global_pose(fore).origin
	_aim(fore, elbow_now, hand)


## Middle joint of a two-bone chain from a to c, bending toward `hint`.
static func _two_bone(a: Vector3, c: Vector3, l1: float, l2: float, hint: Vector3) -> Vector3:
	var to := c - a
	var d := clampf(to.length(), 0.02, l1 + l2 - 0.005)
	var dir := to / maxf(to.length(), 0.0001)
	var cos_a := clampf((l1 * l1 + d * d - l2 * l2) / (2.0 * l1 * d), -1.0, 1.0)
	var ang := acos(cos_a)
	# Bend plane: the hint projected perpendicular to the chain.
	var side := (hint - dir * hint.dot(dir))
	if side.length() < 0.001:
		side = Vector3.FORWARD
	side = side.normalized()
	var bent := (dir * cos(ang) + side * sin(ang)).normalized()
	return a + bent * l1


## Rotate a bone so its child direction points from `from` to `to`.
func _aim(bone: int, from: Vector3, to: Vector3) -> void:
	var cur := skeleton.get_bone_global_pose(bone)
	var local_dir: Vector3 = _child_dir.get(bone, Vector3.UP)
	var current_dir := (cur.basis * local_dir).normalized()
	var desired := (to - from).normalized()
	if desired.length() < 0.001:
		return
	var axis := current_dir.cross(desired)
	var dot := clampf(current_dir.dot(desired), -1.0, 1.0)
	var basis := cur.basis
	if axis.length() > 0.0005:
		basis = Basis(axis.normalized(), acos(dot)) * cur.basis
	elif dot < 0.0:
		basis = Basis(Vector3.UP, PI) * cur.basis
	skeleton.set_bone_global_pose(bone, Transform3D(basis, from))


## Palette shades per material so the character matches the reference rider:
## skin with painted sleeves and pants, dark hair, natural eyes.
func _restyle(character: Node) -> void:
	for mi in _meshes(character):
		var mesh: Mesh = mi.mesh
		for i in mesh.get_surface_count():
			var src := mesh.surface_get_material(i)
			var mat_name := (src.resource_name if src else "").to_lower()
			var tex: Texture2D = src.albedo_texture if src is BaseMaterial3D else null
			var is_hair := "hair" in mat_name or "brow" in mi.name.to_lower()
			var is_eyes := "eye" in mat_name or "eye" in mi.name.to_lower()
			var shades: Array[Color] = []
			if is_hair:
				shades.assign([Color("15151c"), Color("2a2634")])
			else:
				shades.assign([Color("a87856"), Palette.RIDER_SKIN])
			var m := MeshLib.cel_material(false, shades[1], 2.0)
			if tex:
				m.set_shader_parameter("use_texture", true)
				m.set_shader_parameter("albedo_tex", tex)
				m.set_shader_parameter("colorize", not is_eyes)
				m.set_shader_parameter("shade_dark", Vector3(shades[0].r, shades[0].g, shades[0].b))
				m.set_shader_parameter("shade_light", Vector3(shades[1].r, shades[1].g, shades[1].b))
			if not is_hair and not is_eyes:
				# Long sleeves and pants: skin regions take the jersey and shorts colours.
				m.set_shader_parameter("body_zones", true)
				# Kit: light grey long-sleeve jersey, black pants, black shoes (Bob, 2026-09-04).
				m.set_shader_parameter("sleeve_dark", Vector3(0.50, 0.52, 0.56))
				m.set_shader_parameter("sleeve_light", Vector3(0.88, 0.89, 0.91))
				m.set_shader_parameter("pants_dark", Vector3(0.05, 0.05, 0.07))
				m.set_shader_parameter("pants_light", Vector3(0.19, 0.19, 0.23))
				m.set_shader_parameter("shoe_color", Vector3(0.12, 0.12, 0.14))
				m.set_shader_parameter("shoe_bones", Vector4i(_bones["LeftFoot"], _bones["LeftToeBase"], _bones["RightFoot"], _bones["RightToeBase"]))
			mi.set_surface_override_material(i, m)


func _meshes(n: Node) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	if n is MeshInstance3D:
		out.append(n)
	for c in n.get_children():
		out.append_array(_meshes(c))
	return out


static func _find_skeleton(n: Node) -> Skeleton3D:
	if n is Skeleton3D:
		return n
	for c in n.get_children():
		var s := _find_skeleton(c)
		if s:
			return s
	return null
