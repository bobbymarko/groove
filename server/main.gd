extends Node
## The standalone group ride server: runs, or passes a command to the one running.


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var dir := OS.get_environment("GROOVE_DATA")
	if dir == "":
		dir = OS.get_executable_path().get_base_dir()
	if not args.is_empty() and GroupHost.COMMANDS.has(args[0]):
		print(GroupHost.ask(args, dir))
		get_tree().quit()
		return
	var host := GroupHost.new()
	var problem := host.start(args, dir)
	if problem != "":
		print(problem)
		get_tree().quit(1)
		return
	add_child(host)
