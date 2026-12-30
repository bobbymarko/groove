class_name ZwoParser
extends RefCounted
## Parses Zwift .zwo workout files into a Workout.
##
## Supported blocks: Warmup, Cooldown, Ramp, SteadyState, IntervalsT, FreeRide,
## MaxEffort. textevent children are attached at absolute times; inside a block
## their timeoffset is relative to the start of that block, which for
## IntervalsT means the start of the whole repeat set (Zwift's behavior).

const MAX_REPEATS := 500           # more is a broken file (or a hostile one), and would fill memory

static var last_error := ""


static func parse_file(path: String) -> Workout:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		last_error = "Cannot open %s (%s)" % [path, error_string(FileAccess.get_open_error())]
		return null
	return parse(f.get_as_text())


static func parse(text: String) -> Workout:
	last_error = ""
	var p := XMLParser.new()
	if p.open_buffer(text.to_utf8_buffer()) != OK:
		last_error = "File is not valid XML"
		return null

	var w := Workout.new()
	var in_workout := false
	var block: Dictionary = {}                 # {name, attrs} of the block being read
	var block_events: Array[Dictionary] = []
	var text_field := ""                       # name/author/description being read
	var sport := "bike"

	while p.read() == OK:
		match p.get_node_type():
			XMLParser.NODE_ELEMENT:
				var n := p.get_node_name()
				var attrs := _attributes(p)
				if n == "workout":
					in_workout = true
				elif in_workout:
					if n.to_lower() == "textevent":       # some editors write TextEvent
						block_events.append({
							"offset": float(attrs.get("timeoffset", "0")),
							"message": str(attrs.get("message", "")),
						})
					elif block.is_empty():
						block = {"name": n, "attrs": attrs}
						block_events = []
						if p.is_empty():
							_add_block(w, block, block_events)
							block = {}
				elif n in ["name", "author", "description", "sportType"]:
					# An empty <description/> has no end tag to close it: left open,
					# the next text in the file (a <category>, say) became the description.
					text_field = n if not p.is_empty() else ""
				else:
					text_field = ""          # text of an element we do not know belongs to no field of ours
			XMLParser.NODE_TEXT, XMLParser.NODE_CDATA:
				if text_field != "":
					# <![CDATA[...]]> is text as written; the parser hands it over as the node's name.
					# (Other text and attributes arrive with &amp; and friends already turned back.)
					var t := p.get_node_name().strip_edges() if p.get_node_type() == XMLParser.NODE_CDATA else p.get_node_data().strip_edges()
					if t != "":
						match text_field:
							"name": w.name = t
							"author": w.author = t
							"description": w.description = t
							"sportType": sport = t
			XMLParser.NODE_ELEMENT_END:
				var n := p.get_node_name()
				if n == "workout":
					in_workout = false
				elif in_workout and not block.is_empty() and n == block["name"]:
					_add_block(w, block, block_events)
					block = {}
				elif n == text_field:
					text_field = ""

	if sport.to_lower() != "bike":
		last_error = "Not a cycling workout (sportType=%s)" % sport
		return null
	if w.segments.is_empty():
		last_error = "No workout segments found"
		return null
	w.rebuild_index()
	return w


