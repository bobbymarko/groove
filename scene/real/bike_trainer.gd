class_name BikeTrainer
extends Node3D
## A wheel-on trainer for a bike that stays put (the Character screen's
## campsite): a folding steel frame holds the back axle, the back tyre turns on
## a roller, and the front wheel rests still on a block. Fitted to whichever
## bike the rider has, in the rider's own frame.

const LIFT := 0.05            ## how far the bike is raised, so the back tyre clears the ground
const ROLLER_R := 0.03
const ROLLER_BACK := 0.6      ## radians behind straight down where the roller meets the tyre
const STEEL := Color(0.035, 0.037, 0.042)
const RUBBER := Color(0.012, 0.012, 0.013)
const ACCENT := Color(0.02, 0.3, 0.42)
const BRIGHT := Color(0.55, 0.56, 0.58)

var axle: Vector3             ## the back axle and tyre it was fitted to (from the ground)
var tyre_r := 0.0
var roller: Vector3           ## the roller's middle


## Put `rider` (in the tree, just built) on a trainer. A mod's bike or animal
## brings its own way of standing: null, and nothing changes.
static func fit(rider: Rider) -> BikeTrainer:
	if rider.mod_bike or rider._rear_wheel == null or rider._front_wheel == null:
		return null
	var t := BikeTrainer.new()
	t.name = "Trainer"
	t.position.y = -LIFT
	rider.position.y = LIFT
	rider.front_still = true
	t._build(_hub(rider, rider._rear_wheel), _radius(rider._rear_wheel), _hub(rider, rider._front_wheel), _radius(rider._front_wheel))
	rider.add_child(t)
	return t


## A wheel's hub in the rider's frame, from the ground up.
static func _hub(rider: Rider, wheel: Node3D) -> Vector3:
	var at := Transform3D()
	var n: Node3D = wheel
	while n != rider:
		at = n.transform * at
		n = n.get_parent() as Node3D
	return at.origin + Vector3.UP * LIFT


## The tyre's radius, knobs and all: the furthest any of the wheel is from its hub.
static func _radius(wheel: MeshInstance3D) -> float:
	var r := 0.0
	var parts: Array[Node] = [wheel]
	parts.append_array(wheel.find_children("*", "MeshInstance3D", true, false))
	for m: MeshInstance3D in parts:
		if m.mesh == null:
			continue
		var at := m.transform if m != wheel else Transform3D()
		var b := at * m.mesh.get_aabb()
		r = maxf(r, b.get_longest_axis_size() * 0.5)      # (a wheel's mesh may lie on its side)
	return r


