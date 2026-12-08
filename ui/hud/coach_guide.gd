class_name CoachGuide
extends Control
## "How to ride", told by the coach: a speech bubble with the coach's portrait
## at the bottom of the screen, one bit at a time. Each bit waits for a click (or
## Space, Enter or Right; Left goes back, Esc stops), and a glowing frame shows
## the button or setting it is talking about, opening Devices or Settings when
## it needs to. Covers pairing the trainer, riding, and a tour of Settings.
## Opens by itself on a first start (no rides yet), and from Home's How to ride.

const SHEET_WIDTH := 740.0     ## Home's side sheet (HomeScreen._build_ui)
const BUBBLE_WIDTH := 820.0
const EDGE := 32.0             ## the bubble's gap from the screen's edges
const DIM := Color(0, 0, 0, 0.3)

var home: Control
var _steps: Array[Dictionary] = []
var _i := -1
var _busy := false             ## a step is still opening a sheet or finding its target
var _target: Control           ## what the glowing frame is around (null: none)
var _time := 0.0
var _dock: VBoxContainer       ## holds the bubble at the bottom (or the top) of the screen
var _coach: CoachDialog
var _count: Label
var _back: Button


## The guide over `home`, from its first bit. Only one at a time.
static func start(on: Control) -> void:
	for c in on.get_children():
		if c is CoachGuide:
			return
	var g := CoachGuide.new()
	g.name = "CoachGuide"
	g.home = on
	on.add_child(g)


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP     # nothing under the guide is clicked while it talks
	_build_steps()
	var copy := BackBufferCopy.new()             # the glass bubble frosts what is behind it (as SideSheet does)
	copy.copy_mode = BackBufferCopy.COPY_MODE_VIEWPORT
	add_child(copy)
	_dock = VBoxContainer.new()
	_dock.mouse_filter = Control.MOUSE_FILTER_PASS
	add_child(_dock)
	_coach = CoachDialog.new()
	_coach.mouse_filter = Control.MOUSE_FILTER_PASS   # a click on the bubble goes on, too
	_dock.add_child(_coach)
	_coach.custom_minimum_size.x = 0.0           # the dock sets the width
	_coach.label.add_theme_font_size_override("font_size", HudStyle.snap_size(21))   # the ride's size is for a glance; these are read
	var text_box := _coach.label.get_parent()
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 10)
	text_box.add_child(foot)
	_count = HudStyle.label(foot, "", 12, 500, HudStyle.TEXT_DIM)
	_count.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_count.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_back = HudStyle.button(foot, "Back", 12, back)
	HudStyle.button(foot, "Skip guide", 12, finish)
	_go(0)


