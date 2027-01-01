class_name MapTerrain
extends TerrainStreamer
## The real ground around a route (R42): square tiles of elevation data around
## the rider (finer near, coarser far), the trail cut or filled into it along
## the route's real shape, a fine ribbon for the trail itself, and a far ring
## out to the horizon. Plants come from the same biomes as the strip world,
## placed in world space. Uses TerrainStreamer's materials and plant meshes.
## With a cover grid (stage 2) woods, fields and scrub stand where the map has
## them, lakes and rivers are water with their beds carved out, and the trail
## crosses on timber bridges.

const TILE := 64.0
const REACH := 704.0          ## tiles kept within this distance of the rider
const FLORA_REACH := 448.0    ## tiles with plants (trees, as flat pictures, dither away over the last 60 m)
var bed_in := 4.0              ## within this of the path the ground is the trail's bed
var blend_out := 16.0       ## ...blending back to the real ground by here
const DETAIL_RANGE := 60.0    ## real trees within this, flat pictures beyond (a full circle of them, not a strip)
var _creek_spots: Dictionary = {}   ## tile -> its creek points (x, water level, z, half width), for the stones along them
var deck_in := 3.0          ## the trail's bed and ribbon run this far under each end of a bridge deck
const FAR_EVERY := 150.0      ## the far ring is rebuilt round the rider every this many metres...
const FAR_IN := 500.0         ## ...from here out, so it always meets the tiles (REACH) with room to spare
const FAR_OUT := 7000.0

var rt: RouteTrail
var dem: RouteDem
var sheets: Array[GroundSheet] = []   ## a showcase route: its own fine ground, drawn to the horizon as one still mesh
var _still: ShaderMaterial
var alpine := false               ## a snow-capped showcase: green, wood and snow come from its picture
var _barren: RealFlora            ## and what lies on its stony ground
var grid: CoverGrid               ## null: plants by the route's biomes alone
var _bridges: Dictionary = {}     ## index in rt.bridges -> MeshInstance3D (null while a worker builds it)
var _bridge_wait: Array[int] = [] ## bridges waiting for a free worker
var _tiles: Dictionary = {}       ## Vector2i -> {node, lod, flora; plants, shade while a finer build may follow}
var _queue: Array = []            ## nearest at the end
var _lacking: Array[Vector2i] = []   ## tiles wanted at the last scan that were not up yet (a showcase's still mesh shows through there)
var _awaited := {}                ## tiles on their way too coarse or bare: when one lands, look again
var _round := 0                   ## raised by rebuild(): a tile begun before it is not put up
var _scan_at := Vector2(INF, INF)
var _applied_frame := -1          ## the frame a finished job was last put up in
var _jobs: Array[Thread] = []
var _building := {}           ## tiles on their way: key -> Vector2(lod, plants)
const JOBS := 3               ## tiles built side by side
var _ribbon: MeshInstance3D
var _ring: MeshInstance3D
var _ring_water: MeshInstance3D
var _ring_at := Vector2(INF, INF)
var _far_due := false             ## a far ring rebuild waits for the worker
var _rider := Vector2.ZERO
var _rider_s := 0.0               ## the rider's distance along the trail
var _first := true
var _ribbon_laid := false
var _still_job := -1               ## the workers' group task on the still mesh
var _still_cells: Array = []       ## its squares, done but not put up yet


func _init(t: RouteTrail, d: RouteDem, g: CoverGrid = null) -> void:
	super(t)
	rt = t
	dem = d
	grid = g if g != null and not g.is_empty() else null
	if dem != null and not dem.sheets.is_empty():
		sheets = dem.sheets
		bed_in = 1.1               # a path cut into rock, not a bench across a hill
		blend_out = 4.0


func use_real_ground(kind: String, plants: RealFlora) -> void:
	super(kind, plants)
	if not sheets.is_empty():
		alpine = plants.biome_id == "alpine"
		if alpine:
			deck_in = 1.0              # (short footbridges: open right up to their ends)
			bed_in = 1.7               # (open slopes here, no cliffs under the wheels)
			blend_out = 7.0
			_barren = RealFlora.for_biome("alpine_rock")
			floras["alpine_rock"] = _barren
			for s in dem.streams:
				for q in s:
					var key := Vector2i(floori(q.x / TILE), floori(q.z / TILE))
					var spots: PackedVector4Array = _creek_spots.get(key, PackedVector4Array())
					spots.append(q)
					_creek_spots[key] = spots
			plants.tree_size = func(x: float, z: float) -> float:
				return lerpf(1.0, 0.34, smoothstep(1650.0, 2130.0, dem.height(x, z)))
		_canyon_material(_material as ShaderMaterial)
	# Trees are gone before the tile that would bring them in can appear (a tile's corner is 45 m nearer than its middle).
	RealFlora.set_ranges(DETAIL_RANGE * float(RealQuality.get_value("range_mult")), FLORA_REACH - 48.0)
	if _water_material == null and ((grid != null and grid.has_water()) or not rt.bridges.is_empty()):
		_make_water_materials("river")


func height(x: float, z: float, _t: Trail = null) -> float:
	return _height_near(x, z, rt.nearest(x, z, blend_out))


## The ground at (x, z), given the trail's nearest point n (RouteTrail.nearest).
func _height_near(x: float, z: float, n: Vector3) -> float:
	var h := dem.height(x, z)
	if grid != null:
		h = _wet(h, x, z)
	if n.z == 0.0 or absf(n.y) >= blend_out:
		return h
	if not sheets.is_empty():
		return _between_legs(h, x, z)
	# On a bridge the ground below is the river's; the deck carries the trail.
	var keep := 1.0 - smoothstep(deck_in, deck_in * 2.0, rt.bridge_depth(n.x))
	if keep <= 0.0:
		return h
	var a := absf(n.y)
	var groove := 0.0
	if a < TRAIL_HALF_WIDTH:
		groove = -GROOVE_DEPTH * (1.0 - pow(a / TRAIL_HALF_WIDTH, 2.0))
	elif a < TRAIL_HALF_WIDTH + BANK_WIDTH:
		groove = 0.09 * sin(PI * (a - TRAIL_HALF_WIDTH) / BANK_WIDTH)
	var bed := rt.h_at(n.x) + groove
	return lerpf(h, lerpf(bed, h, smoothstep(bed_in, blend_out, a)), keep)


## Ground cut for every leg of trail near (x, z) at once, each by its closeness:
## between two switchbacks it slopes from one to the other, without a step
## where the nearer one changes.
func _between_legs(h: float, x: float, z: float) -> float:
	var sum := 0.0
	var beds := 0.0
	var most := 0.0
	for n in rt.all_near(x, z, blend_out):
		var a := absf(n.y)
		var w := 1.0 - smoothstep(bed_in, blend_out, a)
		if not rt.bridges.is_empty():
			w *= 1.0 - smoothstep(deck_in, deck_in * 2.0, rt.bridge_depth(n.x))    # (under a deck: the water's own ground)
		if w <= 0.0:
			continue
		most = maxf(most, w)
		w = w / pow(a * a + 0.05, 2.0) + 1e-6          # (a leg owns its own tread, however close the next)
		sum += w
		beds += w * (rt.h_at(n.x) + _groove(a) * rt.off_deck(n.x))
	return lerpf(h, beds / sum, most) if sum > 0.0 else h


## For Wildlife (see TerrainStreamer.cover_at): from the cover grid where the
## map has the land, else from the route's biome as the plants are scattered.
func cover_at(x: float, z: float) -> Dictionary:
	var n := rt.nearest_wide(x, z, 120.0)
	var sg: Dictionary = biome_map.owner(x, n.x if n.z > 0.0 else _rider_s)
	var id: String = sg.id
	var b: Dictionary = RealFlora.BIOMES.get(id, {})
	var wood := _map_wood(x, z, sg)
	var near := 0.0
	var wet_near := 0.0
	for a in 6:
		var o := Vector2.from_angle(a * TAU / 6.0 + 0.4) * 30.0
		near = maxf(near, _map_wood(x + o.x, z + o.y, sg))
		if grid != null:
			wet_near = maxf(wet_near, grid.water_at(x + o.x, z + o.y))
	var here_wet := grid.water_at(x, z) if grid != null else 0.0
	wet_near = maxf(wet_near, here_wet)
	var k := grid.kind_at(x, z) if grid != null else CoverGrid.NONE
	var snow := 1.0 if (str(b.get("ground", "")) == "snow" or k == CoverGrid.SNOW) else 0.0
	return {"wood": wood, "edge": near * (1.0 - wood), "open": (1.0 - wood) * (0.4 if k == CoverGrid.BARREN else 1.0),
		"water": clampf(wet_near * 1.5, 0.0, 1.0), "wet": here_wet > 0.2, "snow": snow, "biome": id}


