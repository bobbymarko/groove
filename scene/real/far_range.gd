class_name FarRange
extends MeshInstance3D
## The horizon for the realistic look: a ring of mountains 2.5-9 km out,
## built once from ridged noise, travelling with the rider (so it never gets
## nearer), set low enough that the near terrain always hides its foot.

const NEAR_RING := 2400.0
const FAR_RING := 9300.0
const RING_COUNT := 34    ## closer together near the rider
const AROUND := 1080      ## about 14 m between points at the near ring, 54 m at the far one: ridgelines stay sharp
const REACH := 10000.0   ## the camera's far plane when the range is up: past its outer ring

var _mat := ShaderMaterial.new()


## height: tallest peaks (m); look: the biome's colours and snow line.
func build(height: float, biome: Dictionary) -> void:
	var ridge := FastNoiseLite.new()
	ridge.seed = 31
	ridge.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	ridge.fractal_octaves = 5
	ridge.fractal_gain = 0.42
	ridge.fractal_weighted_strength = 0.2      # crests stay jagged, valley floors smooth
	ridge.frequency = 0.00031
	ridge.domain_warp_enabled = true            # ridges wander and fork
	ridge.domain_warp_amplitude = 420.0
	ridge.domain_warp_frequency = 0.0005
	ridge.domain_warp_fractal_octaves = 3
	var massif := FastNoiseLite.new()           # where the high ground stands
	massif.seed = 77
	massif.frequency = 0.00016
	massif.fractal_octaves = 2
	# A second, finer fold breaks long crests into spurs and saddles.
	# Sample in the mountain's local coordinates so it follows the rider.
	var folds := FastNoiseLite.new()
	folds.seed = 117
	folds.frequency = 0.00094
	folds.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	folds.fractal_octaves = 3
	folds.fractal_gain = 0.38
	var sea := str(biome.get("water", "")) == "sea"
	var desert: bool = biome.get("ground", "") == "desert"
	var prominence := smoothstep(340.0, 680.0, height)
	# Winter and desert already have much taller base ranges.
	var high := lerpf(1.50, 1.19, smoothstep(800.0, 1350.0, height))
	var verts := PackedVector3Array()
	var idx := PackedInt32Array()
	verts.resize(RING_COUNT * (AROUND + 1))
	var vi := 0
	for ri in RING_COUNT:
		var r := NEAR_RING * pow(FAR_RING / NEAR_RING, float(ri) / float(RING_COUNT - 1))
		var rise := smoothstep(NEAR_RING, 4450.0, r)
		var alpine := smoothstep(3650.0, 6350.0, r)
		var uplift := lerpf(1.0, lerpf(0.81, high, alpine), prominence)
		for a in AROUND + 1:
			var ang := TAU * float(a % AROUND) / AROUND
			var p := Vector3(cos(ang) * r, 0.0, sin(ang) * r)
			var v := ridge.get_noise_2d(p.x, p.z) * 0.5 + 0.5
			var m := smoothstep(-0.45, 0.5, massif.get_noise_2d(p.x, p.z))
			# A lower front range leaves gaps for the taller backbone.
			# Keep dunes low and avoid turning every ridge into a peak.
			var fold := folds.get_noise_2d(p.x * 1.25 + p.z * 0.18, p.z * 0.76)
			var crest := smoothstep(0.47, 0.97, v)
			var spur := fold * crest * (0.027 + 0.057 * alpine) * prominence
			v -= lerpf(0.21, 0.042, alpine) * smoothstep(0.7, 1.0, v)
			var ridge_h := pow(maxf(0.0, v + spur), 1.52)
			if desert:
				# Resistant beds make wider shoulders and blunt sandstone tops.
				ridge_h = lerpf(ridge_h, smoothstep(0.08, 0.98, ridge_h) * 0.83, 0.57)
			p.y = -60.0 + rise * ridge_h * height * lerpf(0.43, 1.29, m) * uplift
			if sea:
				# The coast: the sea fills the right-hand side of the world (+x), mountains only inland.
				p.y = lerpf(p.y, -600.0, smoothstep(-0.45, 0.0, cos(ang)))
			verts[vi] = p
			vi += 1
	for ri in RING_COUNT - 1:
		for a in AROUND:
			var i0 := ri * (AROUND + 1) + a
			var i1 := i0 + AROUND + 1
			idx.append_array([i0, i1, i0 + 1, i0 + 1, i1, i1 + 1])
	# Normals from each point's neighbours round the ring and in and out.
	var norms := PackedVector3Array()
	norms.resize(verts.size())
	# Local relief in metres relative to neighbouring ground. Store it
	# with the mesh for sheltered snow, ambient shade and valley mist.
	var relief_uv := PackedVector2Array()
	relief_uv.resize(verts.size())
	for ri in RING_COUNT:
		var row := ri * (AROUND + 1)
		var inner := maxi(ri - 1, 0) * (AROUND + 1)
		var outer := mini(ri + 1, RING_COUNT - 1) * (AROUND + 1)
		for a in AROUND + 1:
			var round_by := verts[row + (a + 1) % AROUND] - verts[row + (a + AROUND - 1) % AROUND]
			var out_by := verts[outer + a] - verts[inner + a]
			var nn := round_by.cross(out_by).normalized()
			norms[row + a] = nn if nn.y > 0.0 else -nn
			var neighbours := verts[row + (a + 7) % AROUND].y + verts[row + (a + AROUND - 7) % AROUND].y
			neighbours += verts[outer + a].y + verts[inner + a].y
			var hollow := neighbours * 0.25 - verts[row + a].y
			relief_uv[row + a] = Vector2(hollow, 0.0)
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	arr[Mesh.ARRAY_INDEX] = idx
	arr[Mesh.ARRAY_TEX_UV] = relief_uv
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	mesh = am
	_mat.shader = load("res://scene/real/far_range.gdshader")
	if biome.has("range_rock"):
		_mat.set_shader_parameter("rock", biome.range_rock)
	if biome.has("range_scrub"):
		_mat.set_shader_parameter("scrub", biome.range_scrub)
	_mat.set_shader_parameter("snow_line", float(biome.get("snow_line", 9999.0)))
	# Woods up the lower half of the peaks, never into the snow.
	SurfaceTex.far_woods(_mat, biome)
	_mat.set_shader_parameter("tree_line", minf(-60.0 + height * 0.5, float(biome.get("snow_line", 9999.0)) - 150.0))
	material_override = _mat
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## Lit by hand the way the terrain is lit by the engine: the sun (or moon) as
## RideScene set it, plus the sky's light in shade, so the range matches the
## near land at every hour.
func set_light(sun_light: Color, daylight: float, rain: float, mist := 0.0) -> void:
	# After dark the moon's blue in full, as the engine takes a light's colour
	# (linear): the plain numbers left the range cream above blue snow.
	var c := Vector3(sun_light.r, sun_light.g, sun_light.b)
	_mat.set_shader_parameter("sun_light", c.lerp(c * Vector3(0.55, 0.67, 1.0), 1.0 - daylight))
	var sky := Color(0.32, 0.38, 0.5).lerp(Color(0.42, 0.44, 0.48), rain) * lerpf(0.03, 1.0, daylight)
	_mat.set_shader_parameter("sky_light", Vector3(sky.r, sky.g, sky.b))
	# The range is drawn without the scene's fog (whose clear-day density would
	# bury it); rain's thick fog it takes, or it stood out dark behind woods
	# already pale with rain, and the woods read as silver against it.
	_mat.set_shader_parameter("murk", RealLook.RAIN_FOG * rain)
	# Morning mist lies in the valleys: the range's foot pales into it, its tops stand clear.
	_mat.set_shader_parameter("mist", mist)


func follow(pos: Vector3) -> void:
	global_position = Vector3(pos.x, pos.y - 20.0, pos.z)
