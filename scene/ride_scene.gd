class_name RideScene
extends Control
## The procedurally generated trail scene, rendered at low resolution into a
## SubViewport and drawn to the screen through the pixel-art post-process.
## Sits behind the ride HUD. Fed by the ride screen with power, cadence, and
## the upcoming workout profile.

const INTERNAL_HEIGHT := 240
## Pixel stability (R35): the low-res frame is drawn at a whole number of screen
## pixels per texel, the camera's rotation is snapped to the texel grid before
## rendering, and the frame is then shifted on screen by the sub-texel remainder,
## so the world turns smoothly without texels crawling. See _snap_camera().
const PIXEL_MARGIN := 2      ## spare texels each side, room for that shift
var _internal_height := INTERNAL_HEIGHT
var pixel_filter := true
var pixel_stable := true     ## camera snapping and compensated presentation
var _factor := 4             ## screen pixels per texel
var _shift := Vector2.ZERO   ## texels the frame is displaced by, from the snapped camera to the ideal one
var look_mode := "16bit"         ## "16bit" (pixel look), "off" (native) or "real" (realistic, first person); "8bit" maps to 16bit
var quality_override := ""       ## tooling: force a realistic-look quality tier (low | medium | high)
var look_override := ""          ## tooling: force a look regardless of settings (must be set before _ready)
var real: RealLook               ## the realistic look's sky and lighting, only in look "real"
var fpv := false                 ## first-person camera (the realistic look, unless another view is picked)
var view := "first"              ## the realistic look's camera (App.RIDE_VIEWS); set with set_view
const FPV_NEAR := 0.1        ## first person's near plane (m)
var _eye := Vector3.INF      ## the top of the rider's neck in the rider's own space, eased (first person)
var _head_seen := Vector3.INF   ## where it was at the end of the last frame (_see_head)
const LAMP_AT := Vector3(0.0, -0.45, -0.3)     ## the bars, below and ahead of the eyes
const SEE_THROUGH := {"drone": 6.0}      ## metres of leaves opened up in front of the camera (in_the_way); 1.6 in the others
const LOOK_BACK_CHUNKS := 12     ## ground kept behind the rider while the camera looks that way
var _lamp: SpotLight3D           ## first person: the bar light, carried by the camera
var camera_yaw := 0.0            ## tooling: turn the first-person head (radians, + = left)
var far_range: FarRange          ## the realistic look's horizon mountains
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
var wildlife: Wildlife           ## the realistic look's animals (R44); none among the zombies
var debug_animals: Array[String] = []   ## tooling: these species placed ahead at once
var effort := 0.5                ## current target as a fraction of FTP (drives the horde)
var rain: Rain
var hill_shade: HillShade          ## a canyon ride: the shadow of its own walls
var real_rain: RealRain          ## the realistic look's rain (the pixel streaks stay off)
var rain_override := -1.0        ## tooling: fixed rain intensity
var _rain := 0.0                 ## current rain intensity 0..1, eased toward the schedule
var _rain_goal := 0.0            ## what the schedule says, looked up once a second
var _rain_clock := 1.0
var time_mode := "live"          ## Daylight.MODES key; "live" follows the clock at 4x
var hour_override := -1.0        ## tooling: fixed world hour
var _tuning: Dictionary = {}
var _sky_mat: ProceduralSkyMaterial
var _daylight_clock := 1.0
var _mist_clock := 0.0
var _mist_floor := -INF          ## the realistic look's valley mist height (world y)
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

var _viewport: SubViewport
var _sun: DirectionalLight3D
var _env: Environment
var _world: Node3D
var _screen: TextureRect
var _present_scale := -1.0
var _post: ShaderMaterial
var _resting := false            ## rest_when_hidden, and hidden now
var _rest_process := Node.PROCESS_MODE_INHERIT     ## what the 3D world's process mode was before it rested
var _rest_drawn: Array = []      ## [SubViewport, its update mode] of every picture that was being drawn when it rested
const SKIPPED := 30.0            ## metres: `distance` moved this much more than was ridden is a jump (Skip), not riding
var _distance_was := INF         ## where the last frame left `distance`
var _heading_here := Vector3.BACK      ## the trail's heading at `distance`, worked out once a frame (_place_rider)
var _blur_was := -1.0            ## the edge streaking last sent to the picture
## The pixel looks' own sun shadow map and edge filter. Both are engine-wide and the
## realistic look sets them by its quality tier (RealLook): without these a Pixel or
## Smooth ride had whatever the last realistic scene (Home's backdrop) left behind.
const PIXEL_SHADOW_MAP := 4096
const PIXEL_SHADOW_FILTER := RenderingServer.SHADOW_QUALITY_SOFT_VERY_LOW


