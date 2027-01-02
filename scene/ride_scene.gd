class_name RideScene
extends Control
## The procedurally generated trail scene, drawn in a SubViewport (RealLook).
## Sits behind the ride HUD. Fed by the ride screen with power, cadence, and
## the upcoming workout profile.

var quality_override := ""       ## tooling: force a realistic-look quality tier (low | medium | high)
var real: RealLook               ## its sky and lighting
var fpv := true                  ## first-person camera (unless another view is picked)
var view := "first"              ## the camera (App.RIDE_VIEWS); set with set_view
const LAMP_AT := Vector3(0.0, -0.45, -0.3)     ## the bars, below and ahead of the eyes
const SEE_THROUGH := {"drone": 6.0}      ## metres of leaves opened up in front of the camera (in_the_way); 1.6 in the others
const LOOK_BACK_CHUNKS := 12     ## ground kept behind the rider while the camera looks that way
var _lamp: SpotLight3D           ## first person: the bar light, carried by the camera
var camera_yaw := 0.0            ## tooling: turn the first-person head (radians, + = left)
var far_range: FarRange          ## the horizon mountains
var sea: RealSea                 ## the coast's open sea

var trail: Trail
var terrain: TerrainStreamer
var rider: Rider
var camera: HandheldCamera
var physics := RidePhysics.new()
var snow: Snow
var marks: TreadMarks
var dust: WheelDust
var horde: Horde                 ## only in presets with "zombies": true
var others: OtherRiders          ## the riders of a group ride (R52); null alone
var wildlife: Wildlife           ## the animals (R44); none among the zombies
var debug_animal_lat := Vector2.ZERO    ## how far off the trail those stand (zero: as Wildlife has it)
var debug_animals: Array[String] = []   ## tooling: these species placed ahead at once
var effort := 0.5                ## current target as a fraction of FTP (drives the horde)
var rain: Rain
var hill_shade: HillShade          ## a canyon ride: the shadow of its own walls
var real_rain: RealRain          ## the rain (the pixel streaks stay off)
var rain_override := -1.0        ## tooling: fixed rain intensity
var _rain := 0.0                 ## current rain intensity 0..1, eased toward the schedule
var _rain_goal := 0.0            ## what the schedule says, looked up once a second
var _rain_clock := 1.0
var time_mode := "live"          ## Daylight.MODES key; "live" follows the clock at 4x
var hour_override := -1.0        ## tooling: fixed world hour
var shared_hour := Callable()    ## a group ride: the hour everyone rides at, over our own setting
var _tuning: Dictionary = {}
var _sky_mat: ProceduralSkyMaterial
var _daylight_clock := 1.0
var _mist_clock := 0.0
var _mist_floor := -INF          ## the valley mist height (world y)
var preset_id := "winter"        ## ScenePreset in use (from App unless overridden)
var preset_override := ""        ## tooling: force a preset regardless of settings
var ambient := false             ## a backdrop behind the menus: no route, whatever is chosen
## A preview on a page that can be hidden (Settings → Look) sets this: while nobody can see
## it, it neither moves nor draws. Never for a ride, which goes on whether it is seen or not.
var rest_when_hidden := false
var _preset: Dictionary = {}
var backdrop: Backdrop

var distance := 20.0          ## metres along the trail
## Route rides (R41): the real route (null otherwise). Its metre 0 is at
## route_start on the trail; its grades shape the hills, and past its end the
## trail rolls on gently.
var route: Route = null
var route_start := 20.0
var _biome_here := ""
var map_mode := false         ## riding a route's real shape on its real ground (R42)
var power := 0.0
var cadence := 0.0
var riding := false
var paused := false           ## the clock is stopped: the bike rolls to a stop, no more watts
var time_scale := 1.0        ## dev fast-forward; keeps the world in step with the workout
var avg_speed := 5.0         ## slow-moving average of speed, for predicting where the rider will be
## Called with a distance ahead (m) to fetch the target fraction of FTP there; set by the ride screen.
var target_fraction_ahead: Callable
## Debug: look straight down from above the rider, no post-process.
var debug_top_down := false
var debug_rel := false           ## tooling: debug_eye/debug_target are offsets from the rider
var debug_eye := Vector3.INF      ## tooling: a free camera here, looking at debug_target
var debug_target := Vector3.ZERO
## Tooling (`lodback=<m>`): levels of detail are worked out as if the eye stood
## this many metres further back, so one fixed view shows the ground ahead as
## it looks from further off (compare shots to see what changes on approach).
var debug_lod_back := 0.0
## Debug: close three-quarter view of the rider, no post-process.
var debug_closeup := false
## Debug: close view of the hands on the bars (with debug_closeup).
var debug_hands := false
## Debug material for terrain and props: "" normal, "nocull" cel without culling, "plain" unshaded vertex colours.
var debug_material := ""

