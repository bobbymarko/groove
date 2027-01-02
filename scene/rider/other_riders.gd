class_name OtherRiders
extends RefCounted
## Everyone else on a group ride (R52): a Rider each on the trail with a name
## overhead, and a short list of who is how far ahead or behind. Positions come from the "Group" autoload.

const SEE := 260.0               ## metres ahead a rider is drawn
const SEE_BACK := 25.0
const PEDAL := 90.0              ## metres within which legs and wheels turn
const TAG_FADE := 90.0           ## names begin to fade here,
const TAG_END := 140.0           ## and are gone here (the list still has them)
const HEAD := 1.95               ## metres above the ground: just over a head
const TRACKS := 45.0             ## metres within which a rider leaves a tyre track and dust
const TRACK_KEEP := 140          ## samples of track each of them keeps (about 20 m),
const TRACK_KEEP_REAL := 60      ## and in the realistic look, where they lie further apart
const DUSTY := 28.0              ## metres within which their dust is drawn: past that it is a few pixels
const PUFFS := 44                ## puffs each: a rider ahead is seen through their own dust, not ours

const APART := 0.15              ## seconds between new riders: building one takes a few frames' time
const GONE_AFTER := 20.0         ## seconds out of sight, and
const GONE_PAST := 150.0         ## metres past where riders are drawn, before one is let go (and built again if they come back)
const EVERY_OTHER := 40.0        ## metres past which legs are posed every other frame
const BUNCH_PAST := 20.0         ## metres past where riders are drawn that they already have a place in the bunch (so one arrives in its lane)
const SHADOW_REACH := 12.0       ## a rider behind the camera but this near may still throw a shadow into view

const CEL := preload("res://scene/post/cel.gdshader")
const LISTED := 5
const KITS: Array[Color] = [Color("c8452f"), Color("2f6fb0"), Color("d9a02b"), Color("3f8f5a"), Color("8a4f9e"), Color("d8d9dc"), Color("d06a9a"), Color("2f9a9a")]
const MEN_HAIR: Array[String] = ["hair_short_a", "hair_messy", "hair_crop", "hair_fade", "hair_short_c"]
const WOMEN_HAIR: Array[String] = ["hair_ponytail", "hair_bob", "hair_braid", "hair_wavy", "hair_long"]
const HAIR: Array[String] = ["#33271f", "#16130f", "#6d5542"]
const BOTTOMS: Array[String] = ["bottom_shorts", "bottom_cycling"]

var list: GridContainer          ## name, gap; the ride screen places it
var _rows: Array[Label] = []
var _list_clock := 1.0
var _make_clock := APART
var _bunch := Bunch.new()
var aside := 0.0                 ## metres to the left (+X) of the middle we ride, to leave them room (RideScene)
var _scene: RideScene
var _group: Node
var _shown := {}                 ## id -> {rider, tag, look, away: seconds out of sight, owed: seconds not yet animated, near, gap: as update left them, for place_tags}
var _warmed := {}                ## id -> the look whose pictures were asked for ahead of time
const WARM := 120.0              ## metres before a rider comes into view that their pictures start loading
const WARM_PAST := 60.0          ## metres further off again before pictures loaded for nobody are let go (not at the same line: a rider riding along it would load and drop them over and over)
var _forget_in := 0              ## frames until the pictures of riders let go are dropped (their nodes go first)
var _tags: Control
var _imperial := false


