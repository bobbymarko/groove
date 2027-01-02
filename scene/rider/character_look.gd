class_name CharacterLook
extends RefCounted
## What a rider looks like: body, skin, eyes, one part per slot (hair, top, …)
## with its colour, and the bike. A small Dictionary of ids and "#rrggbb"
## colours, saved in settings (App.character) and small enough to send to other
## riders in multiplayer: send to_net(look), and on the other side build the
## rider from sanitize(received). Anything the receiver does not have (a part
## from a newer Groove, a mod they have not installed) falls back to the
## default, so every rider always shows as someone.
##
## The parts are MakeHuman's (CC0), built into assets/character/mh by
## tools/build_mh_parts.py; parts.json lists them.

const CATALOG_PATH := "res://assets/character/mh/parts.json"
const DIR := "res://assets/character/mh/"
const VERSION := 1
## Part slots in the order the Character screen shows them. A slot may be
## empty ("") except top, bottom and shoes.
const SLOTS := ["hair", "beard", "top", "bottom", "shoes", "gloves", "glasses", "helmet"]
const REQUIRED := ["top", "bottom", "shoes"]
## The game's own bikes. More come from mods (register_mod_bike).
const BIKES := [
	{"id": "hardtail", "name": "Hardtail", "paint": true},     # "paint": its frame takes look.bike_color
	{"id": "packer", "name": "Bikepacker", "paint": true, "bags": true},     # "bags": carries bags in look.bags
	{"id": "gravel", "name": "Gravel bike", "paint": true},
	{"id": "city", "name": "City bike"},
	{"id": "fat", "name": "Fat bike", "paint": true},
	{"id": "bmx", "name": "BMX", "paint": true},
]
const DEFAULT_BIKE := "hardtail"
const DEFAULT_PAINT := "#ef6a01"
const DEFAULT_BAGS := "#404536"     ## look.bags: a colour, or "" for none
## What each body wears until you choose. Hair is the one that differs.
const DEFAULT_HAIR := {"male": "hair_short_a", "female": "hair_ponytail"}

## Mod bikes that are installed here, id -> {name, mod, build: Callable(rider) -> Node3D}.
## A mod adds its own with register_mod_bike(); a rider whose look names one
## that is not here rides the default bike instead.
static var mod_bikes: Dictionary = {}
## Mods' own people, id -> {name, mod, path, bones, size, turn} (ModPerson). look.person names
## one, or is "" for the rider made here; without the mod that rider is shown.
static var mod_people: Dictionary = {}

static var _catalog: Dictionary = {}
static var _there := -1          # is the catalog there? Asked of the disk once (it is asked a dozen times a rider)


static func available() -> bool:
	if _there < 0:
		_there = 1 if FileAccess.file_exists(CATALOG_PATH) else 0
	return _there == 1


static func catalog() -> Dictionary:
	if _catalog.is_empty() and available():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CATALOG_PATH))
		if parsed is Dictionary:
			_catalog = parsed
	return _catalog


static func bodies() -> Array:
	return catalog().get("bodies", {}).keys()


static func body_info(body: String) -> Dictionary:
	return catalog().get("bodies", {}).get(body, {})


static func skins(body: String) -> Array:
	return body_info(body).get("skins", [])


static func eyes() -> Array:
	return catalog().get("eyes", [])


## Every part of one kind ("hair", "top", …) that the body can wear.
static func parts_of(kind: String, body := "") -> Array:
	var out: Array = []
	for p: Dictionary in catalog().get("parts", []):
		if p.kind == kind and (body == "" or p.bodies.has(body)):
			out.append(p)
	return out


static func part(id: String) -> Dictionary:
	for p: Dictionary in catalog().get("parts", []):
		if p.id == id:
			return p
	return {}


## Every bike a rider can pick here: the game's, then installed mods'.
static func bikes() -> Array:
	var out: Array = BIKES.duplicate(true)
	for id: String in mod_bikes:
		out.append({"id": id, "name": str(mod_bikes[id].get("name", id)), "mod": str(mod_bikes[id].get("mod", ""))})
	return out


## A mod's bike (or ride: a horse is fine), shown in the Character screen with
## the game's own. `build` is called with the Rider and returns the model it
## added under it, the game's bike hidden; ids are "<mod id>/<name>" so two
## mods never clash. Riders without the mod see the default bike.
static func register_mod_bike(mod_id: String, bike_id: String, display_name: String, build: Callable) -> String:
	var id := "%s/%s" % [mod_id, bike_id]
	mod_bikes[id] = {"name": display_name, "mod": mod_id, "build": build}
	return id


## A mod's person: a rigged .glb, listed beside Man and Woman. `options`: "bones" (the game's
## bone name -> the model's, for any not found by name), "size" (1 = legs to fit the bikes) and
## "turn_degrees". Returns "" when listed, or what is wrong with the model, in plain words.
static func register_mod_person(mod_id: String, person_id: String, display_name: String, path: String, options := {}) -> String:
	var id := "%s/%s" % [mod_id, person_id]
	if not is_mod_bike_id(id):
		return "its id has characters that cannot be used"
	var bones: Dictionary = options.get("bones", {})
	var wrong := ModPerson.check(path, bones)
	if wrong == "":
		mod_people[id] = {"name": display_name, "mod": mod_id, "path": path, "bones": bones,
			"size": clampf(float(options.get("size", 1.0)), 0.3, 1.5), "turn": deg_to_rad(float(options.get("turn_degrees", 0.0)))}
	return wrong


## The mod person a look shows here, or {} for the rider made in the Character screen.
static func person_to_build(look: Dictionary) -> Dictionary:
	return mod_people.get(str(look.get("person", "")), {})


