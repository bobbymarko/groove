shader_type spatial;
render_mode cull_back;
// Showcase buildings (Landmarks): silvered cedar shingles, painted clapboard, peeled
// logs, small-paned windows and rubble stone. UV is metres along and up the face.
// COLOR r: the material / 8, g: the look / 4, b: a number of the piece's own.

#include "res://scene/real/wind.gdshaderinc"
#include "res://scene/real/shade.gdshaderinc"

global uniform vec3 water_sky;   // the sky's colour now (RealLook)

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

// Courses of shingles or boards: x along, y up. Returns a tone, with a dark lap at each course's foot.
float courses(vec2 q, vec2 size, float seen) {
	float row = floor(q.y / size.y);
	float shift = hash21(vec2(row, 3.7)) * size.x;
	float col = floor((q.x + shift) / size.x);
	vec2 f = vec2(fract((q.x + shift) / size.x), fract(q.y / size.y));
	float tone = 0.72 + 0.5 * hash21(vec2(col, row));
	float lap = smoothstep(0.0, 0.18, f.y) * smoothstep(0.0, 0.06, min(f.x, 1.0 - f.x));
	return mix(0.88, tone * mix(0.4, 1.0, lap), seen);
}

// Rubble masonry. Returns (tone, joint).
vec2 stones(vec2 q) {
	vec2 g = q / vec2(0.42, 0.27);
	vec2 c = floor(g);
	float d1 = 9.0;
	float d2 = 9.0;
	float tone = 0.0;
	for (int i = -1; i <= 1; i++) {
		for (int j = -1; j <= 1; j++) {
			vec2 k = c + vec2(float(i), float(j));
			vec2 o = k + 0.5 + (vec2(hash21(k), hash21(k + 7.3)) - 0.5) * 0.7;
			float d = distance(g, o);
			if (d < d1) {
				d2 = d1;
				d1 = d;
				tone = hash21(k + 2.9);
			} else {
				d2 = min(d2, d);
			}
		}
	}
	return vec2(0.65 + 0.6 * tone, smoothstep(0.03, 0.14, d2 - d1));
}

void fragment() {
	float dist = length(VERTEX);
	float px = max(fwidth(UV.x), fwidth(UV.y));
	int mat = int(COLOR.r * 8.0 + 0.5);
	int look = int(COLOR.g * 4.0 + 0.5);       // 0 hut, 1 inn, 2 house, 3 hall
	float own = COLOR.b;
	float weather = vnoise(UV * vec2(0.35, 0.12) + wpos.x * 0.01);
	float stain = vnoise(UV * vec2(1.7, 0.35) + own * 9.0);
	// (by night sun_dir is the moon's: the sky's own colour tells)
	float night = 1.0 - smoothstep(0.1, 0.45, water_sky.z);
	float dusk = max(1.0 - smoothstep(-0.02, 0.14, sun_dir.y), night) * mix(1.0, 0.3, night);
	vec3 col = vec3(0.2);
	float rough = 0.9;
	float spec = 0.3;
	vec3 glow = vec3(0.0);
	if (mat == 0 && look == 0 || mat == 2) {
		vec2 s = mix(vec2(0.95, 0.85), stones(UV), smoothstep(0.2, 0.05, px));
		col = mix(vec3(0.07), vec3(0.27, 0.255, 0.24) * s.x, s.y) * mix(0.8, 1.1, weather);
	} else if (mat == 0) {
		// Painted clapboard: grey-green, moss green, or the hall's brown cedar.
		vec3 c = look == 1 ? vec3(0.23, 0.265, 0.235) : (look == 2 ? vec3(0.33, 0.335, 0.31) : vec3(0.21, 0.135, 0.085));
		float lap = fract(UV.y / 0.2);
		float board = mix(0.88, mix(0.5, 1.0, smoothstep(0.0, 0.16, lap)) * (0.93 + 0.12 * hash21(vec2(floor(UV.y / 0.2), own))), smoothstep(0.12, 0.03, px));
		col = c * board * mix(0.82, 1.08, stain);
		rough = 0.75;
	} else if (mat == 1) {
		// Cedar shingles gone silver; the huts' dark boards.
		vec3 c = look == 0 ? mix(vec3(0.1, 0.092, 0.085), vec3(0.16, 0.15, 0.14), weather)
				: (look == 3 ? mix(vec3(0.15, 0.135, 0.12), vec3(0.22, 0.2, 0.185), weather) : mix(vec3(0.27, 0.255, 0.235), vec3(0.4, 0.385, 0.36), weather));
		col = c * courses(UV, look == 0 ? vec2(2.4, 0.22) : vec2(0.24, 0.3), smoothstep(0.22, 0.05, px)) * mix(0.84, 1.06, stain);
	} else if (mat == 3) {
		col = look == 0 ? vec3(0.12, 0.09, 0.065) : (look == 3 ? vec3(0.13, 0.08, 0.05) : (look == 2 ? vec3(0.1, 0.13, 0.105) : vec3(0.075, 0.12, 0.095)));
		col *= mix(0.85, 1.12, own) * mix(0.9, 1.05, stain);
		rough = 0.6;
	} else if (mat == 4) {
		// Small panes; dim rooms behind by day, lamps in some from dusk.
		vec2 pane = vec2(0.36, 0.48);
		vec2 f = abs(fract(UV / pane) - 0.5) * pane;
		vec2 to = pane * 0.5 - f;
		float bar = 1.0 - smoothstep(0.018, 0.018 + max(px, 0.006), min(to.x, to.y));
		bar = mix(bar, 0.16, smoothstep(0.05, 0.16, px));
		vec3 room = mix(vec3(0.012, 0.014, 0.016), vec3(0.05, 0.04, 0.03), smoothstep(0.7, 0.0, abs(fract(UV.y * 0.31 + own) - 0.4)));
		col = mix(room, look == 3 ? vec3(0.12, 0.08, 0.05) : vec3(0.3, 0.31, 0.27), bar);
		rough = mix(0.06, 0.6, bar);
		spec = mix(0.7, 0.3, bar);
		glow = vec3(1.0, 0.55, 0.22) * (1.0 - bar) * step(look == 0 ? 0.0 : 0.3, own) * dusk * mix(0.35, 0.65, own);
	} else if (mat == 5) {
		// Peeled logs, checked along the grain.
		float grain = vnoise(vec2(UV.x * 0.8 + own * 30.0, UV.y * 46.0)) * 0.6 + vnoise(vec2(UV.x * 3.0, UV.y * 90.0)) * 0.4;
		col = (look == 3 ? vec3(0.3, 0.19, 0.11) : vec3(0.46, 0.41, 0.34)) * mix(0.62, 1.12, mix(0.6, grain, smoothstep(0.04, 0.01, px)));
		rough = 0.8;
	} else if (mat == 6) {
		col = vec3(0.35, 0.28, 0.18);
		glow = vec3(1.0, 0.55, 0.2) * dusk * 1.6;
	} else {
		float boards = smoothstep(0.0, 0.05, abs(fract(UV.x / 0.22) - 0.5) * 0.22);
		col = (look == 0 ? vec3(0.085, 0.07, 0.055) : vec3(0.1, 0.055, 0.035)) * mix(0.5, 1.0, boards) * mix(0.8, 1.1, stain);
		rough = 0.6;
	}
	ALBEDO = col * mix(1.0, 0.65, rain_wet);
	ROUGHNESS = mix(rough, 0.4, rain_wet);
	SPECULAR = spec;
	EMISSION = glow;
	Shade sh = shade_ground(wpos, dist);
	SHADE_APPLY(sh)
}
