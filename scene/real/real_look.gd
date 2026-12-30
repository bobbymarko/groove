class_name RealLook
extends Node
## The realistic look (look_mode "real"): Cloudscape's sky and clouds, a
## physically lit environment (soft sun shadows, ambient light from the sky,
## ambient occlusion, bloom, volumetric light shafts, filmic tone mapping) and
## the daylight cycle mapped onto it. RideScene owns the nodes; this sets them up
## and feeds the sky every frame.

## Light balance (R43). Outdoors on a clear day the sun gives several times
## the light of the open sky, so shade reads clearly darker and bluer than lit
## ground. The sky's own light is turned down for the ambient term (it alone
## lights what is in shade) and the sun up; the exposure brings lit ground back
## to a natural brightness, with snow in full sun the case that must not clip.
const SUN_ENERGY := 4.0
const SKY_AMBIENT := 0.72          ## share of the sky's light that reaches the shade (ambient_light_sky_contribution)
const EXPOSURE := 0.6              ## tone map exposure before the camera's automatic adjustment
const MOON_ENERGY := 0.4
## The sun's path for this look: the biome's noon height scaled down, and the
## arc flattened (sin^shape) so more of the day has long raking shadows.
const NOON_SCALE := 0.8
const SUN_ARC_SHAPE := 1.15
## Automatic exposure, metered here: the finished picture is averaged down
## by a small light meter (exposure_meter.gdshader, read back without stalling
## the frame) and the camera's exposure eased toward the one that holds its
## mean brightness at METER_TARGET, what a clear summer midday shows at
## exposure 1. Darker scenes (woods, low sun, dusk) come up by at most 1.5
## stops and bright ones (snow, desert sand) go down by at most half a stop.
## Slow (a time constant of about 4 s), so a passing tree never pumps it.
## Godot's own auto exposure is not used: it meters a corner of the picture
## whose size depends on the render scale, and starts over whenever the scale
## changes, so each step of the automatic render scale flashed the picture
## nearly three times brighter and left it at a different brightness (R43).
const METER_SIZE := Vector2i(32, 18)
const METER_EVERY := 6            ## frames between readings
const METER_TARGET := 0.175       ## the mean brightness held (linear, of the tone-mapped picture; lower rows count more)
const EXPOSE_MIN := 0.71          ## half a stop down
const EXPOSE_MAX := 2.8           ## 1.5 stops up
const EXPOSE_TIME := 4.0          ## seconds (time constant)
const WIND_KMPS := 0.008          ## cloud drift, km per second
const RAIN_FOG := 0.0032           ## fog density rain adds (per metre, at full rain); FarRange takes the same

