extends Node
## Autoload "Group": riding with others (R52). Holds the connection to a group
## ride server while the rider moves between screens, says where we are, and
## keeps a RiderTrack for everyone else. OtherRiders draws them.

signal changed                   ## joined, left, lost, or someone came or went

enum State { OFF, CONNECTING, JOINED, LOST }

const RETRY_SECONDS := 3.0
const CONNECT_SECONDS := 10.0
const JOIN_TRIES := 3             ## a first connection that breaks at once is tried again
const JOIN_PAUSE := 1.0          ## between those
const LOOK_SECONDS := 1.0        ## between looks sent, while picking one
const LOOK_WAIT := 2.0           ## for a rider's look, before drawing them without
const SILENT_SECONDS := 10.0     ## a server says where everyone is five times a second: this long with nothing, the line is dead

var state := State.OFF
var problem := ""                ## why joining failed, for the sheet
var title := ""                  ## the server's name
var refused := false             ## the server said no (rather than not answering)
var wants_password := false      ## the last try was refused for want of the right one
var scene := ""                  ## the server's scenery, everyone's world
var time := "live"               ## the server's time of day (GroupProtocol.TIMES)
var _hour_ahead := 0.0           ## its live hour less ours: clocks differ
var riders := {}                 ## id -> {name, track, look ({} until known), look_by (seconds: draw them anyway then)}
var look := {}                   ## ours, as others get it (CharacterLook.to_net)
var id := 0
var address := ""                ## the server as typed, joined or being joined

var _ws: WebSocketPeer
var _url := ""
var _name := ""
var _password := ""
var _key := ""
var _was_joined := false
var _keep_trying := false        ## never give up on a server that does not answer
var _tries := 0
var _clock := 0.0                ## since connecting began, or until the next try
var _send_clock := 0.0
var _looks := false              ## this server passes looks along
var _sent_look := {}
var _look_clock := 0.0
var _me := PackedByteArray()     ## our latest state; empty when not on a ride
var _silent := 0.0               ## since the server last said anything


## secret: this install's own, never sent; the server gets a key made from it
## that only it ever sees, to tell a banned rider by.
## keep_trying: for a server the rider was on before, joined again as Groove
## opens; a line that is not up yet, or breaks, is not a reason to go solo.
func join(server: String, rider_name: String, password := "", secret := "", keep_trying := false) -> void:
	leave()
	_keep_trying = keep_trying
	_tries = 0
	wants_password = false
	refused = false
	_password = password
	_name = GroupProtocol.clean_name(rider_name)
	address = server.strip_edges()
	_url = GroupProtocol.url_for(address)
	if _url == "":
		problem = "That address doesn't work"
		changed.emit()
		return
	_key = (secret + "|" + _url.get_slice("://", 1).to_lower()).sha256_text().left(32) if secret != "" else ""
	_was_joined = false
	_connect()


func leave() -> void:
	if _ws:
		_ws.close()
		_ws.poll()
	_ws = null
	state = State.OFF
	problem = ""
	riders.clear()
	_me = PackedByteArray()
	id = 0
	changed.emit()


## Others out on the trail, not just in the menus.
func riding() -> int:
	var n := 0
	for r: Dictionary in riders.values():
		if r.track.fresh:
			n += 1
	return n


func joined() -> bool:
	return state == State.JOINED or state == State.LOST


## Called every frame of a group ride.
func report(distance: float, speed: float, cadence: float, riding: bool) -> void:
	_me = GroupProtocol.state(Time.get_ticks_msec(), distance, speed, cadence, riding)


## Off the bike: others stop seeing us, but we stay in the group.
func stop_riding() -> void:
	if not _me.is_empty():
		_me = PackedByteArray()
		if state == State.JOINED:
			_ws.send_text(JSON.stringify({"t": "stop"}))


## Beside the others: the middle rider of those out there, or the start.
func start_distance(fallback: float) -> float:
	var at: Array[float] = []
	for r in riders.values():
		if r.track.fresh:
			at.append(r.track.distance)
	if at.is_empty():
		return fallback
	at.sort()
	return maxf(at[(at.size() - 1) / 2], fallback)


func _process(delta: float) -> void:
	step(delta)


func step(delta: float) -> void:
	if state == State.OFF:
		return
	_clock += delta
	_silent += delta                 # counted before listening: after a long frame, what waited on the line still counts as heard
	if _ws == null:
		if _clock >= (JOIN_PAUSE if not _was_joined and _tries < JOIN_TRIES else RETRY_SECONDS):
			_connect()
		return
	_ws.poll()
	match _ws.get_ready_state():
		WebSocketPeer.STATE_CLOSED:
			var why := _ws.get_close_reason()
			if why == "":
				_lost()
			else:
				_refused(why)     # the message itself can be lost as the line closes
			return
		WebSocketPeer.STATE_OPEN:
			if id == 0 and not _ws.has_meta("hello"):
				_ws.set_meta("hello", true)
				_ws.send_text(JSON.stringify({"t": "hello", "v": GroupProtocol.VERSION, "name": _name, "key": _key, "password": _password}))
			while _ws != null and _ws.get_available_packet_count() > 0:
				_hear(_ws.get_packet(), _ws.was_string_packet())
	if _ws == null:
		return
	if state != State.JOINED:
		if _clock > CONNECT_SECONDS:
			_ws.close()
			_lost()
		return
	# A line that died without a word (Wi-Fi gone, no reset) looks open until the
	# system gives up on it, minutes later, with everyone frozen where they were.
	if _silent > SILENT_SECONDS:
		_ws.close()
		_lost()
		return
	var now := Time.get_ticks_msec() / 1000.0
	for r in riders.values():
		r.track.step(now, delta)
	_send_look(delta)
	_send_clock += delta
	if _me.is_empty():
		if _send_clock >= 5.0:       # keep the line open from the menus
			_send_clock = 0.0
			_ws.send_text("{}")
	elif _send_clock >= 1.0 / GroupProtocol.UPDATE_HZ:
		# Keep what is left over, so the rate is the full five a second and not
		# one frame short of it; a long frame still sends only once.
		_send_clock = fmod(_send_clock, 1.0 / GroupProtocol.UPDATE_HZ)
		_ws.send(_me)


