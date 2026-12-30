class_name LoadingScreen
extends CanvasLayer
## The loading screen: shown while the game builds a ride or goes back to the
## menu, so it does not look frozen. A picture of a ride (a different one each
## time, out of PICTURES), the word "Loading" and a ring chasing its tail.
##
## A screen is built in one go on the main thread, so App.go_to shows this and
## lets a frame draw before that work starts; the ring turns again as soon as
## frames flow, and the screen stays a moment so it is seen moving rather than
## flashing by.

## The same trail in other seasons and at other hours. The first is also the
## picture the game opens on (project.godot, boot_splash).
const PICTURES := [
	"res://assets/images/splash.png",
	"res://assets/images/loading/autumn.jpg",
	"res://assets/images/loading/summer.jpg",
	"res://assets/images/loading/winter.jpg",
	"res://assets/images/loading/northern-lights.jpg",
]
const MIN_TIME := 0.9            ## never shorter than this, seconds
const CALM_TIME := 0.35          ## frames must have run smoothly for this long before it goes
const SMOOTH := 0.06             ## a frame under this many seconds counts as smooth
const FADE := 0.3
const GIVE_UP := 8.0             ## s of frames that never ran smoothly: it goes anyway (a slow computer was left behind it for good). Engine seconds: under about 8 fps that is 60 frames, however long they take

static var _last := -1           ## the picture shown last time, so the next one differs

var _root: Control
var _pic: TextureRect
var _ring: _Ring
var _shown := 0.0
var _calm := 0.0
var _rough := 0.0                ## s of frames since it was shown, as the engine counts them: it calls any frame longer than about 0.13 s that long (the build itself, too), so the cap below never bites
var _fading := false
var _fade: Tween                 ## the fade-out under way, if any


func _ready() -> void:
	layer = 100
	visible = false
	process_mode = Node.PROCESS_MODE_ALWAYS


func show_now() -> void:
	if _root == null:
		_build()
	_pic.texture = load(PICTURES[_next_picture()])
	_shown = 0.0
	_calm = 0.0
	_rough = 0.0
	_fading = false
	# Shown again while still fading out: that fade must not end by hiding this one.
	if _fade != null and _fade.is_valid():
		_fade.kill()
	_fade = null
	_root.modulate.a = 1.0
	visible = true
	set_process(true)


## Any picture but the one shown last time.
static func _next_picture() -> int:
	var i := randi() % PICTURES.size()
	if i == _last:
		i = (i + 1 + randi() % (PICTURES.size() - 1)) % PICTURES.size()
	_last = i
	return i


func _build() -> void:
	_root = Control.new()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)
	var bg := ColorRect.new()
	bg.color = HudStyle.SCRIM
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.add_child(bg)
	_pic = TextureRect.new()
	_pic.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_root.add_child(_pic)
	# A shade rising from the bottom, so the word and the ring read on the picture.
	var shade := TextureRect.new()
	var grad := GradientTexture2D.new()
	grad.gradient = Gradient.new()
	grad.gradient.offsets = PackedFloat32Array([0.0, 1.0])
	grad.gradient.colors = PackedColorArray([Color(HudStyle.SCRIM, 0.0), Color(HudStyle.SCRIM, 0.85)])
	grad.fill_from = Vector2(0, 0)
	grad.fill_to = Vector2(0, 1)
	shade.texture = grad
	shade.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	shade.offset_top = -260.0
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shade.stretch_mode = TextureRect.STRETCH_SCALE
	_root.add_child(shade)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 18)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	row.offset_top = -92.0
	row.offset_bottom = -28.0
	_root.add_child(row)
	_ring = _Ring.new()
	_ring.custom_minimum_size = Vector2(44, 44)
	_ring.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_ring)
	var word := Label.new()
	word.text = "Loading"
	word.add_theme_font_override("font", HudStyle.font(700, 30))
	word.add_theme_font_size_override("font_size", 30)
	word.add_theme_color_override("font_color", Color("f4f5f5"))
	word.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(word)


func _process(delta: float) -> void:
	if not visible:
		return
	_ring.turn(delta)
	_shown += delta
	_calm = _calm + delta if delta < SMOOTH else 0.0
	_rough += minf(delta, 0.25)
	if not _fading and _shown >= MIN_TIME and (_calm >= CALM_TIME or _rough >= GIVE_UP):
		_fading = true
		_fade = create_tween()
		_fade.tween_property(_root, "modulate:a", 0.0, FADE)
		_fade.tween_callback(func() -> void:
			visible = false
			set_process(false))        # nothing to turn or time until it is shown again


## A ring chasing its tail: a bright head going round, its tail fading out behind it.
class _Ring extends Control:
	const PIECES := 36
	const TAIL := 0.8             ## how much of the circle the tail covers
	const TURNS_PER_SECOND := 0.9
	const CYAN := Color(0.0, 0.718, 0.961)
	var _angle := 0.0

	func turn(delta: float) -> void:
		_angle = fmod(_angle + minf(delta, 0.1) * TAU * TURNS_PER_SECOND, TAU)
		queue_redraw()

	func _draw() -> void:
		var c := size * 0.5
		var r := minf(size.x, size.y) * 0.5 - 4.0
		var width := maxf(4.0, r * 0.28)
		draw_arc(c, r, 0.0, TAU, 48, Color(1, 1, 1, 0.12), width, true)
		var span := TAU * TAIL / PIECES
		for i in PIECES:
			var a := _angle - span * i
			var fade := 1.0 - float(i) / PIECES
			draw_arc(c, r, a - span * 1.15, a, 4, Color(CYAN, fade * fade), width, true)
		draw_circle(c + Vector2(cos(_angle), sin(_angle)) * r, width * 0.5, CYAN, true, -1.0, true)
