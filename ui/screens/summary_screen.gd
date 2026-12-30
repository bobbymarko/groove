extends Control
## Post-ride summary: the title over the world, then two panes side by side:
## the ride (its trace, the numbers in columns) and what to do with it (share
## it, with one checkbox per connected service; its screenshots; its file).
## Nothing is posted until Share is pressed.

var _journal_path := ""
var _ride: Dictionary = {}


func _ready() -> void:
	_journal_path = App.last_ride_journal
	var j := RideRecorder.load_journal(_journal_path) if _journal_path != "" else {}
	# A damaged file can hold anything under these names: only the right shapes are taken.
	var meta: Dictionary = j.get("meta") if j.get("meta") is Dictionary else {}
	var samples: Array = j.get("samples") if j.get("samples") is Array else []
	var end: Dictionary = j.get("end") if j.get("end") is Dictionary else {}
	_ride = {
		"journal": _journal_path, "fit": _journal_path.get_basename() + ".fit", "meta": meta,
		"samples": samples.size(), "trace": samples,
		"completed": bool(end.get("completed", false)), "finished": j.has("end"),
	}
	App.prompt_upload = false   # the Sharing card below is the prompt
	_build_ui()


func _build_ui() -> void:
	var backdrop := MenuBackdrop.new()   # a still moment in the realistic world
	backdrop.intro = false              # just after a ride: no slow opening, the numbers come first
	add_child(backdrop)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 28)
	add_child(margin)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 18)
	margin.add_child(v)

	var meta: Dictionary = _ride.meta
	var ftp := int(meta.get("ftp", App.ftp))
	var m := RideMetrics.compute(_ride.trace, ftp)

	# The title over the world: what was ridden, when; Home on the right.
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 16)
	v.add_child(head)
	var title_box := VBoxContainer.new()
	title_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_box.add_theme_constant_override("separation", 0)
	head.add_child(title_box)
	HudStyle.section_label(title_box, "Ride complete" if _ride.completed else "Ride ended", 12, HudStyle.CYAN if _ride.completed else HudStyle.ORANGE, 800)
	HudStyle.label(title_box, str(meta.get("workout", "Ride")), 34, 900)
	var when := RideRecorder.started_text(int(meta.get("started_at", 0)), meta.get("tz"))   # the ride's own clock (rides from before "tz": this computer's)
	HudStyle.label(title_box, "%s      FTP %d W" % [when, ftp], 13, 500, HudStyle.TEXT_DIM)
	var spotted := WildSpecies.spotted_line(App.last_ride_spotted)
	if spotted != "":
		HudStyle.label(title_box, spotted, 13, 500, HudStyle.TEXT_DIM)
	HudStyle.button(head, "Home", 16, func() -> void: App.go_to("res://ui/screens/home_screen.tscn"), "primary").size_flags_vertical = Control.SIZE_SHRINK_CENTER

	# Two panes side by side, the same height: the ride, and what to do with it.
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 18)
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL     # down to the page's foot; the trace takes the spare height
	v.add_child(cols)

	# The ride: its trace full bleed across the top, the numbers under it in
	# columns: the headline five, then the rest smaller.
	var ride := HudStyle.panel(cols, HudStyle.CARD, HudStyle.RADIUS, 0)
	if ride is GlassPanel:
		(ride as GlassPanel).set_padding(0, 0)
	ride.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ride.size_flags_stretch_ratio = 2.3
	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 0)
	ride.add_child(rv)
	var clip := RoundClip.new()
	clip.radius = RoundClip.card_radius()
	clip.custom_minimum_size.y = 190
	clip.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rv.add_child(clip)
	var trace := RideTrace.new()
	trace.show_background = false
	trace.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	trace.set_samples(_ride.trace, ftp)
	clip.add_child(trace)
	var pad := MarginContainer.new()
	for side in ["left", "right", "bottom"]:
		pad.add_theme_constant_override("margin_" + side, 24)
	pad.add_theme_constant_override("margin_top", 18)
	rv.add_child(pad)
	var nums := VBoxContainer.new()
	nums.add_theme_constant_override("separation", 14)
	pad.add_child(nums)
	var kcal := RideMetrics.kcal_from_kj(float(m.kj))
	var hr_avg := int(m.avg_heart_rate)
	var hr_max := int(m.max_heart_rate)
	var cad := int(m.avg_cadence)
	var on_target := RideMetrics.cadence_compliance(m)
	_stat_row(nums, [
		["Time", _fmt(int(m.duration_s)), ""],
		["Average", "%d" % int(m.avg_power), "W"],
		["Normalized", "%d" % int(m.normalized_power), "W"],
		["TSS", "%d" % int(round(float(m.tss))), ""],
		["Distance", App.distance_text(float(m.distance_m)), App.distance_unit().to_lower()],
	], true)
	HudStyle.divider(nums)
	_stat_row(nums, [
		["Max", "%d" % int(m.max_power), "W"],
		["Intensity", "%.2f" % float(m.intensity_factor), ""],
		["Work", "%d" % int(m.kj), "kJ"],
		["Energy", "%d" % int(round(kcal)), "kcal"],
		["Pizza", "%.1f" % RideMetrics.pizza_slices(kcal), "slices"],
	], false)
	_stat_row(nums, [
		["Heart", ("%d" % hr_avg) if hr_avg > 0 else "—", "bpm" if hr_avg > 0 else ""],
		["Heart max", ("%d" % hr_max) if hr_max > 0 else "—", "bpm" if hr_max > 0 else ""],
		["Cadence", ("%d" % cad) if cad > 0 else "—", "rpm" if cad > 0 else ""],
		["On cadence", ("%d" % int(round(on_target * 100.0))) if on_target >= 0.0 else "—", "%" if on_target >= 0.0 else ""],
		[],
	], false)

	# What to do with it: share it, its screenshots, its file.
	var act := HudStyle.panel(cols, HudStyle.CARD, HudStyle.RADIUS, 20)
	act.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	act.size_flags_stretch_ratio = 1.0
	var sv := VBoxContainer.new()
	sv.add_theme_constant_override("separation", 4)
	act.add_child(sv)
	# Sharing: same rows as the ride sheet, so the two never drift apart.
	var share := HudStyle.section(sv, "Share")
	var share_body := VBoxContainer.new()
	share_body.add_theme_constant_override("separation", 6)
	share.add_child(share_body)
	RidesPanel._fill_sharing(share_body, _ride)
	var on_change := func() -> void:
		if is_instance_valid(share_body):
			RidesPanel._fill_sharing(share_body, _ride)
	Sync.changed.connect(on_change)
	share_body.tree_exiting.connect(func() -> void: Sync.changed.disconnect(on_change))
	var shots := RidesPanel._screenshots(str(_ride.fit))
	if not shots.is_empty():
		var shots_box := HudStyle.section(sv, "Screenshots")
		var strip := GridContainer.new()
		strip.columns = 2
		strip.add_theme_constant_override("h_separation", 8)
		strip.add_theme_constant_override("v_separation", 8)
		shots_box.add_child(strip)
		for i in mini(shots.size(), 4):
			_thumb(strip, shots, i, Vector2(140, 79))
		for t in strip.get_children():          # each fills its column, 16:9
			var tr := t as TextureRect
			tr.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
			tr.clip_contents = true
			tr.resized.connect(func() -> void: tr.custom_minimum_size.y = roundf(tr.size.x * 9.0 / 16.0))
	var fill := Control.new()               # the file's button sits at the foot of the pane
	fill.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sv.add_child(fill)
	var fit_path := ProjectSettings.globalize_path(str(_ride.fit))
	var reveal_btn := HudStyle.button(sv, HudStyle.file_manager_label(), 13, func() -> void: OS.shell_show_in_file_manager(fit_path))
	reveal_btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	reveal_btn.tooltip_text = fit_path


