class_name ModPerson
extends Node3D
## A mod's own person: any rigged .glb or .gltf, made ready to stand about and
## ride like the game's riders. The bones are found by their names (Mixamo,
## Unreal, VRM, Character Creator, Rigify and the like) and renamed to the game's;
## the skeleton is then rebuilt to face +Z in metres, with legs as long as the
## game's riders', and bones the model lacks (toes, a second spine) are added.
## Everything that poses a rider (RiderBody, IdlePose) then works on it as it is.

const LEG := 0.856                 ## metres from hip to ankle on the game's man: riders fit the bikes by their legs
const TALLEST := 2.1               ## a big head on short legs is not grown past this
const HIP_UP := 0.0645             ## where the game's man has his hip joints, from the saddle point
const HIP_BACK := 0.0706
const SEAT_DEPTH := 0.09            ## how far below the hip joints the seat of a person is, about
const NEEDED := ["pelvis", "head", "upperarm_l", "lowerarm_l", "hand_l", "thigh_l", "calf_l", "foot_l",
	"upperarm_r", "lowerarm_r", "hand_r", "thigh_r", "calf_r", "foot_r"]
const PLAIN := {"pelvis": "the hips", "head": "the head", "upperarm": "the upper arm", "lowerarm": "the forearm",
	"hand": "the hand", "thigh": "the thigh", "calf": "the shin", "foot": "the foot"}
## The game's bone -> what others call it, once the side and any prefix are off.
const MIDDLE := {"pelvis": ["pelvis", "hips", "hip"], "neck_01": ["neck", "neck1", "neck01", "necktwist01"], "head": ["head"]}
const SIDED := {
	"clavicle": ["clavicle", "shoulder", "collar", "collarbone"], "upperarm": ["upperarm", "arm", "uparm"],
	"lowerarm": ["lowerarm", "forearm", "elbow"], "hand": ["hand", "wrist"],
	"thigh": ["thigh", "upleg", "upperleg"], "calf": ["calf", "leg", "lowerleg", "shin", "knee"],
	"foot": ["foot", "ankle"], "ball": ["ball", "toebase", "toe", "toes", "toe0"],
}
const FINGERS := {"thumb": "thumb", "index": "index", "middle": "middle", "mid": "middle", "ring": "ring", "pinky": "pinky", "little": "pinky"}
const JOINTS := {"1": 1, "01": 1, "2": 2, "02": 2, "3": 3, "03": 3, "proximal": 1, "intermediate": 2, "distal": 3}
const PREFIXES := ["mixamorig", "def", "org", "bip", "bip01", "bip001", "valvebiped", "j", "c", "cc", "base", "rig", "character", "armature"]

var skeleton: Skeleton3D
var ground_offset := 0.0           ## how far the skeleton's origin is above the soles, in metres
var seat_lift := 0.0               ## where the hip bone goes from the saddle point (RiderBody)
var seat_back := 0.0
var problem := ""                  ## why build() said no

static var _scenes: Dictionary = {}    # path -> PackedScene, so a second rider is quick


## Build from {"path", "bones": {game bone: model bone}, "size", "turn" (radians)}. False (see `problem`) if it cannot ride.
func build(person: Dictionary) -> bool:
	var scene := _load(str(person.get("path", "")))
	if scene == null:
		problem = "the model file could not be read"
		return false
	var model := scene.instantiate() as Node3D
	add_child(model)
	var found := model.find_children("*", "Skeleton3D", true, false)
	if found.is_empty():
		problem = "the model has no skeleton (bones)"
		return false
	skeleton = found[0]
	for ap in model.find_children("*", "AnimationPlayer", true, false):
		ap.queue_free()                # the game poses the bones itself
	var names: Array = []
	for i in skeleton.get_bone_count():
		names.append(skeleton.get_bone_name(i))
	var map := find_bones(names, person.get("bones", {}))
	problem = missing(map)
	if problem != "":
		skeleton = null
		return false
	_rebuild(map, float(person.get("size", 1.0)), float(person.get("turn", 0.0)))
	return true


