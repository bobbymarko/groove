class_name AnimalGen
extends RefCounted
## Four-legged animals built from code (R44), as PlantGen builds plants: lofted
## body, neck and head, tapered leg bones, ears, a tail, antlers on a buck.
## Each part is rigid and hangs on its own bone of a code-built skeleton (one
## skinned mesh, one draw), its vertices in the bone's own space: z runs along
## the part from its joint, x across. The coat is painted into the vertex
## colours (back, belly, rump, socks, mask, tail rings) with a little
## variation; real_animal.gdshader lights it like the rest of the scenery.
## WildAnimal poses the bones every frame from the shape (`shape()`).

const BODY := 0
const NECK := 1
const HEAD := 2
const EAR_L := 3
const EAR_R := 4
const TAIL := 5
const LEG0 := 6          ## legs: fore left, fore right, hind left, hind right; 3 bones each (upper, lower, foot)
const NECK2 := 18        ## a fitted model's upper neck (its neck bends along its length)
const BONES := 19
const HIP_IN := 0.12     ## hip joints this share of the body's radius below its middle
const LEGS := 4

## Proportions in metres. hip: hip and shoulder height; legs: [upper, lower, foot]
## fore then hind; foot_angle: radians the foot leans forward of straight down
## (0 a deer's cannon on its hoof, ~1.3 a rabbit's or raccoon's foot flat on the
## ground); neck: [length, radius]; head: [length, radius]; ears: [length, width];
## tail: [length, radius, bushiness].
const SHAPES := {
	"deer": {"len": 1.15, "r": 0.24, "w": 0.8, "hip": 0.92, "fore": [0.26, 0.34, 0.34], "hind": [0.3, 0.36, 0.36],
		"leg_r": 0.045, "foot_angle": 0.12, "neck": [0.48, 0.09], "head": [0.3, 0.085], "snout": 0.55,
		"ears": [0.15, 0.06], "tail": [0.17, 0.05, 1.3], "neck_up": 0.75},
	"fox": {"len": 0.58, "r": 0.11, "w": 0.85, "hip": 0.36, "fore": [0.1, 0.14, 0.13], "hind": [0.12, 0.15, 0.13],
		"leg_r": 0.022, "foot_angle": 0.35, "neck": [0.14, 0.06], "head": [0.19, 0.06], "snout": 0.4,
		"ears": [0.085, 0.045], "tail": [0.42, 0.06, 1.9], "neck_up": 0.45},
	"rabbit": {"len": 0.3, "r": 0.095, "w": 1.0, "hip": 0.15, "fore": [0.05, 0.07, 0.05], "hind": [0.08, 0.1, 0.13],
		"leg_r": 0.02, "foot_angle": 1.25, "neck": [0.05, 0.06], "head": [0.1, 0.055], "snout": 0.2,
		"ears": [0.1, 0.03], "tail": [0.04, 0.03, 1.6], "neck_up": 0.9},
	"raccoon": {"len": 0.52, "r": 0.14, "w": 1.05, "hip": 0.26, "fore": [0.08, 0.1, 0.08], "hind": [0.1, 0.12, 0.1],
		"leg_r": 0.03, "foot_angle": 1.2, "neck": [0.08, 0.075], "head": [0.15, 0.07], "snout": 0.3,
		"ears": [0.05, 0.035], "tail": [0.3, 0.06, 1.4], "neck_up": 0.35},
}

