class_name RouteTrail
extends Trail
## The trail along a real route's shape (R42): every corner, switchback and
## loop, in the route's flat metre frame. Same calls as Trail, by trail
## distance z (the route's metre 0 sits at `start`, where every ride begins).
## Corners are rounded a little so the wheel never meets a kink. Past the end a
## loop carries on round; a point-to-point route turns back the way it came.

const STEP_R := 2.0          ## metres between path samples
const SMOOTH := 4            ## moving average over ±4 samples (±8 m), twice
const CELL := 32.0           ## nearest-point grid
const SNAP_IN := 2.5          ## a later pass this close to an earlier one is the same road
const SNAP_OUT := 5.0
const SNAP_GAP := 30         ## ...but not the route's own last 60 m
const BANK := 4              ## a bridge reaches this many samples (8 m) onto each bank
const MAX_BRIDGE := 180.0    ## longer stretches over water are a causeway, not a bridge
const RAMP := 15             ## samples (30 m) of approach to lift a deck clear of the water
const DECK_CLEAR := 1.3      ## deck top above the water
const CORNER := 4.0          ## m/s²: how hard a rider corners
const BRAKE := 2.5           ## m/s²: and brakes
const SEAM := 0.001          ## metres: see _to_end
const H_SMOOTH := 12         ## ground profile: moving average over ±12 samples (±24 m), twice

## Where the ground is fine enough to show it (a showcase's sheets) the trail keeps its real line and its steps.
var fine := false
var route: Route
var geo: Geo
var start := 20.0
var datum := 0.0             ## added to the route's heights to sit on the elevation data
var is_loop := false
var _px := PackedFloat32Array()
var _pz := PackedFloat32Array()
var _grid: Dictionary = {}   ## Vector2i cell -> PackedInt32Array of sample indices
var _coarse: PackedInt32Array = []   ## every 25th sample, for far lookups
## Height of each path sample, from the elevation data along the path (smoothed).
## It depends only on where the sample is, so where the route runs over the same
## road twice (Freewheel's start and finish) both passes share one height.
var _h := PackedFloat32Array()
## Where the trail crosses water: [{from, to (route metres), level, repeat}].
var bridges: Array[Dictionary] = []
var _repeat := PackedFloat32Array()  ## per sample: how fully it lies on an earlier pass (0..1)
var _spans := PackedFloat64Array()   ## the bridges' from, to, from, to… (asked for every height near the trail)
## The longest gap between two path samples next to each other. A step, until a
## later pass is pulled onto an earlier one: that can stretch the gap at its edge.
var _seg := STEP_R


func _init(r: Route, g: Geo, dem: RouteDem = null, grid: CoverGrid = null) -> void:
	super()
	route = r
	geo = g
	fine = dem != null and not dem.sheets.is_empty()
	var smooth := 1 if fine else SMOOTH
	var n := int(ceil(r.length / STEP_R)) + 1
	_px.resize(n)
	_pz.resize(n)
	for i in n:
		var p := g.to_local(r.latlon_at(minf(i * STEP_R, r.length)))
		_px[i] = p.x
		_pz[i] = p.y
	for pass_i in 2:
		var sx := _px.duplicate()
		var sz := _pz.duplicate()
		for i in n:
			# Away from the ends the window needs no clamping: the same sums in the
			# same order written out (a 100 km route has 50 000 samples, twice over).
			if smooth == 4 and i >= 4 and i < n - 4:
				_px[i] = (0.0 + sx[i - 4] + sx[i - 3] + sx[i - 2] + sx[i - 1] + sx[i] + sx[i + 1] + sx[i + 2] + sx[i + 3] + sx[i + 4]) / 9
				_pz[i] = (0.0 + sz[i - 4] + sz[i - 3] + sz[i - 2] + sz[i - 1] + sz[i] + sz[i + 1] + sz[i + 2] + sz[i + 3] + sz[i + 4]) / 9
				continue
			var ax := 0.0
			var az := 0.0
			var c := 0
			for o in range(-smooth, smooth + 1):
				var k := clampi(i + o, 0, n - 1)
				ax += sx[k]
				az += sz[k]
				c += 1
			_px[i] = ax / c
			_pz[i] = az / c
	is_loop = Vector2(_px[0], _pz[0]).distance_to(Vector2(_px[n - 1], _pz[n - 1])) < 60.0 and not _is_out_and_back(n)
	_build_grid()
	var snaps := _snap_repeats()
	_repeat = snaps[1]
	for i in n - 1:
		_seg = maxf(_seg, Vector2(_px[i], _pz[i]).distance_to(Vector2(_px[i + 1], _pz[i + 1])) + 0.001)
	_build_grid()
	if dem != null and dem.has_data():
		_h.resize(n)
		for i in n:
			_h[i] = dem.height(_px[i], _pz[i])
		if grid != null and grid.has_water():
			_cross_water(grid)
		for c: Dictionary in dem.crossings:
			_cross_creek(c)
		for pass_i in 2:
			_h = _box(_h, 4 if fine else H_SMOOTH)
		# A repeated pass takes the first pass's heights too.
		for i in n:
			var at: float = snaps[0][i]
			if at >= 0.0:
				var j := int(at)
				var hj := lerpf(_h[j], _h[mini(j + 1, n - 1)], at - j)
				_h[i] = lerpf(_h[i], hj, snaps[1][i])
		if fine:                       # a turning loop leaves and joins the road without a kink
			for pass_i in 12:
				for i in range(1, n - 1):
					if _repeat[i] < 0.999 and (_repeat[mini(i + 6, n - 1)] > 0.0 or _repeat[maxi(i - 6, 0)] > 0.0):
						_h[i] = (_h[i - 1] + _h[i] * 2.0 + _h[i + 1]) * 0.25


