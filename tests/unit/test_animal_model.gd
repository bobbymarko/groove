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
	for sp in ["fox", "deer"]:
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
