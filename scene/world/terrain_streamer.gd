class_name TerrainStreamer
extends Node3D
## Generates terrain chunks around the rider along the trail and recycles them
## behind. Each chunk is a height mesh (smooth normals; vertex colours in the
## pixel looks) plus a MultiMesh of scattered props (pines, shrubs, rocks) that
## avoid the trail.

const CHUNK_LEN := 24.0          # metres along Z
const HALF_WIDTH := 70.0         # metres either side of the trail
const RES := 2.0                 # metres per grid step
const AHEAD := 6                 # chunks kept ahead of the rider (~150 m; shorter = better hill timing). The realistic look keeps 16 (use_real_ground).
const BEHIND := 2
const TRAIL_HALF_WIDTH := 0.75      # groomed fat-bike track, about 1.5 m wide
const GROOVE_DEPTH := 0.22
const BANK_WIDTH := 0.7
const BAND_WIDTH := 35.0               ## realistic look: plants are grouped in sideways bands this wide
const BAND_PAD := 25.0                 ## and reach this far from their band's middle
const CREEK_FIRST := 420.0            ## realistic look with water: the first side stream crosses here (metres)
const CREEK_EVERY := 1150.0           ## and one roughly every this far after (jittered ±200 m)
const CREEK_CLEAR := 2.6              ## the stream runs this far under the trail, in a gully, under a bridge
const CREEK_DEPTH := 0.8
const BRIDGE_HALF := 9.8              ## the bridge reaches this far either side of the stream's middle
const DECK_TOP := -0.2                ## the deck's top against the trail's height (the groove is -0.22)
const VALLEY_FLOOR := 150.0          # m out on the downhill side where the land stops falling (sooner at a river)
const VALLEY_RISE := 0.06            # and how it climbs again past a river: the far bank, a valley side
const SHOULDER := 4.0                 # smooth rideable snow either side before the rough field

var trail: Trail
var _chunks: Dictionary = {}     # chunk index -> Node3D
var _noise := FastNoiseLite.new()
var _detail := FastNoiseLite.new()
var _drift := FastNoiseLite.new()
var _far := FastNoiseLite.new()     # broad hills beyond the near field (only the realistic look reaches them)
var far_relief := 70.0              ## height of the broad far hills (metres); the desert's ranges are taller
var relief_from := 70.0             ## where those hills start (metres from the trail)
var hill_scale := 1.0               ## the near hillside's steepness (the desert floor is nearly flat)
var water := false                  ## realistic look: a river (widening into lakes) down the downhill side
## The river's slope looks 40 m past a row and a creek reaches 137 m ahead, so a
## chunk's builder needs the trail that far beyond its own end or two chunks
## disagree about the water where they meet. Off while the hills ahead follow a
## workout's plan (RideScene sets it): there, laying the trail further ahead
## would fix the hills earlier and they would meet the intervals less well.
var far_water_reach := false
## The kinds of shore (a sea biome's "shore"). cliff: how high a headland's cliff
## may stand; calm: how much of the shore is beach (added to the headland
## noise's threshold); width: the beach's; near, far: how far out the shore lies
## off a headland and in a cove; bed: how fast the bed falls off the beach;
## dune: the height of the dunes; sea: [how far under the trail the sea likes
## to be, how much further it may be].
const SHORES := {
	"rocky": {"cliff": 34.0, "calm": 0.0, "width": 26.0, "near": 34.0, "far": 78.0, "bed": 0.05, "dune": 0.0, "sea": [3.5, 26.0]},
	"dunes": {"cliff": 1.2, "calm": 0.0, "width": 42.0, "near": 70.0, "far": 92.0, "bed": 0.035, "dune": 3.4, "sea": [5.5, 4.0]},
	"tropical": {"cliff": 7.0, "calm": 0.35, "width": 24.0, "near": 34.0, "far": 48.0, "bed": 0.028, "dune": 0.0, "sea": [2.8, 2.6]},
}
var shore: Dictionary = SHORES.rocky
var coast := false                  ## realistic look, coast biome: the downhill side runs down to the sea (Trail.sea_at)
var _coast_noise := FastNoiseLite.new()   ## headlands and coves along the shore
var _cove_noise := FastNoiseLite.new()
var _crag_noise := FastNoiseLite.new()    ## the cliffs' broken faces and the rocks off them
var _river_noise := FastNoiseLite.new()
var _lake_noise := FastNoiseLite.new()
var _water_material: Material
var _creek_material: Material      ## the same water, its ripples running across the trail
var _wood_material: Material
var _fine_columns: PackedFloat64Array = []       # |x| <= 8 m: 0.2 m near the groove, then 0.5 m
var _coarse_columns_l: PackedFloat64Array = []   # -HALF_WIDTH .. -8 m at RES
var _coarse_columns_r: PackedFloat64Array = []   # 8 m .. HALF_WIDTH at RES
var _pending: Array[int] = []
var _thread: Thread
var _thread_index := 0             ## the chunk the worker is on (while _thread is set)
var _thread_generation := 0        ## and the generation it was started in
var _generation := 0               ## goes up at every rebuild(): a chunk begun before one is dropped when it lands
const NOT_SCANNED := Vector3i(0x7fffffff, 0, 0)
var _parked := false          ## see park()
var _wait := true             ## the ground under the rider is built at once if it is missing (not in lay_first)
var _scanned := NOT_SCANNED        ## (the rider's chunk, behind_chunks, ahead_chunks) the wanted chunks were last listed for
var _props_loaded := false
var density_scale := 1.0                 # tree density multiplier (new chunks only)
var _pines: Array[Mesh] = []      # variants; MeshLib procedural pine as fallback
var _rocks: Array[Mesh] = []
var _dead_trees: Array[Mesh] = []
var _cover: Array[Mesh] = []       # grass, flowers, mushrooms near the trail
var _cover_scale: Array[Vector2] = []   # min/max scale per cover mesh (the kit's flowers are huge at 1.0)
var _dead_share := 0.04
var _tree_scale := ScenePreset.DEFAULT_TREE_SCALE
var _density_mult := 1.0            # preset factor: open desert scatters far fewer "trees"
var _material: Material
var behind_chunks := BEHIND         ## more in second person, which looks back down the trail
var _center := 0                    ## the chunk the rider is in
var ahead_chunks := AHEAD           ## more in first person, which sees further down the trail
var real_ground := false            ## the realistic look: real_ground shader and procedural flora
var flora: RealFlora                ## the realistic look's plants and rocks (replaces the props)
## Which biome where along the trail (realistic look). One segment for an
## ordinary ride; a route ride's looked-up scenery otherwise (R41).
var biome_map: BiomeMap
var floras: Dictionary = {}         ## biome id -> RealFlora
var grass: RealGrass                ## the realistic look's meadow, following the eye
var _grass_ids: Array[String] = []  ## the biomes it was given, in the order of the field's index
var _ground_materials: Dictionary = {}   ## "a_b" ground ids -> ShaderMaterial
var _ice_material: Material         ## frozen river / creek where a route's water is in winter
var _ice_creek_material: Material
var _far_ridged := FastNoiseLite.new()   ## the desert's jagged ranges, blended in by desert share
const GROUND_IDS := {"snow": 0, "grass": 1, "sand": 2, "desert": 3}


func _init(t: Trail) -> void:
	trail = t
	_noise.seed = 11
	_noise.frequency = 0.045
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_detail.seed = 12
	_detail.frequency = 0.25
	_drift.seed = 13
	_drift.frequency = 0.07
	_drift.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_far.seed = 14
	_far.frequency = 0.0035
	_far.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_far.fractal_octaves = 4
	_river_noise.seed = 15
	_river_noise.frequency = 0.004
	_river_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_lake_noise.seed = 16
	_lake_noise.frequency = 0.0025
	_lake_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_coast_noise.seed = 18
	_coast_noise.frequency = 0.0035
	_coast_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_coast_noise.fractal_octaves = 2
	_cove_noise.seed = 19
	_cove_noise.frequency = 0.011
	_cove_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_crag_noise.seed = 20
	_crag_noise.frequency = 0.045
	_crag_noise.fractal_octaves = 4
	var x := -8.0
	while x < 8.0 - 0.001:
		_fine_columns.append(x)
		x += 0.2 if absf(x) < 3.0 else 0.5
	_fine_columns.append(8.0)
	x = -HALF_WIDTH
	while x < -8.0 - 0.001:
		_coarse_columns_l.append(x)
		x += RES
	_coarse_columns_l.append(-8.0)
	x = 8.0
	while x < HALF_WIDTH - 0.001:
		_coarse_columns_r.append(x)
		x += RES
	_coarse_columns_r.append(HALF_WIDTH)
	_material = MeshLib.cel_material(true)
	_material.set_shader_parameter("speckle", true)
	_material.set_shader_parameter("smooth_lighting", true)


## The pixel looks' props (trees, rocks, ground cover). The realistic look has
## its own plants and never shows these, so they are loaded at the first update
## of a ride that does (main thread, before any chunk is built).
func _load_props() -> void:
	_props_loaded = true
	var preset := ScenePreset.get_preset(Palette.preset_id)
	var snow: bool = preset.prop_snow
	_dead_share = float(preset.dead_share)
	_density_mult = float(preset.get("tree_density", 1.0))
	if preset.has("tree_scale"):
		_tree_scale = Vector2(float(preset.tree_scale[0]), float(preset.tree_scale[1]))
	for n in preset.trees:
		var m := MeshLib.load_prop(ScenePreset.prop_path(n), snow)
		if m:
			_pines.append(m)
	for n in preset.rocks:
		var m := MeshLib.load_prop(ScenePreset.prop_path(n), snow)
		if m:
			_rocks.append(m)
	for n in preset.dead:
		var m := MeshLib.load_prop(ScenePreset.prop_path(n), false)
		if m:
			_dead_trees.append(m)
	for n in preset.cover:
		var m := MeshLib.load_prop(ScenePreset.prop_path(n), false)
		if m:
			_cover.append(m)
			if "Flower" in n or "Mushroom" in n:
				_cover_scale.append(Vector2(0.28, 0.45))
			elif "Grass" in n:
				_cover_scale.append(Vector2(0.45, 0.75))
			else:
				_cover_scale.append(Vector2(0.7, 1.1))
	if _pines.is_empty():
		_pines.append(MeshLib.pine())
	if _rocks.is_empty():
		_rocks.append(MeshLib.rock())


