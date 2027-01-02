extends Node
## Autoload "App". Carries state between screens and persists settings.

const SETTINGS_PATH := "user://settings.cfg"
const SECRETS_PATH := "user://secrets.cfg"
const INSTALL_KEY_PATH := "user://install.key"
const USER_WORKOUTS_DIR := "user://workouts"

var workout: Workout
var ftp: int = 200
var weight_kg := 80.0          # rider weight, always stored in kg
var units := "metric"          # "metric" (kg, km/h) | "imperial" (lbs, mph)
var rider_name := ""          # what others see in group rides
var auto_pause := true         # the workout pauses on zero watts and resumes when pedalling (R33)
const BIKE_KG := 14.0          # fat bike, added to the rider for the speed model
var real_quality := ""        # "low" | "medium" | "high": how much the realistic look draws (RealQuality); chosen from the GPU on first run
var look_mode := "real"     # "real" (realistic, first person; the default) | "16bit" (pixel look) | "off" (smooth). Pixel and Smooth are on their way out (Bob, 2026-12-05). The 8-bit palette mode was removed 2026-09-03.
var show_fps := true
const RIDE_VIEWS := ["first", "second", "third", "side", "drone", "orbit"]
var ride_view := "first"       # the realistic look's camera: "first" (the rider's eyes; the default) | "second" (from in front, looking back at the rider) | "third" (from behind) | "side" | "drone" (from above). V on a ride.
var hud_style := "groove"      # the ride HUD: "groove" (ours: numbers over gradients; the default) | "zwift" (the panels, Zwift-style)
var coach_voice_on := true     # read the coach's notes aloud once the voice model is downloaded (Settings → Coach voice)
var coach_voice := "Trevor"      # a Phonon voice by name
var coach_voice_volume := 0.8
var scene_preset := "winter"   # ScenePreset id chosen before a ride
var time_of_day := "live"      # Daylight.MODES key: live (¼-speed real day), morning, noon, sunset, night
var last_ride_spotted: Dictionary = {}   ## wildlife seen on the last ride (R44): species id -> count
var last_ride_journal := ""
var prompt_upload := false   # the summary screen asks about sharing the ride just finished
var group_server := ""       ## the last group ride server joined (R52), as typed
var group_servers: Array = []   ## servers on Home's Together: {address, title, scene}, in the order added
var group_stay := false      ## still in the group when Groove was last open: join again
var guide_seen := false      # the How to ride guide opened by itself once, on a first start
## The rider's look and bike from the Character screen (CharacterLook): saved as
## JSON, and what multiplayer sends so others see this rider as they made them.
var character: Dictionary = {}:
	set(v):
		character = v
		Group.look = CharacterLook.to_net(v)      # others on a group ride see it change
var dry_run := false         # tooling: ride without recording, screenshots or uploads
## Route rides (R41): the route being ridden (null for an ordinary workout ride),
## whether it is a free ride (the trainer follows the real grade) or a workout on
## the route, and how much of the real grade the trainer applies (Zwift's
## "trainer difficulty"; 0.5 by default).
var route: Route = null
var route_free := false
var route_difficulty := 0.5
var ride_route_path := ""     ## a workout ride's world when it is a route (R42); "" for a generic scene
var ride_season := "live"     ## a course's or route's season (R50, R25): "live" (today's) or "spring" … "winter"
## One scenery lookup at a time, for routes imported but not yet looked up;
## lives here so leaving the home screen (or starting a ride) does not cut it off.
var route_lookup: RouteLandCover
var route_terrain: RouteElevation    ## then the real ground (elevation tiles, R42)
var _lookup_queue: Array[String] = []
signal route_scenery_ready(path: String)
signal lookup_progress(fraction: float)   ## either step, for the route cards and sheet

