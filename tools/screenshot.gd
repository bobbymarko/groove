extends SceneTree
## Dev helper: render a scene for a few frames and save a PNG, then quit.
##   godot --path . -s tools/screenshot.gd -- res://ui/screens/home_screen.tscn build/home.png [ride]
## With "ride" as the third argument the workout is loaded onto the simulator and
## fast-forwarded a little so the HUD has live numbers.

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 2:
		push_error("usage: -- <scene.tscn> <out.png> [ride]")
		quit(2)
		return
	# Never outlive the job: a script error elsewhere (a file mid-edit) once left
	# a shot running for good, rendering in the background.
	create_timer(150.0).timeout.connect(func() -> void:
		push_error("screenshot timed out")
		quit(3))
	_run(args[0], args[1], args[2] if args.size() > 2 else "")


func _run(scene_path: String, out_path: String, mode: String) -> void:
	await process_frame
	print("[dbg] mode '%s' user args %s" % [mode, OS.get_cmdline_user_args()])
	var app: Node = root.get_node("App")
	var devices: Node = root.get_node("Devices")
	var ride := mode == "ride"
	if ride:
		var wpath := "res://workouts/cadence_today.zwo"
		for a in OS.get_cmdline_user_args():
			if a.begins_with("workout="):
				wpath = a.trim_prefix("workout=")
		app.workout = ZwoParser.parse_file(wpath)
		for a in OS.get_cmdline_user_args():
			if a.begins_with("route="):           # a free ride on that route (R41)
				app.route = RouteLibrary.load_route(a.trim_prefix("route="))
				app.route_free = true
				app.workout = app.route.free_ride_workout()
		app.dry_run = true   # never record preview rides into the real library
		app.auto_pause = false   # at 60x a frame hitch reads as seconds of zero watts
		devices.use_simulated_devices()
	var fake: RideRecorder = null
	if mode == "summary" and OS.get_cmdline_user_args().has("latest"):
		# The real latest ride (it has screenshots); nothing synthetic.
		var rides: Array = app.list_rides()
		if not rides.is_empty():
			app.last_ride_journal = str(rides[0].journal)
	elif mode == "summary" or OS.get_cmdline_user_args().has("fake"):
		fake = _fake_ride()
		if mode == "summary":
			app.last_ride_journal = fake.journal_path()
	var scene: Node
	if mode == "scene":
		# Standalone scene preview with demo telemetry.
		var rs := RideScene.new()
		rs.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		rs.riding = true
		rs.power = 210.0
		rs.cadence = 88.0
		if OS.get_cmdline_user_args().has("stopped"):
			rs.power = 0.0
			rs.cadence = 0.0
		rs.debug_top_down = OS.get_cmdline_user_args().has("top")
		rs.debug_closeup = OS.get_cmdline_user_args().has("closeup") or OS.get_cmdline_user_args().has("hands")
		rs.debug_hands = OS.get_cmdline_user_args().has("hands")
		for a in OS.get_cmdline_user_args():
			if a.begins_with("preset="):
				rs.preset_override = a.trim_prefix("preset=")
			if a.begins_with("quality="):
				rs.quality_override = a.trim_prefix("quality=")
			if a == "look=real":
				rs.look_override = "real"
			if a.begins_with("route="):
				rs.route = RouteLibrary.load_route(a.trim_prefix("route="))
			if a.begins_with("at="):
				rs.distance = float(a.trim_prefix("at="))
			if a.begins_with("eye=") or a.begins_with("target="):
				var v := a.split("=")[1].split_floats(",")
				if a.begins_with("eye="):
					rs.debug_eye = Vector3(v[0], v[1], v[2])
				else:
					rs.debug_target = Vector3(v[0], v[1], v[2])
			if a == "rel":
				rs.debug_rel = true       # eye= and target= relative to the rider
			if a.begins_with("lodback="):
				rs.debug_lod_back = float(a.trim_prefix("lodback="))
			if a.begins_with("yaw="):
				rs.camera_yaw = deg_to_rad(float(a.trim_prefix("yaw=")))
			if a.begins_with("hour="):
				rs.hour_override = float(a.trim_prefix("hour="))
			if a.begins_with("rain="):
				rs.rain_override = float(a.trim_prefix("rain="))
				rs._rain = rs.rain_override
			if a.begins_with("effort="):
				rs.effort = float(a.trim_prefix("effort="))
			if a.begins_with("animals="):
				# Wildlife (R44): these species placed 40-55 m ahead, 9-16 m off the trail.
				for id in a.trim_prefix("animals=").split(","):
					rs.debug_animals.append(id)
		for opt in ["nocull", "plain"]:
			if OS.get_cmdline_user_args().has(opt):
				rs.debug_material = opt
		scene = rs
		root.add_child(scene)
		if rs.real_rain and rs.rain_override >= 0.0:
			rs.real_rain.soak(rs.rain_override)
		if OS.get_cmdline_user_args().has("nofilter"):
			rs.set_look_mode("off")
		for a in OS.get_cmdline_user_args():
			if a.begins_with("look="):
				rs.set_look_mode(a.trim_prefix("look="))
			if a.begins_with("fog="):
				var tuned: Dictionary = root.get_node("App").scene_tuning.duplicate()
				tuned["fog_density"] = float(a.trim_prefix("fog="))
				rs.apply_tuning(tuned)
		for a in OS.get_cmdline_user_args():
			if a.begins_with("lean="):
				rs.rider.lean_amount = float(a.trim_prefix("lean="))
			if a.begins_with("faxis="):
				var mb1 := rs.rider.find_child("RiderBody", true, false)
				var v := a.trim_prefix("faxis=")
				var ax := {"x": Vector3.RIGHT, "y": Vector3.UP, "z": Vector3.BACK, "-x": Vector3.LEFT, "-y": Vector3.DOWN, "-z": Vector3.FORWARD}
				if mb1 and ax.has(v):
					mb1.finger_axis = ax[v]
			if a.begins_with("sign="):
				var mb0 := rs.rider.find_child("RiderBody", true, false)
				if mb0:
					mb0.lean_sign = float(a.trim_prefix("sign="))
		for a in OS.get_cmdline_user_args():
			if a.begins_with("horde=") and rs.horde:
				for i in int(a.trim_prefix("horde=")):
					rs.horde.spawn(rs.distance, 4.0 + 2.5 * i)
			if a.begins_with("weapon="):
				await process_frame   # the rig poses on its first frame; attach after
				rs.rider.set_weapon(int(a.trim_prefix("weapon=")))
				if rs.horde:
					rs.horde.weapon_tier = int(a.trim_prefix("weapon="))
		for i in 240:
			await process_frame
			if i == 228:
				for a in OS.get_cmdline_user_args():
					if a.begins_with("punch="):
						rs.camera.punch(float(a.trim_prefix("punch=")))   # ~0.6 s before capture: mid-swing
		print("[dbg] fps %d (%.1f ms/frame), %.1fM triangles, %d draw calls" % [Engine.get_frames_per_second(), 1000.0 / maxf(Engine.get_frames_per_second(), 1.0),
				Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME) / 1e6, Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)])
		var rp: Vector3 = rs.rider.global_position
		print("[dbg] rider %s heading %s grade %.1f speed %.1f" % [rp, rs.trail.heading_at(rs.distance), rs.trail.grade_at(rs.distance), rs.physics.speed])
		print("[dbg] camera %s fov %.1f dist %.1f height %.1f" % [rs.camera.global_position, rs.camera.fov, rs.camera.follow_distance, rs.camera.follow_height])
		print("[dbg] rider scale %s; rear wheel %s" % [rs.rider.global_transform.basis.get_scale(), rs.rider.get_child(1).global_position])
		var mb := rs.rider.find_child("RiderBody", true, false)
		if mb and mb.skeleton:
			print("[dbg] skeleton xform %s" % mb.skeleton.global_transform)
			for bn in ["Hips", "Spine", "Spine2", "Neck", "Head", "LeftUpLeg", "LeftLeg", "LeftFoot", "LeftArm", "LeftForeArm", "LeftHand"]:
				print("[dbg] bone %-12s pose %s  rest %s" % [bn, mb.skeleton.get_bone_global_pose(mb._bones[bn]).origin, mb.skeleton.get_bone_global_rest(mb._bones[bn]).origin])
		print("[dbg] chunks: %s" % str(rs.terrain._chunks.keys()))
		for key in rs.terrain._chunks:
			var mi: MeshInstance3D = rs.terrain._chunks[key].get_child(0)
			print("[dbg] chunk %d aabb %s" % [key, mi.get_aabb()])
		for dz in [-8.0, -4.0, 0.0, 4.0, 12.0]:
			var z: float = rs.distance + float(dz)
			var tx := rs.trail.x_at(z)
			print("[dbg] z=%.1f trail x=%.2f h=%.2f | terrain h(trail)=%.2f h(-6)=%.2f h(+6)=%.2f h(-30)=%.2f h(+30)=%.2f" % [
				z, tx, rs.trail.h_at(z), rs.terrain.height(tx, z), rs.terrain.height(tx - 6.0, z), rs.terrain.height(tx + 6.0, z), rs.terrain.height(tx - 30.0, z), rs.terrain.height(tx + 30.0, z)])
	else:
		if OS.get_cmdline_user_args().has("unlinked"):
			root.get_node("Sync").intervals().api_key = ""   # render only; the saved key is untouched
			root.get_node("Sync").calendar.preview = true
		if mode == "calendar":
			# Fake intervals.icu planned workouts so the home screen shows its day sections.
			var sync: Node = root.get_node("Sync")
			if not sync.intervals().is_configured():
				sync.intervals().api_key = "preview"
			var t: String = IntervalsCalendar.today()
			var z := "res://workouts/cadence_today.zwo"
			var rows: Array[Dictionary] = [
				{"id": "1", "date": t, "name": "Today", "type": "Ride", "path": z},
				{"id": "2", "date": IntervalsCalendar.date_offset(t, 1), "name": "Tomorrow", "type": "Ride", "path": z},
				{"id": "3", "date": IntervalsCalendar.date_offset(t, 3), "name": "Later", "type": "Ride", "path": z},
				{"id": "4", "date": IntervalsCalendar.date_offset(t, 3), "name": "Later 2", "type": "Ride", "path": z},
			]
			sync.calendar.set_preview(rows)
		scene = load(scene_path).instantiate()
		root.add_child(scene)
		current_scene = scene   # as in the app, where App answers menu requests through it
		if mode == "" or mode == "plain":
			for i in 420:   # let the home intro play out (the page arrives at 2.6 s) and the tiles cascade in
				await process_frame
		if mode == "sheet":
			await process_frame
			var sheet_path := "res://workouts/cadence_today.zwo"
			for a in OS.get_cmdline_user_args():
				if a.begins_with("workout="):
					sheet_path = a.trim_prefix("workout=")
			scene.get_node("WorkoutSheet").open(ZwoParser.parse_file(sheet_path))
			for i in 30:
				await process_frame
			if OS.get_cmdline_user_args().has("scenes"):
				# "chosen=<scene>": the picker with that scene as the saved choice.
				for a in OS.get_cmdline_user_args():
					if a.begins_with("chosen="):
						root.get_node("App").scene_preset = a.trim_prefix("chosen=")
						root.get_node("App").ride_route_path = ""
				scene.get_node("WorkoutSheet").choose_scene(false)
				# "tab=1": the Routes list.
				for a in OS.get_cmdline_user_args():
					if a.begins_with("tab="):
						for b in scene.get_node("WorkoutSheet").find_children("*", "Button", true, false):
							if (b as Button).text.to_lower() == ["scenes", "routes"][int(a.trim_prefix("tab="))]:
								(b as Button).pressed.emit()
				for i in 30:
					await process_frame
		if OS.get_cmdline_user_args().has("unlinked"):
			root.get_node("Sync").intervals().api_key = ""   # render only; the saved key is untouched
			root.get_node("Sync").calendar.preview = true
		if mode == "calendar":
			for i in 110:
				await process_frame
		if mode == "update":
			# Wait for the GitHub answer (pass `version=0.0.1` to see the current release as an update).
			var updates: Node = root.get_node("Updates")
			for i in 300:
				await process_frame
				if updates.last_check > 0 or updates.last_error != "":
					break
			print("[dbg] update available %s (%s)" % [updates.update_available(), updates.last_error])
			for a in OS.get_cmdline_user_args():
				if a.begins_with("notes="):      # notes=<file>: show these release notes instead (long-notes layout)
					updates.latest.notes = FileAccess.get_file_as_string(a.trim_prefix("notes="))
		if mode == "about":
			# What macOS sends from the app menu's "About Groove".
			await process_frame
			notification(NOTIFICATION_WM_ABOUT)
			for i in 40:
				await process_frame
		if mode in ["settings", "devices", "rides", "licenses", "update"]:
			await process_frame
			var t0 := Time.get_ticks_usec()
			scene.call("open_" + mode)
			print("[dbg] open_%s took %.0f ms (look %s)" % [mode, (Time.get_ticks_usec() - t0) / 1000.0, root.get_node("App").look_mode])
			for i in 30:
				await process_frame
			if mode == "settings" and OS.get_cmdline_user_args().has("look"):
				scene.find_child("SettingsPanel", true, false).show_page(1)
			if mode == "rides" and OS.get_cmdline_user_args().has("detail"):
				var rides: Array = root.get_node("App").list_rides()
				print("[dbg] rides %d, sheet visible %s" % [rides.size(), scene.get_node("SideSheet").visible])
				if not rides.is_empty():
					# Loaded at run time: this script compiles before the autoloads RidesPanel refers to exist.
					load("res://ui/panels/rides_panel.gd").open_ride(scene.get_node("SideSheet"), rides[0])
					print("[dbg] detail opened, sheet visible %s" % scene.get_node("SideSheet").visible)
			for i in 40:
				await process_frame
	if ride:
		await process_frame
		var runner: WorkoutRunner = scene.get_node("WorkoutRunner")
		runner.time_scale = 60.0
		var rs: RideScene = scene.get_node("RideScene")
		rs.time_scale = 60.0
		if OS.get_cmdline_user_args().has("voicetest"):
			# Coach voice spike: real time; after a warm-up, 5 s silent then 5 s speaking, four times.
			runner.time_scale = 1.0
			rs.time_scale = 1.0
			runner.toggle_pause()
			var voice: CoachVoice = scene.get_node("CoachVoice")
			for f in 600:
				await process_frame
			var lines := ["Rep 2 — strong and smooth, full recovery earns the next one.", "Three minutes at 263 watts. Hold 95 rpm and breathe.", "Wednesday = Zwift intensity. Easy build to open the legs.", "Last rep. Empty the tank, then spin it out."]
			for line in lines:
				var quiet: Array[float] = []
				for f in 300:
					await process_frame
					quiet.append(get_root().get_process_delta_time() * 1000.0)
				voice.say(line)
				var talk: Array[float] = []
				for f in 300:
					await process_frame
					talk.append(get_root().get_process_delta_time() * 1000.0)
				print("[voicetest] silent %s   speaking %s" % [CoachVoice._stats(quiet), CoachVoice._stats(talk)])
		if OS.get_cmdline_user_args().has("simstart"):
			# Bob's flow: the simulator has reported before Start is pressed; real time.
			runner.time_scale = 1.0
			rs.time_scale = 1.0
			devices.trainer.step(1.0)
			runner.toggle_pause()
			print("[dbg] after start: state %s auto %s" % [runner.state, runner.auto_paused])
			for i in 5:
				for f in 60:
					await process_frame
				print("[dbg] t+%ds state %s auto %s elapsed %.1f last power %d" % [i + 1, runner.state, runner.auto_paused, runner.elapsed, runner._last_power])
		else:
			runner.start()
		# "climb": run into the first hard rep (~10.5 min in) so the grade shows.
		var frames := 640 if OS.get_cmdline_user_args().has("climb") else 60
		for a in OS.get_cmdline_user_args():
			if a.begins_with("frames="):
				frames = int(a.trim_prefix("frames="))
		for i in frames:
			await process_frame
		rs.time_scale = 1.0
		if OS.get_cmdline_user_args().has("coach"):
			scene.find_child("CoachDialog", true, false).say("Rep 2 — strong and smooth, full recovery earns the next one.")
			for i in 90:
				await process_frame
		# One trainer tick so power/cadence labels are populated.
		if devices.trainer is SimulatedTrainer:
			devices.trainer.step(1.0)
			devices.trainer.step(1.0)
		if devices.heart_rate is SimulatedHeartRate:
			devices.heart_rate.step(1.0)
		# The recorder must be hearing the devices, or rides save as zeros.
		print("[dbg] recorder hears %s" % str(scene.get_node("RideRecorder").live_values()))
	# "scroll": the screen's first scroll area scrolled to the bottom (home: the Routes section).
	if OS.get_cmdline_user_args().has("scroll"):
		var sc := scene.find_children("*", "ScrollContainer", true, false)
		if not sc.is_empty():
			for i in 90:
				await process_frame          # the cards cascade in first
			(sc[0] as ScrollContainer).scroll_vertical = 100000
	# "pick": open the first library workout's scene picker (home), scrolled to its end.
	if OS.get_cmdline_user_args().has("pick") and scene.has_node("WorkoutSheet"):
		var ws: Node = scene.get_node("WorkoutSheet")
		ws.open(WorkoutLoader.load_file("res://workouts/endurance_60.zwo", 250))
		ws.choose_scene(false)
		for i in 40:
			await process_frame
		for sc2 in ws.find_children("*", "ScrollContainer", true, false):
			(sc2 as ScrollContainer).scroll_vertical = 100000
		for i in 10:
			await process_frame
	# "route=<path>": open that route's sheet (home).
	for a in OS.get_cmdline_user_args():
		if a.begins_with("route=") and scene.has_node("RouteSheet"):
			scene.get_node("RouteSheet").open(a.trim_prefix("route="))
			for i in 30:
				await process_frame
	for i in 5:
		await process_frame
	var img := root.get_viewport().get_texture().get_image()
	if fake:
		# Do not leave the synthetic ride in the real library.
		DirAccess.remove_absolute(ProjectSettings.globalize_path(fake.journal_path()))
		DirAccess.remove_absolute(ProjectSettings.globalize_path(fake.fit_path()))
	var abs := ProjectSettings.globalize_path(out_path) if out_path.begins_with("res://") else out_path
	var err := img.save_png(abs)
	print("screenshot %s -> %s" % [scene_path, abs if err == OK else error_string(err)])
	quit(0 if err == OK else 1)


## A finished 20-minute ride with 3-minute hard reps, dated so it sorts first.
func _fake_ride() -> RideRecorder:
	var rec := RideRecorder.new()
	rec.name = "RideRecorder"
	root.add_child(rec)
	var start := int(Time.get_unix_time_from_system())
	rec.begin("Cadence: Corner Exit", 250, start)
	for i in 1200:
		var hard := (i / 60) % 3 == 1
		rec.on_power((265 if hard else 125) + (i % 9) - 4)
		rec.on_cadence(95 if hard else 85)
		rec.on_heart_rate((160 if hard else 128) + (i % 4))
		rec.on_speed(34.0 if hard else 24.0)
		rec.record_sample(float(i), start + i)
	rec.finish(true, start + 1200)
	var metrics := RideMetrics.compute(rec.samples, 250)
	var f := FileAccess.open(rec.fit_path(), FileAccess.WRITE)
	f.store_buffer(FitEncoder.encode(rec.meta, rec.samples, metrics, true))
	f.close()
	return rec
