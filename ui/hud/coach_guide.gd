class_name CoachGuide
extends Control
## "How to ride", told by the coach: a speech bubble with the coach's portrait
## at the bottom of the screen, one bit at a time. Each bit waits for a click (or
## Space, Enter or Right; Left goes back, Esc stops), and a glowing frame shows
## the button or setting it is talking about, opening Devices or Settings when
## it needs to. Covers waking and pairing the trainer, FTP, and the first ride.
## Opens by itself on a first start (no rides yet), and from Home's How to ride.

const SHEET_WIDTH := 740.0     ## Home's side sheet (HomeScreen._build_ui)
const BUBBLE_WIDTH := 820.0
const EDGE := 32.0             ## the bubble's gap from the screen's edges
const DIM := Color(0, 0, 0, 0.3)

## Each bit: what the coach says, the sheet it shows ("devices" or "settings"; none
## when left out, so Back always finds the right one), and what it points at:
##   "you"             the rider's button on Home (Settings, How to ride)
##   "sheet:<button>"  a button in the open sheet ("|" between words it changes to)
##   "list"            the Devices list
##   "setting:<row>"   a Settings row, by its caption
##   "library"         the Library's first workout card
## tests/unit/test_coach_guide.gd checks every one of these is there.
const STEPS: Array[Dictionary] = [
	{"say": "Hi, I'm your coach. I'll show you how to get riding. Click or press Space to go on."},
	{"say": "First, wake your trainer: plug it in and turn the pedals. Make sure Bluetooth is on."},
	{"say": "Close Zwift and other trainer apps. A trainer talks to one app at a time."},
	{"say": "Your trainer shows up here in a few seconds. Press Scan if it doesn't.",
		"open": "devices", "point": "list"},
	{"say": "Click it, then press Connect selected. Next time it connects by itself.",
		"open": "devices", "point": "sheet:Connect selected"},
	{"say": "No trainer yet? Use simulator to try everything out.",
		"open": "devices", "point": "sheet:Use simulator"},
	{"say": "Set your FTP: the most watts you can hold for an hour. Workouts are set from it.",
		"open": "settings", "point": "setting:FTP"},
	{"say": "Not sure? Ride the Ramp Test. Your FTP is about three quarters of your last full minute.",
		"open": "settings", "point": "setting:FTP"},
	{"say": "Pick a workout, then press Ride.",
		"point": "library"},
	{"say": "The workout starts when you pedal and pauses when you stop. With ERG on, the trainer holds the watts for you."},
	{"say": "While you ride, Space pauses, Up and Down make it harder or easier, and Esc ends the ride."},
	{"say": "That's it. How to ride, in here, shows this again.",
		"point": "you"},
]

var home: Control
var _i := -1
var _busy := false             ## a step is still opening a sheet or finding its target
var _target: Control           ## what the glowing frame is around (null: none)
var _time := 0.0
var _dock: VBoxContainer       ## holds the bubble at the bottom (or the top) of the screen
var _coach: CoachDialog
var _count: Label
var _back: Button
var _skip: Button
var _glow := _make_glow()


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
	_skip = HudStyle.button(foot, "Skip", 12, finish)
	_go(0)


# --- Going through the steps ---------------------------------------------------

func _go(i: int) -> void:
	_busy = true
	_i = i
	var s: Dictionary = STEPS[i]
	_target = null
	match str(s.get("open", "")):
		"devices": _open_sheet("open_devices", DevicesPanel)
		"settings": _open_sheet("open_settings", SettingsPanel)
		_: _close_sheet()
	_coach.say(s.say, 0.0)
	_count.text = "%d of %d" % [i + 1, STEPS.size()]
	_back.disabled = i == 0
	_skip.text = "Done" if i == STEPS.size() - 1 else "Skip"
	# The sheet a step opens builds its rows over a frame or two before they can be found.
	await get_tree().process_frame
	await get_tree().process_frame
	if not is_inside_tree() or _i != i:
		return
	_target = _find(str(s.get("point", "")))
	if _target:
		_scroll_to(_target)
	_busy = false


func next() -> void:
	if _busy:
		return
	if _coach.is_typing():       # the first click shows the whole line, the next goes on
		_coach.finish_typing()
	elif _i + 1 < STEPS.size():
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


## Home's `method` opens the sheet, unless it is already showing a `panel`
## (one sliding shut is not: its panel goes when the slide ends).
func _open_sheet(method: String, panel: Variant) -> void:
	var s := _side()
	if s and s.is_open() and not s.is_closing() and _panel(panel) != null:
		return
	home.call(method)


func _panel(type: Variant) -> Control:
	var s := _side()
	if s == null:
		return null
	for c in s.find_children("*", "VBoxContainer", true, false):
		if is_instance_of(c, type):
			return c
	return null


## What a step's "point" names (see STEPS), or null when it is not showing.
func _find(point: String) -> Control:
	var kind := point.get_slice(":", 0)
	var what := point.get_slice(":", 1)
	match kind:
		"you": return home.call("guide_you") as Control
		"sheet": return find_button(_side(), what)
		"list": return find_list(_panel(DevicesPanel))
		"setting":
			var p := _panel(SettingsPanel) as SettingsPanel
			return p.guide_target(what) if p else null
		"library": return home.call("guide_library") as Control
	return null


## A visible button under `root` whose words are `text` (any case: pixel type shows capitals),
## or one of its "|"-separated choices (a button that changes its words). `shown`
## false also takes a hidden one (tests: nothing is on screen there).
static func find_button(root: Node, text: String, shown := true) -> Control:
	if root == null:
		return null
	var words := text.to_lower().split("|")
	for b in root.find_children("*", "Button", true, false):
		if (b as Button).text.to_lower() in words and (b.visible if not shown else (b as Button).is_visible_in_tree()):
			return b
	return null


## The device list in Devices.
static func find_list(root: Node) -> Control:
	if root == null:
		return null
	var found := root.find_children("*", "ItemList", true, false)
	return found[0] as Control if not found.is_empty() else null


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
		_target = _find(str(STEPS[_i].get("point", "")))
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
	_glow.border_color = Color(HudStyle.CYAN, pulse)
	_glow.shadow_color = Color(HudStyle.CYAN, 0.35 * pulse)
	draw_style_box(_glow, t)



static func _make_glow() -> StyleBoxFlat:
	var g := StyleBoxFlat.new()
	g.draw_center = false
	g.set_corner_radius_all(10)
	g.set_border_width_all(3)
	g.shadow_size = 10
	return g