## Built a piece a frame instead of all at once, so the screen it is on never freezes
## (the previews in ScenePicker). A ride is built whole: its screen is in use at once.
var gentle := false
var built := false               ## everything is there and moving
var _viewport: SubViewport
var _sun: DirectionalLight3D
var _env: Environment
var _world: Node3D
var _screen: TextureRect
var _present_scale := -1.0
var _resting := false            ## rest_when_hidden, and hidden now
var _rest_process := Node.PROCESS_MODE_INHERIT     ## what the 3D world's process mode was before it rested
var _rest_drawn: Array = []      ## [SubViewport, its update mode] of every picture that was being drawn when it rested
const SKIPPED := 30.0            ## metres: `distance` moved this much more than was ridden is a jump (Skip), not riding
var _distance_was := INF         ## where the last frame left `distance`
var _heading_here := Vector3.BACK      ## the trail's heading at `distance`, worked out once a frame (_place_rider)


## Gone at the end of this frame, without the screen waiting for the ground's workers.
func let_go() -> void:
	if terrain:
		terrain.park()
	set_process(false)
	queue_free()


## In a gentle build, a frame for the screen.
func _breathe() -> void:
	if gentle:
		# (Out of the tree, its screen being left: it waits there to be freed. Asked of the
		# node, the frame would come at once, and a loop that breathes would never end.)
		var tree := Engine.get_main_loop() as SceneTree
		await tree.process_frame
		while not is_inside_tree():
			await tree.process_frame


