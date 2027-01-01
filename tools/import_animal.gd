extends SceneTree
## Fit a generated animal model (a textured GLB from tools/tripo.sh, standing
## four-square, head toward +z) onto WildAnimal's skeleton (R44):
##   godot --headless -s tools/import_animal.gd -- <model.glb> <species> [withers_m]
##   godot --headless -s tools/import_animal.gd -- soften <species>
## Measures the model (feet, legs and their joints, belly and back, neck, head,
## tail), writes the rig those give (the shape WildAnimal walks it with), poses
## that rig at rest with WildAnimal's own code, and weights every vertex to the
## bones near it. Writes res://assets/animals/<species>.res (a skinned mesh with
## the rig in its metadata) and <species>_coat.png / _normal.png.

const OUT := "res://assets/animals/"
const TEX := 1024

## Where a model's joints are, read off its side view when it isn't built like a
## deer (paws, a brush to the ground): [forward, up] in the model file's own
## units, its middle at 0 and its soles at 0; ears [across, up, forward] base
## and tip on its left. Belongs to one model: read them again for a new one.
## Where each skull ends (from nape round behind the cheeks to the throat) and the
## neck leaves the shoulders (withers to chest): [z, y] in metres as saved, seen
## from the side. After importing an animal: `-- neck fox` (and so on).
const NECKS := {
	"fox": [[[0.317, 0.532], [0.317, 0.436], [0.354, 0.366]], [[0.12, 0.44], [0.18, 0.32], [0.24, 0.25]]],
	"deer": [[[0.534, 1.125], [0.56, 1.03], [0.63, 0.962]], [[0.34, 0.93], [0.42, 0.8], [0.5, 0.68]]],
	"rabbit": [[[0.07, 0.278], [0.094, 0.255], [0.097, 0.206], [0.122, 0.18], [0.169, 0.175]], [[0.02, 0.23], [0.06, 0.155], [0.135, 0.11]]],
	"raccoon": [[[0.158, 0.372], [0.162, 0.293], [0.186, 0.236], [0.209, 0.229]], [[-0.01, 0.36], [0.06, 0.2], [0.13, 0.15]]],
}
## A neck that curves (`-- spine deer`, last of all): the same two lines, the shoulders'
## further back so that the bend is spread, how low the neck may go, and its head's pitch there.
## A deer's neck opens like a fan instead (Bob, 2027-01-01: bent and drawn out evenly it
## "gets rubbery long"): "top" is its crest from withers to nape and "under" its front from
## the chest between the forelegs, round the breast, to the throat. Grazing, both run
## straight to the head with its nose at "nose": the crest about twice as long, the
## front shorter, as a deer's are.
const SPINES := {
	"deer": {"skull": [[0.534, 1.125], [0.56, 1.03], [0.63, 0.962]],
		"top": [[0.27, 0.915], [0.40, 0.923], [0.44, 0.956], [0.48, 1.08], [0.534, 1.125]],
		"under": [[0.30, 0.514], [0.40, 0.551], [0.457, 0.62], [0.542, 0.76], [0.63, 0.962]],
		"low": -1.05, "head": -1.85, "nose": [0.70, 0.03], "round": [0.12, 0.06]},
	"rabbit": [[[0.07, 0.278], [0.094, 0.255], [0.097, 0.206], [0.122, 0.18], [0.169, 0.175]], [[-0.03, 0.25], [0.03, 0.15], [0.11, 0.09]]],
}
## The last touches on a fitted model, in metres as saved (`-- groom fox`, once,
## after `neck`). "smooth": [across (either side), up, forward, reach, passes]
## lets a hard edge down; "sleek": [across, up, forward, reach, over how far] lights it
## as one smooth shape; "spikes": boxes [low z, high z, low y, high y, how far
## out a point may stand, passes] whose loose tufts go; "patch": [across, up, forward,
## reach, and how far off (across, up, forward) to copy the coat from].
const GROOM := {
	# (a pimple on its breast, which stood out under its neck when that came down to graze: before `-- spine deer`)
	"deer": {"smooth": [[0.0, 0.63, 0.452, 0.04, 14]], "spikes": [], "patch": []},
	"fox": {"sleek": [[0.0, 0.415, 0.172, 0.085, 0.016]], "smooth": [[0.0, 0.415, 0.172, 0.1, 220], [0.0, 0.43, 0.165, 0.075, 25], [0.045, 0.40, 0.17, 0.06, 25], [0.06, 0.36, 0.18, 0.05, 20], [0.0, 0.48, 0.23, 0.07, 6]],
		"spikes": [[0.37, 0.47, 0.40, 0.49, 0.002]],
		"graze_low": -0.3,
		"patch": [[0.07, 0.37, 0.14, 0.055, 0.0, -0.075, -0.03], [0.0, 0.435, 0.17, 0.055, 0.0, 0.0, -0.09], [0.035, 0.42, 0.17, 0.055, 0.0, 0.0, -0.09], [0.06, 0.385, 0.18, 0.05, 0.0, -0.015, -0.08]]},
	"rabbit": {"smooth": [[0.0, 0.17, 0.16, 0.04, 30], [0.0, 0.222, 0.07, 0.03, 20]], "spikes": [],
		"patch": [[0.0, 0.258, 0.098, 0.034, 0.0, -0.035, -0.13], [0.0, 0.235, 0.088, 0.024, 0.0, -0.015, -0.13]]},
	"raccoon": {"smooth": [], "spikes": [[0.215, 0.297, 0.25, 0.335, 0.0022], [0.27, 0.34, 0.2, 0.28, 0.004, 3]], "patch": []},
}
const JOINTS := {
	"fox": {"fore": [[0.226, 0.286], [0.184, 0.211], [0.203, 0.075], [0.229, 0.0]],
		"hind": [[-0.135, 0.323], [-0.09, 0.211], [-0.214, 0.102], [-0.158, 0.0]],
		"back": 0.41, "belly": 0.214, "chest": 0.3, "rump": -0.226,
		"neck": [[0.241, 0.346], [0.357, 0.462]], "nose": [0.495, 0.382], "neck_r": 0.066, "head_r": 0.052,
		"tail": [[-0.214, 0.361], [-0.474, 0.015]], "tail_r": 0.042, "tail_x": 0.043, "sway": 0.09,
		"tail_cut": 0.22, "trim": [0.367, 0.6, 0.3, 0.475, 0.009, 0.018, 0.015, 0.024, 0.42],
		"ear": [[0.058, 0.485, 0.366], [0.09, 0.553, 0.395]], "ear_r": 0.018, "leg_r": 0.022},
	# "skull" is the line from nape to throat: what is ahead of it turns with the head.
	# Drawn mid-stride: `fore2` and `hind2` are the feet of the other side (which
	# is which is measured). "line" straightens it; "trim" is where whiskers go.
	"rabbit": {"line": [[-0.5, 0.08], [-0.4, 0.055], [-0.3, 0.034], [-0.15, 0.022], [0.0, -0.003], [0.15, -0.021], [0.3, -0.047], [0.4, -0.07], [0.5, -0.097]],
		"fore": [[0.21, 0.277], [0.17, 0.172], [0.239, 0.046], [0.296, 0.0]], "fore2": [[0.17, 0.277], [0.109, 0.185], [0.122, 0.05], [0.157, 0.0]],
		"hind": [[-0.33, 0.277], [-0.265, 0.172], [-0.387, 0.137], [-0.274, 0.0]], "hind2": [[-0.24, 0.277], [-0.144, 0.181], [-0.274, 0.081], [-0.139, 0.0]],
		"back": 0.514, "belly": 0.18, "chest": 0.33, "rump": -0.44,
		"neck": [[0.222, 0.416], [0.274, 0.546]], "nose": [0.505, 0.481], "neck_r": 0.09, "head_r": 0.1,
		"tail": [[-0.44, 0.277], [-0.5, 0.268]], "tail_r": 0.03, "tail_x": 0.0, "sway": 0.03, "tail_z": -0.445,
		"ear": [[0.07, 0.616, 0.283], [0.16, 0.79, 0.255]], "ear_r": 0.035, "leg_r": 0.026,
		"trim": [0.25, 0.46, 0.25, 0.48], "dark_eyes": true, "tone": [1.5, 1.36, 1.16],
		"skull": [[0.235, 0.57], [0.35, 0.41]], "soft": [0.25, 0.5, 0.045], "squat": 0.08, "graze_low": 0.1},
	"raccoon": {"line": [[-0.5, -0.1], [-0.45, -0.078], [-0.4, -0.042], [-0.35, -0.014], [-0.28, -0.002], [0.0, 0.0], [0.2, 0.0], [0.3, -0.008], [0.4, -0.027], [0.5, -0.055]],
		"fore": [[0.196, 0.328], [0.161, 0.18], [0.213, 0.058], [0.27, 0.0]],
		"hind": [[-0.187, 0.319], [-0.117, 0.18], [-0.204, 0.058], [-0.117, 0.0]],
		"back": 0.48, "belly": 0.17, "chest": 0.29, "rump": -0.3,
		"neck": [[0.213, 0.345], [0.326, 0.432]], "nose": [0.5, 0.345], "neck_r": 0.1, "head_r": 0.085,
		"tail": [[-0.309, 0.371], [-0.5, 0.093]], "tail_r": 0.06, "tail_x": 0.04, "sway": 0.12, "tail_cut": 0.2,
		"ear": [[0.1, 0.458, 0.37], [0.12, 0.51, 0.377]], "ear_r": 0.025, "leg_r": 0.032,
		"trim": [0.343, 0.6, 0.27, 0.46, 0.02, 0.05, -0.008, 0.034, 0.4],
		"skull": [[0.25, 0.5], [0.31, 0.31]], "soft": [0.3, 0.55], "graze_low": -0.15},
}

