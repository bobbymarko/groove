extends Control
## Ride screen, milestone 1: text HUD over nothing. Wires the WorkoutRunner to
## the active trainer and shows what is happening. The 3D scene slots in
## underneath this in milestone 4.

const MESSAGE_SECONDS := 8.0

var _runner: WorkoutRunner
var _recorder: RideRecorder
var _scene: RideScene
var _trainer: Trainer
var _hr: HeartRateSensor

var _power_samples: Array[int] = []
var _actual_power := 0
var _cadence := 0
var _cadence_target := 0          # rpm the current block asks for, 0 for none
var _block_rpm_l: Label           # "AT 95 RPM" in the current-block box
var _bpm := 0
var _message_until := 0.0
var _total_kj := 0.0
var _last_sample_time := -1.0    ## the last whole second counted, as the recorder counts them: one at 0:00, none on the final tick

# UI
var _title: Label
var _clock: Label
var _segment: Label
var _countdown: Label
var _target: Label
var _power: Label
var _cadence_l: Label
var _hr_l: Label
var _grade_l: Label
var _fps_l: Label
var _fps_clock := 1.0             ## s since the fps readout was last written
var _shot_task := -1              ## the worker writing the effort screenshot's file
var _bias_l: Label
var _erg_l: Button                 # toggles ERG; reads "ERG on" / "ERG off"
var _message: Label
var _state_l: Label
var _graph: WorkoutGraph
var _free := false                 ## a free ride on a route (R41): the trainer follows the real grade
var _route_profile: RouteProfile   ## replaces the workout groove in a free ride
var _map: RouteMap                 ## the route from above, top right, on any route
var _sent_grade := NAN
var _grade_clock := 0.0
var _hud_parts: Array[CanvasItem] = []   ## everything H hides: panels, coach, groove, fps
var _hud_hidden := false
var _start_btn: Button
var _conn_l: Label
var _tuning: TuningPanel
# New HUD pieces
var _finish_l: Label
var _overall_bar: ProgressBar
var _overall_bar2: ProgressBar
var _seg_bar: ProgressBar
var _speed_l: Label
var _dist_l: Label
var _elev_l: Label
var _kj_l: Label
var _reps_l: Label
var _rows_scroll: ScrollContainer
const MAX_VISIBLE_BLOCKS := 6
var _reps_icon: Control
var _kills_icon: Control
var _kills_l: Label
var _prev_segment_kind := WorkoutSegment.Kind.STEADY
var _block_name_l: Label
var _block_dur_l: Label
var _rows: Array[PanelContainer] = []
var _groups: Array[Dictionary] = []      # {first, last, ...} segment index ranges
var _start_distance := -1.0
var _shown_speed := 0.0         ## what the speed readout last said, m/s
## What the readouts that change about once a second last said, so their words
## are made again only when the number does (_on_tick runs every frame).
var _said_grade := 1 << 30      ## whole per cent, negative downhill
var _said_elapsed := -1         ## s
var _said_seg_left := -1        ## s
var _seg_left_text := ""
var _said_left := -1            ## s
var _left_text := ""
var _left_parts: Array[String] = []   ## the Groove HUD's "20:38 left"
var _said_climb := -1           ## in the rider's unit
var _said_kj := -1
var _said_togo := 1 << 30       ## a free ride's distance to go, in tenths of the rider's unit
var _togo_text := ""
var _togo_label := ""           ## the same with its unit
var _said_ahead := 1 << 30      ## a free ride's grade ahead, whole per cent
var _ahead_text := ""
var _ahead_parts: Array[String] = []
var _speed_parts: Array[String] = []  ## a free ride's "32 km/h" for the Groove HUD
var _elev_gain := 0.0
var _last_h := NAN
var _controls: HBoxContainer
var _view_btn: Button                ## which camera, in the realistic look
var _coach: CoachDialog
var _voice: CoachVoice               ## reads the coach's notes aloud (spike: when the Phonon extension is installed)
var _hud_root: MarginContainer
var _groove: GrooveHud               ## the Groove HUD (the default); null with the Zwift-style panels
const GROOVE_HEIGHT := 84.0          # the plan strip along the bottom edge
const WHO_TOP := 230.0                # the group ride's list of riders, left, under the clock
const MAP_SIZE := 250.0               # the route map, top right
const COACH_BAND_ABOVE := 72.0       # room for the controls bar between the coach and the groove
const COACH_BAND := 200.0            # the band the coach dialog is centred in
var _fade: ColorRect                 # covers the world at start, fades away
var _intro_panels: Array[Control] = []   # top panels that slide in after the world
var _effort_shot_done := false
var _hardest_index := -1
var _controls_idle := 0.0
const CONTROLS_HIDE_AFTER := 3.0
var _side: SideSheet                 # Devices, openable mid-ride (R34)
const PAUSE_NOTE_START := "Start pedalling when you're ready."
const PAUSE_NOTE := "Paused. Pedal to carry on."


func _ready() -> void:
	HudStyle.ride = true   # the HUD's sizes are exact; the menus scale theirs up
	_build_ui()
	_runner = WorkoutRunner.new()
	_runner.name = "WorkoutRunner"
	add_child(_runner)
	_runner.ticked.connect(_on_tick)
	_runner.segment_changed.connect(_on_segment)
	_runner.target_changed.connect(_on_target)
	_runner.text_event.connect(_on_text)
	_runner.state_changed.connect(_on_state)
	_runner.erg_changed.connect(_on_erg)
	_runner.bias_changed.connect(func(b: int) -> void:
		_bias_l.text = "%d%%" % b
		if _groove:
			_groove.bias = b
			_groove.refresh())
	_runner.finished.connect(_on_finished)

	# The recorder must exist before devices are bound, or it never hears
	# power, cadence or heart rate (every ride before 2026-09-04 recorded zeros).
	_recorder = RideRecorder.new()
	_recorder.name = "RideRecorder"
	add_child(_recorder)
	_recorder.attach_runner(_runner)
	_recorder.speed_fn = func() -> float: return _scene.physics.speed * 3.6 if _scene != null else 0.0
	if App.route != null:
		var r := App.route
		var made := r.land is CourseLand   # a made course sits in the open Pacific (Course.ORIGIN), as Zwift's worlds do
		_recorder.position_fn = func() -> Dictionary:
			var d := clampf(_scene.distance - _scene.route_start, 0.0, r.length)
			var ll := r.latlon_at(d)
			var pos := {"lat": snappedf(ll.x, 0.0000001), "lon": snappedf(wrapf(ll.y, -180.0, 180.0), 0.0000001), "alt": snappedf(r.ele_at(d), 0.1)}
			if not made:   # on a course the distance stays the speed's, so a skip is not counted as ridden
				pos["d"] = snappedf(d, 0.1)
			return pos

	_bind_trainer(Devices.trainer)
	_bind_heart_rate(Devices.heart_rate)
	Devices.trainer_changed.connect(_bind_trainer)
	Devices.heart_rate_sensor_changed.connect(_bind_heart_rate)
	_refresh_connection()
	_runner.state_changed.connect(func(st: WorkoutRunner.State) -> void:
		if st == WorkoutRunner.State.RUNNING and _recorder.ride_id == "" and not App.dry_run:
			_recorder.begin(App.workout.name, App.ftp))
	_runner.load_workout(App.workout, App.ftp)
	# The segment with the highest target gets a screenshot at its midpoint.
	var best := -1.0
	for i in App.workout.segments.size():
		var seg := App.workout.segments[i]
		if seg.has_target() and seg.peak() > best:
			best = seg.peak()
			_hardest_index = i
	_title.text = App.workout.name
	_graph.set_workout(App.workout)
	if App.route != null and App.route_free:
		_setup_free_ride()
	if App.route != null:
		_setup_map()
	if _scene.horde:
		_kills_icon.visible = true
		_kills_l.visible = true
		_scene.horde.hit.connect(func(k: int) -> void: _kills_l.text = str(k))
		_scene.horde.picked_up.connect(func(t: int) -> void:
			_coach.say("You found a %s. Zombies, meet the %s." % [Weapon.name_for(t), Weapon.name_for(t)]))
	_intro()
	_on_tick(_runner.snapshot())


