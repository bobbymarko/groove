class_name GuidePanel
extends RefCounted
## "How to ride" in a side sheet: pairing the trainer, then riding a workout,
## step by step, with buttons that open the sheet each step talks about.
## Opens by itself on a first start (no rides yet), and from Home's How to ride.
## It ends with a tour of Settings: where each thing is and what it does.

## Keys during a ride, as RideScreen._unhandled_key_input reads them.
const KEYS := [
	["Space", "Pause or carry on"],
	["Up / Down", "Make the workout 1% harder or easier (Shift: 5%)"],
	["E", "ERG on or off"],
	["S", "Skip to the next block"],
	["Left / Right", "Turn the camera (0 puts it back behind you)"],
	["H", "Hide or show the numbers"],
	["D", "Devices, without leaving the ride"],
	["Esc", "End the ride early (it is still saved)"],
	["F11", "Full screen on or off"],
]

## The Settings tour: each tab, then each thing on it and what it does.
const SETTINGS := [
	["Rider & sync", [
		["FTP", "Your power for about an hour (step 3). Every workout's targets are a share of it."],
		["Weight", "Your weight, in kg or lbs. It decides how fast you go, and how much hills slow you down."],
		["Auto-pause", "On: the workout starts when you pedal and pauses when you stop. Off: only the Start and Pause buttons do."],
		["Coach voice", "Download the voice once, then the coach reads its notes out loud. Pick a voice and how loud it is, or turn Read aloud off."],
		["intervals.icu", "Paste your API key from intervals.icu, and the workouts planned for the next five days show on the home screen."],
		["Strava", "Connect your Strava account to post finished rides. It needs a free Strava API app of your own: the text above the boxes says how."],
		["About", "Which version of Groove you have. Check now looks for a newer one."],
	]],
	["Look", [
		["Look", "How the world is drawn: Realistic, Smooth or Pixel."],
		["Quality", "Realistic only. Pick Low if rides stutter, High if your computer is fast. It changes from the next ride."],
		["Time of day", "Live follows your clock, or keep it at morning, noon, sunset or night."],
		["Ride HUD", "How the numbers are laid out during a ride: Groove's own, or like Zwift's."],
		["FPS readout", "Shows how many pictures a second the game draws, in the corner, to check it runs smoothly."],
		["Scene tuning", "Sliders for the sun, shadows and fog, for the Smooth and Pixel looks. Reset puts them back."],
	]],
]


static func open_in(sheet: SideSheet, home: Node) -> void:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	sheet.header(v, "How to ride")
	# The steps melt away toward the bottom of the sheet instead of ending on a line.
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
	fill(body, home)
	var end := Control.new()             # room below the last line, so the fade never covers it
	end.custom_minimum_size.y = 72
	body.add_child(end)
	sheet.show_content(v)


## The steps, into `body`. Buttons call `home`'s open_devices and open_settings.
static func fill(body: VBoxContainer, home: Node) -> void:
	var s := _step(body, "1   Wake up your trainer")
	_para(s, "Plug in your smart trainer and turn the pedals a few times, so it wakes up and starts sending over Bluetooth. Check that Bluetooth is on for this computer.")
	_para(s, "Close any other app that uses the trainer, such as Zwift or the trainer's own phone app. A trainer talks to one app at a time.")

	s = _step(body, "2   Pair it", "Open Devices", func() -> void: home.call("open_devices"))
	_para(s, "Open Devices and press Scan. Your trainer shows up in the list after a few seconds, usually with its brand in the name (KICKR, Tacx, Elite...). Click it, then press Connect selected.")
	_para(s, "The Trainer card then says Connected and shows your watts when you pedal. Groove remembers it and connects by itself next time.")
	_para(s, "A heart-rate strap pairs the same way: wet the strap's contacts, put it on, Scan, pick it, Connect selected. It is optional.")
	_para(s, "No trainer? The Simulator button on a workout rides with a pretend one, to try things out.", true)

	s = _step(body, "3   Set your FTP", "Open Settings", func() -> void: home.call("open_settings"))
	_para(s, "FTP is the most power you can hold for about an hour. Every workout's targets are a share of it, so a good number makes workouts feel the way they should.")
	_para(s, "Not sure what yours is? Ride the Ramp Test workout: it gets harder every minute until you cannot keep up. Your FTP is about three quarters of the watts of the last full minute you finished.", true)

	s = _step(body, "4   Pick a workout")
	_para(s, "Click a workout card on the home screen to see its blocks, then press Ride. Choose where to ride: one of the worlds, or a route you imported from a GPX file. Press Ride again to go.")

	s = _step(body, "5   Ride")
	_para(s, "The workout starts as soon as you pedal, and pauses by itself when you stop.")
	_para(s, "With ERG on, the trainer sets the resistance for you: keep your legs turning at a steady speed and it holds the target watts, whatever gear you are in. Turn ERG off to change the resistance with your gears yourself.")
	_para(s, "The coach tells you what is coming. Move the mouse to show the buttons: Start, Skip, ERG, Devices, End and Home.")
	_pairs(s, KEYS)

	s = _step(body, "6   After the ride")
	_para(s, "The summary shows your time, watts, heart rate and how hard it was. Every ride is kept under Rides on the home screen.")
	_para(s, "To post rides to Strava or intervals.icu, connect them in Settings.", true)

	s = _step(body, "7   A tour of Settings", "Open Settings", func() -> void: home.call("open_settings"))
	_para(s, "Settings is the button at the top right of the home screen. It has two tabs along the top; this is what is on each, from the top down.")
	for i in SETTINGS.size():
		var tab: Array = SETTINGS[i]
		var head := HBoxContainer.new()
		head.add_theme_constant_override("separation", 10)
		s.add_child(head)
		var t := HudStyle.label(head, "The %s tab" % tab[0], 15, 700)
		t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		t.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		HudStyle.button(head, "Show me", 12, _open_settings_tab.bind(home, i))
		_pairs(s, tab[1])


static func _step(parent: Control, title: String, action_text := "", action := Callable()) -> VBoxContainer:
	return HudStyle.section(parent, title, "", action_text, action)


static func _para(parent: Control, text: String, dim := false) -> void:
	var l := HudStyle.label(parent, text, 14, 500, HudStyle.TEXT_DIM if dim else HudStyle.TEXT)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL


## Name on the left in cyan, what it does on the right.
static func _pairs(parent: Control, rows: Array) -> void:
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 18)
	grid.add_theme_constant_override("v_separation", 6)
	parent.add_child(grid)
	for r in rows:
		HudStyle.label(grid, str(r[0]), 13, 700, HudStyle.CYAN).size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		var d := HudStyle.label(grid, str(r[1]), 13, 500, HudStyle.TEXT_DIM)
		d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		d.size_flags_horizontal = Control.SIZE_EXPAND_FILL


## Settings, on tab `i` (0 Rider & sync, 1 Look).
static func _open_settings_tab(home: Node, i: int) -> void:
	home.call("open_settings")
	var p := home.find_child("SettingsPanel", true, false) as SettingsPanel
	if p:
		p.show_page(i)