func _ready() -> void:
	set_process(false)          # until all of it is there
	# A preset recolours the palette before anything reads it.
	if preset_override != "":
		preset_id = preset_override
	else:
		var app0 := get_node_or_null("/root/App")
		if app0:
			preset_id = str(app0.scene_preset)
			time_mode = str(app0.time_of_day)
			physics.mass = float(app0.weight_kg) + float(app0.BIKE_KG)
	var app_q := get_node_or_null("/root/App")
	RealQuality.set_tier(quality_override if quality_override != "" else (str(app_q.real_quality) if app_q else "high"))
	# A route ride (R41) takes its scenery from the route, from the biome where it starts.
	var app_r := get_node_or_null("/root/App")
	if app_r and app_r.route != null and route == null and not ambient:
		route = app_r.route
	if route != null:
		preset_id = route.main_biome()
		if not route.biomes.is_empty():
			preset_id = str(route.biomes[0].id)
	if gentle:
		await RealFlora.prepare(preset_id)
	Palette.apply(preset_id)
	_preset = ScenePreset.get_preset(preset_id)
	_viewport = SubViewport.new()
	_viewport.size = Vector2i(426, 240)        # until _fit_viewport
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	# Geometry edges are averaged inside each texel: thin branches stop flickering as they move.
	_viewport.msaa_3d = Viewport.MSAA_4X
	_viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	_viewport.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST
	add_child(_viewport)

	_world = Node3D.new()
	_viewport.add_child(_world)
	_world.add_child(_environment())
	var sun := DirectionalLight3D.new()
	_sun = sun
	sun.rotation_degrees = Vector3(-32.0, 40.0, 0.0)   # low winter sun from front-left
	sun.light_color = Color(1.0, 0.96, 0.92)
	sun.light_energy = 0.8
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_split_1 = 0.25
	sun.shadow_blur = 1.0          # soft enough that the cel band's edge moves smoothly, not texel by texel
	# Low winter sun grazes the snow; generous biases keep the shadow map from
	# striping flat ground (acne) at small elevations.
	sun.shadow_bias = 0.35
	sun.shadow_normal_bias = 4.0
	sun.directional_shadow_max_distance = 120.0
	_world.add_child(sun)
	real = RealLook.new()
	_world.add_child(real)
	real.setup(_env, sun, _viewport, preset_id)
	await _breathe()

	trail = Trail.new()
	trail.grade_provider = _grade_at
	if route != null:
		trail.grade_provider = func(z: float) -> Variant:
			var d := z - route_start
			return route.grade_at(maxf(d, 0.0)) if d <= route.length else null
		# Any ride on a route rolls like a gravel bike and feels its hills, a workout too:
		# how far its watts get you is the point (Bob, 2026-12-27).
		physics.crr = RidePhysics.GRAVEL_CRR
		physics.cda = RidePhysics.GRAVEL_CDA
		physics.grade_effect = 1.0
	# True map (R42): in the realistic look, a route with its real ground fetched
	# is ridden on that ground, along its real shape.
	var dem: RouteDem = null
	var cover: CoverGrid = null
	if real and route != null and route.land != null:
		# A course made for the workout (Course) brings its own ground.
		cover = route.land_cover
		var crt := RouteTrail.new(route, route.frame, route.land, cover)
		crt.start = route_start
		dem = route.land
		trail = crt
		map_mode = true
	elif real and route != null and route.source != "" and RouteElevation.has_dem(route.source):
		var geo := Geo.for_route(route)
		if gentle:
			var read: Array = [null]
			var from := route.source          # (not self's: this scene may be gone before it is read)
			var job := WorkerThreadPool.add_task(func() -> void: read[0] = RouteDem.load_for(from, geo))
			while not WorkerThreadPool.is_task_completed(job):
				await _breathe()
			WorkerThreadPool.wait_for_task_completion(job)
			dem = read[0]
		else:
			dem = RouteDem.load_for(route.source, geo)
		if dem.has_data():
			# Woods, fields and water square by square, where the lookup kept them (stage 2).
			cover = CoverGrid.load_from(RouteLandCover.grid_path(route.source))
			if not cover.is_empty():
				cover.compute_levels(dem.height)
			var rtr := RouteTrail.new(route, geo, dem, cover)
			rtr.start = route_start
			trail = rtr
			map_mode = true
	await _breathe()
	terrain = MapTerrain.new(trail, dem, cover) if map_mode else TerrainStreamer.new(trail)
	if real:
		if route != null:
			terrain.biome_map = BiomeMap.for_route(route, route_start)
		terrain.use_real_ground(real.ground_type(), real.flora)
		await _breathe()
	_world.add_child(terrain)
	if real and dem != null and not dem.sheets.is_empty():
		var high := str(real.flora.biome_id) == "alpine"
		hill_shade = HillShade.new(dem.sheets, high)
		if high:
			real.haze = 0.055
		var stands: Array = Showcase.info(route.source).get("landmarks", [])
		if not stands.is_empty() and terrain is MapTerrain:
			var marks_on := Landmarks.new()
			marks_on.build(stands, (terrain as MapTerrain).rt.geo, terrain as MapTerrain)
			_world.add_child(marks_on)
			await _breathe()
		if not dem.streams.is_empty():
			var creeks := Creeks.new()
			creeks.build(dem)
			_world.add_child(creeks)
			await _breathe()
		_world.add_child(hill_shade)
	backdrop = Backdrop.new()
	_world.add_child(backdrop)
	marks = TreadMarks.new(true)
	_world.add_child(marks)
	rider = Rider.new()
	var app_c := get_node_or_null("/root/App")
	if app_c:
		rider.look = app_c.character     # made in the Character screen
	rider.bare = ambient and fpv     # behind the menus nobody sees the rider: no person is built (Rider.bare)
	await _breathe()
	_world.add_child(rider)
	if fpv:
		rider.visible = false     # first person: the rider is the camera
		OtherRiders.light_bike(rider)   # for the other views
		backdrop.visible = false  # the real sky, the terrain and FarRange make the horizon
	if fpv and not map_mode:          # a map ride's horizon is its real hills
		far_range = FarRange.new()
		var range_biome: Dictionary = real.flora.biome if route == null else RealFlora.for_biome(route.main_biome()).biome
		far_range.build(float(range_biome.get("range", 800.0)), range_biome)
		_world.add_child(far_range)
	if real and terrain is TerrainStreamer and (terrain as TerrainStreamer).coast:
		sea = RealSea.new()
		sea.setup(terrain, real.flora.biome)
		_world.add_child(sea)
	await _breathe()
	dust = WheelDust.new()
	dust.position = Vector3(0.0, 0.04, -0.62)   # just behind the rear contact patch
	dust.set_real(real != null)
	dust.set_ground(bool(_preset.get("snow", true)), bool(_preset.get("dust_dark", false)), biome_here())
	rider.add_child(dust)
	marks.lift = track_lift()
	marks.set_tyre(rider.tyre_width)
	if bool(_preset.get("zombies", false)):
		horde = Horde.new()
		horde.rider = rider
		horde.trail = trail
		horde.height_fn = terrain.surface
		horde.hit.connect(func(_k: int) -> void:
			rider.attack()
			# Swing the camera to the side of the swing (rig-Right hand is -X): a closer look at the hit.
			# (HandheldCamera's +1 is the rider's right, which is -X; the kick is on the left, +X.)
			camera.punch(1.0 if rider.weapon_tier > 0 else -1.0))
		# Weapons are painted for the Pixel and Smooth looks, like the bikes: in the realistic one
		# the one in the hand and the one floating ahead get plain lit paint (light_bike only
		# touches what still has the banded paint, so going over the rider again is safe).
		horde.lit = real != null
		horde.picked_up.connect(func(t: int) -> void:
			rider.set_weapon(t)
			if real:
				OtherRiders.light_bike(rider))
		_world.add_child(horde)
	if real and not bool(_preset.get("zombies", false)):
		wildlife = Wildlife.new()
		wildlife.terrain = terrain
		wildlife.trail = trail
		wildlife.force = debug_animals
		if debug_animal_lat != Vector2.ZERO:
			wildlife.force_lat = debug_animal_lat
		if not debug_animals.is_empty():
			wildlife.reseed(7)       # tooling: the same animals in the same places every run
		_world.add_child(wildlife)
	await _breathe()
	camera = HandheldCamera.new()
	camera.ground_height = func(x: float, z: float) -> float: return terrain.surface(x, z)
	_world.add_child(camera)
	camera.current = true
	if fpv:
		# The range stands 2.4-9.3 km out (a map ride's ground reaches 7 km). The
		# far plane is flat, so at 3 km it cut the horizon deepest straight ahead
		# and less toward the screen's sides: the peaks swelled and shrank as the
		# view turned, and gaps opened dead ahead.
		camera.far = 130000.0 if dem != null and dem.sheets.size() > 2 else FarRange.REACH
	if real:
		real.attach_camera(camera)
	snow = Snow.new()
	snow.emitting = bool(_preset.get("snow", true))
	_world.add_child(snow)
	if real:
		snow.soften()
	if fpv:
		_lamp = SpotLight3D.new()
		_lamp.position = LAMP_AT
		_lamp.rotation_degrees = Vector3(-8.0, 0.0, 0.0)
		_lamp.spot_range = 45.0
		_lamp.spot_angle = 26.0
		_lamp.spot_attenuation = 1.2
		_lamp.light_color = Color(1.0, 0.95, 0.88)
		_lamp.shadow_enabled = true
		_lamp.visible = false
		camera.add_child(_lamp)
	rain = Rain.new()
	_world.add_child(rain)
	if real:
		real_rain = RealRain.new()
		_world.add_child(real_rain)

	await _breathe()
	_screen = TextureRect.new()
	_screen.texture = _viewport.get_texture()
	_screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_screen.stretch_mode = TextureRect.STRETCH_SCALE
	_screen.expand_mode = TextureRect.EXPAND_IGNORE_SIZE   # the render target must not dictate our minimum size
	_screen.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	var present := ShaderMaterial.new()
	present.shader = load("res://scene/post/real_present.gdshader")
	_screen.material = present
	add_child(_screen)
	resized.connect(_fit_viewport)
	# A window that changes size and keeps its shape leaves this control the same size in
	# canvas units (only the stretch changes), so `resized` says nothing: the window does.
	get_viewport().size_changed.connect(_fit_viewport)
	_fit_viewport()
	var app := get_node_or_null("/root/App")
	if app:
		apply_tuning(app.scene_tuning)
	RenderingServer.global_shader_parameter_set("cel_colorize_steps", 8.0)
	RenderingServer.global_shader_parameter_set("cel_texture_mix", 0.4)
	RenderingServer.global_shader_parameter_set("cel_smooth_terrain", 1.0)
	_place_rider()
	# Set before the first ground is laid: set only in _process, the first three
	# chunks were built with the short reach and their river met the next chunk's at a step.
	# The ride screen hands over its workout plan just after this (it is not here yet); it
	# picks no scenery for us, and everyone who does (backdrops, previews,
	# group rides, tooling) brings no plan.
	terrain.far_water_reach = not target_fraction_ahead.is_valid() and (ambient or rest_when_hidden or preset_override != "")
	await _breathe()
	while gentle and not terrain.lay_first(distance):
		await _breathe()
	terrain.update_around(distance)
	_distance_was = distance
	built = true
	set_process(not _resting)
	if debug_material != "":
		_apply_debug_material()