## Start of a ride: the world fades in from black, then the HUD arrives, the
## top panels sliding down as they appear. Skipped for tooling renders.
func _intro() -> void:
	if App.dry_run:
		_fade.visible = false
		return
	_hud_root.modulate.a = 0.0
	if _groove:
		_groove.modulate.a = 0.0
		create_tween().tween_property(_groove, "modulate:a", 1.0, 0.6).set_delay(1.4).set_ease(Tween.EASE_OUT)
	for p in _intro_panels:
		p.position.y -= 28.0
	var tw := create_tween()
	tw.tween_property(_fade, "color:a", 0.0, 1.4).set_ease(Tween.EASE_IN_OUT).set_trans(Tween.TRANS_SINE)
	tw.tween_callback(func() -> void: _fade.visible = false)
	tw.tween_property(_hud_root, "modulate:a", 1.0, 0.45).set_ease(Tween.EASE_OUT)
	if _intro_panels.is_empty():
		return                       # no top panels in this look: a tween with nothing in it is an error
	var slide := create_tween().set_parallel(true)
	for i in _intro_panels.size():
		slide.tween_property(_intro_panels[i], "position:y", _intro_panels[i].position.y + 28.0, 0.5) \
			.set_delay(1.4 + 0.12 * i).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)


func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion or event is InputEventMouseButton:
		_controls_idle = 0.0


func _process(delta: float) -> void:
	_controls_idle += delta
	if _scene.others:
		# Paused, our legs are still here, so they are for the others too, pedalling or not.
		Group.report(_scene.distance, _scene.physics.speed if _scene.riding else 0.0, 0.0 if _scene.paused else float(_cadence), _scene.riding)
	if _scene.paused and _scene.physics.speed != _shown_speed:   # no ticks now, but the bike is still rolling to a stop
		_show_trip()
		if _free and _groove:
			_groove.remain_parts = [_speed_l.text, App.speed_unit().to_lower()]
			_groove.refresh()
	if _map:
		_map.set_at(clampf(_scene.distance - _scene.route_start, 0.0, App.route.length))
	var show := _controls_idle < CONTROLS_HIDE_AFTER or _runner.state != WorkoutRunner.State.RUNNING or _tuning.visible or _side.is_open()
	_controls.modulate.a = move_toward(_controls.modulate.a, 1.0 if show else 0.0, delta * 4.0)
	_controls.mouse_filter = Control.MOUSE_FILTER_STOP if _controls.modulate.a > 0.05 else Control.MOUSE_FILTER_IGNORE
	_fps_clock += delta
	if _fps_l.visible and _fps_clock >= 0.25:      # live while paused too, so a view can be compared standing still
		_fps_clock = 0.0             # four times a second: new words every frame are shaped every frame, and too quick to read
		var fps := "%d fps  %.1f ms" % [Engine.get_frames_per_second(), Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0]
		if _scene.real:   # what the frame time is buying: the render scale (the automatic render scale moves it)
			fps += "    %d%%" % roundi(_scene.real.render_scale() * 100.0)
		_fps_l.text = fps


func _unhandled_key_input(event: InputEvent) -> void:
	if not event.is_pressed() or event.is_echo():
		return
	if _side.is_open():
		return   # the sheet owns the keyboard (Escape closes it, never the ride)
	if event.keycode == KEY_F and not (OS.is_debug_build() or App.dry_run):
		return   # fast-forward is for development (docs/dev-setup.md): in a release a stray F ran the ride and its recording at 20x
	match event.keycode:
		KEY_SPACE: _runner.toggle_pause()
		KEY_D: open_devices()
		KEY_S: _skip()
		KEY_RIGHT: _scene.camera.orbit = wrapf(_scene.camera.orbit + deg_to_rad(15.0), -PI, PI)
		KEY_LEFT: _scene.camera.orbit = wrapf(_scene.camera.orbit - deg_to_rad(15.0), -PI, PI)
		KEY_0:
			_scene.camera.orbit = 0.0
			_scene.camera.look_forward()
		KEY_P: _runner.toggle_pause()
		KEY_UP, KEY_EQUAL, KEY_PLUS, KEY_KP_ADD: _runner.adjust_bias(5 if event.shift_pressed else 1)
		KEY_DOWN, KEY_MINUS, KEY_KP_SUBTRACT: _runner.adjust_bias(-5 if event.shift_pressed else -1)
		KEY_E: _runner.set_erg(not _runner.erg_enabled)
		KEY_ESCAPE: _runner.end_early()
		KEY_H: toggle_hud()
		KEY_V: next_view()
		KEY_F:
			_runner.time_scale = 1.0 if _runner.time_scale > 1.0 else 20.0  # dev: fast-forward
			_scene.time_scale = _runner.time_scale
		KEY_T: _tuning.visible = not _tuning.visible


func _bind_trainer(t: Trainer) -> void:
	_trainer = t
	# The simulator has no pedals to stop: auto-pause is for real trainers only.
	_runner.auto_pause = App.auto_pause and not (t is SimulatedTrainer)
	if t == null:
		_on_trainer_lost()
		_refresh_connection()
		return
	t.power_changed.connect(_on_power)
	t.cadence_changed.connect(_on_cadence)
	_recorder.attach_trainer(t)
	t.connected.connect(_on_trainer_connected)
	t.disconnected.connect(_refresh_connection)
	t.disconnected.connect(_on_trainer_lost)
	t.status_changed.connect(func(_s: String) -> void: _refresh_connection())
	_on_trainer_connected()


func _bind_heart_rate(h: HeartRateSensor) -> void:
	_hr = h
	if h == null:
		_on_heart_rate_lost()
		_refresh_connection()
		return
	h.heart_rate_changed.connect(_on_bpm)
	_recorder.attach_heart_rate(h)
	h.connected.connect(_refresh_connection)
	h.disconnected.connect(_refresh_connection)
	h.disconnected.connect(_on_heart_rate_lost)
	_refresh_connection()


