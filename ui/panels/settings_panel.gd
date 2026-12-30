class_name SettingsPanel
extends VBoxContainer
## Settings for the side sheet: two pages (Rider & sync, Look) picked with a
## segmented control, each a scroll of cards. Values save as they change.

var _pages: Array[Control] = []
var _tabs: HBoxContainer
var _name: LineEdit
var _ftp: LineEdit
var _weight: LineEdit
var _key: LineEdit
var _key_status: Label
var _strava_id: LineEdit
var _strava_secret: LineEdit
var _strava_status: Label
var _strava_connect: Button
var _update_status: Label
var _preview: RideScene          ## the Look tab's preview, built on first view
var _preview_slot: Label         ## stands where the preview goes until then
var _tuning: TuningPanel
var _preview_building := false
var _tuning_card: Control       ## the Scene tuning card, hidden when no slider applies
var _about: Control


func _ready() -> void:
	add_theme_constant_override("separation", 14)
	_build_ui()
	Sync.intervals().test_finished.connect(func(ok: bool, msg: String) -> void:
		_set_status(_key_status, msg, ok))
	Sync.strava().auth_state_changed.connect(func(ok: bool, msg: String) -> void:
		_set_status(_strava_status, msg, ok)
		_strava_connect.text = "Disconnect" if Sync.strava().is_configured() else "Connect")


func save() -> void:
	if int(_ftp.text) > 0:           # emptied, or letters: the FTP stays what it was (it was saved as 50 W)
		App.ftp = clampi(int(_ftp.text), 50, 600)
	_ftp.text = str(App.ftp)
	_save_weight(false)              # one write of the settings file for the lot (it was up to three)
	_save_name()
	App.save_settings()
	var key := _key.text.strip_edges()
	if key != App.get_secret("intervals_api_key"):
		App.set_secret("intervals_api_key", key)
		Sync.configure_intervals(key)
	_save_strava_app()


func _save_name() -> void:
	App.set_rider_name(_name.text)
	_name.text = App.rider_name


func _weight_text() -> String:
	return "%d" % int(round(App.weight_kg * (2.20462 if App.imperial() else 1.0)))


func _save_weight(write := true) -> void:
	var v := float(_weight.text)
	if v <= 0.0:
		_weight.text = _weight_text()
		return
	var kg := v / (2.20462 if App.imperial() else 1.0)
	App.weight_kg = clampf(kg, 30.0, 200.0)
	if write:
		App.save_settings()
	_weight.text = _weight_text()


func _save_strava_app() -> void:
	var cid := _strava_id.text.strip_edges()
	var sec := _strava_secret.text.strip_edges()
	if cid != App.get_secret("strava_client_id") or sec != App.get_secret("strava_client_secret"):
		App.set_secret("strava_client_id", cid)
		App.set_secret("strava_client_secret", sec)
		Sync.configure_strava(cid, sec)


func _strava_button() -> void:
	_save_strava_app()
	var s := Sync.strava()
	if s.is_configured():
		s.disconnect_account()
		App.set_secret("strava_refresh_token", "")
		App.set_secret("strava_access_token", "")
	else:
		s.connect_account()


func _test_key() -> void:
	var key := _key.text.strip_edges()
	if key == "":
		_set_status(_key_status, "Enter an API key first", false)
		return
	Sync.intervals().api_key = key
	_key_status.text = "Testing…"
	_key_status.add_theme_color_override("font_color", HudStyle.TEXT_DIM)
	Sync.intervals().test_connection()


func _set_status(l: Label, msg: String, ok: bool) -> void:
	l.text = ("●  " if msg != "" else "") + msg
	l.add_theme_color_override("font_color", HudStyle.OK_GREEN if ok else HudStyle.WARN_RED)


## Select a page as if its tab were clicked.
func show_page(i: int) -> void:
	_tabs.get_child(i).pressed.emit()