func _apply_debug_material() -> void:
	var m: Material
	if debug_material == "plain":
		var sm := StandardMaterial3D.new()
		sm.vertex_color_use_as_albedo = true
		sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		sm.cull_mode = BaseMaterial3D.CULL_DISABLED
		m = sm
	else:
		var sh := Shader.new()
		sh.code = load("res://scene/post/cel.gdshader").code.replace("cull_back", "cull_disabled")
		var shm := ShaderMaterial.new()
		shm.shader = sh
		shm.set_shader_parameter("use_vertex_color", true)
		m = shm
	terrain._material = m
	for key in terrain._chunks:
		for child in terrain._chunks[key].get_children():
			if child is GeometryInstance3D:
				child.material_override = m




## Showers come and go on a schedule: eight-minute windows, each raining with
## the preset's chance, the same for everyone at the same wall-clock time.
func _rain_target() -> float:
	if rain_override >= 0.0:
		return rain_override
	var chance := float(_preset.get("rain_chance", 0.0))
	if chance <= 0.0:
		return 0.0
	var window := int(Time.get_unix_time_from_system() / 480.0)
	var roll := float(hash(window * 7919) % 1000) / 1000.0
	return (0.6 + 0.4 * float(hash(window) % 100) / 100.0) if roll < chance else 0.0


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED and rest_when_hidden and _viewport != null:
		_set_resting(not is_visible_in_tree())