## What is wrong with a model file, read without building it: "" when it can ride.
static func check(path: String, bones: Dictionary = {}) -> String:
	var text := ""
	if path.get_extension().to_lower() == "gltf":
		text = FileAccess.get_file_as_string(path)
	else:
		var f := FileAccess.open(path, FileAccess.READ)
		if f == null or f.get_length() < 20 or f.get_32() != 0x46546C67:   # "glTF"
			return "the model is not a .glb file the game can read"
		f.seek(12)
		var length := f.get_32()
		f.get_32()
		text = f.get_buffer(length).get_string_from_utf8()
	var d: Variant = JSON.parse_string(text)
	if not d is Dictionary:
		return "the model file could not be read"
	var skins: Array = d.get("skins", [])
	if skins.is_empty():
		return "the model has no skeleton (bones), so it cannot sit or hold on"
	var names: Array = []
	var nodes: Array = d.get("nodes", [])
	for j in skins[0].get("joints", []):
		names.append(str(nodes[int(j)].get("name", "")).replace(":", "_").replace("/", "_"))
	return missing(find_bones(names, bones))


## In plain words, which bones a map lacks; "" for none.
static func missing(map: Dictionary) -> String:
	var out := PackedStringArray()
	for b: String in NEEDED:
		if not map.has(b):
			var side := " (left)" if b.ends_with("_l") else (" (right)" if b.ends_with("_r") else "")
			out.append("%s%s: \"%s\"" % [PLAIN[b.trim_suffix("_l").trim_suffix("_r")], side, b])
	if out.size() > 6:
		return "its bones do not look like a person's (or have names the game does not know: then name them under \"bones\")"
	return "" if out.is_empty() else "could not find these bones: %s. Name them under \"bones\"" % ", ".join(out)


## The game's bone names -> the model's, by what the model's are called. `given` wins.
static func find_bones(names: Array, given: Dictionary = {}) -> Dictionary:
	var map := {}
	for b in given:
		var want := str(given[b]).replace(":", "_").replace("/", "_")
		if want in names:
			map[str(b)] = want
	for n: String in names:
		var got := _what_is(n)
		if got != "" and not map.has(got) and not n in map.values():
			map[got] = n
	return map


## Which of the game's bones a name means, or "".
static func _what_is(bone: String) -> String:
	var spaced := ""
	for i in bone.length():
		var ch := bone[i]
		if i > 0 and ch >= "A" and ch <= "Z" and bone[i - 1] >= "a" and bone[i - 1] <= "z":
			spaced += " "              # LeftUpLeg -> Left Up Leg
		spaced += ch if ch.is_valid_identifier() and ch != "_" or ch.is_valid_int() else " "
	var side := ""
	var words := PackedStringArray()
	for w in spaced.to_lower().split(" ", false):
		if w in ["l", "left"] and side == "":
			side = "_l"
		elif w in ["r", "right"] and side == "":
			side = "_r"
		elif not (words.is_empty() and (w in PREFIXES or w.begins_with("mixamorig"))):
			words.append(w)
	var name := "".join(words)
	if side == "":
		for b: String in MIDDLE:
			if name in MIDDLE[b]:
				return b
		return ""
	for b: String in SIDED:
		if name in SIDED[b]:
			return b + side
	name = name.trim_prefix("hand").trim_prefix("f")
	for f: String in FINGERS:
		if name.begins_with(f):
			var joint := name.trim_prefix(f).trim_prefix("finger")
			if JOINTS.has(joint):
				return "%s_%02d%s" % [FINGERS[f], JOINTS[joint], side]
	return ""


static func forget(path: String) -> void:
	_scenes.erase(path)


static func _load(path: String) -> PackedScene:
	if _scenes.has(path):
		return _scenes[path]
	if not FileAccess.file_exists(path):
		return null
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_file(path, state) != OK:
		return null
	var root := doc.generate_scene(state)
	if root == null:
		return null
	var packed := PackedScene.new()
	var ok := packed.pack(root) == OK
	root.free()
	if not ok:
		return null
	_scenes[path] = packed
	return packed