## The realistic look's ground: one shader for field, trail and rock, fed the
## distance from the trail centre through UV.x. Call before the first update.
func use_real_ground(kind: String, plants: RealFlora) -> void:
	real_ground = true
	flora = plants
	ahead_chunks = 16                 # built ~380 m out; trees dither in a little nearer
	# Woods stand on every slope in sight (flat pictures far off); ahead they end where the ground does.
	RealFlora.set_ranges(RealFlora.TREE_DETAIL_RANGE * float(RealQuality.get_value("range_mult")), 1000.0, ahead_chunks * CHUNK_LEN - CHUNK_LEN)
	var kind_water := str(plants.biome.get("water", ""))
	if kind_water == "sea":
		coast = true
		shore = SHORES[str(plants.biome.get("shore", "rocky"))]
		trail.sea_on = true
		trail.sea_low = float(shore.sea[0])
		trail.sea_more = float(shore.sea[1])
		kind_water = ""
	water = kind_water != ""
	if biome_map == null:
		biome_map = BiomeMap.single(plants.biome_id)
	floras.clear()
	for id in biome_map.ids():
		floras[id] = RealFlora.for_biome(id)
	if biome_map.segments.size() > 1:
		water = biome_map.any_water()
		kind_water = "river"
		for sgm in biome_map.segments:
			if sgm.water and sgm.id != "winter":
				kind_water = "river"
				break
			if sgm.water:
				kind_water = "ice"
	# First person sees far: carry the ground out to ~600 m either side, the
	# columns spreading out with distance (the hills there need no detail),
	# except across the river valley on the downhill side, kept at 3 m.
	var x := HALF_WIDTH
	var step := 4.0
	while x < 600.0:
		x += step
		step *= 1.22
		_coarse_columns_l.insert(0, -x)
	x = HALF_WIDTH
	step = 3.0
	while x < (680.0 if coast else 600.0):
		x += step
		if x > (300.0 if coast else 260.0) or not (water or coast):
			step *= 1.22
		_coarse_columns_r.append(x)
	if water:
		_make_water_materials(kind_water)
	var mat := ShaderMaterial.new()
	mat.shader = load("res://scene/real/real_ground.gdshader")
	mat.set_shader_parameter("ground_a", GROUND_IDS.get(kind, 0))
	mat.set_shader_parameter("ground_b", GROUND_IDS.get(kind, 0))
	# Desert: the far hills become jagged ranges (ridged noise, much taller), like the Catalinas over Tucson.
	far_relief = float(plants.biome.get("relief", far_relief))
	relief_from = float(plants.biome.get("relief_from", relief_from))
	hill_scale = float(plants.biome.get("hills", hill_scale))
	if plants.biome.has("relief") and biome_map.segments.size() == 1:
		_far.fractal_type = FastNoiseLite.FRACTAL_RIDGED
		_far.frequency = 0.0028
	_far_ridged.seed = _far.seed
	_far_ridged.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	_far_ridged.frequency = 0.0028
	mat.set_shader_parameter("trail_half_width", TRAIL_HALF_WIDTH)
	var fn := FastNoiseLite.new()
	fn.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	fn.fractal_octaves = 4
	fn.frequency = 0.01
	var tex := NoiseTexture2D.new()
	tex.width = 512
	tex.height = 512
	tex.seamless = true
	tex.noise = fn
	tex.generate_mipmaps = true
	var nrm := NoiseTexture2D.new()
	nrm.width = 512
	nrm.height = 512
	nrm.seamless = true
	nrm.as_normal_map = true
	nrm.bump_strength = 4.0
	nrm.noise = fn
	nrm.generate_mipmaps = true
	mat.set_shader_parameter("noise_tex", tex)
	mat.set_shader_parameter("noise_nrm", nrm)
	# Scanned materials (R43): each ground look coloured by the biome that has it (the rider's first).
	var looks := {GROUND_IDS.get(kind, 0): plants.biome_id}
	if coast:
		looks[GROUND_IDS.sand] = plants.biome_id      # the beaches
	for id in biome_map.ids():
		if not looks.has(_ground_of(id)):
			looks[_ground_of(id)] = id
	SurfaceTex.ground_material(mat, looks, plants.biome_id)
	SurfaceTex.far_woods(mat, plants.biome)   # woods on past the last trees

	_material = mat
	# The meadow follows the eye (RealGrass) instead of being built into each chunk.
	if grass == null and not OS.get_cmdline_user_args().has("nograss"):
		_grass_ids = biome_map.ids()
		grass = RealGrass.new(self, tex, _grass_ids)
		add_child(grass)


## For RealGrass: the ground at (x, z) as grass needs it. x: height with the
## trail's groove left out (the grass shader puts it back, exactly), y: signed metres
## from the trail's middle, z: how thick grass grows (0 none .. 1), w: which
## biome's grass (index into the ids RealGrass was given).
func grass_at(x: float, z: float) -> Vector4:
	var offset := x - trail.x_at(z)
	var h := height(x, z) - _groove(absf(offset))
	var id := flora.biome_id
	var index := 0
	if biome_map.segments.size() > 1:
		id = biome_map.owner(x, z).id
		index = maxi(_grass_ids.find(id), 0)
	var thick := float(RealFlora.BIOMES[id].grass_density)
	# A metre-wide grass sample can straddle a narrow lip. Thin across
	# the whole cut so no tufts float above the exposed rock.
	if offset < -2.0 and offset > -12.0 and _has_cuts(trail):
		thick *= 1.0 - _bare_ledge(offset, bluff(z))
	if water or coast:
		thick *= smoothstep(1.02, 1.3, water_depth_u(x, z))
	if coast and float(shore.dune) > 0.0:
		thick *= 1.0 - 0.9 * _coast_sand(x, z, h, trail)      # marram: thin on the bare sand
	return Vector4(h, clampf(offset, -60.0, 60.0), thick, float(index))


## For Wildlife (R44): what the land is like at (x, z), each 0..1: wood (how
## thick the trees stand), edge (woods close by but not here), open (grass or
## field), water (how near a river, lake or creek is), snow, plus wet (the spot
## itself is water) and biome (the biome id). Approximates the scatter: the
## same tree share and clump noise decide where trees stand.
func cover_at(x: float, z: float) -> Dictionary:
	var sg := biome_map.owner(x, z) if biome_map != null else {"id": flora.biome_id if flora else "summer", "trees": 1.0}
	var id: String = sg.id
	var lat := x - trail.x_at(z)
	var wood := _wood_at(x, z, lat, id, float(sg.get("trees", 1.0)))
	var near := 0.0
	for a in 4:
		var o := Vector2.from_angle(a * TAU / 4.0 + 0.4) * 28.0
		near = maxf(near, _wood_at(x + o.x, z + o.y, lat + o.x, id, float(sg.get("trees", 1.0))))
	var u := water_depth_u(x, z)
	var b: Dictionary = RealFlora.BIOMES.get(id, {})
	return {"wood": wood, "edge": near * (1.0 - wood), "open": (1.0 - wood) * clampf(float(b.get("grass_density", 1.0)) * 1.5, 0.3, 1.0),
		"water": 1.0 - smoothstep(1.0, 4.0, u), "wet": u < 1.15, "snow": 1.0 if str(b.get("ground", "")) == "snow" else 0.0, "biome": id}


## For Wildlife: open water near the trail at distance z (strip world: the
## river): Vector4(x, water level, z, 1), or w = 0 when there is none within reach.
func water_spot(x: float, z: float, reach: float) -> Vector4:
	if not water:
		return Vector4.ZERO
	var r := river(z)
	if r.w <= 0.0:
		return Vector4.ZERO
	var cx := trail.x_at(z) + r.x
	if absf(cx - x) > reach:
		return Vector4.ZERO
	return Vector4(cx, r.z, z, 1.0)


## How thick trees stand at (x, z), 0..1, by the scatter's own rule (RealFlora.scatter).
func _wood_at(x: float, z: float, lat: float, id: String, mult: float) -> float:
	var fl: RealFlora = floras.get(id, flora)
	if fl == null:
		return 0.0
	var share := float(fl.biome.get("trees", 0.0)) * mult
	var clump := smoothstep(0.25, 0.65, fl._clump.get_noise_2d(x, z) * 0.5 + 0.5)
	if absf(lat) <= HALF_WIDTH:
		return clampf(share * (1.25 if lat < 0.0 else 0.8 * float(fl.biome.get("seaward", 1.0))) * clump / 0.5, 0.0, 1.0)
	var stand := smoothstep(-0.25, 0.1, fl._wood.get_noise_2d(x, z)) * (0.35 + 0.65 * smoothstep(0.2, 0.5, fl._clump.get_noise_2d(x, z) * 0.5 + 0.5))
	return clampf(minf(mult, 1.3) * stand, 0.0, 1.0)


## The groomed groove with a small bank each side, by distance from the trail's middle.
static func _groove(ad: float) -> float:
	if ad < TRAIL_HALF_WIDTH:
		return -GROOVE_DEPTH * (1.0 - pow(ad / TRAIL_HALF_WIDTH, 2.0))
	if ad < TRAIL_HALF_WIDTH + BANK_WIDTH:
		return 0.09 * sin(PI * (ad - TRAIL_HALF_WIDTH) / BANK_WIDTH)
	return 0.0


## The river at distance z: x = centre's offset from the trail (downhill side),
## y = half width, z = water level, w = depth. It meanders 40-85 m out and
## widens into a lake where the noise says so and its datum runs nearly flat.
func river(z: float, t: Trail = trail) -> Vector4:
	var slope := absf(t.river_base(z + 40.0) - t.river_base(z - 40.0)) / 80.0
	var lake := smoothstep(0.0, 0.3, _lake_noise.get_noise_1d(z)) * (1.0 - smoothstep(0.009, 0.02, slope))
	var bend := 62.0 + 24.0 * _river_noise.get_noise_1d(z)
	if biome_map != null and biome_map.segments.size() > 1:
		bend += (1.0 - biome_map.water_at(z)) * 340.0      # no water here: the river swings away out of sight
	var half := 13.0 + 4.0 * _river_noise.get_noise_1d(z * 3.0 + 400.0) + lake * 60.0
	# It runs along the valley floor (_land bottoms out at its middle). The datum
	# keeps it from climbing with the trail up a hard block; the trail keeps it
	# down in the valley when an easy block runs downhill faster than the datum
	# may fall (it would stand in the air over the falling land).
	var x := bend + lake * 62.0
	var level := minf(t.river_base(z), t.h_at(z)) - 0.18 * (minf(x, VALLEY_FLOOR) - TRAIL_HALF_WIDTH) - 1.2
	return Vector4(x, half, level, 2.2 + lake * 4.0)


## How far a point is into the river, in half widths (< 1 is water); 99 without water.
func water_depth_u(x: float, z: float, t: Trail = trail) -> float:
	if coast:
		return _coast_u(x, z, t)
	if not water:
		return 99.0
	var r := river(z, t)
	return minf(absf(x - t.x_at(z) - r.x) / r.y, _creek_u(x, z, t))