## Coats: base, back (darker stripe), belly, then the species' own marks.
const COATS := {
	"deer": {"base": Color(0.55, 0.39, 0.26), "back": Color(0.43, 0.3, 0.2), "belly": Color(0.86, 0.83, 0.76),
		"dark": Color(0.08, 0.07, 0.06), "winter": Color(0.4, 0.35, 0.3)},
	"fox": {"base": Color(0.74, 0.34, 0.1), "back": Color(0.62, 0.26, 0.08), "belly": Color(0.92, 0.9, 0.86),
		"dark": Color(0.08, 0.06, 0.05)},
	"rabbit": {"base": Color(0.5, 0.42, 0.33), "back": Color(0.4, 0.33, 0.26), "belly": Color(0.86, 0.84, 0.8),
		"dark": Color(0.2, 0.16, 0.13), "desert": Color(0.66, 0.56, 0.42)},
	"raccoon": {"base": Color(0.48, 0.46, 0.43), "back": Color(0.33, 0.32, 0.3), "belly": Color(0.66, 0.63, 0.58),
		"dark": Color(0.06, 0.06, 0.06)},
}

## How each body is drawn. girth, deep (depth against width) and arch (the
## back's rise, body radii) run from the rump (first) to the chest (last);
## neck_base/neck_top: the neck's thickness at its ends (neck radii); cheek: the
## skull's width against its height; muzzle: [at the stop, at the nose] (head
## radii); drop: how far the nose hangs below the skull's line; eye: [how far
## along the skull, out, up, size] (head radii); ear: its width from root to tip;
## fore, hind: leg thickness (leg radii); shoulder, haunch: the upper leg's
## swell; paw, paw_wide: the foot's size and how flat and wide it is.
const PROFILES := {
	"deer": {"girth": [0.9, 1.0, 1.0, 1.0, 1.05, 0.95], "deep": [1.0, 1.0, 1.0, 1.05, 1.1, 1.05], "arch": [0.0, 0.0, 0.0, 0.0, 0.0, 0.0],
		"neck_base": 1.75, "neck_top": 0.8, "cheek": 0.9, "muzzle": [0.55, 0.3], "drop": 0.18, "eye": [0.6, 0.6, 0.25, 0.13], "nose": 0.14,
		"ear": [0.5, 1.0, 0.9, 0.55, 0.1], "fore": 1.3, "hind": 1.6, "shoulder": 1.5, "haunch": 1.7, "paw": 0.8, "paw_wide": 0.9},
	"fox": {"girth": [0.78, 0.92, 0.9, 0.95, 1.08, 0.98], "deep": [0.95, 0.98, 0.92, 1.05, 1.25, 1.15], "arch": [0.0, 0.06, 0.05, 0.03, 0.0, 0.0],
		"neck_base": 1.9, "neck_top": 1.05, "cheek": 1.28, "muzzle": [0.5, 0.26], "drop": 0.22, "eye": [0.68, 0.66, 0.3, 0.12], "nose": 0.13,
		"ear": [0.85, 1.0, 0.8, 0.5, 0.06], "fore": 1.25, "hind": 1.45, "shoulder": 1.5, "haunch": 2.0, "paw": 0.95, "paw_wide": 1.0},
	"rabbit": {"girth": [0.95, 1.22, 1.2, 1.05, 0.92, 0.8], "deep": [1.0, 1.05, 1.05, 1.0, 1.0, 1.0], "arch": [0.0, 0.22, 0.3, 0.2, 0.06, 0.0],
		"neck_base": 1.5, "neck_top": 1.05, "cheek": 0.92, "muzzle": [0.78, 0.55], "drop": 0.2, "eye": [0.62, 0.66, 0.3, 0.15], "nose": 0.1,
		"ear": [0.45, 0.95, 1.0, 0.8, 0.25], "fore": 1.45, "hind": 1.5, "shoulder": 1.5, "haunch": 2.3, "paw": 1.1, "paw_wide": 1.15},
	"raccoon": {"girth": [0.92, 1.15, 1.18, 1.08, 0.98, 0.86], "deep": [1.0, 1.05, 1.08, 1.05, 1.0, 1.0], "arch": [0.0, 0.25, 0.36, 0.28, 0.1, 0.0],
		"neck_base": 1.6, "neck_top": 1.1, "cheek": 1.3, "muzzle": [0.52, 0.3], "drop": 0.25, "eye": [0.7, 0.6, 0.28, 0.1], "nose": 0.09,
		"ear": [0.9, 1.0, 0.95, 0.7, 0.2], "fore": 1.55, "hind": 1.8, "shoulder": 1.5, "haunch": 1.8, "paw": 1.25, "paw_wide": 1.3},
}