## The trainer dropped out or was taken away. Its last reading must not ride
## on: 250 W stayed on the HUD, moved the bike and went into the recording until
## it came back. At zero, auto-pause stops the ride as it does for still legs.
func _on_trainer_lost() -> void:
	_recorder.on_power(0)
	_recorder.on_cadence(0)
	_recorder.on_speed(0.0)
	if _actual_power == 0 and _cadence == 0:
		return               # nothing read yet (the HUD keeps its dashes), or at rest already
	_on_power(0)
	_on_cadence(0)


## The same for a strap whose battery died: no heart rate, not the last one for the rest of the ride.
func _on_heart_rate_lost() -> void:
	_recorder.on_heart_rate(0)
	if _bpm != 0:
		_on_bpm(0)


func _on_power(w: int) -> void:
	_actual_power = w
	_power.text = "%d" % w
	_runner.report_power(w)
	if _groove:
		_groove.power = w
		_groove.refresh()


func _on_cadence(c: int) -> void:
	_cadence = c
	_cadence_l.text = "%d" % c
	_cadence_l.add_theme_color_override("font_color", HudStyle.cadence_color(c, _cadence_target))
	if _groove:
		_groove.cadence = c
		_groove.cadence_color = HudStyle.cadence_color(c, _cadence_target)
		_groove.refresh()


func _on_bpm(b: int) -> void:
	_bpm = b
	_hr_l.text = ("%d" % b) if b > 0 else "—"   # 0 is a strap that dropped out: no reading, as before one connects
	if _groove:
		_groove.heart = b
		_groove.refresh()


## A trainer that (re)connects mid-ride gets the current target straight away.
func _on_trainer_connected() -> void:
	if _free:
		_sent_grade = NAN       # send the grade again on the next tick
		_refresh_connection()
		return
	if _trainer != null and _trainer.is_device_connected() and _runner != null and _runner.current_index >= 0:
		if _runner.erg_enabled and _runner.current_target > 0:
			_trainer.set_target_power(_runner.current_target)
		elif not _runner.erg_enabled:
			_trainer.set_resistance(0.35)
	_refresh_connection()


func _refresh_connection() -> void:
	var problems: Array[String] = []
	if _trainer == null:
		problems.append("No trainer")
	elif not is_instance_valid(_trainer):
		problems.append("Trainer changed")
	elif not _trainer.is_device_connected():
		problems.append("%s disconnected, reconnecting…" % _trainer.display_name())
	if _hr != null and not _hr.is_device_connected():
		problems.append("%s disconnected, reconnecting…" % _hr.display_name())
	_conn_l.text = "      ".join(problems) + ("   Open Devices" if not problems.is_empty() else "")
	_conn_l.visible = not problems.is_empty()


# --- runner events -----------------------------------------------------------

func _on_tick(snap: Dictionary) -> void:
	_scene.riding = snap.state == WorkoutRunner.State.RUNNING
	_scene.power = float(_actual_power)
	_scene.cadence = float(_cadence)
	var g := _scene.current_grade()
	var grade := int(round(absf(g))) * (-1 if g < -0.5 else 1)
	if grade != _said_grade:
		_said_grade = grade
		_grade_l.text = "%s%d%%" % ["-" if grade < 0 else "", absi(grade)]
	var elapsed := int(ceil(snap.elapsed))
	if elapsed != _said_elapsed:
		_said_elapsed = elapsed
		_clock.text = _fmt(elapsed)
	var seg_left := int(ceil(snap.segment_remaining))
	if seg_left != _said_seg_left:
		_said_seg_left = seg_left
		_seg_left_text = _fmt(seg_left)
	var left := int(ceil(snap.remaining))
	if left != _said_left:
		_said_left = left
		_left_text = _fmt(left)
		_left_parts = [_left_text, "left"]
	if not _free:                    # (a free ride says the distance to go in these two: _free_ride_tick)
		_countdown.text = _seg_left_text
		_finish_l.text = _left_text
	var frac: float = float(snap.elapsed) / maxf(float(snap.total), 1.0)
	_overall_bar.value = frac
	_overall_bar2.value = frac
	var seg := _runner.current_segment()
	_seg_bar.value = (snap.segment_elapsed / maxf(seg.duration, 1.0)) if seg else 0.0
	_graph.set_progress(snap.elapsed, snap.bias)
	if _groove:
		if not _free:                # (a free ride's own two go in below: writing these first redrew the HUD every frame)
			_groove.countdown = _seg_left_text if snap.segment_index >= 0 else ""
			_groove.remain_parts = _left_parts
		_groove.bias = snap.bias
		_groove.refresh()
	if _free:
		_free_ride_tick(snap)
	if not _effort_shot_done and snap.segment_index == _hardest_index and seg and snap.segment_elapsed >= seg.duration * 0.5:
		_effort_shot_done = true
		_capture_screenshot("effort")
	# Trip numbers from the scene: speed, distance ridden, climbing.
	_show_trip()
	var h := _scene.trail.h_at(_scene.distance)
	if not is_nan(_last_h) and snap.state == WorkoutRunner.State.RUNNING and h > _last_h:
		_elev_gain += h - _last_h
	_last_h = h
	var climbed := int(App.climb(_elev_gain))     # feet for a rider on miles
	if climbed != _said_climb:
		_said_climb = climbed
		_elev_l.text = "%d" % climbed
	if int(_total_kj) != _said_kj:
		_said_kj = int(_total_kj)
		_kj_l.text = "%d" % _said_kj
	# One-second bookkeeping for the summary: the recorder's own seconds, so the
	# average said here is the summary's (the tick that ends the workout is not one more).
	if snap.state == WorkoutRunner.State.RUNNING and float(snap.remaining) > 0.0 and floorf(snap.elapsed) != _last_sample_time:
		_last_sample_time = floorf(snap.elapsed)
		_power_samples.append(_actual_power)
		_total_kj += _actual_power / 1000.0
		_graph.add_heart_rate(snap.elapsed, _bpm)
		_graph.add_power(snap.elapsed, _actual_power / maxf(float(App.ftp), 1.0))


## Speed and distance ridden, from the scene.
func _show_trip() -> void:
	_shown_speed = _scene.physics.speed
	_speed_l.text = App.speed_text(_shown_speed)
	if _start_distance < 0.0:
		_start_distance = _scene.distance
	_dist_l.text = App.distance_text(_scene.distance - _start_distance)