## The water's own ground: the river bed dips under the level, banks climb
## back out at 30 %; the land is only ever lowered to meet them. r: the river
## at this distance (river()), d: the point's offset from the trail.
static func _carve_to(h: float, d: float, r: Vector4) -> float:
	var u := absf(d - r.x) / r.y
	if u > 8.0:
		return h
	var target := r.z - r.w * (1.0 - u * u) if u < 1.0 else r.z + (u - 1.0) * r.y * 0.3
	return minf(h, target)


## Terrain height at any point, side streams included (the trail itself dips
## into their gullies: the bridge carries the rider, see surface()).
func height(x: float, z: float, t: Trail = trail) -> float:
	var h := _land(x, z, t)
	if water:
		h = _carve_creek(h, x, z, t)
	return h


## What the rider rolls on: the ground, or a bridge's deck over a stream.
func surface(x: float, z: float, t: Trail = trail) -> float:
	var h := height(x, z, t)
	if water:
		var c := creek_near(z)
		if absf(z - c.x) < BRIDGE_HALF and absf(x - t.x_at(z)) < 1.6:
			h = maxf(h, t.h_at(z) + DECK_TOP)
	return h


## The side stream nearest distance z: x = where it crosses the trail, y = its
## skew (metres along the trail per metre sideways). Every CREEK_EVERY metres,
## jittered so they do not come like clockwork.
func creek_near(z: float) -> Vector2:
	var k0 := roundi((z - CREEK_FIRST) / CREEK_EVERY)
	var best := Vector2(INF, 0.0)
	for dk in 3:                      # (k0 - 1, k0, k0 + 1: asked for every height, so no list made for it)
		var k := k0 - 1 + dk
		if k < 0:
			continue
		var zc: float = CREEK_FIRST + k * CREEK_EVERY + (_hash(k) - 0.5) * 400.0 * minf(float(k), 1.0)
		if absf(z - zc) < absf(z - best.x):
			best = Vector2(zc, (_hash(k + 77) - 0.5) * 0.6)
	if biome_map != null and biome_map.segments.size() > 1 and biome_map.water_at(best.x) < 0.99:
		return Vector2(INF, 0.0)
	return best


static func _hash(k: int) -> float:
	return fposmod(sin(k * 127.1 + 311.7) * 43758.5453, 1.0)


## Where a stream runs at offset d from the trail (distance along the trail):
## straight under the bridge, winding further out.
func _creek_z(d: float, c: Vector2) -> float:
	var wind := sin(d * 0.07 + c.x) * 4.0 + _river_noise.get_noise_1d(d * 2.0 + c.x) * 5.0
	return c.x + c.y * d + wind * smoothstep(10.0, 30.0, absf(d))


## A stream's half width at offset d from the trail: narrow up the hill, 4.5 m
## under the bridge, a little wider by the time it meets the river.
func _creek_half(d: float) -> float:
	return lerpf(4.5, 1.6, clampf(-d / 50.0, 0.0, 1.0)) if d <= 0.0 else 4.5 + d * 0.02


## Where a stream ends: at the river's near edge.
func _creek_end(zc: float, t: Trail) -> float:
	var r := river(zc, t)
	return r.x - r.y * 0.8


## Short rock lips redistribute the descent. Each rise gives back the
## same height over a wider reach, leaving the pool and spring untouched.
static func _creek_steps(ad: float) -> float:
	if ad < 2.0 or ad > 24.0:
		return 0.0
	var lip := 5.6 if ad < 9.0 else (12.6 if ad < 16.5 else 20.5)
	var x := ad - lip
	return 0.72 * (smoothstep(-0.42, 0.42, x) - smoothstep(-3.0, 3.0, x))


## A stream's surface at offset d: it comes down the hillside, passes under the
## trail CREEK_CLEAR below it and drops to the river, never above the land.
func _creek_level(d: float, c: Vector2, t: Trail) -> float:
	var deck := t.h_at(c.x)
	var design: float
	if d <= 0.0:
		var ad := maxf(-d - 6.0, 0.0)      # a calm pool under the bridge, then up the hill
		var up := (ad - TRAIL_HALF_WIDTH) * 0.32 + pow(maxf(ad - 25.0, 0.0), 1.3) * 0.18
		up += _creek_steps(ad)
		if ad > 70.0:
			up = minf(up, 70.0 + (ad - 70.0) * 0.25)
		var hsc := hill_scale if biome_map == null or biome_map.segments.size() == 1 else biome_map.param(c.x, "hills", 1.0)
		design = deck - CREEK_CLEAR + maxf(up, 0.0) * hsc * 0.9
	else:
		var r := river(c.x, t)
		var end := _creek_end(c.x, t)
		design = lerpf(deck - CREEK_CLEAR, r.z + 0.05, clampf((d - 6.0) / (end - 6.0), 0.0, 1.0))
	var cz := _creek_z(d, c)
	return minf(design, _land(t.x_at(cz) + d, cz, t) - 0.5)


## River, side-stream, ice and bridge-timber materials (kind_water "ice" for a frozen world).
func _make_water_materials(kind_water: String) -> void:
	var wm := ShaderMaterial.new()
	wm.shader = load("res://scene/real/real_ice.gdshader" if kind_water == "ice" else "res://scene/real/real_water.gdshader")
	var wn := FastNoiseLite.new()
	wn.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	wn.fractal_octaves = 3
	wn.frequency = 0.02
	var wt := NoiseTexture2D.new()
	wt.width = 256
	wt.height = 256
	wt.seamless = true
	wt.as_normal_map = true
	wt.bump_strength = 6.0
	wt.noise = wn
	wt.generate_mipmaps = true
	wm.set_shader_parameter("ripples", wt)
	if flora.biome.has("water_tint"):
		wm.set_shader_parameter("deep", flora.biome.water_tint)
	_water_material = wm
	var cm: ShaderMaterial = wm.duplicate()
	cm.set_shader_parameter("flow_dir", Vector2(1.0, 0.0))
	cm.set_shader_parameter("rapids_on", true)
	_creek_material = cm
	# A route can have open water in one place and ice in another.
	var im: ShaderMaterial = wm.duplicate()
	im.shader = load("res://scene/real/real_ice.gdshader")
	_ice_material = im
	var icm: ShaderMaterial = im.duplicate()
	_ice_creek_material = icm
	var wood := ShaderMaterial.new()
	wood.shader = load("res://scene/real/real_wood.gdshader")
	wood.set_shader_parameter("snow", 1.0 if kind_water == "ice" else 0.0)
	SurfaceTex.wood(wood)
	_wood_material = wood


## Is the water frozen here? A winter stretch of a route (ice biome) or the
## winter preset itself.
func _frozen_at(z: float) -> bool:
	if biome_map == null or biome_map.segments.size() == 1 or _ice_material == null:
		return false
	return biome_map.segment_at(z).id == "winter"


## Gully of the side stream: bed under its surface, banks climbing at 60 %.
func _carve_creek(h: float, x: float, z: float, t: Trail) -> float:
	var c := creek_near(z)
	if absf(z - c.x) > 80.0:
		return h
	var d := x - t.x_at(z)
	if d < -75.0 or d > 160.0:
		return h
	var half := _creek_half(d)
	var s := absf(z - _creek_z(d, c))
	if s > half + 30.0:
		return h
	if d > 0.0 and d > _creek_end(c.x, t) + 4.0:
		return h
	var level := _creek_level(d, c, t)
	var u := s / half
	var target := level - CREEK_DEPTH * (1.0 - u * u) if u < 1.0 else level + (s - half) * 0.6
	target += maxf(-d - 48.0, 0.0) * 1.5      # the spring: the gully runs out up the hill
	return minf(h, target)


## How far a point is into a side stream, in half widths; 99 when not near one.
func _creek_u(x: float, z: float, t: Trail) -> float:
	var c := creek_near(z)
	if absf(z - c.x) > 80.0:
		return 99.0
	var d := x - t.x_at(z)
	if d < -50.0 or d > 160.0 or (d > 0.0 and d > _creek_end(c.x, t)):
		return 99.0
	return absf(z - _creek_z(d, c)) / _creek_half(d)


func _has_cuts(t: Trail) -> bool:
	return real_ground and not coast and not t is RouteTrail and (biome_map == null or biome_map.segments.size() == 1)


## Shared by the blade density field and the soil material (UV2.y).
static func _bare_ledge(offset: float, exposure: float) -> float:
	return smoothstep(0.08, 0.52, exposure) * smoothstep(2.0, 3.4, -offset) * smoothstep(0.0, 3.0, 12.0 + offset)


## Along-trail envelope of a rock cut. Vary its length and spacing without
## depending on chunk order. Keep the ends well inside each interval.
static func bluff(z: float) -> float:
	var block := roundf((z - 1070.0) / 820.0)
	var centre := 1070.0 + block * 820.0 + sin(block * 7.7) * 203.0
	return 1.0 - smoothstep(13.0, 58.0 + 17.0 * sin(block * 3.8), absf(z - centre))


