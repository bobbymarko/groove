class_name MenuBackdrop
extends Control
## Behind the menus: the ride itself, rolling through a random scene at a random
## hour of the day, under an ink wash so the cards stay legible. Nobody is
## pedalling, so it is fed a steady easy effort.

const WASH := 0.5
const POWER := 150.0
const CADENCE := 85.0

var wash := WASH              ## how much ink lies over the scene (set before it enters the tree)
var scene: RideScene


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bg := ColorRect.new()
	bg.color = HudStyle.INK
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	scene = RideScene.new()
	scene.ambient = true
	scene.preset_override = random_preset()
	scene.hour_override = randf() * 24.0
	scene.riding = true
	scene.power = POWER
	scene.cadence = CADENCE
	scene.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scene.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(scene)
	var ink := ColorRect.new()
	ink.color = Color(HudStyle.INK, wash)
	ink.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ink.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(ink)


## Any scene the chosen look can draw, bar the one with the horde (it needs a
## workout's effort to make sense).
func random_preset() -> String:
	var app := get_node_or_null("/root/App")
	var real := app != null and str(app.look_mode) == "real"
	var ids: Array[String] = []
	for id in ScenePreset.PRESETS:
		var p: Dictionary = ScenePreset.PRESETS[id]
		if bool(p.get("zombies", false)) or (bool(p.get("real_only", false)) and not real):
			continue
		ids.append(str(id))
	return ids.pick_random() if not ids.is_empty() else "winter"
