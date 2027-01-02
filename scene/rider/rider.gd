class_name Rider
extends Node3D
## A blocky rider on a bike, built from primitives. Wheels and cranks turn with
## cadence, legs follow the pedals with two-bone IK, the whole thing leans in
## turns. Forward is +Z in local space.

const WHEEL_R := 0.36
const SPOKES := 8                       # each spoke crosses the hub, so 16 visible
const SPOKE := Color("2c2c36")
const CRANK_R := 0.17
const BB := Vector3(0.0, 0.34, 0.0)          # bottom bracket
const HIP := Vector3(0.0, 1.06, -0.18)
const SHOULDER := Vector3(0.0, 1.42, 0.22)
const BAR := Vector3(0.0, 1.05, 0.50)
const THIGH := 0.46
const SHIN := 0.46

var crank_angle := 0.0
var lean := 0.0              # radians, positive tips toward +X (the rider's left); rotation.z is its negative
## The fat bike (built from primitives) in place of the city bike, as in Winter. Set before
## _ready. Mod loaders read it to pick where a mod's bike shows.
var fat_bike := false
const CITY_BIKE := "res://assets/bike/city_bike.glb"
## The city bike's own measurements (its wheels are a little smaller, its
## bottom bracket lower and a touch further forward than the fat bike's).
const CITY_BB := Vector3(0.0, 0.27, 0.0)
const CITY_WHEEL_R := 0.34
const CITY_BAR := Vector3(0.0, 0.964, 0.41)   ## its grips are lower and nearer (measured on the model)
const CITY_LIGHT := Vector3(0.0, 0.93, 0.47)  ## its stem, where the bar light sits
## The BMX: a copy of camp's made-up trail BMX (camp/art/blender/build_bike.py), as releases leave camp/ out. Faces +X.
const BMX := "res://assets/bike/bmx.glb"
## The game's own bikes, modelled by tools/build_bikes.py to real ones' measurements. Each has its model,
## where its chain runs (<id>_chain.json), its tyre's width on the ground (m) and how its bars are held:
## hoods: a drop bar, by its brakes; lean: the rider's torso further forward than on the others (rad).
const MADE := {"hardtail": {"tyre": 0.056}, "packer": {"tyre": 0.061, "bags": true}, "gravel": {"tyre": 0.042, "hoods": true, "lean": 0.1}}
const HOOD_WRIST := {"male": Vector3(0.030, 0.045, -0.066), "female": Vector3(0.028, 0.039, -0.058)}   # from a hood to the wrist: outward, up, forward
const MADE_DIR := "res://assets/bike/"
const SADDLE_TOP := 0.985     ## how high the city bike's saddle is, which riders are fitted to
const SADDLE_FROM := Vector3(0.0, 0.9, 0.05)  ## the saddle is what is above and behind this (measured on the model)
var _bb := BB                ## bottom bracket of the bike in use
var _bar_at := BAR           ## handlebar of the bike in use (where the hands go)
var _grip_x := 0.27          ## how far out from the middle the hands hold it
var _wheel_r := WHEEL_R      ## wheel radius of the bike in use (how fast the wheels turn)

var steer := 0.0              ## radians the handlebars are to be turned, positive toward +X as `lean` is
var _steer: Node3D           ## what turns with them: fork, bars and front wheel, about the head tube
var _steer_at := Vector3.ZERO   ## a point on that axis, where the node stands
var _steer_axis := Vector3.UP
var _steered := 0.0          ## where they are now
const STEER_MOST := 0.6
const FOLD_MOST := 1.05         ## how far the bike may lag behind the trail's direction (rad)
const SWING_ROUND := 1.6        ## and how fast it is swung back to that (rad for each metre ridden)
var _along_was := 0.0           ## how far along it was the last time (ride_along)
var _rear_at := Vector3.INF     ## where the back wheel stands (ride_along), on the flat
var _wheelbase := 1.15       ## m, near enough for every bike but those in MADE
var _back := 0.55            ## and how far its back axle is behind the middle of the bike (the bottom bracket)
var tyre_width := 0.045      ## m of it on the ground

var front_still := false      ## on a trainer (BikeTrainer) only the back wheel turns

var _front_wheel: MeshInstance3D
var _rear_wheel: MeshInstance3D
var _crank_l: MeshInstance3D
var _crank_r: MeshInstance3D
var _pedal_l: MeshInstance3D
var _pedal_r: MeshInstance3D
var _thigh_l: MeshInstance3D
var _thigh_r: MeshInstance3D
var _shin_l: MeshInstance3D
var _shin_r: MeshInstance3D
var _chain: Dictionary = {}  ## the chain of a bike in MADE: where it runs
var _steps: Array = []        ## of _chain_runs, this bike's
var _links: Array[MultiMeshInstance3D] = []
var _hoods := false          ## a drop bar: the hands hold its brake hoods, palms in
var _jockeys: Array[MeshInstance3D] = []
var _bmx_crank: Node3D       ## the BMX's (or a bike in MADE's) chainring and both arms, in one piece
var _body: Node3D
var _mixamo: RiderBody
var _stopped := 0.0          # 0 = feet on the pedals, 1 = one foot down on the ground
var _kick := 0.0             # 1 right after a zombie hits; the rig-Left leg lashes out and returns
const KICK_POS := Vector3(0.62, 0.55, 0.5)
var _swing := 0.0            # 1 right after a hit with a weapon; the rig-Right arm winds up and strikes
const SWING_HIGH := Vector3(-0.45, 1.65, 0.25)
const SWING_STRIKE := Vector3(-0.8, 0.95, 0.95)
var weapon_tier := 0
var _weapon: Node3D
var _headlight: SpotLight3D
const FOOT_DOWN := Vector3(0.36, 0.0, -0.02)   # rig-Left (+X) foot planted beside the bike
var _helmet: Node3D
var lean_amount := 0.75   # torso lean in radians (debug-tunable)
## What the rider looks like and which bike (CharacterLook); set before _ready.
## An empty look is the default rider.
var look: Dictionary = {}
var mod_bike: Node3D          ## a mod's bike or ride standing in for the game's (CharacterLook.mod_bikes)
## A rider nobody can see (first person) is not posed: its wheels and cranks still turn.
## Set this to pose it all the same, every frame (for whoever reads its bones while it is hidden).
var force_pose := false
## No person on the bike until the rider is first shown (a backdrop's rider never is). Set before _ready.
var bare := false
var _whole: Dictionary = {}   ## `look` made whole (CharacterLook.sanitize), worked out once
var _kit: Node                ## the BMX's parts while the bike is being built
var _rolls := 0               ## turns of the wheels since they were last trued (_roll_wheels)


