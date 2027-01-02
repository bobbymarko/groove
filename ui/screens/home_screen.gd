extends Control
## Home (R53): four tabs over a still moment in the place the next ride goes.
## Today is what to ride now, Library every workout and route, Together the
## group ride servers, History the rides so far (ui/home). The trainer's name
## opens Devices; the rider's button holds Settings and the rest.

const TABS: Array[String] = ["Today", "Library", "Together", "History"]

var peek: ServerPeek                  ## who is on the servers not joined
var _tab := ""
var _backdrop: MenuBackdrop
var _page: Control                    # everything over the backdrop, brought in as it settles
var _today_shade: Control
var _list_shade: Control
var _holder: Control                  # the tab's page
var _content: Control
var _tab_buttons := {}
var _trainer: Button
var _trainer_dot: Panel
var _heart: Button
var _you: Button
var _update_dot: Panel
var _error: Label
var _dialog: FileDialog
var _sheet: WorkoutSheet
var _route_sheet: RouteSheet
var _side: SideSheet                  ## settings, devices, a server, a ride


func _ready() -> void:
	_build_ui()
	Devices.trainer_changed.connect(func(_t: Trainer) -> void: _refresh_devices())
	Devices.heart_rate_sensor_changed.connect(func(_h: HeartRateSensor) -> void: _refresh_devices())
	Devices.status.connect(func(_s: String) -> void: _refresh_devices())
	resized.connect(_fit_devices)
	_refresh_devices()
	# Not in a dry run (the self-test, preview scripts): they share the rider's
	# rides folder, and a ride being recorded right now looks unfinished too.
	if not App.dry_run:
		_recover_unfinished()
	# A first start (no guide seen, no rides yet): the guide, once.
	if not App.guide_seen and not App.has_rides() and not App.dry_run:
		App.guide_seen = true
		App.save_settings()
		open_guide.call_deferred()
	Sync.calendar.updated.connect(func() -> void: _refresh("Today"))
	App.route_scenery_ready.connect(func(_p: String) -> void: _refresh("Library"))
	Group.changed.connect(_on_group)
	peek.answered.connect(_on_peek)
	if not App.dry_run:           # a self-test asks nobody for a calendar, and rewrites no cache
		Sync.calendar.refresh_if_stale()
	if App.group_stay and Group.state == Group.State.OFF and not App.dry_run:
		join(App.group_server, true)
	servers_changed()
	show_tab("Today")
	_come_in()


## The page comes in once the backdrop's camera has nearly settled.
func _come_in() -> void:
	_page.modulate.a = 0.0
	if not _backdrop.is_revealed():
		await _backdrop.reveal
	if not is_inside_tree():
		return
	var rise := 18.0
	_page.position.y = rise
	var t := create_tween().set_parallel(true).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	t.tween_property(_page, "modulate:a", 1.0, 0.6)
	t.tween_property(_page, "position:y", 0.0, 0.8)


func show_tab(id: String) -> void:
	if id == _tab:
		return
	_tab = id
	if _content:
		_content.queue_free()
	match id:
		"Library": _content = LibraryPage.new()
		"Together": _content = TogetherPage.new()
		"History": _content = HistoryPage.new()
		_: _content = TodayPage.new()
	_content.set("home", self)
	_holder.offset_left = 0.0 if id == "Today" else HomeUI.MARGIN
	_holder.offset_right = -_holder.offset_left
	_holder.offset_top = 0.0 if id == "Today" else HomeUI.TOP
	_holder.add_child(_content)
	for k: String in _tab_buttons:
		HomeUI.tint(_tab_buttons[k], HudStyle.TEXT if k == id else HudStyle.TEXT_DIM)
	_content.modulate.a = 0.0
	var t := create_tween().set_parallel(true)
	t.tween_property(_content, "modulate:a", 1.0, 0.18)
	t.tween_property(_today_shade, "modulate:a", 1.0 if id == "Today" else 0.0, 0.25)
	t.tween_property(_list_shade, "modulate:a", 0.0 if id == "Today" else 1.0, 0.25)


