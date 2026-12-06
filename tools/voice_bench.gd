extends SceneTree
## Coach voice spike: loads Phonon through PhononSpeaker and measures the load,
## each coach-length line synthesized whole, and the time from speak() to the
## first audio playing.
##   GrooveDev.app/Contents/MacOS/Godot --path . -s tools/voice_bench.gd

const LINES := [
	"Wednesday = Zwift intensity. Easy build to open the legs.",
	"Rep 2 — strong and smooth, full recovery earns the next one.",
	"Three minutes at 263 watts. Hold 95 rpm and breathe.",
	"Last rep. Empty the tank.",
	"Nice work. Spin it out and cool down.",
]

var sp: Node
var t0 := 0


func _initialize() -> void:
	_start.call_deferred()


func _start() -> void:
	var voice: Node = root.get_node("Voice")
	if not voice.installed():   # the Settings download: our own, into user://voices
		var t := Time.get_ticks_msec()
		voice.download()
		await voice.changed
		print("[bench] download %s in %d ms: %s" % ["ok" if voice.installed() else "FAILED", Time.get_ticks_msec() - t, voice.error])
		if not voice.installed():
			quit(1)
			return
	sp = ClassDB.instantiate("PhononSpeaker")
	sp.set("model", voice.path())
	root.add_child(sp)
	sp.set("voice", "Trevor")
	sp.connect("loaded", _bench)
	sp.connect("load_failed", func(m: String) -> void: print("[bench] load failed: ", m); quit(1))
	t0 = Time.get_ticks_msec()
	sp.call("load_model")


func _bench() -> void:
	print("[bench] model loaded in %d ms, %d voices: %s" % [Time.get_ticks_msec() - t0, sp.call("voices").size(), ", ".join(Array(sp.call("voices")).slice(0, 12))])
	for line in LINES:
		var t := Time.get_ticks_usec()
		var id: int = sp.call("synthesize", line)
		var res: Array = await sp.synthesized
		while res[0] != id:
			res = await sp.synthesized
		var audio: AudioStreamWAV = res[1]
		var secs := audio.get_length() if audio else 0.0
		var ms := (Time.get_ticks_usec() - t) / 1000.0
		print("[bench] synth %4d ms for %.1f s of audio (%.0fx real time): %s" % [ms, secs, secs * 1000.0 / maxf(ms, 1.0), line])
	for v in ["default", "Zoey", "Harper", "Easton", "Trevor", "Russell"]:   # samples to listen to
		sp.set("voice", "" if v == "default" else v)
		var id: int = sp.call("synthesize", LINES[1])
		var res: Array = await sp.synthesized
		while res[0] != id:
			res = await sp.synthesized
		if res[1]:
			(res[1] as AudioStreamWAV).save_to_wav(ProjectSettings.globalize_path("res://build/voice_%s.wav" % v.to_lower()))
	sp.set("voice", "")
	for line in LINES.slice(0, 3):
		var t := Time.get_ticks_usec()
		sp.call("speak", line)
		await sp.started
		print("[bench] speak → first audio %.0f ms" % ((Time.get_ticks_usec() - t) / 1000.0))
		await sp.finished
	quit(0)