## Scene look, adjustable in Settings and on the ride screen (T). Applied by RideScene.apply_tuning().
const TUNING_SPEC := [
	# key, label, min, max, step, default
	["shadow_strength", "Shadow strength", 0.0, 1.0, 0.01, 0.63],
	["sun_elevation", "Noon sun height (°)", 5.0, 75.0, 1.0, 15.0],
	["sun_azimuth", "Noon sun direction (°)", 0.0, 360.0, 1.0, 96.0],
	["sun_energy", "Sun brightness", 0.2, 1.6, 0.01, 0.34],
	["ambient_energy", "Ambient light", 0.0, 1.2, 0.01, 0.09],
	["shade_band", "Shaded-side brightness", 0.3, 1.0, 0.01, 0.74],
	["fog_density", "Fog", 0.0, 0.012, 0.0001, 0.002],
	["dither", "Dither", 0.0, 0.15, 0.005, 0.03],
	["outline", "Outline", 0.0, 0.6, 0.01, 0.0],
	["camera_distance", "Camera distance (m)", 3.0, 14.0, 0.1, 12.6],
	["camera_height", "Camera height (m)", 1.0, 5.0, 0.1, 1.4],
	["tree_density", "Tree density", 0.2, 3.0, 0.05, 3.0],
	["internal_height", "Render height (px)", 144.0, 400.0, 8.0, 264.0],
	["speckle", "Snow speckle", 0.0, 0.4, 0.01, 0.1],
	["highlight", "Sun highlight", 0.0, 0.5, 0.01, 0.1],
	["sharpen", "Sharpen", 0.0, 1.5, 0.05, 0.4],
	["tree_snow", "Snow on trees", 0.0, 1.0, 0.02, 0.48],
	["motion_blur", "Speed blur at edges", 0.0, 1.0, 0.02, 0.0],
	["color_levels", "Colour steps (banding)", 6.0, 64.0, 1.0, 64.0],
	["shade_bands", "Shading bands (light steps)", 2.0, 12.0, 1.0, 12.0],
]
var scene_tuning: Dictionary = {}