## The visible row captioned `what` (HudStyle.row), for the coach's guide to point at.
func guide_target(what: String) -> Control:
	for n in find_children("*", "HBoxContainer", true, false):
		if str(n.get_meta("caption", "")) == what and (n as Control).is_visible_in_tree():
			return n
	return null


## Show the About card (version and updates), for the app menu's "About Groove".
func show_about() -> void:
	show_page(0)
	await get_tree().process_frame   # the cards need a layout pass before they can be scrolled to
	(_pages[0] as ScrollContainer).ensure_control_visible(_about)


func _show_page(i: int) -> void:
	for p in _pages.size():
		_pages[p].visible = p == i
	if i == 1 and _preview == null and _preview_slot != null:
		_build_preview.call_deferred()


## The Look tab's live preview, built the first time the tab is shown (after a
## frame, so the tab and its "Loading preview…" line appear first).
func _build_preview() -> void:
	if _preview != null or _preview_slot == null or _preview_building:
		return
	_preview_building = true
	get_tree().call_group("menu_backdrop", "hold", self)   # one realistic world at a time (MenuBackdrop.hold)
	# (Home's comes back when this panel leaves the tree: Home lets the sheet's
	# content go as soon as the sheet has closed, and MenuBackdrop watches for it.)
	await get_tree().process_frame
	await get_tree().process_frame
	if not is_instance_valid(_preview_slot):
		return
	_preview = RideScene.new()
	_preview.rest_when_hidden = true     # on another tab it was ridden and drawn all the same
	_preview.custom_minimum_size = Vector2(0, 240)
	_preview.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_preview.riding = true
	_preview.power = 200.0
	_preview.cadence = 88.0
	var parent := _preview_slot.get_parent()
	parent.add_child(_preview)
	parent.move_child(_preview, _preview_slot.get_index())
	if not _preview.is_visible_in_tree():      # the tab was left while it was built: it is told only of changes, so tell it now
		_preview.notification(NOTIFICATION_VISIBILITY_CHANGED)
	_preview_slot.queue_free()
	_preview_slot = null
	if _tuning:
		_tuning.scene = _preview


func _page() -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(scroll)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 12)
	scroll.add_child(v)
	_pages.append(scroll)
	return v