## Build the tab again if it is the one showing ("" for whichever is).
func _refresh(id := "") -> void:
	if _content and (id == "" or id == _tab):
		_content.call("refresh")


# --- Devices ---------------------------------------------------------------------

func _refresh_devices() -> void:
	var t := Devices.trainer
	var dot := HudStyle.TEXT_DIM
	if t != null and not (t is SimulatedTrainer):
		_trainer.text = t.display_name()
		dot = HudStyle.OK_GREEN if t.is_device_connected() else HudStyle.ORANGE
	elif Devices.remembered.has("trainer"):
		_trainer.text = str(Devices.remembered.trainer.name)
		dot = HudStyle.ORANGE
	else:
		_trainer.text = "Connect trainer"
	(_trainer_dot.get_theme_stylebox("panel") as StyleBoxFlat).bg_color = dot
	var h := Devices.heart_rate
	_heart.visible = h != null and not (h is SimulatedHeartRate)
	if _heart.visible:
		_heart.text = h.display_name()
		HomeUI.tint(_heart, HudStyle.TEXT if h.is_device_connected() else HudStyle.TEXT_DIM)
	_fit_devices()
	if _tab == "Today" and _content:
		(_content as TodayPage).refresh_ride()


## The trainer's and strap's names share the room right of the tabs. Two long
## Bluetooth names on a 16:10 window ran over "History" and took its clicks:
## a name that does not fit is cut with "…" (the whole of it is in its tooltip).
## Names that fit are left exactly as they were.
func _fit_devices() -> void:
	var names: Array[Button] = [_trainer]
	if _heart.visible:
		names.append(_heart)
	for b: Button in [_trainer, _heart]:
		b.clip_text = false
		b.custom_minimum_size.x = 0.0
		b.tooltip_text = ""
	var row := _trainer.get_parent() as Control
	var tabs := (_tab_buttons[TABS[0]] as Control).get_parent() as Control
	var wanted := 0.0
	for b in names:
		wanted += b.get_combined_minimum_size().x
	var room := size.x * 0.5 - HomeUI.MARGIN - tabs.get_combined_minimum_size().x * 0.5 - 16.0 \
		- (row.get_combined_minimum_size().x - wanted)
	if wanted <= room or room <= 0.0:
		return
	# A short name keeps its width and the long one gets the rest; two long ones halve it.
	var each := room / names.size()
	for b in names:
		if names.size() == 2 and b.get_combined_minimum_size().x <= each:
			each = room - b.get_combined_minimum_size().x
	for b in names:
		if b.get_combined_minimum_size().x > each:
			b.tooltip_text = b.text
			b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			b.clip_text = true
			b.custom_minimum_size.x = each


# --- Riding with others (R52) ------------------------------------------------------

## The place behind Home: the group's once with others, else the rider's own.
func _show_place() -> void:
	var id := RidePlace.preset()
	if Group.state == Group.State.CONNECTING:      # its scenery at once, when known
		var s := App.group_entry(Group.address)
		if ScenePreset.PRESETS.has(s.get("scene", "")):
			id = s.scene
	_backdrop.show_place(id)


func _on_group() -> void:
	servers_changed()
	_show_place()
	if Group.wants_password:
		var s := App.group_entry(Group.address)
		open_server(s if not s.is_empty() else {"address": Group.address, "title": "", "scene": ""})
	elif _tab == "Today" and _content:
		(_content as TodayPage).refresh_ride()


## The list of servers changed, or which one we are on: ask the others who is there.
func servers_changed() -> void:
	var ask: Array[String] = []
	for s: Dictionary in App.group_servers:
		if Group.state == Group.State.OFF or Group.address != s.address:
			ask.append(str(s.address))
	peek.addresses = ask
	_refresh("Together")