var _cfg := ConfigFile.new()
var _loading: LoadingScreen
var _secrets := ConfigFile.new()
var _windowed_mode := Window.MODE_MAXIMIZED   ## what the window was before full screen


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(USER_WORKOUTS_DIR))
	if OS.get_cmdline_user_args().has("ridecheck"):   # loaded by path: App compiles before the screens it drives
		dry_run = true            # before Home opens: it must not join or save anything
		add_child(load("res://app/ride_check.gd").new())
	for row in TUNING_SPEC:
		scene_tuning[row[0]] = float(row[5])
	if _cfg.load(SETTINGS_PATH) == OK:
		ftp = int(_cfg.get_value("rider", "ftp", ftp))
		weight_kg = float(_cfg.get_value("rider", "weight_kg", weight_kg))
		units = str(_cfg.get_value("rider", "units", units))
		auto_pause = bool(_cfg.get_value("rider", "auto_pause", auto_pause))
		group_server = str(_cfg.get_value("group", "server", group_server))
		rider_name = str(_cfg.get_value("rider", "name", _cfg.get_value("group", "name", rider_name)))   # was kept with the servers up to 0.0.21-beta.2
		group_stay = bool(_cfg.get_value("group", "stay", false))
		var saved: Variant = _cfg.get_value("group", "servers") if _cfg.has_section_key("group", "servers") else null
		if saved is Array:
			for s in saved:
				if s is Dictionary and str(s.get("address", "")) != "":
					group_servers.append({"address": str(s.address), "title": str(s.get("title", "")), "scene": str(s.get("scene", ""))})
		elif group_server != "":       # from when there was only the last one
			group_servers.append({"address": group_server, "title": "", "scene": ""})
		guide_seen = bool(_cfg.get_value("app", "guide_seen", guide_seen))
		character = CharacterLook.sanitize(JSON.parse_string(str(_cfg.get_value("rider", "character", "{}"))))
		route_difficulty = float(_cfg.get_value("rider", "route_difficulty", route_difficulty))
		look_mode = str(_cfg.get_value("scene", "look_mode", look_mode))
		if look_mode == "8bit":
			look_mode = "16bit"
		# Realistic became the default (2026-12-05): everyone moves to it once;
		# Pixel or Smooth can still be picked again in Settings.
		if not bool(_cfg.get_value("scene", "real_default", false)):
			look_mode = "real"
		real_quality = str(_cfg.get_value("scene", "real_quality", ""))
		show_fps = bool(_cfg.get_value("scene", "show_fps", show_fps))
		ride_view = str(_cfg.get_value("scene", "ride_view", ride_view))
		if not RIDE_VIEWS.has(ride_view):
			ride_view = "first"
		hud_style = str(_cfg.get_value("scene", "hud_style", hud_style))
		coach_voice_on = bool(_cfg.get_value("voice", "on", coach_voice_on))
		coach_voice = str(_cfg.get_value("voice", "voice", coach_voice))
		coach_voice_volume = float(_cfg.get_value("voice", "volume", coach_voice_volume))
		scene_preset = str(_cfg.get_value("scene", "preset", scene_preset))
		ride_route_path = str(_cfg.get_value("scene", "route", ride_route_path))
		ride_season = str(_cfg.get_value("scene", "season", ride_season))
		time_of_day = str(_cfg.get_value("scene", "time_of_day", time_of_day))
		for key in scene_tuning:
			scene_tuning[key] = float(_cfg.get_value("scene_tuning", key, scene_tuning[key]))
	if not RealQuality.TABLE.has(real_quality):
		real_quality = RealQuality.default_for_gpu(RenderingServer.get_video_adapter_name())
	_secrets.load_encrypted_pass(SECRETS_PATH, _install_key())
	route_lookup = RouteLandCover.new()
	route_lookup.name = "RouteLookup"
	add_child(route_lookup)
	route_lookup.done.connect(func(_ok: bool, _m: String) -> void: _next_lookup())
	route_lookup.progress.connect(func(f: float) -> void: lookup_progress.emit(f))
	route_terrain = RouteElevation.new()
	route_terrain.name = "RouteTerrain"
	add_child(route_terrain)
	route_terrain.done.connect(func(_ok: bool, _m: String) -> void:
		var path: String = _lookup_queue.pop_front() if not _lookup_queue.is_empty() else ""
		route_scenery_ready.emit(path)
		_next_lookup())
	route_terrain.progress.connect(func(f: float) -> void: lookup_progress.emit(f))
	# Imported but the lookup never finished (the app was closed): carry on. Not
	# from headless runs (tests, tools), which would query OpenStreetMap too.
	if DisplayServer.get_name() != "headless":
		for path in RouteLibrary.list():
			if not RouteLibrary.has_scenery(path) or not RouteElevation.has_dem(path):
				look_up_route(path)
	Group.changed.connect(_on_group_changed)
	Sync.configure_intervals.call_deferred(get_secret("intervals_api_key"))
	Sync.configure_strava.call_deferred(get_secret("strava_client_id"), get_secret("strava_client_secret"))
	# Dev launch option: `-- summary=latest` (or a journal path) opens that ride's summary.
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("summary="):
			var which := arg.trim_prefix("summary=")
			var rides := list_rides()
			if which == "latest" and not rides.is_empty():
				last_ride_journal = str(rides[0].journal)
			elif which != "latest":
				last_ride_journal = which
			if last_ride_journal != "":
				go_to("res://ui/screens/summary_screen.tscn")


## Secrets (API keys) are stored encrypted with a random per-install key kept
## next to them. This keeps them out of plain text; it is not a keychain (spec C6).
func get_secret(name: String) -> String:
	return str(_secrets.get_value("secrets", name, ""))


func set_secret(name: String, value: String) -> void:
	_secrets.set_value("secrets", name, value)
	_secrets.save_encrypted_pass(SECRETS_PATH, _install_key())


## Several at once ({name: value}), written to disk the once.
func set_secrets(values: Dictionary) -> void:
	for key: String in values:
		_secrets.set_value("secrets", key, str(values[key]))
	_secrets.save_encrypted_pass(SECRETS_PATH, _install_key())


## The password typed for a group ride server (R52).
func group_password(address: String) -> String:
	var known: Variant = _secrets.get_value("secrets", "group_passwords", {})
	if known is Dictionary and known.has(address):
		return str(known[address])
	return get_secret("group_password") if address == group_server else ""   # from when only the last was kept


