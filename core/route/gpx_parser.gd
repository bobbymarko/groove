class_name GpxParser
extends RefCounted
## Reads a GPX file into a Route: track points (or route points when the file
## has no track), joined across segments, with elevation when present.

static var last_error := ""


static func parse_file(path: String) -> Route:
	var bytes := FileAccess.get_file_as_bytes(path)
	if bytes.is_empty():
		last_error = "could not read the file"
		return null
	var r := parse_bytes(bytes)
	if r != null and r.name == "":
		r.name = path.get_file().get_basename().replace("_", " ").replace("-", " ")
	return r


## A <name> counts as the route's only straight under one of these (a
## waypoint's or the author's is not the route's).
const NAME_UNDER: Array[String] = ["gpx", "metadata", "trk", "rte"]


static func parse_bytes(bytes: PackedByteArray) -> Route:
	last_error = ""
	var x := XMLParser.new()
	if x.open_buffer(bytes) != OK:
		last_error = "not an XML file"
		return null
	var trk := {"lat": PackedFloat64Array(), "lon": PackedFloat64Array(), "ele": PackedFloat64Array(), "has": false}
	var rte := {"lat": PackedFloat64Array(), "lon": PackedFloat64Array(), "ele": PackedFloat64Array(), "has": false}
	var name := ""                   # the first one found (the file's, else the track's)
	var current: Dictionary = {}     # the list the open point belongs to
	var in_point := false
	var reading := ""                # "ele" or "name" while inside that element
	var open: Array[String] = []     # the elements we are inside, outermost first
	while x.read() == OK:
		match x.get_node_type():
			XMLParser.NODE_ELEMENT:
				var tag := _bare(x.get_node_name())
				var under: String = open[-1] if not open.is_empty() else ""
				if not x.is_empty():
					open.append(tag)
				# Text belongs to the element that opened last. An empty <ele/> or <name/>
				# has no closing tag to end the reading, so without this the next number in
				# the file (heart rate, cadence) would be taken as the point's height.
				reading = ""
				if tag == "trkpt" or tag == "rtept":
					in_point = false
					# A point without a place (no or broken lat/lon) is left out: read as 0, 0
					# it would send the route to the Gulf of Guinea and back.
					var la := x.get_named_attribute_value_safe("lat").strip_edges()
					var lo := x.get_named_attribute_value_safe("lon").strip_edges()
					if la.is_valid_float() and lo.is_valid_float() and absf(float(la)) <= 90.0 and absf(float(lo)) <= 180.0:
						current = trk if tag == "trkpt" else rte
						current.lat.append(float(la))
						current.lon.append(float(lo))
						current.ele.append(NAN)          # (none given: filled in from its neighbours below)
						in_point = not x.is_empty()
				elif tag == "ele" and in_point:
					reading = "" if x.is_empty() else "ele"
				elif tag == "name" and not in_point and name == "" and under in NAME_UNDER:
					reading = "" if x.is_empty() else "name"
			XMLParser.NODE_TEXT:
				var text := x.get_node_data().strip_edges()
				if text == "":
					continue
				if reading == "ele":
					if text.is_valid_float():
						current.ele[current.ele.size() - 1] = float(text)
						current.has = true
				elif reading == "name":
					name = text
			XMLParser.NODE_CDATA:
				# <![CDATA[...]]> is text as written; the parser hands it over as the node's
				# name (get_node_data() answers for plain text only, and logs an error here).
				if reading == "name" and name == "":
					name = x.get_node_name().strip_edges()
			XMLParser.NODE_ELEMENT_END:
				var tag := _bare(x.get_node_name())
				if not open.is_empty() and open[-1] == tag:
					open.pop_back()
				if tag == "trkpt" or tag == "rtept":
					in_point = false
				if tag == "ele" or tag == "name":
					reading = ""
	var src: Dictionary = trk if trk.lat.size() >= 2 else rte
	if src.lat.size() < 2:
		last_error = "no track or route points in the file"
		return null
	var r := Route.new()
	r.name = name
	r.lats = src.lat
	r.lons = src.lon
	r.eles = fill_gaps(src.ele)
	r.has_elevation = src.has
	r.finish()
	if not is_finite(r.length) or r.length < 100.0:
		last_error = "the route is shorter than 100 m"
		return null
	return r


## An element's name without its namespace prefix, lower case: some exporters
## write <gpx:trkpt> for <trkpt>.
static func _bare(tag: String) -> String:
	return tag.get_slice(":", tag.get_slice_count(":") - 1).to_lower()


## Heights with the missing ones (NAN) filled in: straight between the known
## ones either side, level out to the ends; all 0 when none is known.
static func fill_gaps(ele: PackedFloat64Array) -> PackedFloat64Array:
	var out := ele.duplicate()
	var last := -1                   # the last known one so far
	for i in out.size():
		if is_nan(out[i]):
			continue
		for j in range(last + 1, i):
			out[j] = out[i] if last < 0 else lerpf(out[last], out[i], float(j - last) / float(i - last))
		last = i
	for j in range(last + 1, out.size()):
		out[j] = out[last] if last >= 0 else 0.0
	return out
