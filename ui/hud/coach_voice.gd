class_name CoachVoice
extends Node
## Reads the coach's notes aloud (Settings → Coach voice) with Phonon, through
## Gradium's Godot extension (`PhononSpeaker`, addons/phonon) and the model the
## `Voice` autoload downloaded. Silent when the extension is missing, the model
## is not downloaded or the voice is turned off. Generation runs on the
## extension's worker threads; speech starts as the first audio is ready.

signal loaded

var preview := false        ## Settings' sample player: speaks even with the voice turned off
var _speaker: Node
var _player: AudioStreamPlayer
var _pending := ""          ## a note that came before the model was ready


func _ready() -> void:
	if not Voice.runtime_available() or not Voice.installed() or not (App.coach_voice_on or preview):
		return
	_player = AudioStreamPlayer.new()
	add_child(_player)
	_speaker = ClassDB.instantiate("PhononSpeaker")
	add_child(_speaker)
	_speaker.set("model", Voice.path())
	_speaker.set("player", _speaker.get_path_to(_player))   # a path from the speaker
	apply_settings()
	_speaker.connect("loaded", _on_loaded)
	_speaker.connect("load_failed", func(m: String) -> void: push_warning("Coach voice: %s" % m))
	_speaker.connect("error", func(m: String) -> void: push_warning("Coach voice: %s" % m))
	_speaker.call("load_model")


func is_loaded() -> bool:
	return _speaker != null and bool(_speaker.call("is_loaded"))


## The voices to choose from, by name (the model's own "default" left out: the catalog names them).
func voices() -> PackedStringArray:
	if not is_loaded():
		return PackedStringArray()
	var out := PackedStringArray()
	for v in _speaker.call("voices") as PackedStringArray:
		if v != "default":
			out.append(v)
	return out


## Voice and volume from App, read again so a change applies from the next line.
func apply_settings() -> void:
	if _speaker == null:
		return
	_speaker.set("voice", App.coach_voice)
	_player.volume_db = linear_to_db(maxf(App.coach_voice_volume, 0.001))


func say(text: String) -> void:
	if _speaker == null:
		return
	if not is_loaded():
		_pending = text
		return
	_speaker.call("speak", spoken(text))


func stop() -> void:
	if _speaker:
		_speaker.call("stop")


## The note as it should sound: symbols that read well on screen but not aloud.
static func spoken(text: String) -> String:
	var t := text.replace(" = ", " is ").replace("→", "")
	while t.contains("  "):
		t = t.replace("  ", " ")
	return t.strip_edges()


func _on_loaded() -> void:
	if not voices().has(App.coach_voice):
		_speaker.set("voice", "")    # a voice that is gone from the catalog: the model's own
	loaded.emit()
	if _pending != "":
		say(_pending)
		_pending = ""
