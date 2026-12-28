extends Node
## The coach's voice model (autoload `Voice`): Phonon 31m by Gradium (Apache-2.0),
## downloaded on request into the app's data folder and never shipped with the
## app. The files are pinned to one commit of its Hugging Face repo, the one
## Gradium's Godot extension pins, and the large ones are checked against the
## checksums Hugging Face lists for them. The catalog voices the extension
## fetches on first use (about 250 KB each) live beside it and go with it on delete.

signal changed                      ## installed, deleted, failed or cancelled
signal progress(fraction: float)

const NAME := "Phonon 31m"
const REPO := "gradium/phonon-31m-en"
const COMMIT := "8c64b55ec301728e2d1695bfea87a08a267d0c2d"
const DIR := "user://voices/phonon-31m-en"
const CACHE := "user://phonon"          ## where the extension keeps catalog voices in an exported game
const FILES := [   # [name, bytes, sha256 or "" for the small text files]
	["config.json", 2851, ""],
	["tokenizer.json", 277967, ""],
	["default-voice.safetensors", 256136, "f739e8c4c76ee7f92e7c94a82002748c8cd22e99582ac49f7b9b94cd63786e18"],
	["model.q8.gguf", 64512352, "a7d9aad2cd6dc66473f24a08bc6d2939030ef4d751ef82349361fbef3272dbae"],
]
const DEFAULT_VOICE := "Trevor"
const STALL_AFTER := 20.0           ## s without a new byte: the download is given up (as Updates does)

var error := ""                     ## why the last download failed, for Settings
var _http: HTTPRequest
var _index := -1                    ## the file downloading; -1 when idle
var _done_bytes := 0
var _got_bytes := 0                 ## of the file downloading, and how long since that last grew
var _quiet_for := 0.0


func _ready() -> void:
	# Catalog voices go beside the model in the app's data folder, in the dev runner as in an
	# exported game, so Delete takes them too and nothing lands in a shared cache.
	OS.set_environment("HF_HUB_CACHE", ProjectSettings.globalize_path(CACHE.path_join("huggingface")))
	print_verbose("Coach voice: Phonon extension %s" % ("loaded" if runtime_available() else "missing"))
	if OS.get_cmdline_user_args().has("voicecheck"):
		_check.call_deferred()


## The Phonon extension is in this build and this machine can load it.
static func runtime_available() -> bool:
	return ClassDB.class_exists("PhononSpeaker")


static func total_bytes() -> int:
	var n := 0
	for f in FILES:
		n += int(f[1])
	return n


static func size_text() -> String:
	return "%d MB" % roundi(total_bytes() / 1_000_000.0)


func installed() -> bool:
	for f in FILES:
		if not FileAccess.file_exists(DIR.path_join(f[0])):
			return false
	return true


## The folder to hand PhononSpeaker as its model: an absolute path, as it cannot read user:// itself.
func path() -> String:
	return ProjectSettings.globalize_path(DIR)


func downloading() -> bool:
	return _index >= 0


func download() -> void:
	if downloading() or installed():
		return
	error = ""
	DirAccess.make_dir_recursive_absolute(path())
	if _http == null:
		_http = HTTPRequest.new()
		_http.download_chunk_size = 1 << 20     # (on a thread it often could not connect: see Updates)
		_http.timeout = 0.0                     # none: it would be on the whole 64 MB, however well it was coming (see _process)
		_http.request_completed.connect(_on_file)
		add_child(_http)
	_done_bytes = 0
	_index = -1
	_next()


func cancel() -> void:
	if not downloading():
		return
	_http.cancel_request()
	_index = -1
	_remove_dir(DIR)
	changed.emit()


func delete() -> void:
	cancel()
	_remove_dir(DIR)
	_remove_dir(CACHE)
	changed.emit()


func _next() -> void:
	_index += 1
	if _index >= FILES.size():
		_index = -1
		changed.emit()
		return
	var name: String = FILES[_index][0]
	var dest := DIR.path_join(name)
	if FileAccess.file_exists(dest) and _size_of(dest) == int(FILES[_index][1]):
		_done_bytes += int(FILES[_index][1])
		_next.call_deferred()
		return
	_got_bytes = 0
	_quiet_for = 0.0
	_http.download_file = ProjectSettings.globalize_path(dest + ".part")
	var url := "https://huggingface.co/%s/resolve/%s/%s" % [REPO, COMMIT, name]
	var err := _http.request(url, PackedStringArray(["User-Agent: Groove/" + str(ProjectSettings.get_setting("application/config/version", ""))]))
	if err != OK:
		_fail("Could not start the download")


