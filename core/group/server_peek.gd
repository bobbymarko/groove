class_name ServerPeek
extends Node
## Asks group ride servers who is there, without joining (Home's Together and
## Today). One short connection per server each time; an answer is kept until the
## next. A server from before peeking never answers and counts as unknown.

signal answered(address: String)

const EVERY := 10.0              ## s between asks
const PATIENCE := 4.0            ## s to wait for an answer

## address -> {"up": bool, "known": bool, "title", "scene", "locked", "riders": [{name, riding}]}
var answers := {}
var addresses: Array[String] = []: set = set_addresses
var _asking := {}                ## address -> {ws, age, asked}
var _clock := INF


func set_addresses(list: Array[String]) -> void:
	if list != addresses:
		addresses = list.duplicate()
		_clock = INF


func _process(delta: float) -> void:
	step(delta)


func step(delta: float) -> void:
	_clock += delta
	if _clock >= EVERY:
		_clock = 0.0
		for a in addresses:
			if not _asking.has(a):
				_ask(a)
	for a: String in _asking.keys():
		_listen(a, _asking[a], delta)


func _ask(a: String) -> void:
	var ws := WebSocketPeer.new()
	var url := GroupProtocol.url_for(a)
	if url == "" or ws.connect_to_url(url) != OK:
		_answer(a, {"up": false, "known": true})
		return
	_asking[a] = {"ws": ws, "age": 0.0, "asked": false, "open": false}


func _listen(a: String, q: Dictionary, delta: float) -> void:
	var ws: WebSocketPeer = q.ws
	q.age += delta
	ws.poll()
	if ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
		q.open = true
		if not q.asked:
			q.asked = true
			ws.send_text(JSON.stringify({"t": "peek"}))
	while ws.get_available_packet_count() > 0:
		var b := ws.get_packet()
		var m := GroupProtocol.read_text(b) if ws.was_string_packet() else {}
		if str(m.get("t", "")) == "peek":
			_answer(a, _read(m))
			return
	if ws.get_ready_state() == WebSocketPeer.STATE_CLOSED or q.age > PATIENCE:
		_answer(a, {"up": q.open, "known": not q.open})


static func _read(m: Dictionary) -> Dictionary:
	var here: Array[Dictionary] = []
	var list: Variant = m.get("riders", [])
	if list is Array:
		for r in (list as Array).slice(0, 500):
			if r is Dictionary:
				var n := str(r.get("name", ""))
				here.append({"name": GroupProtocol.clean_name(n) if n != "" else "", "riding": _yes(r.get("riding"))})
	var title := str(m.get("title", ""))
	return {"up": true, "known": true, "title": GroupProtocol.clean_name(title) if title != "" else "",
		"scene": str(m.get("scene", "")), "locked": _yes(m.get("locked")), "riders": here}


static func _yes(v: Variant) -> bool:
	return v is bool and v


func _answer(a: String, info: Dictionary) -> void:
	if _asking.has(a):
		_asking[a].ws.close()
		_asking.erase(a)
	answers[a] = info
	answered.emit(a)


func _exit_tree() -> void:
	for q in _asking.values():
		q.ws.close()
	_asking.clear()


## "2 riding", "1 here", or "" when nobody is (or nothing is known).
static func count_text(riding: int, here: int) -> String:
	if riding > 0:
		return "%d riding" % riding
	return "%d here" % here if here > 0 else ""
