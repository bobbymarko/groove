class_name Course
extends RefCounted
## A course made for one workout (prototype): an imaginary map laid out so the
## workout's hard blocks climb mountains (switchbacks up a flank to a summit
## loop with the view all round), the recoveries after them descend the far
## side, and the steady riding between rolls along valleys past lakes and over
## rivers. The result is a Route carrying its own ground (Route.land), ridden on
## the true-map rider (R42) like an imported route. Distances come from the
## workout's target watts at the speed a workout ride goes (grade does not
## slow it), so each climb starts about when its interval does.
## The same workout always makes the same course.

const HARD := 0.85              ## a block at or above this fraction of FTP climbs
const GAP := 2600.0             ## easy riding shorter than this between hard blocks stays on the mountain
const EASY_CLIMB := 0.03        ## ...climbing gently (a recovery mid-climb)
const MIN_RISE := 45.0          ## smaller climbs than this are just rolls in the valley
const DESCENT := Vector2(0.045, 0.1)   ## steepest and gentlest grades down after a mountain
const ROLL := 0.92              ## the land rolls and hairpins kick up: ridden, a stretch goes this much less far than steady on its grade
const STEP := 5.0               ## metres between laid points
const SECTOR := 1.3             ## switchbacks keep within this many radians of their side's middle
const LEG := 340.0              ## a switchback leg is at most this long
const TURN := 10.0              ## hairpin radius
const TOP := 40.0               ## the summit loop's radius
const TAIL := 5000.0            ## valley past the workout's end
## Where a course is put on Earth for Strava's map, as Zwift does with its
## worlds: open South Pacific, hundreds of kilometres from any island (and
## from Zwift's worlds), so the map and its segments are ours alone.
const ORIGIN := Vector2(-31.5, -142.0)

var land: CourseLand
var cover := CoverGrid.new()
var points := PackedVector2Array()
var route: Route
## Landmarks by distance along the road, for tooling: {what, at}.
var marks: Array[Dictionary] = []
var plan: Array[Dictionary] = []     ## {kind: "valley" | "mountain", len, ups: [[len, grade]], down: [len, grade]}
var _heading := 0.0                  ## radians, the way the road heads (0 = east)
var _macro := 0.0                    ## the way the course as a whole heads
var _pos := Vector2.ZERO
var _rng := RandomNumberGenerator.new()
var _ridden := 0.0                   ## metres laid since the last bend in the meander


## The seasons a course can be ridden in: the same road, its scenery changed.
const SEASONS: Array[String] = ["spring", "summer", "autumn", "winter"]


## Ride a built course in another season (its road and land stay as they
## are). "live" is today's season (in the northern hemisphere, where the
## rider most likely is: the course itself sits in the open Pacific).
static func set_season(r: Route, chosen: String) -> void:
	var id := season_of(chosen)
	for b in r.biomes:
		b.id = id


static func season_of(chosen: String) -> String:
	return chosen if SEASONS.has(chosen) else RouteLandCover.season(45.0, int(Time.get_date_dict_from_system().month))


## The course for a workout at an FTP and a total mass (rider + bike), in a scenery.
static func make(w: Workout, ftp: float, mass: float, biome := "summer") -> Route:
	# The picker makes the course to show it and the ride makes it again: keep
	# the last one. The same name and plan always lay the same road, so hand out
	# a copy of its route (each caller sets its own season on its own).
	var plan := plan_for(w, ftp, mass)
	if _made == null or _made.route.name != w.name or _made.plan != plan:
		_made = build(w, ftp, mass, biome)
	var r := _made.route.copy()
	for b in r.biomes:
		b.id = biome
	return r


static var _made: Course = null      ## the course make() laid last


static func build(w: Workout, ftp: float, mass: float, biome := "summer") -> Course:
	var c := Course.new()
	var seed_v := hash(w.name) & 0x7FFFFFFF
	c._rng.seed = seed_v
	c.land = CourseLand.new(seed_v % 100000)
	c.plan = plan_for(w, ftp, mass)
	c._lay()
	c.route = c._route(w.name, biome)
	return c


func _mark(what: String) -> void:
	marks.append({"what": what, "at": (points.size() - 1) * STEP})


