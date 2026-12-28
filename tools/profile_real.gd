extends SceneTree
## Dev helper: where the realistic look's frame time goes. One launch; each
## feature is switched off in turn from the full scene and the median frame time
## printed (the display caps the low end at its refresh rate, 8.3 ms on ProMotion).
##   tools/profile.sh [preset=summer] [at=2000] [hour=14] [route=<path>] [quality=low|medium|high] [quick]
## "capture=name" holds the camera still and saves build/name.png after warmup.
##   tools/profile.sh capture=rapids quality=high at=419 hour=11 yaw=-69 scale=0.62 rain=0
## Two captures with the same arguments are meant to match, for before/after
## pictures: no rain unless rain= says so (rain=-1 for the clock's weather, as
## the game has it), the same animals, a bike that stands, and the picture taken
## when the shaders' clock (TIME: the wind, water and clouds run on it) reads
## 8 s, or "time=<seconds>". That clock is slowed while the world loads and
## warms up, so that a slow start does not use the 8 s up; the moment is
## printed, and two captures only match if it is the same in both.
## "quick" prints only the moving and standing baselines.
## "ride" measures motion alone, with the governor running unless scale is set.
##   tools/profile.sh ride quality=high rain=0 warm=950 frames=1400 scalelog
##   tools/profile.sh ride route=course preset=autumn hour=16 scale=0.62

const CAPTURE_AT := 8.0          ## seconds on the shaders' clock at which a capture is taken
const LOAD_PACE := 0.05          ## how fast that clock runs while a capture's world loads and warms up

var rs: RideScene
var _clock := 0.0                ## what TIME reads in the shaders, kept here because nothing hands it out
var _last_usec := 0


## TIME adds up every frame's real length times Engine.time_scale. Not the step
## nodes are given: the engine cuts that short on a long frame (a world being
## built), so adding up `delta` falls seconds behind. This keeps step with TIME
## to about 10 ms once _read_clock has set it right (TIME has a start of a
## second or two on it: it runs from before the first frame).
func _process(delta: float) -> bool:
	var now := Time.get_ticks_usec()
	_clock += delta if _last_usec == 0 else float(now - _last_usec) * 1e-6 * Engine.time_scale
	_last_usec = now
	return false


func _initialize() -> void:
	# Never outlive the job (a script error elsewhere must not leave this rendering for good).
	create_timer(300.0, true, false, true).timeout.connect(func() -> void:   # (real seconds: a capture slows the clock)
		push_error("profile timed out")
		quit(3))
	_run()


func _arg(key: String, fallback: String) -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with(key + "="):
			return a.trim_prefix(key + "=")
	return fallback