static func _add_block(w: Workout, block: Dictionary, events: Array[Dictionary]) -> void:
	var a: Dictionary = block["attrs"]
	var start := _sum_duration(w)
	match block["name"]:
		"Warmup":
			_add_ramp(w, a, WorkoutSegment.Kind.WARMUP)
		"Cooldown":
			_add_ramp(w, a, WorkoutSegment.Kind.COOLDOWN)
		"Ramp":
			_add_ramp(w, a, WorkoutSegment.Kind.RAMP)
		"SteadyState":
			var s := WorkoutSegment.new()
			s.kind = WorkoutSegment.Kind.STEADY
			s.duration = _num(a, "Duration")
			# A steady block may be written as a range (intervals.icu exports "Z2" or
			# "58-66%" as PowerLow/PowerHigh with show_avg); hold the middle of it.
			var p := _power(a, "Power", "PowerLow", "PowerHigh", 0.5)
			s.power_low = (p[0] + p[1]) * 0.5
			s.power_high = s.power_low
			s.cadence = _cadence(a, "Cadence")
			_append(w, s)
		"IntervalsT":
			var reps := mini(int(_num(a, "Repeat", 1)), MAX_REPEATS)
			for r in reps:
				var on := WorkoutSegment.new()
				on.kind = WorkoutSegment.Kind.INTERVAL_ON
				on.duration = _num(a, "OnDuration")
				var on_p := _power(a, "OnPower", "PowerOnLow", "PowerOnHigh", 1.0)
				on.power_low = on_p[0]
				on.power_high = on_p[1]
				on.cadence = _cadence(a, "Cadence")
				on.rep = r + 1
				on.rep_count = reps
				_append(w, on)
				var off := WorkoutSegment.new()
				off.kind = WorkoutSegment.Kind.INTERVAL_OFF
				off.duration = _num(a, "OffDuration")
				var off_p := _power(a, "OffPower", "PowerOffLow", "PowerOffHigh", 0.5)
				off.power_low = off_p[0]
				off.power_high = off_p[1]
				off.cadence = _cadence(a, "CadenceResting")
				off.rep = r + 1
				off.rep_count = reps
				_append(w, off)
		"FreeRide":
			var s := WorkoutSegment.new()
			s.kind = WorkoutSegment.Kind.FREE_RIDE
			s.duration = _num(a, "Duration")
			_append(w, s)
		"MaxEffort":
			var s := WorkoutSegment.new()
			s.kind = WorkoutSegment.Kind.MAX_EFFORT
			s.duration = _num(a, "Duration")
			_append(w, s)
		_:
			return  # unknown block: ignore, including its text events
	for e in events:
		w.text_events.append({"time": start + e.offset, "message": e.message})


static func _add_ramp(w: Workout, a: Dictionary, kind: WorkoutSegment.Kind) -> void:
	var s := WorkoutSegment.new()
	s.kind = kind
	s.duration = _num(a, "Duration")
	var flat := _num(a, "Power", -1.0)
	s.power_low = maxf(_num(a, "PowerLow", flat if flat >= 0.0 else 0.5), 0.0)
	s.power_high = maxf(_num(a, "PowerHigh", flat if flat >= 0.0 else s.power_low), 0.0)
	s.cadence = _cadence(a, "Cadence")
	_append(w, s)


static func _append(w: Workout, s: WorkoutSegment) -> void:
	if s.duration > 0.0:
		w.segments.append(s)


static func _sum_duration(w: Workout) -> float:
	var t := 0.0
	for s in w.segments:
		t += s.duration
	return t


static func _attributes(p: XMLParser) -> Dictionary:
	var d := {}
	for i in p.get_attribute_count():
		d[p.get_attribute_name(i)] = p.get_attribute_value(i)
	return d


## Target power for a block as [start, end] fractions of FTP (64-bit floats:
## a Vector2 would round 1.06 to 1.0599999 and cost a watt). Takes the single
## value when present, else the low/high pair; a pair marked show_avg="1" is a
## range to hold at its middle rather than a ramp. The default applies only when
## the block names no power at all.
static func _power(a: Dictionary, single: String, low_key: String, high_key: String, default_value: float) -> PackedFloat64Array:
	var p := _num(a, single, -1.0)
	if p >= 0.0:
		return PackedFloat64Array([p, p])
	var lo := _num(a, low_key, -1.0)
	var hi := _num(a, high_key, -1.0)
	if lo < 0.0 and hi < 0.0:
		return PackedFloat64Array([default_value, default_value])
	if lo < 0.0:
		lo = hi
	if hi < 0.0:
		hi = lo
	if str(a.get("show_avg", "")) == "1":
		var mid := (lo + hi) * 0.5
		return PackedFloat64Array([mid, mid])
	return PackedFloat64Array([lo, hi])


## Target rpm for a block, 0 for none. Takes "Cadence" (or "CadenceResting"),
## else the middle of a "CadenceLow"/"CadenceHigh" range.
static func _cadence(a: Dictionary, key: String) -> int:
	var c := _num(a, key, -1.0)
	if c > 0.0:
		return int(round(c))
	var lo := _num(a, key + "Low", -1.0)
	var hi := _num(a, key + "High", -1.0)
	if lo > 0.0 and hi > 0.0:
		return int(round((lo + hi) * 0.5))
	return int(round(maxf(lo, hi))) if maxf(lo, hi) > 0.0 else 0


static func _num(a: Dictionary, key: String, default_value: float = 0.0) -> float:
	var v: String = a.get(key, "")
	return float(v) if v.is_valid_float() else default_value