func _ready() -> void:
	# The look: a preset recolours the palette before anything reads it.
	if preset_override != "":
		preset_id = preset_override
	else:
		var app0 := get_node_or_null("/root/App")
		if app0:
			preset_id = str(app0.scene_preset)
			time_mode = str(app0.time_of_day)
			physics.mass = float(app0.weight_kg) + float(app0.BIKE_KG)
			look_mode = str(app0.look_mode)
	if look_override != "":
		look_mode = look_override
	var app_q := get_node_or_null("/root/App")
	RealQuality.set_tier(quality_override if quality_override != "" else (str(app_q.real_quality) if app_q else "high"))
	fpv = look_mode == "real"
	# A route ride (R41) takes its scenery from the route: the realistic look
	# starts in the biome where the route starts; the others use its main one.
	var app_r := get_node_or_null("/root/App")
	if app_r and app_r.route != null and route == null and not ambient:
		route = app_r.route
	if route != null:
		preset_id = route.main_biome()
		if look_mode == "real" and not route.biomes.is_empty():
			preset_id = str(route.biomes[0].id)
	# (After the route has had its say: a route by the sea in the Pixel look is no exception.)
	if bool(ScenePreset.get_preset(preset_id).get("real_only", false)) and look_mode != "real":
		preset_id = "summer"          # the coast's sea is the realistic look's alone
	Palette.apply(preset_id)
	_preset = ScenePreset.get_preset(preset_id)
	_viewport = SubViewport.new()
	_viewport.size = Vector2i(426, INTERNAL_HEIGHT)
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
	if look_mode == "real":
		real = RealLook.new()
		_world.add_child(real)
		real.setup(_env, sun, _viewport, preset_id)
	else:
		RenderingServer.directional_shadow_atlas_set_size(PIXEL_SHADOW_MAP, true)
		RenderingServer.directional_soft_shadow_filter_set_quality(PIXEL_SHADOW_FILTER)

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
	terrain = MapTerrain.new(trail, dem, cover) if map_mode else TerrainStreamer.new(trail)
	if real:
		if route != null:
			terrain.biome_map = BiomeMap.for_route(route, route_start)
		terrain.use_real_ground(real.ground_type(), real.flora)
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
		if not dem.streams.is_empty():
			var creeks := Creeks.new()
			creeks.build(dem)
			_world.add_child(creeks)
		_world.add_child(hill_shade)
	backdrop = Backdrop.new()
	_world.add_child(backdrop)
	marks = TreadMarks.new(look_mode == "real")
	_world.add_child(marks)
	rider = Rider.new()
	var app_c := get_node_or_null("/root/App")
	if app_c:
		rider.look = app_c.character     # made in the Character screen
	# The fat bike belongs to the snow: in Winter it stands in for the city bike.
	rider.fat_bike = snowy()
	rider.bare = ambient and fpv     # behind the menus nobody sees the rider: no person is built (Rider.bare)
	_world.add_child(rider)
	rider.visible = not rider.bare
	if fpv:
		OtherRiders.light_bike(rider)   # seen close up, in first person too (your own arms and bars)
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
	dust = WheelDust.new()
	dust.position = Vector3(0.0, 0.04, -0.62)   # just behind the rear contact patch
	dust.set_real(real != null)
	dust.set_ground(bool(_preset.get("snow", true)), bool(_preset.get("dust_dark", false)), biome_here())
	rider.add_child(dust)
	marks.lift = track_lift()
	marks.set_tyre(tyre_width(rider))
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
		if not debug_animals.is_empty():
			wildlife.reseed(7)       # tooling: the same animals in the same places every run
		_world.add_child(wildlife)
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

	clip_contents = true   # the presentation overhangs by PIXEL_MARGIN texels on every side
	_screen = TextureRect.new()
	_screen.texture = _viewport.get_texture()
	_screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_screen.stretch_mode = TextureRect.STRETCH_SCALE
	_screen.expand_mode = TextureRect.EXPAND_IGNORE_SIZE   # the render target must not dictate our minimum size
	_screen.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_post = ShaderMaterial.new()
	_post.shader = load("res://scene/post/pixel_post.gdshader")
	var pal := Palette.list()
	_post.set_shader_parameter("palette", pal)
	_post.set_shader_parameter("palette_size", pal.size())
	_screen.material = _post
	add_child(_screen)
	resized.connect(_fit_viewport)
	# A window that changes size and keeps its shape leaves this control the same size in
	# canvas units (only the stretch changes), so `resized` says nothing: the window does.
	get_viewport().size_changed.connect(_fit_viewport)
	_fit_viewport()
	var app := get_node_or_null("/root/App")
	if app:
		apply_tuning(app.scene_tuning)
	set_look_mode(look_mode)
	_place_rider()
	# Set before the first ground is laid: set only in _process, the first three
	# chunks were built with the short reach and their river met the next chunk's at a step.
	# The ride screen hands over its workout plan just after this (it is not here yet); it
	# picks neither scenery nor look for us, and everyone who does (backdrops, previews,
	# group rides, tooling) brings no plan.
	terrain.far_water_reach = not target_fraction_ahead.is_valid() and (ambient or rest_when_hidden or preset_override != "" or look_override != "")
	terrain.update_around(distance)
	_distance_was = distance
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




