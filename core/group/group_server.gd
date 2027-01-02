class_name GroupServer
extends Node
## A group ride server (R52): passes along where everyone is, nothing more. It
## never draws or simulates the world, so it runs on very little (tools/server.sh).

const HELLO_SECONDS := 5.0       ## to say hello before being dropped
const QUIET_SECONDS := 30.0      ## riders say something at least every few seconds
const MAX_MESSAGES := 30.0       ## a second, from one rider
const FLOOD := 300.0             ## positions beyond the allowance passed over before the rider is sent away
const LOOKS_AT_ONCE := 8         ## to one rider, each snapshot: a full ride's looks trickle in
const MAX_WAITING := 16          ## connections that have not said hello yet

const WRONG_PASSWORD_SECONDS := 1.0   ## before saying so: guessing is slow
const BAN_KEY_SHOWN := 6         ## letters of a banned rider's key shown to tell two bans under one name apart

var title := ""                  ## the server's name, shown to those who join
var scene := "summer"
var time := "live"               ## a GroupProtocol.TIMES key: everyone rides at the same hour
var password := ""               ## "" lets anyone in
var bans := {}                   ## rider key -> name when banned; bans_changed says when to save it
var max_riders := 50
var log_joins := false

signal bans_changed

var _tcp := TCPServer.new()
var _peers: Array[Dictionary] = []   ## {ws, id (0 before hello), name, key, state, look, owed (ids whose look they lack), age, quiet, allowance, refuse_at}
var _next_id := 1
var last_sent_away: Array[String] = []   ## who the last kick or ban hit, as "Name #7": the reply says so
var _clock := 0.0


func listen(port := GroupProtocol.PORT, address := "*") -> Error:
	return _tcp.listen(port, address)


func port() -> int:
	return _tcp.get_local_port()


func riders() -> int:
	return _peers.filter(func(p: Dictionary) -> bool: return p.id > 0).size()


func _process(delta: float) -> void:
	step(delta)


func step(delta: float) -> void:
	while _tcp.is_connection_available():
		var stream := _tcp.take_connection()
		if _peers.size() >= max_riders + MAX_WAITING:
			stream.disconnect_from_host()
			continue
		var ws := WebSocketPeer.new()
		ws.inbound_buffer_size = 8192
		ws.outbound_buffer_size = 1 << 17
		ws.max_queued_packets = 256
		if ws.accept_stream(stream) == OK:
			_peers.append({"ws": ws, "id": 0, "name": "", "key": "", "refuse_at": INF, "state": PackedByteArray(), "look": {}, "owed": {}, "age": 0.0, "quiet": 0.0, "allowance": MAX_MESSAGES})
	for p in _peers:                 # (reading never adds or removes a rider, so no copy of the list)
		_read(p, delta)
	for i in range(_peers.size() - 1, -1, -1):   # backwards: dropping one leaves those still to check where they were
		var p := _peers[i]
		var gone: bool = p.ws.get_ready_state() == WebSocketPeer.STATE_CLOSED
		if gone or (p.id == 0 and p.age > HELLO_SECONDS) or p.quiet > QUIET_SECONDS:
			_drop(i)
	_clock += delta
	if _clock >= 1.0 / GroupProtocol.UPDATE_HZ:
		_clock = fmod(_clock, 1.0 / GroupProtocol.UPDATE_HZ)
		_send_snapshot()


