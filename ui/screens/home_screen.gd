extends Control
## Home: a grid of workout cards with plan thumbnails. Click a card for the
## detail view; device status, recent rides and settings live around it.

var _files: Array[String] = []
var _fade: EdgeFade
var _list: VBoxContainer            # sections: planned days, then the library
var _grids: Array[GridContainer] = []
var _cal_status: Label
var _cards: Array[Control] = []      # tiles in build order, for the entrance cascade
var _filter_duration := 0            # 0 any, 1 under 30 min, 2 30-60, 3 over 60
var _filter_source := 0              # 0 all, 1 uploaded, 2 bundled
const FILTER_LABELS := ["Any duration", "Under 30 min", "30 to 60 min", "Over 60 min", "", "All workouts", "Uploaded", "Bundled"]
var _backdrop: MenuBackdrop
var _page: Control                    # everything but the backdrop and the footer
var _foot: Control
var _cascaded := false               # animate once per visit, not on every calendar refresh
var _devices_l: Label
var _error: Label
var _dialog: FileDialog
var _sheet: WorkoutSheet
var _route_sheet: RouteSheet
var _side: SideSheet          # settings / devices / rides
var _update_link: LinkButton  # footer: "Update to x.y.z", shown when a newer release exists


func _ready() -> void:
	_build_ui()
	_refresh_cards()
	Devices.trainer_changed.connect(func(_t: Trainer) -> void: _refresh_devices())
	Devices.heart_rate_sensor_changed.connect(func(_h: HeartRateSensor) -> void: _refresh_devices())
	Devices.status.connect(func(_s: String) -> void: _refresh_devices())
	_refresh_devices()
	_recover_unfinished()
	# A first start (no guide seen, no rides yet): the guide, once.
	if not App.guide_seen and App.list_rides().is_empty() and not App.dry_run:
		App.guide_seen = true
		App.save_settings()
		open_guide.call_deferred()
	Sync.calendar.updated.connect(_refresh_cards)
	App.route_scenery_ready.connect(func(_p: String) -> void: _refresh_cards())
	Sync.calendar.refresh_if_stale()


## Planned workouts from intervals.icu by day (today first, highlighted), then
## the local library. Without a linked account only the library shows.
func _refresh_cards() -> void:
	for c in _list.get_children():
		c.queue_free()
	_grids.clear()
	_cards.clear()
	_files = App.list_workout_files()
	var linked := Sync.intervals().is_configured()
	if linked:
		_add_training_plan()
	else:
		_add_onboarding()
	var lib := _section("Library", false, true)
	_add_open_card(lib)
	for f in _files:
		var w := WorkoutLoader.load_file(f, App.ftp)
		if w == null or not _passes_filter(w, f):
			continue
		_add_card(lib, w, f, false, true)   # flexible: shares the five-column grid with the plan
	var routes := _section("Routes", false)
	_add_import_route_card(routes)
	for rp in RouteLibrary.list():
		_add_route_card(routes, rp)
	# Room past the last row, so it can scroll clear of the fade at the bottom.
	var tail := Control.new()
	tail.custom_minimum_size.y = _fade.fade
	tail.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_list.add_child(tail)
	_cal_status.text = Sync.calendar.status if linked else ""
	_cal_status.visible = _cal_status.text != ""
	_relayout()
	if not _cascaded:
		_cascaded = true
		_cascade_in()