## A hidden preview stops: this scene's own frame, everything in its 3D world that runs by
## itself (snow, rain, animals, grass, riders, the ground's builder), and every picture drawn
## each frame (the world's, and the realistic sky's clouds, which is a SubViewport of its own).
## Waking puts each back as it was. Pictures drawn once on request (UPDATE_ONCE) are left
## alone: whoever asked for one is waiting for it.
func _set_resting(rest: bool) -> void:
	if rest == _resting:
		return
	_resting = rest
	set_process(not rest)
	if rest:
		_rest_process = _viewport.process_mode
		_viewport.process_mode = Node.PROCESS_MODE_DISABLED
		var pictures: Array[Node] = _viewport.find_children("*", "SubViewport", true, false)
		pictures.append(_viewport)
		for vp: SubViewport in pictures:
			if vp.render_target_update_mode != SubViewport.UPDATE_DISABLED and vp.render_target_update_mode != SubViewport.UPDATE_ONCE:
				_rest_drawn.append([vp, vp.render_target_update_mode])
				vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	else:
		_viewport.process_mode = _rest_process
		for pair: Array in _rest_drawn:
			if is_instance_valid(pair[0]):
				(pair[0] as SubViewport).render_target_update_mode = pair[1]
		_rest_drawn.clear()


func _exit_tree() -> void:
	RenderingServer.global_shader_parameter_set("see_rider", Vector4.ZERO)      # the campsite's trees are drawn the same way
	if is_group_ride():
		# A group ride is over: once its riders are gone, so are their pictures (each skin some 22 MB of
		# video memory, kept through the menus and the next ride otherwise). What is still worn stays.
		get_tree().create_timer(0.5).timeout.connect(MhCharacter.forget_unused.bind(PackedStringArray(), true))


## Are there other riders here? `others` alone does not say: on a solo ride a mod may put an
## object of its own there (a steering lane, say: a script that extends OtherRiders
## to move the rider aside). Only the game's own OtherRiders is a group.
func is_group_ride() -> bool:
	return others != null and others.get_script() == OtherRiders


## The camera: "first" (the rider's eyes), "second" (in front, looking
## back at the rider), "third" (behind them), "side" or "drone" (high behind).
func set_view(id: String) -> void:
	view = id
	fpv = id == "first"
	rider.visible = not fpv
	camera.cut()
	RenderingServer.global_shader_parameter_set("see_rider", Vector4.ZERO)      # set each frame in the views from outside
	terrain.look_back(LOOK_BACK_CHUNKS if id in ["second", "side"] else TerrainStreamer.BEHIND)
	# The bar light stays on the bars, whoever is looking.
	_lamp.reparent(camera if fpv else rider, false)
	_lamp.position = LAMP_AT if fpv else Vector3(0.0, 1.03, 0.6)
	_lamp.rotation_degrees = Vector3(-8.0, 0.0 if fpv else 180.0, 0.0)


func set_time_mode(mode: String) -> void:
	time_mode = mode
	_apply_daylight()


func _hour() -> float:
	if hour_override >= 0.0:
		return hour_override
	return float(shared_hour.call()) if shared_hour.is_valid() else Daylight.hour_for_mode(time_mode)


## Sun or moon, sky, fog and ambient for the current world hour, on top of the
## user's tuning (noon sun height and direction, brightness, shadow strength).
func _apply_daylight() -> void:
	if _sun == null or _env == null or _tuning.is_empty():
		return
	_follow_biome()
	var hour := _hour()
	var noon := float(_tuning.get("sun_elevation", 25.0)) + float(_preset.get("sun_lift", 0.0))
	var arc := 1.0
	if real:
		# A real sun climbs higher than the tuned low key light; its arc is
		# flattened so most of the day still throws long shadows (R43).
		noon = float(real.flora.biome.get("noon", 42.0)) * RealLook.NOON_SCALE
		arc = RealLook.SUN_ARC_SHAPE
	var st := Daylight.state(hour, noon, float(_tuning.get("sun_azimuth", 40.0)), arc)
	if _rain > 0.0:
		# Overcast: dimmer, greyer, thicker air.
		var grey := Color(0.55, 0.6, 0.68)
		st.energy_mult = float(st.energy_mult) * (1.0 - 0.5 * _rain)
		st.ambient_mult = float(st.ambient_mult) * (1.0 - 0.15 * _rain)
		st.sky_top = (st.sky_top as Color).lerp(grey.darkened(0.2), 0.75 * _rain)
		st.sky_horizon = (st.sky_horizon as Color).lerp(grey, 0.7 * _rain)
		st.fog = (st.fog as Color).lerp(grey, 0.6 * _rain)
		st.tint = (st.tint as Color).lerp(grey, 0.5 * _rain)
		st.shadow_mult = float(st.shadow_mult) * (1.0 - 0.6 * _rain)
	if real_rain:
		real_rain.set_intensity(_rain)
		real_rain.set_light(float(st.daylight) * (1.0 - 0.4 * _rain))
	else:
		rain.set_intensity(_rain)
	rider.set_headlight(1.0 - float(st.daylight))
	if _lamp:
		var k := 0.0 if ambient else clampf((1.0 - float(st.daylight)) * 1.4, 0.0, 1.0)   # (no bike behind the menus)
		_lamp.light_energy = 6.0 * k
		_lamp.visible = k > 0.01
	_sun.rotation_degrees = Vector3(-float(st.elev), float(st.az), 0.0)
	_sun.light_color = st.color
	_sun.light_energy = float(_tuning.get("sun_energy", 0.8)) * float(st.energy_mult)
	_env.ambient_light_energy = float(_tuning.get("ambient_energy", 0.4)) * float(st.ambient_mult)
	_env.ambient_light_color = st.ambient_color
	_env.fog_light_color = st.fog
	if _sky_mat:
		# Only what has changed: this runs four times a second, and a sky colour written again with
		# the same value (a fixed hour, steady weather) still has the sky's reflection map redrawn.
		var ground: Color = Palette.SNOW_SHADE * st.tint
		if _sky_mat.sky_top_color != st.sky_top:
			_sky_mat.sky_top_color = st.sky_top
		if _sky_mat.sky_horizon_color != st.sky_horizon:
			_sky_mat.sky_horizon_color = st.sky_horizon
		if _sky_mat.ground_horizon_color != st.sky_horizon:
			_sky_mat.ground_horizon_color = st.sky_horizon
		if _sky_mat.ground_bottom_color != ground:
			_sky_mat.ground_bottom_color = ground
	RenderingServer.global_shader_parameter_set("cel_shadow_band", 1.0 - float(_tuning.get("shadow_strength", 0.55)) * float(st.shadow_mult))
	if backdrop:
		backdrop.set_tint(st.tint)
	if snow:
		snow.set_tint(st.tint)
	if real:
		real.apply_daylight(st, _rain)
		if far_range:
			far_range.set_light(_sun.light_color * _sun.light_energy, float(st.daylight), _rain, real.mist)


