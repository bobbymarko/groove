shader_type spatial;
render_mode cull_disabled;
// A beard grown from the rider's own face (tools/build_mh_parts.py, grow_beard):
// the same patch of face several times over, each layer a little further out along
// the hairs. Every layer draws one dot per hair, smaller toward the tip, so
// together they are thousands of separate hairs. UV is where on the face, in
// metres; UV2 is how thickly it grows there and how far along the hair this layer is.

uniform vec3 tint : source_color = vec3(0.2, 0.14, 0.1);
uniform vec3 under : source_color = vec3(0.8, 0.6, 0.5);      // the skin, seen between clipped hairs
uniform float show = 0.0;          // how much of it
uniform float even = 0.0;          // 1: no hair stands out from the next (the ground under locks)
uniform float gloss = 0.25;        // clipped hair under locks has next to none: a lamp would show through as pale skin
uniform float hair = 0.00085;      // metres from one hair to the next

float hash(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

void fragment() {
	float grow = UV2.x;
	float h = 1.0 - UV2.y;           // glTF stores V upside down
	vec2 at = UV / hair;
	// Hairs wander as they grow, so the ends do not stand in rows.
	at += h * 1.3 * vec2(sin(at.y * 0.23 + at.x * 0.11), cos(at.x * 0.19));
	vec2 cell = floor(at);
	float r = hash(cell);
	vec2 root = 0.5 + 0.4 * (vec2(hash(cell + 17.3), hash(cell + 91.7)) - 0.5);
	float dist = length(fract(at) - root);
	float tip = 0.55 + 0.45 * r;                         // hairs of different lengths
	float width = mix(0.52, 0.3, h / tip);
	float px = max(fwidth(at.x), fwidth(at.y));          // hairs per pixel
	float near = smoothstep(width + 0.5 * px, width - 0.5 * px, dist);
	// Far away the hairs are smaller than a pixel: their average cover instead.
	float cover = mix(near, 3.14 * width * width, smoothstep(0.8, 1.8, px));
	cover *= step(h, tip) * step(hash(cell + 41.1), smoothstep(0.05, 0.8, grow));
	if (px > 1.3) {
		cover = max(cover, smoothstep(0.35, 0.75, grow) * step(h, 0.7));
	}
	ALPHA = cover;
	ALPHA_SCISSOR_THRESHOLD = 0.42;
	ALBEDO = tint * mix(mix(0.45, 1.15, h) * (0.7 + 0.6 * hash(cell + 7.7)), 0.72, even);
	if (show > 0.0) {
		float bare = show * (1.0 - smoothstep(0.1, 0.95, grow)) * mix(1.0, 0.25, h) * (0.5 + hash(cell + 3.1));
		ALBEDO = mix(ALBEDO * 1.1, under * 0.75, clamp(bare, 0.0, 0.85));
	}
	AO = mix(0.4, 1.0, h);
	AO_LIGHT_AFFECT = 0.5;
	ROUGHNESS = 0.75;
	SPECULAR = gloss;
	BACKLIGHT = tint * min(gloss, 0.2);
}