## Each bit: what the coach says, what it points at, and what it opens first.
## A target is a Callable returning the Control to frame, or null for none.
func _build_steps() -> void:
	_say("Hi, I'm your coach! I'll show you how to get your trainer connected and go for a ride. Click anywhere, or press Space, to go on.")

	# Wake up the trainer
	_say("First, wake up your trainer. Plug it in and turn the pedals a few times, so it starts sending over Bluetooth. Check that Bluetooth is on for this computer, too.")
	_say("Close any other app that uses the trainer, like Zwift or the trainer's own phone app. A trainer only talks to one app at a time.")

	# Pair it
	_say("Now let's pair it. Pairing happens in Devices, up here. I'll open it for you.",
		_button.bind(home, "Devices"), _close_sheet)
	_say("Devices starts looking by itself when it opens; if it stops, press Scan to look again. After a few seconds your trainer shows up in the list below, usually with its brand in the name, like KICKR, Tacx or Elite.",
		_sheet_button.bind("Scan|Stop scan"), _open.bind("open_devices"))
	_say("Click your trainer in this list...", _sheet_find.bind("ItemList"))
	_say("...then press Connect selected.", _sheet_button.bind("Connect selected"))
	_say("The Trainer card then says Connected, and shows your watts when you pedal. Groove remembers your trainer and connects to it by itself next time.",
		_devices_card.bind("Trainer"))
	_say("Got a heart-rate strap? It pairs the same way: wet its contacts, put it on, press Scan, pick it and press Connect selected. You don't need one, though.",
		_devices_card.bind("Heart rate"))
	_say("No trainer yet? Use simulator rides with a pretend one, so you can try everything out first.",
		_sheet_button.bind("Use simulator"))

	# FTP
	_say("Next, your FTP. That's the most power you can hold for about an hour. It lives in Settings, up here.",
		_button.bind(home, "Settings"), _close_sheet)
	_say("Type your FTP here, in watts. Every workout's targets are a share of it, so a good number makes workouts feel just right.",
		_setting.bind("FTP"), _open_settings.bind(0))
	_say("Not sure what yours is? Ride the Ramp Test workout. It gets harder every minute until you can't keep up. Your FTP is about three quarters of the watts of the last full minute you finished.",
		_setting.bind("FTP"))

	# Pick a workout
	_say("Time to pick a workout. Click any card in the Library to see its blocks, then press Ride.",
		func() -> Control: return home.call("guide_library") as Control, _close_sheet)
	_say("Then choose where to ride: one of the worlds, or a route you imported from a GPX file. Press Ride again and you're off!")

	# Ride
	_say("When you ride, the workout starts as soon as you pedal, and pauses by itself when you stop.")
	_say("With ERG on, the trainer sets the resistance for you. Keep your legs turning steadily and it holds the target watts, whatever gear you're in. Turn ERG off to use your gears yourself.")
	_say("I'll tell you what's coming up while you ride. Move the mouse to show the buttons: Start, Skip, ERG, Devices, End and Home.")
	_say("Some handy keys while you ride: Space pauses or carries on. Up and Down make the workout 1% harder or easier, or 5% with Shift held. E turns ERG on or off, and S skips to the next block.")
	_say("Left and Right turn the camera, and 0 puts it back behind you. H hides the numbers, D opens Devices, F11 is full screen, and Esc ends the ride early. It's still saved!")

	# After the ride
	_say("When you finish, you'll see a summary: your time, watts, heart rate and how hard it was. Every ride is kept here, under Rides.",
		_button.bind(home, "Rides"))

	# Settings, tab by tab
	_say("Last, a quick tour of Settings, so you know where everything is. Let's open it.",
		_button.bind(home, "Settings"))
	_say("Settings has two tabs along the top. This one is Rider & sync, about you and your accounts.",
		_settings_tab.bind(0), _open_settings.bind(0))
	_say("FTP, which you know now: your power for about an hour, in watts.", _setting.bind("FTP"))
	_say("Your weight, in kg or lbs. It decides how fast you go, and how much hills slow you down. Picking lbs also shows speed in mph and distance in miles.",
		_setting.bind("Weight"))
	_say("Auto-pause. On: the workout starts when you pedal and pauses when you stop. Off: only the Start and Pause buttons do that.",
		_setting.bind("Auto-pause"))
	_say("Coach voice: download it once, and I read my notes out loud during rides. You can pick my voice and how loud I am, or turn Read aloud off.",
		_setting.bind("Coach voice", true))
	_say("intervals.icu: paste your API key from intervals.icu here, and the workouts planned for your next five days show on the home screen.",
		_setting.bind("intervals.icu", true))
	_say("Strava: connect your account to post finished rides there. It needs a free Strava API app of your own; the grey text in this box says how to make one.",
		_setting.bind("Strava", true))
	_say("About shows which version of Groove you have. Check now looks for a newer one.",
		_setting.bind("About", true))
	_say("The other tab is Look, for how the game looks.",
		_settings_tab.bind(1), _open_settings.bind(1))
	_say("Look is how the world is drawn: Realistic, Smooth or Pixel.", _setting.bind("Look"))
	_say("Quality is for the Realistic look. Pick Low if rides stutter, or High if your computer is fast. It changes from your next ride.",
		_setting.bind("Quality"))
	_say("Time of day: Live follows your clock, or you can keep it morning, noon, sunset or night.",
		_setting.bind("Time of day"))
	_say("Ride HUD is how the numbers are laid out while you ride: Groove's own, or like Zwift's.",
		_setting.bind("Ride HUD"))
	_say("FPS readout shows in the corner how many pictures a second the game draws, to check it runs smoothly.",
		_setting.bind("FPS readout"))
	_say("Under those there's a preview of the world, so you see each change straight away. With Smooth or Pixel, a Scene tuning box follows, with sliders for the sun, shadows and fog.",
		_setting.bind("Scene tuning", true))

	_say("That's everything! To see this again, press How to ride, up here. Have a great ride!",
		_button.bind(home, "How to ride"), _close_sheet)