func _send_look(delta: float) -> void:
	_look_clock += delta
	# (The clock first: comparing two looks walks both, and this runs every frame.)
	if not _looks or look.is_empty() or _look_clock < LOOK_SECONDS:
		return
	_look_clock = 0.0
	if look == _sent_look:
		return
	_sent_look = look
	var m := JSON.stringify({"t": "look", "look": look})
	if m.to_utf8_buffer().size() <= GroupProtocol.MAX_LOOK:
		_ws.send_text(m)


func _connect() -> void:
	_clock = 0.0
	_tries += 1
	id = 0
	state = State.LOST if _was_joined else State.CONNECTING
	_ws = WebSocketPeer.new()
	_ws.inbound_buffer_size = 1 << 17
	if _ws.connect_to_url(_url) != OK:
		_lost()
	changed.emit()


func _lost() -> void:
	# A secure connection now and then breaks as it is made (Godot: "TLS handshake
	# error"), and the next one works. One that hung for all its time will not.
	var again := _keep_trying or (_tries < JOIN_TRIES and _clock <= CONNECT_SECONDS)
	_ws = null
	_clock = 0.0
	id = 0
	riders.clear()
	if _was_joined:
		state = State.LOST           # keep trying: the ride goes on
	elif again:
		state = State.CONNECTING
	else:
		state = State.OFF
		if problem == "":
			problem = "Couldn't reach that server"
	changed.emit()


func _hear(b: PackedByteArray, text: bool) -> void:
	_silent = 0.0
	if not text:
		var now := Time.get_ticks_msec() / 1000.0
		var snap := GroupProtocol.read_snapshot(b)
		for rid in riders:
			if snap.has(rid):
				riders[rid].track.update(snap[rid], now)
			elif riders[rid].track.fresh:
				riders[rid].track = RiderTrack.new()   # they left the trail
		return
	var m := GroupProtocol.read_text(b)
	match str(m.get("t", "")):
		"welcome":
			var where := str(m.get("scene", ""))
			if not ScenePreset.PRESETS.has(where) or (_was_joined and where != scene):
				_give_up("That server needs a different version of Groove")
				return
			id = int(m.get("id", 0))
			scene = where
			_take_time(m)
			title = str(m.get("title", "")).left(200)
			title = GroupProtocol.clean_name(title) if title != "" else ""
			state = State.JOINED
			problem = ""
			_was_joined = true
			_silent = 0.0
			_send_clock = 0.0
			_looks = m.get("looks") == true
			_sent_look = {}
			_look_clock = LOOK_SECONDS
			riders.clear()
			for r in m.get("riders", []):
				if r is Dictionary:
					_add(r)
			changed.emit()
		"join":
			_add(m)
			changed.emit()
		"look":
			var from := int(m.get("id", 0))
			if riders.has(from) and m.get("look") is Dictionary:
				riders[from].look = m.look      # untrusted: OtherRiders builds from sanitize()
		"leave":
			riders.erase(int(m.get("id", 0)))
			changed.emit()
		"refuse":
			_refused(str(m.get("why", "")))


## A server from before it kept the time says nothing: then it is live, by our own clock.
func _take_time(m: Dictionary) -> void:
	time = str(m.get("time", "live"))
	if not GroupProtocol.TIMES.has(time):
		time = "live"
	var h: Variant = m.get("hour")
	_hour_ahead = float(h) - GroupProtocol.live_hour(Time.get_unix_time_from_system()) if h is float and is_finite(h) else 0.0


## The hour everyone in the group rides at.
func hour() -> float:
	var h: float = GroupProtocol.TIMES[time]
	return h if h >= 0.0 else fposmod(GroupProtocol.live_hour(Time.get_unix_time_from_system()) + _hour_ahead, 24.0)


func _add(r: Dictionary) -> void:
	riders[int(r.get("id", 0))] = {"name": GroupProtocol.clean_name(r.get("name", "")), "track": RiderTrack.new(),
		"look": {}, "look_by": Time.get_ticks_msec() / 1000.0 + (LOOK_WAIT if _looks else 0.0)}


func _refused(why: String) -> void:
	match why:
		"kicked": _give_up("You were removed from that ride")
		"banned": _give_up("You can't join that server")
		"password":
			wants_password = true
			_give_up("That server needs the right password")
		"full": _give_up("That ride is full")
		"version": _give_up("That server needs a different version of Groove")
		"busy":
			# Too many messages at once, as a stalled line lets go of them: on a
			# ride that is a hiccup to come back from, not a reason to drop out.
			if _was_joined:
				_lost()
			else:
				_give_up("The server closed the connection")
		_: _give_up("The server closed the connection")


func _give_up(why: String) -> void:
	leave()
	refused = true
	problem = why
	changed.emit()