func _on_peek(address: String) -> void:
	var info: Dictionary = peek.answers[address]
	if str(info.get("scene", "")) != "" and ScenePreset.PRESETS.has(info.scene):
		App.note_group_server(address, info.title, info.scene)
	_refresh("Together")


## Join one of the kept servers; without a name yet, ask for it first.
func join(address: String, keep_trying := false) -> void:
	if App.rider_name == "":
		ask_name(func() -> void:
			_side.close()
			join(address, keep_trying))
		return
	App.join_group(address, App.group_password(address), keep_trying)


## The rider's name, asked once before a first group ride; Settings has it from then on.
func ask_name(then: Callable) -> void:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	_side.header(v, "Display name")
	var field := HudStyle.input(v, "")
	field.name = "RiderName"
	field.max_length = GroupProtocol.MAX_NAME
	var next := func() -> void:
		App.set_rider_name(field.text)
		if App.rider_name == "":
			field.grab_focus()
		elif field.editable:             # once, however often Next is pressed
			field.editable = false
			then.call()
	field.text_submitted.connect(func(_t: String) -> void: next.call())
	HudStyle.button(v, "Next", 14, next, "primary")
	_side.show_content(v)
	field.grab_focus.call_deferred()


## A server's sheet: a new one ({}), or one to join or change.
func open_server(s: Dictionary) -> void:
	var panel: GroupPanel = null
	for c in _side.find_children("*", "GroupPanel", true, false):
		# (It is the content around the panel that is let go when the sheet shows something else.)
		if _side.is_open() and not c.is_queued_for_deletion() and not c.get_parent().is_queued_for_deletion():
			panel = c
	if panel:
		panel.refresh()              # still open: the server said no
		return
	if App.rider_name == "":
		ask_name(func() -> void: open_server(s))
		return
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	_side.header(v, "Add server" if s.is_empty() else TogetherPage.title_of(s))
	panel = GroupPanel.new()
	panel.server = s
	panel.joined.connect(_side.close)
	v.add_child(panel)
	_side.show_content(v)


# --- What the tabs open -------------------------------------------------------------

func open_workout(w: Workout) -> void:
	_sheet.open(w)


func open_route(path: String) -> void:
	_route_sheet.open(path)


func open_ride(journal: String) -> void:
	var r := App.load_ride(journal)
	if not r.is_empty():
		RidesPanel.open_ride(_side, r)


## Pick where the next ride goes; the world behind Home changes to it.
func choose_place(w: Workout) -> void:
	var p := ScenePicker.pick(self, w)
	p.import_route_requested.connect(open_import)
	p.left.connect(func() -> void:
		_show_place()
		_refresh("Today"))


func confirm_delete(title: String, what: String, on_yes: Callable) -> void:
	var dlg := ConfirmationDialog.new()
	dlg.title = title
	dlg.dialog_text = "%s will move to the deleted folder. Nothing is erased." % what
	dlg.ok_button_text = "Delete"
	dlg.cancel_button_text = "Keep"
	dlg.confirmed.connect(func() -> void:
		if on_yes.call():
			_refresh()
		else:
			_error.text = "Could not move %s" % what)
	dlg.confirmed.connect(dlg.queue_free)    # answered either way, it goes: one was left behind for every question asked
	dlg.canceled.connect(dlg.queue_free)
	add_child(dlg)
	dlg.popup_centered()


func open_import() -> void:
	_dialog.popup_centered_ratio(0.7)