func _read(p: Dictionary, delta: float) -> void:
	var ws: WebSocketPeer = p.ws
	p.age += delta
	p.quiet += delta
	p.allowance = minf(p.allowance + delta * MAX_MESSAGES, MAX_MESSAGES)
	ws.poll()
	if p.age >= p.refuse_at:
		p.refuse_at = INF
		_refuse(p, "password")
		return
	while ws.get_ready_state() == WebSocketPeer.STATE_OPEN and ws.get_available_packet_count() > 0:
		var b := ws.get_packet()
		p.allowance -= 1.0
		if p.allowance < 0.0:
			# A line that stalls for some seconds lets go of all its positions at
			# once. Those are old news, passed over; only a real flood is sent away.
			if ws.was_string_packet() or p.allowance < -FLOOD:
				_refuse(p, "busy")
				return
			p.quiet = 0.0
			continue
		p.quiet = 0.0
		if not ws.was_string_packet():
			if p.id > 0 and b.size() == GroupProtocol.STATE_BYTES and not GroupProtocol.read_state(b).is_empty():
				p.state = b
			continue
		if b.size() > (GroupProtocol.MAX_LOOK if p.id > 0 else GroupProtocol.MAX_TEXT):
			_refuse(p, "bad")
			return
		var m := GroupProtocol.read_text(b)
		match str(m.get("t", "")):
			"hello":
				if p.id == 0 and is_inf(p.refuse_at):
					_welcome(p, m)
			"peek":
				if p.id == 0 and is_inf(p.refuse_at):
					_say(p, about())     # they hang up: closing here could lose the answer
			"stop":
				p.state = PackedByteArray()
			"look":
				if p.id > 0:
					_take_look(p, m.get("look"))


## Kept as it came, if small enough: the server doesn't know the parts, so
## each rider's Groove makes sense of it (CharacterLook.sanitize).
func _take_look(p: Dictionary, look: Variant) -> void:
	if not look is Dictionary or look == p.look or JSON.stringify(look).length() > GroupProtocol.MAX_LOOK + 256:   # whole numbers come back as "1.0", so our copy runs a little longer than what they sent
		return
	p.look = look
	for o in _peers:
		if o.id > 0 and o != p:
			o.owed[p.id] = true


func _welcome(p: Dictionary, m: Dictionary) -> void:
	var v: Variant = m.get("v", 0)
	if not (v is float or v is int) or int(v) != GroupProtocol.VERSION:
		_refuse(p, "version")
		return
	p.key = str(m.get("key", "")).left(64)
	if p.key != "" and bans.has(p.key):
		_refuse(p, "banned")
		return
	if password != "" and str(m.get("password", "")).sha256_text() != password.sha256_text():
		p.refuse_at = p.age + WRONG_PASSWORD_SECONDS
		return
	if riders() >= max_riders:
		_refuse(p, "full")
		return
	var others: Array[Dictionary] = []
	for o in _peers:
		if o.id > 0:
			others.append({"id": o.id, "name": o.name})
			if not o.look.is_empty():
				p.owed[o.id] = true
	p.name = GroupProtocol.clean_name(m.get("name", ""))
	p.id = _free_id()
	_say(p, {"t": "welcome", "id": p.id, "title": title, "scene": scene, "time": time, "hour": GroupProtocol.live_hour(Time.get_unix_time_from_system()), "riders": others, "looks": true})
	for o in _peers:
		if o.id > 0 and o != p:
			_say(o, {"t": "join", "id": p.id, "name": p.name})
	if log_joins:
		print("%s joined, %d riding" % [p.name, riders()])


## What anyone may know without joining. Behind a password, how many but not who.
func about() -> Dictionary:
	var here: Array[Dictionary] = []
	for p in _peers:
		if p.id > 0:
			here.append({"name": p.name if password == "" else "", "riding": not p.state.is_empty()})
	return {"t": "peek", "title": title, "scene": scene, "locked": password != "", "riders": here}


func _free_id() -> int:
	while _peers.any(func(p: Dictionary) -> bool: return p.id == _next_id):
		_next_id = _next_id % 65535 + 1
	var id := _next_id
	_next_id = _next_id % 65535 + 1
	return id


func _drop(i: int) -> void:
	var p := _peers[i]
	_peers.remove_at(i)              # by place: erase() would compare whole riders to find this one
	p.ws.close()
	if p.id > 0:
		for o in _peers:
			o.owed.erase(p.id)
			if o.id > 0:
				_say(o, {"t": "leave", "id": p.id})
		if log_joins:
			print("%s left, %d riding" % [p.name, riders()])


func _refuse(p: Dictionary, why: String) -> void:
	p.state = PackedByteArray()
	_say(p, {"t": "refuse", "why": why})
	p.ws.close(1000, why)


func _say(p: Dictionary, m: Dictionary) -> void:
	if p.ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
		p.ws.send_text(JSON.stringify(m))


## Everyone here as "Name #7": the number tells two riders with one name apart.
func listing() -> Array[String]:
	var out: Array[String] = []
	for p in _peers:
		if p.id > 0:
			out.append("%s #%d" % [p.name, p.id])
	return out