## "16bit": low-res render, colours posterized to 5 bits per channel, 6 shading bands.
## "off": native resolution, no post-process. ("real" is chosen when the scene is built.)
func set_look_mode(mode: String) -> void:
	if mode == "8bit":
		mode = "16bit"
	if real != null:
		mode = "real"      # the realistic look is chosen when the scene is built
	elif mode == "real":
		mode = "off"
	look_mode = mode
	pixel_filter = mode != "off" and mode != "real"
	_screen.material = _post if pixel_filter else null
	if real != null:
		var present := ShaderMaterial.new()
		present.shader = load("res://scene/post/real_present.gdshader")
		_screen.material = present
		_present_scale = -1.0
	_screen.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST if pixel_filter else CanvasItem.TEXTURE_FILTER_LINEAR
	_post.set_shader_parameter("mode", 1 if mode == "16bit" else 0)
	if real == null:
		# The light under the skin is engine-wide, and two more full-screen passes whenever skin is
		# in view. The Pixel look's rider is a few dozen blocks tall and cannot show it; the Smooth
		# look gets the quality tier's choice, as the menu's campsite does (it shows on a close rider's skin).
		var soft := mode != "16bit" and bool(RealQuality.get_value("sss"))
		RenderingServer.sub_surface_scattering_set_quality(RenderingServer.SUB_SURFACE_SCATTERING_QUALITY_MEDIUM if soft
				else RenderingServer.SUB_SURFACE_SCATTERING_QUALITY_DISABLED)
	RenderingServer.global_shader_parameter_set("cel_bands", float(_tuning.get("shade_bands", 6.0)))
	RenderingServer.global_shader_parameter_set("cel_colorize_steps", 8.0)
	RenderingServer.global_shader_parameter_set("cel_texture_mix", 0.4)
	RenderingServer.global_shader_parameter_set("cel_smooth_terrain", 1.0)
	_fit_viewport()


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