## Out and back along the same road: every point on the way out is passed again
## on the way home. Its ends meet as a loop's do, but past the end the rider
## turns round, where a loop carries on round.
func _is_out_and_back(n: int) -> bool:
	if n < 40:
		return false
	for k in range(1, 9):
		var i := int(n * k / 18.0)       # eight spots over the first half
		if Vector2(_px[i], _pz[i]).distance_to(Vector2(_px[n - 1 - i], _pz[n - 1 - i])) > 40.0:
			return false
	return true



## Whether a ride past the end of route r carries on round (a loop) or turns
## back, for anything that must say so without building the trail: the same
## test on the route's own line (ends within 60 m, and not out and back).
static func loops(r: Route, g: Geo) -> bool:
	var L := r.length
	if g.to_local(r.latlon_at(0.0)).distance_to(g.to_local(r.latlon_at(L))) >= 60.0:
		return false
	if L < 40 * STEP_R:
		return true
	for k in range(1, 9):
		var s := L * k / 18.0
		if g.to_local(r.latlon_at(s)).distance_to(g.to_local(r.latlon_at(L - s))) > 40.0:
			return true
	return false


func _build_grid() -> void:
	_grid.clear()
	_coarse.clear()
	for i in _px.size():
		if i < _repeat.size() and _repeat[i] > 0.999 and _repeat[mini(i + 1, _repeat.size() - 1)] > 0.999:
			continue                   # the same road as an earlier pass, which is in the grid already
		var key := Vector2i(floori(_px[i] / CELL), floori(_pz[i] / CELL))
		var cell: PackedInt32Array = _grid.get(key, PackedInt32Array())
		cell.append(i)
		_grid[key] = cell          # packed arrays are values: store the grown copy back
		if i % 25 == 0:
			_coarse.append(i)


