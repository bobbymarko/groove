shader_type spatial;
render_mode cull_back;
// Showcase buildings (Landmarks): a mountain lodge's cedar shingles, rows of small
// paned windows and a stone foot, or a hut of rough stone under a boarded roof.
// UV is metres along and up the face. COLOR r: 0 wall, 0.5 roof, 1 stone; g: lodge;
// b: how much of the wall may have windows.

#include "res://scene/real/wind.gdshaderinc"
#include "res://scene/real/shade.gdshaderinc"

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
	bool roof = COLOR.r > 0.25 && COLOR.r < 0.75;
	bool stone = COLOR.r > 0.75;
	bool lodge = COLOR.g > 0.5;
	float weather = vnoise(UV * vec2(0.35, 0.12) + wpos.x * 0.01);
	vec3 col;
	float rough = 0.9;
	float spec = 0.3;
	vec3 glow = vec3(0.0);
	if (roof) {
		vec3 c = lodge ? mix(vec3(0.13, 0.105, 0.085), vec3(0.2, 0.185, 0.17), weather) : mix(vec3(0.17, 0.155, 0.14), vec3(0.24, 0.23, 0.215), weather);
		col = c * courses(UV, lodge ? vec2(0.3, 0.36) : vec2(2.4, 0.22), smoothstep(0.22, 0.05, px));
	} else {
		float base = lodge && !stone ? 1.0 - step(1.1, UV.y) : 0.0;
		if (stone || base > 0.5) {
			vec2 s = mix(vec2(0.95, 0.85), stones(UV), smoothstep(0.2, 0.05, px));
			col = mix(vec3(0.07), vec3(0.27, 0.255, 0.24) * s.x, s.y);
		} else {
			col = mix(vec3(0.115, 0.066, 0.038), vec3(0.17, 0.115, 0.075), weather) * courses(UV, vec2(0.24, 0.3), smoothstep(0.2, 0.05, px));
		}
		if (COLOR.b > 0.0) {
			// Windows: one each 2.6 m along on each floor (a hut: one a wall, up under the eaves).
			vec2 gap = lodge ? vec2(2.6, 3.0) : vec2(4.4, 9.0);
			vec2 cell = vec2(UV.x / gap.x, (UV.y - (lodge ? 0.3 : 0.6)) / gap.y);
			vec2 id = floor(cell);
			vec2 f = (fract(cell) - vec2(0.5, lodge ? 0.52 : 0.14)) * gap;
			vec2 hw = COLOR.b < 0.9 ? vec2(0.6, 0.6) : (lodge ? vec2(0.55, 0.78) : vec2(0.32, 0.28));
			vec2 e = abs(f) - hw;
			float aa = max(px, 0.01);
			float frame = 1.0 - smoothstep(0.1 - aa, 0.1 + aa, max(e.x, e.y));
			float glass = 1.0 - smoothstep(-aa, aa, max(e.x, e.y));
			frame *= step(0.0, id.y);
			glass *= step(0.0, id.y);
			vec2 bars = abs(fract((f / hw * 0.5 + 0.5) * vec2(2.0, 3.0)) - 0.5);
			float pane = smoothstep(0.5, 0.42, max(bars.x, bars.y));
			col = mix(col, lodge ? vec3(0.42, 0.39, 0.33) : vec3(0.2, 0.15, 0.1), frame);
			col = mix(col, vec3(0.015, 0.02, 0.026), glass * pane);
			rough = mix(rough, 0.12, glass * pane);
			spec = mix(spec, 0.6, glass * pane);
			// Lamps are on behind some, from dusk.
			float dusk = 1.0 - smoothstep(-0.02, 0.14, sun_dir.y);
			glow = vec3(1.0, 0.55, 0.22) * glass * pane * step(0.35, hash21(id + floor(wpos.xz * 0.02))) * dusk * 0.5;
		}
	}
	ALBEDO = col * mix(1.0, 0.65, rain_wet);
	ROUGHNESS = mix(rough, 0.4, rain_wet);
	SPECULAR = spec;
	EMISSION = glow;
	Shade sh = shade_ground(wpos, dist);
	SHADE_APPLY(sh)
}
