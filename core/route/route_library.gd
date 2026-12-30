class_name RouteLibrary
extends RefCounted
## The user's imported routes: each GPX is copied into user://routes beside a
## sidecar (<name>.route.json) holding its looked-up land cover, so the lookup
## happens once. Deleting moves both into routes/deleted, never destroying them.

const DIR := "user://routes"
const DELETED_DIR := "user://routes/deleted"
const FILTER := "*.gpx ; GPX routes"

static var last_error := ""
## Routes read so far: path -> [the file's modified time and size, Route as parsed]. The
## pickers ask for every route each time they open; reading a long GPX takes a while.
static var _read: Dictionary = {}


static func supported(path: String) -> bool:
	return path.get_extension().to_lower() == "gpx"


## Copy a GPX into the library after checking it parses. Returns the library
## path, or "" with last_error set.
static func import(path: String) -> String:
	var r := GpxParser.parse_file(path)
	if r == null:
		last_error = GpxParser.last_error
		return ""
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DIR))
	var dest := DIR.path_join(path.get_file())
	if FileAccess.file_exists(dest):
		dest = DIR.path_join("%s-%d.gpx" % [path.get_file().get_basename(), int(Time.get_unix_time_from_system())])
	if DirAccess.copy_absolute(path, ProjectSettings.globalize_path(dest)) != OK:
		last_error = "could not copy the file into the library"
		return ""
	return dest


static func list() -> Array[String]:
	var out: Array[String] = []
	var d := DirAccess.open(DIR)
	if d == null:
		return out
	for f in d.get_files():
		if supported(f):
			out.append(DIR.path_join(f))
	out.sort()
	return out


## Every route to choose from: the ones that come with Groove, then the user's.
static func all() -> Array[String]:
	return Showcase.list() + list()


static func sidecar_path(gpx_path: String) -> String:
	return gpx_path.get_basename() + ".route.json"


## The route with its saved scenery (no scenery yet if never looked up).
static func load_route(gpx_path: String) -> Route:
	var r := _parsed(gpx_path)
	if r == null:
		last_error = GpxParser.last_error
		return null
	r.source = gpx_path
	if Showcase.is_showcase(gpx_path):
		Showcase.dress(r)
		return r
	var side := sidecar_path(gpx_path)
	if FileAccess.file_exists(side):
		var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(side))
		if data is Dictionary:
			apply_sidecar(r, data)
	return r


## The route as its file gives it: a fresh copy each time (callers dress and
## change theirs), read again only when the file has changed.
static func _parsed(gpx_path: String) -> Route:
	# (a route that comes with Groove never changes, and a packed file has no time to ask for)
	var stamp := "packed"
	if not Showcase.is_showcase(gpx_path):
		if not FileAccess.file_exists(gpx_path):
			_read.erase(gpx_path)
			return GpxParser.parse_file(gpx_path)      # (gone: the parser says so)
		stamp = "%d %d" % [FileAccess.get_modified_time(gpx_path), FileAccess.get_size(gpx_path)]
	var have: Variant = _read.get(gpx_path)
	if have != null and str(have[0]) == stamp:
		return (have[1] as Route).copy()
	var r := GpxParser.parse_file(gpx_path)
	if r != null:
		_read[gpx_path] = [stamp, r.copy()]
	else:
		_read.erase(gpx_path)
	return r


## Ride a loaded route in a season the rider chose ("" or "live": today's at
## the route's place). Does nothing for a route whose scenery was never looked up.
static func set_season(r: Route, chosen: String) -> void:
	var side := sidecar_path(r.source)
	if r.source == "" or not FileAccess.file_exists(side):
		return
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(side))
	if data is Dictionary:
		apply_sidecar(r, data, 0, "" if chosen == "live" else chosen)


static func has_scenery(gpx_path: String) -> bool:
	return FileAccess.file_exists(sidecar_path(gpx_path))


## Turn saved land cover into scenery for the given month (today's by
## default), or for a season the rider chose ("spring" … "winter").
static func apply_sidecar(r: Route, data: Dictionary, month: int = 0, chosen := "") -> void:
	if month <= 0:
		month = int(Time.get_date_dict_from_system().month)
	r.biomes = RouteLandCover.biomes_from_cover(r, data.get("cover", []), month, chosen)
	r.estimated = bool(data.get("estimated", false))


static func save_cover(gpx_path: String, cover: Array, estimated: bool) -> void:
	var data := {"version": 1, "looked_up": Time.get_datetime_string_from_system(true), "estimated": estimated, "cover": cover}
	var f := FileAccess.open(sidecar_path(gpx_path), FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(data, "  "))


static func delete(gpx_path: String) -> bool:
	if not gpx_path.begins_with(DIR + "/") or gpx_path.begins_with(DELETED_DIR):
		return false
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DELETED_DIR))
	var stamp := int(Time.get_unix_time_from_system())
	for p in [gpx_path, sidecar_path(gpx_path), RouteLandCover.partial_path(gpx_path), RouteLandCover.grid_path(gpx_path), RouteElevation.dem_dir(gpx_path)]:
		if FileAccess.file_exists(p) or DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(p)):
			var dest := DELETED_DIR.path_join("%d-%s" % [stamp, p.get_file()])
			DirAccess.rename_absolute(ProjectSettings.globalize_path(p), ProjectSettings.globalize_path(dest))
	return true
