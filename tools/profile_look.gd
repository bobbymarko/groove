extends SceneTree
## Dev helper (Windows check): median frame time for any look while riding.
##   godot --path . --disable-vsync -s tools/profile_look.gd -- look=16bit|off|real [preset=winter] [quality=low|medium|high] [frames=600] [rain=0] no-radio
## "no-radio" keeps the Bluetooth search from starting during the measurement.
var rs: RideScene

func _initialize() -> void:
	create_timer(240.0).timeout.connect(func() -> void:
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
	print("[prof] GPU: %s (%s)  driver %s" % [RenderingServer.get_video_adapter_name(), RenderingServer.get_video_adapter_vendor(), RenderingServer.get_video_adapter_api_version()])
	print("[prof] vsync mode %d, max_fps %d, screen refresh %.0f Hz" % [DisplayServer.window_get_vsync_mode(), Engine.max_fps, DisplayServer.screen_get_refresh_rate()])
	for i in DisplayServer.get_screen_count():
		print("[prof] screen %d: %s @ %.1f Hz" % [i, DisplayServer.screen_get_size(i), DisplayServer.screen_get_refresh_rate(i)])
	print("[prof] window on screen %d, mode %d" % [DisplayServer.window_get_current_screen(), DisplayServer.window_get_mode()])
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
	rs = RideScene.new()
	rs.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	rs.riding = true
	rs.power = 210.0
	rs.cadence = 88.0
	rs.look_override = _arg("look", "16bit")
	rs.quality_override = _arg("quality", "")
	rs.preset_override = _arg("preset", "winter")
	rs.distance = float(_arg("at", "200"))
	rs.hour_override = float(_arg("hour", "14"))
	# The same load every run: no rain unless asked for (the game's weather goes
	# by the real clock; rain=-1 gives that), and the same animals.
	rs.rain_override = clampf(float(_arg("rain", "0")), -1.0, 1.0)
	if rs.rain_override >= 0.0:
		rs._rain = rs.rain_override
	root.add_child(rs)
	if rs.wildlife:
		rs.wildlife.reseed(7)
	for i in 240:
		await process_frame
	var vp: SubViewport = rs._viewport
	RenderingServer.viewport_set_measure_render_time(vp.get_viewport_rid(), true)
	print("[prof] window %s, 3D viewport %s scale %.2f, look %s, preset %s, quality %s" % [root.size, vp.size, vp.scaling_3d_scale, rs.look_mode, rs.preset_override, RealQuality.tier])
	await _measure("moving", int(_arg("frames", "600")))
	if rs.real:
		print("[prof] governor settled at render scale %.2f (its smoothed cost %.1f ms)" % [vp.scaling_3d_scale, rs.real._avg_ms])
	rs.riding = false
	for i in 60:
		await process_frame
	await _measure("standing", 300)
	quit(0)

func _measure(label: String, frames: int) -> void:
	for i in 30:
		await process_frame
	var dts: Array[float] = []
	var last := Time.get_ticks_usec()
	var proc_ms := 0.0
	var gpu_root := 0.0
	var cpu_root := 0.0
	var gpu_sub := 0.0
	var cpu_sub := 0.0
	var sub_rid := rs._viewport.get_viewport_rid()
	for i in frames:
		gpu_root += RenderingServer.viewport_get_measured_render_time_gpu(root.get_viewport_rid())
		cpu_root += RenderingServer.viewport_get_measured_render_time_cpu(root.get_viewport_rid())
		gpu_sub += RenderingServer.viewport_get_measured_render_time_gpu(sub_rid)
		cpu_sub += RenderingServer.viewport_get_measured_render_time_cpu(sub_rid)
		await process_frame
		var now := Time.get_ticks_usec()
		dts.append(float(now - last) / 1000.0)
		last = now
		proc_ms += Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
	dts.sort()
	var med := dts[dts.size() / 2]
	print("[prof]   render time avg: root gpu %.2f cpu %.2f | 3D viewport gpu %.2f cpu %.2f ms" % [gpu_root / frames, cpu_root / frames, gpu_sub / frames, cpu_sub / frames])
	print("[prof] %-10s median %5.2f ms (%3.0f fps)  p95 %5.2f  p99 %5.2f  max %6.2f | script/process avg %.2f ms | %.2fM tris, %d draw calls, %d objects" % [
		label, med, 1000.0 / med, dts[int(dts.size() * 0.95)], dts[int(dts.size() * 0.99)], dts[-1], proc_ms / frames,
		Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME) / 1e6,
		int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
		int(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME))])