func _on_file_chosen(path: String) -> void:
	_error.text = ""
	if RouteLibrary.supported(path):
		var route := RouteLibrary.import(path)
		if route == "":
			_error.text = "Could not load %s: %s" % [path.get_file(), RouteLibrary.last_error]
			return
		App.look_up_route(route)
		_refresh()
		_route_sheet.open(route)
		return
	var w := WorkoutLoader.load_file(path, App.ftp)
	if w == null:
		_error.text = "Could not load %s: %s" % [path.get_file(), WorkoutLoader.last_error]
		return
	# A workout of the same name is already kept: both stay, the new one as "name (2)".
	var dest: String = App.free_path(App.USER_WORKOUTS_DIR.path_join(path.get_file()))
	if DirAccess.copy_absolute(path, ProjectSettings.globalize_path(dest)) != OK:
		_error.text = "Could not copy %s into the library" % path.get_file()
		return
	show_tab("Library")
	_refresh()


## A journal without an end line means the app died mid-ride. Finalize it so
## the FIT file exists and the ride can be shared.
func _recover_unfinished() -> void:
	for path in RideRecorder.unfinished_journals():
		var j := RideRecorder.load_journal(path)
		var meta: Dictionary = j.meta
		var samples: Array = j.samples
		var metrics := RideMetrics.compute(samples, int(meta.get("ftp", App.ftp)))
		var fit := path.get_basename() + ".fit"
		if not FileAccess.file_exists(fit):
			var f := FileAccess.open(fit, FileAccess.WRITE)
			if f:
				f.store_buffer(FitEncoder.encode(meta, samples, metrics, true))
				f.close()
		var jf := FileAccess.open(path, FileAccess.READ_WRITE)
		if jf:
			# Killed mid-write, the journal ends in half a line: the end goes on a
			# line of its own, or it is never read and the ride is recovered again at every start.
			jf.seek_end(-1)
			var cut_short := jf.get_8() != 0x0A
			jf.seek_end()
			if cut_short:
				jf.store_string("\n")
			jf.store_line(JSON.stringify({"end": {"ended_at": int(samples[-1].t), "completed": false, "recovered": true}}))
			jf.close()
		_error.text = "Recovered an unfinished ride: %s" % str(meta.get("workout", path.get_file()))


