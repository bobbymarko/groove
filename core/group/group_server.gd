class_name GroupServer
extends Node
## A group ride server (R52): passes along where everyone is, nothing more. It
## never draws or simulates the world, so it runs on very little (tools/server.sh).

const HELLO_SECONDS := 5.0       ## to say hello before being dropped
const QUIET_SECONDS := 30.0      ## riders say something at least every few seconds
const MAX_MESSAGES := 30.0       ## a second, from one rider
const LOOKS_AT_ONCE := 8         ## to one rider, each snapshot: a full ride's looks trickle in
const MAX_WAITING := 16          ## connections that have not said hello yet

const WRONG_PASSWORD_SECONDS := 1.0   ## before saying so: guessing is slow

var title := ""                  ## the server's name, shown to those who join
var scene := "summer"
var password := ""               ## "" lets anyone in
var bans := {}                   ## rider key -> name when banned; bans_changed says when to save it
var max_riders := 50
var log_joins := false

signal bans_changed

var _tcp := TCPServer.new()
var _peers: Array[Dictionary] = []   ## {ws, id (0 before hello), name, key, state, look, owed (ids whose look they lack), age, quiet, allowance, refuse_at}
var _next_id := 1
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
	for p in _peers.duplicate():
		_read(p, delta)
	for p in _peers.duplicate():
		var gone: bool = p.ws.get_ready_state() == WebSocketPeer.STATE_CLOSED
		if gone or (p.id == 0 and p.age > HELLO_SECONDS) or p.quiet > QUIET_SECONDS:
			_drop(p)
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
			_refuse(p, "busy")
			return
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
	if not look is Dictionary or look == p.look or JSON.stringify(look).length() > GroupProtocol.MAX_LOOK:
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
	_say(p, {"t": "welcome", "id": p.id, "title": title, "scene": scene, "riders": others, "looks": true})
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


func _drop(p: Dictionary) -> void:
	_peers.erase(p)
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


## Names of everyone here, in the order they came.
func names() -> Array[String]:
	var out: Array[String] = []
	for p in _peers:
		if p.id > 0:
			out.append(p.name)
	return out


## Send away everyone by that name (any case). Returns how many.
func kick(who: String, why := "kicked") -> int:
	var n := 0
	for p in _peers:
		if p.id > 0 and str(p.name).to_lower() == who.strip_edges().to_lower():
			if why == "banned" and p.key != "":
				bans[p.key] = p.name
			_refuse(p, why)
			n += 1
	if why == "banned" and n > 0:
		bans_changed.emit()
	return n


## Keep them out: by the key their copy of Groove sends, as names are easily
## changed. A determined person can still get round it; a password cannot be.
func ban(who: String) -> int:
	return kick(who, "banned")


func unban(who: String) -> int:
	var n := 0
	for k in bans.keys():
		if str(bans[k]).to_lower() == who.strip_edges().to_lower():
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