static var _meshes: Dictionary = {}     ## "species:variant" -> ArrayMesh
static var _material: ShaderMaterial
static var _models: Dictionary = {}     ## species -> ArrayMesh from tools/import_animal.gd, or null

const MODELS := "res://assets/animals/"


## A generated model of the species fitted to the skeleton (tools/import_animal.gd),
## if there is one: a skinned mesh carrying its rig and bind poses as metadata.
static func model(species: String) -> ArrayMesh:
	if not _models.has(species):
		var path := MODELS + species + ".res"
		if species.ends_with("_graze") and not ResourceLoader.exists(MODELS + species.trim_suffix("_graze") + ".res"):
			path = ""
		var m: ArrayMesh = load(path) if path != "" and ResourceLoader.exists(path) else null
		if m != null:
			var mat := ShaderMaterial.new()
			mat.shader = load("res://scene/real/real_animal.gdshader")
			mat.set_shader_parameter("coat_tex", load(MODELS + species + "_coat.png"))
			if ResourceLoader.exists(MODELS + species + "_normal.png"):
				mat.set_shader_parameter("normal_tex", load(MODELS + species + "_normal.png"))
				mat.set_shader_parameter("normal_depth", 1.0)
			m.surface_set_material(0, mat)
		_models[species] = m
	return _models[species]


## The same animal drawn grazing, fitted to the standing model's rig, if there is one.
static func grazing(species: String) -> ArrayMesh:
	return model(species + "_graze") if model(species) != null else null


## Each bone's bind pose (identity for the code-built bodies, whose parts are in
## their bones' space); `of` names a fitted model's other mesh ("_graze").
static func binds(species: String, of := "") -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	var m := model(species + of)
	if m != null:
		out.assign(m.get_meta("binds"))
	else:
		out.resize(BONES)
		out.fill(Transform3D.IDENTITY)
	return out


## The rest shape WildAnimal poses: attach points on the body (body bone space,
## z forward), the shapes's numbers, and which way each leg's middle joint bends.
static func shape(species: String) -> Dictionary:
	var m := model(species)
	if m != null:
		return shape_from(species, m.get_meta("rig"))
	var s: Dictionary = SHAPES[species]
	var L := float(s.len)
	var R := float(s.r)
	var hw := R * float(s.w) * 0.55
	# Hip and shoulder joints sit up inside the body, so the legs grow out of it.
	var hips: Array[Vector3] = [Vector3(hw, -R * HIP_IN, L * 0.33), Vector3(-hw, -R * HIP_IN, L * 0.33),
		Vector3(hw, -R * HIP_IN, -L * 0.34), Vector3(-hw, -R * HIP_IN, -L * 0.34)]
	var out := s.duplicate()
	out["hips"] = hips
	out["neck_at"] = Vector3(0.0, R * 0.35, L * 0.44)
	out["tail_at"] = Vector3(0.0, R * 0.45, -L * 0.48)
	out["ear_at"] = [Vector3(float(s.head[1]) * 0.55, float(s.head[1]) * 0.75, float(s.head[0]) * 0.25),
		Vector3(-float(s.head[1]) * 0.55, float(s.head[1]) * 0.75, float(s.head[0]) * 0.25)]
	out["leg_len"] = maxf(_sum(s.fore), _sum(s.hind))
	return out


