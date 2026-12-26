class_name WildSpecies
extends RefCounted
## The realistic look's wildlife (R44): who lives where, when they are out, how
## they take to a passing rider and how rare they are. Data and pure functions
## only (tested without a scene); Wildlife places them, WildAnimal and WildFlock
## move them.
##
## Activity follows Windward's idea (MIT): the hour, season and weather set how
## many of a kind are about, and each chance encounter is a fixed-seed roll
## against that. The behaviour (graze, look up, walk off, bolt) is in the manner
## of forest-walk's deer and birds, written afresh here.

## Every species:
##  kind: "quad" (four legs, WildAnimal), "ground_birds", "soar", "v", "water_birds" (WildFlock)
##  hab: how much it likes each kind of land (cover_at: wood, edge, open, water, snow); its habitat
##       score at a spot is the best of these times what the spot has
##  needs_water: only within reach of water
##  peaks: [hour, spread (hours), height] of its activity through the day; floor: the rest of the time
##  seasons: activity by season (missing: 1)
##  rain: activity in full rain
##  rate: encounters per 10 km ridden through ideal land at its busiest
##  group: [fewest, most]
##  notice, move_off, bolt: metres from a moving rider at which it looks up, leaves, flees
##  biomes: where it lives at all
const SPECIES := {
	"deer": {"kind": "quad", "name": "deer", "plural": "deer",
		"hab": {"edge": 1.0, "open": 0.55, "wood": 0.45, "snow": 0.6},
		"peaks": [[6.5, 1.6, 1.0], [19.3, 1.7, 1.0], [1.0, 3.0, 0.3]], "floor": 0.08,
		"seasons": {"winter": 0.7}, "rain": 0.5, "rate": 3.0, "group": [1, 4],
		"notice": 60.0, "move_off": 25.0, "bolt": 12.0,
		"biomes": ["summer", "autumn", "spring", "winter", "birchwood", "coast", "dunes"]},
	"fox": {"kind": "quad", "name": "fox", "plural": "foxes",
		"hab": {"edge": 0.9, "open": 1.0, "wood": 0.35, "snow": 0.8},
		"peaks": [[20.5, 2.0, 1.0], [5.5, 1.5, 0.8], [1.0, 3.0, 0.6]], "floor": 0.12,
		"rain": 0.5, "rate": 1.2, "group": [1, 1],
		"notice": 40.0, "move_off": 30.0, "bolt": 14.0,
		"biomes": ["summer", "autumn", "spring", "winter", "birchwood", "coast", "dunes"]},
	"rabbit": {"kind": "quad", "name": "rabbit", "plural": "rabbits",
		"hab": {"open": 1.0, "edge": 0.9, "wood": 0.15, "snow": 0.5},
		"peaks": [[7.0, 2.0, 1.0], [18.8, 2.2, 1.0]], "floor": 0.25,
		"rain": 0.4, "rate": 6.0, "group": [1, 2],
		"notice": 20.0, "move_off": 12.0, "bolt": 8.0,
		"biomes": ["summer", "autumn", "spring", "winter", "birchwood", "desert", "canyon", "coast", "dunes"]},
	"raccoon": {"kind": "quad", "name": "raccoon", "plural": "raccoons",
		"hab": {"wood": 1.0, "edge": 0.8, "water": 1.0}, "needs_water": true,
		"peaks": [[22.5, 2.5, 1.0], [2.0, 2.5, 0.9]], "floor": 0.0,
		"seasons": {"winter": 0.0}, "rain": 0.6, "rate": 2.5, "group": [1, 3],
		"notice": 18.0, "move_off": 10.0, "bolt": 6.0,
		"biomes": ["summer", "autumn", "spring", "birchwood"]},
	"songbird": {"kind": "ground_birds", "name": "songbird", "plural": "songbirds",
		"hab": {"edge": 1.0, "open": 0.7, "wood": 0.5, "snow": 0.3},
		"peaks": [[7.5, 2.5, 1.0], [17.5, 2.0, 0.6]], "floor": 0.3, "night": true,
		"seasons": {"winter": 0.4}, "rain": 0.3, "rate": 7.0, "group": [3, 7],
		"notice": 14.0, "move_off": 10.0, "bolt": 7.0,
		"biomes": ["summer", "autumn", "spring", "winter", "birchwood", "coast", "dunes", "tropical"]},
	"crow": {"kind": "ground_birds", "name": "crow", "plural": "crows",
		"hab": {"open": 1.0, "edge": 0.6, "snow": 0.7},
		"peaks": [[9.0, 3.0, 1.0], [16.0, 3.0, 0.8]], "floor": 0.2, "night": true,
		"rain": 0.5, "rate": 3.0, "group": [2, 5],
		"notice": 35.0, "move_off": 25.0, "bolt": 18.0,
		"biomes": ["summer", "autumn", "spring", "winter", "birchwood", "desert", "canyon", "coast", "dunes"]},
	"hawk": {"kind": "soar", "name": "hawk", "plural": "hawks",
		"hab": {"open": 1.0, "edge": 0.7, "snow": 0.4},
		"peaks": [[13.0, 2.5, 1.0]], "floor": 0.05, "night": true,
		"rain": 0.1, "rate": 1.0, "group": [1, 1],
		"notice": 0.0, "move_off": 0.0, "bolt": 0.0,
		"biomes": ["summer", "autumn", "spring", "winter", "birchwood", "desert", "canyon", "coast", "dunes"]},
	"geese": {"kind": "v", "name": "goose", "plural": "geese",
		"hab": {"open": 1.0, "edge": 1.0, "wood": 1.0, "water": 1.0, "snow": 1.0},
		"peaks": [[7.3, 1.2, 1.0], [18.3, 1.2, 1.0]], "floor": 0.0,
		"seasons": {"spring": 1.0, "autumn": 1.0, "summer": 0.15, "winter": 0.0}, "rain": 0.5, "rate": 0.5, "group": [7, 15],
		"notice": 0.0, "move_off": 0.0, "bolt": 0.0,
		"biomes": ["summer", "autumn", "spring", "winter", "birchwood", "coast", "dunes"]},
	"duck": {"kind": "water_birds", "name": "duck", "plural": "ducks",
		"hab": {"water": 1.0}, "needs_water": true,
		"peaks": [[8.0, 3.0, 1.0], [17.0, 3.0, 1.0]], "floor": 0.35, "night": true,
		"seasons": {"winter": 0.3}, "rain": 1.0, "rate": 3.5, "group": [2, 6],
		"notice": 30.0, "move_off": 20.0, "bolt": 12.0,
		"biomes": ["summer", "autumn", "spring", "winter", "birchwood"]},
}