func water_spot(x: float, z: float, reach: float) -> Vector4:
	if grid == null:
		return Vector4.ZERO
	var best := INF
	var out := Vector4.ZERO
	for c in grid.water_cells(Rect2(x - reach, z - reach, reach * 2.0, reach * 2.0)):
		var p := Vector2((c.x + 0.5) * CoverGrid.CELL, (c.y + 0.5) * CoverGrid.CELL)
		# Well out on the water, not at its edge.
		if grid.water_at(p.x, p.y) < 0.99:
			continue
		var d := p.distance_to(Vector2(x, z))
		if d < best:
			best = d
			out = Vector4(p.x, grid.level_at(p.x, p.y), p.y, 1.0)
	return out


func _map_wood(x: float, z: float, sg: Dictionary) -> float:
	var k := grid.kind_at(x, z) if grid != null else CoverGrid.NONE
	if CoverGrid.is_forest(k):
		return 1.0
	if k != CoverGrid.NONE:
		return 0.12 if k == CoverGrid.SCRUB else 0.0
	var fl: RealFlora = floras.get(sg.id, flora)
	var clump := smoothstep(0.25, 0.65, fl._clump.get_noise_2d(x, z) * 0.5 + 0.5)
	return clampf(float(fl.biome.get("trees", 0.0)) * float(sg.get("trees", 1.0)) * clump / 0.5, 0.0, 1.0)


## For RealGrass (see TerrainStreamer.grass_at): real ground, the trail's
## groove left out; no grass in water, thin grass on bare rock and snow.
func grass_at(x: float, z: float) -> Vector4:
	var n := rt.nearest(x, z, 30.0)
	var ad := absf(n.y) if n.z > 0.0 else 30.0
	var h := _height_near(x, z, n)
	if ad < blend_out and rt.bridge_depth(n.x) <= 0.0:
		h -= _groove(ad) * (1.0 - smoothstep(bed_in, blend_out, ad))
	var sg: Dictionary = biome_map.segments[0]
	if biome_map.segments.size() > 1:
		# Away from the trail: the biome where the rider is (a wide search for every spot would cost too much).
		sg = biome_map.owner(x, n.x if n.z > 0.0 else _rider_s)
	var id: String = sg.id
	var thick := float(RealFlora.BIOMES[id].grass_density)
	if alpine:
		var g := dem.growth(x, z)
		thick *= smoothstep(0.08, 0.2, g.r) * (1.0 - g.b) * (1.0 - smoothstep(0.5, 0.9, dem.steepness(x, z)))
	elif dem.plants != null:
		thick *= smoothstep(0.05, 0.3, dem.green(x, z)) * (1.0 - smoothstep(0.35, 0.7, dem.steepness(x, z)))
	if grid != null:
		thick *= 1.0 - smoothstep(0.05, 0.2, grid.water_at(x, z))
		var k := grid.kind_at(x, z)
		if k == CoverGrid.BARREN or k == CoverGrid.SNOW:
			thick *= 0.1
	if n.z > 0.0 and rt.bridge_depth(n.x) > 0.0 and ad < 3.0:
		thick = 0.0
	return Vector4(h, n.y if n.z > 0.0 else 30.0, thick, float(maxi(_grass_ids.find(id), 0)))


## How far over the ground the trail itself is laid (_build_ribbon).
func trail_lift() -> float:
	return 0.03 if sheets.is_empty() else (0.04 if alpine else 0.07)


## What the wheels roll on: the deck on a bridge, else the ground.
func surface(x: float, z: float, t: Trail = null) -> float:
	if not rt.bridges.is_empty():
		var n := rt.nearest(x, z, BridgeGen.DECK_HALF)
		if n.z > 0.0 and rt.bridge_depth(n.x) > 0.0:
			return rt.h_at(n.x)
	return height(x, z, t)


## Ground under and beside water: a lake or river bed 1.2 m down, its shore
## held just above the water so the two never shimmer through each other.
func _wet(h: float, x: float, z: float) -> float:
	if not grid.has_water():
		return h                       # (a dry route: no level anywhere, so nothing below would change h)
	var w := grid.water_at(x, z)
	if w <= 0.0:
		return h
	var lv := grid.level_at(x, z)
	if is_nan(lv):
		return h
	var g := maxf(h, lv + 0.1 * smoothstep(0.0, 0.1, w) * (1.0 - smoothstep(0.2, 0.3, w)))
	return lerpf(g, minf(g, lv - 1.2), smoothstep(0.2, 0.5, w))


func rebuild() -> void:
	for k in _tiles.keys():
		(_tiles[k].node as Node).queue_free()
	_tiles.clear()
	_queue.clear()
	_building.clear()
	_round += 1                       # (tiles the workers are on were begun before this: _apply_job drops them)
	_scan_at = Vector2(INF, INF)


func _lod_for(d: float) -> float:
	if not sheets.is_empty() and d < 100.0:
		return 1.0
	# (4 m from where the plants begin: a tile is not built for its plants and
	# then again, 32 m on, for its ground)
	return 2.0 if d < 192.0 else (4.0 if d < FLORA_REACH else 8.0)


func lay_first(z: float) -> bool:
	_wait = false
	update_around(z)
	_wait = true
	if _still_job >= 0:
		if not WorkerThreadPool.is_group_task_completed(_still_job):
			return false
		_still_end()
	if not _still_cells.is_empty():
		for i in mini(40, _still_cells.size()):
			_put_still(_still_cells.pop_back())
		return false
	if not _ribbon_laid or (_still == null and _ring == null):
		return false
	for q in _queue:
		if q.d < 100.0:
			return false
	for key: Vector2i in _building:
		if ((Vector2(key) + Vector2(0.5, 0.5)) * TILE).distance_to(_rider) < 100.0:
			return false
	if _first:
		_first = false
		_ribbon_due = true            # the fine one, as after one made on the spot
	return true


func update_around(z: float) -> void:
	var p := rt.position_at(z)
	_rider = Vector2(p.x, p.z)
	_rider_s = z
	# Tile boundaries are tens of metres apart. Refresh priorities every
	# four metres, while still admitting completed jobs on every frame.
	# Showcases also update the cut in the horizon mesh as tiles arrive.
	if _rider.distance_squared_to(_scan_at) < 16.0:
		_pump_tiles()
		if _still != null:
			_cut_still()
		return
	_scan_at = _rider
	_queue.clear()
	_awaited.clear()
	var c := Vector2i(floori(p.x / TILE), floori(p.z / TILE))
	var r := int(ceil(REACH / TILE))
	var want := {}
	for ix in range(c.x - r, c.x + r + 1):
		for iz in range(c.y - r, c.y + r + 1):
			var centre := Vector2((ix + 0.5) * TILE, (iz + 0.5) * TILE)
			var d := centre.distance_to(_rider)
			if d > REACH:
				continue
			var key := Vector2i(ix, iz)
			var lod := _lod_for(d)
			var fl := d < FLORA_REACH
			want[key] = true
			var have: Variant = _tiles.get(key)
			# Rebuild only when the detail must rise, or plants must appear;
			# coarser-than-needed far tiles are kept a while (no churn).
			if have == null or lod < float(have.lod) or (fl and not have.flora) or lod > float(have.lod) * 2.0:
				if _building.has(key):
					# Wait for this tile before scheduling a finer replacement.
					var on: Vector2 = _building[key]
					if on.x > lod or (fl and on.y == 0.0):
						_awaited[key] = true     # (not a scan every frame until then)
					continue
				_queue.append({"key": key, "lod": lod, "flora": fl, "d": d})
	for key in _tiles.keys():
		if not want.has(key):
			(_tiles[key].node as Node).queue_free()
			_tiles.erase(key)
	if _first and _wait:
		_first = false
		# The ground under the rider must exist on the first frame.
		var now := _queue.filter(func(q: Dictionary) -> bool: return q.d < 100.0)
		var built := []
		built.resize(now.size())
		var job := WorkerThreadPool.add_group_task(func(i: int) -> void:
			built[i] = _build_tile(now[i].key, now[i].lod, now[i].flora, {}, _round), now.size())
		WorkerThreadPool.wait_for_group_task_completion(job)
		for i in now.size():
			_finish_tile(built[i])
			_queue.erase(now[i])
	elif _wait and not _tiles.has(c):
		# After a jump (Skip) every tile here was for the old place. The workers
		# take a few frames to bring the new ones: until then the rider's own tile
		# stands in coarse and bare (289 heights), so there is ground to ride on.
		_finish_tile(_build_tile(c, 4.0, false, {}, _round))
	_queue.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.d > b.d)
	_update_ribbon(z)
	_update_bridges()
	_update_far()
	_pump_tiles()
	if _still != null:
		_lacking.clear()
		for key: Vector2i in want:
			if not _tiles.has(key):
				_lacking.append(key)
		_cut_still()