## The shape a fitted model's measured rig gives (its hips, feet, joints and carriage).
static func shape_from(species: String, rig: Dictionary) -> Dictionary:
	var out: Dictionary = (SHAPES[species] as Dictionary).duplicate()
	out.merge(rig, true)
	out["leg_len"] = maxf(_sum(out.fore), _sum(out.hind))
	# A model drawn standing tall carries its neck higher than the code-built
	# bodies: find the neck's pitch that brings its nose down to the grass.
	var g := model(species + "_graze")
	if g != null:
		# Drawn grazing: its neck and head as that model has them.
		out["graze_up"] = float(g.get_meta("graze_neck")) - float(WildAnimal.POSES.graze[0])
		out["graze_head"] = float(g.get_meta("graze_head"))
		out["graze_neck"] = float(g.get_meta("graze_neck"))
		return out
	var base_y := float(out.hip) + float(out.r) * HIP_IN + (out.neck_at as Vector3).y
	var graze: Array = WildAnimal.POSES.graze
	var lo := -1.4
	var hi := float(out.neck_up)
	for i in 30:
		var np := (lo + hi) * 0.5
		var hp := -1.35                     # (WildAnimal._head_for: grazing, nose down)
		var bend := WildAnimal.neck_bend(np, float(out.neck_up))
		var nose := base_y + (sin(bend.x) + sin(bend.y)) * float(out.neck[0]) * 0.5 + sin(hp) * float(out.head[0])
		if nose > float(out.hip) * 0.2:      # (into the grass: it hides the last of the way)
			hi = np
		else:
			lo = np
	# (but no lower than level: further, one skin bends too far at the shoulders)
	out["graze_up"] = maxf(lo, 0.35) - float(graze[0])
	return out


static func _sum(a: Array) -> float:
	return float(a[0]) + float(a[1]) + float(a[2])


static func material() -> ShaderMaterial:
	if _material == null:
		_material = ShaderMaterial.new()
		_material.shader = load("res://scene/real/real_animal.gdshader")
	return _material


## The skinned mesh for a species ("buck" adds antlers; biome picks a coat).
static func mesh(species: String, variant := "", biome := "summer") -> ArrayMesh:
	var key := "%s:%s:%s" % [species, variant, biome]
	if model(species) != null:
		return model(species)
	if not _meshes.has(key):
		_meshes[key] = _build(species, variant, biome)
	return _meshes[key]


