class_name RealGrass
extends Node3D
## The realistic look's meadow. Instead of baking grass into every terrain
## chunk, three rings of tufts follow the eye: fine blades within a few metres,
## coarser ones to ~24 m, the coarsest to ~56 m. Each ring is a square block of
## small tiles that all share one MultiMesh (a grid of tuft slots) and step
## along with the eye a tile at a time; only the tiles its ring actually
## reaches are shown. The shader makes every tuft from its slot's place in the
## world, so nothing changes as tiles step.
## The rings are one meadow, not three: each ring's slots are twice as far
## apart as the last's, and a coarser ring's tuft IS one of the finer ring's
## (the same root, blades, lean and colour, from the same numbers). Nearer the
## eye more tufts stand between the ones already there and every blade grows
## thinner; no tuft is ever swapped for another (real_grass.gdshader).
## What the shader cannot know, the ground, is kept in a small "field" texture
## round the eye, one texel a metre: height, distance from the trail, how thick
## grass grows there (none in water, little in snow) and which biome's grass it
## is. It scrolls with the rider: only the rows that come into range are worked out.

const FIELD := 128                 ## texels across the field texture (metres)
const BUDGET_USEC := 1200          ## time a frame may spend filling the field
## The rings: tile size and tiles a side, slot pitch (each ring's twice the
## last's: the shader counts on it), rows a blade, blade width, tuft radius,
## where the ring's own tufts are gone and the next ring takes over the rest
## (they shrink away one by one over the `fade` metres before), flower size.
const OUTER_FADE := 0.36           ## the last ring's tufts thin away over this share of its reach
const BLADES := 5                  ## blades every ring's tuft has
## Nearer rings add more (RealQuality's `blades`): the ones past BLADES narrow away
## before the ring that draws them ends (VERTEX.y says which), so the near meadow
## is thick with fine blades and nothing is swapped on the way.
## The far ring (24-56 m) draws each tuft as an upright card showing a stretch
## of many fine blades (assets/textures/grass_card.png, tools/bake_grass_card.gd):
## past about 30 m a blade is under a pixel, so a few broad blades a tuft read
## as separate spiky clumps where the near meadow is a continuous field; the
## card's smaller copies average its fine blades instead. Blades and cards
## overlap over CARD_BAND metres either side of the middle ring's end and
## cross-fade there by dither, as the trees' versions do.
const CARD_WIDTH := 1.5            ## metres (the far ring's tufts are a metre apart: the cards overlap)
const CARD_BAND := 3.0
const CARD_TEX := "res://assets/textures/grass_card.png"
const RINGS := [
	{"tile": 4.0, "side": 6, "pitch": 0.25, "rows": 2, "width": 0.0068, "radius": 0.16, "out": 9.0, "fade": 6.0, "flower": 0.8},
	{"tile": 10.0, "side": 8, "pitch": 0.5, "rows": 2, "width": 0.0155, "radius": 0.42, "out": 24.0, "fade": 13.0, "flower": 1.3},
	{"tile": 20.0, "side": 8, "pitch": 1.0, "rows": 1, "width": 0.06, "radius": 0.6, "out": 56.0, "fade": 8.0, "flower": 0.0},
]

var terrain: TerrainStreamer
var _rings: Array = []               ## RINGS as this quality tier has them (RealQuality.grass_rings)
var _image: Image
var _texture: ImageTexture
var _origin := Vector2i(1 << 30, 0)   ## the field's lowest corner (world metres)
var _rows: Array[Vector3i] = []       ## rows and columns waiting to be worked out: (axis 0 x / 1 z, index, how far along it is done)
var _tiles: Array = []                ## per ring: its MultiMeshInstance3Ds
var _cells: Array[Vector2i] = []      ## per ring: the tile the eye was last in
var _eye := Vector3(INF, INF, INF)    ## where the eye was when the tiles were last sorted out
var _materials: Array[ShaderMaterial] = []
var _first := true
var _sort_eye := Vector2.ZERO        ## the eye _row_further sorts by
var eye_override := Vector3.INF      ## tooling: the meadow follows this point, not the camera (RideScene.debug_lod_back)