## The still mesh gives way as far out as the tiles stand without a gap. Asked
## every frame (the cut follows the rider), so it goes by the short list of
## wanted tiles still missing, not by all that are wanted.
func _cut_still() -> void:
	var r := REACH - TILE
	for key in _lacking:
		if not _tiles.has(key):
			var lo := Vector2(key) * TILE
			r = minf(r, _rider.distance_to(_rider.clamp(lo, lo + Vector2.ONE * TILE)))
	_still.set_shader_parameter("cut", Vector3(_rider.x, _rider.y, maxf(r - 4.0, 0.0)))


func _pump_tiles() -> void:
	# (one a frame: putting a tile up takes its time too. Both update_around and
	# _process come here, so the frame is remembered.)
	var frame := Engine.get_process_frames()
	if frame != _applied_frame:
		for job in _jobs:
			if not job.is_alive():
				_applied_frame = frame
				_jobs.erase(job)
				_apply_job(job.wait_to_finish())
				break
	if _jobs.size() >= JOBS:
		return
	if _far_due:
		_far_due = false
		_ring_at = _rider
		_start(_build_far.bind(_rider))
		return
	if _ribbon_due or (_ribbon != null and _rider.distance_to(_ribbon_at) >= RIBBON_STEP):
		_ribbon_due = false
		_ribbon_at = _rider
		_start(_build_ribbon.bind(_rider))
	while not _bridge_wait.is_empty() and _jobs.size() < JOBS:
		_start(_build_bridge.bind(_bridge_wait.pop_front()))
	while not _queue.is_empty() and _jobs.size() < JOBS:
		var q: Dictionary = _queue.pop_back()
		_building[q.key] = Vector2(q.lod, 1.0 if q.flora else 0.0)
		# The plants do not depend on how fine the ground is: a tile built again
		# (finer, as the rider nears) is handed the ones it already has.
		var kept := {}
		var have: Variant = _tiles.get(q.key)
		if q.flora and have != null and have.has("plants"):
			kept = {"plants": have.plants, "shade": have.shade}
		_start(_build_tile.bind(q.key, q.lod, q.flora, kept, _round))


func _start(work: Callable) -> void:
	var t := Thread.new()
	t.start(work)
	_jobs.append(t)


func _apply_job(res: Dictionary) -> void:
	match res.get("kind", "tile"):
		"tile":
			if res.round != _round:
				return                # (begun before rebuild(): what is there now has its own on the way)
			_building.erase(res.key)
			# One begun before a jump (Skip) lands after it: not put up for a place the
			# rider has left (it would stand there, plants and all, until the next scan,
			# and hold back the new place's own by a frame). A tile's width of slack:
			# the scan that asked for it measured from up to 4 m back.
			if ((Vector2(res.key) + Vector2(0.5, 0.5)) * TILE).distance_to(_rider) > REACH + TILE:
				return
			_finish_tile(res)
			if _awaited.has(res.key):
				_scan_at = Vector2(INF, INF)     # the finer one, or the one with plants, can be asked for now
		# One begun before a jump (Skip) can land after the new place has its own: drop it.
		"ribbon":
			if res.at == _ribbon_at:
				_finish_ribbon(res)
		"far":
			if res.at == _ring_at:
				_finish_far(res)
		# (the rider may have left it behind meanwhile, or come back and asked twice)
		"bridge":
			if _bridges.has(res.k) and _bridges[res.k] == null:
				_bridges[res.k] = _put_bridge(res.data)


func _process(_delta: float) -> void:
	for job in _jobs:
		if not job.is_alive():
			_pump_tiles()
			return


func _busy() -> bool:
	return _jobs.any(func(job: Thread) -> bool: return job.is_alive()) or (_still_job >= 0 and not WorkerThreadPool.is_group_task_completed(_still_job))


func _join() -> void:
	if _still_job >= 0:
		WorkerThreadPool.wait_for_group_task_completion(_still_job)
		_still_job = -1
	for job in _jobs:
		job.wait_to_finish()
	_jobs.clear()
	_building.clear()


# --- tiles ------------------------------------------------------------------------