func _on_segment(i: int, s: WorkoutSegment) -> void:
	# Apocalypse: finishing a hard rep earns the next weapon, dropped on the trail ahead.
	if _scene.horde and _prev_segment_kind == WorkoutSegment.Kind.INTERVAL_ON and s.kind != WorkoutSegment.Kind.INTERVAL_ON:
		_scene.horde.drop_pickup(_scene.distance)
	_prev_segment_kind = s.kind
	_block_name_l.text = HudStyle.caps(_block_title(s))
	_block_dur_l.text = HudStyle.caps("FOR %s" % HudStyle.duration(s.duration))
	_segment.text = s.label() + ("    %d rpm" % s.cadence if s.cadence > 0 else "")
	_cadence_target = s.cadence
	_block_rpm_l.text = HudStyle.caps("AT %d RPM" % s.cadence) if s.cadence > 0 else ""
	_block_rpm_l.visible = s.cadence > 0
	_cadence_l.add_theme_color_override("font_color", HudStyle.cadence_color(_cadence, _cadence_target))
	if _trainer is SimulatedTrainer:
		(_trainer as SimulatedTrainer).target_cadence = s.cadence
	for gi in _groups.size():
		var g := _groups[gi]
		var active: bool = i >= int(g.first) and i <= int(g.last)
		_style_row(_rows[gi], active)
		if active and _rows_scroll:
			_rows_scroll.ensure_control_visible.call_deferred(_rows[gi])
	_update_reps(i)
	if _groove:
		_groove_segment(i, s)


## The Groove HUD's left column for block i: its name in its zone's colour, and what comes next.
func _groove_segment(i: int, s: WorkoutSegment) -> void:
	var t := _block_title(s)
	_groove.block = t.substr(0, 1) + t.substr(1).to_lower()
	_groove.block_color = _readable(WorkoutColors.for_segment(s))
	_groove.target_rpm = s.cadence
	_groove.cadence_color = HudStyle.cadence_color(_cadence, _cadence_target)
	var next: Array[String] = []
	if i + 1 < App.workout.segments.size():
		var n := App.workout.segments[i + 1]
		next = ["Next", _fmt(n.duration)]
		if n.has_target():
			var lo := roundi(n.power_low * App.ftp)
			var hi := roundi(n.power_high * App.ftp)
			next.append(("%d W" % lo) if not n.is_ramp() else ("%d–%d W" % [lo, hi]))
	_groove.next_parts = next
	_groove.refresh()


## Zone colours as text on the dark gradient: the deep ones (recovery blue, VO2 red) lifted until they read.
static func _readable(c: Color) -> Color:
	return c.lightened(clampf(0.62 - c.get_luminance(), 0.0, 0.45))


func _block_title(s: WorkoutSegment) -> String:
	match s.kind:
		WorkoutSegment.Kind.WARMUP: return "WARM UP"
		WorkoutSegment.Kind.COOLDOWN: return "COOL DOWN"
		WorkoutSegment.Kind.STEADY: return "STEADY"
		WorkoutSegment.Kind.RAMP: return "RAMP"
		WorkoutSegment.Kind.INTERVAL_ON: return "REP %d OF %d" % [s.rep, s.rep_count]
		WorkoutSegment.Kind.INTERVAL_OFF: return "RECOVER"
		WorkoutSegment.Kind.FREE_RIDE: return "FREE RIDE"
		WorkoutSegment.Kind.MAX_EFFORT: return "MAX EFFORT"
	return "RIDE"


func _update_reps(current_index: int) -> void:
	var total := 0
	var done := 0
	for i in App.workout.segments.size():
		var seg := App.workout.segments[i]
		if seg.kind == WorkoutSegment.Kind.INTERVAL_ON:
			total += 1
			if i < current_index:
				done += 1
	_reps_l.text = "%d/%d" % [done, total] if total > 0 else ""
	_reps_icon.visible = total > 0


func _on_target(w: int) -> void:
	_scene.effort = float(w) / maxf(float(App.ftp), 1.0)
	_target.text = ("%dw" % w) if w > 0 else "free"
	if _groove:
		_groove.target = w if not _free else 0
		_groove.refresh()
	if _free:
		return              # the route's grade drives the trainer, not targets
	if _trainer and _runner.erg_enabled and w > 0:
		_trainer.set_target_power(w)
	elif _trainer and w == 0:
		_trainer.set_resistance(0.3)


func _on_text(msg: String) -> void:
	_coach.say(msg)
	_voice.say(msg)


func _on_state(s: WorkoutRunner.State) -> void:
	_scene.paused = s == WorkoutRunner.State.PAUSED
	_state_l.text = "" if s == WorkoutRunner.State.RUNNING else WorkoutRunner.State.keys()[s].capitalize()
	if s == WorkoutRunner.State.PAUSED and _runner.auto_paused \
			or s == WorkoutRunner.State.READY and _runner.auto_pause:   # it starts by itself (R38)
		_coach.say(PAUSE_NOTE_START if _runner.elapsed < 0.5 else PAUSE_NOTE, 0.0)
	elif s == WorkoutRunner.State.RUNNING and _coach.label.text in [PAUSE_NOTE_START, PAUSE_NOTE]:
		_coach.dismiss()
	_start_btn.text = {
		WorkoutRunner.State.READY: "Start",
		WorkoutRunner.State.RUNNING: "Pause",
		WorkoutRunner.State.PAUSED: "Resume",
	}.get(s, "Done")
	if not HudStyle.glass:
		_start_btn.text = _start_btn.text.to_upper()


func _on_erg(enabled: bool) -> void:
	_erg_l.text = ("ERG on" if enabled else "ERG off") if HudStyle.glass else ("ERG ON" if enabled else "ERG OFF")
	if _free:
		return
	if _trainer:
		if enabled:
			if _runner.current_target > 0:   # none (a free block, or not started): ERG at 0 W would drop the trainer to its floor
				_trainer.set_target_power(_runner.current_target)
		else:
			_trainer.set_resistance(0.35)


func _on_finished(completed: bool) -> void:
	if _trainer:
		_trainer.set_target_power(0)
	if _recorder.ride_id != "":
		_recorder.finish(completed)
		await _capture_screenshot("finish")
		_finalize_ride()
	var avg := 0
	if _power_samples.size() > 0:
		var sum := 0
		for p in _power_samples:
			sum += p
		avg = int(float(sum) / _power_samples.size())
	_coach.say("%s    avg %d W    %d kJ" % [
		"Workout complete" if completed else "Ended early", avg, int(_total_kj)], 0.0)
	_start_btn.disabled = true
	_block_name_l.text = HudStyle.caps("DONE")
	_block_dur_l.text = ""
	if _groove:
		_groove.block = "Done"
		_groove.block_color = HudStyle.TEXT
		_groove.countdown = ""
		_groove.next_parts = []
		_groove.target = 0
		_groove.refresh()


## Skip to the next block. On a course made for the workout the rider jumps
## ahead too, to where the plan has them then, so the climbs still meet the
## intervals (never back: a rider ahead of the plan stays ahead).
func _skip() -> void:
	_runner.skip_segment()
	if App.route == null or not (App.route.land is CourseLand) or App.workout == null:
		return
	var d := Course.distance_at(App.route, App.workout, _runner.elapsed, float(App.ftp), App.weight_kg + App.BIKE_KG)
	var to := maxf(_scene.distance, _scene.route_start + d)
	if _start_distance >= 0.0:
		_start_distance += to - _scene.distance   # the jump is not ridden: it stays out of the distance shown
	_last_h = NAN                                 # and out of the climbing (the next tick would add the whole height skipped)
	_scene.distance = to


