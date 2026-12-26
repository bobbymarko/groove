class_name Showcase
extends RefCounted
## Routes that come with Groove, their ground, colour and plants with them
## (assets/routes/<name>, made by tools/build_showcase.py): nothing to look up.

const DIR := "res://assets/routes"
const NAMES: Array[String] = ["angels-landing", "mount-rainier"]

static var _infos := {}


static func list() -> Array[String]:
	var out: Array[String] = []
	for n in NAMES:
		out.append(DIR.path_join(n).path_join("route.gpx"))
	return out


static func is_showcase(path: String) -> bool:
	return path.begins_with(DIR + "/")


## {name, place, biome, virtual: the real trail is closed to bikes}
static func info(path: String) -> Dictionary:
	if not _infos.has(path):
		var v: Variant = JSON.parse_string(FileAccess.get_file_as_string(path.get_base_dir().path_join("info.json")))
		_infos[path] = v if v is Dictionary else {}
	return _infos[path]


static func dress(r: Route) -> void:
	r.biomes = [{"from": 0.0, "to": r.length, "id": str(info(r.source).get("biome", "summer")), "trees": 1.0, "water": false, "mix": ""}] as Array[Dictionary]