## Where the route runs over road it has already ridden (an out-and-back, a
## loop's shared start and finish), two GPS lines lie a metre or so apart; each
## would carve its own groove and the wheels would hop between them. Pull every
## later pass onto the first one (fully within SNAP_IN, easing off by SNAP_OUT).
## Returns [earlier sample position per sample (-1: none), pull weight].
func _snap_repeats() -> Array:
	var n := _px.size()
	var at := PackedFloat32Array()
	var wt := PackedFloat32Array()
	at.resize(n)
	wt.resize(n)
	at.fill(-1.0)
	for i in range(SNAP_GAP, n):
		var p := Vector2(_px[i], _pz[i])
		var snap_in := 0.6 if fine else SNAP_IN       # (switchback legs lie a few metres apart)
		var snap_out := 1.2 if fine else SNAP_OUT
		var best := snap_out * snap_out
		var bq := Vector2.ZERO
		var bj := -1.0
		# Only the cells a road that near can be listed in: a segment within
		# snap_out of here starts within 4 snap_out + 2 steps of it (its own
		# length, and both its ends may have been pulled since the grid was made).
		var look := 4.0 * snap_out + 2.0 * STEP_R
		var cx := floori(p.x / CELL)
		var cz := floori(p.y / CELL)
		for gx in range(maxi(floori((p.x - look) / CELL), cx - 1), mini(floori((p.x + look) / CELL), cx + 1) + 1):
			for gz in range(maxi(floori((p.y - look) / CELL), cz - 1), mini(floori((p.y + look) / CELL), cz + 1) + 1):
				var cell: Variant = _grid.get(Vector2i(gx, gz))
				if cell == null:
					continue
				for j in cell as PackedInt32Array:
					if j + 1 >= i - SNAP_GAP:
						continue
					var a := Vector2(_px[j], _pz[j])
					var ab := Vector2(_px[j + 1], _pz[j + 1]) - a
					var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 1e-6), 0.0, 1.0)
					var q := a + ab * t
					var d2 := p.distance_squared_to(q)
					if d2 < best:
						best = d2
						bq = q
						bj = j + t
		if bj < 0.0:
			continue
		var w := 1.0 - smoothstep(snap_in, snap_out, sqrt(best))
		_px[i] = lerpf(p.x, bq.x, w)
		_pz[i] = lerpf(p.y, bq.y, w)
		at[i] = bj
		wt[i] = w
	return [at, wt]


## Where the path runs over water, carry it across: a straight deck from bank
## to bank, lifted clear of the water with ramps up to it (the elevation data
## has no bridges: it dips to the water). Long stretches over water (a road
## along a shore the map draws a little wide) become a raised causeway.
func _cross_water(grid: CoverGrid) -> void:
	var n := _px.size()
	var runs: Array[Vector2i] = []
	var i := 0
	while i < n:
		if grid.water_at(_px[i], _pz[i]) <= 0.5:
			i += 1
			continue
		var a := i
		while i < n and grid.water_at(_px[i], _pz[i]) > 0.5:
			i += 1
		var run := Vector2i(maxi(a - BANK, 0), mini(i - 1 + BANK, n - 1))
		if not runs.is_empty() and run.x <= runs[-1].y:
			runs[-1].y = run.y            # two channels close together: one bridge
		else:
			runs.append(run)
	for run in runs:
		var level := -INF
		for j in range(run.x, run.y + 1):
			var lv := grid.level_at(_px[j], _pz[j])
			if not is_nan(lv):
				level = maxf(level, lv)
		if level == -INF:
			continue
		var bridge := (run.y - run.x) * STEP_R <= MAX_BRIDGE
		var ha := _h[run.x]
		var hb := _h[run.y]
		var lift := maxf(level + (DECK_CLEAR if bridge else 0.5) - minf(ha, hb), 0.0)
		for j in range(maxi(run.x - RAMP, 0), mini(run.y + RAMP, n - 1) + 1):
			if j >= run.x and j <= run.y:
				var deck := lerpf(ha, hb, float(j - run.x) / maxf(run.y - run.x, 1)) + lift
				_h[j] = deck if bridge else maxf(_h[j], deck)
			else:
				var out := float(run.x - j) if j < run.x else float(j - run.y)
				var end := ha if j < run.x else hb
				_h[j] = maxf(_h[j], end + lift * smoothstep(0.0, 1.0, 1.0 - out / RAMP))
		if bridge:
			# (the last sample sits at the route's end, less than a whole step on: see sample_z)
			_add_bridge({"from": run.x * STEP_R, "to": minf(run.y * STEP_R, route.length), "level": level,
				"repeat": is_repeat((run.x + run.y) >> 1)})