func _say(text: String, target := Callable(), before := Callable()) -> void:
	_steps.append({"text": text, "target": target, "before": before})


# --- Going through the steps ---------------------------------------------------

func _go(i: int) -> void:
	_busy = true
	_i = i
	var s: Dictionary = _steps[i]
	_target = null
	if (s.before as Callable).is_valid():
		(s.before as Callable).call()
	_coach.say(s.text, 0.0)
	_count.text = "%d of %d" % [i + 1, _steps.size()]
	_back.disabled = i == 0
	# The sheet a step opens builds its rows over a frame or two before they can be found.
	await get_tree().process_frame
	await get_tree().process_frame
	if not is_inside_tree() or _i != i:
		return
	if (s.target as Callable).is_valid():
		_target = (s.target as Callable).call() as Control
		if _target:
			_scroll_to(_target)
	_busy = false


func next() -> void:
	if _busy:
		return
	if _coach.is_typing():       # the first click shows the whole line, the next goes on
		_coach.finish_typing()
	elif _i + 1 < _steps.size():
		_go(_i + 1)
	else:
		finish()


func back() -> void:
	if not _busy and _i > 0:
		_go(_i - 1)


func finish() -> void:
	_close_sheet()
	queue_free()


func _gui_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
		accept_event()
		next()


func _input(e: InputEvent) -> void:
	if not (e is InputEventKey and e.pressed and not e.echo):
		return
	match (e as InputEventKey).keycode:
		KEY_SPACE, KEY_ENTER, KEY_KP_ENTER, KEY_RIGHT:
			next()
		KEY_LEFT:
			back()
		KEY_ESCAPE:
			finish()
		_:
			return
	get_viewport().set_input_as_handled()


# --- Where things are ------------------------------------------------------------

func _side() -> SideSheet:
	return home.get_node_or_null("SideSheet") as SideSheet


func _close_sheet() -> void:
	var s := _side()
	if s and s.is_open():
		s.close()


func _open(method: String) -> void:
	home.call(method)


## Settings on tab `tab` (0 Rider & sync, 1 Look), opened only if it is not open already.
func _open_settings(tab: int) -> void:
	var p := _settings()
	if p == null or not _side().is_open():
		home.call("open_settings")
		p = _settings()
	if p:
		p.show_page(tab)


func _settings() -> SettingsPanel:
	var s := _side()
	return s.find_child("SettingsPanel", true, false) as SettingsPanel if s else null


func _setting(what: String, card := false) -> Control:
	var p := _settings()
	return p.guide_target(what, card) if p else null


func _settings_tab(i: int) -> Control:
	var p := _settings()
	return p.tab_button(i) if p else null


## A visible button under `root` whose words are `text` (any case: pixel type shows capitals),
## or one of its "|"-separated choices (a button that changes its words).
func _button(root: Node, text: String) -> Control:
	if root == null:
		return null
	var words := text.to_lower().split("|")
	for b in root.find_children("*", "Button", true, false):
		if (b as Button).text.to_lower() in words and (b as Button).is_visible_in_tree():
			return b
	return null