## The page comes in once the backdrop's camera has nearly settled: the header
## and section titles drift up into place, then the tiles fade and grow in one
## after another, quickly.
func _cascade_in() -> void:
	for c in _cards:
		c.modulate.a = 0.0
	_page.modulate.a = 0.0
	_foot.modulate.a = 0.0
	await get_tree().process_frame   # sizes are known now, so scaling can pivot on the centre
	if not is_inside_tree():
		return                      # the screen was replaced while we waited (dev launch options do this)
	if not _backdrop.is_revealed():
		await _backdrop.reveal
	if not is_inside_tree():
		return
	var rise := 18.0
	_page.offset_top += rise
	_page.offset_bottom += rise
	var page := create_tween().set_parallel(true).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	page.tween_property(_page, "modulate:a", 1.0, 0.6)
	page.tween_property(_page, "offset_top", _page.offset_top - rise, 0.8)
	page.tween_property(_page, "offset_bottom", _page.offset_bottom - rise, 0.8)
	page.tween_property(_foot, "modulate:a", 1.0, 0.6).set_delay(0.8)
	var delay := 0.25
	for c in _cards:
		if not is_instance_valid(c):
			continue
		c.pivot_offset = c.size * 0.5
		c.scale = Vector2(0.94, 0.94)
		var tw := create_tween().set_parallel(true).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
		tw.tween_property(c, "modulate:a", 1.0, 0.28).set_delay(delay)
		tw.tween_property(c, "scale", Vector2.ONE, 0.32).set_delay(delay)
		delay += 0.07


const PLAN_DAYS := 5
const CARD_HEIGHT := 196.0
const HEAD_SIZE := 17          ## section titles: bold, a step under the old 20
const CARD_PAD := 16           ## the text's margin on a card (its graph runs to the edges)

## "Training plan": one row of the next five days, each a column with a day
## subhead and that day's planned rides, or an equally sized "Nothing planned" box.
func _add_training_plan() -> void:
	HudStyle.section_label(_list, "Training plan", HEAD_SIZE, HudStyle.CYAN, 800)
	var today := IntervalsCalendar.today()
	var by_date: Dictionary = {}
	for day in Sync.calendar.by_day():
		by_date[str(day.date)] = day.entries
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_child(row)
	for i in PLAN_DAYS:
		var date := IntervalsCalendar.date_offset(today, i)
		var is_today := i == 0
		var col := VBoxContainer.new()
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.size_flags_stretch_ratio = 1.0
		col.add_theme_constant_override("separation", 8)
		row.add_child(col)
		var label := IntervalsCalendar.day_label(date, today)
		if "," in label:
			label = label.split(",")[0]   # "Wednesday, Sep 9" -> "Wednesday"
		HudStyle.section_label(col, label, 12, HudStyle.ORANGE if is_today else HudStyle.TEXT_DIM)
		var entries: Array = by_date.get(date, [])
		var shown := 0
		for e in entries:
			var w := WorkoutLoader.load_file(str(e.path), App.ftp)
			if w != null:
				_add_card(col, w, str(e.path), is_today, true)
				shown += 1
		if shown == 0:
			_add_empty_card(col)


## No intervals.icu yet: say what linking gets you and point at Settings.
func _add_onboarding() -> void:
	HudStyle.section_label(_list, "Training plan", HEAD_SIZE, HudStyle.CYAN, 800)
	var card := HudStyle.panel(_list, HudStyle.CARD, HudStyle.RADIUS, 16)
	card.add_theme_stylebox_override("panel", HudStyle.flat(HudStyle.CARD, HudStyle.RADIUS, 20, 18, HudStyle.BORDER))
	card.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	card.custom_minimum_size.x = 720
	_cards.append(card)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 20)
	card.add_child(h)
	HudStyle.icon(h, "signal", 44, HudStyle.CYAN).size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 6)
	h.add_child(v)
	HudStyle.label(v, "Connect intervals.icu for live training", 20, 900)
	var body := HudStyle.label(v, "Link your account and the next five days of planned rides show up here, ready to ride, with today's workout first. Finished rides can be shared back too.", 14, 500, HudStyle.TEXT_DIM)
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	v.add_child(row)
	HudStyle.button(row, "Connect in Settings", 13, open_settings, "primary")
	HudStyle.label(row, "or upload a workout file below", 13, 500, HudStyle.TEXT_DIM).size_flags_vertical = Control.SIZE_SHRINK_CENTER