## How far each stretch of the workout goes and what the land does there.
## Course rides feel their grade in the speed (RideScene), so a climb is ridden
## slower and a descent faster; the lengths here are worked out the same way.
static func plan_for(w: Workout, ftp: float, mass: float) -> Array[Dictionary]:
	var spans: Array[Dictionary] = []          ## {t (s), w (watts), hard}
	for seg in w.segments:
		var f := (seg.power_low + seg.power_high) * 0.5 if seg.has_target() else 0.6
		spans.append({"t": seg.duration, "w": maxf(f * ftp, 60.0), "f": f})
	var out: Array[Dictionary] = []
	var i := 0
	while i < spans.size():
		if float(spans[i].f) < HARD:
			_valley(out, float(spans[i].t) * speed(spans[i].w, 0.0, mass))
			i += 1
			continue
		# A mountain: this hard block and every later one with only a short easy gap between.
		var last := i
		var k := i + 1
		while k < spans.size():
			if float(spans[k].f) >= HARD:
				last = k
				k += 1
				continue
			var gap := 0.0
			var e := k
			while e < spans.size() and float(spans[e].f) < HARD:
				gap += float(spans[e].t) * speed(spans[e].w, EASY_CLIMB * 100.0, mass)
				e += 1
			if e < spans.size() and gap < GAP:
				last = e
				k = e + 1
			else:
				break
		var ups: Array = []
		var rise := 0.0
		for j in range(i, last + 1):
			var f: float = spans[j].f
			var g := clampf(0.05 + (f - HARD) * 0.25, 0.05, 0.1) if f >= HARD else EASY_CLIMB
			var l := float(spans[j].t) * speed(spans[j].w, g * 100.0, mass)
			ups.append([l, g])
			rise += l * g
		i = last + 1
		if rise < MIN_RISE:
			var flat := 0.0
			for u in ups:
				flat += float(u[0])
			_valley(out, flat)
			continue
		# Down the far side in the easy riding that follows: as gently as it allows.
		var easy_t := 0.0
		var easy_w := 0.0
		var e2 := i
		while e2 < spans.size() and float(spans[e2].f) < HARD:
			easy_t += float(spans[e2].t)
			easy_w += float(spans[e2].t) * float(spans[e2].w)
			e2 += 1
		var dw := easy_w / easy_t if easy_t > 0.0 else 0.6 * ftp
		var g_down := DESCENT.y
		for it in 24:
			var lo_g := DESCENT.x + (DESCENT.y - DESCENT.x) * it / 23.0
			if easy_t * speed(dw, -lo_g * 100.0, mass) >= rise / lo_g:
				g_down = lo_g
				break
		var down := rise / g_down
		var take := down / speed(dw, -g_down * 100.0, mass)    # seconds of the workout spent going down
		while take > 0.0 and i < spans.size():
			var t: float = spans[i].t
			if t <= take:
				take -= t
				i += 1
			else:
				spans[i].t = t - take
				take = 0.0
		var ml := down
		for u in ups:
			ml += float(u[0])
		out.append({"kind": "mountain", "len": ml, "ups": ups, "down": [down, g_down], "rise": rise})
	_valley(out, TAIL)
	return out


## Where the plan has the rider t seconds into the workout: ridden at its
## targets (free blocks at 60 %) on the course's own grades, with the ride's
## physics. Skipping a block
## on a course jumps the rider here, so the climbs still meet the intervals.
## `on`: past the route's end they carry on, round a loop or back the way they came;
## `flat_after`: on the level there, as in a ride that is not on the true map.
static func distance_at(r: Route, w: Workout, t: float, ftp: float, mass: float, on := false, loop := false, flat_after := false) -> float:
	if r.length <= 0.0:
		return 0.0                   # a file with no way in it
	var ph := RidePhysics.new()
	ph.grade_effect = 1.0
	ph.crr = RidePhysics.GRAVEL_CRR
	ph.cda = RidePhysics.GRAVEL_CDA
	ph.mass = mass
	var d := 0.0
	var at := 0.0
	const DT := 0.5
	while at < t and (on or d < r.length):
		var f := w.target_fraction_at(at)
		var dt := minf(DT, t - at)
		var lap := int(d / r.length)
		var along := d - lap * r.length
		var grade := r.grade_at(along) if loop or lap % 2 == 0 else -r.grade_at(r.length - along)
		if flat_after and lap > 0:
			grade = 0.0
		d += ph.step(maxf((f if f > 0.0 else 0.6) * ftp, 60.0), grade, dt) * dt
		at += dt
	return d if on else minf(d, r.length)