var haze := 1.0                ## the air's own haze: far less of it where the land is drawn to a real horizon
var env: Environment
var sun: DirectionalLight3D
var sky_mat: ShaderMaterial
var clouds: RealClouds              ## the clouds, marched into a picture of the sky a few tiles a frame
var _wind := Vector3.ZERO
var _preset: Dictionary = {}
var flora: RealFlora
## The first-person camera's exposure, gently automatic (see METER_TARGET).
var camera_attributes := CameraAttributesPractical.new()
var auto_exposure := true          ## off: exposure 1 (the `noauto` preview switch)
var _meter: SubViewport
var _meter_frames := 0
var _meter_drawn := false          ## the meter drew last frame: read it back now
var _meter_busy := false           ## a reading is on its way back
## Where the renderer leaves a reading, for _expose to take on the next frame. It is
## handed this list's `append`, never a method of this node: a reading comes back a few
## frames after it was asked for, or as the game shuts down, when this look may be gone
## (the ride ended, the game quit), and an exported game crashes when the renderer calls
## a method of a freed object. A lambda is no better: it still runs during shutdown.
var _meter_inbox: Array[PackedByteArray] = []
var _meter_at := 1.0               ## the exposure the reading on its way was taken at
var _exposure := 1.0
var _exposure_want := 1.0
var _exposure_age := -1.0          ## seconds since the first reading (-1: none yet)
var mist := 0.0          ## valley mist 0..1 (mornings)
## The render-scale governor (RealQuality.next_scale): off for profiling
## (the `fixedscale` switch, or governor_enabled = false set by a tool).
var governor_enabled := true
var _viewport: SubViewport
var _frames := RealQuality.FrameWindow.new()
var _last_usec := 0
var _avg_ms := 0.0         ## frame cost, smoothed over about 2 s
var _age := 0.0            ## seconds since the ride began
var _gov: Dictionary = {}  ## RealQuality.govern's state
var _ssr_allowed := true
var _ssao_allowed := true
## Shade under the canopy, contact shade and cloud shadows on the land (R43 stage 5).
var shade: RealShade
## The sky's cloud settings its shadows must match (cloud_shape.gdshaderinc), copied to RealShade's cloud map.
const CLOUD_PARAMS: Array[StringName] = [&"coverage", &"cloud_type", &"cloud_density", &"cloud_bottom", &"cloud_top", &"wind", &"wind_dir", &"light_dir"]
var _meterlog := false             ## the `meterlog` and `scalelog` preview switches (read once: asking makes a list each time)
var _scalelog := false
## Preview tool (`clouds=<0..1>`): this much cloud cover whatever the biome says.
var _clouds_override := -1.0
## What the sky's own material was last given (see _sky), and how far a setting
## must move before it is given again: 10 m of the eye, a second of cloud drift,
## a thirteenth of the sun's radius. Anything not listed: SKY_STEP_OTHER.
var _sky_sent: Dictionary = {}
const SKY_STEP := {&"cam_km": 0.01, &"wind": 0.008, &"light_dir": 0.0005}
const SKY_STEP_OTHER := 0.002
const EXPOSURE_STEP := 0.005       ## the sky takes a new exposure once it has moved this share (half a percent)
var _sky_exposure := -1.0          ## the exposure the sky was last given

## Ground colour seen by the sky (light bounced up into clouds and ambient), per ground type.
const GROUND_ALBEDO := {
	"snow": Color(0.8, 0.82, 0.86),
	"grass": Color(0.16, 0.2, 0.1),
	"sand": Color(0.5, 0.33, 0.2),
	"desert": Color(0.5, 0.39, 0.29),
}


