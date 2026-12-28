class_name Bunch
extends RefCounted
## Room for everyone in a group on a narrow trail (R52): who rides on which side,
## and how far along they are drawn so nobody is inside anyone else. Only the
## picture: gaps in the list are the true ones. We (id US) are drawn exactly
## where we are; the others make way.

const US := 0
const LANE := 0.4                ## metres to the side of the trail's middle, for the others
const ASIDE := 0.36              ## and for us
const SPACE := 2.1               ## metres from one bike to the next on the same side
const BESIDE := 6.0              ## with nobody this near we ride in the middle
const CLOSING := 5.0             ## a rider this near on our side is one to change sides for
const BETTER := 1.0              ## metres more room it takes to change sides

var spots := {}                  ## id -> {side: 1 left (+X) or -1 right, aside, shift: metres}


## at: id -> metres along the trail, US among them.
func step(at: Dictionary, delta: float) -> void:
	for id in spots.keys():
		if not at.has(id):
			spots.erase(id)
	var fresh: Array = []
	for id: int in at:
		if not spots.has(id):
			spots[id] = {"side": 1 if id % 2 == 0 else -1, "aside": 0.0, "shift": 0.0}
			fresh.append(id)
	for id: int in at:
		var s: Dictionary = spots[id]
		var here := _room(id, s.side, at)
		if here < CLOSING and _room(id, -s.side, at) > here + BETTER:
			s.side = -s.side
	var shifts := _shifts(at, 1)
	shifts.merge(_shifts(at, -1))
	var company := minf(_room(US, 1, at), _room(US, -1, at)) < BESIDE
	for id: int in at:
		var s: Dictionary = spots[id]
		var aside: float = s.side * (LANE if id != US else ASIDE if company else 0.0)
		var k := 1.0 if fresh.has(id) and id != US else 1.0 - exp(-1.6 * delta)
		s.aside = lerpf(s.aside, aside, k)
		s.shift = lerpf(s.shift, shifts[id], k)


func aside(id: int) -> float:
	return spots[id].aside if spots.has(id) else 0.0


func shift(id: int) -> float:
	return spots[id].shift if spots.has(id) else 0.0


## Metres to the nearest other on that side.
func _room(id: int, side: int, at: Dictionary) -> float:
	var best := INF
	for o: int in at:
		if o != id and spots[o].side == side:
			best = minf(best, absf(at[o] - at[id]))
	return best


## How far to move each on one side so all are SPACE apart, moving them as little as possible.
func _shifts(at: Dictionary, side: int) -> Dictionary:
	var row: Array = at.keys().filter(func(id: int) -> bool: return spots[id].side == side)
	row.sort_custom(func(a: int, b: int) -> bool: return at[a] < at[b] or (at[a] == at[b] and a < b))
	# Less SPACE for each place in the row, "far enough apart" is "in order": neighbours
	# out of order share their average (isotonic regression).
	var blocks: Array = []       # [sum, count]
	for i in row.size():
		blocks.append([at[row[i]] - i * SPACE, 1])
		while blocks.size() > 1 and blocks[-1][0] / blocks[-1][1] < blocks[-2][0] / blocks[-2][1]:
			var last: Array = blocks.pop_back()
			blocks[-1][0] += last[0]
			blocks[-1][1] += last[1]
	var out := {}
	var us := row.find(US)
	var ours: float = at[US] - us * SPACE if us >= 0 else 0.0
	var i := 0
	for b: Array in blocks:
		for n in int(b[1]):
			var to: float = b[0] / b[1]
			if us >= 0:          # we stay put: those ahead stay ahead of us, those behind behind
				to = ours if i == us else maxf(to, ours) if i > us else minf(to, ours)
			out[row[i]] = to + i * SPACE - at[row[i]]
			i += 1
	return out