## How busy a species is, 0..1, at this hour (0..24), season and rain (0..1).
static func activity(id: String, hour: float, season: String, rain: float) -> float:
	var sp: Dictionary = SPECIES[id]
	var a := float(sp.floor)
	for pk: Array in sp.peaks:
		var d := absf(fposmod(hour - float(pk[0]) + 12.0, 24.0) - 12.0)    # hours either way round the clock
		a = maxf(a, float(pk[2]) * exp(-0.5 * pow(d / float(pk[1]), 2.0)))
	# Day birds go to roost after dark (night: true marks a day species).
	if bool(sp.get("night", false)):
		a *= _daylight(hour)
	a *= float((sp.get("seasons", {}) as Dictionary).get(season, 1.0))
	a *= lerpf(1.0, float(sp.rain), clampf(rain, 0.0, 1.0))
	return clampf(a, 0.0, 1.0)


## 1 by day, 0 at night, easing over dawn and dusk.
static func _daylight(hour: float) -> float:
	return smoothstep(5.0, 6.5, hour) * (1.0 - smoothstep(19.5, 21.0, hour))


## How well a spot suits a species, 0..1. cover: cover_at's {wood, edge, open, water, snow, biome}.
static func habitat(id: String, cover: Dictionary) -> float:
	var sp: Dictionary = SPECIES[id]
	if not (sp.biomes as Array).has(str(cover.get("biome", "summer"))):
		return 0.0
	var water := float(cover.get("water", 0.0))
	if bool(sp.get("needs_water", false)) and water < 0.25:
		return 0.0
	var best := 0.0
	var hab: Dictionary = sp.hab
	for k in hab:
		best = maxf(best, float(hab[k]) * float(cover.get(k, 0.0)))
	# Snow: only the hardy kinds, and fewer of them.
	var snow := float(cover.get("snow", 0.0))
	if snow > 0.0:
		best *= lerpf(1.0, float(hab.get("snow", 0.0)), snow)
	return clampf(best, 0.0, 1.0)


## Chance of meeting a group of this species while riding `metres` past land
## of this habitat score at this activity (a Poisson rate per 10 km).
static func encounter_chance(id: String, act: float, hab: float, metres: float) -> float:
	var rate := float(SPECIES[id].rate) / 10000.0
	return 1.0 - exp(-rate * act * hab * maxf(metres, 0.0))


## "a fox", "3 deer", "2 geese": for the ride summary.
static func count_phrase(id: String, n: int) -> String:
	var sp: Dictionary = SPECIES[id]
	if n == 1:
		var nm: String = sp.name
		return ("an " if nm[0] in ["a", "e", "i", "o", "u"] else "a ") + nm
	return "%d %s" % [n, sp.plural]


## "Spotted along the way: 3 deer, a fox and a hawk" ("" when nothing was seen).
static func spotted_line(counts: Dictionary) -> String:
	var parts: Array[String] = []
	for id in SPECIES:
		if int(counts.get(id, 0)) > 0:
			parts.append(count_phrase(id, int(counts[id])))
	if parts.is_empty():
		return ""
	var tail: String = parts.pop_back()
	return "Spotted along the way: " + (", ".join(parts) + " and " + tail if not parts.is_empty() else tail)
