class_name OtherRiders
extends RefCounted
## Everyone else on a group ride (R52): a Rider each on the trail with a name
## overhead, and a short list of who is how far ahead or behind. Positions come from the "Group" autoload.

const SEE := 260.0               ## metres ahead a rider is drawn
const SEE_BACK := 25.0
const PEDAL := 90.0              ## metres within which legs and wheels turn
const TAG_FADE := 90.0           ## names begin to fade here,
const TAG_END := 140.0           ## and are gone here (the list still has them)
const LANES: Array[float] = [0.62, -0.62]   ## beside us, still on the trail
const PASSING := 1.9             ## times wider as they come by, or they would fill the view
const HEAD := 1.95               ## metres above the ground: just over a head

const LISTED := 5
const KITS: Array[Color] = [Color("c8452f"), Color("2f6fb0"), Color("d9a02b"), Color("3f8f5a"), Color("8a4f9e"), Color("d8d9dc"), Color("d06a9a"), Color("2f9a9a")]
const MEN_HAIR: Array[String] = ["hair_short_a", "hair_messy", "hair_crop"]
const WOMEN_HAIR: Array[String] = ["hair_ponytail", "hair_bob", "hair_braid"]
const HAIR: Array[String] = ["#3a2a1e", "#16130f", "#8a5a2a"]
const BOTTOMS: Array[String] = ["bottom_shorts", "bottom_cycling"]

var list: GridContainer          ## name, gap; the ride screen places it
var _rows: Array[Label] = []
var _list_clock := 1.0
var _scene: RideScene
var _group: Node
var _shown := {}                 ## id -> {rider, tag}
var _tags: Control
var _imperial := false


func _init(scene: RideScene, group: Node) -> void:
	_scene = scene
	_group = group
	var app := scene.get_node_or_null("/root/App")
	_imperial = app != null and str(app.units) == "imperial"
	_tags = Control.new()
	_tags.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_tags.mouse_filter = Control.MOUSE_FILTER_IGNORE
	scene.add_child(_tags)
	list = GridContainer.new()
	list.columns = 2
	list.add_theme_constant_override("h_separation", 14)
	list.add_theme_constant_override("v_separation", 0)
	list.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for i in LISTED * 2:
		var l := _outlined(list, "", 500)
		if i % 2 == 1:
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			l.size_flags_horizontal = Control.SIZE_FILL
		_rows.append(l)


## Called by the ride scene each frame, once we are in our own place.
func update(delta: float, distance: float) -> void:
	for id in _shown.keys():
		if not _group.riders.has(id):
			_shown[id].rider.queue_free()
			_shown[id].tag.queue_free()
			_shown.erase(id)
	for id in _group.riders:
		var g: Dictionary = _group.riders[id]
		var track: RiderTrack = g.track
		var gap := track.distance - distance
		var near := track.fresh and gap < SEE and gap > -SEE_BACK
		if not _shown.has(id):
			if not near:
				continue
			_shown[id] = _make(int(id), str(g.name))
		var s: Dictionary = _shown[id]
		var r: Rider = s.rider
		r.visible = near
		s.tag.visible = near
		if near:
			_place(r, track, LANES[int(id) % LANES.size()] * lerpf(PASSING, 1.0, smoothstep(3.0, 14.0, absf(gap))))
			if absf(gap) < PEDAL:
				r.animate(track.cadence if track.riding else 0.0, track.speed, delta)
			_place_tag(s, r, gap)
	_spread_tags()
	_list_clock += delta
	if _list_clock >= 0.5:
		_list_clock = 0.0
		_fill_list(distance)


func _make(id: int, rider_name: String) -> Dictionary:
	var r := Rider.new()
	r.fat_bike = _scene.rider.fat_bike
	r.look = stand_in(id)
	_scene.rider.get_parent().add_child(r)
	return {"rider": r, "tag": _outlined(_tags, rider_name, 600)}