func _add_empty_card(parent: Control) -> void:
	var card := HudStyle.panel(parent, Color(HudStyle.CARD, 0.45), HudStyle.RADIUS, 16)
	card.add_theme_stylebox_override("panel", HudStyle.flat(Color(HudStyle.CARD, 0.45), HudStyle.RADIUS, 16, 16, HudStyle.BORDER))
	card.custom_minimum_size = Vector2(0, CARD_HEIGHT)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cards.append(card)
	# An empty slot says it by being empty.


## Three-dot menu in a card's top-right corner: Ride (straight to the scene
## picker) or Delete (confirmed; the file moves to workouts/deleted, never destroyed).
func _add_card_menu(card: PanelContainer, w: Workout, path: String) -> void:
	_corner_menu_button(card, func(menu: GlassMenu) -> void:
		menu.add_item("Ride", 0)
		menu.add_item("Delete", 1)
		menu.id_pressed.connect(func(id: int) -> void:
			if id == 0:
				_sheet.choose_scene(false, w)
			else:
				_confirm_delete(w, path)))


## The "…" button in a card's top-right corner. A PanelContainer stretches
## every child over the whole card, so the button sits in a pass-through layer.
## `fill` puts the items in a fresh GlassMenu each time it opens.
func _corner_menu_button(card: PanelContainer, fill: Callable) -> void:
	var layer := Control.new()
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(layer)
	var btn := HudStyle.icon_button(layer, "more", func() -> void: pass, 18)
	btn.pressed.connect(func() -> void:
		var menu := GlassMenu.new()
		fill.call(menu)
		menu.popup_below(btn, true))
	btn.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	btn.offset_left = -46.0
	btn.offset_right = -10.0
	btn.offset_top = 8.0
	btn.offset_bottom = 36.0


func _confirm_delete(w: Workout, path: String) -> void:
	var dlg := ConfirmationDialog.new()
	dlg.title = "Delete workout?"
	dlg.dialog_text = "%s will move to the deleted folder. Nothing is erased." % w.name
	dlg.ok_button_text = "Delete"
	dlg.cancel_button_text = "Keep"
	dlg.confirmed.connect(func() -> void:
		if App.delete_workout(path):
			_refresh_cards()
		else:
			_error.text = "Could not move %s" % path.get_file())
	add_child(dlg)
	dlg.popup_centered()


## Header button with an icon and an uppercase word.
func _nav_button(parent: Control, icon_name: String, text: String, on_pressed: Callable) -> Button:
	var b := HudStyle.button(parent, text, 13, on_pressed)
	b.icon = HudStyle.icon_texture(icon_name)
	b.expand_icon = true
	b.add_theme_constant_override("icon_max_width", 22)
	b.add_theme_constant_override("h_separation", 8)
	if not HudStyle.is_sprite(icon_name):
		for st in ["icon_normal_color", "icon_hover_color", "icon_pressed_color", "icon_focus_color"]:
			b.add_theme_color_override(st, HudStyle.CYAN)
	return b


func _passes_filter(w: Workout, path: String) -> bool:
	var minutes := w.total_duration() / 60.0
	match _filter_duration:
		1: if minutes >= 30.0: return false
		2: if minutes < 30.0 or minutes > 60.0: return false
		3: if minutes <= 60.0: return false
	match _filter_source:
		1: if not App.is_user_workout(path): return false
		2: if App.is_user_workout(path): return false
	return true


## Filter menu on the Library header: one duration choice, one source choice.
func _filter_menu(parent: Control) -> void:
	var active := _filter_duration != 0 or _filter_source != 0
	var btn := HudStyle.icon_button(parent, "filter", func() -> void: pass, 18, "secondary" if active else "ghost")
	btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	# The menu hangs directly off the button's bottom-left corner.
	btn.pressed.connect(func() -> void:
		var menu := GlassMenu.new()
		for i in FILTER_LABELS.size():
			if FILTER_LABELS[i] == "":
				menu.add_separator()
			else:
				menu.add_radio_check_item(FILTER_LABELS[i], i, i == _filter_duration or i == 5 + _filter_source)
		menu.id_pressed.connect(func(id: int) -> void:
			if id <= 3:
				_filter_duration = id
			else:
				_filter_source = id - 5
			_refresh_cards())
		menu.popup_below(btn))