func setup(e: Environment, s: DirectionalLight3D, viewport: SubViewport, preset_id: String) -> void:
	env = e
	sun = s
	shade = RealShade.new()
	add_child(shade)
	_preset = ScenePreset.get_preset(preset_id)
	# (The engine runs the under-skin passes for any skin in view, whatever strength
	# its shader asks for: only the quality setting leaves them out.)
	RenderingServer.sub_surface_scattering_set_quality(RenderingServer.SUB_SURFACE_SCATTERING_QUALITY_MEDIUM if RealQuality.get_value("sss")
		else RenderingServer.SUB_SURFACE_SCATTERING_QUALITY_DISABLED)
	flora = RealFlora.for_biome(preset_id)
	sky_mat = ShaderMaterial.new()
	sky_mat.shader = load("res://scene/real/real_sky.gdshader")
	clouds = RealClouds.new()
	add_child(clouds)
	sky_mat.set_shader_parameter("pano", clouds.get_texture())
	_sky("ground_albedo", ground_albedo())
	var sky := Sky.new()
	sky.sky_material = sky_mat
	sky.radiance_size = Sky.RADIANCE_SIZE_128
	sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
	env.sky = sky
	env.background_mode = Environment.BG_SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	# The contribution blends the sky's light with this (black) colour. The
	# energy below is only a starting value: RideScene._apply_daylight sets it
	# every quarter second (the tuning's ambient energy times the hour's), and
	# with the sky as the source that does scale the sky's light.
	env.ambient_light_sky_contribution = SKY_AMBIENT
	env.ambient_light_color = Color.BLACK
	env.ambient_light_energy = 1.0
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = EXPOSURE
	env.tonemap_agx_contrast = 1.2
	# Bloom only from what is far brighter than lit ground: the sun, its rim on
	# clouds and glints on water; snow in the sun stays below the threshold.
	env.glow_enabled = true
	env.glow_intensity = 0.35
	env.glow_bloom = 0.0
	env.glow_hdr_threshold = 3.0
	env.glow_hdr_scale = 2.0
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	env.ssr_max_steps = 48
	env.ssr_fade_in = 0.1
	env.ssr_fade_out = 2.0
	env.ssao_enabled = true
	env.ssao_radius = 1.2
	env.ssao_intensity = 1.4
	# Aerial perspective: thin enough that the near and middle ground stay
	# crisp, so only far hills go blue. Below the mist floor the air thickens
	# (valley mist, mornings), set by apply_daylight.
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.fog_density = 0.00035
	env.fog_aerial_perspective = 1.0
	env.fog_sky_affect = 0.0
	env.fog_sun_scatter = 0.1
	env.fog_height_density = 0.0
	# Volumetric fog near the rider: light shafts where the low sun cuts
	# through trees, and morning haze that glows toward the sun.
	env.volumetric_fog_enabled = true
	env.volumetric_fog_density = 0.002
	env.volumetric_fog_albedo = Color(0.92, 0.95, 1.0)
	env.volumetric_fog_anisotropy = 0.48
	env.volumetric_fog_length = 96.0
	env.volumetric_fog_detail_spread = 2.0
	env.volumetric_fog_ambient_inject = 0.35
	env.volumetric_fog_gi_inject = 0.0
	env.volumetric_fog_sky_affect = 0.0
	env.volumetric_fog_temporal_reprojection_enabled = true
	env.volumetric_fog_temporal_reprojection_amount = 0.9
	# A gentle film grade: a touch more contrast and colour, warm highlights
	# over cool shadows (see _grade_lut).
	env.adjustment_enabled = true
	env.adjustment_brightness = 1.0
	env.adjustment_contrast = 1.08
	env.adjustment_saturation = 1.16
	env.adjustment_color_correction = _grade_lut()
	camera_attributes.exposure_multiplier = 1.0
	camera_attributes.auto_exposure_enabled = false
	_make_meter(viewport)
	_apply_quality(viewport)
	sun.directional_shadow_blend_splits = true
	sun.shadow_bias = 0.04
	sun.shadow_normal_bias = 1.0
	sun.shadow_blur = 1.0
	sun.light_angular_distance = 0.5
	sun.light_volumetric_fog_energy = 1.0
	# Rendered below native resolution: Godot's TAA antialiases the picture and
	# settles the sky's jittered clouds and the plants' dithered fades, then a
	# spatial upscaler (MetalFX on Macs, FSR 1 elsewhere) brings it up to the
	# window. Chosen over the temporal upscalers (MetalFX temporal, FSR 2), which
	# cost about 2 ms more a frame at 67 % and looked no better riding (R43).
	# Off the Mac the governor may take the scale all the way to native
	# (RealQuality.scale_max_pc): FSR 1 from half resolution is plainly blurry.
	viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_METALFX_SPATIAL if OS.get_name() == "macOS" else Viewport.SCALING_3D_MODE_FSR
	viewport.use_taa = true
	viewport.scaling_3d_scale = RealQuality.scale_start()
	_viewport = viewport
	# The GPU's own timer for this viewport (it reads 0 under Metal, see _govern).
	RenderingServer.viewport_set_measure_render_time(viewport.get_viewport_rid(), true)
	viewport.msaa_3d = Viewport.MSAA_DISABLED
	viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	viewport.use_debanding = true
	viewport.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_LINEAR
	# Profiling switches for the preview tool.
	var args := OS.get_cmdline_user_args()
	if args.has("noclouds"):
		_sky("cloud_steps", 0)
	if args.has("noshadows"):
		sun.shadow_enabled = false
	if args.has("nossao"):
		_ssao_allowed = false
		env.ssao_enabled = false
	if args.has("novfog"):
		env.volumetric_fog_enabled = false
	if args.has("fixedscale"):
		governor_enabled = false
	if args.has("noauto"):
		auto_exposure = false
	_meterlog = args.has("meterlog")
	_scalelog = args.has("scalelog")
	for arg in args:
		if arg.begins_with("clouds="):
			_clouds_override = float(arg.trim_prefix("clouds="))
	if CloudNoise.ready_now():
		# (baked by an earlier ride: bound before the sky's first march, so it is not marched twice)
		_on_noise()
	else:
		var noise := CloudNoise.new()
		noise.baked.connect(_on_noise)
		add_child(noise)