func _run() -> void:
	await process_frame
	rs = RideScene.new()
	rs.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var capture := _arg("capture", "")
	if not capture.is_empty():
		Engine.time_scale = LOAD_PACE       # see _hold_clock
	rs.riding = capture.is_empty()
	rs.camera_yaw = deg_to_rad(float(_arg("yaw", "0")))
	# For a capture the bike stands: with power it gathers a speed that depends
	# on how many seconds the warm-up frames took, and the view looks further
	# round the bend the faster it goes.
	rs.power = 210.0 if capture.is_empty() else 0.0
	rs.cadence = 88.0 if capture.is_empty() else 0.0
	rs.look_override = "real"
	rs.quality_override = _arg("quality", "")
	rs.preset_override = _arg("preset", "summer")
	rs.distance = float(_arg("at", "2000"))
	rs.hour_override = float(_arg("hour", "14"))
	var route := _arg("route", "")
	if route == "course":
		rs.route = Course.make(ZwoParser.parse_file("res://workouts/cadence_today.zwo"), 250.0, 75.0, rs.preset_override)
	elif route != "":
		rs.route = RouteLibrary.load_route(route)
	# No rain unless asked for: left to the game, the weather goes by the real
	# clock in eight-minute windows, and two runs minutes apart differ.
	rs.rain_override = clampf(float(_arg("rain", "0")), -1.0, 1.0)
	if rs.rain_override >= 0.0:
		rs._rain = rs.rain_override         # there from the first frame: a shower takes 25 s to arrive, the warm-up a few
	root.add_child(rs)
	if rs.wildlife:
		rs.wildlife.reseed(7)               # the same animals every run (the game seeds them from the clock)
	if OS.get_cmdline_user_args().has("soak"):
		rs.real_rain.soak(1.0)
	var vp: SubViewport = rs._viewport
	var ride_only := OS.get_cmdline_user_args().has("ride")
	if _arg("scale", "") != "":
		rs.real.governor_enabled = false
		vp.scaling_3d_scale = clampf(float(_arg("scale", "")), RealQuality.SCALE_MIN, 1.0)
	elif not ride_only:
		# Each effect is measured (and a capture drawn) at a constant scale. Held
		# from the start at the scale the quality begins on: left to the governor
		# for the warm-up, it stopped somewhere else every run.
		rs.real.governor_enabled = false
	for i in maxi(1, int(_arg("warm", "300"))):
		await process_frame
		if not capture.is_empty():
			rs.physics.speed = 0.0          # (downhill a standing bike would still roll)
	print("[prof] window %s, 3D viewport %s at render scale %.2f, preset %s%s, quality %s" % [root.size, vp.size, vp.scaling_3d_scale, rs.preset_override, ", route" if route != "" else "", RealQuality.tier])
	if not capture.is_empty():
		var at := await _hold_clock(float(_arg("time", "0")))
		await RenderingServer.frame_post_draw
		var path := "res://build/%s.png" % capture.validate_filename()
		var result := root.get_texture().get_image().save_png(path)
		print("[prof] capture %s at %.1f m, scale %.2f, time %.2f (%s)" % [path, rs.distance, vp.scaling_3d_scale, at, error_string(result)])
		quit(0 if result == OK else 1)
		return
	await _measure("moving (chunks streaming)", maxi(1, int(_arg("frames", "400"))))
	if ride_only:
		print("[prof] end %.1f m, render scale %.2f" % [rs.distance, vp.scaling_3d_scale])
		quit(0)
		return
	rs.riding = false
	for i in 90:
		await process_frame
	await _measure("BASELINE (standing)")
	if OS.get_cmdline_user_args().has("quick"):
		quit(0)
		return
	if OS.get_cmdline_user_args().has("aa"):
		# The ways to upscale and anti-alias (the look uses MetalFX spatial + TAA).
		var mode0 := vp.scaling_3d_mode
		var taa0 := vp.use_taa
		var scale0 := vp.scaling_3d_scale
		rs.riding = OS.get_cmdline_user_args().has("aamove")    # "aamove": measured (and shot) while riding
		for row: Array in [[Viewport.SCALING_3D_MODE_METALFX_SPATIAL, true, 0.67, "MetalFX spatial + TAA"],
				[Viewport.SCALING_3D_MODE_METALFX_SPATIAL, true, 0.75, "MetalFX spatial + TAA"],
				[Viewport.SCALING_3D_MODE_FSR, true, 0.67, "FSR 1 + TAA"],
				[Viewport.SCALING_3D_MODE_BILINEAR, true, 0.67, "bilinear + TAA"],
				[Viewport.SCALING_3D_MODE_METALFX_SPATIAL, false, 0.67, "MetalFX spatial, no AA"],
				[Viewport.SCALING_3D_MODE_METALFX_TEMPORAL, false, 0.5, "MetalFX temporal"],
				[Viewport.SCALING_3D_MODE_METALFX_TEMPORAL, false, 0.67, "MetalFX temporal"]]:
			vp.use_taa = false          # (a temporal upscaler cannot go on while TAA runs)
			vp.scaling_3d_mode = row[0]
			vp.use_taa = row[1]
			vp.scaling_3d_scale = row[2]
			await _measure("%s at %.2f" % [row[3], row[2]])
			var shot := _arg("shots", "")
			if shot != "":
				root.get_texture().get_image().save_png("%s_%s_%d.png" % [shot, str(row[3]).to_snake_case().replace(",", "").replace("+", "").replace(" ", "_"), int(row[2] * 100.0)])
		vp.scaling_3d_mode = mode0
		vp.use_taa = taa0
		vp.scaling_3d_scale = scale0
		quit(0)
		return
	var env: Environment = rs.real.env
	var sun: DirectionalLight3D = rs.real.sun
	var sky: ShaderMaterial = rs.real.sky_mat
	var plants := rs.terrain.find_children("*", "MultiMeshInstance3D", true, false)
	var grass: Array = []
	for m: MultiMeshInstance3D in plants:
		if m.is_in_group("grass") or is_equal_approx(m.visibility_range_end, RealFlora.GRASS_VISIBLE):
			grass.append(m)
	for m: MultiMeshInstance3D in grass:
		m.visible = false
	await _measure("no grass")
	for m: MultiMeshInstance3D in plants:
		m.visible = false
	await _measure("no plants at all")
	for m: MultiMeshInstance3D in plants:
		m.visible = true
	if rs.terrain.grass:
		rs.terrain.grass._eye = Vector3.INF      # (the meadow sorts out again which of its tiles show)
	for i in 3:
		await process_frame
	sun.shadow_enabled = false
	await _measure("no sun shadows")
	sun.shadow_enabled = true
	var ssao := env.ssao_enabled
	env.ssao_enabled = false
	await _measure("no ambient occlusion")
	env.ssao_enabled = ssao
	var vfog := env.volumetric_fog_enabled
	env.volumetric_fog_enabled = false
	await _measure("no volumetric fog")
	env.volumetric_fog_enabled = vfog
	var steps: Variant = sky.get_shader_parameter("cloud_steps")
	rs.real._sky("cloud_steps", 0)
	await _measure("no clouds")
	rs.real._sky("cloud_steps", int(RealQuality.get_value("cloud_steps")) if steps == null else steps)
	var glow := env.glow_enabled
	env.glow_enabled = false
	await _measure("no bloom")
	env.glow_enabled = glow
	var mode := vp.scaling_3d_mode
	var scale := vp.scaling_3d_scale
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	await _measure("bilinear upscale")
	vp.scaling_3d_mode = mode
	for s: float in [0.5, 0.67, 0.75, 1.0]:
		if not is_equal_approx(s, scale):
			vp.scaling_3d_scale = s
			await _measure("render scale %.2f" % s)
	vp.scaling_3d_scale = scale
	await _measure("BASELINE again")
	quit(0)


