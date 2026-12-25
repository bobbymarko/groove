extends TestCase
## The coach's How to ride guide (CoachGuide) points at real buttons and rows by
## their words. Renaming one would quietly leave the guide pointing at nothing:
## every step's target is checked here against the real panels.

const MAX_WORDS := 25          ## Design.md: as few words as the screen needs


func test_every_bit_is_short_and_plain() -> void:
	for s in CoachGuide.STEPS:
		var text := str(s.say)
		assert_true(text.split(" ", false).size() <= MAX_WORDS, "too long: " + text)
		assert_false(text.contains("!"), "no exclamation marks: " + text)
		assert_false(text.contains("·") or text.contains("•"), "no separator dots: " + text)


func test_every_step_opens_a_known_sheet() -> void:
	for s in CoachGuide.STEPS:
		assert_true(str(s.get("open", "")) in ["", "devices", "settings"], str(s))


func test_every_target_is_there() -> void:
	# The test runner's tree has not started, so _ready never runs: Devices' widgets are
	# built directly. Settings needs the connectors (Sync), so its rows are read from its source.
	var devices := DevicesPanel.new()
	devices._build_ui()
	assert_true(devices.get_child_count() > 0, "Devices built")
	var settings_src := FileAccess.get_file_as_string("res://ui/panels/settings_panel.gd")
	var home_src := FileAccess.get_file_as_string("res://ui/screens/home_screen.gd")
	for s in CoachGuide.STEPS:
		var point := str(s.get("point", ""))
		if point.is_empty():
			continue
		var kind := point.get_slice(":", 0)
		var what := point.get_slice(":", 1)
		var sheet := str(s.get("open", ""))
		match kind:
			"sheet":
				assert_eq(sheet, "devices")
				assert_true(CoachGuide.find_button(devices, what, false) != null, "no button " + what + " in Devices")
			"list":
				assert_eq(sheet, "devices")
				assert_true(CoachGuide.find_list(devices) != null, "no device list")
			"setting":
				assert_eq(sheet, "settings")
				var row := RegEx.create_from_string('HudStyle\\.row\\([^,]+, "%s"' % what)
				assert_true(row.search(settings_src) != null, "no Settings row " + what)
			"you":
				assert_eq(sheet, "")
				assert_true(home_src.contains("func guide_you()"), "Home has no guide_you")
				assert_true(home_src.contains('"How to ride", open_guide'), "no How to ride in it")
			"library":
				assert_eq(sheet, "")
				assert_true(home_src.contains("func guide_library()"), "Home has no guide_library")
			_:
				fail("unknown point " + point)
	devices.free()
