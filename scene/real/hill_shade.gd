class_name HillShade
extends Node
## A canyon's own shadow (showcase routes): the sun's real shadow maps reach
## some 140 m, a canyon wall's shadow a kilometre. This map says, for the land
## round the route, how high the shade of the land stands and how much sky the
## ground sees; every lit shader reads it (shade.gdshaderinc). Drawn again
## whenever the sun has moved a little.

const PX := 1024
const MOVED := 0.004          ## how far the sun's direction turns before the map is drawn again

var _vp: SubViewport
var _mat := ShaderMaterial.new()
var _sun := Vector3.ZERO
var _at := Vector4.ZERO


var _tint := Vector4(0.62, 0.42, 0.3, 1.0)     ## the light left in deep shade, and how much of it red walls throw back


func _init(sheets: Array[GroundSheet], alpine := false) -> void:
	name = "HillShade"
	var near := sheets[0]
	var far := sheets[1] if sheets.size() > 1 else sheets[0]     # (a route with one sheet: RouteDem allows it)
	if alpine:
		_tint = Vector4(0.6, 0.68, 0.82, 0.0)
	var size := maxf(near.box.size.x, near.box.size.y) * 1.5
	var corner := near.box.get_center() - Vector2.ONE * size * 0.5
	_at = Vector4(corner.x, corner.y, 1.0 / size, far.base)
	_mat.shader = load("res://scene/real/hill_shade.gdshader")
	for s: Array in [["near", near], ["far", far]]:
		var g: GroundSheet = s[1]
		_mat.set_shader_parameter(s[0] + "_h", ImageTexture.create_from_image(g.image))
		_mat.set_shader_parameter(s[0] + "_box", Vector4(g.box.position.x, g.box.position.y, g.box.size.x, g.box.size.y))
		_mat.set_shader_parameter(s[0] + "_dem", Vector2(g.base, g.step))
	_mat.set_shader_parameter("corner", corner)
	_mat.set_shader_parameter("size", size)
	_mat.set_shader_parameter("floor_y", far.base)
	_vp = SubViewport.new()
	_vp.size = Vector2i(PX, PX)
	_vp.disable_3d = true
	_vp.use_hdr_2d = true         # heights in metres
	_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_vp)
	var rect := ColorRect.new()
	rect.size = Vector2(PX, PX)
	rect.material = _mat
	_vp.add_child(rect)


func _enter_tree() -> void:
	RenderingServer.global_shader_parameter_set("shade_hills", _vp.get_texture())
	RenderingServer.global_shader_parameter_set("shade_hills_at", _at)
	RenderingServer.global_shader_parameter_set("shade_hills_tint", _tint)


func _exit_tree() -> void:
	RenderingServer.global_shader_parameter_set("shade_hills_at", Vector4(0, 0, 0, 0))


## Every frame: toward the sun or moon.
func update(dir: Vector3) -> void:
	if dir.distance_to(_sun) < MOVED:
		return
	_sun = dir
	_mat.set_shader_parameter("sun", dir)
	_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