var _brush := PackedByteArray() ## 1: the vertex is the hanging tail's
var _same := PackedInt32Array() ## the first vertex at the same place (the file splits them at texture seams)
var _edges: Array[Vector2i] = []
var _along := PackedFloat32Array() ## how far along the neck each vertex is (-1: not on it)
var _fan: Array[PackedVector2Array] = []   ## a fanning neck's crest and front, standing then grazing ([z, y])
var S := 1.0                    ## metres to one of the file's units
var P: PackedVector3Array       ## model space: metres, feet on y=0, head toward +z, centred on x
var N: PackedVector3Array
var H := 1.0
var log_lines: Array[String] = []


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var path := args[0]
	var species := args[1]
	if path == "neck":
		_neck_saved(species)
		return
	if path == "spine":
		_spine_saved(species)
		return
	if path == "groom":
		_groom_saved(species)
		return
	if path == "soften":
		_soften_saved(species)
		return
	var withers := float(args[2]) if args.size() > 2 else 0.92
	var doc := GLTFDocument.new()
	var st := GLTFState.new()
	if doc.append_from_buffer(_plain_glb(FileAccess.get_file_as_bytes(path)), "", st) != OK:
		push_error("can't read " + path)
		quit(1)
		return
	var mesh: ImporterMesh = (st.get_meshes()[0] as GLTFMesh).mesh
	var arr := mesh.get_surface_arrays(0)
	P = arr[Mesh.ARRAY_VERTEX]
	N = arr[Mesh.ARRAY_NORMAL]
	if JOINTS.has(species):
		_place(withers, JOINTS[species])
		if (JOINTS[species] as Dictionary).has("trim"):
			_trim(arr, JOINTS[species].trim)
	else:
		_normalise(withers)
	var rig := _marked(species, JOINTS[species]) if JOINTS.has(species) else _measure(species)
	# The body bone's rest origin is the model's origin across and along.
	for i in P.size():
		P[i].z -= float(rig.body_z)
	arr[Mesh.ARRAY_VERTEX] = P
	arr[Mesh.ARRAY_NORMAL] = N
	arr[Mesh.ARRAY_TANGENT] = null       # (rotated with the head: regenerated below)
	var rest := WildAnimal.rest_bones(species, rig)
	var binds: Array[Transform3D] = []
	for t in rest:
		binds.append(t.affine_inverse())
	_weights(arr, rig, rest)
	arr[Mesh.ARRAY_COLOR] = _white(P.size())
	var m := ArrayMesh.new()
	var keep := []
	keep.resize(Mesh.ARRAY_MAX)
	for k in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_TANGENT, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_COLOR,
			Mesh.ARRAY_BONES, Mesh.ARRAY_WEIGHTS, Mesh.ARRAY_INDEX]:
		keep[k] = arr[k]
	var stool := SurfaceTool.new()
	stool.create_from_arrays(keep)
	stool.generate_tangents()
	keep = stool.commit_to_arrays()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, keep)
	if (JOINTS.get(species, {}) as Dictionary).has("hind2"):
		_level(rig)
	if (JOINTS.get(species, {}) as Dictionary).has("squat"):
		rig["squat"] = float(JOINTS[species].squat) * S          # (how it sits, not how it was drawn)
	if (JOINTS.get(species, {}) as Dictionary).has("graze_low"):
		rig["graze_low"] = JOINTS[species].graze_low
	m.set_meta("rig", rig)
	m.set_meta("binds", binds)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var err := ResourceSaver.save(m, OUT + species + ".res", ResourceSaver.FLAG_COMPRESS)
	_textures(st, species)
	_finish(species, P.size(), err)


## Tripo packs the tangents in small integers, which Godot won't read; they are
## made again here anyway, so the file is read without them.
static func _plain_glb(glb: PackedByteArray) -> PackedByteArray:
	var n := glb.decode_u32(12)
	var j: Dictionary = JSON.parse_string(glb.slice(20, 20 + n).get_string_from_utf8())
	if not (j.get("extensionsRequired", []) as Array).has("KHR_mesh_quantization"):
		return glb
	for m: Dictionary in j.meshes:
		for pr: Dictionary in m.primitives:
			(pr.attributes as Dictionary).erase("TANGENT")
	j.erase("extensionsRequired")
	j.erase("extensionsUsed")
	var txt := JSON.stringify(j).to_utf8_buffer()
	while txt.size() % 4 != 0:
		txt.append(32)
	var out := glb.slice(0, 20)
	out.encode_u32(12, txt.size())
	out.append_array(txt)
	out.append_array(glb.slice(20 + n))
	out.encode_u32(8, out.size())
	return out