static func _build(species: String, variant: String, biome: String) -> ArrayMesh:
	var s := shape(species)
	var coat: Dictionary = (COATS[species] as Dictionary).duplicate()
	if biome == "winter" and coat.has("winter"):
		coat.base = coat.winter
		coat.back = (coat.winter as Color).darkened(0.25)
	if biome == "desert" and coat.has("desert"):
		coat.base = coat.desert
		coat.back = (coat.desert as Color).darkened(0.15)
	var b := Parts.new(species, coat)
	var L := float(s.len)
	var R := float(s.r)
	var pr: Dictionary = PROFILES.get(species, PROFILES.deer)
	# Body: an egg along z whose girth, depth and back line follow the species
	# (a fox deep in the chest and tucked up behind, a raccoon and a rabbit humped).
	# The back keeps its line where the body is deeper: the depth goes into the belly.
	b.loft(BODY, -L * 0.5, L * 0.5, 22, 16, func(t: float) -> Vector3:
		var e := pow(sin(PI * clampf(t * 0.96 + 0.02, 0.0, 1.0)), 0.55)
		var g := R * e * _curve(pr.girth, t)
		var deep := _curve(pr.deep, t)
		return Vector3(g * float(s.w), g * deep, R * _curve(pr.arch, t) * e - g * (deep - 1.0)))
	# Neck: from the shoulders up and forward (its bone points along it), full
	# where it leaves the shoulders so the two run together.
	var n: Array = s.neck
	b.loft(NECK, -float(n[1]) * 1.6, float(n[0]) + float(n[1]) * 0.5, 9, 12, func(t: float) -> Vector3:
		var r := float(n[1]) * lerpf(float(pr.neck_base), float(pr.neck_top), smoothstep(0.0, 0.85, t)) * _cap(t)
		return Vector3(r * 0.85, r, 0.0))
	# Head: a skull wide across the cheeks, then the muzzle tapering to the nose,
	# the jaw line a little low.
	var h: Array = s.head
	var hl := float(h[0])
	var hr := float(h[1])
	var sn := float(s.snout)
	b.loft(HEAD, -hr * 0.7, hl, 14, 12, func(t: float) -> Vector3:
		var skull := pow(sin(PI * clampf(t / (1.0 - sn) * 0.5 + 0.1, 0.0, 1.0)), 0.7)
		var m := clampf((t - (1.0 - sn)) / sn, 0.0, 1.0)
		var muzzle := lerpf(float(pr.muzzle[0]), float(pr.muzzle[1]), m) * (1.0 - 0.75 * smoothstep(0.86, 1.0, m))
		var k := smoothstep(1.0 - sn - 0.16, 1.0 - sn + 0.12, t)
		var w := hr * lerpf(skull, muzzle, k)
		return Vector3(w * lerpf(float(pr.cheek), 0.85, k), w, -hr * float(pr.drop) * smoothstep(0.45, 1.0, t)))
	var eye_z := (hl + hr * 0.7) * (1.0 - sn) * float(pr.eye[0]) - hr * 0.7
	for side in [-1.0, 1.0]:
		b.ball(HEAD, Vector3(hr * float(pr.eye[1]) * side, hr * float(pr.eye[2]), eye_z), hr * float(pr.eye[3]), coat.dark, "eye")
	b.ball(HEAD, Vector3(0.0, -hr * float(pr.drop) + hr * 0.04, hl - hr * 0.02), hr * float(pr.nose), coat.dark, "nose")
	if variant == "buck":
		_antlers(b, hr, hl)
	# Ears on their own bones: a fox's tall and pointed, a rabbit's long leaves,
	# a raccoon's small and round.
	var e: Array = s.ears
	for i in 2:
		b.loft(EAR_L + i, -float(e[0]) * 0.08, float(e[0]), 8, 10, func(t: float) -> Vector3:
			var w := float(e[1]) * _curve(pr.ear, t)
			return Vector3(w, maxf(w * 0.3, float(e[1]) * 0.05), 0.0))
	# Tail.
	var tl: Array = s.tail
	b.loft(TAIL, -float(tl[1]) * 0.4, float(tl[0]), 12, 12, func(t: float) -> Vector3:
		var r := float(tl[1]) * (0.55 + 0.45 * float(tl[2]) * sin(PI * clampf(t * 0.82 + 0.1, 0.0, 1.0))) * _cap(t)
		return Vector3(r, r, 0.0))
	# Legs: three bones each, every one rounded at both ends and as thick as its
	# neighbour where they meet, so a bent joint is a smooth knuckle. The upper
	# one is a haunch or shoulder: deep fore and aft, flat against the body.
	var lr := float(s.leg_r)
	for leg in LEGS:
		var lens: Array = s.fore if leg < 2 else s.hind
		var thick := float(pr.hind) if leg >= 2 else float(pr.fore)
		var radii := [lr * thick * float(pr.haunch if leg >= 2 else pr.shoulder), lr * thick, lr * lerpf(thick, 1.0, 0.6), lr * float(pr.paw)]
		for seg in 3:
			var r0 := float(radii[seg])
			var r1 := float(radii[seg + 1])
			var len := float(lens[seg])
			var bone := LEG0 + leg * 3 + seg
			var flat := 0.62 if seg == 0 else (0.85 if seg == 1 else float(pr.paw_wide))
			var z0 := -r0 * 0.85
			var z1 := len + r1 * (0.85 if seg < 2 else 0.6)
			b.loft(bone, z0, z1, 10, 10, func(t: float) -> Vector3:
				var z := lerpf(z0, z1, t)
				var r := lerpf(r0, r1, smoothstep(0.0, 1.0, clampf(z / len, 0.0, 1.0)))
				if seg == 0:
					r *= 1.0 + 0.25 * sin(PI * clampf(z / len, 0.0, 1.0))     # the muscle's swell
				if z < 0.0:
					r *= sqrt(maxf(1.0 - pow(z / z0, 2.0), 0.0004))
				elif z > len:
					r *= sqrt(maxf(1.0 - pow((z - len) / (z1 - len), 2.0), 0.0004))
				return Vector3(r * flat, r, 0.0))
	return b.commit(material())