## The realistic look's camera: "first" (the rider's eyes; you see your own arms, legs
## and what you ride), "second" (in front, looking back at the rider), "third" (behind
## them), "side", "drone" (high behind) or "orbit" (turned and zoomed with the mouse).
## The other looks have one view.
func set_view(id: String) -> void:
	if real == null:
		return
	view = id
	fpv = id == "first"
	rider.visible = not rider.bare
	camera.near = FPV_NEAR if fpv else HandheldCamera.NEAR    # the rider's own shoulders are a hand's width from the eyes
	_eye = Vector3.INF
	camera.cut()
	RenderingServer.global_shader_parameter_set("see_rider", Vector4.ZERO)      # set each frame in the views from outside
	terrain.look_back(LOOK_BACK_CHUNKS if id in ["second", "side", "orbit"] else TerrainStreamer.BEHIND)
	# The bar light stays on the bars, whoever is looking.
	_lamp.reparent(camera if fpv else rider, false)
	_lamp.position = LAMP_AT if fpv else Vector3(0.0, 1.03, 0.6)
	_lamp.rotation_degrees = Vector3(-8.0, 0.0 if fpv else 180.0, 0.0)


func set_time_mode(mode: String) -> void:
	time_mode = mode
	_apply_daylight()


## Sun or moon, sky, fog and ambient for the current world hour, on top of the
## user's tuning (noon sun height and direction, brightness, shadow strength).
func _apply_daylight() -> void:
	if _sun == null or _env == null or _tuning.is_empty():
		return
	_follow_biome()
	var hour := hour_override if hour_override >= 0.0 else Daylight.hour_for_mode(time_mode)
	var noon := float(_tuning.get("sun_elevation", 25.0)) + float(_preset.get("sun_lift", 0.0))
	var arc := 1.0
	if real:
		# A real sun climbs higher than the pixel look's low key light; its arc is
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
	if real == null:
		# Here, not only when a slider moves: the air thickens as the rain comes in, and clears after.
		_env.fog_density = float(_tuning.get("fog_density", 0.0028)) * (1.0 + 1.5 * _rain)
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


## Kept for callers that only know the on/off toggle.
func set_pixel_filter(on: bool) -> void:
	set_look_mode(("16bit" if look_mode == "off" else look_mode) if on else "off")


## Apply the user's scene tuning (see App.TUNING_SPEC). Safe to call every change.
func apply_tuning(t: Dictionary) -> void:
	RenderingServer.global_shader_parameter_set("cel_shade_band", float(t.get("shade_band", 0.66)))
	RenderingServer.global_shader_parameter_set("cel_dark_band", float(t.get("shade_band", 0.66)) * 0.76)
	_tuning = t
	_apply_daylight()
	if real == null:
		_env.fog_density = float(t.get("fog_density", 0.0028)) * (1.0 + 1.5 * _rain)
	_post.set_shader_parameter("dither_strength", float(t.get("dither", 0.0)))
	_post.set_shader_parameter("sharpen", float(t.get("sharpen", 0.4)))
	# Banding: fewer colour steps and fewer light bands read more retro; more read smoother.
	_post.set_shader_parameter("levels", float(t.get("color_levels", 32.0)))
	RenderingServer.global_shader_parameter_set("cel_bands", float(t.get("shade_bands", 6.0)))
	RenderingServer.global_shader_parameter_set("cel_speckle", float(t.get("speckle", 0.12)))
	RenderingServer.global_shader_parameter_set("cel_highlight", float(t.get("highlight", 0.15)))
	# 0 -> threshold 1.05 (bare), 1 -> 0.5 (buried).
	RenderingServer.global_shader_parameter_set("cel_prop_snow", (1.05 - 0.55 * float(t.get("tree_snow", 0.5))) if bool(_preset.get("prop_snow", true)) else 2.0)
	_post.set_shader_parameter("outline_darken", float(t.get("outline", 0.0)))
	camera.follow_distance = float(t.get("camera_distance", 7.8))
	camera.follow_height = float(t.get("camera_height", 2.7))
	var density := float(t.get("tree_density", 1.0))
	if not is_equal_approx(density, terrain.density_scale):
		terrain.density_scale = density
		if real == null:        # (the realistic look's plants do not go by it: nothing to build again)
			terrain.rebuild()
			terrain.update_around(distance)
	var h := int(t.get("internal_height", 240.0))
	if h != _internal_height:
		_internal_height = h
		_fit_viewport()


## Screen pixels per canvas unit: the window stretch times the display's scale.
func _canvas_scale() -> float:
	var vp := get_viewport()
	if vp == null:
		return 1.0
	return maxf(vp.get_final_transform().get_scale().y, 0.01)