func _build_ui() -> void:
	peek = ServerPeek.new()
	add_child(peek)
	_backdrop = MenuBackdrop.new()   # a still moment in the realistic world; the page comes in as it settles
	_backdrop.wash = 0.1             # the shades below do the rest, darker only where the words are
	_backdrop.place = RidePlace.preset()
	add_child(_backdrop)
	_page = Control.new()
	_page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_page.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_page)
	_today_shade = Control.new()
	_list_shade = Control.new()
	for c: Control in [_today_shade, _list_shade]:
		c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		c.offset_top = -20.0          # the page drifts up into place: no gap above or below
		c.offset_bottom = 20.0
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_page.add_child(c)
	_today_shade.add_child(HomeUI.gradient(Vector2(0, 0), Vector2(1, 0), [[0.0, 0.72], [0.5, 0.05], [1.0, 0.6]]))
	_today_shade.add_child(HomeUI.gradient(Vector2(0, 0), Vector2(0, 1), [[0.0, 0.88], [0.3, 0.35], [0.62, 0.25], [1.0, 0.86]]))
	_list_shade.add_child(HomeUI.gradient(Vector2(0, 0), Vector2(0, 1), [[0.0, 0.9], [0.25, 0.72], [0.7, 0.68], [1.0, 0.9]]))
	_list_shade.modulate.a = 0.0
	_holder = Control.new()
	_holder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_page.add_child(_holder)

	var logo := TextureRect.new()
	logo.texture = load("res://assets/images/groove-wordmark-transparent.png")
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT
	logo.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	logo.position = Vector2(HomeUI.MARGIN, 36)
	logo.size = Vector2(212, 44)
	logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_page.add_child(logo)

	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 40)
	tabs.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	tabs.grow_horizontal = Control.GROW_DIRECTION_BOTH
	tabs.offset_top = 42.0
	_page.add_child(tabs)
	for id in TABS:
		_tab_buttons[id] = HomeUI.bare(tabs, id, show_tab.bind(id), 21, 650)

	var right := HBoxContainer.new()
	right.add_theme_constant_override("separation", 10)
	right.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	right.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	right.offset_right = -HomeUI.MARGIN
	right.offset_top = 34.0
	_page.add_child(right)
	_heart = HomeUI.bare(right, "", open_devices, 19)
	_heart.icon = HudStyle.icon_texture("heart")
	_heart.add_theme_constant_override("icon_max_width", 20)
	for st in ["icon_normal_color", "icon_hover_color", "icon_pressed_color", "icon_focus_color"]:
		_heart.add_theme_color_override(st, WorkoutColors.HR)
	_gap(right, 8)
	_trainer_dot = _dot(right, 10)
	_trainer = HomeUI.bare(right, "", open_devices, 19)
	_gap(right, 8)
	_you = HudStyle.icon_button(right, "person", _open_you, 26)
	_you.text = "Menu"
	_you.expand_icon = false
	_you.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_you.add_theme_font_override("font", GrooveHud.font({"weight": 600}))
	_you.add_theme_font_size_override("font_size", 19)
	_you.add_theme_constant_override("icon_max_width", 22)
	HudStyle.style_button(_you, "ghost", 16, 8)
	_update_dot = _dot(_you, 12)
	(_update_dot.get_theme_stylebox("panel") as StyleBoxFlat).bg_color = HudStyle.CYAN
	_update_dot.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_update_dot.position += Vector2(-1, 1)
	Updates.checked.connect(func(_a: bool, _m: String) -> void: _refresh_update())
	_refresh_update()
	if not App.dry_run:
		Updates.check.call_deferred()    # back from a ride: Groove may have been open for days

	_error = HudStyle.label(_page, "", 14, 500, Color(1, 0.6, 0.6))
	_error.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	_error.position = Vector2(HomeUI.MARGIN, 92)

	_dialog = FileDialog.new()
	_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_dialog.use_native_dialog = true
	_dialog.filters = PackedStringArray([WorkoutLoader.FILTER, RouteLibrary.FILTER])
	_dialog.file_selected.connect(_on_file_chosen)
	add_child(_dialog)

	_sheet = WorkoutSheet.new()
	_sheet.name = "WorkoutSheet"
	_sheet.import_route_requested.connect(open_import)
	add_child(_sheet)
	_route_sheet = RouteSheet.new()
	_route_sheet.name = "RouteSheet"
	add_child(_route_sheet)
	_side = SideSheet.new()
	_side.name = "SideSheet"
	_side.width = 740.0   # pixel type is wide; settings rows need the room
	add_child(_side)
	_side.closed.connect(func() -> void:
		_side.clear()                # Settings' preview world goes, and Home's own wakes (MenuBackdrop.hold)
		_refresh())                  # FTP changes the estimates, a calendar key the plan
	# Where to ride and the Character editor cover the whole window: the page
	# under them is not drawn while they are up (its cards and shades cost a pass nobody sees).
	child_entered_tree.connect(_on_cover.bind(true))
	child_exiting_tree.connect(_on_cover.bind(false))


func _on_cover(child: Node, on: bool) -> void:
	if child is ScenePicker or child is CharacterEditor:
		_page.visible = not on


static func _gap(parent: Control, w: float) -> void:
	var c := Control.new()
	c.custom_minimum_size.x = w
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(c)


static func _dot(parent: Control, d: int) -> Panel:
	var p := Panel.new()
	var sb := StyleBoxFlat.new()
	sb.set_corner_radius_all(d)
	p.add_theme_stylebox_override("panel", sb)
	p.custom_minimum_size = Vector2(d, d)
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(p)
	return p