## A model fitted before _soften was there: only its weights are redone.
func _neck_saved(name: String) -> void:
	var file := "res://assets/animals/%s.res" % name
	var old := load(file) as ArrayMesh
	var arr := old.surface_get_arrays(0)
	P = arr[Mesh.ARRAY_VERTEX]
	var bones: PackedInt32Array = arr[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = arr[Mesh.ARRAY_WEIGHTS]
	_share_neck(arr, bones, weights, NECKS[name])
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	m.surface_set_material(0, old.surface_get_material(0))
	for k in old.get_meta_list():
		m.set_meta(k, old.get_meta(k))
	_finish(name, P.size(), ResourceSaver.save(m, file, ResourceSaver.FLAG_COMPRESS))


## Gives a fitted model's neck a spine of its own: joints down the middle of it, and
## its skin shared among them.
func _spine_saved(name: String) -> void:
	var file := OUT + name + ".res"
	var old := load(file) as ArrayMesh
	var arr := old.surface_get_arrays(0)
	P = arr[Mesh.ARRAY_VERTEX]
	var bones: PackedInt32Array = arr[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = arr[Mesh.ARRAY_WEIGHTS]
	var rig: Dictionary = old.get_meta("rig")
	for k in ["spine", "skull_at", "spine_low", "spine_bend", "rail_turn", "rail_at", "rail_move"]:
		rig.erase(k)
	var rest := WildAnimal.rest_bones(name, rig)
	var to_body := rest[AnimalGen.BODY].affine_inverse()
	var line: Array[Vector3] = []
	if SPINES[name] is Dictionary:
		var s: Dictionary = SPINES[name]
		_fan = [_line(s.top), _line(s.under)]
		_share_neck(arr, bones, weights, [s.skull, [s.top[0], s.under[0]]], true)
		# The joints lie a third of the way up from the front of the neck, where its
		# length hardly changes: each where one bone gives way to the next.
		var joints: Array[Vector3] = []
		for j in AnimalGen.SPINE + 1:
			var sec := _section((j + 0.5) / (AnimalGen.SPINE + 1.0), 0)
			joints.append(_side(sec[0].lerp(sec[1], FAN_JOINT if j < AnimalGen.SPINE else 0.5)))
			line.append(to_body * joints[j])
		rig["spine"] = line
		rig["skull_at"] = rest[AnimalGen.HEAD].affine_inverse() * joints[-1]
		# Grazing: the head with its nose in the grass, and the crest and front run straight to it.
		var head := rest[AnimalGen.HEAD]
		var hz := head.basis.z
		var turn := Basis(Vector3.RIGHT, atan2(hz.y, hz.z) - float(s.head))
		var nose := Vector3(0.0, s.nose[1], s.nose[0])
		var graze := Transform3D(turn * head.basis, nose - turn * hz * float(rig.head[0])) * head.affine_inverse()
		_fan.append(_rounded(_fan[0][0], _flat(graze * _side(_fan[0][-1])), s.round[0]))
		_fan.append(_rounded(_fan[1][0], _flat(graze * _side(_fan[1][-1])), s.round[1]))
		log_lines.append("grazing, nape %s throat %s" % [_fan[2][-1], _fan[3][-1]])
		var low: Array[Vector3] = []
		var bend: Array[float] = []
		for j in AnimalGen.SPINE:
			var move := _fan_move((j + 1.0) / (AnimalGen.SPINE + 1.0))
			low.append(to_body * (move * joints[j]))
			bend.append(-move.basis.get_euler().x)
			log_lines.append("joint %d at %s, grazing %s turned %.2f" % [j, joints[j], move * joints[j], bend[j]])
		low.append(to_body * (graze * joints[-1]))
		rig["spine_low"] = low
		rig["spine_bend"] = bend
		rig["graze_low"] = s.low
		rig["graze_head"] = s.head
		# The skin's own joints, along the front (then the crest): each goes with its line,
		# so what lies on the line keeps its shape. Kept as seen from the spine's joints.
		var stood := WildAnimal.rest_bones(name, rig)
		var grazing := WildAnimal.rest_bones(name, rig, s.low, s.head)
		var turns := PackedFloat32Array()
		var at := PackedVector3Array()
		var moves := PackedVector3Array()
		for k in 2 * AnimalGen.SPINE:
			var j := k % AnimalGen.SPINE
			var side := 1 - k / AnimalGen.SPINE
			var t := (j + 1.0) / (AnimalGen.SPINE + 1.0)
			var from := grazing[AnimalGen.SPINE0 + j].affine_inverse() * _rail_move(side, t, FAN_WITH[side][j]) * stood[AnimalGen.SPINE0 + j]
			var z := from.basis.z
			turns.append(atan2(z.y, z.z))
			at.append(stood[AnimalGen.SPINE0 + j].affine_inverse() * _side(_rail(_fan[side], t)))
			moves.append(grazing[AnimalGen.SPINE0 + j].affine_inverse() * _side(_rail(_fan[side + 2], t)) - at[k])
			log_lines.append("%s %d at %s turned %.2f moved %s" % ["front" if k < AnimalGen.SPINE else "crest", j, at[k], turns[k], moves[k]])
		rig["rail_turn"] = turns
		rig["rail_at"] = at
		rig["rail_move"] = moves
	else:
		_share_neck(arr, bones, weights, SPINES[name], true)
		for j in AnimalGen.SPINE + 1:
			var want := (j + 0.5) / (AnimalGen.SPINE + 1.0)      # where one bone gives way to the next
			var lo := Vector3(0, INF, INF)
			var hi := Vector3(0, -INF, -INF)
			for v in P.size():
				if absf(_along[v] - want) < 0.03:
					lo = lo.min(P[v])
					hi = hi.max(P[v])
			var mid := (lo + hi) * 0.5
			line.append(to_body * Vector3(0.0, mid.y, mid.z))
			log_lines.append("joint %d at %s" % [j, mid])
		rig["spine"] = line
		rig["skull_at"] = rest[AnimalGen.HEAD].affine_inverse() * (rest[AnimalGen.BODY] * line[-1])
		if SPINES[name].size() > 2:
			rig["graze_low"] = SPINES[name][2]
		if SPINES[name].size() > 3:
			rig["graze_head"] = SPINES[name][3]
	var binds: Array[Transform3D] = []
	for t in WildAnimal.rest_bones(name, rig):
		binds.append(t.affine_inverse())
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	m.surface_set_material(0, old.surface_get_material(0))
	m.set_meta("rig", rig)
	m.set_meta("binds", binds)
	_finish(name, P.size(), ResourceSaver.save(m, file, ResourceSaver.FLAG_COMPRESS))


const FAN_JOINT := 0.33
const FAN_WITH := [[1.0, 1.0, 1.0, 0.8, 0.5], [0.4, 0.8, 1.0, 0.75, 0.4]]    ## crest, front: see _rail_move


static func _line(points: Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for q: Array in points:
		out.append(Vector2(q[0], q[1]))
	return out


static func _side(q: Vector2) -> Vector3:
	return Vector3(0.0, q.y, q.x)


static func _flat(p: Vector3) -> Vector2:
	return Vector2(p.z, p.y)


## A straight line from a level back (or belly) down to the head, its corner rounded over r.
static func _rounded(from: Vector2, to: Vector2, r: float) -> PackedVector2Array:
	var corner := from + Vector2(r, 0.0)
	var on := corner + (to - corner).normalized() * r
	var out := PackedVector2Array()
	for i in 9:
		var t := i / 8.0
		out.append(from.lerp(corner, t).lerp(corner.lerp(on, t), t))
	out.append(to)
	return out


## The point a share t of the way along a line.
static func _rail(l: PackedVector2Array, t: float) -> Vector2:
	var whole := 0.0
	for i in l.size() - 1:
		whole += l[i].distance_to(l[i + 1])
	var left := clampf(t, 0.0, 1.0) * whole
	for i in l.size() - 1:
		var d := l[i].distance_to(l[i + 1])
		if left <= d or i == l.size() - 2:
			return l[i].lerp(l[i + 1], left / maxf(d, 1e-6))
		left -= d
	return l[-1]


## A fanning neck's section t of the way along it, from its front to its crest: as it
## stands (pose 0) or grazing (2).
func _section(t: float, pose: int) -> Array[Vector2]:
	return [_rail(_fan[pose + 1], t), _rail(_fan[pose], t)]


## How far along a fanning neck a point is: the section through it (-1 behind the first).
func _fan_at(q: Vector2) -> float:
	var ahead := func(t: float) -> bool:
		var sec := _section(t, 0)
		return (sec[1] - sec[0]).cross(q - sec[0]) < 0.0
	if not ahead.call(0.0):
		return -1.0
	if ahead.call(1.0):
		return 1.0
	var lo := 0.0
	var hi := 1.0
	for i in 24:
		var mid := (lo + hi) * 0.5
		if ahead.call(mid):
			lo = mid
		else:
			hi = mid
	return lo


## Where a fanning neck's section goes as the head comes down: turned as the line from
## its front to its crest turns, and carried with a point of it.
func _fan_move(t: float) -> Transform3D:
	var a := _section(t, 0)
	var b := _section(t, 2)
	var turn := Basis(Vector3.RIGHT, (a[1] - a[0]).angle() - (b[1] - b[0]).angle())
	return Transform3D(turn, _side(b[0].lerp(b[1], FAN_JOINT)) - turn * _side(a[0].lerp(a[1], FAN_JOINT)))


## How a place on a fanning neck's crest (line 0) or front (1) goes as the head comes
## down: along its line, and turned as the line is there (`with` 1) or only as the
## neck's section is (0): nearer that where it meets the body or the skull, which
## turn less than the line does.
func _rail_move(line: int, t: float, with: float) -> Transform3D:
	var e := 0.5 / (AnimalGen.SPINE + 1.0)
	var was := _rail(_fan[line], t + e) - _rail(_fan[line], t - e)
	var now := _rail(_fan[line + 2], t + e) - _rail(_fan[line + 2], t - e)
	var section := atan2(_fan_move(t).basis.z.y, _fan_move(t).basis.z.z)
	var turn := Basis(Vector3.RIGHT, -lerpf(section, angle_difference(was.angle(), now.angle()), with))
	return Transform3D(turn, _side(_rail(_fan[line + 2], t)) - turn * _side(_rail(_fan[line], t)))


## Shares a turn of the head evenly along the neck: ahead of the skull's line all
## is the head's (its ears aside), behind the shoulders' all is the body's, and
## between them the skin goes over from one to the next by how far along it is.
func _share_neck(arr: Array, bones: PackedInt32Array, weights: PackedFloat32Array, lines: Array, spine := false) -> void:
	var skull := PackedVector2Array()
	var root := PackedVector2Array()
	for q: Array in lines[0]:
		skull.append(Vector2(q[0], q[1]))
	for q: Array in lines[1]:
		root.append(Vector2(q[0], q[1]))
	var past := func(l: PackedVector2Array, corners: Array) -> PackedVector2Array:
		var o := PackedVector2Array([l[0] + (l[0] - l[1]).normalized() * 9.0])
		o.append_array(l)
		o.append(l[-1] + (l[-1] - l[-2]).normalized() * 9.0)
		o.append_array(PackedVector2Array(corners))
		return o
	var head: PackedVector2Array = past.call(skull, [Vector2(20, 0), Vector2(20, 20), Vector2(0, 20)])
	var body: PackedVector2Array = past.call(root, [Vector2(20, -20), Vector2(-20, -20), Vector2(-20, 20)])
	var off := func(q: Vector2, l: PackedVector2Array) -> float:
		var d := INF
		for i in l.size() - 1:
			d = minf(d, q.distance_to(Geometry2D.get_closest_point_to_segment(q, l[i], l[i + 1])))
		return d
	var TRUNK := [AnimalGen.BODY, AnimalGen.NECK, AnimalGen.NECK2, AnimalGen.HEAD]
	if spine:
		TRUNK = [AnimalGen.BODY]
		TRUNK.append_array(range(AnimalGen.SPINE0, AnimalGen.SPINE0 + AnimalGen.SPINE))
		TRUNK.append(AnimalGen.HEAD)
	_along.resize(P.size())
	_along.fill(-1.0)
	for v in P.size():
		var q := Vector2(P[v].z, P[v].y)
		var in_head := Geometry2D.is_point_in_polygon(q, head)
		var fan := 1.0 if _fan.is_empty() or in_head else _fan_at(q)
		if fan < 0.0 or (_fan.is_empty() and Geometry2D.is_point_in_polygon(q, body)):
			# (whatever the neck had here goes to the body)
			for k in 4:
				if bones[v * 4 + k] in TRUNK or bones[v * 4 + k] in [AnimalGen.NECK, AnimalGen.NECK2] or bones[v * 4 + k] in [AnimalGen.EAR_L, AnimalGen.EAR_R]:
					bones[v * 4 + k] = AnimalGen.BODY
			continue
		var u := 1.0
		if not _fan.is_empty():
			u = fan
		elif not in_head:
			var a: float = off.call(q, root)
			u = a / maxf(a + float(off.call(q, skull)), 1e-6)
			u = lerpf(u, smoothstep(0.0, 1.0, u), 0.5)
		_along[v] = u
		var ear := 0.0
		var ear_bone := AnimalGen.EAR_L
		var legs := {}
		for k in 4:
			var b := bones[v * 4 + k]
			var w := weights[v * 4 + k]
			if b == AnimalGen.EAR_L or b == AnimalGen.EAR_R:
				ear += w
				ear_bone = b if w >= ear * 0.5 else ear_bone
			elif b >= AnimalGen.LEG0 and b < AnimalGen.NECK2:
				legs[b] = float(legs.get(b, 0.0)) + w
		var leg := AnimalGen.LEG0
		for b: int in legs:
			if float(legs[b]) > float(legs.get(leg, 0.0)):
				leg = b
		var lw := float(legs.get(leg, 0.0)) * (1.0 - smoothstep(0.0, 0.4, u))
		var ew := ear * smoothstep(0.9, 1.0, u)
		var at := minf(u, 0.99999) * (TRUNK.size() - 1)
		var i := int(at)
		var rest := 1.0 - lw - ew
		bones[v * 4] = TRUNK[i]
		weights[v * 4] = rest * (1.0 - (at - i))
		bones[v * 4 + 1] = TRUNK[i + 1]
		weights[v * 4 + 1] = rest * (at - i)
		bones[v * 4 + 2] = ear_bone if ew > 0.0 else leg
		weights[v * 4 + 2] = ew if ew > 0.0 else lw
		bones[v * 4 + 3] = 0
		weights[v * 4 + 3] = 0.0
		if not _fan.is_empty() and not in_head:
			# A fanning neck's skin hangs on two lines of joints: its front's, and toward the
			# top its crest's. (Its root is among the forelegs: each of their bones keeps its own.)
			var sec := _section(u, 0)
			var up := smoothstep(0.0, 1.0, (q - sec[0]).dot(sec[1] - sec[0]) / (sec[1] - sec[0]).length_squared())
			var fade := 1.0 - smoothstep(0.03, 0.16, u)
			var share := {ear_bone: ew}
			var held := ew
			for b: int in legs:
				share[b] = float(legs[b]) * fade
				held += float(legs[b]) * fade
			for k in 2:
				var b := bones[v * 4 + k]
				var w := weights[v * 4 + k] / maxf(rest, 1e-6) * (1.0 - held)
				if b >= AnimalGen.SPINE0:
					share[b] = w * (1.0 - up)
					share[b - AnimalGen.SPINE0 + AnimalGen.CREST0] = w * up
				else:
					share[b] = float(share.get(b, 0.0)) + w
			var most: Array = share.keys()
			most.sort_custom(func(a: int, b: int) -> bool: return float(share[a]) > float(share[b]))
			var sum := 0.0
			for k in mini(4, most.size()):
				sum += float(share[most[k]])
			for k in 4:
				bones[v * 4 + k] = most[k] if k < most.size() else 0
				weights[v * 4 + k] = float(share[most[k]]) / sum if k < most.size() else 0.0
	arr[Mesh.ARRAY_BONES] = bones
	arr[Mesh.ARRAY_WEIGHTS] = weights


func _soften_saved(name: String) -> void:
	var path := OUT + name + ".res"
	var old: ArrayMesh = load(path)
	var arr := old.surface_get_arrays(0)
	P = arr[Mesh.ARRAY_VERTEX]
	_find_edges(arr[Mesh.ARRAY_INDEX])
	var rig: Dictionary = (load(OUT + name + ".res") as ArrayMesh).get_meta("rig")
	_soften(arr, arr[Mesh.ARRAY_BONES], arr[Mesh.ARRAY_WEIGHTS], float(rig.hip))
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	for k in old.get_meta_list():
		m.set_meta(k, old.get_meta(k))
	_finish(name, P.size(), ResourceSaver.save(m, path, ResourceSaver.FLAG_COMPRESS))


func _groom_saved(name: String) -> void:
	var file := OUT + name + ".res"
	var old := load(file) as ArrayMesh
	var arr := old.surface_get_arrays(0)
	P = arr[Mesh.ARRAY_VERTEX]
	N = arr[Mesh.ARRAY_NORMAL]
	var index: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	_find_edges(index)
	var todo: Dictionary = GROOM[name]
	for s: Array in todo.smooth:
		var give := {}
		for v in P.size():
			if _same[v] == v:
				var d := Vector3(absf(P[v].x), P[v].y, P[v].z).distance_to(Vector3(s[0], s[1], s[2]))
				if d < float(s[3]):
					give[v] = 1.0 - smoothstep(0.4, 1.0, d / float(s[3]))
		_even(give, int(s[4]))
	for b: Array in todo.spikes:
		var box := {}
		for v in P.size():
			if _same[v] == v and P[v].z > float(b[0]) and P[v].z < float(b[1]) and P[v].y > float(b[2]) and P[v].y < float(b[3]):
				box[v] = 1.0
		for round_ in 3:
			var was := P.duplicate()
			_even(box, int(b[5]) if b.size() > 5 else 25)
			var out := {}
			for v: int in box:
				if was[v].distance_to(P[v]) > float(b[4]):
					out[v] = 1.0
			for e in _edges:                       # (and where each is rooted)
				if out.get(e.x, 0.0) == 1.0 and not out.has(e.y) and box.has(e.y):
					out[e.y] = 0.5
				elif out.get(e.y, 0.0) == 1.0 and not out.has(e.x) and box.has(e.x):
					out[e.x] = 0.5
			log_lines.append("%d points of tufts" % out.size())
			for v: int in box:
				P[v] = was[v].lerp(P[v], float(out.get(v, 0.0)))
	for v in P.size():
		P[v] = P[_same[v]]
	var n := PackedVector3Array()
	n.resize(P.size())
	for t in range(0, index.size(), 3):
		var f := (P[index[t + 2]] - P[index[t]]).cross(P[index[t + 1]] - P[index[t]])
		for k in 3:
			n[_same[index[t + k]]] += f
	var was_at: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var moved := {}
	for v in P.size():
		if P[v] != was_at[v]:
			moved[_same[v]] = true
	for v in P.size():
		if moved.has(_same[v]):
			N[v] = n[_same[v]].normalized()
	for s: Array in todo.get("sleek", []):
		_sleek(s, n)
	arr[Mesh.ARRAY_VERTEX] = P
	arr[Mesh.ARRAY_NORMAL] = N
	for s: Array in todo.patch:
		_patch(name, arr, s)
	arr[Mesh.ARRAY_TANGENT] = null
	var st := SurfaceTool.new()
	st.create_from_arrays(arr)
	st.generate_tangents()
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, st.commit_to_arrays())
	m.surface_set_material(0, old.surface_get_material(0))
	for k in old.get_meta_list():
		m.set_meta(k, old.get_meta(k))
	if todo.has("graze_low"):
		var rig: Dictionary = m.get_meta("rig")
		rig["graze_low"] = todo.graze_low
		m.set_meta("rig", rig)
	_finish(name, P.size(), ResourceSaver.save(m, file, ResourceSaver.FLAG_COMPRESS))


## Each of these points toward the middle of its neighbours, as far as it gives.
func _even(give: Dictionary, passes: int) -> void:
	var near: Array[Vector2i] = []
	for e in _edges:
		if give.has(e.x) or give.has(e.y):
			near.append(e)
	for pass_ in passes:
		var sum := {}
		var n := {}
		for e in near:
			for w: Vector2i in [e, Vector2i(e.y, e.x)]:
				if give.has(w.x):
					sum[w.x] = (sum.get(w.x, Vector3.ZERO) as Vector3) + P[w.y]
					n[w.x] = int(n.get(w.x, 0)) + 1
		for v: int in sum:
			P[v] = P[v].lerp((sum[v] as Vector3) / int(n[v]), 0.5 * float(give[v]))


## Lights the skin here as the smooth shape it makes, whatever small folds are left in it.
func _sleek(s: Array, n: PackedVector3Array) -> void:
	var near: Array[int] = []
	for v in P.size():
		if _same[v] == v and Vector3(absf(P[v].x), P[v].y, P[v].z).distance_to(Vector3(s[0], s[1], s[2])) < float(s[3]) + float(s[4]):
			near.append(v)
	for v in P.size():
		var d := Vector3(absf(P[v].x), P[v].y, P[v].z).distance_to(Vector3(s[0], s[1], s[2])) / float(s[3])
		if d >= 1.0:
			continue
		var sum := Vector3.ZERO
		for w in near:
			var far := P[v].distance_squared_to(P[w]) / (float(s[4]) * float(s[4]))
			if far < 1.0:
				sum += n[w] * (1.0 - far)
		N[v] = N[v].lerp(sum.normalized(), 1.0 - smoothstep(0.5, 1.0, d)).normalized()


## Copies the coat from one place on the skin onto another (both sides), fading at its edge.
func _patch(name: String, arr: Array, s: Array) -> void:
	var uv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
	var index: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	var file := ProjectSettings.globalize_path(OUT + name)
	var at := Vector3(s[0], s[1], s[2])
	var by := Vector3(s[4], s[5], s[6])
	var reach := float(s[3])
	var from: Array[int] = []                       # triangles the coat may come from
	for t in range(0, index.size(), 3):
		var c := (P[index[t]] + P[index[t + 1]] + P[index[t + 2]]) / 3.0
		if Vector3(absf(c.x), c.y, c.z).distance_to(at + by) < reach * 1.8:
			from.append(t)
	var coat := Image.load_from_file(file + "_coat.png")
	var bumps := Image.load_from_file(file + "_normal.png")
	var size := Vector2(coat.get_size())
	var new_coat := coat.duplicate() as Image
	var new_bumps := bumps.duplicate() as Image
	var done := 0
	for t in range(0, index.size(), 3):
		var a := P[index[t]]
		var b := P[index[t + 1]]
		var c := P[index[t + 2]]
		var mid := (a + b + c) / 3.0
		if Vector3(absf(mid.x), mid.y, mid.z).distance_to(at) > reach + 0.01:
			continue
		var ua := uv[index[t]] * size
		var ub := uv[index[t + 1]] * size
		var uc := uv[index[t + 2]] * size
		var lo := ua.min(ub).min(uc).floor() - Vector2.ONE
		var hi := ua.max(ub).max(uc).ceil() + Vector2.ONE
		var area := (ub - ua).cross(uc - ua)
		if absf(area) < 1e-6:
			continue
		for y in range(int(lo.y), int(hi.y) + 1):
			for x in range(int(lo.x), int(hi.x) + 1):
				var q := Vector2(x + 0.5, y + 0.5)
				var wb := (q - ua).cross(uc - ua) / area
				var wc := (ub - ua).cross(q - ua) / area
				if wb < -0.15 or wc < -0.15 or wb + wc > 1.15:
					continue
				var p := a + (b - a) * wb + (c - a) * wc
				var d := Vector3(absf(p.x), p.y, p.z).distance_to(at) / reach
				if d >= 1.0:
					continue
				var want := p + by
				var best := INF
				var src := Vector2.ZERO
				for f in from:
					var fa := P[index[f]]
					var fc := (fa + P[index[f + 1]] + P[index[f + 2]]) / 3.0
					if fc.distance_squared_to(want) > 0.0012:
						continue
					var e1 := P[index[f + 1]] - fa
					var e2 := P[index[f + 2]] - fa
					var g := Vector3(e1.dot(e1), e1.dot(e2), e2.dot(e2))
					var det := g.x * g.z - g.y * g.y
					if det < 1e-18:
						continue
					var o := want - fa
					var sb := clampf((g.z * o.dot(e1) - g.y * o.dot(e2)) / det, 0.0, 1.0)
					var sc := clampf((g.x * o.dot(e2) - g.y * o.dot(e1)) / det, 0.0, 1.0 - sb)
					var off := (fa + e1 * sb + e2 * sc).distance_squared_to(want)
					if off < best:
						best = off
						src = uv[index[f]] + (uv[index[f + 1]] - uv[index[f]]) * sb + (uv[index[f + 2]] - uv[index[f]]) * sc
				if best == INF:
					continue
				var k := 1.0 - smoothstep(0.55, 1.0, d)
				var to := Vector2i(posmod(x, int(size.x)), posmod(y, int(size.y)))
				var sp := Vector2i((src * size).clamp(Vector2.ZERO, size - Vector2.ONE))
				new_coat.set_pixelv(to, coat.get_pixelv(to).lerp(coat.get_pixelv(sp), k))
				new_bumps.set_pixelv(to, bumps.get_pixelv(to).lerp(bumps.get_pixelv(sp), k))
				done += 1
	new_coat.save_png(file + "_coat.png")
	new_bumps.save_png(file + "_normal.png")
	log_lines.append("patched %d px at %s" % [done, at])


func _finish(name: String, n: int, err: int) -> void:
	for l in log_lines:
		print(l)
	print("saved %s.res (%d verts, err %d)" % [name, n, err])
	quit(0)


func _white(n: int) -> PackedColorArray:
	var c := PackedColorArray()
	c.resize(n)
	c.fill(Color.WHITE)
	return c


## Feet on the ground, centred across, scaled so the back at the withers stands `withers` high.
func _normalise(withers: float) -> void:
	var lo := Vector3(INF, INF, INF)
	var hi := -lo
	for p in P:
		lo = lo.min(p)
		hi = hi.max(p)
	var shift := Vector3((lo.x + hi.x) * 0.5, lo.y, (lo.z + hi.z) * 0.5)
	for i in P.size():
		P[i] -= shift
	# Centred across on its feet (a turned head would pull the box's middle aside).
	var feet := _feet()
	var mx := (feet[0].x + feet[1].x + feet[2].x + feet[3].x) * 0.25
	for i in P.size():
		P[i].x -= mx
	# The withers: the back's top just behind the forefeet (above them the neck rises).
	var fz := (feet[0].z + feet[1].z) * 0.5
	var top := _back(fz - 0.06 * (hi.y - lo.y))
	var s := withers / top
	for i in P.size():
		P[i] *= s
	H = (hi.y - lo.y) * s
	log_lines.append("scale %.3f, height %.2f m" % [s, H])


## The same for a model with marked joints: its own middle and its marked back.
func _place(withers: float, j: Dictionary) -> void:
	var lo := Vector3(INF, INF, INF)
	var hi := -lo
	for p in P:
		lo = lo.min(p)
		hi = hi.max(p)
	S = withers / float(j.back)
	if j.has("line"):
		straighten(P, N, j.line)
		lo.y = -INF                      # (centred already)
		for p in P:
			lo.y = p.y if lo.y == -INF else minf(lo.y, p.y)
		lo = Vector3(0.0, lo.y, 0.0)
		hi = Vector3(0.0, hi.y, 0.0)
	var shift := Vector3((lo.x + hi.x) * 0.5, lo.y, (lo.z + hi.z) * 0.5)
	for i in P.size():
		P[i] = (P[i] - shift) * S
	H = (hi.y - lo.y) * S
	log_lines.append("scale %.3f, height %.2f m, joints as marked" % [S, H])


## A model that came facing the other way and not quite straight (a rump swung
## aside, a tail held to one side, a turned head): turned round, and unbent along
## its middle line, marked from above as [z, x] once turned.
static func straighten(p: PackedVector3Array, n: PackedVector3Array, line: Array) -> void:
	var at: Array[Vector2] = []           # the line, finely: x across, y along
	var far: Array[float] = []            # how far along it
	var steps := 240
	for i in steps + 1:
		var z := lerpf(-0.6, 0.6, i / float(steps))
		var k := 0
		while k < line.size() - 2 and z > float(line[k + 1][0]):
			k += 1
		var pt := func(m: int) -> Vector2: return Vector2(line[clampi(m, 0, line.size() - 1)][1], line[clampi(m, 0, line.size() - 1)][0])
		var a: Vector2 = pt.call(k)
		var b: Vector2 = pt.call(k + 1)
		var t := (z - a.y) / (b.y - a.y)
		var x := lerpf(a.x, b.x, t)
		if t >= 0.0 and t <= 1.0:
			var before: Vector2 = pt.call(k - 1)
			var after: Vector2 = pt.call(k + 2)
			var sl0 := (b.x - before.x) / (b.y - before.y)
			var sl1 := (after.x - a.x) / (after.y - a.y)
			var w := b.y - a.y
			var t2 := t * t
			var t3 := t2 * t
			x = (2.0 * t3 - 3.0 * t2 + 1.0) * a.x + (t3 - 2.0 * t2 + t) * w * sl0 + (3.0 * t2 - 2.0 * t3) * b.x + (t3 - t2) * w * sl1
		at.append(Vector2(x, z))
		far.append(0.0 if i == 0 else far[-1] + at[i].distance_to(at[i - 1]))
	var middle: float = far[steps / 2]
	for i in p.size():
		var q := Vector2(-p[i].x, -p[i].z)
		var best := 0
		var near := INF
		for m in steps:
			var d := q.distance_squared_to((at[m] + at[m + 1]) * 0.5)
			if d < near:
				near = d
				best = m
		var dir := (at[best + 1] - at[best]).normalized()
		var off := q - at[best]
		p[i] = Vector3(off.x * dir.y - off.y * dir.x, p[i].y, far[best] - middle + off.dot(dir))
		var m2 := Vector2(-n[i].x, -n[i].z)
		n[i] = Vector3(m2.x * dir.y - m2.y * dir.x, n[i].y, m2.dot(dir))


## The rig from marked joints; how far across each leg's joints lie is measured.
func _marked(species: String, j: Dictionary) -> Dictionary:
	var at := func(p: Array) -> Vector3: return Vector3(0.0, float(p[1]), float(p[0])) * S
	var R := (float(j.back) - float(j.belly)) * 0.5 * S
	var cy := (float(j.back) + float(j.belly)) * 0.5 * S
	var mid_z := 0.0
	for k in ["fore", "fore2" if j.has("fore2") else "fore", "hind", "hind2" if j.has("hind2") else "hind"]:
		mid_z += float(j[k][3][0]) * 0.25 * S
	var body_c := Vector3(0.0, cy, mid_z)
	var hips: Array[Vector3] = []
	var feet: Array[Vector2] = []
	var angles: Array[float] = []
	var lens := [[0.0, 0.0, 0.0], [0.0, 0.0, 0.0]]
	for i in 4:
		var side := 1.0 if i % 2 == 0 else -1.0
		var pts: Array[Vector3] = []
		var leg := "fore" if i < 2 else "hind"
		if j.has(leg + "2") and _side_of(at.call(j[leg][3])) != side:
			leg += "2"
		for k in 4:
			var c: Vector3 = at.call(j[leg][k])
			var x := 0.0
			var n := 0
			for p in P:
				if p.x * side > 0.0 and (k < 3 or absf(p.x) > float(j.tail_x) * S) and Vector2(p.z - c.z, p.y - c.y).length() < 0.03 * S:
					x += p.x
					n += 1
			c.x = x / maxf(n, 1)
			pts.append(c)
		pts[0].x = pts[1].x * 0.85
		hips.append(pts[0] - body_c)
		feet.append(Vector2(pts[3].x, pts[3].z - mid_z))
		for k in 3:
			lens[i / 2][k] += pts[k].distance_to(pts[k + 1]) * 0.5
		var fd := (pts[3] - pts[2]).normalized()
		angles.append(atan2(fd.z, -fd.y))
		log_lines.append("leg %d: %s angle %.2f" % [i, pts, angles[-1]])
	var wide := 0.0
	for p in P:
		if absf(p.z - mid_z) < 0.03 * S and absf(p.y - cy) < R * 0.3:
			wide = maxf(wide, absf(p.x))
	var base: Vector3 = at.call(j.neck[0])
	var poll: Vector3 = at.call(j.neck[1])
	var nose: Vector3 = at.call(j.nose)
	var t0: Vector3 = at.call(j.tail[0])
	var t1: Vector3 = at.call(j.tail[1])
	var neck_up := atan2(poll.y - base.y, poll.z - base.z)
	var head := atan2(nose.y - poll.y, nose.z - poll.z)
	# The ears' roots in the head's space (its z along the nose).
	var ears: Array[Vector3] = []
	var hz := Vector3(0.0, sin(head), cos(head))
	var hb := Basis(Vector3.RIGHT, hz.cross(Vector3.RIGHT), hz)
	for side in [1.0, -1.0]:
		var e := Vector3(float(j.ear[0][0]) * side, float(j.ear[0][1]), float(j.ear[0][2])) * S
		ears.append(hb.inverse() * (e - poll))
	log_lines.append("body: R %.3f wide %.3f neck_up %.2f head %.2f" % [R, wide, neck_up, head])
	return {"len": (float(j.chest) - float(j.rump)) * S, "r": R, "w": wide / R, "hip": cy - R * AnimalGen.HIP_IN,
		"fore": lens[0], "hind": lens[1], "leg_r": float(j.leg_r) * S, "foot_angle": (angles[0] + angles[1]) * 0.5,
		"foot_angles": angles, "neck": [base.distance_to(poll), float(j.neck_r) * S],
		"head": [poll.distance_to(nose), float(j.head_r) * S], "snout": AnimalGen.SHAPES[species].snout,
		"ears": [_ear(j, 1).distance_to(_ear(j, 0)), float(j.ear_r) * S], "tail": [t0.distance_to(t1), float(j.tail_r) * S, 1.0],
		"neck_up": neck_up, "head_rest": head - neck_up * 0.35, "tail_rest": atan2(t1.y - t0.y, t0.z - t1.z),
		"hips": hips, "feet": feet, "neck_at": base - body_c, "tail_at": t0 - body_c, "ear_at": ears, "body_z": mid_z,
		"sway": float(j.sway), "marks": species}


## Which side of the animal a foot at this point is on.
func _side_of(c: Vector3) -> float:
	var x := 0.0
	for p in P:
		if Vector2(p.z - c.z, p.y - c.y).length() < 0.03 * S:
			x += p.x
	return signf(x)


## Feet drawn mid-stride, brought level: where they stand in the game, once the
## skin has been bound to them as drawn.
func _level(rig: Dictionary) -> void:
	for i in [0, 2]:
		var z := (float(rig.feet[i].y) + float(rig.feet[i + 1].y)) * 0.5
		var hz := (float(rig.hips[i].z) + float(rig.hips[i + 1].z)) * 0.5
		var a := (float(rig.foot_angles[i]) + float(rig.foot_angles[i + 1])) * 0.5
		for k in [i, i + 1]:
			rig.feet[k].y = z
			rig.hips[k].z = hz
			rig.foot_angles[k] = a


## Takes the whiskers off: in the marked box, whatever is thinner than any part of
## an animal (skin close behind skin; a crease has air between), with any scraps
## that leaves loose. The skin is closed again where they were rooted.
func _trim(arr: Array, box: Array) -> void:
	var index: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	_find_edges(index)
	var within := PackedInt32Array()
	for i in P.size():
		var q := P[i] / S
		if q.z > float(box[0]) and q.z < float(box[1]) and q.y > float(box[2]) and q.y < float(box[3]):
			within.append(i)
	var thin := {}
	for a in within:
		for b in within:
			var to := P[b] - P[a]
			if to.length_squared() < pow((float(box[4]) if box.size() > 4 else 0.007) * S, 2.0) and N[a].dot(N[b]) < -0.5 and to.dot(N[a]) < -0.0002 * S:
				thin[_same[a]] = true
				break
	var kept := PackedInt32Array()
	for t in range(0, index.size(), 3):
		if not (thin.has(_same[index[t]]) and thin.has(_same[index[t + 1]]) and thin.has(_same[index[t + 2]])):
			kept.append_array(index.slice(t, t + 3))
	kept = _largest(kept)
	log_lines.append("trimmed %d triangles" % ((index.size() - kept.size()) / 3))
	var was := P.size()
	arr[Mesh.ARRAY_INDEX] = _close(arr, kept)
	if box.size() > 5:
		_settle(arr[Mesh.ARRAY_INDEX], P.slice(was), float(box[5]) * S, box.slice(6))


## Lets the stubs round the closed places down into the skin about them. `keep` is
## the muzzle, which stays as it is: [middle x, half its width, top].
func _settle(index: PackedInt32Array, round: PackedVector3Array, reach: float, keep: Array) -> void:
	_find_edges(index)
	var near := {}
	var by := {}
	for v in P.size():
		if not by.has(_same[v]):
			by[_same[v]] = {}
			var d := INF
			for q in round:
				d = minf(d, q.distance_to(P[v]))
			if d < reach:
				var give := 1.0 - smoothstep(0.5, 1.0, d / reach)
				if P[v].y < float(keep[2]) * S:
					give *= smoothstep(float(keep[1]), float(keep[1]) + 0.008, absf(P[v].x / S - float(keep[0])))
				if give > 0.0:
					near[_same[v]] = give
	for t in range(0, index.size(), 3):
		for k in 3:
			var a := _same[index[t + k]]
			var b := _same[index[t + (k + 1) % 3]]
			by[a][b] = true
			by[b][a] = true
	for pass_ in 60:
		var to := {}
		for v: int in near:
			var mid := Vector3.ZERO
			for o: int in by[v]:
				mid += P[o]
			if not (by[v] as Dictionary).is_empty():
				to[v] = P[v].lerp(mid / (by[v] as Dictionary).size(), 0.5 * float(near[v]))
		for v: int in to:
			P[v] = to[v]
	var n := {}
	for v in P.size():
		P[v] = P[_same[v]]
	for t in range(0, index.size(), 3):
		var f := (P[index[t + 2]] - P[index[t]]).cross(P[index[t + 1]] - P[index[t]])
		for k in 3:
			n[_same[index[t + k]]] = (n.get(_same[index[t + k]], Vector3.ZERO) as Vector3) + f
	for v in P.size():
		if near.has(_same[v]):
			N[v] = (n.get(_same[v], N[v]) as Vector3).normalized()


## The triangles of the largest connected piece.
func _largest(index: PackedInt32Array) -> PackedInt32Array:
	var up := PackedInt32Array()
	up.resize(P.size())
	for i in P.size():
		up[i] = i
	var find := func(i: int) -> int:
		while up[i] != i:
			up[i] = up[up[i]]
			i = up[i]
		return i
	for t in range(0, index.size(), 3):
		for k in [1, 2]:
			up[find.call(_same[index[t + k]])] = find.call(_same[index[t]])
	var n := {}
	var most := -1
	for t in range(0, index.size(), 3):
		var r: int = find.call(_same[index[t]])
		n[r] = int(n.get(r, 0)) + 1
		if most < 0 or n[r] > n[most]:
			most = r
	var out := PackedInt32Array()
	for t in range(0, index.size(), 3):
		if find.call(_same[index[t]]) == most:
			out.append_array(index.slice(t, t + 3))
	return out


## Closes every hole with a fan about its middle, its coat carried over from the
## skin beside it. (Adds vertices.)
func _close(arr: Array, index: PackedInt32Array) -> PackedInt32Array:
	var uv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
	var tri := {}                               # edge (as one triangle runs along it) -> that triangle
	for t in range(0, index.size(), 3):
		for k in 3:
			tri[Vector2i(_same[index[t + k]], _same[index[t + (k + 1) % 3]])] = t
	var next := {}                              # round each hole, against its triangles' own way
	for e: Vector2i in tri:
		if not tri.has(Vector2i(e.y, e.x)):
			if not next.has(e.y):
				next[e.y] = []
			(next[e.y] as Array).append(e.x)
	var out := index.duplicate()
	var closed := 0
	for start: int in next.keys():
		while not (next[start] as Array).is_empty():
			var ring := PackedInt32Array([start])
			var at: int = (next[start] as Array).pop_back()
			while at != start and next.has(at) and not (next[at] as Array).is_empty():
				ring.append(at)
				at = (next[at] as Array).pop_back()
			if at != start or ring.size() < 3:
				continue
			# The coat: laid out as on the largest triangle at the edge.
			var best := -1
			var area := 0.0
			for k in ring.size():
				var t: int = tri[Vector2i(ring[(k + 1) % ring.size()], ring[k])]
				var ar := (P[index[t + 1]] - P[index[t]]).cross(P[index[t + 2]] - P[index[t]]).length()
				if ar > area:
					area = ar
					best = t
			var o := P[index[best]]
			var e1 := P[index[best + 1]] - o
			var e2 := P[index[best + 2]] - o
			var u0 := uv[index[best]]
			var mid := Vector3.ZERO
			var nm := Vector3.ZERO
			for v in ring:
				mid += P[v] / ring.size()
				nm += N[v]
			var first := P.size()
			for v in ring.size() + 1:
				var q := mid if v == ring.size() else P[ring[v]]
				var d := q - o
				var g := Vector3(e1.dot(e1), e1.dot(e2), e2.dot(e2))
				var det := g.x * g.z - g.y * g.y
				var a := (g.z * d.dot(e1) - g.y * d.dot(e2)) / det
				var b := (g.x * d.dot(e2) - g.y * d.dot(e1)) / det
				P.append(q)
				N.append(nm.normalized() if v == ring.size() else N[ring[v]])
				uv.append(u0 + (uv[index[best + 1]] - u0) * a + (uv[index[best + 2]] - u0) * b)
			for v in ring.size():
				out.append_array([first + v, first + (v + 1) % ring.size(), first + ring.size()])
			closed += 1
			log_lines.append("closed a hole of %d edges at %s" % [ring.size(), mid / S])
	arr[Mesh.ARRAY_TEX_UV] = uv
	for k in [Mesh.ARRAY_TEX_UV2, Mesh.ARRAY_COLOR]:
		arr[k] = null
	return out


## Which vertices are the hanging tail's. Below `tail_cut` it is the piece of
## surface that reaches furthest back (legs and tail only join higher up); above
## it, whatever is nearer over the skin to that piece than to the legs', so the
## border runs up the crease between them.
func _find_brush(index: PackedInt32Array, j: Dictionary) -> void:
	_find_edges(index)
	if j.has("tail_z"):                       # a stub: whatever is behind here
		_brush.resize(P.size())
		var back_z := INF
		for p in P:
			back_z = minf(back_z, p.z)
		for i in P.size():
			_brush[i] = 1 if P[i].z - back_z < (float(j.tail_z) + 0.5) * S else 0
		return
	var cut := float(j.tail_cut) * S
	var up := _same.duplicate()
	var find := func(i: int) -> int:
		while up[i] != i:
			up[i] = up[up[i]]
			i = up[i]
		return i
	for e in _edges:
		if P[e.x].y < cut and P[e.y].y < cut:
			up[find.call(e.x)] = find.call(e.y)
	var back := -1
	for i in P.size():
		if P[i].y < cut and (back < 0 or P[i].z < P[back].z):
			back = i
	var tail: int = find.call(back)
	var from_tail := PackedFloat32Array()
	from_tail.resize(P.size())
	from_tail.fill(INF)
	var from_leg := from_tail.duplicate()
	for i in P.size():
		if P[i].y < cut:
			if find.call(i) == tail:
				from_tail[i] = 0.0
			else:
				from_leg[i] = 0.0
	from_tail = _spread_from(from_tail)
	from_leg = _spread_from(from_leg)
	var n := 0
	_brush.resize(P.size())
	for i in P.size():
		var k := _same[i]
		_brush[i] = 1 if from_tail[k] < from_leg[k] else 0
		n += _brush[i]
	log_lines.append("tail: %d of %d vertices" % [n, P.size()])


## The skin as a net: its edges, between places (not the file's split vertices).
func _find_edges(index: PackedInt32Array) -> void:
	var at := {}                                # one per place: the file splits vertices at texture seams
	_same.resize(P.size())
	for i in P.size():
		var key := Vector3i((P[i] * 20000.0).round())
		if not at.has(key):
			at[key] = i
		_same[i] = at[key]
	var seen := {}
	_edges.clear()
	for t in range(0, index.size(), 3):
		for e in 3:
			var a := _same[index[t + e]]
			var b := _same[index[t + (e + 1) % 3]]
			var key := Vector2i(mini(a, b), maxi(a, b))
			if a != b and not seen.has(key):
				seen[key] = true
				_edges.append(key)


## Distances over the skin from wherever they are 0.
func _spread_from(far: PackedFloat32Array) -> PackedFloat32Array:
	var changed := true
	while changed:
		changed = false
		for e in _edges:
			var d := P[e.x].distance_to(P[e.y])
			if far[e.x] + d < far[e.y] - 1e-6:
				far[e.y] = far[e.x] + d
				changed = true
			elif far[e.y] + d < far[e.x] - 1e-6:
				far[e.x] = far[e.y] + d
				changed = true
	return far


## Evens the weights out between neighbours over the skin, so that where one part
## meets another (thigh and belly, tail and rump) it stretches over a hand's
## breadth and not at one edge. Less down the legs, whose joints are slim.
func _soften(arr: Array, bones: PackedInt32Array, weights: PackedFloat32Array, hip: float, soft := [0.3, 0.62]) -> void:
	var ease_ := PackedFloat32Array()
	ease_.resize(P.size())
	for i in P.size():
		ease_[i] = lerpf(0.1, 0.7, smoothstep(hip * float(soft[0]), hip * float(soft[1]), P[i].y))
		if soft.size() > 2 and P[i].y > hip * 0.2:      # (between the legs of a low animal, too)
			ease_[i] = maxf(ease_[i], 0.7 * smoothstep(float(soft[2]) * S, 0.0, absf(P[i].x)))
	var nb := AnimalGen.BONES
	var full := PackedFloat32Array()
	full.resize(P.size() * nb)
	for i in P.size():
		for k in 4:
			full[i * nb + bones[i * 4 + k]] += weights[i * 4 + k]
	var used: Array = []
	for b in nb:
		if b != AnimalGen.EAR_L and b != AnimalGen.EAR_R:
			used.append(b)
	var n := PackedInt32Array()
	n.resize(P.size())
	for e in _edges:
		n[e.x] += 1
		n[e.y] += 1
	for b: int in used:                         # a bone at a time: each is a plain field over the skin
		var f := PackedFloat32Array()
		f.resize(P.size())
		var any := false
		for i in P.size():
			f[i] = full[i * nb + b]
			any = any or f[i] > 0.0
		if not any:
			continue
		for pass_ in 40:
			var sum := PackedFloat32Array()
			sum.resize(P.size())
			for e in _edges:
				sum[e.x] += f[e.y]
				sum[e.y] += f[e.x]
			for i in P.size():
				if n[i] > 0:
					f[i] = lerpf(f[i], sum[i] / n[i], ease_[i])
		for i in P.size():
			full[i * nb + b] = f[i]
	for i in P.size():
		var s := _same[i]
		var best: Array = []
		for b in nb:
			if full[s * nb + b] > 0.002:
				best.append([full[s * nb + b], b])
		best.sort_custom(func(a: Array, c: Array) -> bool: return a[0] > c[0])
		var tot := 0.0
		for k in mini(4, best.size()):
			tot += float(best[k][0])
		for k in 4:
			bones[i * 4 + k] = int(best[k][1]) if k < best.size() else 0
			weights[i * 4 + k] = float(best[k][0]) / tot if k < best.size() else 0.0
	arr[Mesh.ARRAY_BONES] = bones
	arr[Mesh.ARRAY_WEIGHTS] = weights


func _ear(j: Dictionary, k: int) -> Vector3:
	return Vector3(float(j.ear[k][0]), float(j.ear[k][1]), float(j.ear[k][2])) * S


## The four feet's centres on the ground: fore left, fore right, hind left, hind right.
func _feet() -> Array[Vector3]:
	var lo := INF
	var hi := -INF
	for p in P:
		lo = minf(lo, p.y)
		hi = maxf(hi, p.y)
	var low: Array[Vector3] = []
	for p in P:
		if p.y < lo + 0.025 * (hi - lo):
			low.append(p)
	# Fore and hind: split at the widest gap in z.
	low.sort_custom(func(a: Vector3, b: Vector3) -> bool: return a.z < b.z)
	var cut := 0
	var gap := 0.0
	for i in range(1, low.size()):
		if low[i].z - low[i - 1].z > gap:
			gap = low[i].z - low[i - 1].z
			cut = i
	var out: Array[Vector3] = []
	for half in [low.slice(cut), low.slice(0, cut)]:       # fore (larger z) first
		var mx := 0.0
		for p: Vector3 in half:
			mx += p.x / half.size()
		for left in [true, false]:                          # left is +x (facing +z)
			var c := Vector3.ZERO
			var n := 0
			for p: Vector3 in half:
				if (p.x > mx) == left:
					c += p
					n += 1
			out.append(c / maxf(n, 1))
	for i in 4:
		out[i].y = lo
	return out


## The highest point of the back along the middle at z.
func _back(z: float) -> float:
	var top := -INF
	for p in P:
		if absf(p.z - z) < 0.02 * H and absf(p.x) < 0.05 * H:
			top = maxf(top, p.y)
	return top


## The belly's underside along the middle at z.
func _belly(z: float) -> float:
	var bot := INF
	var back := _back(z)
	for p in P:
		if absf(p.z - z) < 0.02 * H and absf(p.x) < 0.03 * H and p.y > back * 0.3:
			bot = minf(bot, p.y)
	return bot


## A leg's centre line from its foot up to where it meets the body (belly_y).
func _leg_line(foot: Vector3, belly_y: float) -> Array[Vector3]:
	var line: Array[Vector3] = [foot]
	var c := Vector2(foot.x, foot.z)
	var dy := 0.012 * H
	var r := 0.045 * H
	var y := foot.y + dy
	while y < belly_y:
		var s := Vector2.ZERO
		var n := 0
		for p in P:
			if absf(p.y - y) < dy * 0.5 and Vector2(p.x, p.z).distance_to(c) < r:
				s += Vector2(p.x, p.z)
				n += 1
		if n == 0:
			break
		c = s / n
		line.append(Vector3(c.x, y, c.y))
		y += dy
	return line


## The point of a line furthest off the straight from its first to its last.
static func _bend(line: Array[Vector3], from: int, to: int) -> int:
	var a := line[from]
	var b := line[to]
	var best := (from + to) / 2
	var far := -1.0
	for i in range(from + 1, to):
		var d := Geometry3D.get_closest_point_to_segment(line[i], a, b).distance_to(line[i])
		if d > far:
			far = d
			best = i
	return best


func _measure(species: String) -> Dictionary:
	var feet := _feet()
	var fore_z := (feet[0].z + feet[1].z) * 0.5
	var hind_z := (feet[2].z + feet[3].z) * 0.5
	var mid_z := (fore_z + hind_z) * 0.5
	# Body: back and belly at the middle, at the shoulders and at the hips.
	var back := (_back(mid_z) + _back(hind_z)) * 0.5
	var belly := (_belly(mid_z) + _belly(fore_z) + _belly(hind_z)) / 3.0
	var R := (back - belly) * 0.5
	var cy := (back + belly) * 0.5
	var hip_y := cy - R * AnimalGen.HIP_IN
	# Body length: the rump's back to the chest's front at the body's middle height.
	var zlo := INF
	var zhi := -INF
	var wide := 0.0
	for p in P:
		if absf(p.y - cy) < R * 0.5 and absf(p.x) < R:
			if p.z < fore_z + R * 1.5:
				zlo = minf(zlo, p.z)
				zhi = maxf(zhi, p.z)
		if absf(p.z - mid_z) < 0.03 * H and absf(p.y - cy) < R * 0.3:
			wide = maxf(wide, absf(p.x))
	var body_c := Vector3(0.0, cy, mid_z)          # the body bone at rest (its origin)
	var hips: Array[Vector3] = []
	var rest_feet: Array[Vector2] = []
	var fore: Array = [0.0, 0.0, 0.0]
	var hind: Array = [0.0, 0.0, 0.0]
	var angles: Array[float] = []
	var leg_r := 0.0
	for i in 4:
		var f := feet[i]
		var line := _leg_line(f, belly + 0.02 * H)
		var knee := line[-1]
		# The knee (fore) or hock (hind): the leg's sharpest bend in the height a
		# deer's carpus or hock sits at (a share of the elbow's or stifle's height).
		var win: Array = [0.4, 0.75] if i < 2 else [0.55, 0.9]
		var a0 := clampi(int(line.size() * float(win[0])), 1, line.size() - 2)
		var a1 := clampi(int(line.size() * float(win[1])), a0 + 1, line.size() - 1)
		var ankle := line[_bend(line, a0, a1)]
		var fore_leg := i < 2
		# The shoulder sits up and forward of the elbow; the hip up and behind the stifle.
		var up := hip_y - knee.y
		var hip := Vector3(knee.x * 0.8, hip_y, knee.z + (0.3 if fore_leg else -0.3) * up)
		hips.append(hip - body_c)
		rest_feet.append(Vector2(f.x, f.z - body_c.z))
		var lens: Array = fore if fore_leg else hind
		lens[0] = float(lens[0]) + hip.distance_to(knee) * 0.5
		lens[1] = float(lens[1]) + knee.distance_to(ankle) * 0.5
		lens[2] = float(lens[2]) + ankle.distance_to(f) * 0.5
		var fd := (f - ankle).normalized()
		angles.append(atan2(fd.z, -fd.y))
		# The leg's thickness halfway up the cannon.
		var mid := line[line.size() / 4]
		var rr := 0.0
		var n := 0
		for p in P:
			if absf(p.y - mid.y) < 0.01 * H and Vector2(p.x, p.z).distance_to(Vector2(mid.x, mid.z)) < 0.05 * H:
				rr += Vector2(p.x, p.z).distance_to(Vector2(mid.x, mid.z))
				n += 1
		leg_r += rr / maxf(n, 1) / 4.0
		log_lines.append("leg %d: foot %s knee %s ankle %s angle %.2f" % [i, f, knee, ankle, angles[-1]])
	# Neck and head: centres of level slices above the shoulders, up to where the
	# slice grows long (the head); the nose is the furthest point forward up there.
	var withers := _back(fore_z - 0.06 * H)
	var nose := Vector3(0.0, 0.0, -INF)
	var crown := 0.0
	for p in P:
		if p.y > withers:
			crown = maxf(crown, p.y)
			if p.z > nose.z:
				nose = p
	var neck_pts: Array[Vector3] = []
	var dy := 0.02 * H
	var y := withers
	var neck_w := 0.0
	var poll := Vector3.ZERO
	while y < crown:
		var lo := INF
		var hi := -INF
		var s := Vector3.ZERO
		var n := 0
		for p in P:
			if absf(p.y - y) < dy * 0.5 and absf(p.x) < 0.06 * H and p.z > fore_z - 0.15 * H:
				lo = minf(lo, p.z)
				hi = maxf(hi, p.z)
				s += p
				n += 1
		if n == 0:
			break
		if neck_pts.size() > 2 and hi - lo > neck_w * 1.5 and y > nose.y - 0.08 * H:
			break
		neck_w = (hi - lo) if neck_pts.is_empty() else lerpf(neck_w, hi - lo, 0.3)
		var c := s / n
		neck_pts.append(Vector3(0.0, y, (lo + hi) * 0.5))
		poll = neck_pts[-1]
		y += dy
	# A head turned aside (toward the camera it was drawn for) is turned back to
	# look along the body, the upper neck twisting with it.
	var yaw := atan2(nose.x - poll.x, nose.z - poll.z)
	var low := withers + (poll.y - withers) * 0.45
	for i in P.size():
		var p := P[i]
		if p.y > low and p.z > fore_z - 0.1 * H:
			var r := Basis(Vector3.UP, -yaw * smoothstep(low, poll.y, p.y))
			P[i] = Vector3(poll.x, 0.0, poll.z) + r * (p - Vector3(poll.x, 0.0, poll.z))
			N[i] = r * N[i]
	nose = Vector3(poll.x, nose.y, poll.z) + Basis(Vector3.UP, -yaw) * Vector3(nose.x - poll.x, 0.0, nose.z - poll.z)
	log_lines.append("head turned %.2f rad: straightened" % yaw)
	# The neck joins the body at the top front of the chest.
	var base := Vector3(0.0, cy + R * 0.1, zhi - R * 0.75)
	var ndir := poll - base
	var neck_up := atan2(ndir.y, ndir.z)
	var hdir := nose - poll
	hdir.x = 0.0
	var head_pitch := atan2(hdir.y, hdir.z)
	# Tail: the furthest back point above the hocks, and where it joins the rump.
	var tail_tip := Vector3(0.0, 0.0, INF)
	for p in P:
		if p.y > belly and absf(p.x) < 0.05 * H and p.z < tail_tip.z:
			tail_tip = p
	var tail_at := Vector3(0.0, cy + R * 0.45, zlo + R * 0.25)
	for p in P:
		if absf(p.x) < 0.02 * H and p.z < hind_z and p.y > tail_at.y - R * 0.2:
			tail_at.z = minf(tail_at.z, p.z + 0.02 * H)
	var tdir := tail_tip - tail_at
	var tail_ang := atan2(tdir.y, -tdir.z)
	log_lines.append("body: back %.2f belly %.2f R %.2f len %.2f wide %.2f; neck %s->%s up %.2f; nose %s head %.2f; tail %s->%s %.2f"
		% [back, belly, R, zhi - zlo, wide, base, poll, neck_up, nose, head_pitch, tail_at, tail_tip, tail_ang])
	var head_len := poll.distance_to(nose)
	var sh: Dictionary = AnimalGen.SHAPES[species]
	return {"len": zhi - zlo, "r": R, "w": wide / R, "hip": hip_y,
		"fore": fore, "hind": hind, "leg_r": leg_r, "foot_angle": (angles[0] + angles[1]) * 0.5,
		"foot_angles": angles, "neck": [base.distance_to(poll), neck_w * 0.5], "head": [head_len, (crown - nose.y) * 0.5],
		"snout": sh.snout, "ears": sh.ears, "tail": [tail_at.distance_to(tail_tip), 0.03 * H, 1.0],
		"neck_up": neck_up, "head_rest": head_pitch - neck_up * 0.35, "tail_rest": tail_ang,
		"hips": hips, "feet": rest_feet, "neck_at": base - body_c, "tail_at": tail_at - body_c,
		"ear_at": [Vector3.ZERO, Vector3.ZERO], "body_z": mid_z}


## Each vertex to the (up to four) bones nearest it, by distance to the bone
## less its thickness; a leg's bones only for its own corner of the body.
func _weights(arr: Array, rig: Dictionary, rest: Array[Transform3D]) -> void:
	var segs: Array = []       # [a, b, radius]
	var R := float(rig.r)
	var L := float(rig.len)
	var bt := rest[AnimalGen.BODY]
	segs.append([bt * Vector3(0, 0, -L * 0.38), bt * Vector3(0, 0, L * 0.38), R * 0.85])
	var nt := rest[AnimalGen.NECK]
	var half := float(rig.neck[0]) * 0.5
	segs.append([nt.origin, nt * Vector3(0, 0, half), float(rig.neck[1])])
	var ht := rest[AnimalGen.HEAD]
	segs.append([ht.origin, ht * Vector3(0, 0, float(rig.head[0])), float(rig.head[1])])
	var marks: Dictionary = JOINTS.get(rig.get("marks", ""), {})
	for side in [1.0, -1.0]:   # ears: their own when marked, else part of the head
		if marks.is_empty():
			segs.append(null)
			continue
		var flip := Vector3(side, 1.0, 1.0)
		var off := Vector3(0.0, 0.0, float(rig.body_z))
		segs.append([_ear(marks, 0) * flip - off, _ear(marks, 1) * flip - off, float(rig.ears[1])])
	var tt := rest[AnimalGen.TAIL]
	var tl := float(rig.tail[0]) * (1.0 if marks.is_empty() else 0.5)
	segs.append([tt.origin, tt * Vector3(0, 0, tl), float(rig.tail[1])])
	var lr := float(rig.leg_r)
	for i in 4:
		var lens: Array = rig.fore if i < 2 else rig.hind
		for s in 3:
			var t := rest[AnimalGen.LEG0 + i * 3 + s]
			segs.append([t.origin, t * Vector3(0, 0, float(lens[s])), lr * [2.2, 1.3, 1.0][s]])
	var n2 := rest[AnimalGen.NECK2]
	segs.append([n2.origin, n2 * Vector3(0, 0, half), float(rig.neck[1])])
	if not marks.is_empty():
		var t2 := rest[AnimalGen.TAIL2]
		segs.append([t2.origin, t2 * Vector3(0, 0, tl), float(rig.tail[1])])
	if not marks.is_empty():
		_find_brush(arr[Mesh.ARRAY_INDEX], marks)
	var mid_z := (float((rig.hips as Array)[0].z) + float((rig.hips as Array)[2].z)) * 0.5 + bt.origin.z
	var eps := 0.012 * H
	var bones := PackedInt32Array()
	var weights := PackedFloat32Array()
	bones.resize(P.size() * 4)
	weights.resize(P.size() * 4)
	for vi in P.size():
		var p := P[vi]
		var best: Array = []     # [w, bone]
		var skull := 0.5
		if marks.has("skull"):
			var nape := Vector2(marks.skull[0][0], marks.skull[0][1]) * S
			var line := Vector2(marks.skull[1][0], marks.skull[1][1]) * S - nape
			var q := Vector2(p.z + float(rig.body_z), p.y) - nape
			skull = smoothstep(-0.05 * S, 0.03 * S, line.normalized().cross(q))
		for b in segs.size():
			if segs[b] == null:
				continue
			if b >= AnimalGen.LEG0 and b < AnimalGen.LEG0 + 12:
				var leg := (b - AnimalGen.LEG0) / 3
				var left := leg % 2 == 0
				if (leg < 2) != (p.z > mid_z) or (left and p.x < -0.01 * H) or (not left and p.x > 0.01 * H):
					continue
			if not marks.is_empty():
				# A brush hanging between the hind legs moves only with itself (and the rump at its root).
				var along := (p - tt.origin).dot(tt.basis.z)
				var is_tail := b == AnimalGen.TAIL or b == AnimalGen.TAIL2
				if _brush[vi] == 1:
					if not is_tail and (b != AnimalGen.BODY or along > tl * 0.45):
						continue
				elif is_tail and along > tl * 0.45:
					continue
			var sg: Array = segs[b]
			var d := Geometry3D.get_closest_point_to_segment(p, sg[0], sg[1]).distance_to(p) - float(sg[2])
			var w := 1.0 / pow(maxf(d, 0.0) + eps, 4.0)
			if b >= AnimalGen.LEG0 and b < AnimalGen.LEG0 + 12 and (marks.get("soft", []) as Array).size() > 2:
				w *= smoothstep(0.0, float(marks.soft[2]) * S, absf(p.x)) + 1e-3      # (between the legs it is the body's)
			w *= (skull if b in [AnimalGen.HEAD, AnimalGen.EAR_L, AnimalGen.EAR_R] else 1.0 - skull) + 1e-5
			best.append([w, b])
		best.sort_custom(func(a: Array, c: Array) -> bool: return a[0] > c[0])
		var tot := 0.0
		for k in mini(4, best.size()):
			tot += float(best[k][0])
		for k in 4:
			if k < best.size():
				bones[vi * 4 + k] = int(best[k][1])
				weights[vi * 4 + k] = float(best[k][0]) / tot
			else:
				bones[vi * 4 + k] = 0
				weights[vi * 4 + k] = 0.0
	arr[Mesh.ARRAY_BONES] = bones
	arr[Mesh.ARRAY_WEIGHTS] = weights
	if not marks.is_empty():
		_soften(arr, bones, weights, float(rig.hip), marks.get("soft", [0.3, 0.62]))


## The coat (base colour) and its normal map, at TEX px.
func _textures(st: GLTFState, species: String) -> void:
	var mats := st.get_materials()
	if mats.is_empty():
		return
	var m := mats[0] as StandardMaterial3D
	for pair in [[m.albedo_texture, "_coat.png"], [m.normal_texture, "_normal.png"]]:
		var tex := pair[0] as Texture2D
		if tex == null:
			continue
		var img := tex.get_image()
		if img.is_compressed():
			img.decompress()
		img.resize(TEX, TEX, Image.INTERPOLATE_LANCZOS)
		if str(pair[1]) == "_coat.png" and JOINTS.get(species, {}).get("dark_eyes", false):
			for y in TEX:
				for x in TEX:
					var c := img.get_pixel(x, y)
					if c.r > 0.06 and c.r > c.g * 2.2 and c.r > c.b * 1.25 and c.g < 0.16:      # red-eye
						var l := c.r * 0.3
						img.set_pixel(x, y, Color(l, l * 0.62, l * 0.42, c.a))
					elif c.get_luminance() > 0.08:               # (its studio light was cold and dim)
						var k := smoothstep(0.08, 0.2, c.get_luminance()) * (1.0 - smoothstep(0.5, 0.85, c.get_luminance()))
						var tone: Array = JOINTS[species].tone
						img.set_pixel(x, y, Color(minf(c.r * lerpf(1.0, tone[0], k), 1.0), minf(c.g * lerpf(1.0, tone[1], k), 1.0), minf(c.b * lerpf(1.0, tone[2], k), 1.0), c.a))
		img.save_png(ProjectSettings.globalize_path(OUT + species + str(pair[1])))