func _init(t: TerrainStreamer, noise: Texture2D, biomes: Array[String]) -> void:
	terrain = t
	name = "RealGrass"
	_rings = RealQuality.grass_rings(RINGS)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("grassnear=") and not _rings.is_empty():
			# Tooling: the finest ring alone out to this many metres, the picture the coarser rings should match.
			var reach := float(a.trim_prefix("grassnear="))
			_rings = [(_rings[0] as Dictionary).duplicate()]
			_rings[0]["out"] = reach
			_rings[0]["fade"] = 0.01
			_rings[0]["side"] = int(ceil(reach * 2.0 / float(_rings[0].tile))) + 2
	# The outermost ring thins away over a long stretch (Bob, 2026-11-27: grass
	# kept popping in some 50 m ahead, where each tuft grew in over 1.6 m of
	# road): with the shader's slow growth below, a tuft takes ~8 m to stand.
	if not _rings.is_empty():
		var last: Dictionary = _rings[-1]
		last["fade"] = maxf(float(last.fade), float(last.out) * OUTER_FADE)
	# A tile is a whole number of slots, so every ring's slots sit on one grid across its tiles.
	for ring: Dictionary in _rings:
		ring["tile"] = roundf(float(ring.tile) / float(ring.pitch)) * float(ring.pitch)
	_image = Image.create(FIELD, FIELD, false, Image.FORMAT_RGBAF)
	_texture = ImageTexture.create_from_image(_image)
	var shader := load("res://scene/real/real_grass.gdshader") as Shader
	# Each biome's grass (the field says which one a spot has).
	var tips := PackedVector3Array()
	var heights := PackedFloat32Array()
	var shares := PackedFloat32Array()
	var matched := PackedFloat32Array()
	var counts := PackedFloat32Array()
	var flowers := PackedVector3Array()
	flowers.resize(32)
	var roots := PackedVector4Array()
	for i in 8:
		var b: Dictionary = RealFlora.BIOMES[biomes[mini(i, biomes.size() - 1)]]
		var c: Color = b.grass
		tips.append(Vector3(c.r, c.g, c.b))
		heights.append(float(b.grass_h))
		var fl: Array = b.get("flowers", [])
		shares.append(float(b.get("flower_share", 0.0)))
		counts.append(float(mini(fl.size(), 4)))
		matched.append(1.0 if str(b.get("ground", "grass")) == "grass" else 0.0)
		for k in mini(fl.size(), 4):
			flowers[i * 4 + k] = Vector3(fl[k].r, fl[k].g, fl[k].b)
		# Roots take the scanned ground's colour (SurfaceTex), the meadow's beyond its last ring.
		var field: Variant = SurfaceTex.grass_field(c)
		roots.append(Vector4(-1.0, -1.0, -1.0, -1.0) if field == null else
				Vector4(field.x, field.y, field.z, clampf(float(b.get("grass_density", 0.0)), 0.0, 1.0)))
	var meadow_end := float(_rings[_rings.size() - 1].out) if not _rings.is_empty() else 56.0
	var meadow_thin := Vector2(float(_rings[0].out) - float(_rings[0].fade), float(_rings[0].out)) if _rings.size() > 1 else Vector2(meadow_end, meadow_end + 1.0)
	if terrain._material is ShaderMaterial:
		(terrain._material as ShaderMaterial).set_shader_parameter("meadow_end", meadow_end)
		(terrain._material as ShaderMaterial).set_shader_parameter("meadow_thin", meadow_thin)
	# What the rings share (a missing ring repeats the last one's).
	var outs := PackedFloat32Array()
	var fades := PackedFloat32Array()
	var widths := PackedFloat32Array()
	var radii := PackedFloat32Array()
	var flower_sizes := PackedFloat32Array()
	for i in 3:
		var ring: Dictionary = _rings[mini(i, _rings.size() - 1)] if not _rings.is_empty() else RINGS[i]
		outs.append(float(ring.out))
		fades.append(float(ring.fade))
		widths.append(float(ring.width))
		radii.append(float(ring.radius))
		flower_sizes.append(float(ring.flower))
	var cards := _rings.size() == 3
	for r in _rings.size():
		var ring: Dictionary = _rings[r]
		var mat := ShaderMaterial.new()
		mat.shader = shader
		mat.set_shader_parameter("field", _texture)
		mat.set_shader_parameter("noise_tex", noise)
		mat.set_shader_parameter("field_size", float(FIELD))
		mat.set_shader_parameter("pitch", float(_rings[0].pitch))
		mat.set_shader_parameter("level", r)
		mat.set_shader_parameter("levels", _rings.size())
		mat.set_shader_parameter("ring_out", outs)
		mat.set_shader_parameter("ring_fade", fades)
		mat.set_shader_parameter("ring_width", widths)
		mat.set_shader_parameter("ring_radius", radii)
		mat.set_shader_parameter("ring_flower", flower_sizes)
		mat.set_shader_parameter("trail_half_width", TerrainStreamer.TRAIL_HALF_WIDTH)
		mat.set_shader_parameter("groove_depth", TerrainStreamer.GROOVE_DEPTH)
		mat.set_shader_parameter("bank_width", TerrainStreamer.BANK_WIDTH)
		mat.set_shader_parameter("tip_color", tips)
		mat.set_shader_parameter("blade_height", heights)
		mat.set_shader_parameter("flower_share", shares)
		mat.set_shader_parameter("flower_count", counts)
		mat.set_shader_parameter("on_grass", matched)
		mat.set_shader_parameter("flower_color", flowers)
		mat.set_shader_parameter("root_ground", roots)
		mat.set_shader_parameter("meadow_end", meadow_end)
		mat.set_shader_parameter("meadow_thin", meadow_thin)
		mat.set_shader_parameter("card_band", CARD_BAND if cards else 0.0)
		var card := cards and r == 2
		if card:
			mat.set_shader_parameter("card", true)
			mat.set_shader_parameter("card_tex", load(CARD_TEX))
			mat.set_shader_parameter("card_width", CARD_WIDTH)
		_materials.append(mat)
		var tile := float(ring.tile)
		var pitch := float(ring.pitch)
		var has_flowers := counts.count(0.0) != counts.size()
		var middle := int((_rings[mini(1, _rings.size() - 1)] as Dictionary).blades)
		# A close flower costs 23 vertices. Submit one candidate per four
		# slots where the tile fits whole groups, sharing the middle root.
		var sparse := r == 0 and has_flowers and _rings.size() > 1 and roundi(tile / pitch) % 2 == 0
		var heads: MultiMesh
		if sparse:
			heads = _slots(tile, 2.0 * pitch, _tuft(ring, mat, true, 0))
			mat.set_shader_parameter("sparse_flowers", true)
		if sparse or not has_flowers:
			ring["flower"] = 0.0
		var mm := _slots(tile, pitch, _card(mat) if card else _tuft(ring, mat, r == 0, int(ring.blades), middle))
		var ring_tiles: Array[MultiMeshInstance3D] = []
		for i in int(ring.side) * int(ring.side):
			var mmi := MultiMeshInstance3D.new()
			mmi.multimesh = mm
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			# The shader lifts the tufts onto the ground: allow for hills within a tile.
			mmi.custom_aabb = AABB(Vector3(-1.0, -40.0, -1.0), Vector3(float(ring.tile) + 2.0, 80.0, float(ring.tile) + 2.0))
			mmi.add_to_group("grass")
			mmi.add_to_group("grass_ring%d" % _tiles.size())
			add_child(mmi)
			if heads:
				var blooms := MultiMeshInstance3D.new()
				blooms.multimesh = heads
				blooms.custom_aabb = mmi.custom_aabb
				blooms.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				blooms.add_to_group("grass")
				mmi.add_child(blooms)
			ring_tiles.append(mmi)
		_tiles.append(ring_tiles)
		_cells.append(Vector2i(1 << 30, 0))