## The rider's own things.
func _open_you() -> void:
	var menu := GlassMenu.new()
	var acts: Array[Callable] = []
	if Updates.update_available():
		menu.add_item("Update to %s" % Updates.latest.version, acts.size())
		acts.append(open_update)
	for item: Array in [["Character", open_character], ["Settings", open_settings], ["How to ride", open_guide], ["License", open_licenses]]:
		menu.add_item(item[0], acts.size())
		acts.append(item[1])
	menu.id_pressed.connect(func(id: int) -> void: acts[id].call())
	menu.popup_below(_you, true)


func _refresh_update() -> void:
	_update_dot.visible = Updates.update_available()


## The Update sheet (R36): notes, and install on macOS or a download link elsewhere.
func open_update() -> void:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	_side.header(v, "Update")
	Updates.check()                  # a newer one may be out since the last look; the sheet follows
	var p := UpdatePanel.new()
	p.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(p)
	_side.show_content(v)


## MIT licence plus third-party notices, read from the repository files.
func open_licenses() -> void:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	_side.header(v, "Licence")
	# The list melts away toward the bottom of the page instead of ending on a line.
	var fade := EdgeFade.new()
	fade.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(fade)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	fade.add_child(scroll)
	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 12)
	scroll.add_child(body)
	for f in ["res://LICENSE", "res://LICENSES.md"]:
		var text := FileAccess.get_file_as_string(f) if FileAccess.file_exists(f) else "(%s missing)" % f.get_file()
		var card := HudStyle.section(body, "Groove" if f.ends_with("LICENSE") else "Third-party")
		text = text.replace("# Licences\n\n", "").replace("## Third-party\n", "")
		# Hard-wrapped lines join into paragraphs; "- " lines become lines of their own (no bullets).
		for para in text.split("\n\n"):
			para = para.strip_edges()
			if para == "":
				continue
			if para.begins_with("- "):
				for item in para.split("\n"):        # list items: no bullet glyph, each its own line with room around it
					var il := HudStyle.label(card, item.trim_prefix("- ").strip_edges(), 13, 500, HudStyle.TEXT_DIM)
					il.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
					il.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			else:
				var l := HudStyle.label(card, para.replace("\n", " "), 13, 500, HudStyle.TEXT_DIM)
				l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# The coach voice's extension carries the licences of every crate built into it, too long
	# to read here: opened as a file.
	if FileAccess.file_exists(VOICE_NOTICES):
		HudStyle.link(body, "Coach voice notices", _open_voice_notices, 13)
	_side.show_content(v)


const VOICE_NOTICES := "res://addons/phonon/THIRD_PARTY_NOTICES.md"


## Copied out of the app's pack (where nothing else can read it) and opened in the system's viewer.
func _open_voice_notices() -> void:
	var out := "user://THIRD_PARTY_NOTICES.md"
	var f := FileAccess.open(out, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(FileAccess.get_file_as_string(VOICE_NOTICES))
	f.close()
	OS.shell_open(ProjectSettings.globalize_path(out))


func open_settings() -> SettingsPanel:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	_side.header(v, "Settings")
	var p := SettingsPanel.new()
	p.name = "SettingsPanel"
	p.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(p)
	_side.show_content(v)
	return p


## The app menu's "About Groove": Settings, scrolled to the version. (The panel
## just made: with Settings open already, looking it up by name finds the old
## one, which is on its way out.)
func open_about() -> void:
	open_settings().show_about()


## Character: what the rider looks like and which bike, full screen (CharacterEditor).
func open_character() -> void:
	if get_node_or_null("CharacterEditor") == null:
		CharacterEditor.open(self)


func open_devices() -> void:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	_side.header(v, "Devices")
	var p := DevicesPanel.new()
	p.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(p)
	_side.show_content(v)


## How to ride: the coach shows pairing the trainer, riding, and Settings (CoachGuide).
func open_guide() -> void:
	CoachGuide.start(self)


## What the coach's guide points at: the Library's first workout, and the rider's button.
func guide_library() -> Control:
	show_tab("Library")
	return (_content as LibraryPage).first_card()


func guide_you() -> Control:
	return _you