## Land height before side streams: the trail's own height on the trail, rising
## into a hillside on the left and dropping away on the right, with noise.
func _land(x: float, z: float, t: Trail = trail) -> float:
	var tx := t.x_at(z)
	var d := x - tx
	var ad := absf(d)
	var base := t.h_at(z)
	var groove := _groove(ad)
	if ad <= TRAIL_HALF_WIDTH + BANK_WIDTH:
		# On the trail and its banks (the rider, the camera, the other riders):
		# everything below is multiplied by `off`, which is 0 here, the river is
		# 20 m off and the rock cuts start 2.4 m out. The answer without the noise.
		return base + groove
	var off := smoothstep(TRAIL_HALF_WIDTH + BANK_WIDTH, TRAIL_HALF_WIDTH + SHOULDER, ad)
	var rough_fade := smoothstep(SHOULDER, SHOULDER + 18.0, ad)
	var rough := (_noise.get_noise_2d(x, z) * 2.2 + _detail.get_noise_2d(x, z) * 0.12) * rough_fade
	var drifts := _drift.get_noise_2d(x, z) * 0.25 * smoothstep(TRAIL_HALF_WIDTH + BANK_WIDTH, SHOULDER, ad)
	base += groove + drifts
	var hillside := 0.0
	# The downhill side falls to the valley floor: the river's middle where it
	# runs here, else VALLEY_FLOOR out; past it the land climbs again, gently.
	var valley := VALLEY_FLOOR
	var rise := 0.0                   # (no river: the floor runs on flat, as it always has)
	var rv := Vector4.ZERO            # the river here, worked out once for the valley and the carving
	var has_river := d > 0.0 and water and not coast and (biome_map == null or biome_map.segments.size() == 1 or biome_map.water_at(z) > 0.0)
	if has_river:
		rv = river(z, t)
		valley = minf(rv.x, VALLEY_FLOOR)
		rise = VALLEY_RISE
	var down := -(minf(ad, valley) - TRAIL_HALF_WIDTH) * 0.18 + maxf(ad - valley, 0.0) * rise
	if d < 0.0:
		hillside = (ad - TRAIL_HALF_WIDTH) * 0.32 + pow(maxf(ad - 25.0, 0.0), 1.3) * 0.18   # uphill side
	else:
		hillside = down                                                                     # downhill side
	var hs := hill_scale
	var relief := far_relief
	var r_from := relief_from
	var ridged := 0.0
	if biome_map != null and biome_map.segments.size() > 1:
		hs = biome_map.param(z, "hills", 1.0)
		relief = biome_map.param(z, "relief", 70.0)
		r_from = biome_map.param(z, "relief_from", 70.0)
		ridged = biome_map.share_of(z, "desert")
	hillside *= hs
	if coast and d > 0.0:
		return _coast_land(x, z, d, base, off, rough, t)
	if ad > 70.0:
		# Beyond the near field: the downhill side levels into a valley floor, the
		# uphill side stops climbing at a ridge, and broad hills roll over both.
		var far := smoothstep(r_from, r_from + 190.0 + relief * 0.6, ad)
		if d < 0.0:
			hillside = minf(hillside, 70.0 + (ad - 70.0) * 0.25)
		else:
			hillside = down
		var fn := _far.get_noise_2d(x, z) * 0.5 + 0.5
		if ridged > 0.0:
			fn = lerpf(fn, _far_ridged.get_noise_2d(x, z) * 0.5 + 0.5, ridged)
		hillside += fn * relief * far
	# Two lips of exposed bedrock. The heel runs out into the hillside.
	# Use the same surface for the mesh, grass field and object placement.
	if d < -2.4 and ad < 23.0 and _has_cuts(t):
		var exposure := bluff(z)
		if exposure > 0.0:
			var seam := _crag_noise.get_noise_2d(x * 2.0, z * 2.0)
			var face := ad + seam * 1.45
			var ledges := 4.7 * smoothstep(3.0, 4.9, face) + 3.8 * smoothstep(5.9, 7.6, face)
			hillside += exposure * ledges * (0.95 + seam * 0.48) * (1.0 - smoothstep(9.0, 23.0, ad))
	var h := base + off * (rough + hillside)
	if has_river and d > 20.0:
		h = _carve_to(h, d, rv)
	return h


## The shore at distance z (coast): x = how far out from the trail the water's
## edge is, y = where the land's fall ends (the cliff's top or the back of the
## beach), z = that point's height over the sea, w = how much it is a beach (0
## a cliff). Headlands and coves come and go along the shore; the higher the
## trail rides over the sea, the further out the water is, so the land never
## falls steeper than about 1 in 2 before its cliff.
func shore_at(z: float, t: Trail = trail) -> Vector4:
	var sea := t.sea_at(z)
	var gap := t.h_at(z) - sea
	var head := smoothstep(-0.25, 0.3, _coast_noise.get_noise_1d(z) - float(shore.calm))
	var cove := _cove_noise.get_noise_1d(z)
	# A headland's cliff may stand higher than the trail: the land rises to its
	# top (a few metres at most), as a coast path climbs over a bluff.
	var cliff := minf(lerpf(0.4, float(shore.cliff), head) * (0.75 + 0.25 * cove), gap + 2.5)
	var beach := 1.0 - smoothstep(1.8, 4.5, cliff)
	var top := lerpf(maxf(cliff, 0.0), 1.5, beach)
	var width := lerpf(maxf(cliff * 0.28, 2.5), float(shore.width), beach)     # the cliff's face, or the beach
	var out := lerpf(float(shore.far), float(shore.near), head) + 14.0 * cove
	var edge := clampf(maxf(out - width, 12.0 + maxf(gap - top, 0.0) / 0.5), 12.0, 590.0)
	return Vector4(edge + width, edge, top, beach)


## The land from the trail down to the sea and the sea bed beyond (d > 0).
func _coast_land(x: float, z: float, d: float, base: float, off: float, rough: float, t: Trail) -> float:
	var sea := t.sea_at(z)
	var sh := shore_at(z, t)
	var top := sea + sh.z
	var crag := _crag_noise.get_noise_2d(x, z)
	if d <= sh.y:
		var u := clampf((d - 3.0) / maxf(sh.y - 3.0, 1.0), 0.0, 1.0)
		var fall := (top - t.h_at(z)) * pow(u, 1.6)
		var calm := 1.0 - smoothstep(sh.y - 14.0, sh.y - 1.0, d)
		return base + off * (rough * calm + fall + _dune(x, z, d, sh, t))
	var bed_top := sea - lerpf(1.6, 0.5, sh.w)
	if d < sh.x:
		var v := (d - sh.y) / maxf(sh.x - sh.y, 0.5)
		var cliff_h := top - (top - bed_top) * pow(smoothstep(0.0, 1.0, v), 0.75) + crag * minf(sh.z, 8.0) * 0.18 * (1.0 - sh.w)
		var beach_h := top - (top - bed_top) * v
		return lerpf(cliff_h, beach_h, sh.w)
	var w := d - sh.x
	var bed := maxf(bed_top - w * lerpf(0.2, float(shore.bed), sh.w), sea - 32.0)
	# Rocks off the headlands, some breaking the surface.
	var stack := _cove_noise.get_noise_2d(x * 2.2, z * 2.2) * 0.7 + crag * 0.3
	var rocks := smoothstep(0.22, 0.5, stack) * (5.0 + 9.0 * smoothstep(0.4, 0.7, stack)) * (1.0 - sh.w) * (1.0 - smoothstep(25.0, 110.0, w))
	return bed + rocks


## The dunes' height at a spot (over the land's plain fall to the beach):
## hummocks and slacks, and a ridge along the back of the beach, broken by
## blowouts. Never so high that they shut the sea off from the trail.
func _dune(x: float, z: float, d: float, sh: Vector4, t: Trail) -> float:
	var H := float(shore.dune)
	if H <= 0.0:
		return 0.0
	var room := maxf(t.h_at(z) - t.sea_at(z), 0.0)
	H = minf(H, room * 0.42)
	var humps := 1.0 - absf(_cove_noise.get_noise_2d(x * 2.6, z * 2.6)) * 2.2      # crests: where the noise crosses nought
	var ridge := exp(-pow((sh.y - 9.0 - d) / 7.0, 2.0)) * smoothstep(-0.35, 0.1, _cove_noise.get_noise_2d(900.0, z * 2.0))
	var field := smoothstep(10.0, 30.0, d) * (1.0 - smoothstep(sh.y - 22.0, sh.y - 6.0, d))
	return H * (maxf(humps, 0.0) * 0.6 * field + ridge * 0.75)


## For plants and grass (as water_depth_u): under 1 on the beach, the cliff
## face and in the sea, rising quickly inland of the cliff's top.
func _coast_u(x: float, z: float, t: Trail) -> float:
	var d := x - t.x_at(z)
	if d < 4.0:
		return 99.0
	var sh := shore_at(z, t)
	if d > sh.y + 0.5:
		return 0.6
	return lerpf(0.95, 3.0, clampf((sh.y - d) / 10.0, 0.0, 1.0)) if sh.y - d < 10.0 else 99.0


## How much of a coast vertex is sand: low ground by the sea.
func _coast_sand(x: float, z: float, h: float, t: Trail) -> float:
	var d := x - t.x_at(z)
	var dune := float(shore.dune) > 0.0
	var bare := (_cove_noise.get_noise_2d(x * 3.1 + 40.0, z * 3.1) * 0.9 + crag_soft(x, z) * 0.25) if dune else 0.0
	if d < 6.0:
		if not dune:
			return 0.0
		# Through the dunes the trail is sand, its verges patchy, the land behind grassed over.
		var by := lerpf(0.35, -0.25, smoothstep(1.5, 14.0, absf(d)))
		return maxf(1.0 - smoothstep(1.0, 2.2, absf(d)), smoothstep(0.0, 0.3, bare + by - 0.2))
	var sh := shore_at(z, t)
	var seaward := 1.0 - smoothstep(sh.x + 4.0, sh.x + 12.0, d)
	if sh.w > 0.99:
		seaward = 1.0              # off a beach the bed is sand all the way out
	var s := smoothstep(t.sea_at(z) + 3.2, t.sea_at(z) + 1.4, h) * seaward
	if dune:
		# Bare sand on the seaward dunes and in the blowouts, marram between.
		s = maxf(s, smoothstep(0.0, 0.3, bare + lerpf(0.0, 0.6, smoothstep(6.0, sh.y, d))))
	return s


func crag_soft(x: float, z: float) -> float:
	return _crag_noise.get_noise_2d(x * 4.0, z * 4.0)


## Drop every chunk so the next update regenerates them (after a density change).
func rebuild() -> void:
	for key in _chunks.keys():
		_chunks[key].queue_free()
	_chunks.clear()
	_pending.clear()
	_generation += 1                  # (the chunk the worker is on was begun with the old settings)
	_scanned = NOT_SCANNED


## Keep `chunks` of ground behind the rider, for a camera that sees it.
func look_back(chunks: int) -> void:
	behind_chunks = chunks
	_pending.clear()                  # update_around lists again what is wanted
	_scanned = NOT_SCANNED


## How far the trail must be laid before chunk `i` is built.
func _trail_need(i: int) -> float:
	# 2 (normals) + 80 (creek reach) + 57 (creek wander) + 40 (slope window) + margin
	return (i + 1) * CHUNK_LEN + 210.0 if water and far_water_reach else (i + 2) * CHUNK_LEN + 4.0


## Chunk `i` is within the kept reach of the rider's chunk.
func _wanted(i: int) -> bool:
	return i >= _center - behind_chunks and i <= _center + ahead_chunks


## In a gentle build (RideScene.gentle): the ground under the rider is asked of the worker
## too, a piece at a time, instead of waited for. Call until it says the ground is there.
func lay_first(z: float) -> bool:
	_wait = false
	update_around(z)
	_wait = true
	var center := int(floor(z / CHUNK_LEN))
	return _chunks.has(center) and _chunks.has(center + 1)