## Worker: one tile's ground (with skirts) and, near the rider, its plants.
## asked: _round when it was asked for (see rebuild()).
func _build_tile(key: Vector2i, lod: float, with_flora: bool, kept := {}, asked := 0) -> Dictionary:
	var x0 := key.x * TILE
	var z0 := key.y * TILE
	var n := int(TILE / lod)
	var W := n + 3                       # one extra ring for normals
	var hs := PackedFloat32Array()
	hs.resize(W * W)
	var centre := rt.nearest_far(x0 + TILE * 0.5, z0 + TILE * 0.5)
	var pair := _ground_pair(centre.x)
	var lat := PackedFloat32Array()
	var share := PackedFloat32Array()
	lat.resize((n + 1) * (n + 1))
	share.resize((n + 1) * (n + 1))
	# A route with more than one stretch of scenery: the ground may change in this
	# tile. Then each point's place along the trail is kept (NAN: no trail within
	# 60 m), and the shares are worked out after the loop, once it is known how
	# much of the trail the tile's points follow.
	var blends := biome_map != null and biome_map.segments.size() > 1
	var along := PackedFloat64Array()
	var corners := PackedFloat64Array()
	var z_lo := centre.x
	var z_hi := centre.x
	if blends:
		along.resize((n + 1) * (n + 1))
		for q in 4:
			# (the same four points for the tiles that share them, so their edges agree)
			corners.append(rt.nearest_far(x0 + TILE * (q & 1), z0 + TILE * (q >> 1)).x)
			z_lo = minf(z_lo, corners[q])
			z_hi = maxf(z_hi, corners[q])
	for j in W:
		for i in W:
			var x := x0 + (i - 1) * lod
			var z := z0 + (j - 1) * lod
			# One search for the trail serves the height, the dip under the ribbon and
			# the distance painted into the mesh: the widest of the three finds what the
			# narrower ones would (the ring kept for the normals needs only the height's).
			var inner := i >= 1 and i <= n + 1 and j >= 1 and j <= n + 1
			var near := rt.nearest(x, z, 60.0 if inner else blend_out)
			hs[j * W + i] = _height_near(x, z, near) - _under_ribbon_near(x, z, near)
			if inner:
				var v := (j - 1) * (n + 1) + i - 1
				# Unsigned: a side flip between grid points would interpolate through 0
				# and paint a thin false path across the field.
				lat[v] = minf(absf(near.y), 60.0) if near.z > 0.0 else 60.0
				if not blends:
					share[v] = _ground_b_share(near.x if near.z > 0.0 else centre.x, pair)
				elif near.z > 0.0:
					along[v] = near.x
					z_lo = minf(z_lo, near.x)
					z_hi = maxf(z_hi, near.x)
				else:
					along[v] = NAN
	if blends:
		# The pair used to come from a window made for a 24 m chunk at the tile's
		# middle, and land away from the trail took the middle's share whole: a
		# tile just past a change of ground showed none of the other ground, and
		# the change-over ran in 64 m squares across the hillside. Now the pair
		# covers all the trail the tile follows, and land away from the trail
		# blends between the tile's four corners.
		pair = _ground_pair_between(centre.x, z_lo, z_hi)
		if pair.x != pair.y:
			var c00 := _ground_b_share(corners[0], pair)
			var c10 := _ground_b_share(corners[1], pair)
			var c01 := _ground_b_share(corners[2], pair)
			var c11 := _ground_b_share(corners[3], pair)
			for j in n + 1:
				for i in n + 1:
					var v := j * (n + 1) + i
					var far := lerpf(lerpf(c00, c10, float(i) / n), lerpf(c01, c11, float(i) / n), float(j) / n)
					# (eased into over the last 20 m, so there is no step along the 60 m line either)
					share[v] = far if is_nan(along[v]) else lerpf(_ground_b_share(along[v], pair), far, smoothstep(40.0, 60.0, lat[v]))
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	var idx := PackedInt32Array()
	for j in n + 1:
		for i in n + 1:
			var h := hs[(j + 1) * W + i + 1]
			verts.append(Vector3(x0 + i * lod, h, z0 + j * lod))
			var dx := hs[(j + 1) * W + i + 2] - hs[(j + 1) * W + i]
			var dz := hs[(j + 2) * W + i + 1] - hs[j * W + i + 1]
			norms.append(Vector3(-dx, 2.0 * lod, -dz).normalized())
			uvs.append(Vector2(lat[j * (n + 1) + i], share[j * (n + 1) + i]))
	for j in n:
		for i in n:
			var a := j * (n + 1) + i
			var b := a + 1
			var c := a + n + 1
			var d := c + 1
			idx.append_array([a, b, d, a, d, c])
	# Skirts: a strip hanging 3 m down from each edge (more on steep ground) hides seams between detail levels.
	for side in 4:
		var start_v := verts.size()
		for k in n + 1:
			var ii: int = k if side < 2 else (n if side == 2 else 0)
			var jj: int = (0 if side == 0 else n) if side < 2 else k
			var v := verts[jj * (n + 1) + ii]
			verts.append(v)
			norms.append(norms[jj * (n + 1) + ii])
			uvs.append(uvs[jj * (n + 1) + ii])
			# (on a cliff the seam between a fine and a coarse edge is many metres tall)
			var ny := maxf(norms[jj * (n + 1) + ii].y, 0.05)
			verts.append(v - Vector3(0, minf(3.0 + lod * 2.0 * sqrt(1.0 - ny * ny) / ny, 60.0), 0))
			norms.append(norms[jj * (n + 1) + ii])
			uvs.append(uvs[jj * (n + 1) + ii])
		for k in n:
			var a := start_v + k * 2
			idx.append_array([a, a + 2, a + 1, a + 2, a + 3, a + 1, a, a + 1, a + 2, a + 2, a + 1, a + 3])   # both faces
	var out := {"kind": "tile", "key": key, "round": asked, "lod": lod, "flora": with_flora, "pair": pair,
		"verts": verts, "norms": norms, "uvs": uvs, "idx": idx}
	if grid != null and grid.water_in(Rect2(x0, z0, TILE, TILE)):
		out["water"] = _lake_arrays(x0, z0, maxf(lod, 4.0))
		out["frozen"] = _frozen_at(centre.x)
	if with_flora and flora:
		if kept.has("plants"):
			out["plants"] = kept.plants
			out["shade"] = kept.shade
		else:
			out["plants"] = _scatter_tile(x0, z0, centre.x)
			out["shade"] = RealShade.blobs(out.plants, floras, flora)   # canopy and contact shade (R43)
		# Which plants go in which MultiMesh, worked out here so that putting the
		# tile up (main thread, one frame) only has to make them.
		var bands := {}
		for id in out.plants:
			bands[id] = _tile_bands(out.plants[id], floras.get(id, flora), lod <= 2.0)
		out["bands"] = bands
	return out


## The two grounds of a tile whose points follow the trail from `lo` to `hi`:
## the ground at `zc` (the tile's middle) and the other ground nearest to it.
## (_ground_pair looks 14 m either side of a chunk's middle: too short for a
## tile, whose trail runs 45 m and more either side of its own.)
func _ground_pair_between(zc: float, lo: float, hi: float) -> Vector2i:
	var a := _ground_of(biome_map.segment_at(zc).id)
	var b := a
	var best := INF
	# A neighbour shows from 75 m before a change (BiomeMap.BLEND / 2): a look
	# every 60 m at most cannot step over one.
	var steps := maxi(1, ceili((hi - lo) / 60.0))
	for k in steps + 1:
		var zs := lerpf(lo, hi, float(k) / steps)
		var w := biome_map.at(zs)
		for sg: Dictionary in [w.a, w.b]:
			var g := _ground_of(sg.id)
			if g != a and absf(zs - zc) < best:
				best = absf(zs - zc)
				b = g
	return Vector2i(a, b)


func _finish_tile(r: Dictionary) -> void:
	var key: Vector2i = r.key
	if _tiles.has(key):
		(_tiles[key].node as Node).queue_free()
	var root := Node3D.new()
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = r.verts
	a[Mesh.ARRAY_NORMAL] = r.norms
	a[Mesh.ARRAY_TEX_UV] = r.uvs
	a[Mesh.ARRAY_INDEX] = r.idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.material_override = _chunk_ground_material(r.pair)
	root.add_child(mi)
	if r.has("water") and not (r.water.verts as PackedVector3Array).is_empty():
		var wa := []
		wa.resize(Mesh.ARRAY_MAX)
		wa[Mesh.ARRAY_VERTEX] = r.water.verts
		wa[Mesh.ARRAY_NORMAL] = r.water.norms
		wa[Mesh.ARRAY_TEX_UV] = r.water.uvs
		wa[Mesh.ARRAY_INDEX] = r.water.idx
		var wm := ArrayMesh.new()
		wm.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, wa)
		var wmi := MeshInstance3D.new()
		wmi.mesh = wm
		wmi.material_override = _ice_material if r.frozen else _water_material
		wmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(wmi)
	if r.has("plants"):
		for id in r.plants:
			_add_tile_flora(root, r.plants[id], r.bands[id], floras.get(id, flora), float(r.lod) <= 2.0)
		root.add_child(RealShade.holder("t%d,%d" % [key.x, key.y], r.shade))
	add_child(root)
	_tiles[key] = {"node": root, "lod": r.lod, "flora": r.flora}
	if r.has("plants") and float(r.lod) > _lod_for(0.0):
		# (at its finest, 2 m or a showcase's 1 m, there is no build to hand them to)
		_tiles[key]["plants"] = r.plants
		_tiles[key]["shade"] = r.shade


## Worker: the water surface over one tile, step metres a square, wherever
## any corner is wet. Flat at each lake's level; rivers follow their valley.
func _lake_arrays(x0: float, z0: float, step: float) -> Dictionary:
	var n := int(TILE / step)
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	var idx := PackedInt32Array()
	var wet := PackedFloat32Array()
	var lvl := PackedFloat32Array()
	wet.resize((n + 1) * (n + 1))
	lvl.resize((n + 1) * (n + 1))
	for j in n + 1:
		for i in n + 1:
			var x := x0 + i * step
			var z := z0 + j * step
			wet[j * (n + 1) + i] = grid.water_at(x, z)
			lvl[j * (n + 1) + i] = grid.level_at(x, z)
	for j in n:
		for i in n:
			var c := [j * (n + 1) + i, j * (n + 1) + i + 1, (j + 1) * (n + 1) + i, (j + 1) * (n + 1) + i + 1]
			var any := false
			var level := NAN
			for k in c:
				if wet[k] > 0.15:
					any = true
				if not is_nan(lvl[k]):
					level = lvl[k] if is_nan(level) else minf(level, lvl[k])
			if not any or is_nan(level):
				continue
			var base := verts.size()
			for k in 4:
				var vi: int = c[k]
				var y := lvl[vi] if not is_nan(lvl[vi]) else level
				verts.append(Vector3(x0 + (i + (k & 1)) * step, y, z0 + (j + (k >> 1)) * step))
				norms.append(Vector3.UP)
				uvs.append(Vector2(verts[-1].x, verts[-1].z) * 0.1)
			idx.append_array([base, base + 1, base + 3, base, base + 3, base + 2])
	return {"verts": verts, "norms": norms, "uvs": uvs, "idx": idx}