## One tuft: blades fanned out from a small patch, and a flower head (shown on few).
## Every ring's tuft has the same blades (one seed): only the rows a blade is
## cut into and the flower's petals differ (fine: the nearest ring's).
## Vertex data for the shader: VERTEX xz the blade's foot in the tuft (-1..1), y the last ring
## it is for (0 all, 1 the middle one, 2 the nearest),
## UV x across the blade (-1, 1; 0 at the tip) and y along it, UV2 x the way it
## leans (radians) and y its height share, COLOR r bend, g width share (a flower:
## its corner), b 1 on a flower head and 0.5 on its stalk, a a little shade of its own.
static func _tuft(ring: Dictionary, mat: Material, fine: bool, blades := BLADES, middle := BLADES) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5154
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var uv2s := PackedVector2Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()
	var extra := RandomNumberGenerator.new()     # the added blades: the shared ones and the flower keep their own numbers
	extra.seed = 911
	var shared := rng
	for i in blades:
		rng = shared if i < BLADES else extra
		var a := rng.randf() * TAU
		var foot := Vector3(cos(a), 0.0, sin(a)) * sqrt(rng.randf())
		foot.y = 0.0 if i < BLADES else (1.0 if i < middle else 2.0)
		var lean := a + rng.randf_range(-0.7, 0.7)
		var tall := rng.randf_range(0.55, 1.15)
		var c := Color(rng.randf_range(0.15, 0.75), rng.randf_range(0.7, 1.2), 0.0, rng.randf())
		# A short or straight blade needs no intermediate bend. The seed is
		# shared across rings, so its silhouette survives the handover.
		var rows := int(ring.rows)
		if tall * c.r < 0.2 and rows > 1:
			rows = 1
			c.g = minf(c.g * 1.22, 1.45)
		var first := verts.size()
		for r in rows:
			# Keep the bend high on the stalk so tall tips can arch
			# back down. The same curve is used on both blade rings.
			var k := float(r) / float(rows) * 1.05
			for s: float in [-1.0, 1.0]:
				verts.append(foot)
				uvs.append(Vector2(s, k))
				uv2s.append(Vector2(lean, tall))
				cols.append(c)
		verts.append(foot)
		uvs.append(Vector2(0.0, 1.0))
		uv2s.append(Vector2(lean, tall))
		cols.append(c)
		for r in rows - 1:
			var q := first + r * 2
			idx.append_array(PackedInt32Array([q, q + 2, q + 1, q + 1, q + 2, q + 3]))
		var top := first + (rows - 1) * 2
		idx.append_array(PackedInt32Array([top, top + 2, top + 1]))
	if float(ring.flower) > 0.0:
		# A flower: a thin stalk from the root (one triangle; COLOR.b 0.5 marks
		# it: a blade that stands only where the tuft carries a flower), and a
		# head of five petals with gaps between them (COLOR.b 1;
		# UV.x and COLOR.g are the corner in the head's disc, 0 at its middle).
		var first := verts.size()
		for s: float in [-1.0, 1.0, 0.0]:
			verts.append(Vector3.ZERO)
			uvs.append(Vector2(s, 0.0 if s != 0.0 else 1.0))
			uv2s.append(Vector2(0.0, 1.12))
			cols.append(Color(0.0, 0.3, 0.5, 0.5))
		idx.append_array(PackedInt32Array([first, first + 2, first + 1]))
		# Only selected heads stand in the shader.
		if fine:
			for k in 5:
				var a := TAU * float(k) / 5.0
				first = verts.size()
				# A petal: widest two thirds of the way out, then drawn in to a blunt tip.
				for corner: Vector2 in [Vector2.ZERO, Vector2.from_angle(a - 0.5) * 0.68, Vector2.from_angle(a + 0.5) * 0.68, Vector2.from_angle(a)]:
					verts.append(Vector3.ZERO)
					uvs.append(Vector2(corner.x, 1.0))
					uv2s.append(Vector2(0.0, 1.0))
					cols.append(Color(0.2, corner.y * 0.5 + 0.5, 1.0, 0.5))
				idx.append_array(PackedInt32Array([first, first + 1, first + 2, first + 1, first + 3, first + 2]))
		else:
			# Past the nearest ring a head is a few pixels: one five-sided disc round its middle.
			first = verts.size()
			for k in 6:
				var corner := Vector2.ZERO if k == 0 else Vector2.from_angle(TAU * float(k) / 5.0) * 0.9
				verts.append(Vector3.ZERO)
				uvs.append(Vector2(corner.x, 1.0))
				uv2s.append(Vector2(0.0, 1.0))
				cols.append(Color(0.2, corner.y * 0.5 + 0.5, 1.0, 0.5))
			for k in 5:
				idx.append_array(PackedInt32Array([first, first + 1 + k, first + 1 + (k + 1) % 5]))
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_TEX_UV] = uvs
	arr[Mesh.ARRAY_TEX_UV2] = uv2s
	arr[Mesh.ARRAY_COLOR] = cols
	arr[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	m.surface_set_material(0, mat)
	return m


## The far ring's tuft: one upright card (the shader turns it to face the eye
## and sizes it). UV x across (-1, 1), y up (0 root, 1 top); COLOR as a blade's.
static func _card(mat: Material) -> ArrayMesh:
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO])
	arr[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2(-1, 0), Vector2(1, 0), Vector2(1, 1), Vector2(-1, 1)])
	arr[Mesh.ARRAY_TEX_UV2] = PackedVector2Array([Vector2(0, 1), Vector2(0, 1), Vector2(0, 1), Vector2(0, 1)])
	arr[Mesh.ARRAY_COLOR] = PackedColorArray([Color(0, 1, 0, 0.5), Color(0, 1, 0, 0.5), Color(0, 1, 0, 0.5), Color(0, 1, 0, 0.5)])
	arr[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 0, 2, 3])
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	m.surface_set_material(0, mat)
	return m