## Section title in display type (the day labels below it stay small UI type).
func _section(title: String, highlight: bool, with_filter := false) -> GridContainer:
	if not _list.get_children().is_empty():
		var gap := Control.new()
		gap.custom_minimum_size.y = 6
		_list.add_child(gap)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)
	_list.add_child(head)
	HudStyle.section_label(head, title, HEAD_SIZE, HudStyle.ORANGE if highlight else HudStyle.CYAN, 800)
	if with_filter:
		_filter_menu(head)   # sits right after the word
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(spacer)
	var grid := GridContainer.new()
	grid.add_theme_constant_override("h_separation", 16)
	grid.add_theme_constant_override("v_separation", 16)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_child(grid)
	_grids.append(grid)
	return grid


## Every grid uses the training plan's five columns so the two sections line up.
func _relayout() -> void:
	for g in _grids:
		g.columns = PLAN_DAYS


## flexible: fill the parent's width (plan columns) instead of a fixed card width.
func _add_card(parent: Control, w: Workout, path: String, highlight: bool, flexible := false) -> void:
	var card := _bleed_card(parent, HudStyle.CARD)
	# Today's card looks like every other card; the orange subhead marks the day.
	card.custom_minimum_size = Vector2(0.0 if flexible else 300.0, CARD_HEIGHT)
	if flexible:
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var graph := WorkoutGraph.new()
	graph.custom_minimum_size = Vector2(0.0 if flexible else 300.0, 96)
	graph.show_background = false        # the card is its ground; the groove runs edge to edge
	graph.show_marker = false
	graph.set_workout(w)
	var text := _card_body(card, graph)
	var name_l := HudStyle.label(text, w.name, 16, 700, HudStyle.CYAN)
	name_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	if App.is_user_workout(path):
		_add_card_menu(card, w, path)
	var est := WorkoutSummary.estimates(w, App.ftp)
	var meta_l := HudStyle.label(text, "%s   %s   %d TSS" % [WorkoutSummary.duration(w.total_duration()), WorkoutSummary.headline(w, App.ftp), int(round(est.tss))], 13, 500, HudStyle.TEXT_DIM)
	meta_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS   # text never widens the column
	card.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			_sheet.open(WorkoutLoader.load_file(path, App.ftp)))
	card.mouse_entered.connect(func() -> void: card.modulate = Color(1.15, 1.15, 1.2))
	card.mouse_exited.connect(func() -> void: card.modulate = Color.WHITE)


## A card with no padding of its own: what is in it decides its margins.
func _bleed_card(parent: Control, fill: Color) -> PanelContainer:
	var card := HudStyle.panel(parent, fill, HudStyle.RADIUS, 0)
	card.add_theme_stylebox_override("panel", HudStyle.flat(fill, HudStyle.RADIUS, 0, 0, HudStyle.BORDER))
	if card is GlassPanel:
		(card as GlassPanel).set_padding(0, 0)
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	_cards.append(card)
	return card


