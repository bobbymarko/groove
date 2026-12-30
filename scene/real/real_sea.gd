class_name RealSea
extends MeshInstance3D
## The coast's open sea (realistic look): one sheet from the shore to the
## horizon that travels with the rider. Its level, the trail's line and the
## shore's place along the next few hundred metres go to the shader as a strip
## of numbers (one texel per SAMPLE metres), refreshed as the rider moves on,
## so the water sits exactly where TerrainStreamer's coast meets it.

const BEHIND := 160.0
const SAMPLE := 1.25
const TEXELS := 512
const REFRESH := 40.0           ## metres ridden between refreshes
const REACH := 9000.0           ## out to the horizon

static var _made: ArrayMesh      ## the sheet (see _sheet)

var terrain: TerrainStreamer
var _mat := ShaderMaterial.new()
var _img := Image.create_empty(TEXELS, 1, false, Image.FORMAT_RGBAF)
var _tex: ImageTexture
var _z0 := -INF


func setup(t: TerrainStreamer, biome: Dictionary) -> void:
	terrain = t
	name = "Sea"
	mesh = _sheet()
	_mat.shader = load("res://scene/real/real_sea.gdshader")
	var wn := FastNoiseLite.new()
	wn.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	wn.fractal_octaves = 3
	wn.frequency = 0.02
	var wt := NoiseTexture2D.new()
	wt.width = 256
	wt.height = 256
	wt.seamless = true
	wt.as_normal_map = true
	wt.bump_strength = 6.0
	wt.noise = wn
	wt.generate_mipmaps = true
	_mat.set_shader_parameter("ripples", wt)
	for k in ["deep", "shallow", "glow", "lagoon"]:
		if biome.has("sea_" + k):
			_mat.set_shader_parameter(k, biome["sea_" + k])
	_mat.set_shader_parameter("murk", float(biome.get("murk", 0.32)))
	_mat.set_shader_parameter("swell", float(biome.get("swell", 1.0)))
	_mat.set_shader_parameter("sea_len", TEXELS * SAMPLE)
	material_override = _mat
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	extra_cull_margin = 16384.0


## A grid fine near its origin and opening out with distance: x from a little
## left of the trail out to sea, z from behind the rider to far ahead.
static func _sheet() -> ArrayMesh:
	if _made != null:
		return _made                 # (the same for every coast: built once a run, never changed after)
	var xs := _spread(-60.0, REACH, 1.06, 1.5)
	var zs := _spread(-REACH * 0.4, REACH, 1.06, 1.5)
	var verts := PackedVector3Array()
	var idx := PackedInt32Array()
	for z in zs:
		for x in xs:
			verts.append(Vector3(x, 0.0, z))
	var w := xs.size()
	for j in zs.size() - 1:
		for i in w - 1:
			var a := j * w + i
			idx.append_array([a, a + w, a + 1, a + 1, a + w, a + w + 1])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	m.custom_aabb = AABB(Vector3(-REACH, -2000.0, -REACH), Vector3(REACH * 2.0, 4000.0, REACH * 2.0))
	_made = m
	return m


## Positions from a to b, step growing by `grow` away from 0 (starting at `first`).
static func _spread(a: float, b: float, grow: float, first: float) -> PackedFloat32Array:
	var out := PackedFloat32Array([0.0])
	var step := first
	var x := 0.0
	while x < b:
		x = minf(x + step, b)
		out.append(x)
		step *= grow
	x = 0.0
	step = first
	while x > a:
		x = maxf(x - step, a)
		out.insert(0, x)
		step *= grow
	return out


## Keep the sheet under the rider (snapped so its grid does not swim) and the
## shore strip current.
func follow(pos: Vector3, along: float) -> void:
	var at := Vector3(0.0, 0.0, snappedf(pos.z, 6.0))
	if at != global_position:
		global_position = at
		RenderingServer.instance_teleport(get_instance())    # a step, not motion (RealGrass._place_tiles)
	if absf(along - BEHIND - _z0) > REFRESH or _z0 == -INF:
		_refresh(along - BEHIND)


func _refresh(z0: float) -> void:
	_z0 = z0
	var t := terrain.trail
	for i in TEXELS:
		var z := z0 + i * SAMPLE
		var sh := terrain.shore_at(z)
		_img.set_pixel(i, 0, Color(t.sea_at(z), t.x_at(z), sh.x, sh.w))
	if _tex == null:
		_tex = ImageTexture.create_from_image(_img)
		_mat.set_shader_parameter("sea_tex", _tex)
	else:
		_tex.update(_img)
	_mat.set_shader_parameter("sea_z0", z0)
