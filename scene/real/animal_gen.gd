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
const TAIL2 := 19        ## and the far half of its tail, which trails and sways
const BONES := 20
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

static var _meshes: Dictionary = {}     ## "species:variant:coat" -> ArrayMesh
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
	# (but no lower than its skin bears at the shoulders)
	out["graze_up"] = maxf(lo, float(out.get("graze_low", 0.35))) - float(graze[0])
	return out


static func _sum(a: Array) -> float:
	return float(a[0]) + float(a[1]) + float(a[2])


static func material() -> ShaderMaterial:
	if _material == null:
		_material = ShaderMaterial.new()
		_material.shader = load("res://scene/real/real_animal.gdshader")
		_material.set_shader_parameter("rest_place", true)     # (the built meshes carry it: Parts.commit)
	return _material


## The skinned mesh for a species ("buck" adds antlers; biome picks a coat).
static func mesh(species: String, variant := "", biome := "summer") -> ArrayMesh:
	# Only winter and desert have a coat of their own: every other place shares one mesh.
	var key := "%s:%s:%s" % [species, variant, biome if biome in ["winter", "desert"] else ""]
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
	# Body: an egg along z, deeper at the chest, the rump rounder on a rabbit or raccoon.
	var rear := 1.15 if species in ["rabbit", "raccoon"] else 0.95
	b.loft(BODY, -L * 0.5, L * 0.5, 14, 12, func(t: float) -> Vector3:
		var e := sin(PI * clampf(t * 0.98 + 0.01, 0.0, 1.0))
		var deep := lerpf(rear, 1.05, t)
		return Vector3(R * float(s.w) * pow(e, 0.6) * deep, R * pow(e, 0.55) * deep, (t - 0.5) * 0.06 * R))
	# Neck: from the shoulders up and forward (its bone points along it).
	var n: Array = s.neck
	b.loft(NECK, -float(n[1]) * 1.4, float(n[0]) + float(n[1]) * 0.4, 7, 10, func(t: float) -> Vector3:
		var r := float(n[1]) * lerpf(1.75, 0.8, smoothstep(0.0, 0.8, t)) * _cap(t)
		return Vector3(r * 0.8, r, 0.0))
	# Head: skull then snout, tapering to the nose, the jaw a little low.
	var h: Array = s.head
	var hl := float(h[0])
	var hr := float(h[1])
	var sn := float(s.snout)
	b.loft(HEAD, -hr * 0.6, hl, 9, 10, func(t: float) -> Vector3:
		var skull := sin(PI * clampf(t / (1.0 - sn) * 0.5 + 0.12, 0.0, 1.0))
		var w := hr * lerpf(skull, lerpf(0.55, 0.22, (t - (1.0 - sn)) / sn), smoothstep(1.0 - sn - 0.1, 1.0 - sn + 0.1, t))
		return Vector3(w * 0.9, w, -hr * 0.18 * smoothstep(0.5, 1.0, t)))
	for side in [-1.0, 1.0]:
		var o := Vector3(hr * 0.42 * side, -hr * 0.05, hl * 0.22 - hr * 0.6 * 0.3)
		b.ball(HEAD, o + Vector3(0.0, hr * 0.15, 0.0), hr * 0.14, coat.dark, "eye")
	if variant == "buck":
		_antlers(b, hr, hl)
	# Ears: flat leaves on their own bones.
	var e: Array = s.ears
	for i in 2:
		b.loft(EAR_L + i, 0.0, float(e[0]), 5, 6, func(t: float) -> Vector3:
			var w := float(e[1]) * sin(PI * clampf(t * 0.85 + 0.12, 0.0, 1.0))
			return Vector3(w, w * 0.35, 0.0))
	# Tail.
	var tl: Array = s.tail
	b.loft(TAIL, 0.0, float(tl[0]), 7, 9, func(t: float) -> Vector3:
		var r := float(tl[1]) * (0.6 + 0.4 * float(tl[2]) * sin(PI * clampf(t * 0.9 + 0.1, 0.0, 1.0))) * _cap(t)
		return Vector3(r, r, 0.0))
	# Legs: three tapered bones each.
	var lr := float(s.leg_r)
	for leg in LEGS:
		var lens: Array = s.fore if leg < 2 else s.hind
		var thick := 1.6 if leg >= 2 else 1.3
		for seg in 3:
			var r0 := lr * lerpf(thick, 0.75, float(seg) / 3.0)
			var r1 := lr * lerpf(thick, 0.75, float(seg + 1) / 3.0)
			var swell := 0.0
			if seg == 0:
				r0 *= 1.7      # the thigh or shoulder swells into the body
				swell = 0.35
			elif seg == 1:
				swell = 0.25   # the forearm or gaskin a little fuller in its upper half
			var bone := LEG0 + leg * 3 + seg
			var last := seg == 2
			# Segments run on past their joints into the next (no gap at a bent knee);
			# only the foot is rounded off, at the hoof or paw.
			b.loft(bone, -r0 * 0.9, float(lens[seg]) + (r1 * 0.5 if last else r1 * 0.9), 6, 8, func(t: float) -> Vector3:
				var r := lerpf(r0, r1, smoothstep(0.0, 1.0, t)) * (1.0 + swell * sin(PI * clampf(t * 1.4, 0.0, 1.0))) * (_cap(maxf(t, 0.5)) if last else 1.0)
				return Vector3(r * (0.7 if seg == 0 else 0.8), r, 0.0))
	return b.commit(material())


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

	func _init(sp: String, cl: Dictionary) -> void:
		species = sp
		coat = cl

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
				idx.append_array([a0, a0 + 1, a1, a0 + 1, a1 + 1, a1])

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
					col = col.lerp(dark, smoothstep(0.3, 0.8, t))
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
					var mask := smoothstep(0.35, 0.5, t) * (1.0 - smoothstep(0.7, 0.82, t)) * smoothstep(-0.6, 0.0, up)
					col = col.lerp(dark, mask)                                                            # the black mask
					col = col.lerp(belly, smoothstep(0.84, 0.92, t) * (1.0 - smoothstep(0.96, 1.0, t)))   # pale muzzle
					col = col.lerp(dark, smoothstep(0.97, 1.0, t))
				elif bone == TAIL:
					col = col.lerp(dark, 1.0 if fposmod(t * 5.0, 1.0) >= 0.5 else 0.0)                               # ringed
				elif bone >= LEG0:
					col = col.lerp(dark, 0.5 * smoothstep(0.3, 1.0, t))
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
		# Each point's own place once more, as a spare attribute (CUSTOM0). The bones move
		# VERTEX before the shader sees it, so the fur's grain laid out by VERTEX slid over
		# a leg or neck as it moved; laid out by this it stays on the coat.
		var rest := PackedFloat32Array()
		rest.resize(v.size() * 3)
		for i in v.size():
			rest[i * 3] = v[i].x
			rest[i * 3 + 1] = v[i].y
			rest[i * 3 + 2] = v[i].z
		arr[Mesh.ARRAY_CUSTOM0] = rest
		var m := ArrayMesh.new()
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr, [], {}, Mesh.ARRAY_CUSTOM_RGB_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
		m.surface_set_material(0, mat)
		return m