## Speed (m/s) at a power on a grade (%) for a course ride: gravel rolling and
## air, and the grade felt in full (RidePhysics with grade_effect 1).
static func speed(power_w: float, grade_percent: float, mass: float) -> float:
	return ROLL * _steady(power_w, grade_percent, mass)


static func _steady(power_w: float, grade_percent: float, mass: float) -> float:
	var lo := 0.3
	var hi := RidePhysics.MAX_SPEED
	for it in 40:
		var v := (lo + hi) * 0.5
		var need := (0.5 * RidePhysics.RHO * RidePhysics.GRAVEL_CDA * v * v + RidePhysics.GRAVEL_CRR * mass * RidePhysics.G \
				+ mass * RidePhysics.G * grade_percent / 100.0) * v
		if need < power_w:
			lo = v
		else:
			hi = v
	return (lo + hi) * 0.5


static func _valley(out: Array[Dictionary], l: float) -> void:
	if not out.is_empty() and out[-1].kind == "valley":
		out[-1].len = float(out[-1].len) + l
	else:
		out.append({"kind": "valley", "len": l})


# --- laying the road ----------------------------------------------------------------

func _lay() -> void:
	_emit(_pos)
	var lakes_left := 3
	var since_river := 99999.0
	for b in plan:
		if b.kind == "mountain":
			_mountain(b)
			continue
		var l: float = b.len
		# Clear ground before and after anything that takes room (a mountain's flank sweeps wide).
		if l > 3200.0 and lakes_left > 0:
			lakes_left -= 1
			var lake_len := minf(l * 0.35, 2200.0)
			var before := (l - lake_len) * 0.4
			_straight(before)
			_lake(lake_len)
			var after := l - lake_len - before
			if after > 1400.0:
				_straight(after * 0.5)
				_river()
				_straight(after * 0.5)
			else:
				_straight(after)
			since_river = 0.0
		elif l > 1400.0 and since_river > 2500.0:
			_straight(l * 0.5)
			_river()
			_straight(l * 0.5)
			since_river = l * 0.5
		else:
			_straight(l)
			since_river += l
	land.set_road(points)
	for l in land.lakes:
		_clear_lake(l)
		_fill_lake(l)
	for rv in land.rivers:
		var o: Vector2 = rv.p
		var d: Vector2 = rv.d
		var line := PackedVector2Array()
		var t := -float(rv.len)
		while t <= float(rv.len):
			line.append(o + d * t + d.orthogonal() * CourseLand.river_wander(rv, t))
			t += 20.0
		cover.draw_line(line, float(rv.half) * 2.0, CoverGrid.RIVER, Rect2(-1e7, -1e7, 2e7, 2e7))
	cover.compute_levels(land.height)


func _emit(p: Vector2) -> void:
	points.append(p)
	_pos = p


## Straight on, wandering gently, easing back toward the course's way.
func _straight(l: float) -> void:
	var s := 0.0
	var ph := _rng.randf() * TAU
	while s < l:
		var step := minf(STEP, l - s)
		s += step
		_ridden += step
		_heading = lerp_angle(_heading, _macro, step / 900.0)
		# Leaves and arrives straight (a lake's shore, a mountain's foot), wandering between.
		var amp := smoothstep(0.0, 350.0, s) * smoothstep(0.0, 350.0, l - s)
		var a := _heading + amp * (0.28 * sin(_ridden / 520.0 + ph) + 0.12 * sin(_ridden / 170.0))
		_emit(_pos + Vector2.from_angle(a) * step)