func save_group_password(address: String, value: String) -> void:
	if dry_run or value == group_password(address):
		return
	var known: Variant = _secrets.get_value("secrets", "group_passwords", {})
	var all: Dictionary = (known as Dictionary).duplicate() if known is Dictionary else {}
	all[address] = value
	_secrets.set_value("secrets", "group_passwords", all)
	_secrets.save_encrypted_pass(SECRETS_PATH, _install_key())


## Join a server and keep it on Home's Together; it is joined again next time
## Groove opens, until the rider goes back to Solo.
func join_group(address: String, password := "", keep_trying := false) -> void:
	address = address.strip_edges()
	group_server = address
	save_group_password(address, password)
	save_settings()
	Group.look = CharacterLook.to_net(character)
	Group.join(address, rider_name, password, group_secret(), keep_trying)


## The rider's own name; others in a group ride see the new one at once.
func set_rider_name(raw: String) -> void:
	var n := raw.strip_edges()
	n = GroupProtocol.clean_name(n) if n != "" else ""
	if n == rider_name:
		return
	rider_name = n
	save_settings()
	if Group.joined():
		join_group(Group.address, group_password(Group.address))


func leave_group() -> void:
	group_stay = false
	save_settings()
	Group.leave()


func group_entry(address: String) -> Dictionary:
	for s in group_servers:
		if s.address == address:
			return s
	return {}


## What a server says of itself, kept so its card is right before it answers.
func note_group_server(address: String, title: String, scene: String, add := false) -> void:
	var s := group_entry(address)
	if s.is_empty():
		if not add:
			return
		s = {"address": address}
		group_servers.append(s)
	elif s.title == title and s.scene == scene:
		return
	s.title = title
	s.scene = scene
	save_settings()


func forget_group_server(address: String) -> void:
	if Group.address == address and Group.state != Group.State.OFF:
		leave_group()
	group_servers = group_servers.filter(func(s: Dictionary) -> bool: return s.address != address)
	save_settings()


func _on_group_changed() -> void:
	if Group.state == Group.State.OFF and group_stay and Group.refused:
		group_stay = false            # sent away: don't come knocking again
		save_settings()
	if Group.state != Group.State.JOINED:
		return
	if not group_stay:
		group_stay = true
		save_settings()
	note_group_server(Group.address, Group.title, Group.scene, true)


## This install's own random value for group rides; it never leaves the
## computer (GroupRide makes each server a key of its own from it).
func group_secret() -> String:
	var s := get_secret("group_secret")
	if s == "" and not dry_run:
		s = Crypto.new().generate_random_bytes(32).hex_encode()
		set_secret("group_secret", s)
	return s


func _install_key() -> String:
	if FileAccess.file_exists(INSTALL_KEY_PATH):
		var f := FileAccess.open(INSTALL_KEY_PATH, FileAccess.READ)
		if f:
			return f.get_as_text().strip_edges()
	var key := Crypto.new().generate_random_bytes(32).hex_encode()
	var f := FileAccess.open(INSTALL_KEY_PATH, FileAccess.WRITE)
	if f:
		f.store_string(key)
	return key


## Finished rides, newest first: [{journal, fit, meta}].
func list_rides() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var d := DirAccess.open(RideRecorder.RIDES_DIR)
	if d == null:
		return out
	var files := Array(d.get_files())
	files.sort()
	files.reverse()
	for f in files:
		if not f.ends_with(".jsonl"):
			continue
		var r := load_ride(RideRecorder.RIDES_DIR.path_join(f))
		if not r.is_empty():
			out.append(r)
	return out