## A footbridge wherever the path passes a creek's crossing (there, and back again).
func _cross_creek(c: Dictionary) -> void:
	var n := _px.size()
	var at: Vector2 = c.at
	var reach := int(ceil(float(c.half) / STEP_R))
	var i := 0
	while i < n:
		if Vector2(_px[i], _pz[i]).distance_to(at) > 4.0:
			i += 1
			continue
		var mid := i
		while i < n and Vector2(_px[i], _pz[i]).distance_to(at) < 6.0:
			if Vector2(_px[i], _pz[i]).distance_to(at) < Vector2(_px[mid], _pz[mid]).distance_to(at):
				mid = i
			i += 1
		var a := maxi(mid - reach, 0)
		var b := mini(mid + reach, n - 1)
		var ha := _h[a]
		var hb := _h[b]
		var lift := maxf(float(c.level) + 0.75 - lerpf(ha, hb, 0.5), 0.0)
		for j in range(maxi(a - 5, 0), mini(b + 5, n - 1) + 1):
			var out := maxi(maxi(a - j, j - b), 0)
			_h[j] = maxf(_h[j], lerpf(ha, hb, clampf(float(j - a) / (b - a), 0.0, 1.0)) + lift) if out == 0 else _h[j] + lift * (1.0 - out / 6.0)
		_add_bridge({"from": a * STEP_R, "to": minf(b * STEP_R, route.length), "level": c.level, "repeat": is_repeat(mid), "rails": c.rails, "short": true})


func _add_bridge(b: Dictionary) -> void:
	bridges.append(b)
	_spans.append(float(b.from))
	_spans.append(float(b.to))


## How far inside a bridge span trail z is (metres from its nearer end; 0 off any bridge).
func bridge_depth(z: float) -> float:
	if bridges.is_empty():
		return 0.0
	var s := _route_s(z).x
	if _spans.size() == bridges.size() * 2:
		for k in range(0, _spans.size(), 2):
			if s >= _spans[k] and s <= _spans[k + 1]:
				return minf(s - _spans[k], _spans[k + 1] - s)
		return 0.0
	for b in bridges:
		if s >= float(b.from) and s <= float(b.to):
			return minf(s - float(b.from), float(b.to) - s)
	return 0.0


## 0 at a bridge's end, 1 from 3 m off it: the trail's groove fills to meet the planks.
func off_deck(z: float) -> float:
	var near := 3.0
	if not bridges.is_empty():
		var s := _route_s(z).x
		if _spans.size() == bridges.size() * 2:
			for k in range(0, _spans.size(), 2):
				near = minf(near, maxf(maxf(_spans[k] - s, s - _spans[k + 1]), 0.0))
		else:
			for b in bridges:
				near = minf(near, maxf(maxf(float(b.from) - s, s - float(b.to)), 0.0))
	return near / 3.0


## Moving average over ±k samples (shorter at the ends), by running sums.
static func _box(v: PackedFloat32Array, k: int) -> PackedFloat32Array:
	var n := v.size()
	var sums := PackedFloat64Array()
	sums.resize(n + 1)
	sums[0] = 0.0
	for i in n:
		sums[i + 1] = sums[i] + v[i]
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var lo := maxi(i - k, 0)
		var hi := mini(i + k, n - 1)
		out[i] = (sums[hi + 1] - sums[lo]) / float(hi - lo + 1)
	return out


## Trail distance z -> (route metres, direction): loops wrap, others turn back.
func _route_s(z: float) -> Vector2:
	var s := z - start
	var L := route.length
	if s <= L or L <= 0.0:
		return Vector2(s, 1.0)
	if is_loop:
		return Vector2(fposmod(s, L), 1.0)
	var m := fposmod(s, 2.0 * L)
	return Vector2(m, 1.0) if m <= L else Vector2(2.0 * L - m, -1.0)


func _xz(s: float) -> Vector2:
	if s < 0.0:
		# Before the route's start: straight on back along its first heading.
		var d0 := Vector2(_px[1] - _px[0], _pz[1] - _pz[0]).normalized()
		return Vector2(_px[0], _pz[0]) + d0 * s
	var f := minf(s, route.length) / STEP_R
	var i := mini(int(f), _px.size() - 2)
	var t := _along(f, i, _px.size())
	return Vector2(lerpf(_px[i], _px[i + 1], t), lerpf(_pz[i], _pz[i + 1], t))


## How far along the gap from sample i to the next (0..1) step count f lies.
## The last sample sits at the route's end, not a whole step on from the one
## before, so the last gap is as short as what was left over.
func _along(f: float, i: int, n: int) -> float:
	if i < n - 2:
		return clampf(f - i, 0.0, 1.0)
	return clampf((f - i) * STEP_R / maxf(route.length - i * STEP_R, 0.001), 0.0, 1.0)