## Apply the user's scene tuning (see App.TUNING_SPEC). Safe to call every change.
func apply_tuning(t: Dictionary) -> void:
	RenderingServer.global_shader_parameter_set("cel_shade_band", float(t.get("shade_band", 0.66)))
	RenderingServer.global_shader_parameter_set("cel_dark_band", float(t.get("shade_band", 0.66)) * 0.76)
	_tuning = t
	_apply_daylight()
	RenderingServer.global_shader_parameter_set("cel_bands", float(t.get("shade_bands", 6.0)))
	RenderingServer.global_shader_parameter_set("cel_speckle", float(t.get("speckle", 0.12)))
	RenderingServer.global_shader_parameter_set("cel_highlight", float(t.get("highlight", 0.15)))
	# 0 -> threshold 1.05 (bare), 1 -> 0.5 (buried).
	RenderingServer.global_shader_parameter_set("cel_prop_snow", (1.05 - 0.55 * float(t.get("tree_snow", 0.5))) if bool(_preset.get("prop_snow", true)) else 2.0)
	camera.follow_distance = float(t.get("camera_distance", 7.8))
	camera.follow_height = float(t.get("camera_height", 2.7))
	terrain.density_scale = float(t.get("tree_density", 1.0))


## Screen pixels per canvas unit: the window stretch times the display's scale.
func _canvas_scale() -> float:
	var vp := get_viewport()
	if vp == null:
		return 1.0
	return maxf(vp.get_final_transform().get_scale().y, 0.01)


func _fit_viewport() -> void:
	var cs := _canvas_scale()
	var native := Vector2i(maxi(int(size.x * cs), 64), maxi(int(size.y * cs), 64))
	if _viewport.size != native:
		_viewport.size = native


## Route rides: riding from one biome into the next changes the sky's cloud
## cover and sun height, the snow in the air, the dust off the wheel and the
## weather chances to those of the biome under the rider.
func _follow_biome() -> void:
	if real == null or terrain == null or terrain.biome_map == null or terrain.biome_map.segments.size() < 2:
		return
	var id: String = terrain.biome_map.segment_at(distance).id
	if id == _biome_here:
		return
	_biome_here = id
	real.set_biome(id)
	_preset = ScenePreset.get_preset(id)
	snow.emitting = bool(_preset.get("snow", true))
	dust.set_ground(bool(_preset.get("snow", true)), dusty_dark(), id)
	if others:
		others.set_ground(bool(_preset.get("snow", true)), dusty_dark(), id)


## The size, in pixels, of the picture the camera draws (what unproject_position speaks in).
func view_size() -> Vector2i:
	return _viewport.size


## Whether a ride is on the route's real shape and ground (R42), whose hills
## go on past its end; without that they are made up there, and ride as level.
static func on_true_map(r: Route) -> bool:
	return r.land != null or (r.source != "" and RouteElevation.has_dem(r.source))


func current_grade() -> float:
	return trail.grade_at(distance)