## Round a lake's shore (on one side or the other), then on.
func _lake(l: float) -> void:
	var side := 1.0 if _rng.randf() < 0.5 else -1.0
	var lake := {"c": Vector2.ZERO, "r": _rng.randf_range(190.0, 300.0), "level": 0.0, "ph": _rng.randf() * TAU}
	var a := _heading + side * PI * 0.5 + PI     # from the lake's middle out to the road
	var off := CourseLand.lake_r(lake, a) + 34.0
	var c := _pos - Vector2.from_angle(a) * off
	lake.c = c
	var turn := side                     # round the lake keeping it on that side
	_mark("lake")
	var sweep := minf(l / off, 1.7)
	var swept := 0.0
	while swept < sweep:
		var da := STEP / off
		swept += da
		a += turn * da
		var p := c + Vector2.from_angle(a) * (CourseLand.lake_r(lake, a) + 34.0)
		_emit(p)
	_heading = a + turn * PI * 0.5
	land.lakes.append(lake)
	_straight(maxf(l - sweep * off, 0.0))


## Shrink a lake until the road (its straights wander) keeps 24 m from the water everywhere.
func _clear_lake(lake: Dictionary) -> void:
	var c: Vector2 = lake.c
	var r: float = lake.r
	for p in points:
		var d := p.distance_to(c)
		if d > r * 1.5 + 40.0:
			continue
		var unit := CourseLand.lake_r(lake, (p - c).angle()) / float(lake.r)   # shoreline radius per metre of r
		r = minf(r, (d - 24.0) / unit)
	lake.r = maxf(r, 40.0)
	# Its level: under the lowest ground all round it (no water held up above its shore).
	var low := INF
	for k in 72:
		var a := TAU * k / 72.0
		var rr := CourseLand.lake_r(lake, a)
		for out: float in [4.0, 30.0, 80.0, rr * 0.5 + 100.0]:
			var p := c + Vector2.from_angle(a) * (rr + out)
			low = minf(low, land.base(p.x, p.y))
	lake.level = low - 2.0


func _fill_lake(lake: Dictionary) -> void:
	var c: Vector2 = lake.c
	var reach: float = float(lake.r) * 1.3
	for cz in range(floori((c.y - reach) / CoverGrid.CELL), floori((c.y + reach) / CoverGrid.CELL) + 1):
		for cx in range(floori((c.x - reach) / CoverGrid.CELL), floori((c.x + reach) / CoverGrid.CELL) + 1):
			var p := Vector2((cx + 0.5) * CoverGrid.CELL, (cz + 0.5) * CoverGrid.CELL)
			var d := p.distance_to(c)
			var rr := CourseLand.lake_r(lake, (p - c).angle())
			if d < rr - 6.0:
				cover.paint(Vector2i(cx, cz), CoverGrid.LAKE)
			elif d < rr + 70.0:
				cover.paint(Vector2i(cx, cz), CoverGrid.OPEN)    # a meadow round the shore


## A river across the road here (the road bridges it).
func _river() -> void:
	var d := Vector2.from_angle(_heading).orthogonal()
	_mark("river")
	land.rivers.append({"p": _pos, "d": d, "level": land.base(_pos.x, _pos.y) - 3.5, "half": 9.0, "len": 2200.0})