func _build_ui() -> void:
	_tabs = HudStyle.segmented(self, ["Rider & sync", "Look"], 0, _show_page, 14)

	# --- Rider & sync ---
	var rider := _page()
	var r := HudStyle.section(rider, "Rider")
	_name = HudStyle.input(HudStyle.row(r, "Display name"), App.rider_name)
	_name.max_length = GroupProtocol.MAX_NAME
	_name.text_submitted.connect(func(_t: String) -> void: _save_name())
	_name.focus_exited.connect(_save_name)
	var ftp_row := HudStyle.row(r, "FTP")
	_ftp = HudStyle.input(ftp_row, str(App.ftp))
	_ftp.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_ftp.custom_minimum_size.x = 84
	_ftp.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_ftp.text_submitted.connect(func(_t: String) -> void: save())
	_ftp.focus_exited.connect(save)
	HudStyle.label(ftp_row, "watts", 13, 500, HudStyle.TEXT_DIM).size_flags_vertical = Control.SIZE_SHRINK_CENTER
	# Weight with its unit beside it; the unit choice also switches the HUD to mph and miles.
	var w_row := HudStyle.row(r, "Weight")
	_weight = HudStyle.input(w_row, _weight_text())
	_weight.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_weight.custom_minimum_size.x = 84
	_weight.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_weight.text_submitted.connect(func(_t: String) -> void: _save_weight())
	_weight.focus_exited.connect(_save_weight)
	HudStyle.segmented(w_row, ["kg", "lbs"], 1 if App.imperial() else 0, func(i: int) -> void:
		_save_weight()
		App.units = "imperial" if i == 1 else "metric"
		App.save_settings()
		_weight.text = _weight_text())

	var ride := HudStyle.section(rider, "Ride",
		"With auto-pause on, the workout starts when you start pedalling, stops the clock when you stop and carries on when you pedal again, as Zwift does. Off: only the Start and Pause buttons do.")
	HudStyle.segmented(HudStyle.row(ride, "Auto-pause"), ["On", "Off"], 0 if App.auto_pause else 1,
		func(i: int) -> void:
			App.auto_pause = i == 0
			App.save_settings())

	_build_voice(rider)

	var icu := HudStyle.section(rider, "intervals.icu",
		"Personal API key from intervals.icu → Settings → Developer Settings. Planned workouts appear on the home screen and finished rides can be shared.")
	var key_row := HudStyle.row(icu, "API key")
	_key = HudStyle.input(key_row, App.get_secret("intervals_api_key"), "Paste key", true)
	_key.text_submitted.connect(func(_t: String) -> void: save())
	_key.focus_exited.connect(save)
	HudStyle.button(key_row, "Test", 13, _test_key)
	_key_status = _status_line(icu, "", false)

	var strava := HudStyle.section(rider, "Strava",
		"Needs your own API app from strava.com/settings/api with callback domain \"localhost\". Strava's API takes no photos from other apps; add ride screenshots in the Strava app.")
	_strava_id = HudStyle.input(HudStyle.row(strava, "Client ID"), App.get_secret("strava_client_id"), "Client ID")
	_strava_id.focus_exited.connect(_save_strava_app)
	_strava_secret = HudStyle.input(HudStyle.row(strava, "Client secret"), App.get_secret("strava_client_secret"), "Client secret", true)
	_strava_secret.focus_exited.connect(_save_strava_app)
	var connected := Sync.strava().is_configured()
	var foot := HudStyle.row(strava, "")
	_strava_status = _status_line(foot, ("Connected as %s" % Sync.strava().athlete_name) if connected else "Not connected", connected)
	_strava_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_strava_status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS   # never widens the sheet
	_strava_connect = HudStyle.button(foot, "Disconnect" if connected else "Connect", 13, _strava_button, "secondary")

	# --- About ---
	var about := HudStyle.section(rider, "About")
	_about = about
	var ver_row := HudStyle.row(about, "Version")
	HudStyle.label(ver_row, "Groove %s" % Updates.current_version, 13, 700).size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var upd_row := HudStyle.row(about, "Updates")
	var check_btn := HudStyle.button(upd_row, "Check now", 13, func() -> void: Updates.check(true))
	_update_status = _status_line(upd_row, "", false)
	_update_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var get_btn := HudStyle.button(upd_row, "Update", 13, func() -> void:
		var screen := get_tree().current_scene
		if screen and screen.has_method("open_update"):
			screen.call("open_update"), "primary")
	get_btn.visible = false
	HudStyle.segmented(HudStyle.row(about, "Versions"), ["Releases", "Betas too"], 1 if Updates.beta else 0,
		func(i: int) -> void:
			get_btn.visible = false
			_update_status.visible = true
			_update_status.text = "Checking…"
			Updates.set_beta(i == 1))
	Updates.checked.connect(func(available: bool, msg: String) -> void:
		_set_status(_update_status, msg, not available and msg == "Up to date")
		get_btn.visible = available
		_update_status.visible = not available   # the button carries the version instead
		if available:
			get_btn.text = ("Update to %s" % Updates.latest.version).to_upper())
	check_btn.pressed.connect(func() -> void:
		_update_status.visible = true
		_update_status.text = "Checking…")
	if not Updates.latest.is_empty():
		Updates.checked.emit(Updates.update_available(), "Groove %s is available" % Updates.latest.version if Updates.update_available() else "Up to date")

	# --- Look ---
	var look := _page()
	var l := HudStyle.section(look, "Look")
	var looks := ["real", "off", "16bit"]       # Realistic first: the default; Pixel and Smooth are on their way out
	var look_note := HudStyle.label(l, "", 12, 500, HudStyle.TEXT_DIM)
	look_note.visible = false
	var qualities := ["low", "medium", "high"]
	var quality_row := HudStyle.row(l, "Quality")
	HudStyle.segmented(quality_row, ["Low", "Medium", "High"], maxi(qualities.find(App.real_quality), 0),
		func(i: int) -> void:
			App.real_quality = qualities[i]
			App.save_settings()
			# Plants, grass, shadows and effects are read when the ride's world is built.
			look_note.text = "Quality applies from the next ride."
			look_note.visible = true)
	quality_row.visible = App.look_mode == "real"
	HudStyle.segmented(HudStyle.row(l, "Look"), ["Realistic", "Smooth", "Pixel"], maxi(looks.find(App.look_mode), 0),
		func(i: int) -> void:
			var was_real: bool = App.look_mode == "real"
			App.look_mode = looks[i]
			App.save_settings()
			if _preview:
				_preview.set_look_mode(App.look_mode)
			_show_tuning_for(App.look_mode)
			# The realistic look (first person, its own sky and plants) is built with the world.
			look_note.text = "Realistic shows from the next ride." if (App.look_mode == "real") != was_real else ""
			quality_row.visible = App.look_mode == "real"
			look_note.visible = look_note.text != "")
	l.move_child(quality_row, l.get_child_count() - 1)
	l.move_child(look_note, l.get_child_count() - 1)
	var times := Daylight.MODES.keys()
	HudStyle.segmented(HudStyle.row(l, "Time of day"), Daylight.MODE_NAMES, maxi(times.find(App.time_of_day), 0),
		func(i: int) -> void:
			App.time_of_day = times[i]
			App.save_settings()
			if _preview:
				_preview.set_time_mode(App.time_of_day))
	var huds := ["groove", "zwift"]
	HudStyle.segmented(HudStyle.row(l, "Ride HUD"), ["Groove", "Zwift"], maxi(huds.find(App.hud_style), 0),
		func(i: int) -> void:
			App.hud_style = huds[i]
			App.save_settings())
	HudStyle.segmented(HudStyle.row(l, "FPS readout"), ["Hide", "Show"], 1 if App.show_fps else 0,
		func(i: int) -> void:
			App.show_fps = i == 1
			App.save_settings())
	# The preview is a whole ride scene (the realistic one is heavy), so it is
	# built only when the Look tab is first opened, not when Settings opens.
	_preview_slot = HudStyle.label(l, "Loading preview…", 12, 500, HudStyle.TEXT_DIM)
	_preview_slot.custom_minimum_size = Vector2(0, 240)
	_preview_slot.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_preview_slot.vertical_alignment = VERTICAL_ALIGNMENT_CENTER

	var tuning := TuningPanel.new()
	tuning.embedded = true
	_tuning = tuning
	var t := HudStyle.section(look, "Scene tuning", "", "Reset", tuning.reset)
	t.add_child(tuning)
	_tuning_card = t.get_parent() as Control
	_show_tuning_for(App.look_mode)
	_show_page(0)