## Whether list_rides() would find any, without reading them all: a ride is a
## journal with a sample in it, and the first is its second line.
func has_rides() -> bool:
	var d := DirAccess.open(RideRecorder.RIDES_DIR)
	if d == null:
		return false
	for file in d.get_files():
		if not file.ends_with(".jsonl"):
			continue
		var f := FileAccess.open(RideRecorder.RIDES_DIR.path_join(file), FileAccess.READ)
		while f != null and not f.eof_reached():
			var line := f.get_line().strip_edges()
			if line == "":
				continue
			var parsed: Variant = JSON.parse_string(line)   # (read as RideRecorder.load_journal reads it)
			if parsed is Dictionary and parsed.has("s") and not parsed.has("meta"):
				return true
	return false


## One of them, or {} when there is nothing in it.
func load_ride(path: String) -> Dictionary:
	var j := RideRecorder.load_journal(path)
	if j.is_empty() or j.samples.is_empty():
		return {}
	return {"journal": path, "fit": path.get_basename() + ".fit", "meta": j.meta, "samples": j.samples.size(),
		"trace": j.samples, "completed": bool(j.get("end", {}).get("completed", false)), "finished": j.has("end")}


func save_settings() -> void:
	if dry_run:      # tooling (ridecheck, preview scripts) shares the rider's settings file: leave it be
		return
	_cfg.set_value("rider", "ftp", ftp)
	_cfg.set_value("rider", "weight_kg", weight_kg)
	_cfg.set_value("rider", "units", units)
	_cfg.set_value("rider", "auto_pause", auto_pause)
	_cfg.set_value("app", "guide_seen", guide_seen)
	_cfg.set_value("group", "server", group_server)
	_cfg.set_value("rider", "name", rider_name)
	_cfg.set_value("group", "servers", group_servers)
	_cfg.set_value("group", "stay", group_stay)
	_cfg.set_value("rider", "character", JSON.stringify(character))
	_cfg.set_value("rider", "route_difficulty", route_difficulty)
	_cfg.set_value("scene", "look_mode", look_mode)
	_cfg.set_value("scene", "real_default", true)
	_cfg.set_value("scene", "real_quality", real_quality)
	_cfg.set_value("scene", "show_fps", show_fps)
	_cfg.set_value("scene", "ride_view", ride_view)
	_cfg.set_value("scene", "hud_style", hud_style)
	_cfg.set_value("voice", "on", coach_voice_on)
	_cfg.set_value("voice", "voice", coach_voice)
	_cfg.set_value("voice", "volume", coach_voice_volume)
	_cfg.set_value("scene", "preset", scene_preset)
	_cfg.set_value("scene", "route", ride_route_path)
	_cfg.set_value("scene", "season", ride_season)
	_cfg.set_value("scene", "time_of_day", time_of_day)
	for key in scene_tuning:
		_cfg.set_value("scene_tuning", key, scene_tuning[key])
	_cfg.save(SETTINGS_PATH)


func reset_tuning() -> void:
	for row in TUNING_SPEC:
		scene_tuning[row[0]] = float(row[5])
	save_settings()


const DELETED_WORKOUTS_DIR := "user://workouts/deleted"


## True for files the user added (bundled and calendar workouts cannot be deleted here).
func is_user_workout(path: String) -> bool:
	return path.begins_with(USER_WORKOUTS_DIR + "/") and not path.begins_with(DELETED_WORKOUTS_DIR)


## Never destroys the file: it moves into workouts/deleted, with a timestamp if the name is taken.
func delete_workout(path: String) -> bool:
	if not is_user_workout(path):
		return false
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DELETED_WORKOUTS_DIR))
	var dest := DELETED_WORKOUTS_DIR.path_join(path.get_file())
	if FileAccess.file_exists(dest):
		dest = DELETED_WORKOUTS_DIR.path_join("%s-%d.%s" % [path.get_file().get_basename(), int(Time.get_unix_time_from_system()), path.get_extension()])
	return DirAccess.rename_absolute(ProjectSettings.globalize_path(path), ProjectSettings.globalize_path(dest)) == OK


## Bundled and user-added workout files.
func list_workout_files() -> Array[String]:
	var out: Array[String] = []
	for dir_path in ["res://workouts", USER_WORKOUTS_DIR]:
		var d := DirAccess.open(dir_path)
		if d == null:
			continue
		for f in d.get_files():   # get_files() skips subfolders, so workouts/deleted stays hidden
			if WorkoutLoader.supported(f):
				out.append(dir_path.path_join(f))
	out.sort()
	return out


