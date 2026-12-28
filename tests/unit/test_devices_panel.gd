extends TestCase
## The Devices panel's live readings (DevicesPanel).


## Pairing a strap used to blank the trainer's watts too, until its next reading.
func test_a_new_strap_leaves_the_trainers_watts() -> void:
	var was: Trainer = Devices.trainer
	var t := SimulatedTrainer.new()
	t._ready()                         # not in a tree: wire its timer by hand
	Devices.trainer = t
	t.connect_device()
	var panel := DevicesPanel.new()
	panel._build_ui()                  # (the runner's tree has not started: _ready never runs)
	panel._on_power(200)
	panel._on_bpm(140)
	panel._device_changed(false)       # another heart-rate strap
	assert_eq(panel._live_power, 200)
	assert_eq(panel._trainer_live.text, "200 W")
	assert_eq(panel._live_bpm, -1)
	panel._on_power(210)
	panel._device_changed(true)        # another trainer
	assert_eq(panel._live_power, -1)
	assert_eq(panel._trainer_live.text, "")
	panel.free()
	Devices.trainer = was
	t.free()