func _ready() -> void:
	_body = Node3D.new()
	add_child(_body)
	var bike_id := str(_whole_look().bike) if CharacterLook.available() else CharacterLook.DEFAULT_BIKE
	if bike_id == "fat":
		fat_bike = true        # picked in the Character screen; the city bike follows the scene (fat in the snow)
	var drop := _saddle_drop()
	var make := CharacterLook.bike_to_build({"bike": bike_id})
	var bmx := make == "bmx" and _build_bmx(drop)
	var made := MADE.has(make) and _build_made(make, drop)
	var city := bmx or made or (not fat_bike and _build_city_bike(drop))
	# Bar light: a spot from the stem, forward and a little down. Off by day.
	_headlight = SpotLight3D.new()
	_headlight.position = CITY_LIGHT if city else Vector3(0.0, 1.03, 0.56)
	_headlight.rotation_degrees = Vector3(-9.0, 0.0, 0.0)   # -Z is forward for a light; aim slightly down
	_headlight.rotate_y(PI)                                  # the bike faces +Z
	_headlight.spot_range = 28.0
	_headlight.spot_angle = 22.0
	_headlight.spot_attenuation = 1.6
	_headlight.light_color = Color(1.0, 0.95, 0.85)
	_headlight.light_energy = 0.0
	_headlight.visible = false        # until set_headlight: only ours is ever lit, and a dark light still costs
	_headlight.shadow_enabled = false
	add_child(_headlight)
	if not city:
		_build_fat_bike(drop)
	# Cranks and pedals are the game's on either bike, so they turn with the legs.
	_crank_l = _box(_bb, Vector3(0.03, CRANK_R, 0.05), Palette.HELMET)
	_crank_r = _box(_bb, Vector3(0.03, CRANK_R, 0.05), Palette.HELMET)
	_pedal_l = _box(_bb, Vector3(0.12, 0.03, 0.1), Palette.HELMET)
	_pedal_r = _box(_bb, Vector3(0.12, 0.03, 0.1), Palette.HELMET)
	if bmx:
		_dress_bmx_cranks()
	if made:
		_headlight.position = Vector3(0.0, 1.02, 0.53)
		_dress_made_cranks(make)
	_free_kit()
	if RiderBody.available():
		if not bare:
			_build_mixamo_body()
		_build_mod_bike(bike_id)
		return
	# Block rider fallback: torso leans forward from hips to shoulders, arms bend
	# at the elbow, round head under a domed helmet, a red pack on the back.
	_segment(HIP + Vector3(0.0, 0.02, 0.0), SHOULDER, 0.3, Palette.RIDER_RED, _body)             # torso
	_box(Vector3(0.0, 1.02, -0.14), Vector3(0.32, 0.16, 0.24), Palette.RIDER_BLUE, _body)       # hips / shorts
	_box(Vector3(0.0, 1.3, -0.1), Vector3(0.26, 0.3, 0.14), Palette.BERRY, _body)                # backpack
	var head := _sphere(SHOULDER + Vector3(0.0, 0.17, 0.06), 0.11, Palette.RIDER_SKIN, _body)  # head
	var helmet := _sphere(SHOULDER + Vector3(0.0, 0.22, 0.05), 0.13, Palette.HELMET, _body)    # helmet dome
	helmet.scale = Vector3(1.0, 0.75, 1.1)
	head.scale = Vector3(0.95, 1.0, 0.95)
	for side in [-1.0, 1.0]:
		var sh := SHOULDER + Vector3(side * 0.19, -0.02, 0.0)
		var elbow := Vector3(side * 0.24, 1.22, 0.3)
		var hand := BAR + Vector3(side * 0.26, 0.0, -0.02)
		_segment(sh, elbow, 0.09, Palette.RIDER_RED, _body)        # upper arm
		_segment(elbow, hand, 0.08, Palette.RIDER_RED, _body)      # forearm
		_box(hand, Vector3(0.09, 0.08, 0.1), Palette.HELMET, _body) # glove
	_thigh_l = _segment(HIP, HIP, 0.13, Palette.RIDER_BLUE, _body)
	_thigh_r = _segment(HIP, HIP, 0.13, Palette.RIDER_BLUE, _body)
	_shin_l = _segment(HIP, HIP, 0.1, Palette.RIDER_BLUE, _body)
	_shin_r = _segment(HIP, HIP, 0.1, Palette.RIDER_BLUE, _body)
	_update_legs()


func _notification(what: int) -> void:
	# A bare rider gets its person the first time anyone could see it.
	if what == NOTIFICATION_VISIBILITY_CHANGED and bare and _body != null and _mixamo == null and is_visible_in_tree() and RiderBody.available():
		bare = false
		_build_mixamo_body()


## `look` with nothing missing or unknown in it.
func _whole_look() -> Dictionary:
	if _whole.is_empty():
		_whole = CharacterLook.sanitize(look)
	return _whole


static var _paints: Dictionary = {}    # [colour, the snow's, linear] -> the paint in it: one for all riders

## Bike paint in a colour (MeshLib.cel_material). Shared, so nobody changes one: OtherRiders swaps it for another.
static func _paint(col: Color, linear := false) -> ShaderMaterial:
	var key := [col, Palette.PINE_SNOW, linear]
	if not _paints.has(key):
		var m := MeshLib.cel_material(false, col)
		if linear:
			m.set_meta("linear", true)
		_paints[key] = m
	return _paints[key]


## The BMX's parts, taken out once for all of a bike's building.
func _bmx_kit() -> Node:
	if _kit == null:
		_kit = (load(BMX) as PackedScene).instantiate()
	return _kit


func _free_kit() -> void:
	if _kit != null:
		_kit.free()
		_kit = null