func update_around(z: float) -> void:
	var center := int(floor(z / CHUNK_LEN))
	_center = center
	if not real_ground and not _props_loaded:
		_load_props()
	# Called every frame; what is wanted only changes when the rider enters
	# another chunk (or the reach is changed, or everything was dropped).
	var scan := Vector3i(center, behind_chunks, ahead_chunks)
	if scan == _scanned:
		_pump()
		return
	_scanned = scan
	# Ground under and just ahead of the rider must exist this frame, even if
	# the worker is behind (fast-forward, first frame): build those in place.
	for i in [center, center + 1]:
		if _wait and not _chunks.has(i):
			_pending.erase(i)
			if _thread != null and _thread_index == i and _thread_generation == _generation:
				# The worker is part-way through this very chunk: wait for it rather
				# than build the whole chunk a second time here.
				var result: Dictionary = _thread.wait_to_finish()
				_thread = null
				_finish_chunk(result)
				continue
			trail.h_at(_trail_need(i))
			if coast:
				trail.sea_at((i + 2) * CHUNK_LEN + 4.0)
			_finish_chunk(_build_chunk_arrays(i, trail.snapshot()))
	# After a jump (Skip, fast-forward) the list still holds the old place's
	# chunks: nobody will see those, so they are not built.
	_pending.assign(_pending.filter(func(i: int) -> bool: return _wanted(i)))
	for i in range(center - behind_chunks, center + ahead_chunks + 1):
		if _thread != null and _thread_index == i and _thread_generation == _generation:
			continue                      # (the worker is on it: listed again it would be built twice)
		if not _chunks.has(i) and not _pending.has(i):
			_pending.append(i)
	for key in _chunks.keys():
		if key < center - behind_chunks or key > center + ahead_chunks:
			_chunks[key].queue_free()
			_chunks.erase(key)
	_pump()


## Chunk builds run on a worker thread one at a time; the main thread only
## turns finished arrays into meshes. Nearest chunks first.
func _pump() -> void:
	if _thread != null:
		if _thread.is_alive():
			return
		var result: Dictionary = _thread.wait_to_finish()
		_thread = null
		# (one begun before a jump is for a place the rider has left: put up, it
		# would stay until the rider next crosses into another chunk)
		if _thread_generation == _generation and _wanted(_thread_index):
			_finish_chunk(result)
	if _pending.is_empty():
		return
	_pending.sort_custom(func(a: int, b: int) -> bool: return absi(a - _center) < absi(b - _center))
	var index: int = _pending.pop_front()
	while _chunks.has(index):          # (built in place meanwhile)
		if _pending.is_empty():
			return
		index = _pending.pop_front()
	# Extend the real trail past this chunk on the main thread, then give the
	# worker a private snapshot so no array is shared across threads.
	trail.h_at(_trail_need(index))
	if coast:
		trail.sea_at((index + 2) * CHUNK_LEN + 4.0)
	var snap := trail.snapshot()
	_thread = Thread.new()
	_thread_index = index
	_thread_generation = _generation
	_thread.start(_build_chunk_arrays.bind(index, snap))


func _process(_delta: float) -> void:
	if _thread != null and not _thread.is_alive():
		_pump()


## Out of its world before that is freed, if its workers are still at something: they are
## not waited for (that could stop the game for most of a second), and it goes when they are done.
func park() -> void:
	var tree := get_tree()
	if tree == null or not _busy():
		return
	_parked = true
	hide()
	process_mode = Node.PROCESS_MODE_DISABLED
	get_parent().remove_child(self)
	tree.root.add_child(self)          # (in the tree: should the game be quit now, they are waited for)
	_parked = false
	while _busy():
		await tree.process_frame
	queue_free()


func _busy() -> bool:
	return _thread != null and _thread.is_alive()


func _exit_tree() -> void:
	if not _parked:
		_join()


## Wait for the workers.
func _join() -> void:
	if _thread != null:
		_thread.wait_to_finish()
		_thread = null


## Worker: all geometry and scatter math for one chunk, no scene-tree access.
func _build_chunk_arrays(index: int, t: Trail) -> Dictionary:
	var t0 := Time.get_ticks_usec()
	var z0 := index * CHUNK_LEN
	var out := {"index": index, "z0": z0}
	# Fine strip around the trail (0.2 m columns within 3 m, 0.5 m to 8 m; 0.5 m rows),
	# coarse field beyond (2 m grid). Heights are sampled once per grid vertex.
	var pair := _ground_pair(z0)
	out["ground_pair"] = pair
	out["fine"] = _grid_arrays(z0, _fine_columns, 0.5, t, pair)
	out["coarse_l"] = _grid_arrays(z0, _coarse_columns_l, RES, t, pair)
	out["coarse_r"] = _grid_arrays(z0, _coarse_columns_r, RES, t, pair)
	if flora:
		out["flora"] = _scatter_biomes(z0, t)
	if water:
		out["water"] = _water_arrays(z0, t)
		var c := creek_near(z0 + CHUNK_LEN * 0.5)
		if c.x >= z0 and c.x < z0 + CHUNK_LEN:
			var boulders := PackedVector3Array()
			if out.has("flora"):
				var cid: String = biome_map.segment_at(c.x).id
				if not out.flora.has(cid):
					out.flora[cid] = {}
				boulders = _creek_rocks(c, t, out.flora[cid], floras.get(cid, flora))
			out["creek"] = _creek_arrays(c, t, boulders)
			out["bridge"] = BridgeGen.build(c.x, BRIDGE_HALF, DECK_TOP, _creek_half(0.0), t, height)
	if out.has("flora"):
		out["shade"] = RealShade.blobs(out.flora, floras, flora)   # canopy and contact shade (R43)
		# Which plants go in which MultiMesh, worked out here so that putting the
		# chunk up (main thread, one frame) only has to make them.
		var bands := {}
		for id in out.flora:
			bands[id] = _flora_bands(out.flora[id], floras.get(id, flora), t)
		out["bands"] = bands
	else:
		out["scatter"] = _scatter_transforms(z0, t)      # the pixel looks' props (the realistic look never shows them)
	out["usec"] = Time.get_ticks_usec() - t0
	return out


## Plants for one chunk from every biome near it: {biome id: placed}. Across
## a blend each spot belongs to one side (BiomeMap.owner), so the two mix.
func _scatter_biomes(z0: float, t: Trail) -> Dictionary:
	var out := {}
	if biome_map.segments.size() == 1:
		out[biome_map.segments[0].id] = flora.scatter(z0, CHUNK_LEN, HALF_WIDTH, TRAIL_HALF_WIDTH + BANK_WIDTH, t, height, water_depth_u, Callable(), creek_near(z0).x if water else INF)
		return out
	var ids: Array[String] = []
	for zz in [z0, z0 + CHUNK_LEN * 0.5, z0 + CHUNK_LEN]:
		var w := biome_map.at(zz)
		for sg in [w.a, w.b]:
			if not ids.has(sg.id):
				ids.append(sg.id)
	var map := biome_map
	for id in ids:
		var own := func(x: float, z: float) -> Vector3:
			var sg := map.owner(x, z)
			var mix := 1.0 if sg.mix == "conifer" else (2.0 if sg.mix == "broad" else 0.0)
			return Vector3(1.0 if sg.id == id else 0.0, float(sg.trees), mix)
		out[id] = (floras[id] as RealFlora).scatter(z0, CHUNK_LEN, HALF_WIDTH, TRAIL_HALF_WIDTH + BANK_WIDTH, t, height, water_depth_u, own)
	return out


## The two ground looks a chunk blends between: Vector2i(a, b) ground ids.
func _ground_pair(z0: float) -> Vector2i:
	if coast and biome_map.segments.size() == 1:
		return Vector2i(_ground_of(flora.biome_id), GROUND_IDS.sand)
	if biome_map == null or biome_map.segments.size() == 1:
		return Vector2i(-1, -1)
	var a := _ground_of(biome_map.segment_at(z0 + CHUNK_LEN * 0.5).id)
	var b := a
	for zz in [z0 - 2.0, z0 + CHUNK_LEN * 0.5, z0 + CHUNK_LEN + 2.0]:
		var w := biome_map.at(zz)
		for sg in [w.a, w.b]:
			var g := _ground_of(sg.id)
			if g != a:
				b = g
	return Vector2i(a, b)


static func _ground_of(id: String) -> int:
	return GROUND_IDS.get(str(RealFlora.BIOMES.get(id, {}).get("ground", "grass")), 1)


## How much of ground look b a vertex at z shows (UV.y).
func _ground_b_share(z: float, pair: Vector2i) -> float:
	if pair.x == pair.y or pair.x < 0:
		return 0.0
	var w := biome_map.at(z)
	var share := 0.0
	if _ground_of(w.a.id) == pair.y:
		share += 1.0 - float(w.t)
	if _ground_of(w.b.id) == pair.y:
		share += float(w.t)
	return clampf(share, 0.0, 1.0)


func _chunk_ground_material(pair: Vector2i) -> Material:
	if pair.x < 0:
		return _material
	var key := "%d_%d" % [pair.x, pair.y]
	if not _ground_materials.has(key):
		var m: ShaderMaterial = _material.duplicate()
		m.set_shader_parameter("ground_a", pair.x)
		m.set_shader_parameter("ground_b", pair.y)
		_ground_materials[key] = m
	return _ground_materials[key]


## The river's surface for one chunk: a ribbon across its width (a little over,
## tucked under the banks), one row every 2 m. UV in metres: x across, y along.
func _water_arrays(z0: float, t: Trail) -> Dictionary:
	if biome_map != null and biome_map.segments.size() > 1 \
			and biome_map.water_at(z0) <= 0.0 and biome_map.water_at(z0 + CHUNK_LEN) <= 0.0:
		return {"verts": PackedVector3Array(), "norms": PackedVector3Array(), "uvs": PackedVector2Array(), "idx": PackedInt32Array()}
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	var idx := PackedInt32Array()
	var cols := 12
	var rows := int(CHUNK_LEN / 2.0)
	for i in rows + 1:
		var z := z0 + i * 2.0
		var rv := river(z, t)
		var cx := t.x_at(z) + rv.x
		for c in cols + 1:
			var s := lerpf(-1.12, 1.12, float(c) / cols)
			verts.append(Vector3(cx + s * rv.y, rv.z, z))
			norms.append(Vector3.UP)
			uvs.append(Vector2(s * rv.y, z))
	for i in rows:
		for c in cols:
			var a := i * (cols + 1) + c
			var b := a + cols + 1
			idx.append_array([a, a + 1, b, a + 1, b + 1, b])
	return {"verts": verts, "norms": norms, "uvs": uvs, "idx": idx}


## How steeply a stream drops at offset d (metres per metre).
func _creek_slope(d: float, c: Vector2, t: Trail) -> float:
	return absf(_creek_level(d + 1.5, c, t) - _creek_level(d - 1.5, c, t)) / 3.0


## Whitewater from a stream's steepness: none in the pool, full on the hillside.
static func _rapids(slope: float) -> float:
	return smoothstep(0.07, 0.22, slope)