## Let the shaders' clock run at its normal pace until it reads `at` seconds
## (0: CAPTURE_AT) and all but stop it there. Returns the moment held. How long
## loading and the warm-up frames take differs from run to run by many seconds;
## at LOAD_PACE that is a fraction of a second of this clock, and the rest of
## the way to `at` is the same stretch of normal time in every run (in which the
## exposure and the camera settle).
func _hold_clock(at: float) -> float:
	if at <= 0.0:
		at = CAPTURE_AT
	await _read_clock()
	if at < _clock + 2.0:
		var asked := at
		at = ceilf((_clock + 2.0) / CAPTURE_AT) * CAPTURE_AT
		print("[prof] the clock read %.1f s after the warm-up, too late for time=%.1f: taken at %.1f instead (pass that as time= to match it)" % [_clock, asked, at])
	Engine.time_scale = 1.0
	while _clock < at - 0.4:
		await process_frame
		rs.physics.speed = 0.0
	await _read_clock()                     # once more close by: _clock drifts some milliseconds over the seconds waited
	# Half a sixtieth past the mark: the plants' dither pattern steps every
	# sixtieth of TIME, and a millisecond either side of a step is another pattern.
	var mark := at + 0.5 / 60.0
	while _clock < mark - 0.05:
		await process_frame
	# The last twentieth of a second at a twentieth of the pace: the frame that
	# crosses the mark overshoots it by under a millisecond, not by a whole
	# frame, and the anti-aliasing has a second of a still picture to settle on.
	Engine.time_scale = 0.05
	while _clock < mark:
		await process_frame
	return at


## Set _clock to what TIME reads, by asking a shader: it paints TIME into one
## pixel as three fractions (of 1 s, 16 s and 256 s), good to about 4 ms.
func _read_clock() -> void:
	var view := SubViewport.new()
	view.size = Vector2i(2, 2)
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var paint := ColorRect.new()
	paint.size = Vector2(2, 2)
	var shader := Shader.new()
	shader.code = "shader_type canvas_item;\nvoid fragment() { COLOR = vec4(fract(TIME), fract(TIME / 16.0), fract(TIME / 256.0), 1.0); }"
	paint.material = ShaderMaterial.new()
	paint.material.shader = shader
	view.add_child(paint)
	root.add_child(view)
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw    # (this frame's step is in _clock already, and in the TIME just painted)
	var c := view.get_texture().get_image().get_pixel(0, 0)
	var t := c.b * 256.0
	t = roundf((t - c.g * 16.0) / 16.0) * 16.0 + c.g * 16.0
	t = roundf(t - c.r) + c.r
	_clock = t
	view.queue_free()


func _measure(label: String, frames := 300) -> void:
	for i in 45:
		await process_frame
	var dts: Array[float] = []
	var last := Time.get_ticks_usec()
	for i in frames:
		await process_frame
		var now := Time.get_ticks_usec()
		dts.append(float(now - last) / 1000.0)
		last = now
	dts.sort()
	var med := dts[dts.size() / 2]
	print("[prof] %-32s median %5.2f ms (%3.0f fps)  p95 %5.2f  p99 %5.2f  max %6.2f  over 60 Hz budget %d/%d | %.2fM triangles, %d draw calls" % [
		label, med, 1000.0 / med, dts[int(frames * 0.95)], dts[int(frames * 0.99)], dts[-1],
		frames - dts.bsearch(1000.0 / 60.0, false), frames,
		Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME) / 1e6,
		int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))])