## The fat bike: round tubes on two fat tyres, with a bar and saddle to the same
## measure as the other bikes', so the same riders fit it.
func _build_fat_bike(drop: float) -> void:
	var rear := Vector3(0.0, WHEEL_R, -0.55)
	var front := Vector3(0.0, WHEEL_R, 0.62)
	_rear_wheel = _wheel(rear)
	_front_wheel = _wheel(front)
	var seat := Vector3(0.0, SADDLE_TOP - drop - 0.06, -0.12)
	var kit: Node = _bmx_kit() if ResourceLoader.exists(BMX) else null
	if kit:
		# The BMX's saddle, where riders sit on that.
		var bb := _turned((kit.find_child("frame__bb", true, false) as Node3D).position)
		var tube := (_turned((kit.find_child("frame__seat", true, false) as Node3D).position) - bb).normalized()
		seat = bb + tube * ((seat.y - bb.y) / tube.y)
		_bmx_part(kit, "saddle", self).position = seat + Vector3(0.0, 0.0, 0.03)
		_free_kit()
	else:
		_box(seat, Vector3(0.14, 0.05, 0.26), Palette.HELMET)
	var head := Vector3(0.0, 0.9, 0.46)            # top of the head tube
	var neck := Vector3(0.0, 0.78, 0.5)            # and its foot, over the front tyre
	_make_steer(neck, head, self)
	_steers(_front_wheel)
	var collar := BB.lerp(seat, 0.72)              # where the seat post goes in
	_tube(BB, collar, 0.022, Palette.BIKE)                       # seat tube
	_tube(collar, seat + Vector3(0.0, 0.02, 0.0), 0.014, Palette.HELMET)   # seat post
	_tube(collar, head, 0.024, Palette.BIKE)                     # top tube
	_tube(BB, neck, 0.028, Palette.BIKE)                         # down tube
	_tube(neck, head + (head - neck) * 0.15, 0.028, Palette.BIKE)          # head tube
	_tube(BB + Vector3(-0.05, 0.0, 0.0), BB + Vector3(0.05, 0.0, 0.0), 0.03, Palette.HELMET)
	for side: float in [-1.0, 1.0]:
		var out := Vector3(side * 0.085, 0.0, 0.0)  # clear of the tyre
		_tube(BB + Vector3(side * 0.04, 0.0, 0.0), BB.lerp(rear, 0.35) + out, 0.013, Palette.BIKE)   # chainstay
		_tube(BB.lerp(rear, 0.35) + out, rear + out, 0.013, Palette.BIKE)
		_tube(collar, collar.lerp(rear, 0.25) + out, 0.012, Palette.BIKE)                             # seatstay
		_tube(collar.lerp(rear, 0.25) + out, rear + out, 0.012, Palette.BIKE)
		_steers(_tube(neck, neck + out, 0.02, Palette.BIKE))                                                   # fork
		_steers(_tube(neck + out, front + out, 0.017, Palette.BIKE))
		_steers(_tube(BAR + Vector3(side * 0.2, 0.0, 0.0), BAR + Vector3(side * 0.335, 0.0, 0.0), 0.0155, SPOKE))    # grip
	_tube(rear - Vector3(0.1, 0.0, 0.0), rear + Vector3(0.1, 0.0, 0.0), 0.012, Palette.HELMET)
	_steers(_tube(front - Vector3(0.1, 0.0, 0.0), front + Vector3(0.1, 0.0, 0.0), 0.012, Palette.HELMET))
	_steers(_tube(head + (head - neck) * 0.15, BAR, 0.017, Palette.HELMET))                                     # stem
	_steers(_tube(BAR - Vector3(0.21, 0.0, 0.0), BAR + Vector3(0.21, 0.0, 0.0), 0.012, Palette.HELMET))          # handlebar