## Bake wakes once on the chunk worker. The two arms split upstream of
## the stone and converge behind it. G holds foam, B the signed deflection
## encoded as 0..1. No per-pixel search or additional material per rock.
static func _wake(dx: float, across: float, radius: float) -> Vector2:
	var x := dx / radius
	var y := across / radius
	var reach := smoothstep(-1.6, -0.45, x) * (1.0 - smoothstep(0.45, 4.3, x))
	var arm := 0.87 - 0.55 * smoothstep(0.35, 3.2, x)
	var curl := 1.0 - smoothstep(0.06, 0.65, absf(absf(y) - arm))
	var turn := (1.0 - smoothstep(0.1, 1.65, absf(y))) * clampf(y * 2.0, -1.0, 1.0)
	return Vector2(reach * curl, turn * reach * (1.0 - 1.6 * smoothstep(0.0, 1.8, x)))


## The travelling texture uses distance across the channel and a running
## integral of inverse speed downstream. This keeps patterns continuous
## after hours of riding even though a cascade runs faster than a pool.
func _creek_arrays(c: Vector2, t: Trail, boulders := PackedVector3Array()) -> Dictionary:
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	var cols_c := PackedColorArray()
	var idx := PackedInt32Array()
	var cols := 24
	var d_end := _creek_end(c.x, t) + 1.0
	var rows := 0
	var d := -50.0
	var travel := 0.0
	var previous := d
	var active := PackedVector3Array()
	var aeration := 0.0
	while d <= d_end:
		var half := _creek_half(d) * 1.15
		var level := _creek_level(d, c, t)
		var centre := _creek_z(d, c)
		var slope := maxf(0.0, (_creek_level(d - 0.25, c, t) - _creek_level(d + 0.25, c, t)) * 2.0)
		var rap := smoothstep(0.055, 0.46, slope)
		var plunge := smoothstep(0.38, 1.05, slope)
		travel += (d - previous) / (1.0 + 3.0 * rap + 2.0 * plunge)
		# Carry froth a short way into the slower pool below a lip.
		aeration = maxf(plunge, aeration * exp(-(d - previous) / 1.35))
		var normal := Vector3(slope, 1.0, 0.0).normalized()
		active.clear()
		for rock in boulders:
			if d >= rock.x - 1.6 * rock.z - 0.54 and d <= rock.x + 4.3 * rock.z + 0.54:
				active.append(rock)
		for k in cols + 1:
			var s := lerpf(-half, half, float(k) / cols)
			var z := centre + s
			# Offset each crest along the current, tapering to zero at
			# either bank so the surface still meets the carved bed.
			var interior := 1.0 - smoothstep(0.52, 0.91, absf(s) / half)
			var stagger := 0.39 * sin(1.58 * s + 0.38 * d) + 0.14 * sin(4.7 * s - 0.26 * d)
			var shift := stagger * interior * smoothstep(6.0, 10.0, -d) * smoothstep(-34.0, -29.0, d)
			var foam := 0.0
			var turn := 0.0
			for rock in active:
				if absf(s - rock.y) < 1.65 * rock.z:
					var wake := _wake(d + shift - rock.x, s - rock.y, rock.z)
					foam = maxf(foam, wake.x)
					turn += wake.y
			verts.append(Vector3(t.x_at(z) + d + shift, level, z))
			norms.append(normal)
			uvs.append(Vector2(s, travel))
			foam = maxf(foam, 0.85 * aeration * (1.0 - plunge))
			cols_c.append(Color(rap, foam, clampf(0.5 + 0.5 * turn, 0.0, 1.0), plunge))
		rows += 1
		previous = d
		d += 0.25 if d >= -31.0 and d < 6.0 else (0.5 if d < 28.0 else 1.0)
	for i in rows - 1:
		for k in cols:
			var a := i * (cols + 1) + k
			var b := a + cols + 1
			idx.append_array([a, b, a + 1, a + 1, b, b + 1])
	return {"verts": verts, "norms": norms, "uvs": uvs, "colors": cols_c, "idx": idx}


## Boulders in a stream's bed and along its banks. Return the ones in
## the channel so the surface flows around those exact placements.
func _creek_rocks(c: Vector2, t: Trail, out: Dictionary, fl: RealFlora) -> PackedVector3Array:
	# Stream-space position and radius of the rocks that break the flow.
	var boulders := PackedVector3Array()
	var rng := RandomNumberGenerator.new()
	rng.seed = int(c.x) * 7 + 3
	# A few pockets of smaller, half-buried stones at the waterline.
	# Keep the channel boulders on their original random sequence.
	var bank := RandomNumberGenerator.new()
	bank.seed = hash(int(c.x) * 67 + 19)
	for i in 12:
		var side := 1.0 if i % 2 else -1.0
		var centre := bank.randf_range(-28.0, -4.0)
		for j in bank.randi_range(2, 4):
			var offset := centre + bank.randf_range(-1.25, 1.25)
			var z := _creek_z(offset, c) + side * (_creek_half(offset) + bank.randf_range(-0.45, 0.82))
			var x := t.x_at(z) + offset
			var r := bank.randf_range(0.21, 0.68)
			fl.add_rock(out, Vector3(x, height(x, z, t) - r * 0.24, z), r, bank)
	# Plant in small groups rooted above the water, leaving breaks
	# between clumps for exposed shingle. No new plant variants.
	for i in 16:
		var side := 1.0 if i % 2 else -1.0
		var centre := bank.randf_range(-29.0, -3.0)
		for j in bank.randi_range(2, 4):
			var offset := centre + bank.randf_range(-1.3, 1.3)
			var z := _creek_z(offset, c) + side * (_creek_half(offset) + bank.randf_range(0.7, 2.5))
			var x := t.x_at(z) + offset
			fl.add_riverside(out, Vector3(x, height(x, z, t) - 0.07, z), bank)
	# Set the spring back between slabs. The first row of water would
	# otherwise start with a straight lip across the foot of the hill.
	for i in 7:
		var offset := bank.randf_range(-49.5, -46.5)
		var z := _creek_z(offset, c) + (i - 3) * 0.77
		var x := t.x_at(z) + offset
		var radius := bank.randf_range(0.93, 1.82)
		var top := maxf(height(x, z, t), _creek_level(offset, c, t))
		fl.add_rock(out, Vector3(x, top - 0.12 * radius, z), radius, bank)
	# Stagger the crowns, leaving the middle of the falls visible. Small
	# bars of rounded stones straddle the waterline further downstream.
	for i in 6:
		var side := 1.0 if i % 2 else -1.0
		var offset := -10.0 - i * 4.7 + bank.randf_range(-1.5, 1.5)
		var z := _creek_z(offset, c) + side * (_creek_half(offset) + bank.randf_range(1.6, 3.2))
		var x := t.x_at(z) + offset
		fl.add_bank_tree(out, Vector3(x, height(x, z, t) - 0.17, z), side, bank)
	for i in 5:
		var side := 1.0 if i % 2 else -1.0
		var centre := -5.0 - i * 2.9
		for j in 18:
			var offset := centre + bank.randf_range(-1.8, 1.8)
			var z := _creek_z(offset, c) + side * (_creek_half(offset) + bank.randf_range(-0.63, 0.36))
			var x := t.x_at(z) + offset
			fl.add_shingle(out, Vector3(x, height(x, z, t), z), bank)
	var d := -46.0
	var end := _creek_end(c.x, t)
	while d < end:
		d += rng.randf_range(0.8, 1.8)
		if absf(d) < 2.0:
			continue                       # not right under the deck
		var rap := _rapids(_creek_slope(d, c, t))
		var half := _creek_half(d)
		var level := _creek_level(d, c, t)
		for n in 2:
			if rng.randf() > 0.06 + 0.55 * rap:
				continue
			var u := rng.randf_range(-0.95, 0.95)
			var z := _creek_z(d, c) + u * half
			var size := rng.randf_range(0.45, 0.9) + rap * rng.randf_range(0.0, 0.7)
			boulders.append(Vector3(d, u * half, size))
			var bed := level - CREEK_DEPTH * (1.0 - u * u)
			fl.add_rock(out, Vector3(t.x_at(z) + d, maxf(bed, level - size * 0.3), z), size, rng)
		if rng.randf() < 0.18:
			var side := 1.0 if rng.randf() < 0.5 else -1.0
			var z := _creek_z(d, c) + side * half * rng.randf_range(1.0, 1.3)
			var x := t.x_at(z) + d
			fl.add_rock(out, Vector3(x, height(x, z, t) - 0.1, z), rng.randf_range(0.5, 1.2), rng)
	return boulders


