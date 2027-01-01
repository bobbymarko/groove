extends TestCase
## Fitted models (tools/import_animal.gd): the fox hangs on the same skeleton as
## the built animals, its brush moving apart from its hind legs.


func test_the_foxs_brush_never_hangs_on_its_legs() -> void:
	var m := AnimalGen.model("fox")
	assert_true(m != null)
	assert_eq(AnimalGen.binds("fox").size(), AnimalGen.BONES)
	var arr := m.surface_get_arrays(0)
	var bones: PackedInt32Array = arr[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = arr[Mesh.ARRAY_WEIGHTS]
	var torn := 0
	var tail := 0
	for v in weights.size() / 4:
		var t := 0.0
		var leg := 0.0
		for k in 4:
			var b := bones[v * 4 + k]
			if b == AnimalGen.TAIL2:
				t += weights[v * 4 + k]
			elif b >= AnimalGen.LEG0 and b < AnimalGen.LEG0 + 12:
				leg += weights[v * 4 + k]
		tail += int(t > 0.5)
		torn += int(t > 0.05 and leg > 0.05)
	assert_true(tail > 500, str(tail))
	assert_eq(torn, 0)


class Flat extends TerrainStreamer:
	func surface(_x: float, _z: float, _t: Trail = trail) -> float:
		return 0.0


func test_no_leg_is_ever_drawn_longer_than_it_is() -> void:
	var root := (Engine.get_main_loop() as SceneTree).root
	var ground := Flat.new(Trail.new())
	for sp in ["fox", "deer", "rabbit", "raccoon"]:
		var mv: Dictionary = WildAnimal.MOVES[sp]
		for gait in [["walk", mv.walk], [mv.away_gait, mv.away], [mv.flee_gait, mv.flee]]:
			var a := WildAnimal.new()
			root.add_child(a)
			a.set_process(false)
			a.setup(sp, "", "summer", ground, Vector3.ZERO, PI * 0.5, Vector3.RIGHT, 1.0, 3)
			a.gait = gait[0]
			a.speed = gait[1]
			var worst := 0.0
			for f in 120:
				a.position.x += a.speed / 60.0
				a._step_feet(1.0 / 60.0)
				a._pose()
				for i in AnimalGen.LEGS:
					var lens: Array = a._sh.fore if i < 2 else a._sh.hind
					var b := AnimalGen.LEG0 + i * 3
					var knee := a._skel.get_bone_pose_position(b + 1)
					worst = maxf(worst, a._skel.get_bone_pose_position(b).distance_to(knee) / float(lens[0]))
					worst = maxf(worst, knee.distance_to(a._skel.get_bone_pose_position(b + 2)) / float(lens[1]))
			assert_true(worst < 1.01, "%s %s: %.2f" % [sp, gait[0], worst])
			a.free()
	# Nor when a fox pounces: its hind feet leave the ground with it.
	var fox := WildAnimal.new()
	root.add_child(fox)
	fox.set_process(false)
	fox.setup("fox", "", "summer", ground, Vector3.ZERO, PI * 0.5, Vector3.RIGHT, 1.0, 3)
	fox.state = WildAnimal.State.IDLE
	fox._action = "pounce"
	fox._timer = 2.2
	fox.speed = 0.0
	var far := 0.0
	for f in 120:
		fox._timer -= 1.0 / 60.0
		fox._idle(1.0 / 60.0)
		fox._want_speed = 0.0
		fox._step_feet(1.0 / 60.0)
		fox._pose()
		for i in AnimalGen.LEGS:
			far = maxf(far, fox._skel.get_bone_pose_position(AnimalGen.LEG0 + i * 3).distance_to(fox._foot_m[i]))
	assert_true(fox.position.length() > 0.8, str(fox.position))
	assert_true(far < fox._leg * 1.25, "%.2f of %.2f" % [far, fox._leg])
	fox.free()
	ground.free()


## The skin itself, posed through a run: the lower legs never go inside the body
## (a deer's did), and no edge is pulled far (a scrap of the fox's brush was
## caught on its thigh).
func test_the_skin_holds_together_at_a_run() -> void:
	var root := (Engine.get_main_loop() as SceneTree).root
	var ground := Flat.new(Trail.new())
	for sp in ["fox", "deer", "rabbit", "raccoon"]:
		var m := AnimalGen.model(sp)
		var binds := AnimalGen.binds(sp)
		var arr := m.surface_get_arrays(0)
		var at: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var bones: PackedInt32Array = arr[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = arr[Mesh.ARRAY_WEIGHTS]
		var index: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		# How wide the body is, over a grid seen from the side; and the lower legs' skin.
		var box := m.get_aabb()
		var cell := func(p: Vector3) -> Vector2i:
			return Vector2i(int((p.z - box.position.z) / box.size.z * 40.0), int((p.y - box.position.y) / box.size.y * 40.0))
		var wide := {}
		var low: Array[int] = []
		for i in at.size():
			var body := 0.0
			var shin := 0.0
			for k in 4:
				var b := bones[i * 4 + k] - AnimalGen.LEG0
				if bones[i * 4 + k] == AnimalGen.BODY:
					body += weights[i * 4 + k]
				elif b >= 0 and b < 12 and b % 3 > 0:
					shin += weights[i * 4 + k]
			if body > 0.6:
				var c: Vector2i = cell.call(at[i])
				wide[c] = maxf(wide.get(c, 0.0), absf(at[i].x))
			if shin > 0.75:
				low.append(i)
		var a := WildAnimal.new()
		root.add_child(a)
		a.set_process(false)
		a.setup(sp, "", "summer", ground, Vector3.ZERO, PI * 0.5, Vector3.RIGHT, 1.0, 3)
		a.state = WildAnimal.State.FLEE
		a.gait = WildAnimal.MOVES[sp].flee_gait
		a.speed = WildAnimal.MOVES[sp].flee
		var inside := 0
		var pulled := 0.0
		for f in 72:
			a.position.x += a.speed / 60.0
			a._animate(1.0 / 60.0, a.position + Vector3(0.0, 0.0, 90.0), 100.0)
			a._pose()
			if f < 40 or f % 4 != 0:
				continue
			var t: Array[Transform3D] = []
			for b in AnimalGen.BONES:
				t.append(a._skel.get_bone_pose(b) * (binds[b] if b < binds.size() else Transform3D.IDENTITY))
			var now := PackedVector3Array()
			now.resize(at.size())
			for i in at.size():
				for k in 4:
					if weights[i * 4 + k] > 0.0:
						now[i] += (t[bones[i * 4 + k]] * at[i]) * weights[i * 4 + k]
			var n := 0
			var back := t[AnimalGen.BODY].affine_inverse()
			for i in low:
				var q := back * now[i]
				n += int(wide.get(cell.call(q), 0.0) - absf(q.x) > 0.02 * float(a._sh.hip))
			inside = maxi(inside, n)
			for e in range(0, index.size(), 3):
				pulled = maxf(pulled, now[index[e]].distance_to(now[index[e + 1]]) - at[index[e]].distance_to(at[index[e + 1]]))
		assert_true(low.size() > 500, str(low.size()))
		assert_true(inside < low.size() * 0.02, "%s: %d of %d inside" % [sp, inside, low.size()])
		assert_true(pulled < 0.1 * float(a._sh.len), "%s: pulled %.3f" % [sp, pulled])
		a.free()
	ground.free()


## From one movement to the next with no jump: around a change no joint's speed
## changes more in a frame than it does in the strides themselves.
func test_movements_run_into_each_other() -> void:
	var root := (Engine.get_main_loop() as SceneTree).root
	var ground := Flat.new(Trail.new())
	for sp in ["fox", "deer", "rabbit", "raccoon"]:
		var mv: Dictionary = WildAnimal.MOVES[sp]
		var paces := {"stand": [0.0, "walk"], "walk": [mv.walk, "walk"], "away": [mv.away, mv.away_gait], "run": [mv.flee, mv.flee_gait]}
		var stride := 0.0           # the most in a steady run
		for c in [["run", "run"], ["stand", "walk"], ["walk", "stand"], ["walk", "run"], ["away", "run"], ["run", "away"], ["run", "stand"], ["stand", "run"]]:
			var a := WildAnimal.new()
			root.add_child(a)
			a.set_process(false)
			a.setup(sp, "", "summer", ground, Vector3.ZERO, PI * 0.5, Vector3.RIGHT, 1.0, 3)
			a.speed = paces[c[0]][0]
			var most := 0.0
			var last: Array[Vector3] = []
			var before: Array[Vector3] = []
			for f in 220:
				var pace: Array = paces[c[0] if f < 90 else c[1]]
				a.state = WildAnimal.State.FLEE if pace[1] == mv.flee_gait else WildAnimal.State.MOVE_OFF
				a.gait = pace[1]
				a.speed = move_toward(a.speed, pace[0], 0.1)
				a.position.x += a.speed / 60.0
				a._animate(1.0 / 60.0, a.position + Vector3(0.0, 0.0, 30.0), 100.0)
				a._pose()
				var now: Array[Vector3] = []
				for b in AnimalGen.BONES:
					now.append(a._skel.get_bone_pose_position(b))
					if f > 80:
						most = maxf(most, (now[b] - last[b] * 2.0 + before[b]).length())
				before = last if f > 0 else now
				last = now
			if c[0] == c[1]:
				stride = most
			assert_true(most < maxf(0.6 * float(a._sh.hip), stride * 1.3), "%s, %s to %s: %.2f of its leg" % [sp, c[0], c[1], most / float(a._sh.hip)])
			a.free()
	ground.free()


## No holes in the skin: every edge has skin on both sides (the rabbit's cheeks
## and neck were cut open when its whiskers were trimmed).
func test_no_animal_has_a_hole_in_it() -> void:
	for sp in ["fox", "deer", "rabbit", "raccoon"]:
		var arr := (load(AnimalGen.MODELS + sp + ".res") as ArrayMesh).surface_get_arrays(0)
		var at: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var index: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		var first := {}
		var same := PackedInt32Array()
		for p in at:
			var key := Vector3i((p * 20000.0).round())
			if not first.has(key):
				first[key] = first.size()
			same.append(first[key])
		var edges := {}
		for t in range(0, index.size(), 3):
			for k in 3:
				edges[Vector2i(same[index[t + k]], same[index[t + (k + 1) % 3]])] = true
		var open := 0
		for e: Vector2i in edges:
			open += int(e.x != e.y and not edges.has(Vector2i(e.y, e.x)))
		assert_eq(open, 0, sp)



## Looking round as far as it does, an animal's neck gives evenly: its skull keeps
## its shape and no part of the neck is drawn out into streaks.
func test_a_turned_head_does_not_stretch_the_skin() -> void:
	var root := (Engine.get_main_loop() as SceneTree).root
	var ground := Flat.new(Trail.new())
	for sp in ["fox", "deer", "rabbit", "raccoon"]:
		var arr := AnimalGen.model(sp).surface_get_arrays(0)
		var at: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var bones: PackedInt32Array = arr[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = arr[Mesh.ARRAY_WEIGHTS]
		var index: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		var binds := AnimalGen.binds(sp)
		var a := WildAnimal.new()
		root.add_child(a)
		a.set_process(false)
		a.setup(sp, "", "summer", ground, Vector3.ZERO, PI * 0.5, Vector3.RIGHT, 1.0, 3)
		var posed: Array[PackedVector3Array] = []
		for yaw in [0.0, a._turn]:
			a._neck.y = yaw
			a._pose()
			var out := PackedVector3Array()
			for v in at.size():
				var q := Vector3.ZERO
				for k in 4:
					var b := bones[v * 4 + k]
					q += a._skel.get_bone_pose(b) * binds[b] * at[v] * weights[v * 4 + k]
				out.append(q)
			posed.append(out)
		var skin := 0.0
		var drawn := 0.0
		for t in range(0, index.size(), 3):
			var legs := false
			for k in 12:
				var b := bones[index[t + k / 4] * 4 + k % 4]
				legs = legs or (weights[index[t + k / 4] * 4 + k % 4] > 0.0 and b >= AnimalGen.LEG0 and b < AnimalGen.LEG0 + 12)
			if legs or at[index[t]].z < 0.0:
				continue
			var most := 0.0
			for k in 3:
				var i := index[t + k]
				var j := index[t + (k + 1) % 3]
				most = maxf(most, posed[1][i].distance_to(posed[1][j]) / maxf(posed[0][i].distance_to(posed[0][j]), 1e-5))
			var area := (at[index[t + 1]] - at[index[t]]).cross(at[index[t + 2]] - at[index[t]]).length()
			skin += area
			drawn += area if most > 1.9 else 0.0
		assert_true(drawn < skin * 0.01, "%s: %.1f%% of its skin is drawn out" % [sp, 100.0 * drawn / skin])
		a.free()
	ground.free()


## Pulled up from a run, and pouncing straight after, a leg left behind is not drawn out.
func test_legs_keep_their_length_stopping_and_pouncing() -> void:
	var root := (Engine.get_main_loop() as SceneTree).root
	var ground := Flat.new(Trail.new())
	for sp in ["fox", "deer", "rabbit", "raccoon"]:
		var a := WildAnimal.new()
		root.add_child(a)
		a.set_process(false)
		a.setup(sp, "", "summer", ground, Vector3.ZERO, PI * 0.5, Vector3.RIGHT, 1.0, 3)
		var mv: Dictionary = WildAnimal.MOVES[sp]
		var worst := 0.0
		for stop in [60, 67, 74, 81]:
			a.state = WildAnimal.State.FLEE
			a.gait = str(mv.flee_gait)
			a._want_speed = float(mv.flee)
			for f in stop + 200:
				if f == stop:
					a.state = WildAnimal.State.IDLE
					a._want_speed = 0.0
					a._action = "pounce" if sp == "fox" else "look"
					a._timer = 2.2
				if f >= stop and sp == "fox" and a.speed < 0.05 and a._timer > 0.0:
					a._timer -= 1.0 / 60.0
					if a._timer > 0.0:
						a._idle(1.0 / 60.0)
				a._move(1.0 / 60.0)
				a._animate(1.0 / 60.0, a.position + Vector3(0.0, 0.0, 90.0), 100.0)
				a._pose()
				for i in AnimalGen.LEGS:
					var lens: Array = a._sh.fore if i < 2 else a._sh.hind
					for j in 2:
						var b := AnimalGen.LEG0 + i * 3 + j
						worst = maxf(worst, a._skel.get_bone_pose_position(b).distance_to(a._skel.get_bone_pose_position(b + 1)) / float(lens[j]))
		assert_true(worst < 1.15, "%s: a leg %.2f times its length" % [sp, worst])
		a.free()
	ground.free()


## Sniffing and foraging, a nose is at the ground, not held over it.
func test_a_sniffing_nose_reaches_the_ground() -> void:
	var root := (Engine.get_main_loop() as SceneTree).root
	var ground := Flat.new(Trail.new())
	for what in [["fox", "sniff"], ["raccoon", "forage"], ["rabbit", "graze"], ["deer", "graze"]]:
		var a := WildAnimal.new()
		root.add_child(a)
		a.set_process(false)
		a.setup(what[0], "", "summer", ground, Vector3.ZERO, 0.0, Vector3.RIGHT, 1.0, 3)
		a.state = WildAnimal.State.IDLE
		a._action = what[1]
		a.speed = 0.0
		a._want_speed = 0.0
		for f in 300:
			a._animate(1.0 / 60.0, Vector3(0, 0, -500), 500.0)
			a._pose()
		var nose := a._skel.get_bone_global_pose(AnimalGen.HEAD) * Vector3(0.0, 0.0, float(a._sh.head[0]))
		assert_true(nose.y < 0.06 and nose.y > -0.02, "%s: %.3f m up" % [what[0], nose.y])
		a.free()
	ground.free()


## A deer's neck coming down to graze opens like a fan (Bob, 2027-01-01: drawn out evenly
## it "gets rubbery long"): its crest lengthens, about twice, its front never does, and
## its forelegs stay as straight as it stands on them, its feet where they were.
func test_a_grazing_deers_neck_is_not_drawn_out() -> void:
	var root := (Engine.get_main_loop() as SceneTree).root
	var ground := Flat.new(Trail.new())
	var a := WildAnimal.new()
	root.add_child(a)
	a.set_process(false)
	a.setup("deer", "", "summer", ground, Vector3.ZERO, 0.0, Vector3.RIGHT, 1.0, 3)
	a.state = WildAnimal.State.IDLE
	a.speed = 0.0
	a._want_speed = 0.0
	var crest := [0.0, 0.0]          # how long each is: standing, then at its longest on the way down
	var front := [0.0, 0.0]
	var knees := [INF, INF]          # the least a foreleg is from shoulder to ankle, of its length
	var feet: Array[Vector3] = []
	var slid := 0.0
	for pose in 2:
		a._action = ["look", "graze"][pose]
		a._timer = 1000.0
		for f in 240:
			a._animate(1.0 / 60.0, Vector3(0, 0, -500), 500.0)
			a._pose()
			for i in 2:
				var b := AnimalGen.LEG0 + i * 3
				var reach := a._skel.get_bone_pose_position(b).distance_to(a._skel.get_bone_pose_position(b + 2))
				if pose == 1 or f == 239:
					knees[pose] = minf(knees[pose], reach / (float(a._sh.fore[0]) + float(a._sh.fore[1])))
				if pose == 0 and f == 239:
					feet.append(a._foot_m[i])
				elif pose == 1:
					slid = maxf(slid, a._foot_m[i].distance_to(feet[i]))
			if f % 12 != 11 or (pose == 0 and f < 239):
				continue
			# Each line through the places its joints hold (the skin there goes with them).
			for side in 2:
				var long := 0.0
				var last := Vector3.INF
				for j in AnimalGen.SPINE:
					var k := j + side * AnimalGen.SPINE
					var p := a._skel.get_bone_pose(AnimalGen.SPINE0 + k) * (a._sh.rail_at[k] as Vector3)
					long += p.distance_to(last) if last != Vector3.INF else 0.0
					last = p
				if side == 0:
					front[pose] = maxf(front[pose], long)
				else:
					crest[pose] = maxf(crest[pose], long)
	assert_true(crest[0] > 0.2 and front[0] > 0.2, "%.2f %.2f" % [crest[0], front[0]])
	assert_true(crest[1] > crest[0] * 1.5 and crest[1] < crest[0] * 2.3, "its crest %.2f times as long" % (crest[1] / crest[0]))
	assert_true(front[1] < front[0] * 1.03, "its front %.2f times as long" % (front[1] / front[0]))
	assert_true(knees[1] > knees[0] - 0.01, "a foreleg bent to %.3f of its length (standing %.3f)" % [knees[1], knees[0]])
	assert_true(slid < 0.002, "a forefoot slid %.3f m" % slid)
	a.free()
	ground.free()