## Only the tuning sliders that change something in this look; no card when none do.
func _show_tuning_for(look: String) -> void:
	if _tuning and _tuning_card:
		_tuning_card.visible = _tuning.show_for_look(look) > 0


func _status_line(parent: Control, text: String, ok: bool) -> Label:
	var l := HudStyle.label(parent, ("●  " if text != "" else "") + text, 12, 700, HudStyle.OK_GREEN if ok else HudStyle.TEXT_DIM)
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	return l


# --- Coach voice ---------------------------------------------------------------

var _voice_sample: CoachVoice      ## plays samples here; loaded once the model is downloaded
const VOICE_SAMPLE := "Three minutes at 263 watts. Hold 95 rpm and breathe."


## Coach voice: download the model (it is never shipped with the app), then on or off, which voice, how loud.
func _build_voice(page: Control) -> void:
	var cv := HudStyle.section(page, "Coach voice", "Reads the coach's notes aloud, on this computer.")
	if not Voice.runtime_available():
		HudStyle.label(cv, "Not available on this computer", 13, 500, HudStyle.TEXT_DIM)
		return
	var model_row := HudStyle.row(cv, "Model")
	var model_l := HudStyle.label(model_row, "%s      %s" % [Voice.NAME, Voice.size_text()], 13, 500, HudStyle.TEXT_DIM)
	model_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	model_l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var get_btn := HudStyle.button(model_row, "Download", 13, Voice.download, "primary")
	var cancel_btn := HudStyle.button(model_row, "Cancel", 13, Voice.cancel)
	var delete_btn := HudStyle.button(model_row, "Delete", 13, Voice.delete)
	var on_row := HudStyle.row(cv, "Read aloud")
	HudStyle.segmented(on_row, ["On", "Off"], 0 if App.coach_voice_on else 1, func(i: int) -> void:
		App.coach_voice_on = i == 0
		App.save_settings())
	var voice_row := HudStyle.row(cv, "Voice")
	# The button first, its press after: a lambda keeps a local as it is when the
	# lambda is made, so one handed to button() would hold `pick` still null, and
	# opening the menu under null crashes an exported game.
	var pick := HudStyle.button(voice_row, App.coach_voice + "  ▾", 13, func() -> void: pass)
	pick.pressed.connect(func() -> void:
		var names := _voice_sample.voices() if _voice_sample else PackedStringArray()
		if names.is_empty():
			return
		var menu := GlassMenu.new()
		menu.columns = 3
		for i in names.size():
			menu.add_radio_check_item(names[i], i, names[i] == App.coach_voice)
		menu.id_pressed.connect(func(id: int) -> void:
			App.coach_voice = names[id]
			App.save_settings()
			pick.text = App.coach_voice + "  ▾"
			_voice_sample.apply_settings()
			_voice_sample.say(VOICE_SAMPLE))
		menu.popup_below(pick))
	HudStyle.button(voice_row, "Play", 13, func() -> void:
		if _voice_sample:
			_voice_sample.say(VOICE_SAMPLE))
	var vol_row := HudStyle.row(cv, "Volume")
	var vol := HudStyle.slider(vol_row)
	vol.min_value = 0.0
	vol.max_value = 1.0
	vol.step = 0.05
	vol.value = App.coach_voice_volume
	vol.value_changed.connect(func(v: float) -> void:
		App.coach_voice_volume = v
		if not vol.has_meta("held"):     # the wheel or a key: saved at once (a drag saves when it ends)
			App.save_settings()
		if _voice_sample:
			_voice_sample.apply_settings())
	vol.drag_started.connect(func() -> void: vol.set_meta("held", true))
	vol.drag_ended.connect(func(_changed: bool) -> void:
		vol.remove_meta("held")
		App.save_settings()
		if _voice_sample:
			_voice_sample.say(VOICE_SAMPLE))
	var status := _status_line(cv, "", false)

	var refresh := func() -> void:
		var have := Voice.installed()
		var busy := Voice.downloading()
		get_btn.visible = not have and not busy
		cancel_btn.visible = busy
		delete_btn.visible = have
		on_row.visible = have
		voice_row.visible = have
		vol_row.visible = have
		status.visible = Voice.error != "" and not have and not busy
		status.text = Voice.error
		model_l.text = "%s      %s" % [Voice.NAME, Voice.size_text()]
		if have and _voice_sample == null:     # a player for samples, and the voice list
			_voice_sample = CoachVoice.new()
			_voice_sample.preview = true
			add_child(_voice_sample)
		elif not have and _voice_sample:
			_voice_sample.queue_free()
			_voice_sample = null
	refresh.call()
	Voice.changed.connect(refresh)
	var on_progress := func(f: float) -> void:
		model_l.text = "%s      Downloading %d%%" % [Voice.NAME, roundi(f * 100.0)]
	Voice.progress.connect(on_progress)
	tree_exiting.connect(func() -> void:
		Voice.changed.disconnect(refresh)
		Voice.progress.disconnect(on_progress))
