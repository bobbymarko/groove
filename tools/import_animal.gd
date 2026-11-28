extends SceneTree
## Fit a generated animal model (a textured GLB from tools/tripo.sh, standing
## four-square, head toward +z) onto WildAnimal's skeleton (R44):
##   godot --headless -s tools/import_animal.gd -- <model.glb> <species> [withers_m]
##   godot --headless -s tools/import_animal.gd -- <grazing.glb> <species> graze
## The second fits the same animal head-down onto the first's rig: WildAnimal
## shows it while grazing (posed as drawn), so the neck never bends that far.
## Measures the model (feet, legs and their joints, belly and back, neck, head,
## tail), writes the rig those give (the shape WildAnimal walks it with), poses
## that rig at rest with WildAnimal's own code, and weights every vertex to the
## bones near it. Writes res://assets/animals/<species>.res (a skinned mesh with
## the rig in its metadata) and <species>_coat.png / _normal.png.

const OUT := "res://assets/animals/"
const TEX := 1024

var P: PackedVector3Array       ## model space: metres, feet on y=0, head toward +z, centred on x
var N: PackedVector3Array
var H := 1.0
var log_lines: Array[String] = []


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var path := args[0]
	var species := args[1]
	var graze := args.size() > 2 and args[2] == "graze"
	var withers := float(args[2]) if args.size() > 2 and not graze else 0.92
	var doc := GLTFDocument.new()
	var st := GLTFState.new()
	if doc.append_from_file(path, st) != OK:
		push_error("can't read " + path)
		quit(1)
		return
	var mesh: ImporterMesh = (st.get_meshes()[0] as GLTFMesh).mesh
	var arr := mesh.get_surface_arrays(0)
	P = arr[Mesh.ARRAY_VERTEX]
	N = arr[Mesh.ARRAY_NORMAL]
	_normalise(withers)
	if graze:
		_graze(arr, st, species)
		return
	var rig := _measure(species)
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
	m.set_meta("rig", rig)
	m.set_meta("binds", binds)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var err := ResourceSaver.save(m, OUT + species + ".res", ResourceSaver.FLAG_COMPRESS)
	_textures(st, species)
	_finish(species, P.size(), err)


func _finish(name: String, n: int, err: int) -> void:
	for l in log_lines:
		print(l)
	print("saved %s.res (%d verts, err %d)" % [name, n, err])
	quit(0)