## A tile's worth of tuft slots on the grid.
static func _slots(tile: float, pitch: float, mesh: Mesh) -> MultiMesh:
	var n := int(round(tile / pitch))
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = n * n
	for j in n:
		for i in n:
			mm.set_instance_transform(j * n + i, Transform3D(Basis.IDENTITY, Vector3((i + 0.5) * pitch, 0.0, (j + 0.5) * pitch)))
	return mm


func _process(_delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var eye := cam.global_position if eye_override == Vector3.INF else eye_override
	if eye.distance_squared_to(_eye) > 0.25:
		_eye = eye
		_place_tiles(eye)
	_scroll_field(Vector2i(roundi(eye.x), roundi(eye.z)))
	_fill_field(Vector2(eye.x, eye.z))


## Step each ring's tiles to stay centred on the eye, and show only the tiles
## its tufts can stand in (between where the ring before it ends and its own end).
func _place_tiles(eye: Vector3) -> void:
	for r in _rings.size():
		var ring: Dictionary = _rings[r]
		var tile := float(ring.tile)
		var side := int(ring.side)
		var cell := Vector2i(roundi(eye.x / tile), roundi(eye.z / tile))
		var ring_tiles: Array = _tiles[r]
		if cell != _cells[r] or absf(eye.y - (ring_tiles[0] as Node3D).global_position.y) > 16.0:
			_cells[r] = cell
			for i in ring_tiles.size():
				var mmi := ring_tiles[i] as MultiMeshInstance3D
				mmi.global_position = Vector3((cell.x - side / 2 + i % side) * tile, eye.y, (cell.y - side / 2 + i / side) * tile)
				# The tufts stand where they stood (each is placed by its own world
				# spot), only the tiles changed hands: tell the renderer the tile
				# jumped, or TAA reads the jump as motion and the near meadow
				# flashes for a frame at every step (one ring-0 tile, 4 m).
				RenderingServer.instance_teleport(mmi.get_instance())
				for blooms: MultiMeshInstance3D in mmi.get_children():
					RenderingServer.instance_teleport(blooms.get_instance())
		var inner := float(_rings[r - 1].out) if r > 0 else 0.0
		var outer := float(ring.out)
		if _rings.size() == 3:              # blades and cards overlap round the middle ring's end
			if r == 1:
				outer += CARD_BAND
			elif r == 2:
				inner -= CARD_BAND
		var e := Vector2(eye.x, eye.z)
		for i in ring_tiles.size():
			var node := ring_tiles[i] as Node3D
			# (the corner it was stepped to above: no need to ask the node)
			var lo := Vector2((cell.x - side / 2 + i % side) * tile, (cell.y - side / 2 + i / side) * tile)
			var near := e.clamp(lo, lo + Vector2(tile, tile)).distance_to(e)
			var far := maxf(maxf(e.distance_to(lo), e.distance_to(lo + Vector2(tile, tile))), maxf(e.distance_to(lo + Vector2(tile, 0.0)), e.distance_to(lo + Vector2(0.0, tile))))
			node.visible = near < outer and far > inner


## Move the field with the eye; rows and columns that come into range are
## emptied (no grass) and queued for working out.
func _scroll_field(centre: Vector2i) -> void:
	var origin := centre - Vector2i(FIELD / 2, FIELD / 2)
	if origin == _origin:
		return
	var old := _origin
	_origin = origin
	if absi(origin.x - old.x) >= FIELD or absi(origin.y - old.y) >= FIELD:
		_image.fill(Color(0, 0, 0, 0))
		_rows.clear()
		for z in range(origin.y, origin.y + FIELD):
			_rows.append(Vector3i(1, z, -(1 << 30)))
		return
	var xs := range(old.x + FIELD, origin.x + FIELD) if origin.x > old.x else range(origin.x, old.x)
	for x: int in xs:
		_image.fill_rect(Rect2i(posmod(x, FIELD), 0, 1, FIELD), Color(0, 0, 0, 0))
		_rows.append(Vector3i(0, x, -(1 << 30)))
	var zs := range(old.y + FIELD, origin.y + FIELD) if origin.y > old.y else range(origin.y, old.y)
	for z: int in zs:
		_image.fill_rect(Rect2i(0, posmod(z, FIELD), FIELD, 1), Color(0, 0, 0, 0))
		_rows.append(Vector3i(1, z, -(1 << 30)))       # from the field's low edge (x can be negative)


## Work out waiting rows, nearest the eye first, within this frame's time (a
## row can stop part way and carry on next frame: its z says how far it got).
func _fill_field(eye: Vector2) -> void:
	if _rows.is_empty():
		return
	var t0 := Time.get_ticks_usec()
	var budget := BUDGET_USEC * (40 if _first else 1)     # the first frame may take longer: grass at once
	_first = false
	if _rows.size() > 1:
		_sort_eye = eye
		_rows.sort_custom(_row_further)
	var wrote := false
	while not _rows.is_empty() and Time.get_ticks_usec() - t0 < budget:
		var job: Vector3i = _rows.pop_back()
		var along_x := job.x == 1                 # a row of constant z runs along x
		var lo := _origin.x if along_x else _origin.y
		var fixed_lo := _origin.y if along_x else _origin.x
		if job.y < fixed_lo or job.y >= fixed_lo + FIELD:
			continue                              # left the field before its turn came
		var k := maxi(job.z, lo)
		while k < lo + FIELD:
			var x := k if along_x else job.y
			var z := job.y if along_x else k
			var g := terrain.grass_at(float(x), float(z))
			_image.set_pixel(posmod(x, FIELD), posmod(z, FIELD), Color(g.x, g.y, g.z, g.w))
			wrote = true
			k += 1
			if k % 16 == 0 and Time.get_ticks_usec() - t0 >= budget:
				break
		if k < lo + FIELD:
			_rows.append(Vector3i(job.x, job.y, k))
	if wrote:                  # (rows that left the field before their turn wrote nothing: no upload for them)
		_texture.update(_image)


## Sorts the waiting rows furthest from the eye first (the nearest is popped off the end).
func _row_further(a: Vector3i, b: Vector3i) -> bool:
	return absf(float(a.y) - (_sort_eye.x if a.x == 0 else _sort_eye.y)) > absf(float(b.y) - (_sort_eye.x if b.x == 0 else _sort_eye.y))
