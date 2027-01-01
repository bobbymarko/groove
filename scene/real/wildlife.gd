class_name Wildlife
extends Node3D
## The realistic look's wildlife (R44). Every CHECK_EVERY metres ridden it looks
## at a spot on the land ahead, out of the rider's reach but in view, and for
## each species rolls against how rare it is, how busy it is at this hour,
## season and weather, and how well the spot suits it (WildSpecies). A hit
## places a group there: deer grazing at a wood's edge, a fox in a field, a
## raccoon by water, birds. Encounters are spaced out and few at a time, so one
## is a small event. Counts what the rider passed close enough to see.

const CHECK_EVERY := 25.0        ## metres ridden between looks for an encounter
const AHEAD := Vector2(110.0, 190.0)
const MIN_GAP := 150.0           ## metres ridden after an encounter before the next
const MAX_GROUPS := 3
const SPOT_RANGE := 85.0         ## seen: this near and in front of the rider
const GONE_AT := 280.0
const CROSS_EVERY := 180.0       ## seconds between deer crossings at most
const CROSS_TIME := 5.0          ## seconds a deer takes to turn, start and bound across
const CROSS_CLEAR := 18.0        ## metres still between it and the rider when it is over
const VERGE := Vector2(2.4, 5.0) ## metres off the trail's middle for birds on the ground: beside it, never on it
const FAR_STEP := 110.0          ## beyond this a slow animal is stepped every FAR_EVERY frames (past every species' notice range)
const FAR_EVERY := 3
const SEASONS: Array[String] = ["winter", "autumn", "spring"]    ## the biomes that are a season of their own (the rest: summer)
const JUMP := 50.0               ## metres in one frame that no riding covers: the distance was set (a Skip), not ridden

var terrain: TerrainStreamer
var trail: Trail
var hour := 12.0
var rain := 0.0
var spotted := {}                ## species id -> how many seen
var force: Array[String] = []    ## tooling: these species ahead of the rider at once
var force_lat := Vector2(9.0, 16.0)   ## how far off the trail a forced animal stands (m); the menus' backdrop wants it near
var _groups: Array[Dictionary] = []   ## {id, members: Array[Node3D], seen, cross_to, cross_at, count, reach}
var _rng := RandomNumberGenerator.new()
var _since := 0.0
var _gap := 60.0
var _last_d := -INF
var _clock := 0.0
var _last_cross := -INF
var _count := 0
var _frame := 0
var _speed := 0.0                 ## the rider's, m/s: a crossing deer must be over and gone before the rider is there


func _init() -> void:
	name = "Wildlife"
	_rng.seed = int(Time.get_unix_time_from_system())


func reseed(s: int) -> void:
	_rng.seed = s


## Season from the biome: route biomes carry it (autumn colours in autumn).
static func season_of(biome: String) -> String:
	return biome if biome in SEASONS else "summer"


## Metres ridden since the last frame, from the distance then and now. Going back
## counts as none, and so does a jump ahead (a Skip): counted as riding, a few
## kilometres skipped made the next look for an animal all but sure to find one. Pure (unit-tested).
static func ridden(last_d: float, distance: float) -> float:
	if last_d == -INF:
		return 0.0
	var moved := maxf(distance - last_d, 0.0)
	return moved if moved <= JUMP else 0.0


func update(delta: float, rider: Vector3, distance: float, rider_speed: float, look: Vector3) -> void:
	_clock += delta
	_speed = rider_speed
	var moved := ridden(_last_d, distance)
	_last_d = distance
	_since += moved
	_gap -= moved
	if not force.is_empty():
		for id in force:
			var spot := _forced_spot(id, distance)
			if not spot.is_empty():
				print("[wild] %s at %s" % [id, spot.pos])     # tooling: where to point a camera
			_spawn(id, spot, distance)
		force.clear()
	if _since >= CHECK_EVERY:
		_consider(distance, _since)
		_since = 0.0
	var moving := rider_speed > 0.6
	var flat_look := Vector3(look.x, 0.0, look.z).normalized()
	# "Behind" for taking one away is behind the eye too (a camera looking back or from the side).
	var eye_look := flat_look
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	if cam != null:
		var f := -cam.global_transform.basis.z
		eye_look = Vector3(f.x, 0.0, f.z).normalized()
	_frame += 1
	for gi in range(_groups.size() - 1, -1, -1):
		var g: Dictionary = _groups[gi]
		var members: Array = g.members
		if g.get("cross_to") != null and members.size() > 0:
			var lead := members[0] as Node3D
			if lead.position.distance_to(rider) < cross_room(float(g.cross_at), rider_speed):
				for m in members:
					(m as WildAnimal).cross(g.cross_to + Vector3(_rng.randf_range(-3, 3), 0.0, _rng.randf_range(-3, 3)))
				g.cross_to = null
		for mi in range(members.size() - 1, -1, -1):
			var m := members[mi] as Node3D
			var to := m.position - rider
			var far := to.length()
			var behind := to.dot(flat_look) < 0.0 and to.dot(eye_look) < 0.0
			if m is WildAnimal:
				var a := m as WildAnimal
				# (a far one standing or walking: every few frames, with the time since its last step)
				a.owed += delta
				if far < FAR_STEP or a.speed > 2.0 or (_frame + mi) % FAR_EVERY == 0:
					a.step(a.owed, rider, moving)
					a.owed = 0.0
				if a.gone and far > 60.0 or far > GONE_AT or (far > 120.0 and behind):
					m.queue_free()
					members.remove_at(mi)
					continue
			elif m is WildFlock:
				var fl := m as WildFlock
				fl.step(delta, rider, moving)
				# (a flock's node stays at the origin: its birds carry their own places)
				to = fl.centre() - rider
				far = Vector2(to.x, to.z).length()
				behind = to.dot(flat_look) < 0.0 and to.dot(eye_look) < 0.0
				# (a hawk left far behind goes too: it would hold a group's place for minutes)
				if fl.gone or ((fl.kind == "ground_birds" or fl.kind == "water_birds") and far > GONE_AT) \
						or (fl.kind == "soar" and far > GONE_AT and behind):
					m.queue_free()
					members.remove_at(mi)
					continue
			# (birds overhead count from further off: a hawk or a skein of geese is seen from afar)
			var reach := float(g.reach)
			if not bool(g.seen) and far < reach and Vector3(to.x, 0.0, to.z).normalized().dot(flat_look) > 0.55:
				g.seen = true
				spotted[g.id] = int(spotted.get(g.id, 0)) + int(g.count)
		if members.is_empty():
			_groups.remove_at(gi)


