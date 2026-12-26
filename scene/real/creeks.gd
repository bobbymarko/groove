class_name Creeks
extends Node3D
## The creeks and falls of a showcase route (its streams.json, laid into the
## ground by tools/build_showcase.py): a band of running water down each bed.

const PIECE := 40          ## path points in one mesh (2 m apart)
const ACROSS := 6
const SEEN := 1100.0


func build(dem: RouteDem) -> void:
	name = "Creeks"
	var mat := ShaderMaterial.new()
	mat.shader = load("res://scene/real/creek.gdshader")
	var jobs: Array = []
	for s: PackedVector4Array in dem.streams:
		var along := PackedFloat32Array([0.0])
		for i in range(1, s.size()):
			var d := s[i] - s[i - 1]
			along.append(along[-1] + Vector3(d.x, d.y, d.z).length())
		var from := 0
		while from < s.size() - 1:
			jobs.append([s, along, from, mini(from + PIECE, s.size() - 1)])
			from += PIECE
	var made := []
	made.resize(jobs.size())
	var work := WorkerThreadPool.add_group_task(func(i: int) -> void:
		made[i] = _piece(dem, jobs[i][0], jobs[i][1], jobs[i][2], jobs[i][3]), jobs.size())
	WorkerThreadPool.wait_for_group_task_completion(work)
	for a: Array in made:
		var m := ArrayMesh.new()
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
		var mi := MeshInstance3D.new()
		mi.mesh = m
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visibility_range_end = SEEN
		add_child(mi)


## UV: metres across and down the stream. COLOR r: how steeply it falls; g: 0 at
## its middle .. 1 at the edge; b: half its width / 8 m.
static func _piece(dem: RouteDem, s: PackedVector4Array, along: PackedFloat32Array, from: int, to: int) -> Array:
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var c := PackedColorArray()
	var uv := PackedVector2Array()
	var idx := PackedInt32Array()
	for i in range(from, to + 1):
		var a := s[maxi(i - 1, 0)]
		var b := s[mini(i + 1, s.size() - 1)]
		var run := Vector2(b.x - a.x, b.z - a.z)
		var fall := (a.y - b.y) / maxf(run.length(), 0.5)
		run = run.normalized()
		var side := Vector3(-run.y, 0.0, run.x)
		var up := Vector3(run.x * fall, 1.0, run.y * fall).normalized()
		var steep := clampf(fall / 1.5, 0.0, 1.0)
		var half := s[i].w + 0.35
		for k in ACROSS + 1:
			var o := lerpf(-1.0, 1.0, float(k) / ACROSS)
			var p := Vector3(s[i].x, s[i].y, s[i].z) + side * o * half
			# Down a fall it clings to the rock.
			var g := dem.height(p.x, p.z) + 0.1
			if g > p.y or steep > 0.3:
				p.y = lerpf(p.y, g, clampf(steep * 3.0, 0.0, 1.0)) if g < p.y else (g if absf(o) < 0.9 or steep > 0.3 else p.y)
			v.append(p + up * steep * 0.2)
			n.append(up)
			c.append(Color(steep, absf(o), clampf(half / 8.0, 0.0, 1.0)))
			uv.append(Vector2(o * half, along[i]))
	for i in to - from:
		for k in ACROSS:
			var q := i * (ACROSS + 1) + k
			var w := q + ACROSS + 1
			idx.append_array([q, w, q + 1, q + 1, w, w + 1])
	var out := []
	out.resize(Mesh.ARRAY_MAX)
	out[Mesh.ARRAY_VERTEX] = v
	out[Mesh.ARRAY_NORMAL] = n
	out[Mesh.ARRAY_COLOR] = c
	out[Mesh.ARRAY_TEX_UV] = uv
	out[Mesh.ARRAY_INDEX] = idx
	return out