## Text that reads over sky and leaves alike.
static func _outlined(parent: Control, text: String, weight: int) -> Label:
	var l := HudStyle.label(parent, text, 15, weight)
	l.add_theme_color_override("font_outline_color", Color(HudStyle.INK, 0.6))
	l.add_theme_constant_override("outline_size", 6)
	return l


## Someone for each rider until looks are sent: the same person for the same id.
## Few skins, since each is some 22 MB of video memory.
static func stand_in(id: int) -> Dictionary:
	var woman := id % 2 == 1
	var n := id / 2
	var look := CharacterLook.default_look("female" if woman else "male")
	look.skin = ["tan", "dark"][n % 2] if woman else ["fair", "brown"][n % 2]
	look.parts.hair = {"id": (WOMEN_HAIR if woman else MEN_HAIR)[n % 3], "color": HAIR[(n + id) % HAIR.size()]}
	look.parts.top.color = "#" + KITS[id % KITS.size()].to_html(false)
	look.parts.bottom = {"id": BOTTOMS[n % BOTTOMS.size()], "color": "#22252c"}
	return CharacterLook.sanitize(look)


func _place(r: Rider, track: RiderTrack, lane: float) -> void:
	var trail := _scene.trail
	var heading := trail.heading_at(track.distance)
	var flat := Vector3(heading.x, 0.0, heading.z).normalized()
	var pos := trail.position_at(track.distance) + Vector3(flat.z, 0.0, -flat.x) * lane
	pos.y = _scene.terrain.surface(pos.x, pos.z)
	r.global_position = pos
	r.rotation.y = atan2(flat.x, flat.z)
	r.rotation.x = -asin(clampf(heading.y, -0.5, 0.5))
	r.lean = clampf(atan(trail.curvature_at(track.distance) * track.speed * track.speed / 9.81) * 0.8, -0.35, 0.35)


func _place_tag(s: Dictionary, r: Rider, gap: float) -> void:
	var tag: Control = s.tag
	var cam := _scene.camera
	var at := r.global_position + Vector3.UP * HEAD
	if cam.is_position_behind(at) or gap < 1.5 or gap > TAG_END:
		tag.visible = false
		return
	tag.reset_size()
	var p := cam.unproject_position(at) / Vector2(_scene.view_size()) * _tags.size
	tag.position = (p - Vector2(tag.size.x * 0.5, tag.size.y)).round()
	tag.modulate.a = 1.0 - smoothstep(TAG_FADE, TAG_END, gap)


## Bunched riders' names stack upward, the nearest rider's lowest.
func _spread_tags() -> void:
	var tags: Array = _shown.values().map(func(s: Dictionary) -> Control: return s.tag).filter(func(t: Control) -> bool: return t.visible)
	tags.sort_custom(func(a: Control, b: Control) -> bool: return a.position.y > b.position.y)
	var placed: Array[Rect2] = []
	for t: Control in tags:
		var box := Rect2(t.position, t.size)
		for i in placed.size():
			for p in placed:
				if box.intersects(p):
					box.position.y = p.position.y - box.size.y
		t.position = box.position
		placed.append(box)


func _fill_list(distance: float) -> void:
	var out: Array[Dictionary] = []
	for g: Dictionary in _group.riders.values():
		if g.track.fresh:
			out.append({"name": g.name, "gap": g.track.distance - distance})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return absf(a.gap) < absf(b.gap))
	out = out.slice(0, LISTED)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.gap > b.gap)
	for i in LISTED:
		_rows[i * 2].text = str(out[i].name) if i < out.size() else ""
		_rows[i * 2 + 1].text = gap_text(out[i].gap, _imperial) if i < out.size() else ""


## How far ahead (+) or behind (-), in the rider's units.
static func gap_text(gap: float, imperial: bool) -> String:
	var n := roundi(gap * 3.28084 if imperial else gap)
	return "%s%d %s" % ["+" if n > 0 else "", n, "ft" if imperial else "m"]