func _build(rear: Vector3, rear_r: float, front: Vector3, front_r: float) -> void:
	axle = rear
	tyre_r = rear_r
	roller = rear + Vector3(0.0, -cos(ROLLER_BACK), -sin(ROLLER_BACK)) * (rear_r + ROLLER_R - 0.003)
	var m := PropMaker.new()
	var foot_f := rear.z + 0.17
	var foot_b := rear.z - 0.37
	for s: float in [-1.0, 1.0]:
		var top := Vector3(s * 0.175, rear.y, rear.z)
		m.color = STEEL
		m.rod(top, Vector3(s * 0.25, 0.022, foot_f), 0.015, 14)
		m.rod(top, Vector3(s * 0.31, 0.022, foot_b), 0.017, 14)
		m.rod(top.lerp(Vector3(s * 0.25, 0.022, foot_f), 0.62), top.lerp(Vector3(s * 0.31, 0.022, foot_b), 0.62), 0.008)
		m.box(top, Vector3(0.022, 0.034, 0.03), 0.009)
		m.color = BRIGHT                                 # the cup on the axle's end, and its screw
		m.rod(Vector3(s * 0.088, rear.y, rear.z), Vector3(s * 0.16, rear.y, rear.z), 0.014, 16)
		m.color = ACCENT
		m.rod(Vector3(s * 0.196, rear.y, rear.z), Vector3(s * 0.225, rear.y, rear.z), 0.026, 18)
		m.color = RUBBER
		for f: Vector3 in [Vector3(s * 0.25, 0.02, foot_f), Vector3(s * 0.31, 0.02, foot_b)]:
			m.box(f, Vector3(0.032, 0.02, 0.026), 0.008)
	m.color = STEEL
	m.rod(Vector3(-0.25, 0.024, foot_f), Vector3(0.25, 0.024, foot_f), 0.014, 14)
	m.rod(Vector3(-0.31, 0.024, foot_b), Vector3(0.31, 0.024, foot_b), 0.016, 14)
	# The roller's cradle, from the back bar.
	for s: float in [-1.0, 1.0]:
		m.rod(Vector3(s * 0.078, 0.026, foot_b), Vector3(s * 0.078, roller.y, roller.z), 0.011)
		m.box(Vector3(s * 0.078, roller.y, roller.z), Vector3(0.008, 0.026, 0.026), 0.006)
	# Turned pieces run along z: lay them across the bike.
	var across := Basis(Vector3.UP, PI * 0.5)
	m.xf = Transform3D(across, roller)
	m.color = BRIGHT
	m.turned(Vector3.ZERO, PackedVector2Array([Vector2(0.0, -0.07), Vector2(ROLLER_R, -0.07), Vector2(ROLLER_R, 0.07), Vector2(0.0, 0.07)]), 28)
	# The flywheel on the chain side, the brake with its fins on the other.
	var fly := minf(0.078, roller.y - 0.012)
	m.color = STEEL
	m.turned(Vector3.ZERO, PackedVector2Array([Vector2(0.0, -0.145), Vector2(fly * 0.3, -0.145), Vector2(fly * 0.36, -0.132), Vector2(fly * 0.74, -0.132),
			Vector2(fly * 0.8, -0.142), Vector2(fly * 0.95, -0.142), Vector2(fly, -0.136), Vector2(fly, -0.1), Vector2(fly * 0.94, -0.094), Vector2(0.0, -0.094)]), 40)
	m.color = ACCENT
	m.turned(Vector3.ZERO, PackedVector2Array([Vector2(fly * 0.76, -0.1335), Vector2(fly * 0.76, -0.1385), Vector2(fly * 0.7, -0.1385), Vector2(fly * 0.7, -0.1315)]), 40)
	m.color = STEEL
	for i in 6:
		var z := 0.096 + i * 0.013
		m.turned(Vector3.ZERO, PackedVector2Array([Vector2(0.0, z), Vector2(fly * 0.86, z), Vector2(fly * 0.86, z + 0.006), Vector2(0.0, z + 0.006)]), 32)
	m.turned(Vector3.ZERO, PackedVector2Array([Vector2(0.0, 0.09), Vector2(fly * 0.6, 0.09), Vector2(fly * 0.6, 0.18), Vector2(fly * 0.45, 0.19), Vector2(0.0, 0.19)]), 32)
	m.xf = Transform3D()
	# The block under the front tyre: a dish between two raised ends.
	var low := maxf(front.y - front_r, 0.012)
	m.color = RUBBER
	m.box(Vector3(0.0, low * 0.5, front.z), Vector3(0.085, low * 0.5, 0.2), 0.008)
	for s: float in [-1.0, 1.0]:
		var rise := 0.045
		m.box(Vector3(0.0, (low + rise) * 0.5, front.z + s * 0.178), Vector3(0.085, (low + rise) * 0.5, 0.026), 0.01)
		m.box(Vector3(s * 0.076, (low + 0.02) * 0.5, front.z), Vector3(0.009, (low + 0.02) * 0.5, 0.2), 0.006)
	var mi := MeshInstance3D.new()
	mi.mesh = m.mesh(PropMaker.material(0.42))
	add_child(mi)