func _process(raw_delta: float) -> void:
	var delta := raw_delta * time_scale
	var grade := trail.grade_at(distance)
	if route != null and not map_mode and distance - route_start > route.length:
		grade = 0.0              # past its end, without its real ground, the hills are made up: scenery only
	var speed := physics.roll_out(delta) if paused else physics.step(power, grade, delta, riding)
	if trail is RouteTrail and trail.fine:      # a real mountain trail: brake for its hairpins
		var most: float = trail.brake_speed(distance)
		if speed > most:
			speed = maxf(most, speed - RouteTrail.BRAKE * 2.0 * delta)
			physics.speed = speed
	var rode := 0.0
	if riding:
		rode = speed * delta
		distance += rode
		avg_speed = lerpf(avg_speed, speed, clampf(delta / 15.0, 0.0, 1.0))
	# Moved without riding there (Skip on a course): the tyre track is cut, not stretched from
	# the old place to the new one, and the camera stands at the new place at once.
	if absf(distance - rode - _distance_was) > SKIPPED:
		marks.clear()
		camera.cut()
		_mist_floor = -INF       # the mist too: found afresh at the new place, not eased down (or up) from the old one's height
		_mist_clock = 0.0
	_distance_was = distance
	# Trainers without a cadence sensor report 0 rpm while power flows; keep the
	# legs turning at a plausible rate so the rider never coasts under load.
	var anim_cadence := 0.0 if paused else cadence
	if riding and not paused and cadence < 1.0 and power > 15.0:
		anim_cadence = clampf(60.0 + power * 0.12, 60.0, 95.0)
		# A guess winds up with the wheels, in the lowest gear. A measured cadence is
		# shown as it is, also crawling up a hill (Bob, 2027-01-01).
		const LOW_GEAR_METRES_PER_REV := 2.26 * 0.85   # wheel roll-out x smallest ratio
		anim_cadence = minf(anim_cadence, speed / LOW_GEAR_METRES_PER_REV * 60.0)
	rider.animate(anim_cadence if riding else 0.0, speed if riding else 0.0, raw_delta)
	_place_rider()
	if others:
		others.update(raw_delta, distance)
	var snow_here := snow_at(rider.global_position) if real else 0.0
	if riding and speed > 0.05 and marks.visible:   # (a mod's own trail hides ours)
		marks.snow = snow_here
		marks.add(rider.to_global(Vector3(0.0, 0.0, -0.55)), rider.global_transform.basis.x, terrain.surface)
	if dust.visible:          # (a mod may hide it)
		dust.update(speed if riding else 0.0, _rain, snow_here)
	if horde:
		# Paused, the clock is stopped and so is the horde: nobody new, nobody walking up to be
		# kicked and counted while the rider stands there. (Their walk and the blood are the
		# engine's own, stopped with the node.)
		horde.process_mode = Node.PROCESS_MODE_DISABLED if paused else Node.PROCESS_MODE_INHERIT
		if not paused:
			horde.effort = effort
			horde.update(raw_delta, rider.global_position, speed, power, distance)
	terrain.far_water_reach = not target_fraction_ahead.is_valid()   # hills from a workout's plan are fixed as late as can be
	terrain.update_around(distance)
	if wildlife:
		wildlife.hour = _hour()
		wildlife.rain = _rain
		wildlife.update(delta, rider.global_position, distance, speed if riding else 0.0, _heading_here)
	if debug_eye != Vector3.INF:
		var o := rider.global_position if debug_rel else Vector3.ZERO
		camera.global_position = debug_eye + o
		camera.look_at(debug_target + o, Vector3.UP)
	elif debug_top_down:
		_screen.material = null
		camera.global_position = rider.global_position + Vector3(0.0, 40.0, -10.0)
		camera.look_at(rider.global_position, Vector3.FORWARD)
	elif debug_closeup:
		_screen.material = null
		if debug_hands:
			camera.global_position = rider.to_global(Vector3(0.9, 1.5, 1.4))
			camera.look_at(rider.to_global(Vector3(0.0, 1.05, 0.5)), Vector3.UP)
		else:
			camera.global_position = rider.global_position + Vector3(2.4, 1.3, -2.6)
			camera.look_at(rider.global_position + Vector3(0.0, 0.9, 0.0), Vector3.UP)
	elif not fpv:
		camera.update_view(view, rider.global_position, _heading_here, raw_delta)
		var seen := rider.global_position + Vector3.UP
		RenderingServer.global_shader_parameter_set("see_rider", Vector4(seen.x, seen.y, seen.z, SEE_THROUGH.get(view, 1.6)))
	else:
		var flat := Vector3(_heading_here.x, 0.0, _heading_here.z).normalized()
		var eye := rider.global_position + Vector3.UP * 1.48 + flat * 0.3
		# Look where the bike is going, as a rider's eyes lead into a bend by
		# a little over half a second; the view eases after it (HandheldCamera).
		# Pitched by half the average grade of the next 30 m.
		var lead := trail.heading_at(distance + clampf(physics.speed * 0.6, 3.0, 12.0))
		var look := Vector3(lead.x, 0.0, lead.z).normalized()
		var climb := (trail.h_at(distance + 30.0) - trail.h_at(distance)) / 30.0
		look.y = climb * 0.5 - 0.03
		camera.fpv_yaw = camera_yaw
		camera.update_fpv(eye, look.normalized(), raw_delta)
	if others:
		others.place_tags()       # (now that the camera is where this frame is seen from)
	snow.follow(camera.global_position)
	if real:
		real_rain.follow(camera, raw_delta)
		var lod_eye := camera.global_position
		if debug_lod_back != 0.0:
			lod_eye += (camera.global_basis.z * Vector3(1.0, 0.0, 1.0)).normalized() * debug_lod_back
			if terrain.grass:
				terrain.grass.eye_override = lod_eye
		real.update(lod_eye, raw_delta, real_rain.wetness())
		if hill_shade:
			hill_shade.update(_sun.global_transform.basis.z.normalized())
		var current_scale := real.render_scale()
		if not is_equal_approx(_present_scale, current_scale):
			_present_scale = current_scale
			(_screen.material as ShaderMaterial).set_shader_parameter("render_scale", current_scale)
	rain.follow(camera.global_position)
	backdrop.follow(rider.global_position)
	if far_range:
		far_range.follow(rider.global_position)
	if sea:
		sea.follow(rider.global_position, distance)
	_rain_clock += raw_delta
	if _rain_clock >= 1.0 or rain_override >= 0.0:      # (the schedule changes every eight minutes)
		_rain_clock = 0.0
		_rain_goal = _rain_target()
	_rain = move_toward(_rain, _rain_goal, raw_delta / 25.0)   # showers arrive and pass over ~25 s
	_daylight_clock += raw_delta
	if _daylight_clock >= 0.25:
		_daylight_clock = 0.0
		_apply_daylight()
	if real:
		_mist_clock -= raw_delta
		if _mist_clock <= 0.0:
			_mist_clock = 2.0
			_find_mist_floor()