## Queue a route's scenery lookup (OpenStreetMap, once per route).
func look_up_route(path: String) -> void:
	if _lookup_queue.has(path):
		return
	_lookup_queue.append(path)
	if _lookup_queue.size() == 1:
		_next_lookup()


## One route at a time: its land cover (OpenStreetMap), then its real ground.
func _next_lookup() -> void:
	if _lookup_queue.is_empty() or route_lookup.busy or route_terrain.busy:
		return
	var path := _lookup_queue[0]
	var r := RouteLibrary.load_route(path)
	if r == null:
		_lookup_queue.pop_front()
		_next_lookup()
		return
	if not RouteLibrary.has_scenery(path):
		route_lookup.look_up(r, path)
	elif not RouteElevation.has_dem(path):
		route_terrain.fetch(r, path)
	else:
		_lookup_queue.pop_front()
		route_scenery_ready.emit(path)
		_next_lookup()


## What the lookup in progress is doing, for the cards and sheet.
func lookup_status() -> String:
	if route_terrain.busy:
		return route_terrain.status
	return route_lookup.status


func is_looking_up(path: String) -> bool:
	return _lookup_queue.has(path)


## macOS app menu → "About Groove". Home answers it with Settings at the
## version; mid-ride it is ignored rather than interrupting the workout.
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_ABOUT:
		var screen := get_tree().current_scene
		if screen and screen.has_method("open_about"):
			screen.call("open_about")


## F11 switches full screen on and off, on any screen; so does Alt+Enter on
## Windows and Linux. (A Mac has its own way, the green button, and that works
## without this; Windows and Linux have none unless the game gives one.)
func _input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k == null or not k.pressed or k.echo:
		return
	var alt_enter := k.alt_pressed and k.keycode in [KEY_ENTER, KEY_KP_ENTER] and OS.get_name() != "macOS"
	if k.keycode == KEY_F11 or alt_enter:
		toggle_fullscreen()
		get_viewport().set_input_as_handled()


func toggle_fullscreen() -> void:
	var w := get_window()
	if w.mode in [Window.MODE_FULLSCREEN, Window.MODE_EXCLUSIVE_FULLSCREEN]:
		w.mode = _windowed_mode
	else:
		_windowed_mode = w.mode   # maximized or a plain window: back to that afterwards
		w.mode = Window.MODE_FULLSCREEN


## Changes screen behind the loading screen: building a screen holds every frame
## until it is done, so the loading screen is drawn first.
func go_to(scene_path: String) -> void:
	if _loading == null:
		_loading = LoadingScreen.new()
		add_child(_loading)
	_loading.show_now()
	await get_tree().process_frame      # one frame with it on screen ...
	await get_tree().process_frame
	get_tree().change_scene_to_file(scene_path)


func imperial() -> bool:
	return units == "imperial"


## Speed in the user's unit from m/s, and the unit label.
func speed_text(mps: float) -> String:
	return "%d" % int(round(mps * (2.23694 if imperial() else 3.6)))


func speed_unit() -> String:
	return "MPH" if imperial() else "KM/H"


func distance_text(metres: float, decimals := 1) -> String:
	return ("%.*f" % [decimals, metres / (1609.344 if imperial() else 1000.0)])


func distance_unit() -> String:
	return "MI" if imperial() else "KM"


## Climbing in the user's unit from metres (feet with miles), and the unit label.
func climb(metres: float) -> float:
	return metres * (3.28084 if imperial() else 1.0)


func climb_unit() -> String:
	return "FT" if imperial() else "M"


## `path` if nothing is there, else the same name with " (2)", " (3)"... before
## the extension: a file brought in never replaces one already kept.
static func free_path(path: String) -> String:
	var out := path
	var n := 2
	while FileAccess.file_exists(out):
		out = "%s (%d).%s" % [path.get_basename(), n, path.get_extension()]
		n += 1
	return out