## How far the ground mesh sinks under the trail ribbon: the ribbon carries
## the groove and banks, which a 2-8 m grid cannot, so the grid stays just
## beneath it instead of poking through.
func _under_ribbon(x: float, z: float) -> float:
	return _under_ribbon_near(x, z, rt.nearest(x, z, 3.0))


## The same, given the trail's nearest point n (found with any reach of 3 m or more).
func _under_ribbon_near(x: float, z: float, n: Vector3) -> float:
	if n.z == 0.0 or absf(n.y) >= 3.0 or rt.bridge_depth(n.x) > 0.0:
		return 0.0
	if not sheets.is_empty():
		var sink := 0.3 * (1.0 - smoothstep(1.0, 1.3 if alpine else 1.55, absf(n.y)))
		if sink > 0.0:
			# Midway between two legs neither ribbon covers it: stay up there.
			for m in rt.all_near(x, z, 3.0):
				if absf(m.x - n.x) > 7.0 and not rt.is_loop_end(m.x, n.x):
					sink *= smoothstep(0.1, 0.9, absf(m.y) - absf(n.y))
		return sink
	return 0.35 * (1.0 - smoothstep(1.6, 2.4, absf(n.y)))


## Plants for one tile from the biomes around its nearest trail point.
func _scatter_tile(x0: float, z0: float, s: float) -> Dictionary:
	var out := {}
	if alpine:
		return _scatter_alpine(x0, z0)
	var ids: Array[String] = []
	for zz in [s - BiomeMap.BLEND, s, s + BiomeMap.BLEND]:
		var w := biome_map.at(zz)
		for sg in [w.a, w.b]:
			if not ids.has(sg.id):
				ids.append(sg.id)
	var map := biome_map
	var trail_ref := rt
	var cover := grid
	var real: RouteDem = dem if dem.plants != null else null
	for id in ids:
		var own := Callable()
		if cover != null:
			var one := map.segments.size() == 1      # (the same land all along: no need to ask where)
			own = func(x: float, z: float) -> Vector3:
				var sg: Dictionary = map.segments[0]
				if not one:
					var nn := trail_ref.nearest_wide(x, z, 400.0)
					sg = map.owner(x, nn.x if nn.z > 0.0 else s)
				if sg.id != id or cover.water_at(x, z) > 0.15:
					return Vector3.ZERO
				if real != null:
					return _real_plants(real, cover, x, z)
				return _cover_plants(cover.kind_at(x, z), sg)
		elif map.segments.size() > 1:
			own = func(x: float, z: float) -> Vector3:
				var nn := trail_ref.nearest_wide(x, z, 400.0)
				var sz := nn.x if nn.z > 0.0 else s
				var sg := map.owner(x, sz)
				var mix := 1.0 if sg.mix == "conifer" else (2.0 if sg.mix == "broad" else 0.0)
				return Vector3(1.0 if sg.id == id else 0.0, float(sg.trees), mix)
		var near := func(x: float, z: float) -> float:
			var nn := trail_ref.nearest_wide(x, z, 80.0)
			return absf(nn.y) if nn.z > 0.0 else 999.0
		out[id] = (floras[id] as RealFlora).scatter_area(x0, z0, TILE, near, height.bind(null), own, TRAIL_HALF_WIDTH + BANK_WIDTH)
	return out


func _scatter_alpine(x0: float, z0: float) -> Dictionary:
	var out := {}
	var trail_ref := rt
	var d := dem
	var near := func(x: float, z: float) -> float:
		var nn := trail_ref.nearest_wide(x, z, 80.0)
		return absf(nn.y) if nn.z > 0.0 else 999.0
	var meadow := func(x: float, z: float) -> Vector3:
		var g := d.growth(x, z)
		if g.r < 0.14 or g.b > 0.3 or d.steepness(x, z) > 1.3:
			return Vector3.ZERO
		return Vector3(1.0, 2.3 * smoothstep(0.25, 0.7, g.g), 1.0)
	var stony := func(x: float, z: float) -> Vector3:
		var g := d.growth(x, z)
		return Vector3.ZERO if g.r >= 0.14 or g.b > 0.12 or d.steepness(x, z) > 1.0 else Vector3(1.0, 0.0, 1.0)
	out["alpine"] = flora.scatter_area(x0, z0, TILE, near, height.bind(null), meadow, TRAIL_HALF_WIDTH + BANK_WIDTH)
	out["alpine_rock"] = _barren.scatter_area(x0, z0, TILE, near, height.bind(null), stony, TRAIL_HALF_WIDTH + BANK_WIDTH)
	# Boulders and cobbles in the creeks and along their banks.
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector2i(int(x0) + 3, int(z0) + 11))
	for q: Vector4 in _creek_spots.get(Vector2i(floori(x0 / TILE), floori(z0 / TILE)), PackedVector4Array()):
		if rng.randf() > 0.6:
			continue
		var reach := (q.w + 1.6) * sqrt(rng.randf())
		var p := Vector2(q.x, q.z) + Vector2.from_angle(rng.randf() * TAU) * reach
		var ad := float(near.call(p.x, p.y))
		if ad < TRAIL_HALF_WIDTH + BANK_WIDTH + 1.2 or ad > 140.0 or d.steepness(p.x, p.y) > 0.8:
			continue
		_barren._boulder(out["alpine_rock"], rng, p.x, p.y, ad - 1.5, height.bind(null))
	return out


## The same from the aerial photograph: trees where it is green, big ones (mix 1)
## by the river and in the shade of the side canyons, pinyon and juniper (2) up on
## the rock, nothing on a wall.
static func _real_plants(d: RouteDem, cover: CoverGrid, x: float, z: float) -> Vector3:
	var steep := d.steepness(x, z)
	if steep > 1.1:
		return Vector3.ZERO
	var g := d.green(x, z)
	var low := d.height(x, z) < 1345.0 and steep < 0.35 and cover.water_at(x + 30.0, z) + cover.water_at(x - 30.0, z) + cover.water_at(x, z + 30.0) + cover.water_at(x, z - 30.0) > 0.0
	return Vector3(1.0, 1.7 * smoothstep(0.16, 0.42, g), 1.0 if low else 2.0)


## Vector3(1, tree density, tree mix) for a cover square: woods thick (and
## needle- or broadleaf where the map says), fields open, scrub scattered.
static func _cover_plants(k: int, sg: Dictionary) -> Vector3:
	var mix := 1.0 if sg.mix == "conifer" else (2.0 if sg.mix == "broad" else 0.0)
	match k:
		CoverGrid.FOREST_CONIFER:
			return Vector3(1.0, RealFlora.WOODS, 1.0)
		CoverGrid.FOREST_BROAD:
			return Vector3(1.0, RealFlora.WOODS, 2.0)
		CoverGrid.FOREST_MIXED:
			return Vector3(1.0, RealFlora.WOODS, mix)
		CoverGrid.OPEN:
			return Vector3(1.0, 0.12, mix)
		CoverGrid.SCRUB:
			return Vector3(1.0, 0.5, mix)
		CoverGrid.BARREN, CoverGrid.SNOW:
			return Vector3(1.0, 0.05, 1.0)
	return Vector3(1.0, float(sg.trees), mix)


## One tile's plants. Far tiles (built coarse; they are built again, finer,
## before the rider is near) carry only the trees' flat pictures. In a near
## tile each quarter gets the real versions it can need: the close-up only
## beside the trail, the middle version and its shadow within their range of it.
func _add_tile_flora(root: Node3D, placed: Dictionary, sorted: Dictionary, fl: RealFlora, near_tile: bool) -> void:
	for b: Array in sorted.bands:
		var mi: int = b[0]
		var off: float = b[3]
		if b[4] and off > RealFlora.detail_range + RealFlora.TREE_FADE * 0.5 + BAND_PAD:
			continue
		if not b[4] and off > RealFlora.SMALL_FAR + BAND_PAD:
			continue
		_flora_band(root, mi, placed[mi][0], placed[mi][1], b[1], b[2], fl, off < RealFlora.near_range() + RealFlora.NEAR_FADE * 0.5 + BAND_PAD,
				off < RealFlora.SHADE_RANGE + RealFlora.SHADE_FADE * 0.5 + BAND_PAD)
	_picture_band(root, sorted.pics[0], sorted.pics[1], fl, near_tile)