## A sky parameter, set on the sky and on the clouds' march alike, and on the
## cloud shadows' map where it shapes them too (CLOUD_PARAMS).
## The sky itself is told only when the value has moved enough to see: any write to
## its material, changed or not, makes Godot draw the sky's reflection map again
## from the start (six faces and their blurred copies), which was every frame.
func _sky(param: StringName, value: Variant) -> void:
	if sky_moved(_sky_sent.get(param), value, float(SKY_STEP.get(param, SKY_STEP_OTHER))):
		_sky_sent[param] = value
		sky_mat.set_shader_parameter(param, value)
	clouds.mat.set_shader_parameter(param, value)
	if param in CLOUD_PARAMS:
		shade.cloud_mat.set_shader_parameter(param, value)

## Whether a sky setting has moved from `was` to `now` by more than `step` (numbers
## and directions; anything else: whether it changed at all). A number arriving at
## zero always counts, so a fading thing (the stars) is switched fully off. Pure (unit-tested).
static func sky_moved(was: Variant, now: Variant, step: float) -> bool:
	if typeof(was) != typeof(now):
		return true
	if now is float:
		return absf(float(now) - float(was)) > step or (float(now) == 0.0 and float(was) != 0.0)
	if now is Vector3:
		return (now as Vector3).distance_to(was as Vector3) > step
	return was != now


## On a Retina display the extra occlusion pass costs more than a step
## of render resolution. The canopy, contact and crevice maps still shade
## the scene. Decide at resize time so the scaler never toggles this pass.
## Keep the four splits on High, concentrating the smaller atlas around
## the rider. The canopy map takes over in the distance.
func _refresh_display_quality(viewport: SubViewport) -> void:
	var large_mac := OS.get_name() == "macOS" and viewport.size.x * viewport.size.y >= 3840000
	env.ssao_enabled = _ssao_allowed and not large_mac
	var q: Dictionary = RealQuality.TABLE[RealQuality.tier]
	RenderingServer.directional_shadow_atlas_set_size(2048 if large_mac else int(q.shadow_atlas), true)
	sun.directional_shadow_max_distance = minf(86.0, q.shadow_dist) if large_mac else float(q.shadow_dist)


## The tier's settings (RealQuality): sun shadows, ambient occlusion, volumetric
## fog, wet reflections and cloud steps. The ranges of plants and grass are read
## by RealFlora and RealGrass themselves when the world is built.
func _apply_quality(viewport: SubViewport) -> void:
	var q: Dictionary = RealQuality.TABLE[RealQuality.tier]
	var splits := int(q.shadow_splits)
	sun.shadow_enabled = true
	# Godot has 1, 2 or 4 cascades (no 3).
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS if splits <= 2 else DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_split_1 = float(q.split_1)
	sun.directional_shadow_split_2 = float(q.split_2)
	sun.directional_shadow_split_3 = float(q.split_3)
	# The cheapest soft filter: measured 0.4 ms a frame less than LOW at 50 %
	# render scale (0.65 at 67 %), and the TAA leaves it looking the same.
	RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_VERY_LOW)
	_ssao_allowed = bool(q.ssao)
	_refresh_display_quality(viewport)
	viewport.size_changed.connect(_refresh_display_quality.bind(viewport))
	env.volumetric_fog_enabled = bool(q.vfog)
	_ssr_allowed = bool(q.ssr)
	_sky("cloud_steps", int(q.cloud_steps))