const THUMB_MAX := 1024           ## px: a thumbnail's picture is halved until it is no wider (the Lightbox reads the whole shot)


## Clickable thumbnail: opens the Lightbox on that shot. A shot is a whole
## window as a PNG: a worker unpacks it and halves it down to a thumbnail's
## size (the screen would stand still meanwhile, and a 4K shot kept whole is
## 33 MB of picture drawn 300 px wide), and the picture arrives a moment after its box.
static func _thumb(strip: Control, shots: Array[String], i: int, size: Vector2) -> void:
	var file := ProjectSettings.globalize_path(shots[i])
	if not FileAccess.file_exists(file):
		return
	var tr := TextureRect.new()
	var id := tr.get_instance_id()
	var task := WorkerThreadPool.add_task(func() -> void:
		var img := Image.load_from_file(file)
		while img != null and img.get_width() > THUMB_MAX:
			img.shrink_x2()
		(func() -> void:
			var box := instance_from_id(id) as TextureRect
			if box == null:
				return                 # closed before the picture came
			if img == null:
				box.queue_free()       # not a picture after all: no empty box left to click
			else:
				box.texture = ImageTexture.create_from_image(img)).call_deferred())
	tr.tree_exiting.connect(func() -> void: WorkerThreadPool.wait_for_task_completion(task), CONNECT_ONE_SHOT)
	tr.custom_minimum_size = size
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.mouse_filter = Control.MOUSE_FILTER_STOP
	tr.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	tr.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			Lightbox.open(shots, i))
	tr.mouse_entered.connect(func() -> void: tr.modulate = Color(1.15, 1.15, 1.2))
	tr.mouse_exited.connect(func() -> void: tr.modulate = Color.WHITE)
	strip.add_child(tr)


## A row of numbers in equal columns, each a small caption over its value and
## unit. `big`: the headline row. An empty entry keeps its column empty.
func _stat_row(parent: Control, stats: Array, big: bool) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	parent.add_child(row)
	for st in stats:
		var cell := VBoxContainer.new()
		cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cell.add_theme_constant_override("separation", 0)
		row.add_child(cell)
		if st.is_empty():
			continue
		HudStyle.label(cell, str(st[0]), 12, 500, HudStyle.TEXT_DIM)
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 5)
		cell.add_child(h)
		var val := HudStyle.label(h, str(st[1]), 28 if big else 18, 900 if big else 500)
		if str(st[2]) != "":
			var u := HudStyle.label(h, str(st[2]), 13, 500, HudStyle.TEXT_DIM)
			HudStyle.share_baseline(h, val, u)


func _fmt(seconds: int) -> String:
	return "%d:%02d:%02d" % [seconds / 3600, (seconds % 3600) / 60, seconds % 60]