## Rename, turn, size and complete the skeleton. Each bone keeps its own turn at rest; skins
## are bound again to match, so at rest the model looks just as it did.
func _rebuild(map: Dictionary, size: float, turn: float) -> void:
	var sk := skeleton
	var idx := {}
	for b: String in map:
		idx[b] = sk.find_bone(map[b])
	var old: Array[Transform3D] = []
	for i in sk.get_bone_count():
		old.append(sk.get_bone_global_rest(i))
	var at := func(b: String) -> Vector3: return old[idx[b]].origin
	# Which way it stands and faces, from where the bones are.
	var hips: Vector3 = (at.call("thigh_l") + at.call("thigh_r")) * 0.5
	var up := _square(at.call("head") - hips)
	var left := _square(at.call("thigh_l") - at.call("thigh_r"))
	left = (left - up * left.dot(up)).normalized()
	var facing := Basis(left, up, left.cross(up))
	var leg: float = at.call("thigh_l").distance_to(at.call("calf_l")) + at.call("calf_l").distance_to(at.call("foot_l"))
	var tall: float = (at.call("head") - at.call("foot_l")).dot(up) * 1.15
	var k := minf(LEG / leg, TALLEST / tall) * size
	var fit := Transform3D((Basis(Vector3.UP, turn) * facing.transposed()).scaled(Vector3.ONE * k), Vector3.ZERO)
	fit.origin = -(fit * hips)
	# Where every bone goes, without any scale of its own.
	var rest: Array[Transform3D] = []
	var parent: Array[int] = []
	for i in old.size():
		var t := fit * old[i]
		rest.append(Transform3D(t.basis.orthonormalized(), t.origin))
		parent.append(sk.get_bone_parent(i))
	_rebind(old, rest, fit)
	# The game's names; whatever had one of them already steps aside.
	for i in sk.get_bone_count():
		var n := sk.get_bone_name(i)
		if (idx.has(n) and idx[n] != i) or n in ["spine_01", "spine_02", "spine_03"]:
			sk.set_bone_name(i, "was_%s_%d" % [n, i])
	for b: String in idx:
		if sk.get_bone_name(idx[b]) != b:
			sk.set_bone_name(idx[b], b)
	var add := func(n: String, t: Transform3D, under: int, child: int) -> void:
		idx[n] = sk.add_bone(n)
		rest.append(t)
		parent.append(under)
		if child >= 0:
			parent[child] = idx[n]
	# The neck, and three spine bones between it and the hips.
	if not idx.has("neck_01"):
		var h: int = idx.head
		add.call("neck_01", Transform3D(rest[h].basis, rest[h].origin.lerp(rest[parent[h]].origin, 0.3)), parent[h], h)
	var spine: Array[int] = []
	var b: int = parent[idx.neck_01]
	while b >= 0 and b != idx.pelvis:
		spine.push_front(b)
		b = parent[b]
	var top: int = idx.neck_01
	while spine.size() < 3:
		var above: int = spine[0] if not spine.is_empty() else top
		var n := "added_spine_%d" % spine.size()
		add.call(n, Transform3D(rest[above].basis, rest[above].origin.lerp(rest[parent[above]].origin, 0.5)), parent[above], above)
		spine.push_front(idx[n])
	for pair in [["spine_01", 0], ["spine_02", spine.size() / 2], ["spine_03", spine.size() - 1]]:
		idx[pair[0]] = spine[pair[1]]
		sk.set_bone_name(spine[pair[1]], pair[0])
	for s: String in ["_l", "_r"]:
		if not idx.has("ball" + s):
			var foot: Transform3D = rest[idx["foot" + s]]
			add.call("ball" + s, Transform3D(foot.basis, foot.origin + Vector3(0.0, -0.063, 0.125) * size), idx["foot" + s], -1)
	for i in rest.size():
		sk.set_bone_parent(i, parent[i])
	for i in rest.size():
		sk.set_bone_rest(i, rest[parent[i]].affine_inverse() * rest[i] if parent[i] >= 0 else rest[i])
	sk.reset_bone_poses()
	# Nothing between here and the skeleton turns or grows it again.
	var n: Node = sk
	while n != self:
		(n as Node3D).transform = Transform3D.IDENTITY
		n = n.get_parent()
	var off: Vector3 = -rest[idx.pelvis].origin          # from the hip bone to the hip joints
	seat_lift = HIP_UP - off.y
	seat_back = HIP_BACK + off.z
	var depths := _depths()
	ground_offset = depths.x
	seat_lift += clampf(depths.y - SEAT_DEPTH, -0.08, 0.1)     # a slim robot sits lower, a big monster higher
	sk.set_meta("curl_axis", _curl_axes(idx, rest))


