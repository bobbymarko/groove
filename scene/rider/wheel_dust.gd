class_name WheelDust
extends CPUParticles3D
## Puffs kicked up behind the rear wheel: dust on dirt, spray on snow. Sits at
## the rear contact patch; emits while the bike is rolling, harder when fast.

## The realistic look's dust: each biome's dry trail in the air (linear, a little
## paler than the trail itself) and how much of it a wheel raises there. A wood's
## floor is damp and gives little; a desert's a lot.
const REAL := {
	"summer": [Color(0.40, 0.35, 0.28), 0.55], "autumn": [Color(0.38, 0.32, 0.25), 0.45],
	"spring": [Color(0.36, 0.32, 0.26), 0.35], "birchwood": [Color(0.38, 0.34, 0.28), 0.45],
	"desert": [Color(0.55, 0.45, 0.34), 1.0], "canyon": [Color(0.56, 0.36, 0.25), 1.0],
	"dunes": [Color(0.58, 0.45, 0.3), 0.8], "alpine": [Color(0.38, 0.35, 0.31), 0.6],
	"coast": [Color(0.46, 0.41, 0.33), 0.6], "tropical": [Color(0.42, 0.31, 0.22), 0.4],
	"apocalypse": [Color(0.13, 0.12, 0.11), 0.9],
}
const REAL_SNOW := Color(0.82, 0.86, 0.92)
const PUFFS := 110
const REAL_ALPHA := 0.42                ## the thickest a single puff gets

var _snow := false
var _real := false
var _biome := ""
var _thick := 1.0
var _snow_k := 0.0             ## realistic: how snowy the ground under the wheel is, eased
var _damp_was := -1.0          ## what the puffs were last told: only said again when it changes
var _k_was := -1.0


func _init() -> void:
	emitting = false
	lifetime = 1.1
	local_coords = false                      # puffs stay where they were kicked up
	emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	direction = Vector3(0.0, 0.7, -1.0)       # up and back
	gravity = Vector3(0.0, 0.25, 0.0)         # drifts up a little as it thins
	initial_velocity_min = 0.6
	initial_velocity_max = 1.4
	damping_min = 0.6
	damping_max = 1.0
	scale_amount_min = 0.5
	scale_amount_max = 1.0
	var grow := Curve.new()
	grow.add_point(Vector2(0.0, 0.4))
	grow.add_point(Vector2(1.0, 1.6))
	scale_amount_curve = grow
	var quad := QuadMesh.new()
	quad.size = Vector2(0.28, 0.28)
	mesh = quad
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = _soft_disc()
	material_override = m
	amount = 30
	emission_sphere_radius = 0.1
	spread = 40.0


## The realistic look: soft lit dust (wheel_dust.gdshader). Snow or dirt is then
## asked of the ground under the wheel (`snow` in update), not of the scene.
## `puffs`: how many hang at once (fewer, each thicker, for the other riders of a group).
func set_real(on: bool, puffs := PUFFS) -> void:
	if not on or _real:
		return
	_real = true
	var m := ShaderMaterial.new()
	m.shader = load("res://scene/rider/wheel_dust.gdshader")
	m.set_shader_parameter("puff", noise())
	material_override = m
	amount = puffs
	_thick = pow(float(PUFFS) / puffs, 0.6)
	lifetime = 2.2
	randomness = 0.5
	emission_sphere_radius = 0.07
	direction = Vector3(0.0, 0.9, -0.6)
	spread = 48.0
	gravity = Vector3(0.0, 0.05, 0.0)
	damping_min = 0.9
	damping_max = 1.6
	scale_amount_min = 0.8
	scale_amount_max = 1.7
	anim_offset_max = 1.0          # (each puff's own number, for the shader)
	var grow := Curve.new()
	grow.max_value = 5.0
	grow.add_point(Vector2(0.0, 0.9))
	grow.add_point(Vector2(0.2, 2.2))
	grow.add_point(Vector2(1.0, 4.6))
	scale_amount_curve = grow
	var g := Gradient.new()
	g.set_color(0, Color(1.0, 1.0, 1.0, 0.35))
	g.set_color(1, Color(1.0, 1.0, 1.0, 0.0))
	g.add_point(0.1, Color(1.0, 1.0, 1.0, 1.0))
	g.add_point(0.45, Color(1.0, 1.0, 1.0, 0.42))
	color_ramp = g


## Soft cloudy noise, one picture shared by all dust and tracks.
static var _noise: Texture2D
static func noise() -> Texture2D:
	if _noise == null:
		var f := FastNoiseLite.new()
		f.seed = 7
		f.frequency = 0.035
		f.fractal_octaves = 4
		var img := f.get_seamless_image(128, 128)
		img.generate_mipmaps()
		_noise = ImageTexture.create_from_image(img)
	return _noise