## Vertex/normal/colour arrays for a grid of columns (offsets from the trail centre) × rows.
func _grid_arrays(z0: float, cols: PackedFloat64Array, row: float, t: Trail, pair := Vector2i(-1, -1)) -> Dictionary:
	var nz := int(CHUNK_LEN / row)
	var ncols := cols.size()
	# Sample heights on a (nz+1) × ncols lattice, with one extra ring for normals.
	var hs := PackedFloat64Array()
	hs.resize((nz + 3) * (ncols + 2))
	var xs := PackedFloat64Array()
	xs.resize((nz + 3) * (ncols + 2))
	var fine := row < RES - 0.001
	for iz in nz + 3:
		var zz := z0 + (iz - 1) * row
		var cx := t.x_at(zz)
		for ic in ncols + 2:
			var col_off := cols[clampi(ic - 1, 0, ncols - 1)] + (-(RES) if ic == 0 else (RES if ic == ncols + 1 else 0.0))
			var xx := cx + col_off
			var hh := height(xx, zz, t)
			if fine and (ic == 1 or ic == ncols):
				# Seam with the coarse field: this edge must be the coarse mesh's
				# straight edge, so interpolate between the coarse rows bracketing zz
				# instead of sampling here (otherwise T-junction cracks show the sky).
				var zc0 := z0 + floorf((zz - z0) / RES) * RES
				var f := (zz - zc0) / RES
				var xa := t.x_at(zc0) + col_off
				var xb := t.x_at(zc0 + RES) + col_off
				xx = lerpf(xa, xb, f)
				hh = lerpf(height(xa, zc0, t), height(xb, zc0 + RES, t), f)
			xs[iz * (ncols + 2) + ic] = xx
			hs[iz * (ncols + 2) + ic] = hh
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()       # x: offset from the trail centre (the realistic ground uses it)
	var W := ncols + 2
	# The realistic shader reads position, normal and trail coordinates. Share
	# one vertex per grid sample instead of repeating them for every triangle.
	if real_ground:
		var wear := PackedVector2Array()
		var indices := PackedInt32Array()
		for iz in nz + 1:
			var zz := z0 + iz * row
			var centre := t.x_at(zz)
			var cut := bluff(zz) if _has_cuts(t) else 0.0
			var creek := creek_near(zz) if water else Vector2(INF, 0.0)
			var creek_end := _creek_end(creek.x, t) if absf(zz - creek.x) < 80.0 else -INF
			var bend := clampf(t.curvature_at(zz) * 35.0, -1.0, 1.0) if fine else 0.0
			var blend := _ground_b_share(zz, pair) if pair.x != pair.y else 0.0
			for ic in ncols:
				var v := (iz + 1) * W + ic + 1
				var p := Vector3(xs[v], hs[v], zz)
				var lat := p.x - centre
				if water and absf(lat) < 3.0 and p.y < t.h_at(zz) - 0.6:
					lat = 40.0
				var share := _coast_sand(p.x, zz, p.y, t) if coast and biome_map.segments.size() == 1 else blend
				verts.append(p)
				norms.append(_grid_normal(hs, xs, W, iz + 1, ic + 1, row))
				uvs.append(Vector2(lat, share))
				# UV2.y is positive on exposed ledges and negative on the
				# creek bed. Use the true offset even under the bridge.
				var d := p.x - centre
				var surface_mask := _bare_ledge(d, cut) if cut > 0.0 else 0.0
				if d >= -50.0 and d < creek_end:
					var bank := absf(zz - _creek_z(d, creek)) - _creek_half(d)
					var bed := 1.0 - smoothstep(-1.2, 2.1, bank)
					if bed > 0.0:
						surface_mask = -bed
				wear.append(Vector2(bend, surface_mask))
				if iz < nz and ic < ncols - 1:
					var a := iz * ncols + ic
					var b := a + ncols
					indices.append_array([a, a + 1, b + 1, a, b + 1, b])
		# Match the coarse edge's linear interpolation between its rows,
		# just as the position samples above do. Otherwise the wet bank
		# jumps at the boundary eight metres from the trail.
		if fine:
			var stride := roundi(RES / row)
			for iz in range(0, nz - stride + 1, stride):
				for edge: int in [0, ncols - 1]:
					var start := iz * ncols + edge
					for k in range(1, stride):
						wear[start + k * ncols].y = lerpf(wear[start].y, wear[start + stride * ncols].y, float(k) / stride)
		return {"verts": verts, "norms": norms, "uvs": uvs, "wear": wear, "indices": indices}
	for iz in range(1, nz + 1):
		for ic in range(1, ncols):
			var p00 := Vector3(xs[iz * W + ic], hs[iz * W + ic], z0 + (iz - 1) * row)
			var p10 := Vector3(xs[iz * W + ic + 1], hs[iz * W + ic + 1], z0 + (iz - 1) * row)
			var p01 := Vector3(xs[(iz + 1) * W + ic], hs[(iz + 1) * W + ic], z0 + iz * row)
			var p11 := Vector3(xs[(iz + 1) * W + ic + 1], hs[(iz + 1) * W + ic + 1], z0 + iz * row)
			var n00 := _grid_normal(hs, xs, W, iz, ic, row)
			var n10 := _grid_normal(hs, xs, W, iz, ic + 1, row)
			var n01 := _grid_normal(hs, xs, W, iz + 1, ic, row)
			var n11 := _grid_normal(hs, xs, W, iz + 1, ic + 1, row)
			# Per-vertex colours: zones (trail, bank, snow) blend across each triangle
			# instead of switching at polygon edges.
			var c00 := _color_for_slope(p00, n00, t)
			var c10 := _color_for_slope(p10, n10, t)
			var c01 := _color_for_slope(p01, n01, t)
			var c11 := _color_for_slope(p11, n11, t)
			# Clockwise front faces (see MeshLib.tri).
			for tri in [[p00, n00, c00, p10, n10, c10, p11, n11, c11], [p00, n00, c00, p11, n11, c11, p01, n01, c01]]:
				for k in [0, 6, 3]:
					verts.append(tri[k]); norms.append(tri[k + 1]); colors.append(tri[k + 2])
					uvs.append(Vector2(tri[k].x - t.x_at(tri[k].z), 0.0))
	return {"verts": verts, "norms": norms, "colors": colors, "uvs": uvs}


func _grid_normal(hs: PackedFloat64Array, xs: PackedFloat64Array, W: int, iz: int, ic: int, row: float) -> Vector3:
	var dx := xs[iz * W + ic + 1] - xs[iz * W + ic - 1]
	var dhx := hs[iz * W + ic + 1] - hs[iz * W + ic - 1]
	var dhz := hs[(iz + 1) * W + ic] - hs[(iz - 1) * W + ic]
	return Vector3(-dhx / maxf(dx, 0.01), 1.0, -dhz / (2.0 * row)).normalized()


func _color_for_slope(p: Vector3, n: Vector3, t: Trail) -> Color:
	var ad := absf(p.x - t.x_at(p.z))
	if ad < TRAIL_HALF_WIDTH * 0.6:
		return Palette.TRAIL_DARK
	if ad < TRAIL_HALF_WIDTH:
		return Palette.TRAIL
	if ad < TRAIL_HALF_WIDTH + BANK_WIDTH:
		return Palette.SNOW_SHADE
	if ad < TRAIL_HALF_WIDTH + BANK_WIDTH + 0.6:
		return Palette.SNOW_MID
	var slope := sqrt(maxf(1.0 - n.y * n.y, 0.0)) / maxf(n.y, 0.05)
	if slope > 1.3:
		return Palette.ROCK_DARK
	if slope > 0.95:
		return Palette.ROCK
	var d := _drift.get_noise_2d(p.x, p.z)
	var nn := _detail.get_noise_2d(p.x * 2.5, p.z * 2.5)
	if d > 0.32 or nn > 0.55:
		return Palette.SNOW_SHADE
	if d < -0.25:
		return Palette.SNOW_MID
	return Palette.SNOW


func _scatter_transforms(z0: float, t: Trail) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(int(z0))
	var pines: Array = []
	var rocks: Array = []
	var dead: Array = []
	var cover: Array = []
	for i in _cover.size():
		cover.append([] as Array[Transform3D])
	for i in _pines.size():
		pines.append([] as Array[Transform3D])
	for i in _rocks.size():
		rocks.append([] as Array[Transform3D])
	for i in _dead_trees.size():
		dead.append([] as Array[Transform3D])
	var samples := int(140 * maxf(density_scale, 1.0))
	for i in samples:
		var z := z0 + rng.randf() * CHUNK_LEN
		var lateral := rng.randf_range(-HALF_WIDTH, HALF_WIDTH)
		var x := t.x_at(z) + lateral
		var ad := absf(lateral)
		if ad < TRAIL_HALF_WIDTH + 1.0:
			continue
		var y := height(x, z, t)
		var dzx := height(x + 0.5, z, t) - height(x - 0.5, z, t)
		var dzz := height(x, z + 0.5, t) - height(x, z - 0.5, t)
		var slope := sqrt(dzx * dzx + dzz * dzz)
		var basis := Basis(Vector3.UP, rng.randf() * TAU)
		# Ground cover hugs the trail edges where the rider sees it.
		if not _cover.is_empty() and ad < 6.0 and slope < 0.9 and rng.randf() < 0.45 * minf(density_scale, 1.0):
			var ci := rng.randi() % cover.size()
			var sc: Vector2 = _cover_scale[ci]
			cover[ci].append(Transform3D(basis.scaled(Vector3.ONE * rng.randf_range(sc.x, sc.y)), Vector3(x, y - 0.02, z)))
			continue
		if slope > 0.9:
			if rng.randf() < 0.3:
				rocks[rng.randi() % rocks.size()].append(Transform3D(basis.scaled(Vector3.ONE * rng.randf_range(0.6, 1.4)), Vector3(x, y - 0.1, z)))
		elif ad > 3.0:
			var density := (0.55 if lateral < 0.0 else 0.35) * minf(density_scale, 1.0) * _density_mult
			var r := rng.randf()
			if r < density:
				pines[rng.randi() % pines.size()].append(Transform3D(basis.scaled(Vector3.ONE * rng.randf_range(_tree_scale.x, _tree_scale.y)), Vector3(x, y - 0.05, z)))
			elif r < density + _dead_share and not dead.is_empty():
				dead[rng.randi() % dead.size()].append(Transform3D(basis.scaled(Vector3.ONE * rng.randf_range(0.5, 0.8)), Vector3(x, y - 0.05, z)))
	return {"pines": pines, "rocks": rocks, "dead": dead, "cover": cover}


## Main thread: turn worker output into nodes.
func _finish_chunk(r: Dictionary) -> void:
	var index: int = r.index
	if _chunks.has(index):
		return
	var root := Node3D.new()
	root.name = "Chunk%d" % index
	for key in ["fine", "coarse_l", "coarse_r"]:
		var g: Dictionary = r[key]
		if g.verts.is_empty():
			continue
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = g.verts
		arrays[Mesh.ARRAY_NORMAL] = g.norms
		if g.has("indices"):
			arrays[Mesh.ARRAY_INDEX] = g.indices
			arrays[Mesh.ARRAY_TEX_UV2] = g.wear
		else:
			arrays[Mesh.ARRAY_COLOR] = g.colors
		arrays[Mesh.ARRAY_TEX_UV] = g.uvs
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.material_override = _chunk_ground_material(r.get("ground_pair", Vector2i(-1, -1)))
		root.add_child(mi)
	if r.has("water") and not (r.water as Dictionary).verts.is_empty():
		var wa := []
		wa.resize(Mesh.ARRAY_MAX)
		wa[Mesh.ARRAY_VERTEX] = r.water.verts
		wa[Mesh.ARRAY_NORMAL] = r.water.norms
		wa[Mesh.ARRAY_TEX_UV] = r.water.uvs
		wa[Mesh.ARRAY_INDEX] = r.water.idx
		var wmesh := ArrayMesh.new()
		wmesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, wa)
		var wmi := MeshInstance3D.new()
		wmi.mesh = wmesh
		wmi.material_override = _ice_material if _frozen_at(float(r.z0) + CHUNK_LEN * 0.5) else _water_material
		wmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(wmi)
	if r.has("creek"):
		var ca := []
		ca.resize(Mesh.ARRAY_MAX)
		ca[Mesh.ARRAY_VERTEX] = r.creek.verts
		ca[Mesh.ARRAY_NORMAL] = r.creek.norms
		ca[Mesh.ARRAY_TEX_UV] = r.creek.uvs
		ca[Mesh.ARRAY_COLOR] = r.creek.colors
		ca[Mesh.ARRAY_INDEX] = r.creek.idx
		var cmesh := ArrayMesh.new()
		cmesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, ca)
		var cmi := MeshInstance3D.new()
		cmi.mesh = cmesh
		cmi.material_override = _ice_creek_material if _frozen_at(float(r.z0) + CHUNK_LEN * 0.5) else _creek_material
		cmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(cmi)
	if r.has("bridge"):
		var bmi := MeshInstance3D.new()
		bmi.mesh = BridgeGen.mesh(r.bridge)
		bmi.material_override = _wood_material
		root.add_child(bmi)
	if OS.is_debug_build() and r.usec > 60000:
		print("[terrain] chunk %d built in %d ms (worker)" % [index, r.usec / 1000])
	if r.has("flora"):
		for id in r.flora:
			_add_flora(root, r.flora[id], r.bands[id], floras.get(id, flora))
		root.add_child(RealShade.holder("c%d" % index, r.shade))
		add_child(root)
		_chunks[index] = root
		return
	var sc: Dictionary = r.scatter
	for i in _pines.size():
		_add_multimesh(root, _pines[i], sc.pines[i])
	for i in _rocks.size():
		_add_multimesh(root, _rocks[i], sc.rocks[i])
	for i in _dead_trees.size():
		_add_multimesh(root, _dead_trees[i], sc.dead[i])
	for i in _cover.size():
		_add_multimesh(root, _cover[i], sc.cover[i])
	add_child(root)
	_chunks[index] = root