## The number in "7", "#7", "id 7" or "Sam #7", and the name before a "#" if
## there is one: [number, name]. Number 0 when `who` is only a name. The forms
## without "#" are there because a shell reads an unquoted "#7" as a comment.
static func _number(who: String) -> Array:
	var w := who.strip_edges()
	var digits := w
	var before := ""
	var at := w.rfind("#")
	if at >= 0:
		before = w.left(at).strip_edges()
		digits = w.substr(at + 1).strip_edges()
	elif w.to_lower().begins_with("id "):
		digits = w.substr(3).strip_edges()
	if not digits.is_valid_int() or int(digits) <= 0:
		return [0, ""]
	return [int(digits), before]


## Send away everyone by that name (any case), or the one rider with that
## number from `list`. A name is tried first, so a rider who calls themselves
## "7" or "x #3" does not get somebody else sent away. Returns how many.
func kick(who: String, why := "kicked") -> int:
	var w := who.strip_edges().to_lower()
	var out: Array[Dictionary] = []
	for p in _peers:
		if p.id > 0 and str(p.name).to_lower() == w:
			out.append(p)
	if out.is_empty():
		var num := _number(who)
		for p in _peers:
			# ("Sam #7" must be a Sam: a slip in the number does not hit a stranger.)
			if p.id > 0 and int(p.id) == int(num[0]) and (num[1] == "" or str(p.name).to_lower() == str(num[1]).to_lower()):
				out.append(p)
	last_sent_away.clear()
	for p in out:
		last_sent_away.append("%s #%d" % [p.name, p.id])
		if why == "banned" and p.key != "":
			bans[p.key] = p.name
		_refuse(p, why)
	if why == "banned" and not out.is_empty():
		bans_changed.emit()
	return out.size()


## Keep them out: by the key their copy of Groove sends, as names are easily
## changed. A determined person can still get round it; a password cannot be.
func ban(who: String) -> int:
	return kick(who, "banned")


## The banned names for `list`. Two bans under one name each get the start of
## their key after them, "Sam (3fa9c1)", which unban takes in place of the name.
func banned() -> Array[String]:
	var times := {}
	for k in bans:
		var nm := str(bans[k]).to_lower()
		times[nm] = int(times.get(nm, 0)) + 1
	var out: Array[String] = []
	for k in bans:
		out.append(str(bans[k]) if times[str(bans[k]).to_lower()] < 2 else "%s (%s)" % [bans[k], str(k).left(BAN_KEY_SHOWN)])
	return out


## By name, or by the start of the key `banned()` shows next to a name that is
## banned twice: by name alone both would be let back in together.
func unban(who: String) -> int:
	var n := 0
	var w := who.strip_edges().to_lower()
	for k in bans.keys():
		if str(bans[k]).to_lower() == w or (w.length() >= BAN_KEY_SHOWN and str(k).to_lower().begins_with(w)):
			bans.erase(k)
			n += 1
	if n > 0:
		bans_changed.emit()
	return n


func _send_snapshot() -> void:
	var snap := PackedByteArray()
	for p in _peers:
		if p.id > 0 and not p.state.is_empty():
			var at := snap.size()
			snap.resize(at + 2)
			snap.encode_u16(at, p.id)
			snap.append_array(p.state)
	for p in _peers:
		var ws: WebSocketPeer = p.ws
		# Someone on a stalled connection misses snapshots rather than piling them up.
		if p.id > 0 and ws.get_ready_state() == WebSocketPeer.STATE_OPEN and ws.get_current_outbound_buffered_amount() < 32768:
			ws.send(snap)
			_send_looks(p)


func _send_looks(p: Dictionary) -> void:
	if p.owed.is_empty():
		return                       # nearly always: no list to make five times a second
	for id: int in p.owed.keys().slice(0, LOOKS_AT_ONCE):
		p.owed.erase(id)
		for o in _peers:
			if o.id == id:
				_say(p, {"t": "look", "id": id, "look": o.look})


func stop() -> void:
	for p in _peers:
		p.ws.close()
		p.ws.poll()
	_peers.clear()
	_tcp.stop()


func _exit_tree() -> void:
	stop()