## Worker: one biome's plants of a tile sorted for _add_tile_flora: {pics: the
## trees' [transforms, custom data] as flat pictures, bands: [[variant, its
## instances' indices in one quarter, their middle, that quarter's distance
## from the trail, is it a tree]]}.
func _tile_bands(placed: Dictionary, fl: RealFlora, near_tile: bool) -> Dictionary:
	var pic_xfs: Array[Transform3D] = []
	var pic_custom: Array[Color] = []
	var out: Array = []
	for mi in placed:
		var xfs: Array[Transform3D] = placed[mi][0]
		var tints: Array[Color] = placed[mi][1]
		if xfs.is_empty():
			continue
		var tree := fl.picture_mesh != null and fl.picture_rows.has(mi)
		if tree:
			for i in xfs.size():
				var c := tints[i]
				c.a = float(fl.picture_rows[mi]) + 1.0
				pic_xfs.append(xfs[i])
				pic_custom.append(c)
		if not near_tile and (tree or fl.kinds[mi] != "tree"):
			continue
		var cells: Dictionary = {}
		for i in xfs.size():
			var o := xfs[i].origin
			var cell := Vector2i(floori(o.x / (TILE * 0.5)), floori(o.z / (TILE * 0.5)))
			if not cells.has(cell):
				cells[cell] = []
			cells[cell].append(i)
		for cell in cells:
			var idx: Array = cells[cell]
			var mid := Vector3.ZERO
			for i in idx:
				mid += xfs[i].origin
			mid /= float(idx.size())
			var n := rt.nearest_wide(mid.x, mid.z, 160.0)
			var off := absf(n.y) if n.z > 0.0 else 999.0       # this quarter's distance from the trail
			out.append([mi, idx, mid, off, tree])
	return {"pics": [pic_xfs, pic_custom], "bands": out}


# --- the trail ribbon -------------------------------------------------------------

## The trail surface itself, fine enough for the groove and banks (0.25 m
## across), on every part of the route within RIBBON_R of the rider (a route
## that passes a junction twice shows both roads). Refresh on the worker
## before the rider reaches the end of the fine (160 m) section.
const RIBBON_STEP := 120.0
const RIBBON_R := 700.0
const RIBBON_NOW := 260.0     ## at the start and after a jump only this much is made on the spot; a worker brings the rest
var _ribbon_at := Vector2(INF, INF)
var _ribbon_due := false


func _update_ribbon(_z: float) -> void:
	if _ribbon != null and _rider.distance_to(_ribbon_at) < RIBBON_R:
		return
	_ribbon_at = _rider
	if not _wait:
		_start(_build_ribbon.bind(_rider, RIBBON_NOW, false))
		return
	_finish_ribbon(_build_ribbon(_rider, RIBBON_NOW, false))
	_ribbon_due = true


## `fine`: half-metre rows close to the rider. The one made on the spot (at the
## start, after Skip) goes without: four times the rows was most of a half-second
## freeze, and the worker's fine one replaces it within a moment.
func _build_ribbon(c: Vector2, reach := RIBBON_R + 300.0, fine := true) -> Dictionary:
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	var idx := PackedInt32Array()
	var wear := PackedVector2Array()
	var flat := PackedVector3Array()          # the ground itself, before the edges tuck in: for the light
	var across := 24 if alpine else 18
	var narrow := not sheets.is_empty()
	var half := 3.0 if alpine else (1.6 if narrow else 2.2)
	var n := rt.sample_count()
	var r2 := reach * reach
	var z_end := rt.start + rt.route.length
	# The ground shader blends two grounds, set per material, and each row's
	# share (UV.y) is measured against its own pair. So the ribbon is cut into
	# pieces where the pair changes, each with its own material: one piece on
	# most rides, four across a change of ground.
	var parts: Array[Dictionary] = []         # {pair, v, i}: its grounds, its first vertex and first index
	var seams: Array[Vector2i] = []           # (last row of a piece, the same row again as the first of the next)
	var last_zz := 0.0
	var stride := across + 1
	var i := 0
	while i < n:
		# One run of consecutive samples near the rider (road a later pass
		# repeats is drawn by the first pass only, or the two flicker).
		if rt.sample_xz(i).distance_squared_to(c) > r2 or rt.is_repeat(i) or rt.bridge_depth(rt.sample_z(i)) > deck_in:
			i += 1
			continue
		var rows := 0
		var base := verts.size()
		var z := rt.sample_z(i)
		while i < n and rt.sample_xz(i).distance_squared_to(c) <= r2 and not rt.is_repeat(i) and rt.bridge_depth(rt.sample_z(i)) <= deck_in:
			var near_rider := fine and rt.sample_xz(i).distance_to(c) < 160.0
			var sub := 4 if near_rider else 1          # 0.5 m rows close by, 2 m beyond
			for k in sub:
				var zz := z + k * (RouteTrail.STEP_R / sub)
				if zz > z_end:
					# The last sample lies at or just past the route's end, where a loop
					# jumps back to its start: the ribbon stops at the end itself.
					if k > 0:
						continue
					zz = z_end
				var p := rt.position_at(zz)
				var hd := rt.heading_at(zz)
				var side := Vector3(-hd.z, 0.0, hd.x).normalized()
				# (The whole ribbon used to wear the pair of the rider's spot: past a
				# change of ground a strip of grass ran on through the snow.)
				var pair := _ground_pair(zz)
				if parts.is_empty():
					parts.append({"pair": pair, "v": 0, "i": 0})
				elif pair != parts[-1].pair:
					# The piece ends on the row before; that row is laid again as the
					# first of the next (measured against the new pair), so there is no gap.
					if rows > 0:
						_ribbon_run(base, rows, across, flat, norms, idx)
					parts.append({"pair": pair, "v": verts.size(), "i": idx.size()})
					if rows > 0:
						var from := verts.size() - stride
						seams.append(Vector2i(from, verts.size()))
						base = verts.size()
						rows = 1
						var again := _ground_b_share(last_zz, pair)
						for a in stride:
							verts.append(verts[from + a])
							flat.append(flat[from + a])
							norms.append(Vector3.UP)
							uvs.append(Vector2(uvs[from + a].x, again))
							wear.append(wear[from + a])
				last_zz = zz
				var share := _ground_b_share(zz, pair)
				# Ribbon offsets are positive to the left, opposite Trail's x.
				var bend := -clampf(rt.curvature_at(zz) * 35.0, -1.0, 1.0)
				for a in across + 1:
					var o := lerpf(-half, half, float(a) / across)
					var q := p + side * o
					var lift := trail_lift()
					if narrow:
						# Its edges tuck into the ground, and it goes under where another
						# leg of a switchback is nearer: two surfaces at one height shimmer.
						lift = lerpf(lift, -0.2, smoothstep(half - 0.3, half, absf(o)))
						var own := rt.nearest(q.x, q.z, 3.0)
						if own.z > 0.0 and absf(own.x - zz) > 7.0 and not rt.is_loop_end(own.x, zz):
							lift = -0.45
					verts.append(Vector3(q.x, height(q.x, q.z) + lift, q.z))
					flat.append(verts[-1] - Vector3(0.0, lift, 0.0))
					norms.append(Vector3.UP)
					uvs.append(Vector2(o, share))
					wear.append(Vector2(bend, 0.0))
				rows += 1
			i += 1
			z = rt.sample_z(i)
		_ribbon_run(base, rows, across, flat, norms, idx)
	# Where a piece was cut, each side worked its light out from its own rows
	# only: the two copies of the row take the middle, or the cut shows as a crease.
	for s in seams:
		for a in stride:
			var both := (norms[s.x + a] + norms[s.y + a]).normalized()
			norms[s.x + a] = both
			norms[s.y + a] = both
	return {"kind": "ribbon", "at": c, "wear": wear, "verts": verts, "norms": norms, "uvs": uvs, "idx": idx,
		"parts": parts}