## The realistic look's plants for one chunk. Each plant variant's instances
## are split into sideways bands (BAND_WIDTH) with a MultiMesh per band, sitting
## at the band's middle, so visibility ranges cull it tightly; each plant's
## own fade and the handover between its versions happen per plant in the
## shaders. Trees beyond REAL_BANDS never come near the rider: they are flat
## pictures only, every variant in one MultiMesh.
const REAL_BANDS := 3

## Worker: one biome's plants of a chunk sorted into their MultiMeshes:
## {bands: [[variant, its instances' indices, their middle, the band]],
## pictures: the far trees' [transforms, custom data] for the real bands, the
## uphill side and the downhill side}.
func _flora_bands(placed: Dictionary, fl: RealFlora, t: Trail) -> Dictionary:
	var pictures := [[[] as Array[Transform3D], [] as Array[Color]], [[] as Array[Transform3D], [] as Array[Color]], [[] as Array[Transform3D], [] as Array[Color]]]
	var out: Array = []
	for mi in placed:
		var xfs: Array[Transform3D] = placed[mi][0]
		var tints: Array[Color] = placed[mi][1]
		var tree := fl.picture_mesh != null and fl.picture_rows.has(mi)
		var bands: Dictionary = {}
		for i in xfs.size():
			var o := xfs[i].origin
			var band := int(floor((o.x - t.x_at(o.z)) / BAND_WIDTH))
			var real := band >= -REAL_BANDS and band < REAL_BANDS
			if tree:
				var dst: Array = pictures[0 if real else (1 if band < 0 else 2)]
				var c := tints[i]
				c.a = float(fl.picture_rows[mi]) + 1.0
				dst[0].append(xfs[i])
				dst[1].append(c)
				if not real:
					continue
			if band == -1 and not fl.mid_meshes.has(mi):
				band = 0        # small plants keep close to the trail: its two sides share a MultiMesh (half the draws)
			if not bands.has(band):
				bands[band] = []
			bands[band].append(i)
		for band in bands:
			var idx: Array = bands[band]
			var mid := Vector3.ZERO
			for i in idx:
				mid += xfs[i].origin
			mid /= float(idx.size())
			out.append([mi, idx, mid, band])
	return {"bands": out, "pictures": pictures}


## Main thread: the MultiMeshes for one biome's plants of a chunk, as _flora_bands sorted them.
func _add_flora(root: Node3D, placed: Dictionary, sorted: Dictionary, fl: RealFlora) -> void:
	for b: Array in sorted.bands:
		var mi: int = b[0]
		var band: int = b[3]
		_flora_band(root, mi, placed[mi][0], placed[mi][1], b[1], b[2], fl, band == -1 or band == 0, band >= -2 and band <= 1)
	for k in 3:
		_picture_band(root, sorted.pictures[k][0], sorted.pictures[k][1], fl, k == 0)


## Visibility ranges apply to a whole MultiMesh, but wind.gdshaderinc
## fades each plant by distance to its own foot. Allow for both the group
## origin and the centre of its transformed bounds, plus a metre for motion.
## Compute on setup so we never have to read the GPU's MultiMesh bounds.
static func _plant_pad(mesh: Mesh, xfs: Array[Transform3D], idx: Array, mid: Vector3) -> float:
	var local := mesh.get_aabb()
	var box := xfs[idx[0]] * local
	for k in range(1, idx.size()):
		box = box.merge(xfs[idx[k]] * local)
	var centre := box.get_center()
	var radius_sq := 0.0
	for i in idx:
		var foot := xfs[i].origin
		radius_sq = maxf(radius_sq, maxf(centre.distance_squared_to(foot), mid.distance_squared_to(foot)))
	return sqrt(radius_sq) + 1.0


## One plant variant's instances around `mid`. close: they can come within
## reach of the rider (a tree's close-up version is only made then; small
## plants only cast shadows then).
func _flora_band(root: Node3D, mi: int, xfs: Array[Transform3D], tints: Array[Color], idx: Array, mid: Vector3, fl: RealFlora, close: bool, shade_reach := true) -> void:
	if fl.mid_meshes.has(mi):
		var pictured := fl.picture_mesh != null
		var pad := _plant_pad(fl.mid_meshes[mi], xfs, idx, mid)
		var hand := RealFlora.detail_range + RealFlora.TREE_FADE * 0.5 + pad
		var middle := _band_instance(fl.mid_meshes[mi], xfs, tints, idx, mid)
		middle.visibility_range_begin = maxf(RealFlora.near_range() - RealFlora.NEAR_FADE * 0.5 - pad, 0.0)
		middle.visibility_range_end = hand if pictured else RealFlora.TREE_FAR + pad
		middle.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		middle.add_to_group("veg_mid")
		root.add_child(middle)
		# Near the rider the sun's shadow comes from the middle version (soft shadows
		# hide the difference from the close-up), solid, never dithered by distance
		# until the picture's shadow takes over (_picture_band).
		if shade_reach:
			var shade := _band_instance(fl.shade_meshes[mi], xfs, tints, idx, mid, middle.multimesh)
			shade.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
			shade.visibility_range_end = (RealFlora.SHADE_RANGE + RealFlora.SHADE_FADE * 0.5 if pictured else 140.0) + _plant_pad(fl.shade_meshes[mi], xfs, idx, mid)
			shade.add_to_group("veg_shade")
			root.add_child(shade)
		if close:
			var near := _band_instance(fl.meshes[mi], xfs, tints, idx, mid, middle.multimesh)
			near.visibility_range_end = RealFlora.near_range() + RealFlora.NEAR_FADE * 0.5 + _plant_pad(fl.meshes[mi], xfs, idx, mid)
			near.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			near.add_to_group("veg_near")
			root.add_child(near)
		return
	# A small plant: the versions RealFlora lists for it (its close-up, a cheap
	# distant one, that one again as shadow caster), each over its own range.
	var shared: Dictionary = {}        # mesh -> its MultiMesh here (the shadow caster reuses the cheap version's)
	var pads: Dictionary = {}          # mesh -> its pad (worked out once for the versions that share it)
	var filled: MultiMesh = null       # the first one made: the others hold the same instances
	for v: Dictionary in fl.small_versions(mi, close):
		var mesh: Mesh = v.mesh
		if not shared.has(mesh):
			shared[mesh] = _band_multimesh(mesh, xfs, tints, idx, mid, filled)
			pads[mesh] = _plant_pad(mesh, xfs, idx, mid)
			if filled == null:
				filled = shared[mesh]
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = shared[mesh]
		mmi.position = mid
		var pad: float = pads[mesh]
		mmi.visibility_range_begin = maxf(float(v.begin) - pad, 0.0)
		mmi.visibility_range_end = float(v.end) + pad
		mmi.cast_shadow = int(v.cast)
		if v.material != null:
			mmi.material_override = v.material
		mmi.add_to_group("veg_small")
		root.add_child(mmi)


## Far trees as flat pictures: every variant in one MultiMesh (the row of the
## picture atlas rides in each instance's custom data).
func _picture_band(root: Node3D, xfs: Array[Transform3D], customs: Array[Color], fl: RealFlora, shadows: bool) -> void:
	if xfs.is_empty():
		return
	var mid := Vector3.ZERO
	var lo := Vector3(INF, INF, INF)
	var hi := -lo
	for xf in xfs:
		mid += xf.origin
		lo = lo.min(xf.origin)
		hi = hi.max(xf.origin)
	mid /= float(xfs.size())
	var mmi := _band_instance(fl.picture_mesh, xfs, customs, range(xfs.size()), mid)
	# The cards are placed in the shader: say how far they can reach.
	mmi.custom_aabb = AABB(lo - mid - Vector3(12.0, 3.0, 12.0), hi - lo + Vector3(24.0, 28.0, 24.0))
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.add_to_group("veg_picture")
	root.add_child(mmi)
	if shadows:
		# Their shadows: the same cards again, which face the sun in its shadow pass.
		# The two meshes are one card with two materials (RealFlora._bake_pictures),
		# so the shadows draw the pictures' own MultiMesh with the shadow material.
		var shade := MultiMeshInstance3D.new()
		shade.multimesh = mmi.multimesh
		shade.position = mid
		shade.material_override = fl.picture_shade_mesh.surface_get_material(0)
		shade.custom_aabb = mmi.custom_aabb
		shade.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		shade.add_to_group("veg_picture_shade")
		root.add_child(shade)


func _band_instance(mesh: Mesh, xfs: Array[Transform3D], tints: Array[Color], idx: Array, mid: Vector3, like: MultiMesh = null) -> MultiMeshInstance3D:
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = _band_multimesh(mesh, xfs, tints, idx, mid, like)
	mmi.position = mid
	return mmi


## like: a MultiMesh already filled with these same instances about the same
## middle (another version of the plant): its data is copied over whole, in
## place of two calls a plant.
func _band_multimesh(mesh: Mesh, xfs: Array[Transform3D], tints: Array[Color], idx: Array, mid: Vector3, like: MultiMesh = null) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = idx.size()
	if like != null and like.instance_count == idx.size():
		var data := like.buffer
		if data.size() == idx.size() * 16:     # 12 floats of transform + 4 of custom data (nothing comes back without a renderer)
			mm.buffer = data
			return mm
	for k in idx.size():
		var xf := xfs[idx[k]]
		xf.origin -= mid
		mm.set_instance_transform(k, xf)
		mm.set_instance_custom_data(k, tints[idx[k]])
	return mm


func _add_multimesh(root: Node3D, mesh: Mesh, transforms: Array[Transform3D]) -> void:
	if transforms.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = transforms.size()
	for i in transforms.size():
		mm.set_instance_transform(i, transforms[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	# Procedural meshes carry vertex colours and share the vertex-colour material;
	# imported props have per-surface palette materials baked into the mesh.
	if mesh is ArrayMesh and mesh.surface_get_material(0) == null:
		mmi.material_override = _material
	root.add_child(mmi)
