class_name RouteElevation
extends Node
## Downloads the real ground around a route once, at import (R42): zoom-14
## elevation tiles within NEAR_REACH of the route, zoom-10 tiles out to
## FAR_REACH for the horizon. Public AWS Terrain Tiles (no key); cached under
## the route's folder, resumable, and marked done when complete.

signal progress(fraction: float)
signal done(ok: bool, message: String)

const URL := "https://s3.amazonaws.com/elevation-tiles-prod/terrarium/%d/%d/%d.png"
const NEAR_REACH := 1200.0
const FAR_REACH := 8000.0

var busy := false
var status := ""
var _http: HTTPRequest
var _path := ""
var _todo: Array[Vector3i] = []      # (zoom, x, y)
var _total := 0
var _fails := 0


func _ready() -> void:
	_http = HTTPRequest.new()
	_http.timeout = 30.0
	_http.request_completed.connect(_on_completed)
	add_child(_http)


static func dem_dir(gpx_path: String) -> String:
	return gpx_path.get_basename() + ".terrain"


static func has_dem(gpx_path: String) -> bool:
	return Showcase.is_showcase(gpx_path) or FileAccess.file_exists(dem_dir(gpx_path).path_join("done.txt"))


## Every tile the route needs: Vector3i(zoom, x, y).
static func tiles_for(route: Route) -> Array[Vector3i]:
	var seen := {}
	var out: Array[Vector3i] = []
	var d := 0.0
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	while true:
		var ll := route.latlon_at(d)
		lo = Vector2(minf(lo.x, ll.x), minf(lo.y, ll.y))
		hi = Vector2(maxf(hi.x, ll.x), maxf(hi.y, ll.y))
		var dlat := NEAR_REACH / Geo.M_PER_DEG_LAT
		var dlon := NEAR_REACH / (Geo.M_PER_DEG_LON * cos(deg_to_rad(ll.x)))
		_add_range(out, seen, RouteDem.NEAR_ZOOM, Vector2(ll.x - dlat, ll.y - dlon), Vector2(ll.x + dlat, ll.y + dlon))
		if d >= route.length:
			break
		d = minf(d + 300.0, route.length)
	var flat := FAR_REACH / Geo.M_PER_DEG_LAT
	var flon := FAR_REACH / (Geo.M_PER_DEG_LON * cos(deg_to_rad((lo.x + hi.x) * 0.5)))
	_add_range(out, seen, RouteDem.FAR_ZOOM, lo - Vector2(flat, flon), hi + Vector2(flat, flon))
	return out


static func _add_range(out: Array[Vector3i], seen: Dictionary, zoom: int, sw: Vector2, ne: Vector2) -> void:
	var a := Geo.tile_xy(Vector2(ne.x, sw.y), zoom)     # north-west corner: smallest x and y
	var b := Geo.tile_xy(Vector2(sw.x, ne.y), zoom)
	for tx in range(int(a.x), int(b.x) + 1):
		for ty in range(int(a.y), int(b.y) + 1):
			var key := Vector3i(zoom, posmod(tx, 1 << zoom), ty)    # (past the date line the columns start again)
			if not seen.has(key):
				seen[key] = true
				out.append(key)


func fetch(route: Route, gpx_path: String) -> void:
	if busy:
		return
	busy = true
	_path = gpx_path
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dem_dir(gpx_path)))
	_todo.clear()
	for t in tiles_for(route):
		if not FileAccess.file_exists(_file(t)):
			_todo.append(t)         # resume: tiles already saved are kept
	_total = _todo.size()
	_fails = 0
	print("[route terrain] %d tiles to fetch for %s" % [_total, gpx_path.get_file()])
	_next()


func _file(t: Vector3i) -> String:
	return dem_dir(_path).path_join("%d_%d_%d.png" % [t.x, t.y, t.z])


func _next() -> void:
	if _todo.is_empty():
		var f := FileAccess.open(dem_dir(_path).path_join("done.txt"), FileAccess.WRITE)
		if f:
			f.store_string(Time.get_datetime_string_from_system(true))
		_finish(true, "")
		return
	var t := _todo[0]
	status = "Fetching the real ground… %d%%" % int(100.0 * (_total - _todo.size()) / maxf(_total, 1.0))
	progress.emit(float(_total - _todo.size()) / maxf(_total, 1.0))
	if _http.request(URL % [t.x, t.y, t.z], ["User-Agent: Groove/%s (indoor cycling app)" % ProjectSettings.get_setting("application/config/version", "dev")]) != OK:
		_retry()


func _on_completed(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result == HTTPRequest.RESULT_SUCCESS and code == 404:
		_todo.pop_front()           # open sea / no data: that tile is simply missing
		_next()
		return
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		_retry()
		return
	# Only a real tile, safely written, counts: anything else would be marked
	# done and leave a hole in this route's ground for good.
	var png := body.size() > 8 and body[0] == 0x89 and body[1] == 0x50 and body[2] == 0x4E and body[3] == 0x47
	if not png:
		_retry()
		return
	# The tile is here: when it cannot be saved, asking the server for it again
	# does not help (and "the server is not answering" would be untrue).
	if not save_tile(_file(_todo[0]), body):
		_finish(false, "could not save it (disk full, or a file in use)")
		return
	_todo.pop_front()
	_fails = 0
	_next()


## Writes one tile's bytes to `file`, true when it is safely there. Written
## under another name first, then renamed: closed part-way through, the app
## leaves no half tile under the real name for the next fetch to take as done.
static func save_tile(file: String, body: PackedByteArray) -> bool:
	var part := file + ".part"
	var f := FileAccess.open(part, FileAccess.WRITE)
	if f == null:
		return false
	var written := f.store_buffer(body)
	f.close()
	var to := ProjectSettings.globalize_path(file)
	if written:
		if FileAccess.file_exists(to):
			DirAccess.remove_absolute(to)       # (a rename onto a file that is there fails on Windows)
		if DirAccess.rename_absolute(ProjectSettings.globalize_path(part), to) == OK:
			return true
	DirAccess.remove_absolute(ProjectSettings.globalize_path(part))
	return false


func _retry() -> void:
	_fails += 1
	if _fails > 5:
		_finish(false, "the elevation server is not answering")
		return
	await get_tree().create_timer(2.0 * _fails).timeout
	_next()


func _finish(ok: bool, message: String) -> void:
	busy = false
	status = "" if ok else "Real ground not fetched: " + message
	print("[route terrain] done %s: %s" % [_path.get_file(), "ok" if ok else message])
	progress.emit(1.0)
	done.emit(ok, message)