## A smooth curve through evenly spaced values, at t in 0..1.
static func _curve(vals: Array, t: float) -> float:
	var x := clampf(t, 0.0, 1.0) * (vals.size() - 1)
	var i := mini(int(x), vals.size() - 2)
	return lerpf(float(vals[i]), float(vals[i + 1]), smoothstep(0.0, 1.0, x - i))


## Rounds a part's ends shut (1 along most of it, 0 at the very ends).
static func _cap(t: float) -> float:
	return pow(sin(PI * clampf(t, 0.0, 1.0)), 0.35)


## A buck's antlers: two curving beams with tines, on the head bone.
static func _antlers(b: Parts, hr: float, hl: float) -> void:
	var col := Color(0.55, 0.48, 0.38)
	for side in [-1.0, 1.0]:
		var base := Vector3(hr * 0.35 * side, hr * 0.85, hl * 0.12)
		var pts := PackedVector3Array()
		for i in 7:
			var t := float(i) / 6.0
			pts.append(base + Vector3(side * (0.05 + 0.16 * t), 0.06 + 0.18 * t - 0.06 * t * t, -0.06 + 0.16 * t * t))
		b.tube(HEAD, pts, 0.016, 0.008, col)
		for k in [2, 4, 5]:
			var p0 := pts[k]
			b.tube(HEAD, PackedVector3Array([p0, p0 + Vector3(side * 0.01, 0.12, 0.01)]), 0.01, 0.005, col)