## The grazing model: on the standing model's rig, its neck and head pitched as drawn.
func _graze(arr: Array, st: GLTFState, species: String) -> void:
	var base_m: ArrayMesh = load(OUT + species + ".res")
	var rig: Dictionary = base_m.get_meta("rig")
	var feet := _feet()
	var mid_z := (feet[0].z + feet[1].z + feet[2].z + feet[3].z) * 0.25
	for i in P.size():
		P[i].z -= mid_z
	# Fit the neck and head chain to what hangs in front of the chest.
	var body_y := float(rig.hip) + float(rig.r) * AnimalGen.HIP_IN
	var base: Vector3 = Vector3(0.0, body_y, 0.0) + (rig.neck_at as Vector3)
	var belly := body_y - float(rig.r)
	var pts: Array[Vector3] = []
	for i in range(0, P.size(), 7):
		var p := P[i]
		if p.z < base.z - 0.02:
			continue
		var leg := false
		for k in 2:
			if p.y < belly and Vector2(p.x, p.z).distance_to(Vector2(feet[k].x, feet[k].z - mid_z)) < 0.1:
				leg = true
		if not leg:
			pts.append(p)
	var nose := Vector3(0, INF, 0)
	var lo := Vector3(INF, INF, INF)
	var hi := -lo
	for p in pts:
		lo = lo.min(p)
		hi = hi.max(p)
		if p.z > feet[0].z - mid_z + 0.1 and p.y < nose.y:
			nose = p
	log_lines.append("front of chest: %s..%s, nose %s, base %s, feet %s" % [lo, hi, nose, base, feet])
	var half := float(rig.neck[0]) * 0.5
	var hl := float(rig.head[0])
	var best := INF
	var fit := Vector2.ZERO
	for a in range(-30, 33):
		var np := a * 0.05
		var bend := WildAnimal.neck_bend(np, float(rig.neck_up))
		var d1 := Vector3(0.0, sin(bend.x), cos(bend.x))
		var d2 := Vector3(0.0, sin(bend.y), cos(bend.y))
		var p1 := base + d1 * half
		var p2 := p1 + d2 * half
		for b in range(-34, 10):
			var hp := b * 0.05
			var p3 := p2 + Vector3(0.0, sin(hp), cos(hp)) * hl
			var s := 0.0
			for p in pts:
				var d := minf(minf(Geometry3D.get_closest_point_to_segment(p, base, p1).distance_to(p),
					Geometry3D.get_closest_point_to_segment(p, p1, p2).distance_to(p)),
					Geometry3D.get_closest_point_to_segment(p, p2, p3).distance_to(p))
				s += d * d
			if s < best:
				best = s
				fit = Vector2(np, hp)
	log_lines.append("grazing: neck %.2f head %.2f (fit %.4f over %d points)" % [fit.x, fit.y, sqrt(best / pts.size()), pts.size()])
	arr[Mesh.ARRAY_VERTEX] = P
	var rest := WildAnimal.rest_bones(species, rig, fit.x, fit.y - 0.35 * fit.x)
	var binds: Array[Transform3D] = []
	for t in rest:
		binds.append(t.affine_inverse())
	_weights(arr, rig, rest)
	arr[Mesh.ARRAY_COLOR] = _white(P.size())
	var keep := []
	keep.resize(Mesh.ARRAY_MAX)
	for k in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_TANGENT, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_COLOR,
			Mesh.ARRAY_BONES, Mesh.ARRAY_WEIGHTS, Mesh.ARRAY_INDEX]:
		keep[k] = arr[k]
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, keep)
	m.set_meta("binds", binds)
	m.set_meta("graze_neck", fit.x)
	m.set_meta("graze_head", fit.y)
	var err := ResourceSaver.save(m, OUT + species + "_graze.res", ResourceSaver.FLAG_COMPRESS)
	_textures(st, species + "_graze")
	_finish(species + "_graze", P.size(), err)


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
	segs.append(null)          # ears: part of the head
	segs.append(null)
	var tt := rest[AnimalGen.TAIL]
	segs.append([tt.origin, tt * Vector3(0, 0, float(rig.tail[0])), float(rig.tail[1])])
	var lr := float(rig.leg_r)
	for i in 4:
		var lens: Array = rig.fore if i < 2 else rig.hind
		for s in 3:
			var t := rest[AnimalGen.LEG0 + i * 3 + s]
			segs.append([t.origin, t * Vector3(0, 0, float(lens[s])), lr * [2.2, 1.3, 1.0][s]])
	var n2 := rest[AnimalGen.NECK2]
	segs.append([n2.origin, n2 * Vector3(0, 0, half), float(rig.neck[1])])
	var mid_z := (float((rig.hips as Array)[0].z) + float((rig.hips as Array)[2].z)) * 0.5 + bt.origin.z
	var eps := 0.012 * H
	var bones := PackedInt32Array()
	var weights := PackedFloat32Array()
	bones.resize(P.size() * 4)
	weights.resize(P.size() * 4)
	for vi in P.size():
		var p := P[vi]
		var best: Array = []     # [w, bone]
		for b in segs.size():
			if segs[b] == null:
				continue
			if b >= AnimalGen.LEG0 and b < AnimalGen.LEG0 + 12:
				var leg := (b - AnimalGen.LEG0) / 3
				var left := leg % 2 == 0
				if (leg < 2) != (p.z > mid_z) or (left and p.x < -0.01 * H) or (not left and p.x > 0.01 * H):
					continue
			var sg: Array = segs[b]
			var d := Geometry3D.get_closest_point_to_segment(p, sg[0], sg[1]).distance_to(p) - float(sg[2])
			var w := 1.0 / pow(maxf(d, 0.0) + eps, 4.0)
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
		img.save_png(ProjectSettings.globalize_path(OUT + species + str(pair[1])))