func h_at(z: float) -> float:
	var s := maxf(_route_s(z).x, 0.0)
	if _h.is_empty():
		return route.ele_at(s) + datum
	var f := minf(s, route.length) / STEP_R
	var i := mini(int(f), _h.size() - 2)
	return lerpf(_h[i], _h[i + 1], _along(f, i, _h.size()))


func x_at(z: float) -> float:
	return _xz(_route_s(z).x).x


func dx_at(z: float) -> float:
	return (x_at(z + 0.5) - x_at(z - 0.5))


func position_at(z: float) -> Vector3:
	var rs := _route_s(z)
	var p := _xz(rs.x)
	return Vector3(p.x, h_at(z), p.y)


func heading_at(z: float) -> Vector3:
	var a := position_at(_from_seam(z - 1.0, z))
	var b := position_at(_to_end(z + 1.0, z))
	return (b - a).normalized()


## z, but for a rider at `from` still on the route never past its end: there a
## loop jumps to its start (up to 60 m off) and an out-and-back turns round, and
## looking across that reads as the sharpest bend on the trail.
## The same holds at the end of every later lap, for a rider who carries on.
func _to_end(z: float, from: float) -> float:
	var L := route.length
	if L <= 0.0:
		return z
	var lap := ceilf((from - start) / L)
	if lap <= 1.0:
		return minf(z, start + L)
	if _on_later_line(from):
		lap += 1.0
	# (a later lap's end, to the digit, already reads as the route's start: stop a millimetre short)
	return maxf(minf(z, start + L * lap - SEAM), from)


## A rider to the digit on the line of a loop's second or later lap, where the
## trail already reads as the route's start (_route_s): the lap ahead is theirs,
## the one behind is across the seam.
func _on_later_line(from: float) -> bool:
	var laps := (from - start) / route.length
	return is_loop and laps > 1.0 and laps == ceilf(laps) and _route_s(from).x < route.length * 0.5


## z, but never back past the seam a rider at `from` has just crossed (the
## start of the lap `from` is in): looking back is looking across it too.
func _from_seam(z: float, from: float) -> float:
	var L := route.length
	if L <= 0.0 or from <= start + L:
		return z
	if _on_later_line(from):
		return from
	return minf(maxf(z, start + L * (ceilf((from - start) / L) - 1.0) + SEAM), from)


## Grade (%) the way the rider is going: from the same heights the ground shows,
## so the trainer climbs what the screen climbs (and flips on the way back).
func grade_at(z: float) -> float:
	if _h.is_empty():
		var rs := _route_s(z)
		return route.grade_at(maxf(rs.x, 0.0)) * rs.y
	var a := z - 10.0
	var b := z + 10.0
	var span := 20.0
	if is_loop:
		# A loop's two ends can sit metres apart in height (they only have to meet
		# within 60 m on the ground). Measured across the seam that step reads as a
		# wall, up to the 20 % cap, for the last and first 10 m of every lap: so
		# near the seam only the side the rider is on is measured.
		a = _from_seam(a, z)
		b = _to_end(b, z)
		if _route_s(b).x < _route_s(a).x:      # (to the digit on a later lap's seam, z already reads as the start)
			a = z
			b = z + 10.0
		if a != z - 10.0 or b != z + 10.0:
			span = b - a
			if span < 0.5:
				return 0.0
	return clampf((h_at(b) - h_at(a)) / span * 100.0, -Route.MAX_GRADE, Route.MAX_GRADE)


## The two distances are the same spot, where a loop closes.
func is_loop_end(a: float, b: float) -> bool:
	return is_loop and absf(absf(a - b) - route.length) < 7.0


## The fastest a rider would take the trail here (m/s), braking in time for the
## corners and steep steps just ahead.
func brake_speed(z: float) -> float:
	var most := 14.0
	for i in 12:
		var ahead := i * 2.5
		var at := _to_end(z + ahead, z)
		var v := minf(sqrt(CORNER / maxf(absf(curvature_at(at)), 0.001)), 14.0)
		var drop := (h_at(at) - h_at(_to_end(at + 3.0, z))) / 3.0
		if drop > 0.2:
			v = minf(v, lerpf(9.0, 4.0, smoothstep(0.2, 0.7, drop)))
		most = minf(most, sqrt(v * v + 2.0 * BRAKE * ahead))
	return maxf(most, 1.8)