func _fit_viewport() -> void:
	var cs := _canvas_scale()
	if not pixel_filter:
		var native := Vector2i(maxi(int(size.x * cs), 64), maxi(int(size.y * cs), 64))
		if _viewport.size != native:
			_viewport.size = native
		_screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		return
	# Whole screen pixels per texel, chosen to land near the requested row count;
	# the frame then covers the control exactly, plus the margin.
	var phys := Vector2(size) * cs
	_factor = maxi(1, int(round(phys.y / maxf(_internal_height * 1.4, 1.0))))
	var rows := int(ceil(phys.y / _factor)) + 2 * PIXEL_MARGIN
	var cols := int(ceil(phys.x / _factor)) + 2 * PIXEL_MARGIN
	var want := Vector2i(maxi(cols, 64), maxi(rows, 64))
	if _viewport.size != want:
		_viewport.size = want
	_post.set_shader_parameter("texel", Vector2(1.0 / want.x, 1.0 / want.y))
	_screen.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_layout_screen()


## Place the low-res frame: margin off the top-left, displaced by the sub-texel shift.
func _layout_screen() -> void:
	if not pixel_filter:
		return
	var t := float(_factor) / _canvas_scale()   # canvas units per texel
	_screen.position = (Vector2(-PIXEL_MARGIN, -PIXEL_MARGIN) + _shift) * t
	_screen.size = Vector2(_viewport.size) * t


## Snap the camera's yaw and pitch to the texel grid and return, in texels, the
## shift that puts the frame's centre back where the unsnapped camera had it.
## Only rotation is snapped: a rotation moves every depth by the same amount on
## screen, so one 2D shift undoes it. A position snap cannot be undone that way
## in perspective (the near ground would jump many texels for each step at the
## rider's depth), so the camera's position stays smooth and unsnapped.
func _snap_camera() -> Vector2:
	var rows := float(_viewport.size.y)
	var ideal := camera.global_transform
	var ref := ideal.origin - ideal.basis.z * 20.0   # a point straight down the ideal lens
	var p_ideal := camera.unproject_position(ref)    # the frame's centre
	var q := deg_to_rad(camera.fov) / rows            # one texel of rotation at the centre
	var e := camera.rotation
	e.x = roundf(e.x / q) * q
	e.y = roundf(e.y / q) * q
	e.z = 0.0
	camera.rotation = e
	return p_ideal - camera.unproject_position(ref)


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
	dust.set_ground(bool(_preset.get("snow", true)), bool(_preset.get("dust_dark", false)), id)


## The size, in pixels, of the picture the camera draws (what unproject_position speaks in).
func view_size() -> Vector2i:
	return _viewport.size


## Whether a ride in this look is on the route's real shape and ground (R42), whose hills
## go on past its end; without that they are made up there, and ride as level.
static func on_true_map(r: Route, look: String) -> bool:
	return look == "real" and (r.land != null or (r.source != "" and RouteElevation.has_dem(r.source)))


func current_grade() -> float:
	return trail.grade_at(distance)


func _see_head() -> void:
	if is_instance_valid(rider):
		_head_seen = rider.head_local()


