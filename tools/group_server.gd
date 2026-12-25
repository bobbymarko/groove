extends SceneTree
## The group ride server from the repository, with test riders (tools/server.sh).
## The same server as the download (server/), plus:
##   bots=<n>  at=<m>  pace=<m/s>  (bots ride along for testing)

func _initialize() -> void:
	Engine.max_fps = 30
	var args := OS.get_cmdline_user_args()
	var dir := ProjectSettings.globalize_path("res://build/server-dev")
	DirAccess.make_dir_recursive_absolute(dir)
	if not args.is_empty() and GroupHost.COMMANDS.has(args[0]):
		print(GroupHost.ask(args, dir))
		quit()
		return
	var host := GroupHost.new()
	var problem := host.start(args, dir)
	if problem != "":
		print(problem)
		quit(1)
		return
	root.add_child(host)
	var opts := {}
	for a in args:
		opts[a.get_slice("=", 0)] = a.get_slice("=", 1)
	for i in int(opts.get("bots", "0")):
		var b := Bot.new(i, float(opts.get("at", "20")), float(opts.get("pace", "6")))
		b.g.join("ws://127.0.0.1:%d" % host.server.port(), Bot.NAMES[i % 8], host.server.password)
		root.add_child(b)


class Bot extends Node:
	var g: Node = load("res://core/group/group_ride.gd").new()
	var d := 0.0
	var v := 0.0
	var i := 0

	const NAMES := ["Ana", "Ben", "Cleo", "Dev", "Elle", "Finn", "Gus", "Hana"]

	func _init(n: int, at: float, pace: float) -> void:
		i = n
		d = at + 6.0 + 4.0 * n
		v = pace + 0.05 * (n % 5)
		add_child(g)

	func _process(delta: float) -> void:
		var s := v + sin(Time.get_ticks_msec() / 9000.0 + i) * 0.1 * v
		d += s * delta
		g.report(d, s, 82.0 + i % 12, true)