## A card's picture (graph or profile) full bleed: edge to edge, starting
## just under the curve of the card's top corners so nothing pokes past them
## (a clip mask can't be used: the list is already masked by its EdgeFade,
## and Godot doesn't nest those). Under it, a padded box for the text, which
## is returned.
func _card_body(card: PanelContainer, picture: Control) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 0)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(v)
	var top := MarginContainer.new()
	top.add_theme_constant_override("margin_top", int(RoundClip.card_radius() * 0.75))
	top.size_flags_vertical = Control.SIZE_EXPAND_FILL   # spare height goes into the picture, not under the text
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.clip_contents = true      # the line's round ends stop at the card's sides (a plain rect clip: below the corners the sides are straight)
	v.add_child(top)
	picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(picture)
	var m := MarginContainer.new()
	m.mouse_filter = Control.MOUSE_FILTER_IGNORE
	m.add_theme_constant_override("margin_left", CARD_PAD)
	m.add_theme_constant_override("margin_right", CARD_PAD)
	m.add_theme_constant_override("margin_top", 6)
	m.add_theme_constant_override("margin_bottom", CARD_PAD - 2)
	v.add_child(m)
	var text := VBoxContainer.new()
	text.add_theme_constant_override("separation", 2)
	text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	m.add_child(text)
	return text


func _add_open_card(grid: GridContainer) -> void:
	var card := HudStyle.panel(grid, Color(HudStyle.CARD, 0.5), HudStyle.RADIUS, 16)
	card.add_theme_stylebox_override("panel", HudStyle.flat(Color(HudStyle.CARD, 0.5), HudStyle.RADIUS, 16, 16, HudStyle.BORDER))
	card.custom_minimum_size = Vector2(0, CARD_HEIGHT)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	_cards.append(card)
	var c := CenterContainer.new()
	c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(c)
	var l := HudStyle.label(c, "+  Upload workout" if HudStyle.glass else "+  UPLOAD WORKOUT", 14, 700, HudStyle.CYAN)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			_on_open_pressed())
	card.mouse_entered.connect(func() -> void: card.modulate = Color(1.2, 1.2, 1.25))
	card.mouse_exited.connect(func() -> void: card.modulate = Color.WHITE)


func _refresh_devices() -> void:
	var parts: Array[String] = []
	var t := Devices.trainer
	if t != null and not (t is SimulatedTrainer):
		parts.append("%s %s" % [t.display_name(), "connected" if t.is_device_connected() else "reconnecting…"])
	elif Devices.remembered.has("trainer"):
		parts.append("Looking for %s…" % Devices.remembered.trainer.name)
	else:
		parts.append("No trainer paired")
	var h := Devices.heart_rate
	if h != null and not (h is SimulatedHeartRate):
		parts.append("%s %s" % [h.display_name(), "connected" if h.is_device_connected() else "reconnecting…"])
	_devices_l.text = "      ".join(parts)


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
			jf.seek_end()
			jf.store_line(JSON.stringify({"end": {"ended_at": int(samples[-1].t), "completed": false, "recovered": true}}))
			jf.close()
		_error.text = "Recovered an unfinished ride: %s" % str(meta.get("workout", path.get_file()))


func _add_import_route_card(grid: GridContainer) -> void:
	var card := HudStyle.panel(grid, Color(HudStyle.CARD, 0.5), HudStyle.RADIUS, 16)
	card.add_theme_stylebox_override("panel", HudStyle.flat(Color(HudStyle.CARD, 0.5), HudStyle.RADIUS, 16, 16, HudStyle.BORDER))
	card.custom_minimum_size = Vector2(0, CARD_HEIGHT)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	_cards.append(card)
	var c := CenterContainer.new()
	c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(c)
	var l := HudStyle.label(c, "+  IMPORT GPX ROUTE", 14, 700, HudStyle.CYAN)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			_on_open_pressed())
	card.mouse_entered.connect(func() -> void: card.modulate = Color(1.2, 1.2, 1.25))
	card.mouse_exited.connect(func() -> void: card.modulate = Color.WHITE)


