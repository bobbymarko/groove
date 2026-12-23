extends SceneTree
## A group ride server without a window (tools/server.sh).
##   scene=<ScenePreset id>  port=<n>  max=<n>  bots=<n>  at=<m>  pace=<m/s>  (bots ride along for testing)

func _initialize() -> void:
	Engine.max_fps = 30
	var opts := {}
	for a in OS.get_cmdline_user_args():
		opts[a.get_slice("=", 0)] = a.get_slice("=", 1)
	var s := GroupServer.new()
	s.scene = str(opts.get("scene", "summer"))
	s.max_riders = int(opts.get("max", "50"))
	s.log_joins = true
	if not ScenePreset.PRESETS.has(s.scene):
		print("No scene called ", s.scene, ". Choose from: ", ", ".join(ScenePreset.PRESETS.keys()))
		quit(1)
		return
	var port := int(opts.get("port", str(GroupProtocol.PORT)))
	if s.listen(port) != OK:
		print("Port %d is taken" % port)
		quit(1)
		return
	root.add_child(s)
	print("Group ride server: %s, port %d, up to %d riders" % [s.scene, port, s.max_riders])
	for i in int(opts.get("bots", "0")):
		root.add_child(Bot.new(i, port, float(opts.get("at", "20")), float(opts.get("pace", "6"))))


class Bot extends Node:
	var g: Node = load("res://core/group/group_ride.gd").new()
	var d := 0.0
	var v := 0.0
	var i := 0

	func _init(n: int, port: int, at: float, pace: float) -> void:
		i = n
		d = at + 6.0 + 4.0 * n
		v = pace + 0.05 * (n % 5)
		add_child(g)
		g.join("ws://127.0.0.1:%d" % port, ["Ana", "Ben", "Cleo", "Dev", "Elle", "Finn", "Gus", "Hana"][n % 8])

	func _process(delta: float) -> void:
		var s := v + sin(Time.get_ticks_msec() / 9000.0 + i) * 0.1 * v
		d += s * delta
		g.report(d, s, 82.0 + i % 12, true)
