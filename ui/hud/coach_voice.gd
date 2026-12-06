class_name CoachVoice
extends Node
## Reads the coach's notes aloud with a local text-to-speech model (spike).
## Uses Gradium's Phonon through its Godot extension (addons/phonon,
## `PhononSpeaker`) when that extension is installed; without it, does nothing.
## The model is never shipped with the app: PhononSpeaker downloads it on first
## load into the app's data folder (an exported game) or the shared Hugging Face
## cache (the editor and dev runner).
## Logs what the spike measures: how long the model takes to load and how long
## from a note to its first audio.

signal ready_to_speak

var _speaker: Node
var _asked_at := 0
var _loading_since := 0
var _pending := ""          ## a note that arrived before the model was ready


static func available() -> bool:
	return ClassDB.class_exists("PhononSpeaker")


func _ready() -> void:
	if not available():
		print("[voice] PhononSpeaker not installed: the coach stays silent")
		return
	_speaker = ClassDB.instantiate("PhononSpeaker")
	add_child(_speaker)
	_speaker.connect("loaded", _on_loaded)
	_speaker.connect("load_failed", func(m: String) -> void: print("[voice] load failed: %s" % m))
	_speaker.connect("started", func() -> void: print("[voice] first audio %d ms after the note" % (Time.get_ticks_msec() - _asked_at)))
	_speaker.connect("error", func(m: String) -> void: print("[voice] error: %s" % m))
	_loading_since = Time.get_ticks_msec()
	_speaker.call("load_model")


func _on_loaded() -> void:
	print("[voice] model loaded in %d ms; %d voices" % [Time.get_ticks_msec() - _loading_since, (_speaker.call("voices") as PackedStringArray).size()])
	ready_to_speak.emit()
	if _pending != "":
		say(_pending)
		_pending = ""


func say(text: String) -> void:
	if _speaker == null:
		return
	if not _speaker.call("is_loaded"):
		_pending = text
		return
	_asked_at = Time.get_ticks_msec()
	_speaker.call("speak", text)


func stop() -> void:
	if _speaker:
		_speaker.call("stop")
