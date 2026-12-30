shader_type canvas_item;
// Pixel-art post-process for the low-resolution scene texture: ordered dither,
// nearest-palette quantization, and a dark outline where neighbouring pixels differ.

uniform int palette_size = 24;
// 0 = snap to the palette (8-bit), 1 = posterize each channel to `levels` (16-bit).
uniform int mode = 0;
uniform float levels = 32.0;
uniform vec3 palette[32];
uniform float dither_strength : hint_range(0.0, 0.2) = 0.0;   // 0 = flat colour, no grain
uniform float outline_threshold : hint_range(0.0, 1.5) = 0.45;
uniform float outline_darken : hint_range(0.0, 1.0) = 0.0;   // 0 = no outlines
uniform float sharpen : hint_range(0.0, 1.5) = 0.4;          // local contrast before the palette snap
uniform vec2 texel = vec2(0.0023474, 0.0041667);
uniform float motion_blur : hint_range(0.0, 1.0) = 0.0;   // radial streaking at the frame edges; the scene scales it by speed
uniform float blur_edge : hint_range(0.0, 1.0) = 0.22;    // where streaking starts (0 = centre, 1 = corners)

const float BAYER[16] = float[16](
	 0.0,  8.0,  2.0, 10.0,
	12.0,  4.0, 14.0,  6.0,
	 3.0, 11.0,  1.0,  9.0,
	15.0,  7.0, 13.0,  5.0);

vec3 nearest(vec3 c) {
	float best = 1e9;
	vec3 out_c = c;
	for (int i = 0; i < palette_size; i++) {
		vec3 v = c - palette[i];
		float d = dot(v, v);      // (squared distance: the same colour wins, with no square root)
		if (d < best) {
			best = d;
			out_c = palette[i];
		}
	}
	return out_c;
}

void fragment() {
	vec2 uv = UV;
	float r = length(uv - vec2(0.5)) / 0.7071;
	float k = smoothstep(blur_edge, 1.0, r) * motion_blur;
	vec3 c;
	if (k > 0.002) {
		// Average along the line to the frame centre: speed streaks that grow toward the edges.
		// (read here, not in a function of its own: handing TEXTURE to a function
		// makes the engine print an error for every compile without a window)
		vec2 streak = (uv - vec2(0.5)) * k * 0.22;
		c = vec3(0.0);
		for (int i = 0; i < 8; i++) {
			c += texture(TEXTURE, uv + streak * (float(i) / 7.0 - 0.5)).rgb;
		}
		c /= 8.0;
	} else {
		c = texture(TEXTURE, uv).rgb;
	}
	// Edge strength from the four neighbours in the low-res image.
	vec3 n = texture(TEXTURE, uv + vec2(0.0, -texel.y)).rgb;
	vec3 s = texture(TEXTURE, uv + vec2(0.0, texel.y)).rgb;
	vec3 w = texture(TEXTURE, uv + vec2(-texel.x, 0.0)).rgb;
	vec3 e = texture(TEXTURE, uv + vec2(texel.x, 0.0)).rgb;
	float edge = distance(c, n) + distance(c, s) + distance(c, w) + distance(c, e);
	vec3 blur = (n + s + w + e) * 0.25;
	c = clamp(c + (c - blur) * sharpen * (1.0 - k), 0.0, 1.0);
	ivec2 px = ivec2(floor(uv / texel));
	float d = BAYER[(px.x % 4) + (px.y % 4) * 4] / 16.0 - 0.5;
	vec3 q = mode == 0 ? nearest(c + d * dither_strength) : floor((c + d * dither_strength) * levels + 0.5) / levels;
	if (outline_darken > 0.0 && edge > outline_threshold) {
		q *= 1.0 - outline_darken;
	}
	COLOR = vec4(q, 1.0);
}