## Signed curvature (1/m) in the ground plane, as Trail's: a bend to the right is positive.
func curvature_at(z: float) -> float:
	# (where the path is, without its heights: brake_speed asks a dozen times a frame)
	var a := _xz(_route_s(_from_seam(z - 3.0, z)).x)
	var b := _xz(_route_s(z).x)
	var c := _xz(_route_s(_to_end(z + 3.0, z)).x)
	var t1 := Vector2(b.x - a.x, b.y - a.y).normalized()
	var t2 := Vector2(c.x - b.x, c.y - b.y).normalized()
	return (t1.y * t2.x - t1.x * t2.y) / 3.0


func river_base(z: float) -> float:
	return h_at(z)


## Nearest point of the path to (x, z) within `reach` metres:
## Vector3(trail z, signed lateral offset, 1) or Vector3(0, 0, 0) when none.
## Measured to the path's segments, not its sample points, so a second pass of
## the same road a few centimetres off never beats the line you are on.
func nearest(x: float, z: float, reach: float) -> Vector3:
	var p := Vector2(x, z)
	var best := reach
	var out := Vector3.ZERO
	var r := int(ceil((reach + _seg) / CELL))
	var cx := floori(x / CELL)
	var cz := floori(z / CELL)
	var last := _px.size() - 1
	# Only the cells that can hold a sample within reach + the longest gap (a centimetre
	# over, for rounding): every sample of the others fails the test below, so
	# the answer is the same; for a short reach that is 1 to 4 cells, not 9.
	var w := reach + _seg + 0.01
	for gx in range(maxi(floori((x - w) / CELL), cx - r), mini(floori((x + w) / CELL), cx + r) + 1):
		for gz in range(maxi(floori((z - w) / CELL), cz - r), mini(floori((z + w) / CELL), cz + r) + 1):
			var cell: Variant = _grid.get(Vector2i(gx, gz))
			if cell == null:
				continue
			for j in cell as PackedInt32Array:
				if j >= last:
					continue
				var dx := _px[j] - x
				var dz := _pz[j] - z
				if dx * dx + dz * dz > (best + _seg) * (best + _seg):
					continue                   # its segment cannot be nearer: none is longer than _seg
				var hit := _on_segment(j, p)
				if absf(hit.y) < best:
					best = absf(hit.y)
					out = hit
	return out


## nearest(), for a long reach (a plant asking whose land it stands on, 400 m
## out): looks in the cell (x, z) is in, then ring by ring around it, and stops
## as soon as no cell farther out could hold anything nearer. The same answer as
## nearest() gives; near the trail that is a handful of cells, not hundreds.
func nearest_wide(x: float, z: float, reach: float) -> Vector3:
	var p := Vector2(x, z)
	var best := reach
	var out := Vector3.ZERO
	var at := Vector2i.ZERO                # the cell `out` came from
	var cx := floori(x / CELL)
	var cz := floori(z / CELL)
	var last := _px.size() - 1
	var r := int(ceil((reach + _seg) / CELL))
	var w := reach + _seg + 0.01
	var x0 := maxi(floori((x - w) / CELL), cx - r)
	var x1 := mini(floori((x + w) / CELL), cx + r)
	var z0 := maxi(floori((z - w) / CELL), cz - r)
	var z1 := mini(floori((z + w) / CELL), cz + r)
	for ring in maxi(maxi(cx - x0, x1 - cx), maxi(cz - z0, z1 - cz)) + 1:
		# Every sample from this ring on is more than (ring - 1) cells away.
		if (ring - 1) * CELL >= best + _seg:
			break
		for gx in range(maxi(cx - ring, x0), mini(cx + ring, x1) + 1):
			var edge := absi(gx - cx) == ring
			var gz := maxi(cz - ring, z0) if edge else cz - ring
			while gz <= mini(cz + ring, z1):
				var cell: Variant = _grid.get(Vector2i(gx, gz)) if gz >= z0 else null
				if cell != null:
					for j in cell as PackedInt32Array:
						if j >= last:
							continue
						var dx := _px[j] - x
						var dz := _pz[j] - z
						if dx * dx + dz * dz > (best + _seg) * (best + _seg):
							continue
						var hit := _on_segment(j, p)
						var a := absf(hit.y)
						# (two just as near: the one nearest() meets first, column by column)
						if a < best or (a == best and out.z > 0.0 and (gx < at.x or (gx == at.x and gz < at.y))):
							best = a
							out = hit
							at = Vector2i(gx, gz)
				gz += 1 if edge or ring == 0 else 2 * ring
	return out