## The first-person camera takes this look's exposure.
func attach_camera(cam: Camera3D) -> void:
	cam.attributes = camera_attributes


## The colour grade as a small 3D lookup (display-referred, 0..1 in and out):
## shadows lean a little cool, highlights a little warm, midtones untouched.
static func _grade_lut() -> ImageTexture3D:
	const N := 17
	var slices: Array[Image] = []
	for bi in N:
		var img := Image.create(N, N, false, Image.FORMAT_RGB8)
		for gi in N:
			for ri in N:
				var c := Vector3(ri, gi, bi) / float(N - 1)
				var l := c.dot(Vector3(0.2126, 0.7152, 0.0722))
				var sh := 1.0 - smoothstep(0.0, 0.45, l)
				var hi := smoothstep(0.55, 1.0, l)
				c += Vector3(-0.012, 0.0, 0.022) * sh * (1.0 - sh) * 4.0 * 0.6 + Vector3(-0.006, 0.0, 0.012) * sh
				c += Vector3(0.018, 0.006, -0.02) * hi * (1.0 - hi) * 4.0 * 0.7
				img.set_pixel(ri, gi, Color(clampf(c.x, 0.0, 1.0), clampf(c.y, 0.0, 1.0), clampf(c.z, 0.0, 1.0)))
		slices.append(img)
	var tex := ImageTexture3D.new()
	tex.create(Image.FORMAT_RGB8, N, N, N, false, slices)
	return tex


## Route rides: the biome under the rider now (clouds, noon sun, ground glow).
func set_biome(id: String) -> void:
	flora = RealFlora.for_biome(id)
	if sky_mat:
		_sky("ground_albedo", ground_albedo())


func ground_type() -> String:
	return flora.ground_type()


func ground_albedo() -> Color:
	return GROUND_ALBEDO.get(ground_type(), Color(0.3, 0.3, 0.3))


func _on_noise() -> void:
	_sky("shape_tex", CloudNoise.shape)
	_sky("detail_tex", CloudNoise.detail)
	_sky("weather_tex", CloudNoise.weather)
	_sky("curl_tex", CloudNoise.curl)
	shade.cloud_mat.set_shader_parameter("shape_tex", CloudNoise.shape)
	shade.cloud_mat.set_shader_parameter("weather_tex", CloudNoise.weather)
	shade.cloud_mat.set_shader_parameter("ready", true)
	clouds.refill()


## Approximate the first bounce off nearby soil and foliage. The RGB
## channels modulate sky fill under crowns. W controls leaf transmission.
static func bounce_light(ground: Color, sunlight: Color, daylight: float, rain: float, autumn: bool) -> Vector4:
	var direct := clampf(daylight, 0.0, 1.0) * (1.0 - rain)
	var reflector := ground.lerp(Color(0.38, 0.19, 0.055), 0.72) if autumn else ground
	var fill := reflector * sunlight * direct
	return Vector4(fill.r, fill.g, fill.b, direct)