## How far ahead of the rider a deer may start across the trail: `least`, or
## further for a fast rider, so it is across (some 5 s from standing 22 m off)
## and well clear before the rider gets there.
static func cross_room(least: float, rider_speed: float) -> float:
	return maxf(least, rider_speed * CROSS_TIME + CROSS_CLEAR)


## One look at the land ahead: maybe an encounter there.
func _consider(distance: float, metres: float) -> void:
	if _gap > 0.0 or _groups.size() >= MAX_GROUPS:
		return
	var ids: Array = WildSpecies.SPECIES.keys()
	ids.shuffle()
	for id: String in ids:
		var spot := _spot(id, distance, -1.0, -1.0, false)
		if spot.is_empty():
			continue
		var cover: Dictionary = spot.cover
		var act := WildSpecies.activity(id, hour, season_of(str(cover.biome)), rain)
		var hab := WildSpecies.habitat(id, cover)
		# (the roll first: the look along the land for a clear sight is the dear part, and most rolls miss)
		if _rng.randf() < WildSpecies.encounter_chance(id, act, hab, metres):
			if not _seen_from_trail(id, spot):
				continue
			_spawn(id, spot, distance)
			_gap = MIN_GAP
			return


## A spot for a species ahead of the rider, off the trail: {pos, away, cover} ({} if wet).
## `sight` false leaves the look for a clear sight to the caller (_seen_from_trail).
func _spot(id: String, distance: float, ahead := -1.0, lat := -1.0, sight := true) -> Dictionary:
	var d := distance + (ahead if ahead > 0.0 else _rng.randf_range(AHEAD.x, AHEAD.y))
	var side := 1.0 if _rng.randf() < 0.5 else -1.0
	if lat < 0.0:
		lat = {"rabbit": _rng.randf_range(7.0, 30.0), "raccoon": _rng.randf_range(10.0, 45.0), "songbird": _rng.randf_range(VERGE.x, VERGE.y),
			"crow": _rng.randf_range(VERGE.x + 1.0, VERGE.y + 3.0) if _rng.randf() < 0.6 else _rng.randf_range(18.0, 50.0), "hawk": _rng.randf_range(30.0, 90.0), "geese": 0.0, "duck": 0.0}.get(id, _rng.randf_range(14.0, 60.0))
	var p := trail.position_at(d)
	var hd := trail.heading_at(d)
	var out := Vector3(hd.z, 0.0, -hd.x).normalized() * side
	var pos := p + out * lat
	pos.y = terrain.surface(pos.x, pos.z)
	var cover := terrain.cover_at(pos.x, pos.z)
	if id == "duck":
		# Out on open water near the trail ahead.
		var w := terrain.water_spot(p.x, p.z, 160.0)
		if w.w <= 0.0:
			return {}
		pos = Vector3(w.x, w.y, w.z)
		cover = terrain.cover_at(pos.x, pos.z)
		cover["water"] = 1.0
		return {"pos": pos, "away": (pos - p).normalized(), "cover": cover, "d": d, "side": side, "level": w.y}
	if bool(cover.wet):
		return {}
	# Somewhere a rider will see it: not deep in thick woods, and in sight from
	# the trail 50 m before (no rise or bank of the land in between).
	var spot := {"pos": pos, "away": out, "cover": cover, "d": d, "side": side}
	if str(WildSpecies.SPECIES[id].kind) in ["quad", "ground_birds"]:
		if float(cover.wood) > 0.75 or (sight and not _seen_from_trail(id, spot)):
			return {}
	return spot


