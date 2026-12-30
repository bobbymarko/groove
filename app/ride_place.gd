class_name RidePlace
extends RefCounted
## The place the next workout ride goes: what Where to ride (ScenePicker) saved
## last (App.ride_route_path, scene_preset, ride_season), or the group's scenery
## when riding with others (R52).


## "course", "route" or "scene", falling back when the saved one can't be had.
static func kind() -> String:
	if Group.joined():
		return "scene"
	if App.ride_route_path == "course" and App.look_mode == "real":
		return "course"
	if App.ride_route_path not in ["", "course"] and FileAccess.file_exists(App.ride_route_path):
		return "route"
	return "scene"


## The scenery the world behind Home shows for it.
static func preset() -> String:
	if Group.joined():
		return Group.scene
	match kind():
		"course": return Course.season_of(App.ride_season)
		"route":
			if Showcase.is_showcase(App.ride_route_path):
				return str(Showcase.info(App.ride_route_path).get("biome", "summer"))
			if App.ride_season != "live":
				return App.ride_season
			var r := RouteLibrary.load_route(App.ride_route_path)
			return route_preset(r) if r else "summer"
	return App.scene_preset if ScenePicker.offered(App.scene_preset) else "summer"


## Most of a route's scenery.
static func route_preset(r: Route) -> String:
	var by := {}
	for b in r.biomes:
		by[str(b.id)] = float(by.get(str(b.id), 0.0)) + float(b.to) - float(b.from)
	var best := "summer"
	var most := 0.0
	for id: String in by:
		if by[id] > most and ScenePreset.PRESETS.has(id):
			most = by[id]
			best = id
	return best


static var _route_names := {}     ## route file -> [when it changed, its name]


static func title() -> String:
	match kind():
		"course": return "%s course" % ScenePreset.get_preset(preset()).name
		"route":
			# Home asks at every word from Devices (every 15 s while a device is
			# looked for): the name is kept, not the whole route read again for it.
			var path := App.ride_route_path
			var at := 0 if path.begins_with("res://") else int(FileAccess.get_modified_time(path))
			var known: Array = _route_names.get(path, [])
			if known.is_empty() or known[0] != at:
				var r := RouteLibrary.load_route(path)
				known = [at, r.name if r else null]
				_route_names[path] = known
			if known[1] != null:
				return known[1]
	return str(ScenePreset.get_preset(preset()).name)


## A still of a scenery for cards, or null.
static func picture(id: String) -> Texture2D:
	var path := "res://assets/images/places/%s.jpg" % id
	return load(path) if ResourceLoader.exists(path) else null


## Set App up to ride `w` there.
static func prepare(w: Workout) -> void:
	App.workout = w
	App.route = null
	App.route_free = false
	match kind():
		"course":
			App.route = Course.make(w, App.ftp, App.weight_kg + App.BIKE_KG, Course.season_of(App.ride_season))
		"route":
			var r := RouteLibrary.load_route(App.ride_route_path)
			if r and App.ride_season != "live":
				RouteLibrary.set_season(r, App.ride_season)
			App.route = r
