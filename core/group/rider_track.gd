class_name RiderTrack
extends RefCounted
## Where another rider is right now, from updates that arrive five times a
## second and unevenly: carried forward at their speed, corrected gently, so
## they glide instead of hopping.

const CARRY := 1.5               ## seconds to carry on without news
const SNAP := 40.0               ## metres off before jumping to the right place
const ASIDE_EASE := 6.0          ## and how fast they follow their steering
const EASE := 2.5                ## how fast an error melts away, per second

var distance := 0.0
var speed := 0.0
var cadence := 0.0
var riding := false
var aside := 0.0                 ## metres to the right of their lane: they steer
var fresh := false               ## has a position yet
var _last := {}
var _aside := 0.0
var _offset := INF               ## our clock minus theirs, by the quickest message lately
var _heard := 0.0


## now: our own clock in seconds.
func update(s: Dictionary, now: float) -> void:
	if not _last.is_empty() and s.time == _last.time:
		return                       # the server repeats the last state it has
	if _last.is_empty() or absf((now - float(s.time)) - _offset) > 10.0:
		_offset = now - float(s.time)   # first word, or their clock started again
	else:
		_offset = minf(now - float(s.time), _offset + (now - _heard) * 0.01)
	_heard = now
	_last = s.duplicate()
	var steered := GroupProtocol.aside_in(s.distance)
	_aside = 0.0 if is_nan(steered) else steered
	if not is_nan(steered):      # taken out: a mod that looks for it would move them a second time
		_last.distance = floorf(float(s.distance) * GroupProtocol.ASIDE_GRID) / GroupProtocol.ASIDE_GRID
	riding = s.riding
	cadence = s.cadence
	if not fresh:
		fresh = true
		aside = _aside
		distance = _last.distance
		speed = s.speed


func step(now: float, delta: float) -> void:
	if not fresh:
		return
	aside = lerpf(aside, _aside, 1.0 - exp(-delta * ASIDE_EASE))
	var age := now - float(_last.time) - _offset
	var v: float = _last.speed if riding and age < CARRY else 0.0
	speed = lerpf(speed, v, 1.0 - exp(-delta * 4.0))
	var goal: float = _last.distance + (float(_last.speed) * clampf(age, 0.0, CARRY) if riding else 0.0)
	var off := goal - distance
	if absf(off) > SNAP:
		distance = goal
		return
	var move := v * delta + (off - v * delta) * (1.0 - exp(-delta * EASE))
	# Nobody rolls backwards over a small correction; they wait for the truth to catch up.
	distance += maxf(move, 0.0) if off > -3.0 else move
