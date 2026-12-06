extends SceneTree
## Draws the far meadow's clump card (R43), assets/textures/grass_card.png: a
## strip of many fine blades, tip up, that repeats side to side. The far ring's
## tufts (24-56 m) are drawn as upright cards showing a stretch of it
## (real_grass.gdshader), so the far meadow reads as a continuous field of
## blades as fine as the near ones: past about 30 m such blades are under a
## pixel, and the texture's smaller copies average them, where geometry would
## break up or vanish.
## Channels: r how far up its blade a texel is (0 root, 1 tip; the shader's
## colour ramp), g the blade's own shade (0..1), b 1 on a dead blade, a cover.
##   godot --headless --path . -s tools/bake_grass_card.gd

const OUT := "res://assets/textures/grass_card.png"
const W := 512
const H := 128
const SS := 4                     ## supersampling
const BLADES := 110


func _initialize() -> void:
	var sw := W * SS
	var sh := H * SS
	var cov := PackedFloat32Array()
	var kk := PackedFloat32Array()
	var var_ := PackedFloat32Array()
	var dead := PackedFloat32Array()
	for a: PackedFloat32Array in [cov, kk, var_, dead]:
		a.resize(sw * sh)
	var rng := RandomNumberGenerator.new()
	rng.seed = 2412
	for b in BLADES:
		var x0 := rng.randf() * sw
		var tall := rng.randf_range(0.5, 1.0) * float(sh - 2)
		var lean := rng.randf_range(-0.3, 0.3) * tall
		var curl := rng.randf_range(1.2, 2.2)
		var w0 := rng.randf_range(2.0, 3.6) * SS * 0.5
		var shade := rng.randf()
		var straw := 1.0 if rng.randf() < 0.05 else 0.0
		for row in int(tall):
			var t := float(row) / tall                     # 0 root .. 1 tip
			var y := sh - 1 - row
			var cx := x0 + lean * pow(t, curl)
			var hw := w0 * (1.0 - pow(t, 1.4) * 0.92)
			for x in range(int(floor(cx - hw)), int(ceil(cx + hw)) + 1):
				var c := clampf(hw + 0.5 - absf(float(x) + 0.5 - cx), 0.0, 1.0)
				if c <= 0.0:
					continue
				var i := y * sw + posmod(x, sw)          # repeats side to side
				cov[i] = maxf(cov[i], c)
				kk[i] = t
				var_[i] = shade
				dead[i] = straw
	var img := Image.create(W, H, false, Image.FORMAT_RGBA8)
	for y in H:
		for x in W:
			var c := 0.0
			var k := 0.0
			var v := 0.0
			var d := 0.0
			for sy in SS:
				for sx in SS:
					var i := (y * SS + sy) * sw + x * SS + sx
					c += cov[i]
					k += kk[i] * cov[i]
					v += var_[i] * cov[i]
					d += dead[i] * cov[i]
			if c > 0.0:
				img.set_pixel(x, y, Color(k / c, v / c, d / c, c / float(SS * SS)))
			else:
				# Empty: what a blade here would be, so the smaller copies, which
				# average in the empty texels, keep the blades' colour.
				img.set_pixel(x, y, Color(1.0 - float(y) / float(H), 0.5, 0.0, 0.0))
	img.save_png(OUT)
	print("wrote %s" % OUT)
	quit(0)