func _on_file(result: int, code: int, _headers: PackedStringArray, _body: PackedByteArray) -> void:
	if _index < 0:
		return   # cancelled
	var f: Array = FILES[_index]
	var part := DIR.path_join(f[0]) + ".part"
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		_fail("Download failed (%s)" % (("HTTP %d" % code) if result == HTTPRequest.RESULT_SUCCESS else "no connection"))
		return
	if str(f[2]) != "" and FileAccess.get_sha256(part) != str(f[2]):
		_fail("The download did not match its checksum")
		return
	if str(f[2]) == "" and _size_of(part) != int(f[1]):      # the small files have no checksum: their length at least
		_fail("The download was cut short")
		return
	DirAccess.rename_absolute(ProjectSettings.globalize_path(part), ProjectSettings.globalize_path(DIR.path_join(f[0])))
	_done_bytes += int(f[1])
	_next()


func _process(delta: float) -> void:
	if not downloading() or _http.get_http_client_status() == HTTPClient.STATUS_DISCONNECTED:
		return
	var bytes := _http.get_downloaded_bytes()
	if bytes != _got_bytes:
		_got_bytes = bytes
		_quiet_for = 0.0
		if _http.get_http_client_status() == HTTPClient.STATUS_BODY:
			progress.emit(float(_done_bytes + bytes) / float(total_bytes()))
		return
	# A line gone dead mid-file: without this the download would sit there for good.
	_quiet_for += minf(delta, 0.5)
	if _quiet_for > STALL_AFTER:
		_http.cancel_request()
		_fail("Download stalled")


## A file's length without reading it in (the model is 64 MB). -1 when it cannot be opened.
static func _size_of(file: String) -> int:
	var f := FileAccess.open(file, FileAccess.READ)
	return f.get_length() if f != null else -1


func _fail(message: String) -> void:
	error = message
	_index = -1
	# Only the file that failed goes. The ones before it were checked and put in
	# place, and _next passes over them: trying again must not start from nothing.
	var abs := ProjectSettings.globalize_path(DIR)
	for f in DirAccess.get_files_at(abs):
		if f.ends_with(".part"):
			DirAccess.remove_absolute(abs.path_join(f))
	changed.emit()


static func _remove_dir(dir: String) -> void:
	var abs := ProjectSettings.globalize_path(dir)
	if not DirAccess.dir_exists_absolute(abs):
		return
	for sub in DirAccess.get_directories_at(abs):
		_remove_dir(dir.path_join(sub))
	for f in DirAccess.get_files_at(abs):
		DirAccess.remove_absolute(abs.path_join(f))
	DirAccess.remove_absolute(abs)


## `Groove --headless -- voicecheck`: loads the model and speaks one line in the chosen voice
## (no sound, the samples only), opens Settings' voice menu, prints what happened and quits,
## 0 on success. release.sh runs it on the Mac build; for the others, run it on each platform.
func _check() -> void:
	var fail := func(m: String) -> void:
		print("[voicecheck] failed: " + m)
		get_tree().quit(1)
	if not runtime_available():
		fail.call("the Phonon extension did not load")
		return
	if not installed():
		fail.call("the model is not downloaded (Settings, Coach voice)")
		return
	var t := Time.get_ticks_msec()
	var sp: Node = ClassDB.instantiate("PhononSpeaker")
	add_child(sp)
	sp.set("model", path())
	sp.set("voice", App.coach_voice)
	sp.connect("load_failed", func(m: String) -> void: fail.call(m))
	sp.connect("error", func(m: String) -> void: fail.call(m))
	sp.call("load_model")
	await sp.loaded
	var loaded_ms := Time.get_ticks_msec() - t
	t = Time.get_ticks_msec()
	sp.call("synthesize", "Three minutes at 263 watts. Hold 95 rpm and breathe.")
	var res: Array = await sp.synthesized
	var audio: AudioStreamWAV = res[1]
	if audio == null or audio.get_length() <= 0.0:
		fail.call("no audio")
		return
	var spoke := "%s, model loaded in %d ms, %.1f s of speech in %d ms" % [App.coach_voice, loaded_ms, audio.get_length(), Time.get_ticks_msec() - t]
	# Settings' voice menu, as a rider opens it: an error there is only a message in the
	# editor but closes an exported game (0.0.13). Opened, never picked from, so nothing is saved.
	var panel: Control = load("res://ui/panels/settings_panel.gd").new()
	get_tree().root.add_child(panel)
	var sample = panel.get("_voice_sample")
	if sample == null:
		fail.call("Settings made no voice sample")
		return
	if not sample.is_loaded():
		await sample.loaded
	var pick: Button = null
	for b in panel.find_children("*", "Button", true, false):
		if (b as Button).text.ends_with("▾") and (b as Button).text.begins_with(App.coach_voice):
			pick = b
	if pick == null:
		fail.call("no Voice button in Settings")
		return
	pick.pressed.emit()
	await get_tree().process_frame
	var menus := get_tree().root.find_children("*", "GlassMenu", true, false)
	var items: int = (menus[0].get("_items") as Array).size() if menus else 0
	if items == 0 or items != sample.voices().size():
		fail.call("Settings' voice menu did not open")
		return
	print("[voicecheck] ok: %s; Settings' voice menu lists %d voices" % [spoke, items])
	get_tree().quit(0)
