class_name BiomeMap
extends RefCounted
## Which biome the realistic look shows at each point along the trail (R41).
## An ordinary ride has one segment; a route ride has the looked-up scenery,
## shifted to trail distance. Neighbouring biomes blend over BLEND metres:
## plants are dithered between them, the ground shader mixes its two looks,
## hills, river and creeks fade in and out.

const BLEND := 150.0

var segments: Array[Dictionary] = []   ## {from, to, id, trees, water, mix} in trail z, in order


static func single(id: String) -> BiomeMap:
	var m := BiomeMap.new()
	var water := str(RealFlora.BIOMES.get(id, {}).get("water", "")) != ""
	m.segments.append({"from": -INF, "to": INF, "id": id, "trees": 1.0, "water": water, "mix": ""})
	return m


## A route's scenery, its metre 0 at trail z = start. The first segment reaches
## back to the trail's start and the last runs on past the route's end.
static func for_route(route: Route, start: float) -> BiomeMap:
	if route.biomes.is_empty():
		return single(route.main_biome())
	var m := BiomeMap.new()
	for b in route.biomes:
		m.segments.append({"from": float(b.from) + start, "to": float(b.to) + start, "id": str(b.id),
			"trees": float(b.get("trees", 1.0)), "water": bool(b.get("water", false)), "mix": str(b.get("mix", ""))})
	m.segments[0].from = -INF
	m.segments[-1].to = INF
	return m


func ids() -> Array[String]:
	var out: Array[String] = []
	for s in segments:
		if not out.has(s.id):
			out.append(s.id)
	return out


func any_water() -> bool:
	for s in segments:
		if s.water:
			return true
	return false


func _index(z: float) -> int:
	var lo := 0
	var hi := segments.size() - 1
	while lo < hi:
		var mid := (lo + hi) >> 1
		if z < float(segments[mid].to):
			hi = mid
		else:
			lo = mid + 1
	return lo


func segment_at(z: float) -> Dictionary:
	return segments[_index(z)]


## {a, b, t}: the segment at z and the neighbour it is blending with; t is
## b's share, rising to 0.5 at the boundary (past it, a and b swap).
func at(z: float) -> Dictionary:
	var i := _index(z)
	var j := _other(i, z)
	return {"a": segments[i], "b": segments[j], "t": _share(i, j, z)}


## The neighbour segment i is blending with at z (i itself clear of its ends).
## With _share, what at() gives without making a Dictionary: the terrain asks
## for every height it samples (no state kept here: its workers ask at once).
func _other(i: int, z: float) -> int:
	var half := BLEND * 0.5
	if i + 1 < segments.size() and z > float(segments[i].to) - half:
		return i + 1
	if i > 0 and z < float(segments[i].from) + half:
		return i - 1
	return i


## Segment j's share at z, in segment i (at()'s t).
func _share(i: int, j: int, z: float) -> float:
	var half := BLEND * 0.5
	if j > i:
		return smoothstep(-half, half, z - float(segments[i].to))
	if j < i:
		return 1.0 - smoothstep(-half, half, z - float(segments[i].from))
	return 0.0


## The segment a plant at (x, z) belongs to: across a blend, a stable random
## share goes to each side, so woods thin out into fields rather than ending.
func owner(x: float, z: float) -> Dictionary:
	var i := _index(z)
	var j := _other(i, z)
	var t := _share(i, j, z)
	if t <= 0.0:
		return segments[i]
	var h := fposmod(sin(x * 12.9898 + z * 78.233) * 43758.5453, 1.0)
	return segments[j] if h < t else segments[i]


## A blended number from the biomes' own tables (hills, relief…).
func param(z: float, key: String, fallback: float) -> float:
	var i := _index(z)
	var j := _other(i, z)
	var va := float(RealFlora.BIOMES.get(segments[i].id, {}).get(key, fallback))
	var t := _share(i, j, z)
	if t <= 0.0:
		return va
	var vb := float(RealFlora.BIOMES.get(segments[j].id, {}).get(key, fallback))
	return lerpf(va, vb, t)


## 0..1: how much river and creek this stretch has (fading across a blend).
func water_at(z: float) -> float:
	var i := _index(z)
	var j := _other(i, z)
	var wa := 1.0 if segments[i].water else 0.0
	var wb := 1.0 if segments[j].water else 0.0
	return lerpf(wa, wb, _share(i, j, z))


## 0..1: how desert-like z is (its ridged ranges).
func share_of(z: float, id: String) -> float:
	var i := _index(z)
	var j := _other(i, z)
	var sa := 1.0 if segments[i].id == id else 0.0
	var sb := 1.0 if segments[j].id == id else 0.0
	return lerpf(sa, sb, _share(i, j, z))