## The route map, top right under cadence and heart rate (R51).
func _setup_map() -> void:
	_map = RouteMap.new()
	_map.name = "RouteMap"
	_map.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_map.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_map.offset_right = -(GrooveHud.MARGIN - RouteMap.PAD)
	_map.offset_left = _map.offset_right - MAP_SIZE
	_map.offset_top = (190.0 if _groove else 36.0) - RouteMap.PAD
	_map.offset_bottom = _map.offset_top + MAP_SIZE
	add_child(_map)
	move_child(_map, _hud_root.get_index() + 1)
	_map.set_route(App.route)
	_hud_parts.append(_map)


## Free ride on a route: the route's profile replaces the workout groove, the
## block list and ERG give way, and the trip shows distance to go.
func _setup_free_ride() -> void:
	_free = true
	_graph.visible = false
	_route_profile = RouteProfile.new()
	_route_profile.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_route_profile.offset_top = -GROOVE_HEIGHT + 14.0
	_route_profile.offset_bottom = -4.0
	_route_profile.offset_left = 12.0
	_route_profile.offset_right = -12.0
	_route_profile.band_height = 8.0
	_route_profile.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_route_profile.set_route(App.route)
	_route_profile.set_progress(0.0)
	add_child(_route_profile)
	_hud_parts[_hud_parts.find(_graph)] = _route_profile
	_rows_scroll.visible = false
	_erg_l.visible = false
	_finish_l.text = "%s %s" % [App.distance_text(App.route.length), App.distance_unit().to_lower()]
	if _groove:
		_groove.block = "Free ride"
		_groove.block_color = HudStyle.TEXT
		_groove.target = 0


## Each tick of a free ride: where on the route, the grade for the trainer
## (scaled by the hill feel; sent when it moves 0.3 % or every 5 s), and the
## finish when the route is done.
func _free_ride_tick(snap: Dictionary) -> void:
	var d := clampf(_scene.distance - _scene.route_start, 0.0, App.route.length)
	_route_profile.set_progress(d)
	var frac := d / maxf(App.route.length, 1.0)
	_overall_bar.value = frac
	_overall_bar2.value = frac
	# The words change every tenth of a kilometre or mile, not every frame.
	var togo := roundi((App.route.length - d) / (1609.344 if App.imperial() else 1000.0) * 10.0)
	if togo != _said_togo:
		_said_togo = togo
		_togo_text = App.distance_text(App.route.length - d)
		_togo_label = "%s %s" % [_togo_text, App.distance_unit().to_lower()]
	_countdown.text = _togo_label
	_finish_l.text = _togo_label
	var ahead := App.route.grade_at(d + 200.0)
	var ahead_pc := int(round(absf(ahead))) * (-1 if ahead < -0.5 else 1)
	if ahead_pc != _said_ahead:
		_said_ahead = ahead_pc
		_ahead_text = "%s%d%% ahead" % ["−" if ahead_pc < 0 else "", absi(ahead_pc)]
		_ahead_parts = [_ahead_text]
	_block_dur_l.text = _ahead_text
	if _groove:   # free ride: distance to go, the grade ahead, your speed
		_groove.next_parts = _ahead_parts
		_groove.countdown = _togo_text
		_groove.countdown_unit = App.distance_unit().to_lower()
		var speed := App.speed_text(_scene.physics.speed)
		if _speed_parts.is_empty() or _speed_parts[0] != speed:
			_speed_parts = [speed, App.speed_unit().to_lower()]
		_groove.remain_parts = _speed_parts
		_groove.refresh()
	_grade_clock += get_process_delta_time()
	if _trainer and _trainer.is_device_connected():
		var g := _scene.trail.grade_at(_scene.distance) * App.route_difficulty
		if is_nan(_sent_grade) or absf(g - _sent_grade) >= 0.3 or _grade_clock > 5.0:
			_trainer.set_grade(g)
			_sent_grade = g
			_grade_clock = 0.0
	if d >= App.route.length - 0.5 and snap.state == WorkoutRunner.State.RUNNING:
		_runner.complete()


## V: first person, second (from in front, looking back at you), third (from behind), side, drone,
## orbit (drag to turn the camera round you, the wheel to zoom). In first person a drag looks round.
func next_view() -> void:
	if _scene.real == null:
		return                       # the pixel looks have the one view
	App.ride_view = App.RIDE_VIEWS[(App.RIDE_VIEWS.find(App.ride_view) + 1) % App.RIDE_VIEWS.size()]
	App.save_settings()
	_show_view(App.ride_view)


func _show_view(id: String) -> void:
	_scene.set_view(id)
	_view_btn.text = {"first": "1st person", "second": "2nd person", "third": "3rd person", "side": "Side", "drone": "Drone", "orbit": "Orbit"}[id]
	_view_btn.tooltip_text = {"orbit": "Drag to look round you, scroll to zoom", "first": "Drag to look round, double-click to look ahead"}.get(id, "")


## The orbit view is turned by dragging on the ride itself and zoomed with the wheel
## (or two fingers on a trackpad); the buttons over it keep their own clicks.
func _on_scene_input(event: InputEvent) -> void:
	if _scene.real == null or not _scene.view in ["orbit", "first"]:
		return
	var cam: HandheldCamera = _scene.camera
	if _scene.view == "first":
		# First person: drag to look round from your own eyes (down at your legs and what you ride),
		# a double click to look ahead again.
		if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
			cam.look_drag(event.relative)
		elif event is InputEventScreenDrag:
			cam.look_drag(event.relative)
		elif event is InputEventMouseButton and event.double_click and event.button_index == MOUSE_BUTTON_LEFT:
			cam.look_forward()
		return
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			cam.orbit_zoom(maxf(event.factor, 1.0))
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			cam.orbit_zoom(-maxf(event.factor, 1.0))
	elif event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
		cam.orbit_drag(event.relative)
	elif event is InputEventScreenDrag:
		cam.orbit_drag(event.relative)
	elif event is InputEventMagnifyGesture:
		cam.orbit_zoom((event.factor - 1.0) * 8.0)
	elif event is InputEventPanGesture:
		cam.orbit_zoom(-event.delta.y)


## H: hide every bit of the HUD to just look at the world; H again brings it back.
## (The Devices sheet and keyboard shortcuts keep working while it is hidden.)
func toggle_hud() -> void:
	_hud_hidden = not _hud_hidden
	_tuning.visible = false
	for part in _hud_parts:
		part.visible = not _hud_hidden and (part != _fps_l or App.show_fps)


