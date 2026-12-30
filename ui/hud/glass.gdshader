shader_type canvas_item;
// "Liquid glass" panel: the world behind is frosted, bent a little at the
// rounded rim the way thick glass lenses what is under its edge, lifted by a
// soft tint, and caught by a thin highlight on the rim facing the light.

uniform sampler2D screen : hint_screen_texture, filter_linear_mipmap;
uniform vec2 rect_size = vec2(100.0, 100.0);
uniform float radius = 22.0;
uniform vec4 tint : source_color = vec4(0.06, 0.09, 0.15, 0.38);
uniform float frost = 3.2;          // blur, as a mip level of the screen
uniform float lens = 18.0;          // pixels of bending at the rim
uniform float rim_strength = 0.4;   // the rim's highlight line (HudStyle.GLASS_RIM; 1 was the first, harsh one)
uniform float tint_boost = 0.0;     // hover: a little lighter
uniform float picked = 0.0;         // selected: a cyan cast and a cyan rim
uniform vec4 edges = vec4(1.0);     // which sides have a rim (left, top, right, bottom): a sheet against the screen's edges shows only its open one

varying vec2 local;

void vertex() {
	local = VERTEX;
}

float sd_box(vec2 p, vec2 b, float r) {
	vec2 q = abs(p) - b + r;
	return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

void fragment() {
	vec2 half_size = rect_size * 0.5;
	vec2 p = local - half_size;
	float r = min(radius, min(half_size.x, half_size.y));
	float d = sd_box(p, half_size, r);
	float aa = max(fwidth(d), 0.5);
	float mask = 1.0 - smoothstep(-aa, aa, d);
	if (mask <= 0.0) {
		discard;
	}
	// The edge's normal: only the rim's bend and its highlight line use it,
	// and both are nought further in than this.
	vec2 n = vec2(0.0);
	float side = 0.0;
	if (d > -max(lens * 1.8, 2.5)) {
		n = normalize(vec2(sd_box(p + vec2(1.0, 0.0), half_size, r) - sd_box(p - vec2(1.0, 0.0), half_size, r),
				sd_box(p + vec2(0.0, 1.0), half_size, r) - sd_box(p - vec2(0.0, 1.0), half_size, r)) + 1e-5);
		side = edges.x * max(-n.x, 0.0) + edges.y * max(-n.y, 0.0) + edges.z * max(n.x, 0.0) + edges.w * max(n.y, 0.0);
	}
	// (never a zero-wide step: smoothstep between two equal edges is undefined, and lens may be set to 0)
	float rim = smoothstep(-max(lens * 1.8, 0.001), 0.0, d) * clamp(side, 0.0, 1.0);   // 0 well inside .. 1 at the edge
	vec2 bend = -n * rim * rim * lens * SCREEN_PIXEL_SIZE;
	// (away from the rim nothing bends and the three colours would be read at one spot: one reading there)
	vec3 bg;
	if (rim > 0.0) {
		bg = vec3(textureLod(screen, SCREEN_UV + bend * 1.06, frost).r,
				textureLod(screen, SCREEN_UV + bend, frost).g,
				textureLod(screen, SCREEN_UV + bend * 0.94, frost).b);
	} else {
		bg = textureLod(screen, SCREEN_UV, frost).rgb;
	}
	vec3 col = mix(bg, tint.rgb, tint.a);
	col += vec3(tint_boost);
	col = mix(col, vec3(0.0, 0.72, 0.96), picked * 0.16);
	col += vec3(0.07) * rim * rim * rim_strength * 1.5;                         // glass catches more light toward its edge
	col += vec3(0.04) * smoothstep(half_size.y, -half_size.y, p.y);   // a little brighter at the top
	float line = (1.0 - smoothstep(0.0, 1.4, abs(d + 0.9))) * clamp(side, 0.0, 1.0);
	float lit = clamp(dot(n, normalize(vec2(-0.55, -1.0))), 0.0, 1.0);
	float back = clamp(dot(n, normalize(vec2(0.55, 1.0))), 0.0, 1.0);
	col += line * (0.12 + 0.55 * lit + 0.2 * back) * rim_strength * mix(vec3(1.0), vec3(0.0, 0.72, 0.96) * 2.0, picked);
	COLOR = vec4(col, mask);
}
