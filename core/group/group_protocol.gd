class_name GroupProtocol
extends RefCounted
## What riders and a group ride server say to each other (R52), over a WebSocket.
## Text messages (JSON) are rare: hello, welcome, join, leave, stop, refuse, look
## (what a rider looks like, a CharacterLook), and peek: who is there, asked
## without joining (ServerPeek). A server that passes looks along says so in its
## welcome ("looks"), and what hour it is there ("time", "hour"); older ones and older riders carry on without them.
## Binary ones carry where riders are, UPDATE_HZ times a second.
## Only a name, look, position, speed and cadence are ever sent: no heart rate, power,
## weight or places.

const VERSION := 1               ## raise when messages change, or the scenery's ground does (riders must share it)
const PORT := 8799
const UPDATE_HZ := 5.0
const MAX_NAME := 20
const MAX_TEXT := 512            ## bytes in a text message from a rider
const MAX_LOOK := 1536           ## and in one with their look
const STATE_BYTES := 16
const ENTRY_BYTES := 18          ## a state with its rider's id in front
const MAX_SPEED := 40.0          ## m/s
const MAX_DISTANCE := 1.0e6
## A rider who steers (with a mod: the game itself has no steering) has their place across the trail
## inside their distance: that keeps to 1/256 m, and the digits below hold a mark and the place. So
## servers pass it on as they are, and a Groove that doesn't look for it sees a plain distance.
const ASIDE_GRID := 256.0        ## steps in a metre
const ASIDE_FINE := 4194304.0    ## finer steps in each: 14 bits of mark, 8 of place
const ASIDE_MARK := 0x2B5D
const MAX_ASIDE := 1.2           ## metres to either side


## The times of day a server can keep, as hours (Daylight.MODES, which a server does not have).
const TIMES := {"live": -1.0, "morning": 7.5, "noon": 12.0, "sunset": 17.6, "night": 0.5}


## The hour of a group's world day: four times as fast as the real one, and the same in every time zone.
static func live_hour(unix: float) -> float:
	return fposmod(unix * 4.0 / 3600.0, 24.0)


## time_ms is the sender's own clock; it lets the receiver undo network jitter.
static func state(time_ms: int, distance: float, speed: float, cadence: float, riding: bool) -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(STATE_BYTES)
	b.encode_u32(0, time_ms & 0xFFFFFFFF)
	b.encode_double(4, distance)
	b.encode_u16(12, int(clampf(speed, 0.0, MAX_SPEED) * 100.0))
	b.encode_u8(14, int(clampf(cadence, 0.0, 255.0)))
	b.encode_u8(15, 1 if riding else 0)
	return b


## The state at `at` in b, or {} when it makes no sense.
static func read_state(b: PackedByteArray, at := 0) -> Dictionary:
	if at < 0 or b.size() < at + STATE_BYTES:
		return {}
	var d := b.decode_double(at + 4)
	var v := b.decode_u16(at + 12) / 100.0
	if not is_finite(d) or d < 0.0 or d > MAX_DISTANCE or v > MAX_SPEED:
		return {}
	return {"time": b.decode_u32(at) / 1000.0, "distance": d, "speed": v,
		"cadence": float(b.decode_u8(at + 14)), "riding": b.decode_u8(at + 15) == 1}


## Metres to the right of their lane that a rider steers, from their distance; NAN when they don't.
static func aside_in(distance: float) -> float:
	var steps := distance * ASIDE_GRID
	var n := roundi((steps - floorf(steps)) * ASIDE_FINE)
	if n >> 8 != ASIDE_MARK:
		return NAN
	return clampf(((n & 0xFF) - 128) / 100.0, -1.0, 1.0) * MAX_ASIDE


## {id: state} for everyone, from the server's snapshot.
static func read_snapshot(b: PackedByteArray) -> Dictionary:
	var out := {}
	if b.size() % ENTRY_BYTES != 0:
		return out
	for at in range(0, b.size(), ENTRY_BYTES):
		var s := read_state(b, at + 2)
		if not s.is_empty():
			out[b.decode_u16(at)] = s
	return out


static func read_text(b: PackedByteArray) -> Dictionary:
	var j := JSON.new()
	if j.parse(b.get_string_from_utf8()) != OK or not (j.data is Dictionary):
		return {}
	return j.data


## A name fit to show: one short line, no control characters.
static func clean_name(raw: Variant) -> String:
	var out := ""
	for c in str(raw).strip_edges().left(200):
		var u := c.unicode_at(0)
		if u < 32 or (u >= 127 and u < 160) or (u >= 0x200B and u <= 0x200F) or (u >= 0x2028 and u <= 0x202E) or (u >= 0x2060 and u <= 0x206F) or u == 0xFEFF:
			continue
		out += c
	out = out.left(MAX_NAME).strip_edges()
	return out if out != "" else "Rider"


## What the rider typed, as an address to connect to. A bare name is a public
## server behind HTTPS; a number, a port or a local name is one run directly.
static func url_for(typed: String) -> String:
	var s := typed.strip_edges()
	# "localhost" is also ::1, tried first; the engine gives up if that is refused.
	for before in ["", "ws://", "http://"]:
		var rest := s.trim_prefix(before)
		if s.begins_with(before) and rest.get_slice("/", 0).get_slice(":", 0).to_lower() == "localhost":
			s = before + "127.0.0.1" + rest.substr(9)
			break
	if s == "" or s.contains(" "):
		return ""
	if s.begins_with("ws://") or s.begins_with("wss://"):
		return s
	if s.begins_with("https://"):
		return "wss://" + s.trim_prefix("https://")
	if s.begins_with("http://"):
		return "ws://" + s.trim_prefix("http://")
	var host := s.get_slice("/", 0)
	if host.contains(":"):
		return "ws://" + s
	if host == "localhost" or host.ends_with(".local") or host.is_valid_ip_address():
		return "ws://%s:%d" % [host, PORT]
	return "wss://" + s