func _init(scene: RideScene, group: Node) -> void:
	_scene = scene
	_group = group
	var app := scene.get_node_or_null("/root/App") if scene.is_inside_tree() else null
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
		if not _group.riders.has(id):      # gone
			_let_go(id)
	for id in _warmed.keys():
		if not _group.riders.has(id):      # left before we ever saw them: nobody is waiting for those pictures now
			_unwarm(id)
	_make_clock += delta
	var at := {Bunch.US: distance}
	for id in _group.riders:
		var t: RiderTrack = _group.riders[id].track
		# Only those who are drawn, or about to be, need room made for them: the bunch compares
		# everyone in it with everyone else each frame, and a rider 20 km up the road is in nobody's way.
		if t.fresh and t.distance - distance < SEE + BUNCH_PAST and t.distance - distance > -SEE_BACK - BUNCH_PAST:
			at[int(id)] = t.distance
	_bunch.step(at, delta)
	aside = _bunch.aside(Bunch.US)
	var cam := _scene.camera
	var frame := Engine.get_process_frames()
	for id in _group.riders:
		var g: Dictionary = _group.riders[id]
		var track: RiderTrack = g.track
		var gap := track.distance - distance
		var near := track.fresh and gap < SEE and gap > -SEE_BACK
		if not _shown.has(id) or _shown[id].look != g.look:      # new here, or with another look
			var waiting: bool = g.look.is_empty() and Time.get_ticks_msec() / 1000.0 < g.look_by
			if not waiting and track.fresh and gap < SEE + WARM and gap > -SEE_BACK - WARM:
				# (A mod person installed here is built from the mod's own file: no skin to load.)
				if _warmed.get(id) != g.look and CharacterLook.person_to_build(g.look).is_empty():
					if _warmed.has(id):
						_unwarm(id)                # another look since: the first one's pictures are for nobody
					_warmed[id] = g.look           # coming up: their skin loads now, in the background
					MhCharacter.warm(_look_for(int(id), g.look))
			elif _warmed.has(id) and not _shown.has(id) and (not track.fresh or gap > SEE + WARM + WARM_PAST or gap < -SEE_BACK - WARM - WARM_PAST):
				_unwarm(id)                    # turned away before we saw them; warmed again if they come back
			if near and not waiting and _make_clock >= APART:
				if _shown.has(id):
					_let_go(id)        # (only now: until the new one is built the old one is still who we see)
				_make_clock = 0.0
				_shown[id] = _make(int(id), str(g.name), g.look)
			elif not _shown.has(id):
				continue
		var s: Dictionary = _shown[id]
		var r: Rider = s.rider
		r.visible = near
		s.near = near
		if not near:
			s.tag.visible = false
			(s.dust as WheelDust).emitting = false
			# Long gone and far off: their rider, its pictures and its light are let go.
			s.away += delta
			if s.away > GONE_AFTER and (not track.fresh or gap > SEE + GONE_PAST or gap < -SEE_BACK - GONE_PAST):
				_let_go(id)
			continue
		s.away = 0.0
		gap += _bunch.shift(int(id))
		_place(r, track, distance + gap, _bunch.aside(int(id)) - track.aside)      # lanes count to the left, steering to the right
		if absf(gap) < PEDAL:
			s.owed += delta
			# Behind the camera nobody sees the legs turn; further off they turn every other frame.
			if cam.is_position_behind(r.global_position + Vector3.UP) and cam.global_position.distance_to(r.global_position) > SHADOW_REACH:
				s.owed = 0.0
			elif absf(gap) < EVERY_OTHER or (frame + int(id)) % 2 == 0:
				r.animate(track.cadence if track.riding else 0.0, track.speed, s.owed)
				s.owed = 0.0
		s.gap = gap
		_trail_behind(s, r, track, absf(gap))
	if _forget_in > 0:
		_forget_in -= 1
		# Pictures loaded ahead for riders still on their way are kept (they would load again, on the
		# frame the rider appears); one still loading for a rider who turned away is taken when it is in.
		if _forget_in == 0 and MhCharacter.forget_unused(_awaited()):
			_forget_in = 30
	_list_clock += delta
	if _list_clock >= 0.5:
		_list_clock = 0.0
		_fill_list(distance)


## The ride screen gives the names list a place; anyone else who makes one of these
## (a test, a mod's own lane on a solo ride) never does, and a Control with no
## parent is not freed with us.
func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and is_instance_valid(list) and list.get_parent() == null:
		list.free()


## The names over the riders. Called by the ride scene once the camera is where this frame
## looks from: placed before that, names trailed a frame behind their riders in every bend.
func place_tags() -> void:
	for id in _shown:
		var s: Dictionary = _shown[id]
		if s.near:
			_place_tag(s, s.rider, s.gap)
	_spread_tags()