## Up a mountain by switchbacks, once round the summit, down the far side.
func _mountain(b: Dictionary) -> void:
	var e0 := land.base(_pos.x, _pos.y)
	var ups: Array = b.ups
	# Find the foot radius that brings the last switchback out just under the top.
	# (Bisection: the further out it starts, the further from the top it ends.)
	var lo := TOP + 120.0
	var hi := float(b.rise) / CourseLand.FLANK * 2.0 + 1500.0
	for it in 22:
		var mid_r := (lo + hi) * 0.5
		if float(_walk(mid_r, PI, PI, ups, false, 1.0).r) < TOP + 12.0:
			lo = mid_r
		else:
			hi = mid_r
	var r0 := hi
	var walk := _walk(r0, PI, PI, ups, false, 1.0)
	var c := _pos + Vector2.from_angle(_heading) * r0
	var spin := _heading                       # the walk is laid out heading east; turn it to the road's way
	var peak := e0 + CourseLand.FLANK * r0
	land.mountains.append({"c": c, "peak": peak, "foot": r0})
	_mark("climb")
	for p: Vector2 in walk.pts:
		_emit(c + p.rotated(spin))
	# Round the summit to the far side's first switchback.
	var dir: float = walk.dir
	var a: float = walk.a
	var target := -dir * SECTOR * 0.85           # the far side's edge, so its first leg crosses it
	var delta := dir * fposmod(dir * (target - a), TAU)
	var top_r: float = walk.r
	var n := int(ceil(absf(delta) * top_r / STEP))
	for k in range(1, n + 1):
		_emit(c + Vector2.from_angle(a + delta * k / n).rotated(spin) * top_r)
	_mark("summit")
	var down: Array = b.down
	var grade: float = down[1]
	var desc := _walk(top_r, target, 0.0, [[INF, grade]], true, dir, r0)
	for p: Vector2 in desc.pts:
		_emit(c + p.rotated(spin))
	_heading = float(desc.a) + spin
	# Bare rock and scrub over the top.
	var bare := r0 * 0.22
	var scrub := r0 * 0.4
	for cz in range(floori((c.y - scrub) / CoverGrid.CELL), floori((c.y + scrub) / CoverGrid.CELL) + 1):
		for cx in range(floori((c.x - scrub) / CoverGrid.CELL), floori((c.x + scrub) / CoverGrid.CELL) + 1):
			var d := Vector2((cx + 0.5) * CoverGrid.CELL, (cz + 0.5) * CoverGrid.CELL).distance_to(c)
			if d < bare:
				cover.paint(Vector2i(cx, cz), CoverGrid.BARREN)
			elif d < scrub:
				cover.paint(Vector2i(cx, cz), CoverGrid.SCRUB)


## Switchbacks on a cone around the origin, starting r out at angle a, within
## SECTOR of angle mid: each piece [length, grade] climbs inward (or, outward,
## descends) at its grade; a leg turns back on a hairpin at the sector's edge
## or after LEG metres. dir: which way round it sets off. Outward walks stop at radius stop_r.
## Returns {pts, r, a, dir}.
func _walk(r: float, a: float, mid: float, pieces: Array, outward: bool, dir := 1.0, stop_r := INF) -> Dictionary:
	var pts := PackedVector2Array()
	var leg := 0.0
	var sgn := 1.0 if outward else -1.0
	for piece in pieces:
		var left: float = piece[0]
		var dr := clampf(float(piece[1]) / CourseLand.FLANK, 0.0, 0.75) * sgn
		while left > 0.0:
			if outward and r >= stop_r:
				return {"pts": pts, "r": r, "a": a, "dir": dir}
			var step := minf(STEP, left)
			var na := a + dir * sqrt(1.0 - dr * dr) * step / maxf(r, 5.0)
			if leg > minf(LEG, r * 1.6) or absf(angle_difference(mid, na)) > SECTOR:
				# Hairpin: a half circle, inward going up, outward going down.
				var p := Vector2.from_angle(a) * r
				var t := Vector2.from_angle(a + dir * PI * 0.5)
				var nrm := Vector2.from_angle(a) * sgn
				var q := p + nrm * TURN
				var m := int(ceil(PI * TURN / STEP))
				for k in range(1, m + 1):
					var u := PI * k / m
					pts.append(q - nrm * cos(u) * TURN + t * sin(u) * TURN)
				var pe := p + nrm * 2.0 * TURN
				r = pe.length()
				a = pe.angle()
				dir = -dir
				leg = 0.0
				left -= PI * TURN
				continue
			a = na
			r = maxf(r + dr * step, TOP)
			leg += step
			left -= step
			pts.append(Vector2.from_angle(a) * r)
	return {"pts": pts, "r": r, "a": a, "dir": dir}


# --- the route ------------------------------------------------------------------------

func _route(title: String, biome: String) -> Route:
	var r := Route.new()
	r.name = title
	var g := Geo.new(ORIGIN.x, ORIGIN.y)
	for p in points:
		var ll := g.to_latlon(p)
		r.lats.append(ll.x)
		r.lons.append(ll.y)
		r.eles.append(land.height(p.x, p.y))
	r.has_elevation = true
	r.finish()
	r.biomes = [{"from": 0.0, "to": r.length, "id": biome, "trees": 1.0, "water": true}]
	r.land = land
	r.land_cover = cover
	r.frame = g
	return r