## Save a clean scene screenshot (HUD hidden for one frame) beside the ride files.
func _capture_screenshot(tag: String) -> void:
	if _recorder == null or _recorder.ride_id == "":
		return
	# Every part H hides, not the panels alone: the groove, the map, the fps
	# readout and the gradient under them were all in the "clean" picture.
	var hidden: Array[CanvasItem] = []
	for part in _hud_parts:
		if part.visible:
			part.visible = false
			hidden.append(part)
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	for part in hidden:
		part.visible = not _hud_hidden      # (H may have been pressed in that frame)
	var path := RideRecorder.RIDES_DIR.path_join("%s-%s.png" % [_recorder.ride_id, tag])
	var abs_path := ProjectSettings.globalize_path(path)
	if tag == "finish" or _shot_task >= 0:
		img.save_png(abs_path)       # the ride is over, and the summary opens this file in a moment
		return
	# Mid-effort: packing a full window into a PNG takes long enough to see the
	# ride stop, so a worker does it (it has only the picture and the path).
	_shot_task = WorkerThreadPool.add_task(func() -> void: img.save_png(abs_path))


## Target as a fraction of FTP at a point `metres_ahead` up the trail, for the
## terrain generator: hard efforts become climbs, recoveries descents.
func _target_fraction_ahead(metres_ahead: float) -> Variant:
	if _runner == null or _runner.workout == null:
		return null
	# Predict arrival with a smoothed speed, and lead the profile so the grade
	# has already ramped when the interval begins (the ramp takes ~6 m).
	const LEAD_SECONDS := 4.0
	var speed := maxf(_scene.avg_speed, 3.0)
	var t := _runner.elapsed + metres_ahead / speed + LEAD_SECONDS
	if t >= _runner.workout.total_duration():
		return 0.6
	return _runner.workout.target_fraction_at(t)


## Encode the FIT file, queue the upload, and show the summary.
func _finalize_ride() -> void:
	var metrics := RideMetrics.compute(_recorder.samples, App.ftp)
	if _recorder.samples.size() > 0:
		var bytes := FitEncoder.encode(_recorder.meta, _recorder.samples, metrics, true)
		var f := FileAccess.open(_recorder.fit_path(), FileAccess.WRITE)
		if f:
			f.store_buffer(bytes)
			f.close()
	# Sharing is confirmed on the summary screen, never automatic.
	App.last_ride_journal = _recorder.journal_path()
	App.last_ride_spotted = _scene.wildlife.spotted.duplicate() if _scene and _scene.wildlife else {}
	App.prompt_upload = true
	_coach.say(_coach.label.text + "   → Summary", 0.0)
	# A method of this screen, so it is not called once the screen has gone:
	# Home pressed in this second and a half stays Home.
	get_tree().create_timer(1.5).timeout.connect(_to_summary)


func _to_summary() -> void:
	if is_inside_tree():
		App.go_to("res://ui/screens/summary_screen.tscn")


# --- UI ---------------------------------------------------------------------

func _fmt(seconds: float) -> String:
	var s := int(ceil(seconds))
	if s >= 3600:                    # past the hour: 1:15:00, not 75:00
		return "%d:%02d:%02d" % [s / 3600, s / 60 % 60, s % 60]
	return "%d:%02d" % [s / 60, s % 60]


