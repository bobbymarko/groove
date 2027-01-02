class_name GroupHost
extends Node
## Runs a GroupServer the way its owner set it up: options from the command line,
## GROOVE_* variables or server.cfg (in that order), bans kept in a file, and
## list / kick / ban / unban from a second run of the program (docs: server/README.md).

const OPTIONS := {"name": "", "scene": "summer", "time": "live", "password": "", "max": "50", "port": "8799", "address": "*"}
const COMMANDS: Array[String] = ["list", "kick", "ban", "unban"]
const SCENES: Array[String] = ["winter", "summer", "autumn", "spring", "desert", "birchwood", "coast", "dunes", "tropical"]

var server: GroupServer
var dir := ""                    ## where server.cfg, bans.json and waiting commands live
var _clock := 0.0


## Options in force; "problem" is set when they make no sense.
static func options(args: PackedStringArray, folder: String) -> Dictionary:
	var out := OPTIONS.duplicate()
	var cfg := ConfigFile.new()
	var path := folder.path_join("server.cfg")
	if FileAccess.file_exists(path):
		if cfg.load(path) != OK:
			return {"problem": "server.cfg can't be read: text needs quotes around it"}
		for k in out:
			out[k] = str(cfg.get_value("server", k, out[k]))
	for k: String in out:
		if OS.has_environment("GROOVE_" + k.to_upper()):
			out[k] = OS.get_environment("GROOVE_" + k.to_upper())
	for a in args:
		var k := a.get_slice("=", 0)
		if a.contains("=") and out.has(k):
			out[k] = a.substr(k.length() + 1)
	if not SCENES.has(out.scene):
		out.problem = "No scene called \"%s\". Choose from: %s" % [out.scene, ", ".join(SCENES)]
	elif not GroupProtocol.TIMES.has(out.time):
		out.problem = "No time called \"%s\". Choose from: %s" % [out.time, ", ".join(GroupProtocol.TIMES.keys())]
	elif not str(out.port).is_valid_int() or int(out.port) < 1 or int(out.port) > 65535:
		out.problem = "The port must be a number from 1 to 65535"
	elif not str(out.max).is_valid_int() or int(out.max) < 1 or int(out.max) > 500:
		out.problem = "max must be a number from 1 to 500"
	return out


## "" when running, else what went wrong.
func start(args: PackedStringArray, folder: String) -> String:
	dir = folder
	var o := options(args, folder)
	if o.has("problem"):
		return o.problem
	server = GroupServer.new()
	server.title = str(o.name).left(GroupProtocol.MAX_NAME)
	server.scene = o.scene
	server.time = o.time
	server.password = o.password
	server.max_riders = int(o.max)
	server.log_joins = true
	if FileAccess.file_exists(_bans_path()):
		var saved: Variant = JSON.parse_string(FileAccess.get_file_as_string(_bans_path()))
		if not saved is Dictionary:
			return "bans.json can't be read; fix or remove it"     # never quietly let everyone back in
		server.bans = saved
	server.bans_changed.connect(_save_bans)
	if server.listen(int(o.port), o.address) != OK:
		return "Can't listen on port %s; is another server running?" % o.port
	add_child(server)
	DirAccess.make_dir_recursive_absolute(_commands_dir())
	for f in DirAccess.get_files_at(_commands_dir()):
		DirAccess.remove_absolute(_commands_dir().path_join(f))
	print("Groove server%s: %s, %s, port %s, up to %s riders%s" % [" \"%s\"" % server.title if server.title != "" else "",
		o.scene, o.time, o.port, o.max, ", password on" if o.password != "" else ""])
	return ""


func _process(delta: float) -> void:
	_clock += delta
	if _clock >= 0.5:
		_clock = 0.0
		answer_commands()


## Commands wait as files, so they work the same from a shell, systemd or Docker.
func answer_commands() -> void:
	for f in DirAccess.get_files_at(_commands_dir()):
		if not f.ends_with(".cmd"):
			continue
		var path := _commands_dir().path_join(f)
		var words := FileAccess.get_file_as_string(path).split("\n")
		DirAccess.remove_absolute(path)
		_write(path.get_basename() + ".reply", _obey(words[0], words[1] if words.size() > 1 else ""))


func _obey(what: String, who: String) -> String:
	var n := 0
	var banned_before := server.bans.size()
	match what:
		"list":
			var here := server.listing()
			var text := "%d of %d riders%s" % [here.size(), server.max_riders, ": " + ", ".join(here) if not here.is_empty() else ""]
			return text + ("\nBanned: " + ", ".join(server.banned()) if not server.bans.is_empty() else "")
		"kick": n = server.kick(who)
		"ban": n = server.ban(who)
		"unban": n = server.unban(who)
	if n == 0:
		return "Nobody called \"%s\" is %s" % [who, "banned" if what == "unban" else "here (a number goes as 7 or id 7; a bare #7 is eaten by the shell)"]
	if what == "ban" and server.bans.size() == banned_before and not server.bans.values().any(func(b: String) -> bool: return b.to_lower() == who.strip_edges().to_lower()):
		return "Kicked: %s, but their Groove sent nothing to ban them by" % ", ".join(server.last_sent_away)
	# Who it hit, not what was typed: "kick 7" sends away a rider NAMED 7 before rider number 7.
	return "%s: %s" % [{"kick": "Kicked", "ban": "Banned", "unban": "Unbanned"}[what], who if what == "unban" else ", ".join(server.last_sent_away)]


## From the second run: hand a command over and wait for the answer.
static func ask(args: PackedStringArray, folder: String) -> String:
	if args[0] != "list" and args.size() < 2:
		return "Who? For example: %s Sam" % args[0] + ("" if args[0] == "unban" else ", or by the number \"list\" shows: %s 7" % args[0])
	var box := folder.path_join("commands")
	if not DirAccess.dir_exists_absolute(box):
		return "The server isn't running"
	var base := box.path_join("%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	if not _write(base + ".cmd", args[0] + "\n" + " ".join(args.slice(1))):
		return "Can't reach the server's folder: run this as the user the server runs as"
	for i in 50:
		OS.delay_msec(100)
		if FileAccess.file_exists(base + ".reply"):
			var text := FileAccess.get_file_as_string(base + ".reply")
			DirAccess.remove_absolute(base + ".reply")
			return text
	DirAccess.remove_absolute(base + ".cmd")
	return "The server isn't running"


## Whole or not at all: the other side may be looking.
static func _write(path: String, text: String) -> bool:
	var f := FileAccess.open(path + ".tmp", FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(text)
	f.close()
	return DirAccess.rename_absolute(path + ".tmp", path) == OK


func _commands_dir() -> String:
	return dir.path_join("commands")


func _bans_path() -> String:
	return dir.path_join("bans.json")


func _save_bans() -> void:
	if not _write(_bans_path(), JSON.stringify(server.bans, "\t")):
		print("Couldn't save bans.json: the ban lasts until the server restarts")