## Ground type: dirt hangs as a drifting dust cloud; snow is thrown up as small
## clumps that arc back and fall straight down.
## `dark`: ash and soot hang darker than the ground (Apocalypse) instead of lighter.
## `biome`: whose dust it is in the realistic look.
func set_ground(snow: bool, dark := false, biome := "") -> void:
	if _real:
		_snow = snow
		_biome = biome
		return
	var c := Palette.SNOW_BRIGHT if snow else (Palette.TRAIL_DARK.darkened(0.35) if dark else Palette.TRAIL.lightened(0.18))
	var g := Gradient.new()
	g.set_color(0, Color(c.r, c.g, c.b, 0.9 if snow else 0.65))
	g.set_color(1, Color(c.r, c.g, c.b, 0.0 if not snow else 0.6))
	color_ramp = g
	_snow = snow
	_k_was = -1.0              # (snow and dirt are thrown at different speeds)
	var grow := Curve.new()
	if snow:
		amount = 44
		lifetime = 0.55
		direction = Vector3(0.0, 0.9, -0.8)
		spread = 22.0
		gravity = Vector3(0.0, -6.0, 0.0)
		damping_min = 0.0
		damping_max = 0.2
		scale_amount_min = 0.18
		scale_amount_max = 0.42
		grow.add_point(Vector2(0.0, 1.0))
		grow.add_point(Vector2(1.0, 0.8))
	else:
		amount = 30
		lifetime = 1.1
		direction = Vector3(0.0, 0.7, -1.0)
		spread = 40.0
		gravity = Vector3(0.0, 0.25, 0.0)
		damping_min = 0.6
		damping_max = 1.0
		scale_amount_min = 0.5
		scale_amount_max = 1.0
		grow.add_point(Vector2(0.0, 0.4))
		grow.add_point(Vector2(1.0, 1.6))
	scale_amount_curve = grow


## `wet` is the rain intensity 0..1: damp ground gives less dust, a real
## shower none. Snow spray is unaffected.
## `snow`: how snowy the ground right under the wheel is (realistic look only).
func update(speed_mps: float, wet := 0.0, snow := 0.0) -> void:
	if _real:
		_update_real(speed_mps, wet, snow)
		return
	var damp := 1.0 if _snow else clampf(1.0 - wet / 0.45, 0.0, 1.0)   # gone by a moderate shower
	var rolling := speed_mps > 1.5 and damp > 0.05
	if emitting != rolling:
		emitting = rolling
	if damp != _damp_was:
		_damp_was = damp
		color = Color(1.0, 1.0, 1.0, damp)   # fewer visible puffs as the ground gets wet
	var k := clampf(speed_mps / 8.0, 0.3, 1.6)
	if k == _k_was:
		return
	_k_was = k
	if _snow:
		initial_velocity_min = 1.6 * k
		initial_velocity_max = 3.0 * k
	else:
		initial_velocity_min = 0.6 * k
		initial_velocity_max = 1.4 * k


func _update_real(speed_mps: float, wet: float, snow: float) -> void:
	_snow_k = move_toward(_snow_k, snow, 0.04)
	var b: Array = REAL.get(_biome, REAL.summer)
	var dry := clampf(1.0 - wet / 0.35, 0.0, 1.0)
	# A crawl raises nothing; it comes with speed, and never as a wall.
	var much := smoothstep(1.5, 9.0, speed_mps) * lerpf(float(b[1]) * dry, 0.8, _snow_k)
	var rolling := much > 0.03
	if emitting != rolling:
		emitting = rolling
	if not rolling:
		return
	var c := (b[0] as Color).lerp(REAL_SNOW, _snow_k)
	color = Color(c.r, c.g, c.b, REAL_ALPHA * much * _thick)
	var k := clampf(speed_mps / 8.0, 0.4, 1.5)
	initial_velocity_min = 0.35 * k
	initial_velocity_max = 1.5 * k
	gravity.y = lerpf(0.05, -0.5, _snow_k)          # powder settles, dust hangs


## A blurry white disc so puffs have no edges.
static func _soft_disc() -> Texture2D:
	var n := 32
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var c := (n - 1) * 0.5
	for y in n:
		for x in n:
			var d := Vector2(x - c, y - c).length() / c
			var a := clampf(1.0 - d, 0.0, 1.0)
			img.set_pixel(x, y, Color(1, 1, 1, a * a))
	return ImageTexture.create_from_image(img)