func _build_ui() -> void:
	_scene = RideScene.new()
	_scene.gui_input.connect(_on_scene_input)
	_scene.name = "RideScene"
	_scene.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var shared := Group.joined() and App.route == null
	if shared:                       # a group ride (R52): the server's scenery, beside the others
		_scene.preset_override = Group.scene
		_scene.look_override = "real"
		_scene.distance = Group.start_distance(_scene.distance)
	add_child(_scene)
	if shared:
		_scene.others = OtherRiders.new(_scene, Group)
	_fade = ColorRect.new()
	_fade.color = Color(0.02, 0.02, 0.04, 1.0)
	_fade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_fade)
	if not shared:                   # hills from my own targets would be ground nobody else is on
		_scene.target_fraction_ahead = _target_fraction_ahead
	_tuning = TuningPanel.new()
	_tuning.scene = _scene
	_tuning.visible = false
	_tuning.set_anchors_preset(Control.PRESET_TOP_RIGHT)   # top right, 80 down (a position set here, out of the tree, put it a window's width off screen)
	_tuning.offset_left = -560.0
	_tuning.offset_right = -20.0
	_tuning.offset_top = 80.0
	_tuning.offset_bottom = 80.0
	_tuning.custom_minimum_size = Vector2(540, 0)
	_tuning.modulate = Color(1, 1, 1, 0.92)
	add_child(_tuning)
	_tuning.z_index = 10

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 18)
	margin.add_theme_constant_override("margin_bottom", 18 + int(GROOVE_HEIGHT))
	var ours := App.hud_style != "zwift"
	# Gradient under the HUD: the world fades to ink along the bottom edge.
	var fade := TextureRect.new()
	var grad := Gradient.new()
	grad.set_color(0, Color(HudStyle.INK, 0.0))
	grad.set_color(1, Color(HudStyle.INK, 0.96))
	if ours:   # Groove: warm black, eased like the top
		grad.offsets = PackedFloat32Array([0.0, 0.6, 1.0])
		grad.colors = PackedColorArray([Color(HudStyle.SCRIM, 0.0), Color(HudStyle.SCRIM, 0.55), Color(HudStyle.SCRIM, 0.9)])
	var gt := GradientTexture2D.new()
	gt.gradient = grad
	gt.fill_from = Vector2(0.0, 0.0)
	gt.fill_to = Vector2(0.0, 1.0)
	gt.width = 4
	gt.height = 64
	fade.texture = gt
	fade.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	fade.offset_top = -(GROOVE_HEIGHT + 130.0) if not ours else -252.0
	fade.offset_bottom = 0.0
	fade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	fade.stretch_mode = TextureRect.STRETCH_SCALE
	fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(fade)
	move_child(fade, margin.get_index())
	if ours:
		_groove = GrooveHud.new()
		_groove.name = "GrooveHud"
		add_child(_groove)
	add_child(margin)
	_hud_root = margin
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	margin.add_child(v)

	# ---- top area: workout panel anchored left, telemetry panel centred on the page ----
	var top := Control.new()
	top.custom_minimum_size.y = 300
	v.add_child(top)
	var left := _build_workout_panel(top)
	left.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	var tele := _build_telemetry_panel(top)
	_intro_panels = [left, tele]
	if ours:   # the panels stay built (the handlers write to them) but the Groove HUD shows instead
		left.visible = false
		tele.visible = false
		_intro_panels = []
	tele.set_anchors_preset(Control.PRESET_CENTER_TOP)
	tele.grow_horizontal = Control.GROW_DIRECTION_BOTH
	tele.grow_vertical = Control.GROW_DIRECTION_END
	tele.resized.connect(func() -> void: tele.position.x = (top.size.x - tele.size.x) * 0.5)
	top.resized.connect(func() -> void: tele.position.x = (top.size.x - tele.size.x) * 0.5)

	_conn_l = HudStyle.label(v, "", 18, 700, Color(1.0, 0.66, 0.57))
	# It sits over the scenery, below the HUD's gradient: its own dark pill keeps
	# it readable against snow, trees and sand.
	var conn_bg := StyleBoxFlat.new()
	conn_bg.bg_color = Color(HudStyle.SCRIM, 0.78)
	conn_bg.set_corner_radius_all(18)
	conn_bg.content_margin_left = 16.0
	conn_bg.content_margin_right = 16.0
	conn_bg.content_margin_top = 6.0
	conn_bg.content_margin_bottom = 6.0
	_conn_l.add_theme_stylebox_override("normal", conn_bg)
	_conn_l.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_conn_l.visible = false
	_conn_l.mouse_filter = Control.MOUSE_FILTER_STOP
	_conn_l.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_conn_l.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			open_devices())
	# A hidden legacy label that the runner handlers still write to.
	_segment = Label.new(); _segment.visible = false; v.add_child(_segment)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE   # the workout panel's footer hangs into this area
	v.add_child(spacer)

	# Coach notes: centred dialog with portrait (see CoachDialog). Added last so it draws on top.
	# Coach notes sit low, just above the controls and the groove strip, so the
	# action in the middle of the screen stays visible.
	var centre: Container = CenterContainer.new()
	centre.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	centre.offset_top = -(GROOVE_HEIGHT + COACH_BAND_ABOVE + COACH_BAND)
	centre.offset_bottom = -(GROOVE_HEIGHT + COACH_BAND_ABOVE)
	if ours:   # subtitles: the last line sits just above the controls, however many lines there are
		centre = VBoxContainer.new()
		centre.alignment = BoxContainer.ALIGNMENT_END
		centre.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
		centre.offset_top = -420.0
		centre.offset_bottom = -150.0
	centre.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(centre)
	_coach = CoachDialog.new()
	_coach.subtitle = ours
	_coach.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_coach.name = "CoachDialog"
	_coach.mouse_filter = Control.MOUSE_FILTER_IGNORE
	centre.add_child(_coach)
	_message = _coach.label
	_voice = CoachVoice.new()
	_voice.name = "CoachVoice"
	add_child(_voice)

	# ---- controls just above the plan graph: hidden while riding, shown when the mouse moves ----
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 8)
	v.add_child(bar)
	_controls = bar
	_controls.modulate.a = 0.0
	_start_btn = HudStyle.button(bar, "Start", 16, func(): _runner.toggle_pause(), "primary")
	HudStyle.button(bar, "Skip", 16, _skip)
	_erg_l = HudStyle.button(bar, "ERG on", 16, func(): _runner.set_erg(not _runner.erg_enabled))
	_state_l = HudStyle.label(bar, "", 14, 600, HudStyle.TEXT_DIM)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(sp)
	# FPS readout lives in the top-right corner of the screen, outside the HUD layout.
	_fps_l = HudStyle.label(self, "— fps", 14, 500, Color(0.75, 1.0, 0.75, 0.85))
	_fps_l.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_fps_l.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_fps_l.offset_right = -14.0
	_fps_l.offset_top = 8.0
	_fps_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_fps_l.visible = App.show_fps
	if _scene.real:
		_view_btn = HudStyle.button(bar, "", 16, next_view)
		_show_view(App.ride_view)
	HudStyle.button(bar, "Devices", 16, open_devices)
	HudStyle.button(bar, "End", 16, func(): _runner.end_early())
	HudStyle.button(bar, "Home", 16, func(): App.go_to("res://ui/screens/home_screen.tscn"))

	# The groove runs edge to edge along the bottom, over a fade to black.
	_graph = WorkoutGraph.new()
	_graph.show_background = false
	_graph.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_graph.offset_top = -GROOVE_HEIGHT
	_graph.offset_bottom = 0.0
	_graph.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_graph)
	# The Devices sheet, over everything: a strap that did not pair can be fixed without leaving the ride.
	_side = SideSheet.new()
	_side.name = "SideSheet"
	_side.width = 740.0
	_side.z_index = 20
	add_child(_side)
	_hud_parts = [fade, margin, centre, _graph, _fps_l]
	if _groove:
		_hud_parts.append(_groove)
	if _scene.others:
		var who := _scene.others.list
		who.position = Vector2(GrooveHud.MARGIN, WHO_TOP)
		add_child(who)
		_hud_parts.append(who)


## Devices sheet mid-ride (R34): same panel as home; the ride keeps running behind it.
func open_devices() -> void:
	if _side.is_open():
		return
	_controls_idle = 0.0
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	_side.header(v, "Devices")
	var p := DevicesPanel.new()
	p.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(p)
	_side.show_content(v)


## Top-left: workout name, overall progress, finish time, block list, bias, reps.
func _build_workout_panel(parent: Control) -> PanelContainer:
	var panel := HudStyle.panel(parent, HudStyle.PANEL, 10, 14)
	panel.custom_minimum_size.x = 380
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	panel.add_child(v)
	_title = HudStyle.label(v, App.workout.name, 20, 700)
	_title.custom_minimum_size.x = 350
	_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_overall_bar = HudStyle.bar(v, 12, 6)
	var fin := HBoxContainer.new()
	fin.alignment = BoxContainer.ALIGNMENT_END
	fin.add_theme_constant_override("separation", 8)
	v.add_child(fin)
	var fin_l := HudStyle.label(fin, "Finish in", 20, 700, HudStyle.TEXT_DIM)
	_finish_l = HudStyle.label(fin, _fmt(App.workout.total_duration()), 26, 900)
	HudStyle.share_baseline(fin, _finish_l, fin_l)

	# Long workouts: the list is capped and scrolls, following the active block.
	_rows_scroll = ScrollContainer.new()
	_rows_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_rows_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	v.add_child(_rows_scroll)
	var rows_box := VBoxContainer.new()
	rows_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows_box.add_theme_constant_override("separation", 6)
	_rows_scroll.add_child(rows_box)
	_groups = WorkoutSummary.rows(App.workout, App.ftp)
	_rows.clear()
	for g in _groups:
		_rows.append(HudStyle.block_row(rows_box, g))
	# Height of the first MAX_VISIBLE_BLOCKS rows, measured, so the cap is exact.
	var h := 0.0
	for gi in mini(_groups.size(), MAX_VISIBLE_BLOCKS):
		h += _rows[gi].get_combined_minimum_size().y + (6.0 if gi > 0 else 0.0)
	_rows_scroll.custom_minimum_size.y = h + 2.0

	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 6)
	v.add_child(foot)
	HudStyle.button(foot, "−", 20, func(): _runner.adjust_bias(-1))
	_bias_l = HudStyle.label(foot, "100%", 20, 700)
	HudStyle.button(foot, "+", 20, func(): _runner.adjust_bias(1))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(sp)
	_reps_icon = _hud_icon_ref(foot, "star", 24, HudStyle.YELLOW)
	_reps_l = HudStyle.label(foot, "", 20, 700, HudStyle.YELLOW)
	# Apocalypse only: zombies booted.
	_kills_icon = _hud_icon_ref(foot, "trophy", 24, HudStyle.YELLOW)
	_kills_l = HudStyle.label(foot, "0", 20, 700, HudStyle.ORANGE)
	_kills_icon.visible = false
	_kills_l.visible = false
	_update_reps(-1)
	return panel