## A part-by-part mesh builder: every vertex in its bone's own space, its coat colour baked.
class Parts:
	var species := ""
	var coat: Dictionary
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var c := PackedColorArray()
	var bones := PackedInt32Array()
	var weights := PackedFloat32Array()
	var idx := PackedInt32Array()
	var rng := RandomNumberGenerator.new()

	func _init(sp: String, cl: Dictionary) -> void:
		species = sp
		coat = cl
		rng.seed = hash(sp)

	func _add(bone: int, p: Vector3, nrm: Vector3, col: Color) -> void:
		v.append(p)
		n.append(nrm)
		c.append(col.srgb_to_linear())          # coats are picked as seen; the shaders work in linear light
		bones.append_array([bone, 0, 0, 0])
		weights.append_array([1.0, 0.0, 0.0, 0.0])

	## Rings along z from z0 to z1; ring(t) gives x and y half-sizes and a y offset.
	func loft(bone: int, z0: float, z1: float, rings: int, sides: int, ring: Callable) -> void:
		var first := v.size()
		for i in rings + 1:
			var t := float(i) / float(rings)
			var rr: Vector3 = ring.call(t)
			var z := lerpf(z0, z1, t)
			var tn := float(i + 1) / float(rings)
			var rn: Vector3 = ring.call(minf(tn, 1.0))
			var slope := (maxf(rn.x, rn.y) - maxf(rr.x, rr.y)) / maxf((z1 - z0) / rings, 1e-4)
			for k in sides + 1:
				var a := TAU * float(k) / float(sides)
				var dir := Vector3(cos(a), sin(a), 0.0)
				var p := Vector3(dir.x * rr.x, dir.y * rr.y + rr.z, z)
				var nrm := Vector3(dir.x / maxf(rr.x, 1e-4), dir.y / maxf(rr.y, 1e-4), -slope / maxf(maxf(rr.x, rr.y), 1e-4)).normalized()
				_add(bone, p, nrm, _coat(bone, t, dir, p))
		for i in rings:
			for k in sides:
				var a0 := first + i * (sides + 1) + k
				var a1 := a0 + sides + 1
				idx.append_array([a0, a1, a0 + 1, a0 + 1, a1, a1 + 1])

	## A small ball (an eye, a nose) of one colour.
	func ball(bone: int, o: Vector3, r: float, col: Color, _what: String) -> void:
		var first := v.size()
		for i in 4:
			for k in 7:
				var th := PI * float(i) / 3.0
				var ph := TAU * float(k) / 6.0
				var d := Vector3(sin(th) * cos(ph), cos(th), sin(th) * sin(ph))
				_add(bone, o + d * r, d, col)
		for i in 3:
			for k in 6:
				var a0 := first + i * 7 + k
				var a1 := a0 + 7
				idx.append_array([a0, a1, a0 + 1, a0 + 1, a1, a1 + 1])

	## A thin tapering tube (antler beams and tines) of one colour.
	func tube(bone: int, pts: PackedVector3Array, r0: float, r1: float, col: Color) -> void:
		var first := v.size()
		var sides := 5
		for i in pts.size():
			var tg := (pts[mini(i + 1, pts.size() - 1)] - pts[maxi(i - 1, 0)]).normalized()
			var side := tg.cross(Vector3.FORWARD if absf(tg.z) < 0.9 else Vector3.UP).normalized()
			var up := side.cross(tg).normalized()
			var r := lerpf(r0, r1, float(i) / float(pts.size() - 1))
			for k in sides + 1:
				var a := TAU * float(k) / float(sides)
				var d := side * cos(a) + up * sin(a)
				_add(bone, pts[i] + d * r, d, col)
		for i in pts.size() - 1:
			for k in sides:
				var a0 := first + i * (sides + 1) + k
				var a1 := a0 + sides + 1
				idx.append_array([a0, a1, a0 + 1, a0 + 1, a1, a1 + 1])

	## The coat at a point of a part: dir is the ring's outward direction (y up), t along the part.
	func _coat(bone: int, t: float, dir: Vector3, p: Vector3) -> Color:
		var base: Color = coat.base
		var up := dir.y
		var col := base.lerp(coat.back, smoothstep(0.55, 0.95, up))
		var belly: Color = coat.belly
		var dark: Color = coat.dark
		match species:
			"deer":
				if bone == BODY:
					col = col.lerp(belly, smoothstep(-0.55, -0.85, up))
					col = col.lerp(belly, smoothstep(0.1, 0.0, t) * smoothstep(-0.2, 0.3, -up + 0.5))   # white rump patch
				elif bone == NECK:
					col = col.lerp(belly, smoothstep(-0.4, -0.8, up) * smoothstep(0.6, 0.9, t))         # white throat
				elif bone == HEAD:
					col = col.lerp(dark, smoothstep(0.92, 0.99, t))                                     # black nose
					col = col.lerp(belly, smoothstep(0.75, 0.86, t) * smoothstep(-0.2, -0.7, up))       # white chin
				elif bone == TAIL:
					col = col.lerp(belly, smoothstep(0.0, -0.4, up))                                     # the white flag beneath
				elif bone >= LEG0:
					col = col.lerp(dark, smoothstep(0.85, 1.0, t) * (1.0 if (bone - LEG0) % 3 == 2 else 0.0))
					col = col.lerp(belly, 0.35 * smoothstep(-0.3, -0.8, dir.x * (1.0 if (bone - LEG0) / 3 % 2 == 0 else -1.0)))
				elif bone == EAR_L or bone == EAR_R:
					col = col.lerp(dark, smoothstep(0.8, 1.0, t))
			"fox":
				if bone == BODY:
					col = col.lerp(belly, smoothstep(-0.5, -0.85, up) * smoothstep(0.35, 0.8, t))
				elif bone == NECK or bone == HEAD:
					col = col.lerp(belly, smoothstep(-0.3, -0.7, up))                                    # white chest, chin and cheeks
					if bone == HEAD:
						col = col.lerp(dark, smoothstep(0.94, 1.0, t))
				elif bone == TAIL:
					col = col.lerp(belly, smoothstep(0.8, 0.9, t))                                       # white tip
				elif bone >= LEG0:
					var seg := (bone - LEG0) % 3
					col = col.lerp(dark, 1.0 if seg == 2 else smoothstep(0.4, 0.9, t) * (1.0 if seg == 1 else 0.0))   # black socks
				elif bone == EAR_L or bone == EAR_R:
					col = col.lerp(dark, smoothstep(-0.2, 0.4, -dir.y) * 0.0 + smoothstep(0.3, 0.8, t))
			"rabbit":
				if bone == BODY:
					col = col.lerp(belly, smoothstep(-0.5, -0.85, up))
				elif bone == TAIL:
					col = belly                                                                           # the cotton tail
				elif bone == EAR_L or bone == EAR_R:
					col = col.lerp(dark, smoothstep(0.85, 1.0, t))
				elif bone == HEAD:
					col = col.lerp(belly, 0.4 * smoothstep(-0.3, -0.7, up))
			"raccoon":
				if bone == BODY:
					col = col.lerp(belly, smoothstep(-0.6, -0.9, up))
				elif bone == HEAD:
					var pale := belly.lightened(0.35)
					col = col.lerp(pale, smoothstep(0.26, 0.34, t) * (1.0 - smoothstep(0.38, 0.44, t)) * smoothstep(-0.2, 0.3, up) * 0.8)   # pale brows
					var mask := smoothstep(0.38, 0.44, t) * (1.0 - smoothstep(0.56, 0.64, t)) * smoothstep(-0.75, -0.35, up) * (1.0 - 0.6 * smoothstep(0.9, 1.0, up))
					col = col.lerp(dark, mask)                                                            # the black mask across the eyes
					col = col.lerp(pale, 0.75 * smoothstep(0.6, 0.68, t) * (1.0 - smoothstep(0.8, 0.9, t)) * (1.0 - 0.8 * smoothstep(0.5, 0.9, up)))   # pale muzzle, a dark stripe down the nose
					col = col.lerp(dark, 0.3 * smoothstep(0.84, 0.92, t))
					col = col.lerp(dark, smoothstep(0.96, 1.0, t))
				elif bone == TAIL:
					col = col.lerp(dark, 1.0 if fposmod(t * 5.0, 1.0) >= 0.5 else 0.0)                               # ringed
				elif bone >= LEG0:
					col = col.lerp(dark, (0.85 if (bone - LEG0) % 3 == 2 else 0.25 + 0.3 * float((bone - LEG0) % 3 == 1) * smoothstep(0.3, 1.0, t)))
				elif bone == EAR_L or bone == EAR_R:
					col = col.lerp(belly, smoothstep(0.6, 1.0, t))
		# A little irregularity, so no two patches of coat are the same flat colour.
		var j := 0.94 + 0.12 * fposmod(sin(p.x * 91.7 + p.y * 47.3 + p.z * 13.1 + bone * 3.7) * 437.585, 1.0)
		return Color(col.r * j, col.g * j, col.b * j, 1.0)

	func commit(mat: Material) -> ArrayMesh:
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = v
		arr[Mesh.ARRAY_NORMAL] = n
		arr[Mesh.ARRAY_COLOR] = c
		arr[Mesh.ARRAY_BONES] = bones
		arr[Mesh.ARRAY_WEIGHTS] = weights
		arr[Mesh.ARRAY_INDEX] = idx
		var m := ArrayMesh.new()
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		m.surface_set_material(0, mat)
		return m
