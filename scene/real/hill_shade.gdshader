shader_type canvas_item;
render_mode unshaded, blend_disabled;
// HillShade's map, seen from above. r: the height (over `floor_y`) up to which
// the land toward the sun shades the air here; g: the share of the sky the
// ground here sees. Heights are GroundSheet's: 16 bits over red and green.

uniform sampler2D near_h : filter_nearest, repeat_disable;
uniform sampler2D far_h : filter_nearest, repeat_disable;
uniform vec4 near_box;    // corner, size (metres)
uniform vec4 far_box;
uniform vec2 near_dem;    // base, step
uniform vec2 far_dem;
uniform vec2 corner;
uniform float size;
uniform float floor_y;
uniform vec3 sun = vec3(0.0, 1.0, 0.0);

float tap(sampler2D t, ivec2 p, ivec2 s, vec2 dem) {
	vec2 c = floor(texelFetch(t, clamp(p, ivec2(0), s - 1), 0).rg * 255.0 + 0.5);
	return dem.x + dem.y * (c.r * 256.0 + c.g);
}

float land(vec2 p) {
	vec2 un = (p - near_box.xy) / near_box.zw;
	bool in_near = un.x > 0.01 && un.y > 0.01 && un.x < 0.99 && un.y < 0.99;
	if (in_near) {
		ivec2 s = textureSize(near_h, 0);
		return tap(near_h, ivec2(un * vec2(s)), s, near_dem);
	}
	ivec2 s = textureSize(far_h, 0);
	vec2 q = (p - far_box.xy) / far_box.zw * vec2(s) - 0.5;
	ivec2 i = ivec2(floor(q));
	vec2 f = q - floor(q);
	return mix(mix(tap(far_h, i, s, far_dem), tap(far_h, i + ivec2(1, 0), s, far_dem), f.x),
			mix(tap(far_h, i + ivec2(0, 1), s, far_dem), tap(far_h, i + ivec2(1, 1), s, far_dem), f.x), f.y);
}

void fragment() {
	vec2 p = corner + UV * size;
	float here = land(p);
	vec2 dir = normalize(sun.xz + vec2(1e-5));
	float rise = max(sun.y, 0.02) / max(length(sun.xz), 1e-3);
	float top = -1000.0;
	float d = 10.0;
	for (int i = 0; i < 90; i++) {
		top = max(top, land(p + dir * d) - rise * d);
		d += 6.0 + d * 0.035;
	}
	float sky = 0.0;
	for (int k = 0; k < 10; k++) {
		float a = 6.28318 * (float(k) + 0.5) / 10.0;
		vec2 w = vec2(cos(a), sin(a));
		float t = 0.0;
		float r = 14.0;
		for (int i = 0; i < 9; i++) {
			t = max(t, (land(p + w * r) - here) / r);
			r *= 1.75;
		}
		float s = t / sqrt(1.0 + t * t);
		sky += 1.0 - s * s;       // cosine-weighted share of that slice over its horizon
	}
	COLOR = vec4(max(top - floor_y, 0.0), sky / 10.0, 0.0, 1.0);
}