## Bind the skins to the moved bones, and bring along what hangs from a bone (a hat, a sword).
func _rebind(old: Array[Transform3D], rest: Array[Transform3D], fit: Transform3D) -> void:
	for mi: MeshInstance3D in find_children("*", "MeshInstance3D", true, false):
		if mi.skin == null or mi.get_node_or_null(mi.skeleton) != skeleton:
			continue
		var skin := mi.skin.duplicate() as Skin
		for i in skin.get_bind_count():
			var b := skin.get_bind_bone(i)
			if str(skin.get_bind_name(i)) != "":
				b = skeleton.find_bone(skin.get_bind_name(i))
			if b < 0:
				continue
			skin.set_bind_name(i, "")
			skin.set_bind_bone(i, b)
			skin.set_bind_pose(i, rest[b].affine_inverse() * fit * old[b] * skin.get_bind_pose(i))
		mi.skin = skin
		mi.transform = Transform3D.IDENTITY
		mi.extra_cull_margin = 2.0          # its box is measured as the model came
	for c in skeleton.get_children():
		if c is BoneAttachment3D:
			var b := skeleton.find_bone(c.bone_name)
			if b < 0:
				continue
			c.bone_idx = b
			for kid in c.get_children():
				if kid is Node3D:
					kid.transform = rest[b].affine_inverse() * fit * old[b] * kid.transform


## How far below the skeleton's origin (the hip joints) the model reaches, standing: its soles, and its seat.
func _depths() -> Vector2:
	var low := 0.0
	var seat := 0.0
	var hips := skeleton.find_bone("pelvis")
	for mi: MeshInstance3D in skeleton.find_children("*", "MeshInstance3D", true, false):
		if mi.skin == null or mi.mesh == null:
			continue
		var bind: Array[Transform3D] = []
		for i in mi.skin.get_bind_count():
			bind.append(skeleton.get_bone_global_rest(maxi(0, mi.skin.get_bind_bone(i))) * mi.skin.get_bind_pose(i))
		for s in mi.mesh.get_surface_count():
			var a := mi.mesh.surface_get_arrays(s)
			var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
			if a[Mesh.ARRAY_BONES] == null or v.is_empty():
				continue
			var per: int = a[Mesh.ARRAY_BONES].size() / v.size()
			for i in range(0, v.size(), maxi(1, v.size() / 6000)):
				var most := 0
				for j in per:
					if a[Mesh.ARRAY_WEIGHTS][i * per + j] > a[Mesh.ARRAY_WEIGHTS][i * per + most]:
						most = j
				var b: int = a[Mesh.ARRAY_BONES][i * per + most]
				var at := bind[b] * v[i]
				low = minf(low, at.y)
				if mi.skin.get_bind_bone(b) == hips and absf(at.x) < 0.14 and at.y > -0.3:
					seat = minf(seat, at.y)
	return Vector2(-low, -seat)


## Finger bone name -> its own axis that curls it toward the palm (IdlePose; RiderBody finds its own).
static func _curl_axes(idx: Dictionary, rest: Array[Transform3D]) -> Dictionary:
	var out := {}
	for s: String in ["_l", "_r"]:
		if not (idx.has("index_01" + s) and idx.has("middle_01" + s) and idx.has("pinky_01" + s)):
			continue
		var along: Vector3 = (rest[idx["middle_01" + s]].origin - rest[idx["hand" + s]].origin).normalized()
		var across: Vector3 = rest[idx["index_01" + s]].origin - rest[idx["pinky_01" + s]].origin
		var axis := along.cross(along.cross(across) if s == "_l" else across.cross(along)).normalized()
		for b: String in idx:
			if b.ends_with(s) and b.get_slice("_", 0) in ["index", "middle", "ring", "pinky"]:
				out[b] = (rest[idx[b]].basis.inverse() * axis).normalized()
	return out


## The nearest straight direction (a model stands along an axis), or as it is when none is near.
static func _square(v: Vector3) -> Vector3:
	v = v.normalized()
	var a := v.abs().max_axis_index()
	var axis := Vector3.ZERO
	axis[a] = signf(v[a])
	return axis if v.dot(axis) > 0.85 else v