## Sun or moon for this moment of the world day (Daylight.state), rain greying it over.
func apply_daylight(st: Dictionary, rain: float) -> void:
	var night := bool(st.is_night)
	var daylight := float(st.daylight)
	var dir := sun.global_transform.basis.z.normalized()   # toward the light
	_sky("light_dir", dir)
	RenderingServer.global_shader_parameter_set("sun_dir", dir)
	# What water reflects where its traced reflection leaves the screen: the sky's colour now.
	var sky := Color(0.5, 0.63, 0.82).lerp(Color(0.62, 0.64, 0.68), rain) * lerpf(0.04, 1.0, daylight)
	if float(st.elev) < 12.0 and not night:
		sky = sky.lerp(Color(0.85, 0.6, 0.45), 0.4 * (1.0 - float(st.elev) / 12.0))
	RenderingServer.global_shader_parameter_set("water_sky", Vector3(sky.r, sky.g, sky.b))
	_sky("sun_disk", 0.0 if night else 1.0)
	_sky("stars", clampf(1.0 - daylight * 1.5, 0.0, 1.0) * (1.0 - rain))
	var illum := Vector3(0.016, 0.021, 0.031) if night else Vector3.ONE
	_sky("light_illum", illum)
	var cover := float(flora.biome.get("clouds", 0.5)) if _clouds_override < 0.0 else _clouds_override
	_sky("coverage", lerpf(cover, 1.0, rain))
	_sky("cloud_type", lerpf(1.0, 0.25, rain))
	_sky("cloud_density", lerpf(0.19, 0.8, rain))
	_sky("haze", 0.78 + 2.0 * rain)
	# The light's own colour comes from the air it crosses: warm and weak near the horizon.
	var elev := deg_to_rad(maxf(float(st.elev), 0.5))
	var air := clampf(sin(elev) * 3.0, 0.0, 1.0)
	var amber := 1.0 - smoothstep(0.08, 0.51, sin(elev))
	var warm := Color(1.0, 0.938 - 0.398 * amber, 0.88 - 0.61 * amber).lerp(Color(0.91, 0.94, 1.0), rain)
	if night:
		sun.light_color = Color(0.62, 0.72, 1.0)
		sun.light_energy = MOON_ENERGY * float(st.energy_mult) / 0.3
	else:
		sun.light_color = warm
		# Low sun crosses more air: weaker as well as warmer (auto exposure lifts the frame back).
		sun.light_energy = SUN_ENERGY * smoothstep(-0.035, 0.07, sin(elev)) * lerpf(0.5, 1.0, air) * (1.0 - 0.75 * rain)
	# Colour the indirect light on the CPU so vegetation, grass and soil
	# share it without another render pass. Exclude the moon at night.
	var clear_day := 0.0 if night else daylight * smoothstep(0.01, 0.18, sin(elev))
	var bounce := bounce_light(ground_albedo(), warm, clear_day, rain, flora.biome_id == "autumn")
	RenderingServer.global_shader_parameter_set("shade_bounce", bounce)
	# With the sun low, and under cloud, the sky is more of the light: its share
	# of the shade rises, so golden-hour shade and rain stay readable.
	env.ambient_light_sky_contribution = lerpf(lerpf(0.85, SKY_AMBIENT, air), 0.95, rain) - 0.065 * bounce.w
	# Mist: thickest just after sunrise, a little again at dusk, held in the
	# low ground (fog height, see set_mist_floor); rain thickens all of it.
	var hour := float(st.hour)
	var morning := clampf(1.0 - absf(hour - 7.0) / 2.5, 0.0, 1.0)
	var dusk := clampf(1.0 - absf(hour - 19.0) / 2.0, 0.0, 1.0) * 0.4
	# The contrast step turns about mid grey and clips what lies under a few percent
	# to black: none of it in the dark, where that is the whole land.
	env.adjustment_contrast = lerpf(1.0, 1.08 - 0.05 * rain, clampf(float(st.daylight), 0.0, 1.0))
	mist = maxf(morning, dusk) * (1.0 - rain)
	_set_haze(sin(elev), bounce.w, rain)
	shade.set_light(rain, leaf_green(), sun.directional_shadow_max_distance)