## The ride came into another biome: everyone's wheels throw up its ground.
func set_ground(snow: bool, dark: bool, biome: String) -> void:
	for id in _shown:
		(_shown[id].dust as WheelDust).set_ground(snow, dark, biome)


## What a rider leaves behind, as we do: dust off the rear wheel and a tyre track.
func _trail_behind(s: Dictionary, r: Rider, track: RiderTrack, away: float) -> void:
	var rolling := away < TRACKS and track.riding
	var snow: float = _scene.snow_at(r.global_position) if rolling and _scene.real else 0.0
	# (A mod with a trail of its own hides ours: everyone's, not just our own rider's.)
	(s.dust as WheelDust).visible = _scene.dust.visible
	(s.marks as TreadMarks).visible = _scene.marks.visible
	(s.dust as WheelDust).update(track.speed if rolling and away < DUSTY and _scene.dust.visible else 0.0, _scene._rain, snow)
	if rolling and _scene.marks.visible and track.speed > 0.05:
		var marks: TreadMarks = s.marks
		marks.snow = snow
		marks.add(r.to_global(Vector3(0.0, 0.0, -0.55)), r.global_transform.basis.x, _scene.terrain.surface)


func _let_go(id: Variant) -> void:
	_warmed.erase(id)
	_shown[id].rider.queue_free()
	_shown[id].tag.queue_free()
	_shown.erase(id)
	_forget_in = 3


## The pictures warmed for this rider are no longer waited for.
func _unwarm(id: Variant) -> void:
	_warmed.erase(id)
	_forget_in = maxi(_forget_in, 3)


## The look a rider is built with: their own, or a stand-in's.
static func _look_for(id: int, look: Dictionary) -> Dictionary:
	return CharacterLook.sanitize(look) if not look.is_empty() else stand_in(id)


## The pictures of every skin warmed for a rider (MhCharacter.forget_unused keeps them).
func _awaited() -> PackedStringArray:
	var out := PackedStringArray()
	for id in _warmed:
		out.append_array(MhCharacter.skin_paths(_look_for(int(id), _warmed[id])))
	return out


func _make(id: int, rider_name: String, look: Dictionary) -> Dictionary:
	var r := Rider.new()
	r.fat_bike = _scene.snowy()      # a city bike's own choice in snow; ours may be fat by choice
	r.look = _look_for(id, look)
	_scene.rider.get_parent().add_child(r)
	light_bike(r)
	# On the bike from the first frame: legs are only turned within PEDAL metres, and a rider first
	# seen further off stood in the skeleton's rest pose (arms out, waist-deep in the trail) until then.
	r.animate(0.0, 0.0, 0.0)
	var tag := _outlined(_tags, rider_name, 600)
	tag.visible = false              # until place_tags has somewhere to put it
	var dust := WheelDust.new()
	dust.position = Vector3(0.0, 0.04, -0.62)
	dust.set_real(_scene.real != null, PUFFS)
	dust.set_ground(_scene.snowy(), _scene.dusty_dark(), _scene.biome_here())
	r.add_child(dust)
	var marks := TreadMarks.new(_scene.real != null)       # (its own place in the world; it goes when its rider does)
	marks.keep = TRACK_KEEP_REAL if _scene.real else TRACK_KEEP
	marks.lift = _scene.track_lift()
	marks.set_tyre(RideScene.tyre_width(r))
	r.add_child(marks)
	return {"rider": r, "tag": tag, "look": look, "away": 0.0, "owed": 0.0, "near": false, "gap": 0.0, "dust": dust, "marks": marks}


## Bikes are painted for the Pixel and Smooth looks, whose bands of light glare in the
## realistic one (a black tyre went pale): plain lit materials in the same colours.
## (Also for anything else painted that way: a weapon in the Apocalypse.)
static func light_bike(r: Node) -> void:
	for chain: MultiMeshInstance3D in r.find_children("*", "MultiMeshInstance3D", true, false):
		if _is_cel(chain.material_override):
			chain.material_override = _lit(chain.material_override)
	for mi: MeshInstance3D in r.find_children("*", "MeshInstance3D", true, false):
		if _is_cel(mi.material_override):
			mi.material_override = _lit(mi.material_override)
		for i in mi.get_surface_override_material_count():
			if _is_cel(mi.get_surface_override_material(i)):
				mi.set_surface_override_material(i, _lit(mi.get_surface_override_material(i)))


