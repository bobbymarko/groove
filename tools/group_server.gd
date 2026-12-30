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
		b.g.look = Bot.dressed(i)
		b.g.join("ws://127.0.0.1:%d" % host.server.port(), Bot.NAMES[i % 8], host.server.password)
		root.add_child(b)


class Bot extends Node:
	var g: Node = load("res://core/group/group_ride.gd").new()
	var d := 0.0
	var v := 0.0
	var i := 0

	const NAMES := ["Ana", "Ben", "Cleo", "Dev", "Elle", "Finn", "Gus", "Hana"]

	## Someone different each: every skin, and parts and bikes by turns.
	static func dressed(n: int) -> Dictionary:
		var bodies := CharacterLook.bodies()
		var l := CharacterLook.default_look(bodies[n % bodies.size()])
		var skins := CharacterLook.skins(l.body)
		l.skin = skins[(n / 2) % skins.size()].id
		l.bike = CharacterLook.BIKES[n % CharacterLook.BIKES.size()].id
		for slot: String in ["hair", "top", "bottom", "shoes", "glasses"]:
			var ps := CharacterLook.parts_of(slot, l.body)
			l.parts[slot] = {"id": ps[(n * 3 + n / 2) % ps.size()].id, "color": "#" + Color.from_hsv(fmod(n * 0.38, 1.0), 0.6, 0.7).to_html(false)}
		return CharacterLook.to_net(l)

	func _init(n: int, at: float, pace: float) -> void:
		i = n
		d = at + 6.0 + 4.0 * n
		v = pace + 0.05 * (n % 5)
		add_child(g)

	func _process(delta: float) -> void:
		var s := v + sin(Time.get_ticks_msec() / 9000.0 + i) * 0.1 * v
		# Round again well short of the furthest a server takes: left to grow, after two days the bots vanish.
		d = fposmod(d + s * delta, GroupProtocol.MAX_DISTANCE * 0.5)
		g.report(d, s, 82.0 + i % 12, true)