func _process(raw_delta: float) -> void:
	_see_head.call_deferred()      # (every frame, in every view: first person is then right from its first frame)
	var delta := raw_delta * time_scale
	var grade := trail.grade_at(distance)
	if route != null and not map_mode and distance - route_start > route.length:
		grade = 0.0              # past its end in the pixel looks the hills are made up: scenery only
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
	# Legs cannot spin faster than the wheels allow in the lowest gear, so the
	# rider winds up with the bike instead of pedalling at 90 rpm while barely moving.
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
		wildlife.hour = hour_override if hour_override >= 0.0 else Daylight.hour_for_mode(time_mode)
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
		_internal_height = 720
		_fit_viewport()
		if debug_hands:
			camera.global_position = rider.to_global(Vector3(0.9, 1.5, 1.4))
			camera.look_at(rider.to_global(Vector3(0.0, 1.05, 0.5)), Vector3.UP)
		else:
			camera.global_position = rider.global_position + Vector3(2.4, 1.3, -2.6)
			camera.look_at(rider.global_position + Vector3(0.0, 0.9, 0.0), Vector3.UP)
	elif real and not fpv:
		camera.update_view(view, rider.global_position, _heading_here, raw_delta)
		var seen := rider.global_position + Vector3.UP
		RenderingServer.global_shader_parameter_set("see_rider", Vector4(seen.x, seen.y, seen.z, SEE_THROUGH.get(view, 1.6)))
	elif fpv:
		var flat := Vector3(_heading_here.x, 0.0, _heading_here.z).normalized()
		# From the rider's own eyes: where their head is on what they ride (a bike, a mod's
		# horse), eased over half a second so the pedal strokes do not rock the view, and
		# never off to the side with the lean (the swaying made Bob motion sick).
		# The head as it was once everything had posed the rider last frame: a mod's ride seats
		# its rider after this runs, and the head is then somewhere else than the game put it.
		var at := _head_seen if _head_seen != Vector3.INF else rider.head_local()
		_eye = at if _eye == Vector3.INF else _eye.lerp(at, 1.0 - exp(-raw_delta / 0.5))
		var ahead := rider.global_basis.z.normalized()
		var over := flat.cross(Vector3.UP).cross(ahead).normalized()
		if over.y < 0.0:
			over = -over
		# (the eyes go round the neck when the head is turned: Rider.eye_local)
		var from_neck := Rider.EYE_FROM_HEAD.rotated(Vector3.UP, camera_yaw + camera.look_turn)
		var eye := rider.global_position + over * (_eye.y + from_neck.y) + ahead * (_eye.z + from_neck.z) \
				+ over.cross(ahead) * from_neck.x
		# Look where the bike is going, as a rider's eyes lead into a bend by
		# a little over half a second; the view eases after it (HandheldCamera).
		# Pitched by half the average grade of the next 30 m.
		var lead := trail.heading_at(distance + clampf(physics.speed * 0.6, 3.0, 12.0))
		var look := Vector3(lead.x, 0.0, lead.z).normalized()
		var climb := (trail.h_at(distance + 30.0) - trail.h_at(distance)) / 30.0
		look.y = climb * 0.5 - 0.03
		camera.fpv_yaw = camera_yaw
		camera.update_fpv(eye, look.normalized(), raw_delta)
	else:
		# (ground_y is only what the camera falls back on without its ground_height, which it has)
		var anchor := trail.position_at(maxf(distance - camera.follow_distance, 0.0))
		camera.update_follow(rider.global_position, _heading_here, anchor, anchor.y, speed, delta)
		if pixel_filter and pixel_stable:
			_shift = _snap_camera()
			_layout_screen()
		elif _shift != Vector2.ZERO:
			_shift = Vector2.ZERO
			_layout_screen()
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
	# Edge streaking grows with speed; nothing when stopped.
	if pixel_filter:
		var blur := float(_tuning.get("motion_blur", 0.6)) * clampf(speed / 5.0, 0.0, 1.0)
		if blur != _blur_was:
			_blur_was = blur
			_post.set_shader_parameter("motion_blur", blur)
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
	var pos := trail.position_at(distance)
	var heading := trail.heading_at(distance)
	_heading_here = heading
	var flat := Vector3(heading.x, 0.0, heading.z).normalized()
	if others:
		pos += Vector3(flat.z, 0.0, -flat.x) * others.aside
	pos.y = terrain.surface(pos.x, pos.z)
	rider.global_position = pos
	rider.rotation.y = atan2(flat.x, flat.z)
	rider.rotation.x = -asin(clampf(heading.y, -0.5, 0.5))
	# Lean into curves: proportional to curvature and speed squared.
	var k := trail.curvature_at(distance)
	rider.lean = clampf(atan(k * physics.speed * physics.speed / 9.81) * 0.8, -0.35, 0.35)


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


## A map route's trail is drawn a few centimetres over the ground: a track lies on that.
func track_lift() -> float:
	return TreadMarks.LIFT + ((terrain as MapTerrain).trail_lift() if terrain is MapTerrain else 0.0)


static func tyre_width(r: Rider) -> float:
	return 0.1 if r.fat_bike else 0.045


## City bikes ride on fat tyres here.
func snowy() -> bool:
	return bool(_preset.get("snow", true))