## A route's card: height profile over its scenery band, name, distance and climb.
func _add_route_card(grid: GridContainer, path: String) -> void:
	var r := RouteLibrary.load_route(path)
	if r == null:
		return
	var card := _bleed_card(grid, HudStyle.CARD)
	card.custom_minimum_size = Vector2(0.0, CARD_HEIGHT)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var prof := RouteProfile.new()
	prof.custom_minimum_size = Vector2(0.0, 96)
	prof.set_route(r)
	var v := _card_body(card, prof)
	var name_l := HudStyle.label(v, r.name, 16, 700, HudStyle.CYAN)
	name_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var meta := "%s %s   %d m climb" % [App.distance_text(r.length), App.distance_unit().to_lower(), int(round(r.climb))]
	if App.is_looking_up(path):
		meta = "%s %s   looking up the scenery…" % [App.distance_text(r.length), App.distance_unit().to_lower()]
	var meta_l := HudStyle.label(v, meta, 13, 500, HudStyle.TEXT_DIM)
	meta_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	if App.is_looking_up(path):
		var cb := func(_f: float) -> void:
			if App.is_looking_up(path):
				meta_l.text = "%s %s   %s" % [App.distance_text(r.length), App.distance_unit().to_lower(),
					App.lookup_status().to_lower() if App.lookup_status() != "" else "waiting to look up the scenery…"]
		App.lookup_progress.connect(cb)
		meta_l.tree_exiting.connect(func() -> void: App.lookup_progress.disconnect(cb))   # cards are rebuilt often
	_corner_menu_button(card, func(menu: GlassMenu) -> void:
		menu.add_item("Ride", 0)
		menu.add_item("Delete", 1)
		menu.id_pressed.connect(func(id: int) -> void:
			if id == 0:
				_route_sheet.open(path)
			else:
				var dlg := ConfirmationDialog.new()
				dlg.title = "Delete route?"
				dlg.dialog_text = "%s will move to the deleted folder. Nothing is erased." % r.name
				dlg.ok_button_text = "Delete"
				dlg.cancel_button_text = "Keep"
				dlg.confirmed.connect(func() -> void:
					RouteLibrary.delete(path)
					_refresh_cards())
				add_child(dlg)
				dlg.popup_centered()))
	card.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			_route_sheet.open(path))
	card.mouse_entered.connect(func() -> void: card.modulate = Color(1.15, 1.15, 1.2))
	card.mouse_exited.connect(func() -> void: card.modulate = Color.WHITE)


func _on_open_pressed() -> void:
	_dialog.popup_centered_ratio(0.7)


func _on_file_chosen(path: String) -> void:
	if RouteLibrary.supported(path):
		var dest := RouteLibrary.import(path)
		if dest == "":
			_error.text = "Could not load %s: %s" % [path.get_file(), RouteLibrary.last_error]
			return
		App.look_up_route(dest)
		_refresh_cards()
		_route_sheet.open(dest)
		return
	var w := WorkoutLoader.load_file(path, App.ftp)
	if w == null:
		_error.text = "Could not load %s: %s" % [path.get_file(), WorkoutLoader.last_error]
		return
	var dest := App.USER_WORKOUTS_DIR.path_join(path.get_file())
	DirAccess.copy_absolute(path, ProjectSettings.globalize_path(dest))
	_refresh_cards()