static func unregister_mod(mod_id: String) -> void:
	for id: String in mod_people.keys():
		if str(mod_people[id].get("mod", "")) == mod_id:
			ModPerson.forget(str(mod_people[id].path))     # its file may change before it is back
			mod_people.erase(id)
	for id: String in mod_bikes.keys():
		if str(mod_bikes[id].get("mod", "")) == mod_id:
			mod_bikes.erase(id)


## "<mod id>/<name>", as register_mod_bike makes them: short, one slash, no odd characters.
static func is_mod_bike_id(id: String) -> bool:
	if id.length() > 80 or id.count("/") != 1 or id.begins_with("/") or id.ends_with("/"):
		return false
	for ch in id:
		if not (ch.is_valid_ascii_identifier() or ch.is_valid_int() or ch in "/-_."):
			return false
	return true


## The bike a rider actually gets for a look: its own, or the default when
## that is a mod's bike that is not installed here.
static func bike_to_build(look: Dictionary) -> String:
	var id := str(look.get("bike", DEFAULT_BIKE))
	return id if _has_id(bikes(), id) else DEFAULT_BIKE


static func default_look(body := "male") -> Dictionary:
	var look := {"v": VERSION, "body": body, "person": "", "skin": "fair", "eyes": "brown", "bike": DEFAULT_BIKE, "bike_color": DEFAULT_PAINT, "bags": DEFAULT_BAGS, "parts": {}}
	var defaults := {"hair": str(DEFAULT_HAIR.get(body, "hair_short_a")), "beard": "", "top": "top_tshirt", "bottom": "bottom_shorts",
		"shoes": "shoes_trainers", "gloves": "", "glasses": "", "helmet": ""}
	for slot: String in SLOTS:
		var id: String = defaults[slot]
		look.parts[slot] = {"id": id, "color": str(part(id).get("color", "#808080")) if id != "" else ""}
	return look


## Hair was too orange and too yellow before 2027: looks saved (or sent by an older
## Groove) in those colours get the natural ones.
const NATURAL_HAIR := {
	"#3a2a1e": "#33271f", "#5e3c22": "#4d3a2d", "#8a5a2a": "#6d5542", "#b07a3e": "#8f775b", "#d8b06a": "#c9a67d", "#a2482a": "#6e4334",
	"#2a1e16": "#2a211b", "#3a2618": "#33271f", "#4a3424": "#4d3a2d", "#4a3020": "#4d3a2d", "#5a3a22": "#4d3a2d", "#5a3e28": "#4d3a2d",
	"#6a4628": "#6d5542", "#6a4a2c": "#6d5542", "#7a5230": "#6d5542",
}


static func _natural(slot: String, color: String) -> String:
	return str(NATURAL_HAIR.get(color.to_lower(), color)) if slot in ["hair", "beard"] else color


## A look anyone can build: known ids only, colours that parse, parts the body
## can wear. Unknown things fall back to the default, never to nothing, so a
## look from a newer Groove or a missing mod still shows a whole rider.
static func sanitize(raw: Variant) -> Dictionary:
	var d := default_look()
	if not raw is Dictionary or not available():
		return d
	var r: Dictionary = raw
	var body := str(r.get("body", d.body))
	if body_info(body).is_empty():
		body = d.body
	d = default_look(body)
	var skin := str(r.get("skin", d.skin))
	d.skin = skin if _has_id(skins(body), skin) else str(skins(body)[0].id) if not skins(body).is_empty() else d.skin
	var eye := str(r.get("eyes", d.eyes))
	d.eyes = eye if _has_id(eyes(), eye) else d.eyes
	var bike := str(r.get("bike", d.bike))
	# A mod's bike is kept even when the mod is not here (yet): mods register
	# after the settings load, and a look from another rider names theirs.
	# Building falls back instead (bike_to_build).
	d.bike = bike if _has_id(bikes(), bike) or is_mod_bike_id(bike) else DEFAULT_BIKE
	var person := str(r.get("person", ""))
	d.person = person if is_mod_bike_id(person) else ""     # kept without its mod, as a bike is
	var paint := str(r.get("bike_color", d.bike_color))
	d.bike_color = paint if _is_color(paint) else DEFAULT_PAINT
	var bags := str(r.get("bags", d.bags))
	d.bags = bags if bags == "" or _is_color(bags) else DEFAULT_BAGS
	var rp: Variant = r.get("parts", {})
	for slot: String in SLOTS:
		var want: Variant = rp.get(slot, null) if rp is Dictionary else null
		if not want is Dictionary:
			continue
		var id := str(want.get("id", ""))
		var p := part(id)
		if id == "" and not slot in REQUIRED:
			d.parts[slot] = {"id": "", "color": ""}
		elif not p.is_empty() and p.kind == slot and p.bodies.has(body):
			var col := str(want.get("color", p.color))
			d.parts[slot] = {"id": id, "color": _natural(slot, col) if _is_color(col) else str(p.color)}
		elif slot == "hair" and _is_color(str(want.get("color", ""))):
			d.parts.hair.color = _natural(slot, str(want.color))     # the other body's hair: this one's own, in the same colour
	return d


## What to send to other riders: the look itself (ids and colours only).
static func to_net(look: Dictionary) -> Dictionary:
	return sanitize(look)


static func color_of(look: Dictionary, slot: String, fallback := Color.WHITE) -> Color:
	var c := str(look.get("parts", {}).get(slot, {}).get("color", ""))
	return Color.from_string(c, fallback) if _is_color(c) else fallback


static func _has_id(list: Array, id: String) -> bool:
	for e: Dictionary in list:
		if str(e.get("id", "")) == id:
			return true
	return false


static func _is_color(s: String) -> bool:
	return s.length() == 7 and s.begins_with("#") and s.substr(1).is_valid_hex_number()