## The normals and triangles of one unbroken run of ribbon rows (`rows` rows
## from vertex `base`), written into `norms` and `idx`.
func _ribbon_run(base: int, rows: int, across: int, flat: PackedVector3Array, norms: PackedVector3Array, idx: PackedInt32Array) -> void:
	# Follow the actual crossfall and grade so light travels over the
	# banks. Never sample across a break at a bridge or repeated road.
	var stride := across + 1
	for row in rows:
		for a in stride:
			var v := base + row * stride + a
			var lateral := flat[v + int(a < across)] - flat[v - int(a > 0)]
			var along := flat[v + stride * int(row < rows - 1)] - flat[v - stride * int(row > 0)]
			var normal := lateral.cross(along)
			if normal.length_squared() > 1e-9:
				norms[v] = (normal if normal.y > 0.0 else -normal).normalized()
	for row in rows - 1:
		for a in across:
			var v := base + row * (across + 1) + a
			var w := v + across + 1
			idx.append_array([v, w + 1, v + 1, v, w, w + 1])   # facing up


func _finish_ribbon(r: Dictionary) -> void:
	_ribbon_laid = true
	if (r.verts as PackedVector3Array).is_empty():
		return
	var parts: Array = r.parts
	var m := ArrayMesh.new()
	# One surface for each piece with its own two grounds: nearly always one.
	for k in parts.size():
		var v0: int = parts[k].v
		var i0: int = parts[k].i
		var v1: int = parts[k + 1].v if k + 1 < parts.size() else (r.verts as PackedVector3Array).size()
		var i1: int = parts[k + 1].i if k + 1 < parts.size() else (r.idx as PackedInt32Array).size()
		if i1 <= i0:
			continue
		var a := []
		a.resize(Mesh.ARRAY_MAX)
		if parts.size() == 1:
			a[Mesh.ARRAY_VERTEX] = r.verts
			a[Mesh.ARRAY_NORMAL] = r.norms
			a[Mesh.ARRAY_TEX_UV] = r.uvs
			a[Mesh.ARRAY_TEX_UV2] = r.wear
			a[Mesh.ARRAY_INDEX] = r.idx
		else:
			a[Mesh.ARRAY_VERTEX] = (r.verts as PackedVector3Array).slice(v0, v1)
			a[Mesh.ARRAY_NORMAL] = (r.norms as PackedVector3Array).slice(v0, v1)
			a[Mesh.ARRAY_TEX_UV] = (r.uvs as PackedVector2Array).slice(v0, v1)
			a[Mesh.ARRAY_TEX_UV2] = (r.wear as PackedVector2Array).slice(v0, v1)
			var own := (r.idx as PackedInt32Array).slice(i0, i1)
			for q in own.size():
				own[q] -= v0
			a[Mesh.ARRAY_INDEX] = own
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
		m.surface_set_material(m.get_surface_count() - 1, _chunk_ground_material(parts[k].pair))
	if m.get_surface_count() == 0:
		return
	if _ribbon == null:
		_ribbon = MeshInstance3D.new()
		_ribbon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_ribbon)
	_ribbon.mesh = m


# --- bridges ----------------------------------------------------------------------

## A timber bridge wherever the trail crosses water, built as the rider nears it.
func _update_bridges() -> void:
	for k in rt.bridges.size():
		var b: Dictionary = rt.bridges[k]
		if b.repeat:
			continue
		var zc := (float(b.from) + float(b.to)) * 0.5 + rt.start
		var p := rt.position_at(zc)
		var near := Vector2(p.x, p.z).distance_to(_rider) < RIBBON_R
		if near and not _bridges.has(k):
			var half := (float(b.to) - float(b.from)) * 0.5
			if not _wait or Vector2(p.x, p.z).distance_to(_rider) > half + RIBBON_NOW:
				# A long bridge is hundreds of planks: a worker makes it (it is 700 m off yet;
				# at the start of a ride too, where each one made on the spot added to the wait).
				_bridges[k] = null
				_bridge_wait.append(k)
			else:
				_bridges[k] = _put_bridge(_build_bridge(k).data)     # (at the start and after a jump one may be under the wheels)
		elif near and _bridges[k] == null and Vector2(p.x, p.z).distance_to(_rider) <= (float(b.to) - float(b.from)) * 0.5 + RIBBON_NOW:
			# Still waiting for its worker, and a jump has put the rider at it: made on
			# the spot after all (surface() holds the rider up at deck height already;
			# without the deck that is riding on air). The worker's copy, if one is on
			# its way, is dropped when it lands.
			_bridges[k] = _put_bridge(_build_bridge(k).data)
			_bridge_wait.erase(k)
		elif not near and _bridges.has(k):
			if _bridges[k] != null:
				(_bridges[k] as Node).queue_free()
			_bridges.erase(k)
			_bridge_wait.erase(k)


## Worker: bridge k's timbers (BridgeGen.build).
func _build_bridge(k: int) -> Dictionary:
	var b: Dictionary = rt.bridges[k]
	var zc := (float(b.from) + float(b.to)) * 0.5 + rt.start
	var half := (float(b.to) - float(b.from)) * 0.5
	var ground := func(x: float, z: float, _t: Trail) -> float: return height(x, z)
	return {"kind": "bridge", "k": k, "data": BridgeGen.build(zc, half, 0.0, maxf(half - (3.0 if b.get("short", false) else RouteTrail.BANK * RouteTrail.STEP_R), 0.8), rt, ground, b.get("rails", true))}


func _put_bridge(data: Dictionary) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = BridgeGen.mesh(data)
	mi.material_override = _wood_material
	add_child(mi)
	return mi


# --- the far ring -----------------------------------------------------------------

## Real hills out to the horizon: a ring of rings around the rider. Sits a
## little low so the near tiles always win where they overlap. Built at once
## the first time, then rebuilt on the worker every FAR_EVERY metres: its
## hole must stay inside the tiles, or the sky shows through the gap.
func _update_far() -> void:
	if not sheets.is_empty():
		if _still == null:
			_build_still()
		return
	if _ring == null and not _wait:
		_far_due = true
	elif _ring == null:
		_ring_at = _rider
		# Keep the first frame cheap. Refine on the same worker as later updates.
		_finish_far(_build_far(_rider, 120))
		_far_due = true
	elif _rider.distance_to(_ring_at) >= FAR_EVERY:
		_far_due = true


## A showcase's land to the horizon, built once: squares of 10 m near the
## route, 60 m beyond, each square hung with skirts, on every core at once.
func _build_still() -> void:
	_still = ShaderMaterial.new()
	_still.shader = load("res://scene/real/canyon_far.gdshader")
	_still.set_shader_parameter("noise_tex", (_material as ShaderMaterial).get_shader_parameter("noise_tex"))
	_canyon_material(_still)
	var near: Rect2 = sheets[0].box
	var cells: Array = []
	var held := sheets[1].box
	held.position = (held.position / 1920.0).ceil() * 1920.0
	held.end = (sheets[1].box.end / 1920.0).floor() * 1920.0
	for pass_i in sheets.size():
		var size: float = [640.0, 1920.0, 7680.0][pass_i]
		var step: float = [10.0, 60.0, 240.0][pass_i]
		var box := sheets[pass_i].box
		var from := (near.position / 1920.0).floor() * 1920.0
		var to := (near.end / 1920.0).ceil() * 1920.0
		if pass_i == 0:
			box = Rect2(from, to - from)
		var c := (box.position / size).ceil() * size
		var x := c.x
		while x + size <= box.end.x + 0.5:
			var z := c.y
			while z + size <= box.end.y + 0.5:
				var inner := Rect2(from, to - from) if pass_i == 1 else held
				if pass_i == 0 or not inner.encloses(Rect2(x, z, size, size)):
					cells.append([x, z, size, step, held if pass_i == 2 else Rect2()])
				z += size
			x += size
	var meshes := []
	meshes.resize(cells.size() + 1)
	_still_cells = meshes
	_still_job = WorkerThreadPool.add_group_task(func(i: int) -> void:
		if i == cells.size():
			meshes[i] = [_read_picture("near.nrm")]
		else:
			meshes[i] = _still_cell(cells[i][0], cells[i][1], cells[i][2], cells[i][3], cells[i][4]), cells.size() + 1)
	if _wait:
		_still_end()
		for a: Array in _still_cells:
			_put_still(a)
		_still_cells = []