func _build_ui() -> void:
	_backdrop = MenuBackdrop.new()   # a still moment in the realistic world; the page comes in as it settles
	add_child(_backdrop)
	var margin := MarginContainer.new()
	_page = margin
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 28)
	add_child(margin)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	margin.add_child(v)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)
	v.add_child(head)
	var title := TextureRect.new()
	title.texture = load("res://assets/images/groove-wordmark-transparent.png")
	title.custom_minimum_size = Vector2(212, 46)
	title.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	title.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT
	title.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	_devices_l = HudStyle.label(head, "", 13, 500, HudStyle.TEXT_DIM)
	_devices_l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_nav_button(head, "bike", "How to ride", open_guide)
	_nav_button(head, "person", "Character", open_character)
	_nav_button(head, "bluetooth", "Devices", open_devices)   # beside the device status text
	_nav_button(head, "history", "Rides", open_rides)
	_nav_button(head, "gear", "Settings", open_settings)

	_cal_status = HudStyle.label(v, "", 13, 500, HudStyle.TEXT_DIM)
	_cal_status.visible = false
	# The list melts away toward the bottom of the page instead of ending on a line.
	var fade := EdgeFade.new()
	_fade = fade
	fade.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(fade)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	fade.add_child(scroll)
	_list = VBoxContainer.new()
	_list.add_theme_constant_override("separation", 10)
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_list)
	resized.connect(_relayout)

	_error = HudStyle.label(v, "", 14, 500, Color(1, 0.6, 0.6))
	# Footer, bottom-right corner of the page: update notice (when there is one) and the licence link.
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 18)
	add_child(foot)
	_foot = foot
	foot.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	foot.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	foot.grow_vertical = Control.GROW_DIRECTION_BEGIN
	foot.offset_right = -28.0            # flush with the grid's right edge (the page margin)
	foot.offset_bottom = -20.0
	_update_link = HudStyle.link(foot, "", open_update, 12)
	_update_link.add_theme_font_size_override("font_size", 11)
	_update_link.visible = false
	var lic := HudStyle.link(foot, "License", open_licenses, 12)
	lic.add_theme_font_size_override("font_size", 11)   # below the TV floor on purpose: a quiet footer link
	for st in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		lic.add_theme_color_override(st, HudStyle.TEXT_DIM if st == "font_color" else HudStyle.TEXT)
	Updates.checked.connect(func(_a: bool, _m: String) -> void: _refresh_update_link())
	_refresh_update_link()
	lic.offset_left = -28.0 - lic.get_combined_minimum_size().x
	lic.offset_top = -20.0 - lic.get_combined_minimum_size().y

	_dialog = FileDialog.new()
	_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_dialog.use_native_dialog = true
	_dialog.filters = PackedStringArray([WorkoutLoader.FILTER, RouteLibrary.FILTER])
	_dialog.file_selected.connect(_on_file_chosen)
	add_child(_dialog)

	_sheet = WorkoutSheet.new()
	_sheet.name = "WorkoutSheet"
	_sheet.import_route_requested.connect(_on_open_pressed)
	add_child(_sheet)
	_route_sheet = RouteSheet.new()
	_route_sheet.name = "RouteSheet"
	add_child(_route_sheet)
	_side = SideSheet.new()
	_side.name = "SideSheet"
	_side.width = 740.0   # pixel type is wide; settings rows need the room
	add_child(_side)


func _refresh_update_link() -> void:
	if _update_link == null:
		return
	_update_link.visible = Updates.update_available()
	if _update_link.visible:
		_update_link.text = "Update to %s" % Updates.latest.version


## The Update sheet (R36): notes, and install on macOS or a download link elsewhere.
func open_update() -> void:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	_side.header(v, "Update")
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


func open_settings() -> void:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	_side.header(v, "Settings")
	var p := SettingsPanel.new()
	p.name = "SettingsPanel"
	p.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(p)
	_side.show_content(v)
	# FTP changes the card estimates.
	if not _side.closed.is_connected(_refresh_cards):
		_side.closed.connect(_refresh_cards)


## The app menu's "About Groove": Settings, scrolled to the version.
func open_about() -> void:
	open_settings()
	var p := _side.find_child("SettingsPanel", true, false) as SettingsPanel
	if p:
		p.show_about()


## Character: what the rider looks like and which bike (CharacterPanel).
func open_character() -> void:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	_side.header(v, "Character")
	var p := CharacterPanel.new()
	p.name = "CharacterPanel"
	p.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(p)
	_side.show_content(v)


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


## The Library's first workout card (else the Library), for the coach's guide to point at.
func guide_library() -> Control:
	if _grids.is_empty():
		return null
	var lib := _grids[0]
	return (lib.get_child(1) if lib.get_child_count() > 1 else lib) as Control


func open_rides() -> void:
	RidesPanel.open_in(_side, true)