func _style_row(row: PanelContainer, active: bool) -> void:
	HudStyle.style_block_row(row, HudStyle.ACCENT if active else row.get_meta("bg", HudStyle.PANEL_ROW))


## Top-centre: trip numbers, progress, current block, power, live metrics.
func _build_telemetry_panel(parent: Control) -> PanelContainer:
	var panel := HudStyle.panel(parent, HudStyle.PANEL, 10, 16)
	panel.add_theme_stylebox_override("panel", HudStyle.flat(HudStyle.PANEL, HudStyle.RADIUS, 14, 14, HudStyle.BORDER))   # even padding all round
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	panel.add_child(v)

	var trip := HBoxContainer.new()
	trip.add_theme_constant_override("separation", 30)
	v.add_child(trip)
	_speed_l = _metric(trip, "0", App.speed_unit(), "gauge", HudStyle.TEAL)
	_dist_l = _metric(trip, "0.0", App.distance_unit(), "flag", HudStyle.CYAN)
	_elev_l = _metric(trip, "0", App.climb_unit(), "mountain", HudStyle.TEAL)
	_clock = _metric(trip, "0:00", "ET")
	_overall_bar2 = HudStyle.bar(v, 8, 4)

	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 18)
	v.add_child(body)
	# Current block box
	var block := HudStyle.panel(body, Color(HudStyle.NAVY, 0.7), HudStyle.RADIUS, 12)
	block.custom_minimum_size = Vector2(190, 0)
	var bv := VBoxContainer.new()
	bv.alignment = BoxContainer.ALIGNMENT_CENTER
	bv.add_theme_constant_override("separation", 0)
	block.add_child(bv)
	_block_name_l = HudStyle.label(bv, HudStyle.caps("READY"), 20, 700)
	_block_name_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_target = HudStyle.label(bv, "—", 44, 1000)   # the numbers that matter most: heaviest weight
	_target.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_block_dur_l = HudStyle.label(bv, "", 18, 700)
	_block_dur_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_block_rpm_l = HudStyle.label(bv, "", 16, 700, HudStyle.CYAN)
	_block_rpm_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_block_rpm_l.visible = false
	# Segment progress and power
	var mid := VBoxContainer.new()
	mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid.alignment = BoxContainer.ALIGNMENT_CENTER
	body.add_child(mid)
	var seg_stack := Control.new()
	seg_stack.custom_minimum_size.y = 30
	mid.add_child(seg_stack)
	_seg_bar = HudStyle.bar(seg_stack, 30, 8, Color(0.2, 0.22, 0.3, 0.95))
	_seg_bar.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_countdown = HudStyle.label(seg_stack, "0:00", 22, 700)
	_countdown.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_countdown.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_countdown.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var prow := HBoxContainer.new()
	prow.alignment = BoxContainer.ALIGNMENT_CENTER
	prow.add_theme_constant_override("separation", 6)
	mid.add_child(prow)
	var bolt := _hud_icon_ref(prow, "bolt", 44, HudStyle.YELLOW)
	_power = HudStyle.label(prow, "—", 96, 1000)
	_sit_on_baseline(bolt, _power)
	var wl := HudStyle.label(prow, "w", 36, 700)
	HudStyle.share_baseline(prow, _power, wl)
	# Right column of live metrics
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 2)
	body.add_child(col)
	_cadence_l = _side_metric(col, "—", "rpm", "bike", HudStyle.CYAN)
	_hr_l = _side_metric(col, "—", "bpm", "heart", HudStyle.RED)
	_grade_l = _side_metric(col, "0%", "grade", "mountain", HudStyle.TEAL)
	_kj_l = _side_metric(col, "0", "kJ", "bolt", HudStyle.YELLOW)
	return panel


## Metric icon: centred on the digits, which sit a little above the label box's
## centre because of the font's descent; `lift` nudges it up to meet them.
func _hud_icon(row: Control, icon_name: String, size: int, color: Color, lift: int) -> void:
	var m := MarginContainer.new()
	m.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	m.add_theme_constant_override("margin_bottom", lift)
	m.add_theme_constant_override("margin_right", 2)
	row.add_child(m)
	HudStyle.icon(m, icon_name, size, color)


## Put an icon slot's bottom edge on the text baseline of `text` (its box ends
## one font descent below the baseline).
func _sit_on_baseline(slot: Control, text: Label) -> void:
	slot.size_flags_vertical = Control.SIZE_SHRINK_END
	var descent := text.get_theme_font("font").get_descent(text.get_theme_font_size("font_size"))
	slot.add_theme_constant_override("margin_bottom", int(round(descent)))


func _hud_icon_ref(row: Control, icon_name: String, size: int, color: Color) -> Control:
	var m := MarginContainer.new()
	m.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	m.add_theme_constant_override("margin_bottom", 2)
	m.add_theme_constant_override("margin_right", 2)
	row.add_child(m)
	HudStyle.icon(m, icon_name, size, color)
	return m


func _metric(parent: Control, value: String, unit: String, icon_name := "", icon_color := HudStyle.TEXT) -> Label:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 4)
	parent.add_child(h)
	var slot: Control = null
	if icon_name != "":
		slot = _hud_icon_ref(h, icon_name, 26, icon_color)
	var val := HudStyle.label(h, value, 40, 900)
	if slot:
		_sit_on_baseline(slot, val)
	var u := HudStyle.label(h, HudStyle.unit(unit), 17, 700, HudStyle.TEXT_DIM)
	HudStyle.share_baseline(h, val, u)
	return val


func _side_metric(parent: Control, value: String, unit: String, icon_name := "", icon_color := HudStyle.TEXT) -> Label:
	var h := HBoxContainer.new()
	h.alignment = BoxContainer.ALIGNMENT_END
	h.add_theme_constant_override("separation", 6)
	parent.add_child(h)
	if icon_name != "":
		_hud_icon(h, icon_name, 22, icon_color, 2)
	# Fixed value width so the icons stack in one vertical line while digits stay right-aligned.
	var val := HudStyle.label(h, value, 26, 700)
	val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	val.custom_minimum_size.x = 64
	var u := HudStyle.label(h, unit, 16, 700, HudStyle.TEXT_DIM)
	u.custom_minimum_size.x = 56
	HudStyle.share_baseline(h, val, u)
	return val


func _exit_tree() -> void:
	Group.stop_riding()
	HudStyle.ride = false
	# Home pressed mid-ride: the trainer must not go on holding the last target.
	if _runner and _runner.state != WorkoutRunner.State.FINISHED and _trainer and is_instance_valid(_trainer):
		_trainer.set_target_power(0)
	if _shot_task >= 0:              # every task is waited for; the file is long written by now
		WorkerThreadPool.wait_for_task_completion(_shot_task)
		_shot_task = -1