static func _is_cel(m: Material) -> bool:
	return m is ShaderMaterial and (m as ShaderMaterial).shader == CEL


static func _lit(cel: ShaderMaterial) -> StandardMaterial3D:
	if cel.has_meta("lit"):
		return cel.get_meta("lit")      # riders share their bikes' paints (Rider._paint), and so these
	var m := StandardMaterial3D.new()
	cel.set_meta("lit", m)
	var c: Variant = cel.get_shader_parameter("albedo")
	if c is Vector3:
		m.albedo_color = Color(c.x, c.y, c.z)
	elif c is Color:
		m.albedo_color = c
	if cel.has_meta("linear"):            # the BMX's colours are already made linear, and this material does that itself
		m.albedo_color = m.albedo_color.linear_to_srgb()
	m.vertex_color_use_as_albedo = cel.get_shader_parameter("use_vertex_color") != false
	if cel.get_shader_parameter("use_texture") == true:
		m.albedo_texture = cel.get_shader_parameter("albedo_tex")
	m.roughness = 0.6
	return m


## Text that reads over sky and leaves alike.
static func _outlined(parent: Control, text: String, weight: int) -> Label:
	var l := HudStyle.label(parent, text, 15, weight)
	l.add_theme_color_override("font_outline_color", Color(HudStyle.INK, 0.6))
	l.add_theme_constant_override("outline_size", 6)
	return l


## Someone for a rider whose look isn't known (an older Groove or server): the same person for the same id.
## Few skins, since each is some 22 MB of video memory.
static func stand_in(id: int) -> Dictionary:
	var woman := id % 2 == 1
	var n := id / 2
	var look := CharacterLook.default_look("female" if woman else "male")
	look.skin = ["tan", "dark"][n % 2] if woman else ["fair", "brown"][n % 2]
	look.parts.hair = {"id": (WOMEN_HAIR[n % WOMEN_HAIR.size()] if woman else MEN_HAIR[n % MEN_HAIR.size()]), "color": HAIR[(n + id) % HAIR.size()]}
	look.parts.top.color = "#" + KITS[id % KITS.size()].to_html(false)
	look.parts.bottom = {"id": BOTTOMS[n % BOTTOMS.size()], "color": "#22252c"}
	return CharacterLook.sanitize(look)


func _place(r: Rider, track: RiderTrack, along: float, lane: float) -> void:
	r.ride_along(_scene.trail, _scene.terrain, along, lane, track.speed)


func _place_tag(s: Dictionary, r: Rider, gap: float) -> void:
	var tag: Control = s.tag
	var cam := _scene.camera
	var at := r.global_position + Vector3.UP * HEAD
	# (These two see riders behind us as well: their names fade out where they do.)
	var both: bool = _scene.view in ["second", "side"]
	var seen := not (cam.is_position_behind(at) or (absf(gap) if both else gap) < 1.5 or gap > TAG_END)
	tag.visible = seen               # (set once: shown and hidden again every frame, each was a redraw of the name)
	if not seen:
		return
	tag.reset_size()
	var p := cam.unproject_position(at) / Vector2(_scene.view_size()) * _tags.size
	tag.position = (p - Vector2(tag.size.x * 0.5, tag.size.y)).round()
	tag.modulate.a = 1.0 - (smoothstep(TAG_FADE, TAG_END, gap) if gap > 0.0 else smoothstep(SEE_BACK * 0.6, SEE_BACK, -gap))


## Bunched riders' names stack upward, the nearest rider's lowest.
func _spread_tags() -> void:
	if _shown.size() < 2:
		return
	var tags: Array[Control] = []
	for id in _shown:
		if _shown[id].tag.visible:
			tags.append(_shown[id].tag)
	if tags.size() < 2:
		return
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