## A round tube from a to b.
func _tube(a: Vector3, b: Vector3, radius: float, col: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = radius
	cyl.bottom_radius = radius
	cyl.height = a.distance_to(b)
	cyl.radial_segments = 12
	cyl.rings = 1
	mi.mesh = cyl
	mi.material_override = _paint(col)
	mi.position = (a + b) * 0.5
	mi.basis = Basis(Quaternion(Vector3.UP, (b - a).normalized()))
	add_child(mi)
	return mi


## The city bike: "Bicycle m." by Milionna (CC BY 4.0), slimmed by
## tools/slim_bike.py into a frame and two wheels whose origins are their hubs.
## Drawn with the cel shader and its own colour textures, like the imported props.
## False if the model is missing (the fat bike is built instead).
func _build_city_bike(drop: float) -> bool:
	if not ResourceLoader.exists(CITY_BIKE):
		return false
	var scene := load(CITY_BIKE) as PackedScene
	if scene == null:
		return false
	var root := scene.instantiate() as Node3D
	var front := root.find_child("WheelFront", true, false) as MeshInstance3D
	var rear := root.find_child("WheelRear", true, false) as MeshInstance3D
	if front == null or rear == null:
		root.free()
		return false
	root.name = "CityBike"
	var frame := root.find_child("Frame", true, false) as MeshInstance3D
	var bars := MeshInstance3D.new()
	bars.name = "Bars"
	if frame:
		if _city_split.is_empty():
			_city_split = _split(frame.mesh, func(m: Material, v: Vector3) -> bool:
				return v.z > 0.365 and not m.resource_name.ends_with("lambert7SG1"))    # (that one is the frame's own paint, head tube and all)
		frame.mesh = _city_split[0]
		bars.mesh = _city_split[1]
		if drop > 0.0:
			frame.mesh = _lower_saddle(frame.mesh, drop)
	add_child(root)
	_make_steer(Vector3(0.0, 0.74, 0.48), Vector3(0.0, 0.92, 0.42), root)
	_steers(bars)
	_steers(front)
	for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		for i in mi.mesh.get_surface_count():
			mi.set_surface_override_material(i, _city_paint(mi.mesh.surface_get_material(i)))
	_front_wheel = front
	_rear_wheel = rear
	# Slimming the model left only the knobs of its tyres, with gaps between them:
	# a solid tyre under the knobs, so nobody sees through the wheel.
	for wheel: MeshInstance3D in [front, rear]:
		var rubber := TorusMesh.new()
		rubber.outer_radius = 0.3335
		rubber.inner_radius = 0.272
		rubber.rings = 48
		rubber.ring_segments = 12
		var tyre := MeshInstance3D.new()
		tyre.name = "Tyre"
		tyre.mesh = rubber
		tyre.material_override = _paint(Color(0.02, 0.02, 0.022))
		tyre.rotation.z = PI * 0.5
		wheel.add_child(tyre)
	_bb = CITY_BB
	_bar_at = CITY_BAR
	_wheel_r = CITY_WHEEL_R
	return true


## The node that turns with the handlebars, about the head tube from `foot` up to `top`.
func _make_steer(foot: Vector3, top: Vector3, parent: Node3D) -> void:
	_steer_at = foot
	_steer_axis = (top - foot).normalized()
	_steer = Node3D.new()
	_steer.name = "Steer"
	_steer.position = foot
	parent.add_child(_steer)


## `part`, placed as if on the bike, turns with the handlebars from now on.
func _steers(part: Node3D) -> void:
	if part.get_parent():
		part.get_parent().remove_child(part)
	part.position -= _steer_at
	_steer.add_child(part)


## Where a point of the bars is with them turned.
func _with_bars(p: Vector3) -> Vector3:
	return _steer.transform * (p - _steer_at) if _steer else p


static var _city_split: Array = []    # [the city bike's frame, its fork and bars]: one for all riders
static var _bmx_split: Array = []

## A mesh in two: the triangles with any corner outside `pick` (material, vertex -> bool), and the rest.
static func _split(mesh: Mesh, pick: Callable) -> Array:
	var out := [ArrayMesh.new(), ArrayMesh.new()]
	for s in mesh.get_surface_count():
		var arr := mesh.surface_get_arrays(s)
		var m := mesh.surface_get_material(s)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var ix: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		var in_it := PackedByteArray()
		in_it.resize(v.size())
		for i in v.size():
			in_it[i] = int(pick.call(m, v[i]))
		var parts := [PackedInt32Array(), PackedInt32Array()]
		for t in range(0, ix.size(), 3):
			var to: int = in_it[ix[t]] & in_it[ix[t + 1]] & in_it[ix[t + 2]]
			for e in 3:
				parts[to].append(ix[t + e])
		for k in 2:
			if parts[k].is_empty():
				continue
			arr[Mesh.ARRAY_INDEX] = parts[k]
			out[k].add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
			out[k].surface_set_material(out[k].get_surface_count() - 1, m)
	return out


## The BMX, painted in the rider's colour. False if its file is missing.
func _build_bmx(drop: float) -> bool:
	if not ResourceLoader.exists(BMX):
		return false
	var kit := _bmx_kit()
	var at := {}
	for socket in ["axle_front", "axle_rear", "bb", "grip_l", "seat"]:
		var n := kit.find_child("frame__" + socket, true, false) as Node3D
		if n == null:
			_free_kit()
			return false
		at[socket] = _turned(n.position)
	var root := Node3D.new()
	root.name = "Bmx"
	add_child(root)
	var frame := _bmx_part(kit, "frame", root)
	var paints: Array = []
	for i in frame.mesh.get_surface_count():
		paints.append(frame.get_surface_override_material(i))
	frame.mesh = _slim_grips(frame.mesh, (kit.find_child("frame__grip_l", true, false) as Node3D).position)
	# The bars, stem and number plate turn with the fork (the kit faces +X).
	if _bmx_split.is_empty():
		_bmx_split = _split(frame.mesh, func(m: Material, v: Vector3) -> bool:
			return v.x > 0.4 and m.resource_name in ["chrome", "accent", "grip"])
	var bars := MeshInstance3D.new()
	bars.name = "Bars"
	bars.rotation = frame.rotation
	var paint_of := {}
	for i in paints.size():
		paint_of[frame.mesh.surface_get_material(i)] = paints[i]
	frame.mesh = _bmx_split[0]
	bars.mesh = _bmx_split[1]
	for mi: MeshInstance3D in [frame, bars]:
		for i in mi.mesh.get_surface_count():
			mi.set_surface_override_material(i, paint_of[mi.mesh.surface_get_material(i)])
	_make_steer(Vector3(0.0, 0.56, 0.47), Vector3(0.0, 0.86, 0.41), root)
	_steers(bars)
	_steers(_bmx_part(kit, "fork", root))
	_front_wheel = _bmx_wheel(kit, at.axle_front)
	_steers(_front_wheel)
	_rear_wheel = _bmx_wheel(kit, at.axle_rear)
	# The saddle on its post, up the line of the seat tube to where riders sit.
	var tube: Vector3 = (at.seat - at.bb).normalized()
	var top := SADDLE_TOP - drop - 0.06
	var seat: Vector3 = at.bb + tube * ((top - at.bb.y) / tube.y)
	var post := _bmx_part(kit, "seatpost", root)
	post.position = seat + Vector3(0.0, 0.02, 0.0)
	post.basis = Basis(Quaternion(Vector3.UP, tube)) * post.basis
	_bmx_part(kit, "saddle", root).position = seat + Vector3(0.0, 0.0, 0.03)
	_bb = at.bb
	_bar_at = Vector3(0.0, at.grip_l.y, at.grip_l.z)
	_grip_x = absf(at.grip_l.x) - 0.02   # the whole hand on the grip, none past its end
	_wheel_r = at.axle_rear.y
	return true           # (the kit is kept for the cranks: _ready frees it)


## The materials of the bikes in MADE: [metallic, roughness, colour (none: as the model has it)].
const MADE_MATS := {"paint": [0.0, 0.28], "black": [0.0, 0.42], "satin": [0.55, 0.4], "rubber": [0.0, 0.9], "steel": [0.95, 0.3],
		"chain": [0.9, 0.38], "stanchion": [0.9, 0.13], "bottle": [0.0, 0.42], "bag": [0.0, 0.95], "tape": [0.0, 0.8]}
static var _made_paints: Dictionary = {}

## One of those materials, shared by every rider in that colour. What
## the realistic look draws (OtherRiders.light_bike) goes along with the cel one.
func _made_paint(src: BaseMaterial3D) -> ShaderMaterial:
	var col := src.albedo_color
	if src.resource_name == "paint":
		col = Color.from_string(str(_whole_look().bike_color), Color(CharacterLook.DEFAULT_PAINT))
	elif src.resource_name == "bag":
		col = Color.from_string(str(_whole_look().bags), Color(CharacterLook.DEFAULT_BAGS))
	var key := [src.resource_name, col, Palette.PINE_SNOW]
	if not _made_paints.has(key):
		var cel := MeshLib.cel_material(false, col.srgb_to_linear())
		var how: Array = MADE_MATS.get(src.resource_name, [0.0, 0.5])
		var m := StandardMaterial3D.new()
		m.albedo_color = col
		m.metallic = how[0]
		m.roughness = how[1]
		if src.resource_name == "paint":
			m.clearcoat_enabled = true
			m.clearcoat = 0.6
			m.clearcoat_roughness = 0.12
		cel.set_meta("lit", m)
		_made_paints[key] = cel
	return _made_paints[key]


## A part of such a bike, where the model has it.
func _made_part(kit: Node, part: String, parent: Node3D) -> MeshInstance3D:
	var src := kit.find_child(part, true, false) as MeshInstance3D
	var mi := MeshInstance3D.new()
	mi.name = part
	mi.mesh = src.mesh
	mi.position = src.position
	for i in src.mesh.get_surface_count():
		mi.set_surface_override_material(i, _made_paint(src.mesh.surface_get_material(i) as BaseMaterial3D))
	parent.add_child(mi)
	return mi


## One of the bikes in MADE. False if its file is missing.
func _build_made(id: String, drop: float) -> bool:
	var file := MADE_DIR + id + ".glb"
	if not ResourceLoader.exists(file):
		return false
	_kit = (load(file) as PackedScene).instantiate()
	var root := Node3D.new()
	root.name = "Made"
	add_child(root)
	_made_part(_kit, "Frame", root)
	var bars := _made_part(_kit, "Steer", root)
	_make_steer(bars.position, (_kit.find_child("at_head_top", true, false) as Node3D).position, root)
	_steers(bars)
	_front_wheel = _made_part(_kit, "WheelFront", root)
	_rear_wheel = _made_part(_kit, "WheelRear", root)
	_wheelbase = _front_wheel.position.z - _rear_wheel.position.z
	_back = -_rear_wheel.position.z
	_wheel_r = _rear_wheel.position.y
	_steers(_front_wheel)
	_bb = (_kit.find_child("Crank", true, false) as Node3D).position
	# The saddle on its post, up the line of the seat tube to where riders sit.
	var tube := ((_kit.find_child("at_seat", true, false) as Node3D).position - _bb).normalized()
	var top := SADDLE_TOP - drop
	var saddle := _made_part(_kit, "Saddle", root)
	saddle.position = _bb + tube * ((top - _bb.y) / tube.y) + Vector3(0.0, 0.0, 0.02)
	if MADE[id].get("bags", false):        # its bags, each on what carries it; a bottle where they are left off
		if str(_whole_look().bags) == "":
			_made_part(_kit, "Bottles", root)
		else:
			_made_part(_kit, "FrameBags", root)
			_made_part(_kit, "SteerBags", bars).position = Vector3.ZERO
			_made_part(_kit, "SaddleBags", saddle).position = Vector3.ZERO
	var post := _made_part(_kit, "Post", root)
	post.position = _bb + tube * ((top - 0.05 - _bb.y) / tube.y)
	post.basis = Basis(Quaternion(Vector3.UP, tube))
	var grip := (_kit.find_child("at_grip_l", true, false) as Node3D).position
	_bar_at = Vector3(0.0, grip.y, grip.z)
	_grip_x = grip.x
	tyre_width = MADE[id].tyre
	_hoods = MADE[id].get("hoods", false)
	lean_amount += float(MADE[id].get("lean", 0.0))
	return true           # (the kit is kept for the cranks: _ready frees it)


func _dress_made_cranks(id: String) -> void:
	_crank_l.mesh = null
	_crank_r.mesh = null
	_bmx_crank = Node3D.new()
	add_child(_bmx_crank)
	_bmx_crank.position = _bb
	_made_part(_kit, "Crank", _bmx_crank).position = Vector3.ZERO
	for pedal: MeshInstance3D in [_pedal_l, _pedal_r]:
		pedal.mesh = null
		_made_part(_kit, "Pedal", pedal)
	_dress_chain(id, get_node("Made"))


static var _chain_runs: Dictionary = {}    ## bike -> [link kind] the chain's links, at each step of moving on two links

## Its chain and the two little wheels of its rear mech. Every link's place at
## every step is worked out once, for all riders; turning the cranks only picks the step.
func _dress_chain(id: String, root: Node3D) -> void:
	var file := MADE_DIR + id + "_chain.json"
	if not ResourceLoader.exists(file):
		return
	_chain = (load(file) as JSON).data
	var fresh := not _chain_runs.has(id)
	if fresh:
		_chain_runs[id] = []
	_steps = _chain_runs[id]
	for kind in 2:
		var src := _kit.find_child(["LinkOuter", "LinkInner"][kind], true, false) as MeshInstance3D
		if fresh:
			var steps: Array[MultiMesh] = []
			for step in int(_chain.sub) * 2:
				var mm := MultiMesh.new()
				mm.transform_format = MultiMesh.TRANSFORM_3D
				mm.mesh = src.mesh
				var at := chain_links(_chain, kind, step)
				mm.instance_count = at.size()
				for n in at.size():
					mm.set_instance_transform(n, at[n])
				steps.append(mm)
			_steps.append(steps)
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "Chain%d" % kind
		mmi.multimesh = _steps[kind][0]
		mmi.material_override = _made_paint(src.mesh.surface_get_material(0) as BaseMaterial3D)
		root.add_child(mmi)
		_links.append(mmi)
	for at: Array in _chain.jockeys:
		var wheel := _made_part(_kit, "Jockey", root)
		wheel.position = Vector3(at[0], at[1], at[2])
		_jockeys.append(wheel)


## Where the chain's links of a kind (0 outer, 1 inner: every other one) lie at a step.
static func chain_links(chain: Dictionary, kind: int, step: int) -> Array[Transform3D]:
	var run: Array = chain.run
	var sub := int(chain.sub)
	@warning_ignore("integer_division")
	var all := run.size() / 3
	var out: Array[Transform3D] = []
	@warning_ignore("integer_division")
	for n in int(chain.links) / 2:
		var o := posmod((n * 2 + kind) * sub + step, all) * 3
		var p := posmod((n * 2 + kind + 1) * sub + step, all) * 3
		var a := Vector3(run[o], run[o + 1], run[o + 2])
		var b := Vector3(run[p], run[p + 1], run[p + 2])
		var along := (b - a).normalized()
		out.append(Transform3D(Basis(Vector3.RIGHT, along.cross(Vector3.RIGHT), along).orthonormalized(), (a + b) * 0.5))
	return out


func _move_chain() -> void:
	var on := crank_angle / TAU * float(_chain.teeth)      # links drawn over the chainring
	for kind in _links.size():
		var steps: Array = _steps[kind]
		var step: MultiMesh = steps[posmod(floori(on * float(_chain.sub)), steps.size())]
		if _links[kind].multimesh != step:
			_links[kind].multimesh = step
	var turn := on / float(_chain.jockey_teeth) * TAU
	_jockeys[0].rotation.x = -turn       # the chain passes the upper one on its other side
	_jockeys[1].rotation.x = turn


static var _slim: ArrayMesh   # the BMX's frame with grips a hand fits round

## The kit's grips are 5.4 cm thick, made for the camp's chunky riders. These riders'
## fingers close round about 3 cm, so the ends of the bar are drawn in to that.
static func _slim_grips(mesh: Mesh, grip: Vector3) -> ArrayMesh:
	if _slim:
		return _slim
	_slim = ArrayMesh.new()
	for i in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(i)
		var pts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		for k in pts.size():
			var off := Vector2(pts[k].x - grip.x, pts[k].y - grip.y)
			if absf(pts[k].z) > absf(grip.z) - 0.07 and off.length() < 0.04:
				pts[k].x = grip.x + off.x * 0.57
				pts[k].y = grip.y + off.y * 0.57
				if mesh.surface_get_material(i).resource_name != "grip":
					pts[k].z = signf(pts[k].z) * (absf(grip.z) - 0.055)   # the bar stops just inside the grip
		arrays[Mesh.ARRAY_VERTEX] = pts
		_slim.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		_slim.surface_set_material(i, mesh.surface_get_material(i))
	return _slim


## The kit's +X forward to the game's +Z.
static func _turned(v: Vector3) -> Vector3:
	return Vector3(-v.z, v.y, v.x)


## One of the BMX's parts under `parent`, facing the game's way, in its colours.
func _bmx_part(kit: Node, part: String, parent: Node3D) -> MeshInstance3D:
	var src := kit.find_child(part, true, false) as MeshInstance3D
	var mi := MeshInstance3D.new()
	mi.name = part.capitalize()
	mi.mesh = src.mesh
	mi.rotation.y = -PI * 0.5
	var paint := Color.from_string(str(_whole_look().bike_color), Color(CharacterLook.DEFAULT_PAINT))
	for i in src.mesh.get_surface_count():
		var m := src.mesh.surface_get_material(i) as BaseMaterial3D
		var col := m.albedo_color
		if m.resource_name in ["frame", "accent"]:
			col = paint
		mi.set_surface_override_material(i, _paint(col.srgb_to_linear(), true))
	parent.add_child(mi)
	return mi


## A wheel that turns about X, as the game turns them, with the kit's wheel inside.
func _bmx_wheel(kit: Node, axle: Vector3) -> MeshInstance3D:
	var hub := MeshInstance3D.new()
	hub.position = axle
	add_child(hub)
	_bmx_part(kit, "wheel", hub)
	return hub


## The BMX's own crank and pedals on the game's, which stay as what turns (now unseen).
func _dress_bmx_cranks() -> void:
	var kit := _bmx_kit()
	_crank_l.mesh = null
	_crank_r.mesh = null
	_bmx_crank = Node3D.new()
	_bmx_crank.position = _bb
	add_child(_bmx_crank)
	_bmx_part(kit, "crank", _bmx_crank)
	for pedal: MeshInstance3D in [_pedal_l, _pedal_r]:
		pedal.mesh = null
		_bmx_part(kit, "pedal", pedal)


## How far this rider's saddle is slid down its post: riders sit at the same height
## whatever they wear, so a rounder seat or thicker trousers need a lower saddle.
func _saddle_drop() -> float:
	if not CharacterLook.available():
		return 0.0
	if not CharacterLook.person_to_build(look).is_empty():
		return 0.05                # a mod's person: as for most of the game's
	var l := _whole_look()
	var bottom := CharacterLook.part(str(l.parts.bottom.id))
	return float(((bottom.get("bodies", {}) as Dictionary).get(l.body, {}) as Dictionary).get("saddle_down_m", 0.0))


static var _lowered: Dictionary = {}   # cm -> the frame with its saddle that much lower

## The city bike's frame with the saddle and the top of its post `drop` metres lower.
static func _lower_saddle(mesh: Mesh, drop: float) -> Mesh:
	var key := roundi(drop * 100.0)
	if not _lowered.has(key):
		var res := ArrayMesh.new()
		for s in mesh.get_surface_count():
			var arr := mesh.surface_get_arrays(s)
			var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			for i in v.size():
				if v[i].y > SADDLE_FROM.y and v[i].z < SADDLE_FROM.z:
					v[i].y -= drop
			arr[Mesh.ARRAY_VERTEX] = v
			res.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
			res.surface_set_material(s, mesh.surface_get_material(s))
		_lowered[key] = res
	return _lowered[key]


static var _city_paints: Dictionary = {}    # [the model's material, the snow's colour] -> its paint, one for all riders

## _city_material for the game's own bike, whose materials are the same ones for every rider.
static func _city_paint(src: Material) -> ShaderMaterial:
	var key := [src, Palette.PINE_SNOW]
	if not _city_paints.has(key):
		_city_paints[key] = _city_material(src)
	return _city_paints[key]


static func _city_material(src: Material) -> ShaderMaterial:
	var col: Color = (src as BaseMaterial3D).albedo_color if src is BaseMaterial3D else Color.WHITE
	var m := MeshLib.cel_material(false, col)
	m.set_shader_parameter("prop", true)
	var tex: Texture2D = (src as BaseMaterial3D).albedo_texture if src is BaseMaterial3D else null
	if tex:
		m.set_shader_parameter("use_texture", true)
		m.set_shader_parameter("albedo_tex", tex)
	return m


## A mod's bike picked in the Character screen: the mod builds it under the
## rider and hides the game's. Nothing happens when the mod is not installed
## here (another rider's look in multiplayer): the default bike stays.
func _build_mod_bike(bike_id: String) -> void:
	var entry: Dictionary = CharacterLook.mod_bikes.get(bike_id, {})
	var build: Callable = entry.get("build", Callable())
	if build.is_valid():
		mod_bike = build.call(self) as Node3D


## Rigged character on the bike, posed by IK each frame (see RiderBody).
func _build_mixamo_body() -> void:
	_mixamo = RiderBody.new()
	_mixamo.name = "RiderBody"
	_mixamo.look = look
	_mixamo.hoods = _hoods
	if _hoods:
		_mixamo.finger_curl = RiderBody.HOOD_CURL
		_mixamo.reach_more = true
	_body.add_child(_mixamo)
	# Helmet intentionally omitted until a proper model exists (Bob, 2026-09-03).
	_helmet = null


func _pose_mixamo() -> void:
	if _mixamo == null or not _mixamo.is_ready():
		return
	if force_pose:
		_mixamo.forget_pose()       # every frame, seen or not, whatever else moved the bones
	elif not is_visible_in_tree():
		return                      # nobody sees it (first person): the bones stay as they were
	# Rig "Left" is +X, so it takes the +X pedal and grip. When stopped that
	# foot comes off the pedal and rests on the ground.
	var pedal_px := _bb + _pedal_offset(crank_angle + PI, 0.16)
	var pedal_nx := _bb + _pedal_offset(crank_angle, -0.16)
	if _stopped > 0.0:
		pedal_px = pedal_px.lerp(FOOT_DOWN, smoothstep(0.0, 1.0, _stopped))
	if _kick > 0.0:
		pedal_px = pedal_px.lerp(KICK_POS, sin(PI * _kick))   # out and back
	# Palms rest on top of and slightly behind the bar so the fingers curl over the front.
	# On a drop bar's hoods: the wrist behind and just over them, the palm along their outside.
	var grip_off: Vector3 = Vector3(0.0, 0.045, -0.035) if not _hoods else HOOD_WRIST[look.body]
	var grip_nx := _with_bars(_bar_at + Vector3(-_grip_x - grip_off.x, grip_off.y, grip_off.z))
	if _swing > 0.0:
		# First half winds up high, second half sweeps down and forward, then back to the bar.
		var wind := sin(PI * clampf((_swing - 0.5) * 2.0, 0.0, 1.0))
		var strike := sin(PI * clampf(_swing * 2.0, 0.0, 1.0)) * (1.0 if _swing < 0.5 else 0.0)
		grip_nx = grip_nx.lerp(SWING_HIGH, wind).lerp(SWING_STRIKE, strike)
	_mixamo.pose(Vector3(0.0, 1.0, -0.14), lean_amount, pedal_px, pedal_nx, _with_bars(_bar_at + Vector3(_grip_x, 0.0, 0.0) + grip_off), grip_nx)
	if _helmet:
		var head_idx: int = _mixamo._bones.get("Head", -1)
		if head_idx >= 0:
			var head := _mixamo.skeleton.global_transform * _mixamo.skeleton.get_bone_global_pose(head_idx)
			_helmet.global_transform = Transform3D(head.basis, head.origin + head.basis.y * 0.06)


## Stand the bike on the trail, `along` metres in and `lane` to the left. As on a
## real bike the front wheel follows the trail and draws the back wheel after it,
## which only ever rolls the way it points: it never slides sideways in a turn.
func ride_along(trail: Trail, ground: TerrainStreamer, along: float, lane: float, speed: float) -> void:
	var heading := trail.heading_at(along)
	var flat := Vector3(heading.x, 0.0, heading.z).normalized()
	var here := trail.position_at(along)
	var front := trail.position_at(along + _wheelbase - _back)
	if Vector2(front.x - here.x, front.z - here.z).length() > 1.5:    # past the end of a loop, which jumps to its start
		front = here + flat * (_wheelbase - _back)
	front += Vector3(flat.z, 0.0, -flat.x) * lane
	front.y = 0.0
	var axis := front - _rear_at
	if absf(axis.length() - _wheelbase) > 1.0:    # just set down here, or moved
		axis = flat
	var rolled := clampf(absf(along - _along_was), 0.0, 1.0)
	_along_was = along
	axis = axis.normalized()
	# A bend tighter than the bike can roll (a path that doubles back on the spot): rather than
	# fold up, the back is swung round after the front over the next metre or two.
	var fold := flat.signed_angle_to(axis, Vector3.UP)
	if absf(fold) > FOLD_MOST:
		axis = axis.rotated(Vector3.UP, -signf(fold) * minf(absf(fold) - FOLD_MOST, rolled * SWING_ROUND))
	_rear_at = front - axis * _wheelbase
	var pos := _rear_at + axis * _back
	pos.y = ground.surface(pos.x, pos.z)
	position = pos
	rotation.y = atan2(axis.x, axis.z)
	rotation.x = -asin(clampf(heading.y, -0.5, 0.5))
	# The bars point the front wheel along the trail where it is.
	steer = atan2(flat.dot(Vector3(axis.z, 0.0, -axis.x)), flat.dot(axis))
	# Lean into curves: proportional to curvature and speed squared.
	lean = clampf(atan(trail.curvature_at(along) * speed * speed / 9.81) * 0.8, -0.35, 0.35)


## Advance the animation: cadence in rpm, forward speed in m/s.
func animate(cadence_rpm: float, speed_mps: float, delta: float) -> void:
	crank_angle = fmod(crank_angle + cadence_rpm / 60.0 * TAU * delta, TAU)
	_kick = move_toward(_kick, 0.0, delta * 2.4)
	if _mixamo:
		_mixamo.sway_phase = crank_angle
		# Sway fades out as the pedalling stops rather than freezing mid-rock.
		_mixamo.sway_amount = move_toward(_mixamo.sway_amount, 1.0 if cadence_rpm > 5.0 else 0.0, delta * 2.0)
	_swing = move_toward(_swing, 0.0, delta * 2.0)
	var standing := cadence_rpm < 5.0 and speed_mps < 0.3
	_stopped = move_toward(_stopped, 1.0 if standing else 0.0, delta * 2.5)
	_roll_wheels(speed_mps * delta)
	if _steer and absf(steer - _steered) > 0.0005:
		_steered = lerpf(_steered, clampf(steer, -STEER_MOST, STEER_MOST), clampf(delta * 8.0, 0.0, 1.0))
		_steer.basis = Basis(_steer_axis, _steered)
	if _mixamo or _thigh_l == null:      # (no block legs: a rigged rider, or a bare one with nobody on it yet)
		_update_cranks()
		_pose_mixamo()
	else:
		_update_legs()
	# Rider and bike lean together so hands stay on the grips through turns.
	rotation.z = lerpf(rotation.z, -lean, clampf(delta * 3.0, 0.0, 1.0))


## Turn the wheels for `metres` ridden: forward is +Z, so the tops go that way.
func _roll_wheels(metres: float) -> void:
	if not front_still:
		_front_wheel.rotate_x(metres / _wheel_r)
	_rear_wheel.rotate_x(metres / _wheel_r)
	# Thousands of small turns one on another leave a wheel a little out of true: square it up now and then.
	_rolls += 1
	if _rolls >= 600:
		_rolls = 0
		for wheel: Node3D in [_front_wheel, _rear_wheel]:
			wheel.basis = wheel.basis.orthonormalized() * Basis.from_scale(wheel.basis.get_scale().abs())


## Pedal position relative to the bottom bracket: angle 0 is top dead centre and
## the pedal moves forward (+Z) then down as the angle grows, i.e. forward pedalling.
static func _pedal_offset(a: float, side_x: float) -> Vector3:
	return Vector3(side_x, cos(a) * CRANK_R, sin(a) * CRANK_R)


func _update_cranks() -> void:
	if _bmx_crank:
		_bmx_crank.rotation.x = crank_angle + PI     # at rest its -X arm points down
	if not _links.is_empty():
		_move_chain()
	for side_i in 2:
		var side := -1.0 if side_i == 0 else 1.0
		var a := crank_angle + (0.0 if side_i == 0 else PI)
		var pedal := _bb + _pedal_offset(a, side * 0.16)
		var crank := _crank_l if side_i == 0 else _crank_r
		crank.position = _bb + _pedal_offset(a, side * 0.1) * 0.5 + Vector3(side * 0.05, 0.0, 0.0)
		crank.rotation = Vector3(a, 0.0, 0.0)   # box Y axis follows (cos a, sin a) in the Y-Z plane
		var pedal_mesh := _pedal_l if side_i == 0 else _pedal_r
		pedal_mesh.position = pedal


func _update_legs() -> void:
	_update_cranks()
	for side_i in 2:
		var side := -1.0 if side_i == 0 else 1.0
		var a := crank_angle + (0.0 if side_i == 0 else PI)
		var pedal := _bb + _pedal_offset(a, side * 0.16)
		var hip := HIP + Vector3(side * 0.14, 0.0, 0.0)
		var knee := _knee(hip, pedal)
		_place(_thigh_l if side_i == 0 else _thigh_r, hip, knee)
		_place(_shin_l if side_i == 0 else _shin_r, knee, pedal)


## Two-bone IK in the sagittal plane; the knee bends forward (+Z).
func _knee(hip: Vector3, foot: Vector3) -> Vector3:
	var to := foot - hip
	var d := clampf(to.length(), 0.05, THIGH + SHIN - 0.01)
	var dir := to.normalized()
	var cos_a := clampf((THIGH * THIGH + d * d - SHIN * SHIN) / (2.0 * THIGH * d), -1.0, 1.0)
	var ang := acos(cos_a)
	var side_axis := Vector3.RIGHT if hip.x < 0.0 else Vector3.LEFT
	var bent := dir.rotated(side_axis, -ang) if dir.rotated(side_axis, -ang).z > dir.rotated(side_axis, ang).z else dir.rotated(side_axis, ang)
	return hip + bent * THIGH


func _place(seg: MeshInstance3D, a: Vector3, b: Vector3) -> void:
	var mid := (a + b) * 0.5
	var len := maxf(a.distance_to(b), 0.01)
	seg.position = mid
	var up := (b - a).normalized()
	var right := up.cross(Vector3.FORWARD).normalized()
	if right.length() < 0.01:
		right = Vector3.RIGHT
	var fwd := right.cross(up).normalized()
	seg.basis = Basis(right, up, fwd) * Basis().scaled(Vector3(1.0, len, 1.0))


static var _fat_tyre: TorusMesh      # the fat bike's wheel parts: the same for every wheel
static var _fat_hub: CylinderMesh
static var _fat_spoke: BoxMesh

func _wheel(pos: Vector3) -> MeshInstance3D:
	# Fat-bike tyre: a torus about 12 cm wide (4.7 in) on a 26-inch rim.
	var mi := MeshInstance3D.new()
	if _fat_tyre == null:
		_fat_tyre = TorusMesh.new()
		_fat_tyre.inner_radius = WHEEL_R - 0.115
		_fat_tyre.outer_radius = WHEEL_R
		_fat_tyre.rings = 20
		_fat_tyre.ring_segments = 10
		_fat_hub = CylinderMesh.new()
		_fat_hub.top_radius = 0.045
		_fat_hub.bottom_radius = 0.045
		_fat_hub.height = 0.1
		_fat_hub.radial_segments = 8
		_fat_spoke = BoxMesh.new()
		_fat_spoke.size = Vector3((WHEEL_R - 0.09) * 2.0, 0.012, 0.012)
	mi.mesh = _fat_tyre
	mi.material_override = _paint(Palette.TIRE)
	mi.position = pos
	mi.rotation = Vector3(0.0, 0.0, PI * 0.5)   # torus axis (Y) becomes the axle (X)
	# Hub and spokes so rotation reads. Always dark, whatever the scene palette.
	var dark := _paint(SPOKE)
	var hub := MeshInstance3D.new()
	hub.mesh = _fat_hub
	hub.material_override = dark
	mi.add_child(hub)
	for i in SPOKES:
		var s := MeshInstance3D.new()
		s.mesh = _fat_spoke
		s.material_override = dark
		s.rotation = Vector3(0.0, PI * float(i) / SPOKES, 0.0)   # spokes lie in the wheel plane (local XZ)
		mi.add_child(s)
	add_child(mi)
	return mi


func _segment(a: Vector3, b: Vector3, thickness: float, col: Color, parent: Node3D) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(thickness, 1.0, thickness)
	mi.mesh = box
	mi.material_override = _paint(col)
	parent.add_child(mi)
	_place(mi, a, b)
	return mi


func _sphere(center: Vector3, radius: float, col: Color, parent: Node3D) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var sp := SphereMesh.new()
	sp.radius = radius
	sp.height = radius * 2.0
	sp.radial_segments = 8
	sp.rings = 5
	mi.mesh = sp
	mi.material_override = _paint(col)
	mi.position = center
	parent.add_child(mi)
	return mi


func _box(center: Vector3, size: Vector3, col: Color, parent: Node3D = self) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	mi.mesh = box
	mi.material_override = _paint(col)
	mi.position = center
	parent.add_child(mi)
	return mi


## 0 = off (daylight), 1 = full beam (night).
func set_headlight(k: float) -> void:
	_headlight.light_energy = 1.1 * clampf(k, 0.0, 1.0)
	_headlight.visible = k > 0.01


## A zombie just made contact: boot it, or swing whatever is in hand.
func attack() -> void:
	if weapon_tier > 0:
		_swing = 1.0
	else:
		_kick = 1.0


func kick() -> void:
	_kick = 1.0


## Put a weapon in the rig-Right hand (the -X grip). Tier 0 clears it.
func set_weapon(tier: int) -> void:
	weapon_tier = tier
	if _weapon:
		_weapon.queue_free()
		_weapon = null
	if tier <= 0 or _mixamo == null or not _mixamo.is_ready():
		return
	var hand: int = _mixamo._bones.get("RightHand", -1)
	if hand < 0:
		return
	var att := BoneAttachment3D.new()
	att.bone_name = _mixamo.skeleton.get_bone_name(hand)
	_mixamo.skeleton.add_child(att)
	var w := Weapon.build(tier)
	w.position = Vector3(0.0, 0.05, 0.0)      # handle in the palm; the business end runs out past the fingers
	w.rotation_degrees = Vector3(0.0, 0.0, 0.0)  # bone +Y is the finger direction
	att.add_child(w)
	_weapon = att