func _set_haze(sun_height: float, clear_sun: float, rain: float) -> void:
	# Keep tree silhouettes visible through the valley. Height fog acts
	# on the near terrain alone, so avoid an opaque band against FarRange.
	env.fog_density = (0.00046 + 0.00075 * mist) * haze + RAIN_FOG * rain
	env.fog_height_density = 0.0045 * mist
	# The volume ends at 96 m, so all distant trees look through the
	# same sunlit air. Keep the shafts close and let depth fog separate
	# the hills beyond, especially when looking toward a low sun.
	var grazing := (1.0 - smoothstep(0.26, 0.71, sun_height)) * clear_sun
	env.fog_sun_scatter = (0.075 - 0.047 * mist) * (1.0 - 0.8 * grazing)
	sun.light_volumetric_fog_energy = 1.0 - 0.68 * grazing
	env.volumetric_fog_anisotropy = 0.48 - 0.09 * grazing
	env.volumetric_fog_ambient_inject = 0.35 - 0.17 * grazing
	env.volumetric_fog_density = 0.0016 + 0.0008 * mist + 0.005 * rain - 0.00055 * grazing


## How green the light under this biome's trees is (leaves overhead; none under bare twigs).
func leaf_green() -> float:
	var b := flora.biome
	var g := clampf(float(b.get("broad", 0.0)) + 0.5 * float(b.get("spruce", 0.0)), 0.0, 1.0)
	if flora.biome_id == "autumn":
		g *= 0.4
	if ground_type() == "snow":
		g *= 0.5
	return g


## The 3D render scale now, 0..1 (the automatic render scale moves it).
func render_scale() -> float:
	return _viewport.scaling_3d_scale if _viewport != null else 1.0


## Where the valley mist lies (world height); RideScene finds the low ground around the rider.
func set_mist_floor(y: float) -> void:
	env.fog_height = y


## Every frame: where the eye is, how far the clouds have drifted, the TAA jitter.
func update(cam_pos: Vector3, delta: float, wet := 0.0) -> void:
	# Puddles reflect: screen-space reflections only while the ground is wet.
	var ssr := _ssr_allowed and wet > 0.08
	if env.ssr_enabled != ssr:
		env.ssr_enabled = ssr
	if governor_enabled and _viewport != null:
		_govern(delta)
	_expose(delta)
	_wind += Vector3(1.0, 0.0, 0.35).normalized() * WIND_KMPS * delta
	RenderingServer.global_shader_parameter_set(&"eye_pos", cam_pos)
	# (the cloud shadows' settings go with these, in _sky)
	_sky(&"cam_km", Vector3(cam_pos.x / 1000.0, 0.25 + cam_pos.y / 1000.0, cam_pos.z / 1000.0))
	_sky(&"wind", _wind)
	# (with no camera yet the clouds still take their turn: left alone they march the whole sky every frame)
	clouds.update(_viewport.get_camera_3d() if _viewport != null else null)
	shade.update(cam_pos)


func _make_meter(viewport: SubViewport) -> void:
	if RenderingServer.get_rendering_device() == null:
		return                       # no renderer to read back from: exposure stays at 1
	_meter = SubViewport.new()
	_meter.size = METER_SIZE
	_meter.disable_3d = true
	_meter.render_target_update_mode = SubViewport.UPDATE_DISABLED
	var rect := ColorRect.new()
	rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var m := ShaderMaterial.new()
	m.shader = load("res://scene/real/exposure_meter.gdshader")
	m.set_shader_parameter("frame", viewport.get_texture())
	m.set_shader_parameter("cells", Vector2(METER_SIZE))
	rect.material = m
	_meter.add_child(rect)
	add_child(_meter)


## Automatic exposure (see METER_TARGET): a reading every METER_EVERY frames,
## the exposure eased toward what it asks for.
func _expose(delta: float) -> void:
	if _meter == null or not auto_exposure:
		return
	_take_readings()
	if _meter_drawn:
		_meter_drawn = false
		var rd := RenderingServer.get_rendering_device()
		var tex := RenderingServer.texture_get_rd_texture(_meter.get_texture().get_rid())
		if tex.is_valid():
			_meter_at = _exposure
			_meter_busy = rd.texture_get_data_async(tex, 0, _meter_inbox.append) == OK
	_meter_frames += 1
	if _meter_frames >= METER_EVERY and not _meter_busy:
		_meter_frames = 0
		_meter.render_target_update_mode = SubViewport.UPDATE_ONCE
		_meter_drawn = true
	if _exposure_age < 0.0:
		return
	_exposure_age += delta
	# (quick over a ride's first moments, so it opens already settled)
	var time := EXPOSE_TIME if _exposure_age > 1.5 else 0.25
	_exposure = lerpf(_exposure, _exposure_want, 1.0 - exp(-delta / time))
	camera_attributes.exposure_multiplier = _exposure
	if absf(_exposure - _sky_exposure) > _sky_exposure * EXPOSURE_STEP:
		_sky_exposure = _exposure
		sky_mat.set_shader_parameter(&"screen_exposure", _exposure)


