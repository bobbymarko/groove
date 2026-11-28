extends Node3D
## Dev stage for the wild animals (R44): a few of one species on flat ground in
## plain daylight, each held in a pose, for checking a fitted model.
##   tools/shot.sh res://tools/animal_stage.tscn build/stage.png species=deer [side=-1] [run]

var _animals: Array[WildAnimal] = []
var _poses: Array[String] = ["stand", "graze", "alert", "sniff"]
var _t: TerrainStreamer


func _ready() -> void:
	var species := "deer"
	var side := 1.0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("species="):
			species = a.trim_prefix("species=")
		if a.begins_with("only="):
			_poses = [a.trim_prefix("only=")]
		if a.begins_with("side="):
			side = float(a.trim_prefix("side="))
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.72, 0.8, 0.88)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.6, 0.65, 0.7)
	env.environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-0.8, 0.6 * side - (0.0 if side > 0 else PI), 0.0)
	sun.shadow_enabled = true
	add_child(sun)
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(40, 40)
	ground.mesh = pm
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.36, 0.42, 0.26)
	ground.material_override = gm
	add_child(ground)
	_t = Flat.new(Trail.new())
	var sh := AnimalGen.shape(species)
	var gap := float(sh.len) * 2.2
	print("[stage] neck_up %.2f graze_up %.2f -> %s" % [float(sh.neck_up), float(sh.get("graze_up", 0.0)), WildAnimal.neck_bend(float(sh.get("graze_up", 0.0)) - 1.0, float(sh.neck_up))])
	for i in _poses.size():
		var a := WildAnimal.new()
		add_child(a)
		a.setup(species, "", "summer", _t, Vector3((i - (_poses.size() - 1) * 0.5) * gap, 0.0, 0.0), PI * 0.5 * side, Vector3.RIGHT, 1.0, 3)
		_animals.append(a)
	var cam := Camera3D.new()
	cam.fov = 40.0
	add_child(cam)
	var span := gap * maxf(_poses.size(), 1.4)
	cam.look_at_from_position(Vector3(0.0, float(sh.hip) * 1.2, span * 1.15 * side), Vector3(0.0, float(sh.hip) * 0.8, 0.0))


func _process(delta: float) -> void:
	for i in _animals.size():
		var a := _animals[i]
		var pose: Array = WildAnimal.POSES[_poses[i]]
		var up := float(a._sh.get("graze_up", a._sh.neck_up)) if _poses[i] in ["graze", "sniff"] else float(a._sh.neck_up)
		a._neck = Vector2(minf(float(pose[0]) + up, 1.6), 0.0)
		a._head = a._head_for(_poses[i], a._neck.x)
		if _poses[i] == "run":
			a.gait = "bound"
			a.speed = 3.0
			a._tail = 1.1
			var x := a.position.x
			a._step_feet(delta)
			a.position.z += 0.0
			a.position.x = x
		a._pose()


## Level ground everywhere (the stage's plane).
class Flat extends TerrainStreamer:
	func surface(_x: float, _z: float, _t: Trail = trail) -> float:
		return 0.0