## Morning mist lies in the low ground: the lower quarter of the land within
## a kilometre, a few metres up, but always below the rider's eye so the
## ground at the wheels stays clear. Eased so it never jumps.
func _find_mist_floor() -> void:
	var c := camera.global_position
	var hs: Array[float] = []
	for r in [150.0, 400.0, 800.0]:
		for i in 8:
			var a := TAU * float(i) / 8.0
			hs.append(terrain.surface(c.x + cos(a) * r, c.z + sin(a) * r))
	hs.sort()
	var target := minf(hs[hs.size() >> 2] + 6.0, c.y - 6.0)      # (the lower quarter)
	_mist_floor = target if is_inf(_mist_floor) else lerpf(_mist_floor, target, 0.3)
	real.set_mist_floor(_mist_floor)


func _place_rider() -> void:
	_heading_here = trail.heading_at(distance)
	rider.ride_along(trail, terrain, distance, others.aside if others else 0.0, physics.speed)


func _grade_at(z: float) -> float:
	if not target_fraction_ahead.is_valid():
		return trail._default_grade(z)
	var ahead := maxf(z - distance, 0.0)
	var f: Variant = target_fraction_ahead.call(ahead)
	if f == null:
		return trail._default_grade(z)
	return Trail.grade_for_target(float(f))


func _environment() -> WorldEnvironment:
	var env := Environment.new()
	_env = env
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var mat := ProceduralSkyMaterial.new()
	_sky_mat = mat
	mat.sky_top_color = Palette.SKY_TOP
	mat.sky_horizon_color = Palette.SKY_HORIZON
	mat.ground_horizon_color = Palette.SKY_HORIZON
	mat.ground_bottom_color = Palette.SNOW_SHADE
	mat.sun_angle_max = 0.0
	mat.sky_curve = 0.25
	sky.sky_material = mat
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Palette.SNOW_SHADOW
	env.ambient_light_energy = 0.4
	env.fog_enabled = true
	env.fog_light_color = Palette.FOG
	env.fog_density = 0.0028
	env.fog_sky_affect = 0.15
	env.fog_aerial_perspective = 0.5
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	var we := WorldEnvironment.new()
	we.environment = env
	return we


## The biome under the rider: a route passes through several.
func biome_here() -> String:
	if _biome_here != "":
		return _biome_here
	return str(real.flora.biome_id) if real else str(Palette.preset_id)


## How snowy the ground is right there, 0..1: all of it in a snowy scene, and on
## Rainier only up where the trail runs over the snowfield (as real_ground paints it).
func snow_at(p: Vector3) -> float:
	if snowy():
		return 1.0
	if terrain is MapTerrain and (terrain as MapTerrain).alpine:
		return smoothstep(0.2, 0.5, (terrain as MapTerrain).dem.growth(p.x, p.z).b) * smoothstep(2150.0, 2230.0, p.y)
	return 0.0


## Ash and soot, not earth, off the wheels here.
func dusty_dark() -> bool:
	return bool(_preset.get("dust_dark", false))


## A map route's trail is drawn a few centimetres over the ground: a track lies on that.
func track_lift() -> float:
	return TreadMarks.LIFT + ((terrain as MapTerrain).trail_lift() if terrain is MapTerrain else 0.0)


## Snow lies here.
func snowy() -> bool:
	return bool(_preset.get("snow", true))