func _sheet_button(text: String) -> Control:
	return _button(_side(), text)


func _sheet_find(type: String) -> Control:
	var s := _side()
	var found := s.find_children("*", type, true, false) if s else []
	return found[0] as Control if not found.is_empty() else null


## A card in Devices, by its heading.
func _devices_card(heading: String) -> Control:
	var s := _side()
	if s == null:
		return null
	for l in s.find_children("*", "Label", true, false):
		if (l as Label).text.to_lower() == heading.to_lower() and (l as Label).is_visible_in_tree():
			var box := l.get_parent()
			return (box.get_parent() if box.get_parent() is PanelContainer else box) as Control
	return null


## Scroll whatever scrolls the target so all of it shows.
func _scroll_to(c: Control) -> void:
	var p := c.get_parent()
	while p:
		if p is ScrollContainer:
			(p as ScrollContainer).ensure_control_visible(c)
			return
		p = p.get_parent()


# --- Drawing -------------------------------------------------------------------

func _process(delta: float) -> void:
	_time += delta
	# Home rebuilds its cards when a sheet closes: find the new one.
	if not _busy and _i >= 0 and (_target == null or not is_instance_valid(_target)):
		var find: Callable = _steps[_i].target
		if find.is_valid():
			_target = find.call() as Control
	_place_bubble()
	queue_redraw()


## Bottom of the screen, out of the way: left of the sheet when one is open, and
## at the top instead when the thing pointed at is down where the bubble would be.
func _place_bubble() -> void:
	var vp := size
	var sheet_open := _side() != null and _side().is_open()
	var w := BUBBLE_WIDTH
	var left := (vp.x - w) * 0.5
	if sheet_open:
		w = clampf(vp.x - SHEET_WIDTH - EDGE * 2.0, 420.0, BUBBLE_WIDTH)
		left = EDGE
	_dock.position = Vector2(left, EDGE)
	_dock.size = Vector2(w, vp.y - EDGE * 2.0)
	var t := _target_rect()
	var bubble_h := _coach.size.y
	var low := t.size != Vector2.ZERO and t.end.y > vp.y - EDGE - bubble_h - 24.0 \
		and t.position.x < left + w and t.end.x > left
	_dock.alignment = BoxContainer.ALIGNMENT_BEGIN if low else BoxContainer.ALIGNMENT_END


func _target_rect() -> Rect2:
	if _target == null or not is_instance_valid(_target) or not _target.is_visible_in_tree():
		return Rect2()
	var r := _target.get_global_rect()
	return Rect2(r.position - global_position, r.size).grow(8.0)


## The screen dimmed a little, but not where the frame is; then the frame, softly pulsing.
func _draw() -> void:
	var t := _target_rect()
	if t.size == Vector2.ZERO:
		draw_rect(Rect2(Vector2.ZERO, size), DIM)
		return
	t = t.intersection(Rect2(Vector2.ZERO, size))
	draw_rect(Rect2(0, 0, size.x, t.position.y), DIM)
	draw_rect(Rect2(0, t.end.y, size.x, size.y - t.end.y), DIM)
	draw_rect(Rect2(0, t.position.y, t.position.x, t.size.y), DIM)
	draw_rect(Rect2(t.end.x, t.position.y, size.x - t.end.x, t.size.y), DIM)
	var pulse := 0.65 + 0.35 * sin(_time * 4.0)
	var glow := StyleBoxFlat.new()
	glow.draw_center = false
	glow.set_corner_radius_all(10)
	glow.set_border_width_all(3)
	glow.border_color = Color(HudStyle.CYAN, pulse)
	glow.shadow_color = Color(HudStyle.CYAN, 0.35 * pulse)
	glow.shadow_size = 10
	draw_style_box(glow, t)