## A spot in sight from the trail 50 m before it (kinds on the ground; the rest are always seen).
func _seen_from_trail(id: String, spot: Dictionary) -> bool:
	if not str(WildSpecies.SPECIES[id].kind) in ["quad", "ground_birds"] or spot.has("level"):
		return true
	return _in_sight(trail.position_at(float(spot.d) - 50.0) + Vector3.UP * 1.5, (spot.pos as Vector3) + Vector3.UP * 0.6)


## Nothing of the land between a and b (sampled every few metres).
func _in_sight(a: Vector3, b: Vector3) -> bool:
	var n := int(a.distance_to(b) / 4.0)
	for i in range(1, n):
		var p := a.lerp(b, float(i) / n)
		if terrain.surface(p.x, p.z) > p.y - 0.2:
			return false
	return true


func _forced_spot(id: String, distance: float) -> Dictionary:
	var spot := {}
	for i in 20:
		var lat := _rng.randf_range(VERGE.x, VERGE.y) if id in ["songbird", "crow"] else _rng.randf_range(force_lat.x, force_lat.y)
		spot = _spot(id, distance, _rng.randf_range(40.0, 55.0), lat)
		if not spot.is_empty():
			break
	return spot


func _spawn(id: String, spot: Dictionary, distance: float) -> void:
	if spot.is_empty():
		return
	var sp: Dictionary = WildSpecies.SPECIES[id]
	var cover: Dictionary = spot.cover
	var biome := str(cover.biome)
	var n := _rng.randi_range(int(sp.group[0]), int(sp.group[1]))
	# (reach: birds overhead count as seen from further off)
	var g := {"id": id, "members": [], "seen": false, "cross_to": null, "cross_at": 0.0, "count": n,
		"reach": SPOT_RANGE * (1.6 if str(sp.kind) in ["soar", "v"] else 1.0)}
	if str(sp.kind) != "quad":
		_spawn_birds(id, spot, n, g)
		return
	var away: Vector3 = spot.away
	var pos: Vector3 = spot.pos
	# A deer crossing: in woods, now and then, never early in the ride or in rain.
	if id == "deer" and float(cover.wood) + float(cover.edge) > 0.5 and _clock > 60.0 and _clock - _last_cross > CROSS_EVERY \
			and rain < 0.3 and _rng.randf() < 0.35 and force.is_empty():
		var near := _spot(id, distance, cross_room(_rng.randf_range(70.0, 85.0), _speed) + 25.0 * float(_speed > 8.0), 22.0)
		# (only a crossing that found its place counts: the wait until the next, and one or two deer)
		if not near.is_empty():
			_last_cross = _clock
			n = 1 if _rng.randf() < 0.7 else 2
			pos = near.pos
			away = near.away
			var far_side := trail.position_at(float(near.d) + 6.0) - (near.away as Vector3) * 26.0
			g.cross_to = far_side
			g.cross_at = _rng.randf_range(38.0, 48.0)
			g.count = n
	var yaw0 := atan2(-away.z, away.x) + _rng.randf_range(-1.0, 1.0)     # roughly along the trail, either way
	if _rng.randf() < 0.5:
		yaw0 += PI
	for k in n:
		var size := 1.0
		var variant := ""
		if id == "deer":
			if k == 0 and _rng.randf() < 0.25 and season_of(biome) != "spring":
				variant = "buck"
			elif k > 0 and season_of(biome) in ["summer", "autumn"] and _rng.randf() < 0.5:
				size = 0.62                      # a fawn
		elif id == "raccoon" and k > 0:
			size = 0.55                          # kits
		var at := pos + Vector3(_rng.randf_range(-1.0, 1.0), 0.0, _rng.randf_range(-1.0, 1.0)) * (5.0 if id == "deer" else 2.0) * float(k > 0)
		var a := WildAnimal.new()
		add_child(a)
		_count += 1
		a.setup(id, variant, biome, terrain, at, yaw0 + _rng.randf_range(-0.6, 0.6), away, size, hash(_count) ^ _rng.randi())
		(g.members as Array).append(a)
	_groups.append(g)


## A flock where the spot says (geese: crossing high over the trail ahead).
func _spawn_birds(id: String, spot: Dictionary, n: int, g: Dictionary) -> void:
	var f := WildFlock.new()
	add_child(f)
	_count += 1
	var at: Vector3 = spot.pos
	var away: Vector3 = spot.away
	if id == "geese":
		# From well out to one side, across the trail some way ahead, high up.
		var p := trail.position_at(float(spot.d))
		at = p + away * 380.0 + Vector3.UP * _rng.randf_range(60.0, 90.0)
		away = -away
	f.setup(id, terrain, at, n, away, hash(_count) ^ _rng.randi(), float(spot.get("level", NAN)))
	(g.members as Array).append(f)
	_groups.append(g)


## How many animals are about now (tooling, tests).
func alive() -> int:
	var c := 0
	for g in _groups:
		# (animals one by one as they go; a flock is one member of `count` birds)
		var members: Array = g.members
		c += members.size() if members.size() > 0 and members[0] is WildAnimal else int(g.count)
	return c