## The readings the renderer has left since the last frame (see _meter_inbox).
func _take_readings() -> void:
	while not _meter_inbox.is_empty():
		_on_meter(_meter_inbox.pop_front())


func _on_meter(data: PackedByteArray) -> void:
	_meter_busy = false
	if data.size() != METER_SIZE.x * METER_SIZE.y * 4:
		return
	var sum := 0.0
	var weights := 0.0
	for y in METER_SIZE.y:
		# The lower rows (the land) count for more than the sky above them.
		var w := lerpf(0.5, 1.0, minf(float(y) / float(METER_SIZE.y - 1) * 2.0, 1.0))
		for x in METER_SIZE.x:
			var v := float(data[(y * METER_SIZE.x + x) * 4]) / 255.0
			sum += v * v * w
			weights += w
	var seen := maxf(sum / weights, 0.002)
	_exposure_want = clampf(_meter_at * METER_TARGET / seen, EXPOSE_MIN, EXPOSE_MAX)
	if _exposure_age < 0.0:
		_exposure_age = 0.0
		_exposure = _exposure_want
	if _meterlog:
		print("[meter] seen %.3f at exposure %.2f -> want %.2f" % [seen, _meter_at, _exposure_want])


## Holds 60 fps by moving the 3D render scale (RealQuality.govern). The signal
## is the 2-second smoothed frame time, or the viewport's GPU time where that
## timer works (it reads 0 under Metal, so on Macs frame time is all there is;
## see RealQuality for how it copes with vsync hiding headroom). A hitch (a
## chunk arriving) is not counted.
func _govern(delta: float) -> void:
	_age += delta
	var now_usec := Time.get_ticks_usec()
	var elapsed := (now_usec - _last_usec) * 0.001
	_last_usec = now_usec
	if delta > 0.08 or elapsed > 80.0:
		return                       # a stall (loading, a window move), not the scene's cost
	var cost := delta * 1000.0
	# Where the GPU timer works (Vulkan, D3D12), the frame's GPU cost is the
	# better signal: a frame limiter outside the game (a laptop's battery saver
	# holding 30 fps, a driver's frame cap) stretches the frame time while the
	# GPU idles, and the governor would shrink the picture for nothing. A
	# reading longer than the frame itself is stale and is not used.
	var gpu := RenderingServer.viewport_get_measured_render_time_gpu(_viewport.get_viewport_rid())
	if gpu > 0.0:
		cost = minf(cost, gpu)
	elif RealQuality.on_mac():
		_frames.sample(elapsed)
	if _avg_ms <= 0.0:
		_avg_ms = cost
	_avg_ms = lerpf(_avg_ms, cost, 1.0 - exp(-delta / 2.0))
	if _age < RealQuality.WARMUP:
		return
	var now := _viewport.scaling_3d_scale
	if _gov.is_empty():
		_gov = RealQuality.new_state(now)
	_gov.scale = now
	_gov = RealQuality.govern(_gov, _avg_ms, delta, RealQuality.scale_max(),
			_frames.overloaded(_avg_ms), _frames.has_headroom())
	var want := float(_gov.scale)
	if not is_equal_approx(want, now):
		_frames.reset()
		_viewport.scaling_3d_scale = want
		if _scalelog:
			print("[scale] %.2f -> %.2f at avg %.1f ms%s" % [now, want, _avg_ms, " (probe)" if _gov.probing else ""])