func _put_still(a: Array) -> void:
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.material_override = _still
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


## The workers' part of the still mesh is done (or waited for): what only needs doing once.
func _still_end() -> void:
	WorkerThreadPool.wait_for_group_task_completion(_still_job)
	_still_job = -1
	var rough: Image = (_still_cells.pop_back() as Array)[0]
	_still.set_shader_parameter("rough_nrm", ImageTexture.create_from_image(rough) if rough else null)
	var near: Rect2 = sheets[0].box
	if grid != null and grid.has_water():
		var w := _far_water(near.get_center(), 0.0, near.size.length())
		if not (w.verts as PackedVector3Array).is_empty():
			var wa := []
			wa.resize(Mesh.ARRAY_MAX)
			wa[Mesh.ARRAY_VERTEX] = w.verts
			wa[Mesh.ARRAY_NORMAL] = w.norms
			wa[Mesh.ARRAY_TEX_UV] = w.uvs
			wa[Mesh.ARRAY_INDEX] = w.idx
			var wm := ArrayMesh.new()
			wm.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, wa)
			var wmi := MeshInstance3D.new()
			wmi.mesh = wm
			wmi.material_override = _water_material
			wmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(wmi)


## Worker: one square of the still mesh. It dives out of the way inside `under`,
## where a finer one lies.
func _still_cell(x0: float, z0: float, size: float, step: float, under := Rect2()) -> Array:
	var n := int(size / step)
	var w := n + 3                # one more all round: the outer row folds down as the skirt
	var hs := PackedFloat32Array()
	hs.resize(w * w)
	for j in w:
		for i in w:
			var at := Vector2(x0 + (i - 1) * step, z0 + (j - 1) * step)
			hs[j * w + i] = dem.height(at.x, at.y)
			if under.has_area() and under.grow(-step * 1.5).has_point(at):
				hs[j * w + i] -= 400.0
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var idx := PackedInt32Array()
	for j in w:
		for i in w:
			var ci := clampi(i, 1, n + 1)
			var cj := clampi(j, 1, n + 1)
			var k := cj * w + ci
			var nn := Vector3(hs[k - 1] - hs[k + 1], 2.0 * step, hs[k - w] - hs[k + w]).normalized()
			var drop := 0.0 if ci == i and cj == j else step * (0.3 + 1.5 * (1.0 / maxf(nn.y, 0.1) - 1.0))
			verts.append(Vector3(x0 + (ci - 1) * step, hs[k] - 0.6 - drop, z0 + (cj - 1) * step))
			norms.append(nn)
	for j in w - 1:
		for i in w - 1:
			var a := j * w + i
			idx.append_array([a, a + 1, a + w + 1, a, a + w + 1, a + w])
	var out := []
	out.resize(Mesh.ARRAY_MAX)
	out[Mesh.ARRAY_VERTEX] = verts
	out[Mesh.ARRAY_NORMAL] = norms
	out[Mesh.ARRAY_INDEX] = idx
	return out


func _picture(file: String) -> Texture2D:
	var img := _read_picture(file)
	return ImageTexture.create_from_image(img) if img else null


func _read_picture(file: String) -> Image:
	var img := Image.new()
	var b := FileAccess.get_file_as_bytes(rt.route.source.get_base_dir().path_join(file))
	if b.is_empty() or (img.load_jpg_from_buffer(b) if b[0] == 0xff else img.load_png_from_buffer(b)) != OK:
		return null
	img.generate_mipmaps()
	return img


static func _inverse_box(b: Rect2) -> Vector4:
	return Vector4(b.position.x, b.position.y, 1.0 / b.size.x, 1.0 / b.size.y)


var _pictures := {}


func _canyon_material(m: ShaderMaterial) -> void:
	if _pictures.is_empty():
		_pictures = {"air_near": _picture("near.air"), "air_far": _picture("far.air"), "plants_near": _picture("plants.dem")}
	m.set_shader_parameter("canyon", true)
	m.set_shader_parameter("rock_lichen", 0.3 if alpine else 0.12)
	if alpine:
		m.set_shader_parameter("alpine", true)
		m.set_shader_parameter("ground_b", 0)          # snow, laid by the picture
	for k: String in _pictures:
		m.set_shader_parameter(k, _pictures[k])
	m.set_shader_parameter("air_near_box", _inverse_box(sheets[0].box))
	m.set_shader_parameter("air_far_box", _inverse_box(sheets[1].box))


func _build_far(c: Vector2, segs := 360) -> Dictionary:
	var rings := 40
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var idx := PackedInt32Array()
	for ri in rings + 1:
		var r := FAR_IN * pow(FAR_OUT / FAR_IN, float(ri) / rings)
		for si in segs:
			var a := TAU * si / segs
			var x := c.x + cos(a) * r
			var z := c.y + sin(a) * r
			verts.append(Vector3(x, dem.height(x, z) - 1.5, z))
			uvs.append(Vector2(60.0, 0.0))
	for ri in rings:
		for si in segs:
			var a := ri * segs + si
			var b := ri * segs + (si + 1) % segs
			var cc := a + segs
			var d := b + segs
			idx.append_array([a, cc, d, a, d, b])
	# The three arrays handed over whole (the same mesh as adding its 15 000
	# vertices and 86 000 indices one call at a time).
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = idx
	var st := SurfaceTool.new()
	st.create_from_arrays(arrays)
	st.generate_normals()
	var out := {"kind": "far", "at": c, "mesh_arrays": st.commit_to_arrays()}
	if grid != null and grid.has_water():
		out["water"] = _far_water(c)
	return out


## Lakes and rivers beyond the tiles, out to the cover grid's edge: a flat
## square per water cell at its level (where it overlaps a tile's water the two
## are the same surface).
func _far_water(c: Vector2, from := FAR_IN - 100.0, to := 1300.0) -> Dictionary:
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	var idx := PackedInt32Array()
	var h := CoverGrid.CELL * 0.5
	for cell in grid.water_cells(Rect2(c - Vector2(to, to), Vector2(to, to) * 2.0)):
		var p := Vector2((cell.x + 0.5) * CoverGrid.CELL, (cell.y + 0.5) * CoverGrid.CELL)
		var d := p.distance_to(c)
		if d < from or d > to:
			continue
		var lv := grid.level_at(p.x, p.y)
		var base := verts.size()
		for k in 4:
			verts.append(Vector3(p.x + (h if k & 1 else -h), lv, p.y + (h if k >> 1 else -h)))
			norms.append(Vector3.UP)
			uvs.append(Vector2(verts[-1].x, verts[-1].z) * 0.1)
		idx.append_array([base, base + 1, base + 3, base, base + 3, base + 2])
	return {"verts": verts, "norms": norms, "uvs": uvs, "idx": idx}


func _finish_far(r: Dictionary) -> void:
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, r.mesh_arrays)
	if _ring == null:
		_ring = MeshInstance3D.new()
		_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_ring)
	_ring.mesh = m
	_ring.material_override = _material
	if r.has("water"):
		if _ring_water == null:
			_ring_water = MeshInstance3D.new()
			_ring_water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(_ring_water)
		_ring_water.visible = not (r.water.verts as PackedVector3Array).is_empty()
		if _ring_water.visible:
			var wa := []
			wa.resize(Mesh.ARRAY_MAX)
			wa[Mesh.ARRAY_VERTEX] = r.water.verts
			wa[Mesh.ARRAY_NORMAL] = r.water.norms
			wa[Mesh.ARRAY_TEX_UV] = r.water.uvs
			wa[Mesh.ARRAY_INDEX] = r.water.idx
			var wm := ArrayMesh.new()
			wm.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, wa)
			_ring_water.mesh = wm
			_ring_water.material_override = _ice_material if _frozen_at(rt.nearest_far(_ring_at.x, _ring_at.y).x) else _water_material