## Every separate stretch of trail within reach of (x, z), each its nearest point
## (as nearest()): on stacked switchbacks, the leg above and the leg below too.
func all_near(x: float, z: float, reach: float) -> PackedVector3Array:
	var p := Vector2(x, z)
	var out := PackedVector3Array()
	var last := _px.size() - 1
	var far2 := (reach + _seg) * (reach + _seg)
	for gx in range(floori((x - reach - _seg) / CELL), floori((x + reach + _seg) / CELL) + 1):
		for gz in range(floori((z - reach - _seg) / CELL), floori((z + reach + _seg) / CELL) + 1):
			var cell: Variant = _grid.get(Vector2i(gx, gz))
			if cell == null:
				continue
			for j in cell as PackedInt32Array:
				if j >= last:
					continue
				var dx := _px[j] - x
				var dz := _pz[j] - z
				if dx * dx + dz * dz > far2:
					continue
				var hit := _on_segment(j, p)
				var a := absf(hit.y)
				if a >= reach:
					continue
				var fresh := true
				for k in out.size():
					if absf(out[k].x - hit.x) < 7.0:
						fresh = false
						if a < absf(out[k].y):
							out[k] = hit
						break
				if fresh:
					out.append(hit)
	return out


## The nearest point however far (coarse search, then refined): Vector3(trail z, lateral, 1).
func nearest_far(x: float, z: float) -> Vector3:
	var best := INF
	var bi := 0
	for i in _coarse:
		var dx := _px[i] - x
		var dz := _pz[i] - z
		var d2 := dx * dx + dz * dz
		if d2 < best:
			best = d2
			bi = i
	var lo := maxi(bi - 25, 0)
	var hi := mini(bi + 25, _px.size() - 1)
	for i in range(lo, hi + 1):
		var dx := _px[i] - x
		var dz := _pz[i] - z
		var d2 := dx * dx + dz * dz
		if d2 < best:
			best = d2
			bi = i
	return _refine(bi, x, z)


## Project onto the segments either side of sample i.
func _refine(i: int, x: float, z: float) -> Vector3:
	var p := Vector2(x, z)
	var best := INF
	var out := Vector3.ZERO
	for j in [i - 1, i]:
		if j < 0 or j + 1 >= _px.size():
			continue
		var hit := _on_segment(j, p)
		if absf(hit.y) < best:
			best = absf(hit.y)
			out = hit
	return out


## p projected onto segment j..j+1: Vector3(trail z, signed lateral, 1).
func _on_segment(j: int, p: Vector2) -> Vector3:
	var a := Vector2(_px[j], _pz[j])
	var ab := Vector2(_px[j + 1], _pz[j + 1]) - a
	var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 1e-6), 0.0, 1.0)
	var d := p.distance_to(a + ab * t)
	var side := signf(ab.x * (p.y - a.y) - ab.y * (p.x - a.x))
	if j >= _px.size() - 2:
		# (the last gap ends at the route's end, short of a whole step: see _along)
		return Vector3(lerpf(j * STEP_R, maxf(route.length, j * STEP_R), t) + start, d * (side if side != 0.0 else 1.0), 1.0)
	return Vector3((j + t) * STEP_R + start, d * (side if side != 0.0 else 1.0), 1.0)


## Sample i lies on road an earlier pass already covers (draw that road once).
func is_repeat(i: int) -> bool:
	return i < _repeat.size() and _repeat[i] > 0.99


func sample_count() -> int:
	return _px.size()


func sample_xz(i: int) -> Vector2:
	return Vector2(_px[i], _pz[i])


## Trail z of path sample i (the last one sits at the route's end).
func sample_z(i: int) -> float:
	return minf(i * STEP_R, route.length) + start
