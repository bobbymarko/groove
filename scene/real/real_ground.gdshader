shader_type spatial;
render_mode cull_back;
// Ground for the realistic look (R43 stage 2). Position, slope and the
// distance from the trail centre (UV.x, written by TerrainStreamer) decide
// what lies where: the trail with a ragged edge and a worn wheel line, the
// field, rock on steep ground. Each is a scanned material (SurfaceTex.ground:
// colour, normal and height in texture arrays) and they meet by height, the
// higher one winning at the seam: gravel stones poke into the grass at the
// trail's edge, grass creeps into the trail's low spots. Repeats are hidden by
// a slow warp, a different turn per material, a second, larger scale mixed in
// with distance and a broad tint over the land. A fine normal layer within
// ~10 m keeps the trail under the wheels crisp; beyond ~90 m only one cheap
// sample remains. Steep ground is the same rock as the boulders
// (rock.gdshaderinc). Rain darkens, puddles collect in the low spots and the
// wheel line, with rings where drops land. Without the texture sets (before
// tools/fetch-textures.sh) the noise ground of before is drawn instead.

#include "res://scene/real/wind.gdshaderinc"
#include "res://scene/real/rock.gdshaderinc"
#include "res://scene/real/ground_tone.gdshaderinc"
#include "res://scene/real/shade.gdshaderinc"

// Ground looks: 0 snow, 1 grass, 2 sand, 3 Sonoran desert (decomposed granite).
// A route ride's chunk blends two (ground_b's share per vertex in UV.y, R41).
uniform int ground_a = 0;
uniform int ground_b = 0;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D noise_nrm : hint_normal, filter_linear_mipmap, repeat_enable;
#include "res://scene/real/canyon.gdshaderinc"
uniform float trail_half_width = 0.75;

uniform bool textured = false;
uniform sampler2DArray g_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray g_normal : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray g_height : filter_linear_mipmap_anisotropic, repeat_enable;
uniform float slot_tile[10];     // metres one repeat covers
uniform vec3 slot_mean[10];      // each set's average colour once scaled (linear): the far ground
uniform float slot_gain[10];     // brings each scan to a true albedo (grass ~0.09, gravel ~0.22, snow ~0.84)
uniform vec3 field_tint[4];      // per look: the field turned toward its biome's colour (the grass's, a desert's tan)
uniform vec3 trail_tint[4];      // per look: the same for the trail
uniform vec3 meadow_color[4];    // per look: the meadow's blades (RealFlora's grass colour)
uniform float meadow_amount[4];  // per look: how thick that meadow grows (0: none)
uniform float meadow_end = 56.0; // where the meadow's last ring of blades ends (RealGrass sets it)
uniform vec2 meadow_thin = vec2(5.0, 9.0);   // and where its finest ring thins out
uniform vec3 rock_tint = vec3(0.4, 0.39, 0.37);
uniform float rock_moss = 0.0;
uniform float rock_snow = 0.0;
// Far woods: past the last trees a scene plants, its woods go on as canopy painted on the
// ground, in stands and clearings, out to the horizon (TerrainStreamer sets these; 0: none).
uniform float woods_amount = 0.0;            // share of the far land under woods
uniform vec2 woods_range = vec2(380.0, 700.0);   // fading in between these distances
uniform vec3 woods_share = vec3(0.0, 1.0, 0.0);  // needle, broadleaf, bare
uniform vec3 woods_needle = vec3(0.06, 0.15, 0.07);
uniform vec3 woods_leaves[3];
uniform vec3 woods_bare = vec3(0.25, 0.22, 0.2);

// Layers in the arrays (SurfaceTex.GROUND).
const int S_GRASS = 0;
const int S_FOREST = 1;
const int S_GRAVEL = 2;
const int S_MUD = 3;
const int S_SNOW = 4;
const int S_SNOWTRAIL = 5;
const int S_SAND = 6;
const int S_DESERT = 7;

const float NEAR_END = 90.0;     // full materials within this; one cheap sample beyond FAR_FROM
const float FAR_FROM = 70.0;

varying vec3 wpos;
varying float lat;
varying float bend;
varying float bank_mask;
varying float b_share;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	lat = UV.x;
	bend = UV2.x;
	bank_mask = UV2.y;
	b_share = UV.y;
}

float n(vec2 p) { return texture(noise_tex, p).r; }

// Rain rings on a puddle: one drop per 0.5 m cell at a random moment, its ring
// spreading and fading. Returns the ring's slope (a normal-map tilt).
vec2 ripples(vec2 p, float t) {
	vec2 cell = floor(p * 2.0);
	vec2 f = fract(p * 2.0) - 0.5;
	vec2 total = vec2(0.0);
	for (int k = 0; k < 2; k++) {
		vec2 c = cell + float(k) * 17.0;
		float h = hash_cell(c);
		float age = fract(t * (0.8 + 0.4 * h) + h);
		vec2 centre = (vec2(hash_cell(c + vec2(131.0, 71.0)), hash_cell(c + vec2(-57.0, 211.0))) - 0.5) * 0.5;
		vec2 v = f - centre;
		float d = length(v);
		float u = (d - age * 0.45) * 26.0;      // (not pow(u, 2.0): pow of a negative is undefined)
		float ring = exp(-u * u) * (1.0 - age);
		total += v / max(d, 1e-3) * ring;
		f = fract(p * 2.0 + 0.5) - 0.5;
		cell = floor(p * 2.0 + 0.5);
	}
	return total;
}

// --- the scanned materials ---------------------------------------------------

struct Surf {
	vec3 col;
	vec2 tilt;    // the normal's lean, world x and z
	float h;      // 0 low .. 1 high
};

// Each layer's field, a patch material, the trail and the worn wheel line.
ivec4 look_slots(int g) {
	if (g == 0) {
		return ivec4(S_SNOW, S_SNOW, S_SNOWTRAIL, S_SNOWTRAIL);
	} else if (g == 1) {
		return ivec4(S_GRASS, S_FOREST, S_GRAVEL, S_MUD);
	} else if (g == 2) {
		return ivec4(S_SAND, S_DESERT, S_SAND, S_SAND);
	}
	return ivec4(S_DESERT, S_SAND, S_DESERT, S_DESERT);
}

// How much of a look's field its patch material may take.
float look_patch(int g) {
	return g == 1 ? 1.0 : (g == 0 || canyon ? 0.0 : 0.5);
}

float slot_rough(int s) {
	if (s == S_SNOW) {
		return 0.62;
	} else if (s == S_SNOWTRAIL) {
		return 0.5;
	} else if (s == S_MUD) {
		return 0.78;
	}
	return 0.92;
}

mat2 turn(float a) {
	return mat2(vec2(cos(a), sin(a)), vec2(-sin(a), cos(a)));
}

// One material at p, turned by `angle` (each its own, so no two share a grid;
// a striped set turned to follow the trail), the slow warp, and (k2 > 0) a
// 3.7x larger copy turned again mixed into the colour.
Surf layer(int s, vec2 p, vec2 warp, vec2 dpx, vec2 dpy, float k2, float angle) {
	float tile = slot_tile[s];
	mat2 r = turn(angle);
	vec2 uv = r * p / tile + warp;
	vec2 gx = r * dpx / tile;
	vec2 gy = r * dpy / tile;
	vec3 at = vec3(uv, float(s));
	Surf o;
	o.col = textureGrad(g_albedo, at, gx, gy).rgb;
	vec2 nm = textureGrad(g_normal, at, gx, gy).rg * 2.0 - 1.0;
	o.tilt = transpose(r) * vec2(nm.x, -nm.y);    // OpenGL normal maps: green up the picture
	o.h = textureGrad(g_height, at, gx, gy).r;
	if (k2 > 0.0) {
		mat2 r2 = turn(float(s) * 1.7 + 2.4);
		float t2 = tile * 3.7;
		vec3 col2 = textureGrad(g_albedo, vec3(r2 * p / t2 - warp * 0.3, float(s)), r2 * dpx / t2, r2 * dpy / t2).rgb;
		o.col = mix(o.col, col2, k2);
	}
	o.col *= slot_gain[s];
	return o;
}

// Share of b where a and b meet with b's weight wb: the higher surface wins,
// over a seam `depth` deep.
float height_blend(float ha, float hb, float wb, float depth) {
	float a = ha * 0.7 + (1.0 - wb);
	float b = hb * 0.7 + wb;
	float m = max(a, b) - depth;
	float ka = max(a - m, 0.0);
	float kb = max(b - m, 0.0);
	return kb / max(ka + kb, 1e-4);
}

Surf mix_surf(Surf a, Surf b, float t) {
	Surf o;
	o.col = mix(a.col, b.col, t);
	o.tilt = mix(a.tilt, b.tilt, t);
	o.h = mix(a.h, b.h, t);
	return o;
}

// One ground look at p, near: field (with patches), trail and wheel line,
// blended by height. trail_w: the trail's share by its ragged edge; rut: the
// wheel line's (0..1).
Surf look_near(int g, vec2 p, vec2 warp, vec2 dpx, vec2 dpy, float k2, float trail_w, float rut, float packed,
		float patch_w, float along_x, float n1, float n2, out float rough) {
	ivec4 sl = look_slots(g);
	// At full trail weight the height blend is always 1. Skip the
	// underlying field and litter scans through the middle of the trail.
	Surf f;
	if (trail_w < 1.0) {
		f = layer(sl.x, p, warp, dpx, dpy, k2, float(sl.x) * 1.7);
		f.col *= field_tint[g];
		rough = slot_rough(sl.x);
		if (patch_w * look_patch(g) > 0.0 && sl.y != sl.x) {
			Surf q = layer(sl.y, p, warp, dpx, dpy, k2, float(sl.y) * 1.7);
			q.col *= g == 1 ? mix(vec3(1.05, 0.9, 0.76), field_tint[g], 0.28) : vec3(1.0);
			float t = height_blend(f.h, q.h, patch_w * look_patch(g), 0.2);
			f = mix_surf(f, q, t);
			rough = mix(rough, slot_rough(sl.y), t);
		}
		f.col *= ground_macro(g, n1, n2);
	}
	if (trail_w > 0.0) {
		// The tracked snow's streaks run along the trail; other sets keep their own turn.
		float angle = sl.z == S_SNOWTRAIL ? along_x * 1.5708 : float(sl.z) * 1.7;
		Surf t = layer(sl.z, p, warp, dpx, dpy, k2 * 0.5, angle);
		float tr = slot_rough(sl.z);
		float mud = rut * smoothstep(0.62, 0.8, n2 * 0.6 + n1 * 0.4 + (0.5 - t.h) * 0.3);
		if (mud > 0.02 && sl.w != sl.z) {
			Surf w = layer(sl.w, p, warp, dpx, dpy, 0.0, float(sl.w) * 1.7);
			float k = height_blend(t.h, w.h * 0.6, mud, 0.15);
			t = mix_surf(t, w, k);
			tr = mix(tr, slot_rough(sl.w), k);
		}
		// The wheel line is packed down: darker, smoother, its stones pressed flat.
		float press = max(rut, packed * 0.8);
		t.col *= 1.0 - 0.10 * packed - 0.09 * rut;
		t.h = mix(t.h, 0.42, press * 0.55);
		t.tilt *= 1.0 - 0.6 * press;
		tr = mix(tr, tr - 0.12, rut);
		t.col *= trail_tint[g] * (0.89 + 0.22 * n2);
		// Sun-bleached grit stays at the sides of the packed line.
		if (sl.z == S_GRAVEL) {
			t.col *= mix(vec3(1.0), vec3(1.12, 1.09, 1.02), (1.0 - packed) * smoothstep(0.36, 0.66, t.h));
		}
		if (trail_w >= 1.0) {
			rough = tr;
			return t;
		}
		float k = height_blend(f.h, t.h, trail_w, 0.12);
		f = mix_surf(f, t, k);
		rough = mix(rough, tr, k);
	}
	return f;
}

// One ground look at p, far: each material's average colour.
vec3 look_far(int g, float trail_w, float n1, float n2) {
	ivec4 sl = look_slots(g);
	vec3 f = slot_mean[sl.x] * field_tint[g] * ground_macro(g, n1, n2);
	return mix(f, slot_mean[sl.z] * trail_tint[g], trail_w);
}

// --- the noise ground (no texture sets) --------------------------------------

void ground_look(int g, vec2 p, float n1, float n2, float n3, float n4, float rut, float trail,
		out vec3 field, out vec3 path, out float field_rough, out float path_rough, out float bump) {
	if (g == 0) {
		field = vec3(0.86, 0.89, 0.94) * (0.94 + 0.06 * n2) - vec3(0.03, 0.02, 0.0) * smoothstep(0.55, 0.75, n3);
		path = mix(vec3(0.62, 0.62, 0.64), vec3(0.5, 0.48, 0.47), rut * 0.6) * (0.85 + 0.25 * n4);
		field_rough = 0.6;
		path_rough = 0.75;
		bump = mix(0.35, 0.8, trail);
	} else if (g == 1) {
		vec3 lush = vec3(0.07, 0.13, 0.035);
		vec3 dry = vec3(0.15, 0.16, 0.06);
		field = mix(lush, dry, smoothstep(0.35, 0.75, n1)) * (0.75 + 0.45 * n3) * (0.85 + 0.3 * n4);
		path = mix(vec3(0.27, 0.2, 0.13), vec3(0.2, 0.15, 0.1), rut * 0.7) * (0.75 + 0.45 * n4);
		field_rough = 0.95;
		path_rough = 0.9;
		bump = 1.0;
	} else if (g == 3) {
		vec3 tan = vec3(0.4, 0.29, 0.2);
		vec3 rust = vec3(0.43, 0.24, 0.15);
		field = mix(tan, rust, smoothstep(0.35, 0.7, n1)) * (0.86 + 0.22 * n3);
		field = mix(field, vec3(0.58, 0.5, 0.4), smoothstep(0.66, 0.82, n2) * 0.18);
		float peb = n(p * 6.7 + 2.0);
		field *= 1.0 - 0.35 * smoothstep(0.7, 0.74, peb);
		field = mix(field, vec3(0.75, 0.7, 0.62), smoothstep(0.76, 0.8, n(p * 9.1 + 5.0)) * 0.6);
		path = mix(vec3(0.5, 0.4, 0.3), vec3(0.43, 0.34, 0.26), rut * 0.6) * (0.85 + 0.2 * n4);
		field_rough = 0.95;
		path_rough = 0.92;
		bump = 1.1;
	} else {
		field = vec3(0.58, 0.32, 0.14) * (0.85 + 0.2 * n2) * (0.93 + 0.1 * n4);
		path = vec3(0.5, 0.29, 0.15) * (0.85 + 0.2 * n4);
		field_rough = 0.92;
		path_rough = 0.9;
		bump = 0.7;
	}
}

// How much of this far ground is woods: stands a few hundred metres across with
// clearings between, none on bare rock, faded in past the planted trees.
float far_woods(vec2 p, float dist, float rock) {
	if (woods_amount <= 0.0 || dist < woods_range.x) {
		return 0.0;
	}
	float st = n(p * 0.0011 + 0.37) * 0.6 + n(p * 0.0034 + 3.1) * 0.3 + n(p * 0.011 + 1.9) * 0.1;
	float cut = 1.0 - woods_amount;
	return smoothstep(cut - 0.035, cut + 0.035, st) * smoothstep(woods_range.x, woods_range.y, dist) * (1.0 - rock);
}

// The floor of a meadow: short blades and old straw lying every way, light over
// dark. Two layers of fine streaks whose direction wanders; past where a streak
// is a pixel the noise's small copies even it out to 1.
float thatch(vec2 p) {
	float way = n(p * 0.21 + 2.7) * 5.0;
	vec2 a = turn(way) * p;
	vec2 b = turn(way * 1.7 + 1.3) * p;
	// (one tile of the noise is some dozen blotches: these are streaks some 4 cm wide, and clumps of 15 cm that hold out to thirty metres)
	float s = max(n(a * vec2(1.9, 0.3)), n(b * vec2(1.6, 0.26) + 0.4));
	float c = max(n(b * vec2(0.6, 0.2) + 0.7), n(a * vec2(0.5, 0.18) + 0.2));
	return clamp(1.0 + (s - 0.56) * 4.5 + (c - 0.56) * 3.5, 0.22, 1.9);
}

// An open hillside past the meadow's blades: tussocks a metre or two across
// with shade at their feet, low scrub in patches (thicker where it is steep),
// and on slopes the narrow trods stock wear along the contour. rgb: what it
// does to the meadow's colour; `tilt`: its relief, for the light.
// `face`: how squarely the eye meets the ground (at a glance flat marks run into
// long stripes, where standing tussocks would close up: they fade out instead).
vec3 hillside(vec3 w, float slope, float face, out vec2 tilt) {
	vec2 p = w.xz;
	const float STEP = 0.9;
	float t0 = n(p * 0.05 + 6.1);
	float s0 = n(p * 0.021 + 2.2);
	// The relief is weighed by `plain`, which is nought at a glance: all level
	// ground past the blades, from a rider's eye. Its four readings of the noise
	// are made only where it counts (at the edge of that its weight is nought,
	// so a reading there at the wrong fineness shows no line).
	float plain = smoothstep(0.12, 0.42, face);
	vec2 tuss = vec2(0.0);
	vec2 bush = vec2(0.0);
	if (plain > 0.0) {
		tuss = vec2(n((p + vec2(STEP, 0.0)) * 0.05 + 6.1), n((p + vec2(0.0, STEP)) * 0.05 + 6.1)) - t0;
		bush = vec2(n((p + vec2(STEP, 0.0)) * 0.021 + 2.2), n((p + vec2(0.0, STEP)) * 0.021 + 2.2)) - s0;
	}
	float steep = smoothstep(0.08, 0.3, slope);
	float where = n(p * 0.0045 + 8.8);
	float scrub = smoothstep(0.6, 0.66, s0 * 0.75 + where * 0.25 + 0.06 * steep + (t0 - 0.5) * 0.12);
	float lane = w.y * 0.8 + n(p * 0.012 + 4.4) * 5.0;
	float wide = fwidth(lane);
	float trod = smoothstep(0.8, 0.97, sin(lane * TAU * 0.5)) * steep * (1.0 - smoothstep(0.15, 0.5, wide)) * smoothstep(0.42, 0.6, n(p * 0.017 + 1.1));
	vec3 k = vec3(clamp(1.0 + (t0 - 0.5) * 1.9, 0.5, 1.45));
	k = mix(k, vec3(1.25, 1.02, 0.85), trod * 0.6);
	k = mix(k, vec3(0.42, 0.52, 0.46) * (0.7 + 0.6 * t0), scrub);
	tilt = (tuss * 2.2 + bush * 5.0 * scrub) * plain;
	return mix(vec3(0.9), k, mix(0.2, 1.0, plain));
}

// The noise sits mostly near its middle: stretched, so a share of 0.2 picks about a fifth.
float spread(float v) {
	return clamp((v - 0.5) * 2.4 + 0.5, 0.0, 1.0);
}

// The canopy seen from afar: crowns some ten metres across, lit on top and dark
// in the gaps, each stand of one kind (spruce, broadleaf in its season's
// colours, or bare), snow on the crowns in a snowy land.
vec3 woods_tone(vec2 p, float snowy) {
	float kind = spread(n(p * 0.0016 + 7.7) * 0.7 + n(p * 0.009 + 8.3) * 0.3);   // stands of one kind, mingling at their edges
	float crown = spread(n(p * 0.019 + 1.3));
	float gap = spread(n(p * 0.043 + 4.2));
	float pick = spread(n(p * 0.027 + 9.1));                                      // each crown its own colour
	vec3 leaves = pick < 0.4 ? woods_leaves[0] : (pick < 0.62 ? woods_leaves[1] : woods_leaves[2]);
	vec3 c = kind < woods_share.x ? woods_needle : (kind < woods_share.x + woods_share.y ? leaves : woods_bare);
	// A canopy from afar is darker than any one leaf: crowns shade each other and the
	// gaps between them are deep (the planted trees' pictures read the same way).
	c *= (0.3 + 0.55 * crown) * mix(0.22, 1.0, smoothstep(0.2, 0.5, gap));
	return mix(c, vec3(0.78, 0.8, 0.84), snowy * 0.45 * smoothstep(0.45, 0.7, crown));
}

// The crowns' relief, for the light: each one rounded, so the sun picks out one side.
vec2 woods_tilt(vec2 p) {
	float e = 2.5;
	float c0 = n(p * 0.019 + 1.3);
	return vec2(n((p + vec2(e, 0.0)) * 0.019 + 1.3) - c0, n((p + vec2(0.0, e)) * 0.019 + 1.3) - c0) * 3.0;
}

void fragment() {
	vec2 p = wpos.xz;
	float dist = length(VERTEX);
	float n1 = n(p * 0.011);
	float n2 = n(p * 0.07 + 0.3);
	float n3 = n(p * 0.45 + 0.7);
	float nw = n(p * 0.031 + 0.9);
	// How the world position changes from pixel to pixel, for the textures'
	// level of detail. Taken from the position as the eye sees it (small
	// numbers) and turned to the world: wpos itself is metres along the trail,
	// which 30 km into a ride has steps of 2 to 4 mm, as big as a pixel of the
	// gravel by the wheel, so its own differences were noise and the trail blurred.
	vec3 dwx = mat3(INV_VIEW_MATRIX) * dFdx(VERTEX);
	vec3 dwy = mat3(INV_VIEW_MATRIX) * dFdy(VERTEX);
	vec3 wn = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	float slope = 1.0 - wn.y;
	float a = abs(lat);
	float edge = trail_edge(trail_half_width, n2, n3);
	// The edge is no line: gravel spills out into the grass and grass creeps
	// in over some 0.75 m, broken up finely (spill, ~1 m blotches); beyond it a
	// worn verge, some 2 m, where the field's bare ground shows between thinner,
	// shorter grass (real_grass thins the same way, from the same noise).
	float spill = n(p * 1.3 + 0.4);
	float trail = 1.0 - smoothstep(edge - 0.3, edge + 0.45, a + (spill - 0.5) * 0.3);
	float verge = 1.0 - smoothstep(edge + 0.1, edge + 2.0, a + (spill - 0.5) * 0.6);
	// Riders cut the inside of a bend. The worn band widens in curves
	// and where soft ground takes a deeper impression.
	float wander = lat + (n2 - 0.5) * 0.34 + (nw - 0.5) * 0.16 - bend * 0.18;
	float wear = 0.70 + 0.47 * smoothstep(0.25, 0.75, nw) + 0.28 * abs(bend);
	wear *= 0.86 + 0.28 * n3;
	float track = wander / (0.13 * wear);
	float rut = exp(-track * track);
	float band = wander / (trail_half_width * 0.48 * wear);
	float packed = exp(-band * band);   // the ridden band about it: stones pressed in
	float rock = smoothstep(0.38, 0.55, slope + (n2 - 0.5) * 0.25);
	vec3 stone_tint = rock_tint;
	vec3 stone_bump = vec3(0.0);
	vec3 air = vec3(0.0);        // alpine: the picture's colour here
	float white = 0.0;           // its snow
	float moraine = 0.0;         // and its bare stony ground
	if (alpine) {
		stone_tint = canyon_stone(wpos, wn, dist, stone_bump);
		air = alpine_picture(wpos);
		white = alpine_snow(wpos, air) * smoothstep(0.52, 0.36, slope);
		// The trail itself is trodden snow only up on the snowfield.
		white *= 1.0 - trail * (1.0 - smoothstep(2150.0, 2230.0, wpos.y));
		rock = smoothstep(0.2, 0.34, slope + (n2 - 0.5) * 0.2 + (n3 - 0.5) * 0.08) * (1.0 - white);
		float grown = texture(plants_near, (p - air_near_box.xy) * air_near_box.zw).r;
		moraine = smoothstep(0.2, 0.08, grown + (n2 - 0.5) * 0.12 + (n3 - 0.5) * 0.1) * (1.0 - white);
	} else if (canyon) {
		// Slickrock lies bare on far gentler slopes than a wood's banks.
		stone_tint = canyon_stone(wpos, wn, dist, stone_bump);
		rock = smoothstep(0.13, 0.24, slope + (n2 - 0.5) * 0.16 + (n3 - 0.5) * 0.06);
		// Up on the rock there is hardly any soil: it lies in the hollows and where things grow.
		float grown = texture(plants_near, (p - air_near_box.xy) * air_near_box.zw).r;
		float soil = smoothstep(0.42, 0.56, n2 * 0.6 + n1 * 0.25 + n3 * 0.15 + grown * 0.5);
		rock = max(rock, (1.0 - soil) * smoothstep(1420.0, 1500.0, wpos.y));
	}
	// Exposed benches between the steep faces retain small soil pockets.
	// Use the same boundary as the grass field, including the coarse bank.
	float ledge = max(0.0, bank_mask);
	rock = max(rock, smoothstep(0.39, 0.82, ledge + (n3 - 0.5) * 0.48 + (spill - 0.5) * 0.23));
	float k_b = 0.0;
	if (b_share > 0.002 && ground_b != ground_a) {
		// Patchy, not a straight line: noise pushes the edge about.
		k_b = smoothstep(0.0, 1.0, clamp(b_share + (n2 - 0.5) * 0.6 + (n3 - 0.5) * 0.15, 0.0, 1.0));
	}
	if (alpine) {
		k_b = white;             // (ground_b is snow)
	}
	float snowy = mix(ground_a == 0 ? 1.0 : 0.0, ground_b == 0 ? 1.0 : 0.0, k_b);
	float creek = max(-bank_mask, 0.0) * (1.0 - snowy);
	float sandy = mix(ground_a == 2 ? 1.0 : 0.0, ground_b == 2 ? 1.0 : 0.0, k_b);
	int g_main = k_b > 0.5 ? ground_b : ground_a;
	Shade sh = shade_ground(wpos, dist);
	float grassy = mix(float(ground_a == 1), float(ground_b == 1), k_b);
	// Fine gaps inside a crown project down the sun ray onto the trail.
	// Only modulate direct light, so a real cast shadow stays in shadow.
	float sun_patch = grassy * (1.0 - rain_wet) * verge * (1.0 - smoothstep(16.0, 36.0, dist))
			* smoothstep(0.14, 0.38, sun_dir.y) * shade_amount.z;
	if (sun_patch > 0.01) {
		vec2 canopy = p + sun_dir.xz * (6.5 / max(0.14, sun_dir.y));
		float crown = shade_cover(canopy).x;
		// Low boughs can break the light closer to the trunk.
		crown = max(crown, sh.cover * 0.56);
		vec2 sway = WIND_DIR * (0.13 * wind_gust(canopy, TIME));
		float gaps = n((canopy - sway) * 0.21) * 0.65 + n((canopy - 1.4 * sway) * 0.67) * 0.35;
		float leaf = smoothstep(0.38, 0.56, gaps);
		sh.sun *= 1.0 - 0.83 * sun_patch * smoothstep(0.04, 0.57, crown) * leaf;
	}
	float litter = woodland_floor(vec2(sh.cover, sh.contact), n2, n3) *
			grassy * (1.0 - trail) * (1.0 - smoothstep(24.0, 50.0, dist));
	float meadow = meadow_share(dist, mix(meadow_amount[ground_a], meadow_amount[ground_b], k_b) * (1.0 - trail) * (1.0 - 0.8 * verge) * (1.0 - moraine), meadow_end, meadow_thin);
	meadow *= (1.0 - 0.96 * litter) * (1.0 - ledge - creek);
	// The meadow's colour on the ground, which is all there is of it past the
	// blades: a fine grain of blade and shadow (it averages away in the
	// distance, as the blades would), and the same gusts that run over the
	// blades (real_grass), paler where one bends the grass, out to the horizon.
	vec3 meadow_col = vec3(0.0);
	if (meadow != 0.0) {    // (every use of it is weighed by `meadow`: none on the trail, rock, sand or snow)
		vec3 blades = mix(meadow_color[ground_a], meadow_color[ground_b], k_b) * meadow_patch(n(p * 0.045 + 5.3));
		if (alpine) {
			blades = mix(blades, alpine_land(air, wpos.y) * 1.15, 0.6);     // red where the huckleberry turns, gold where the sedge does
		}
		meadow_col = meadow_tone(blades, n3) * meadow_deep(dist);
	}
	float hill = 0.0;
	vec2 hill_tilt = vec2(0.0);
	if (meadow > 0.01) {
		float grain = n(p * 3.3 + 1.7) * 0.6 + n(p * 0.9 + 2.1) * 0.4;
		float gust = wind_gust(p, TIME) * (1.0 - 0.46 * litter);
		meadow_col *= (0.78 + 0.44 * grain) * (1.0 + 0.1 * gust);
		float th = 1.0 - smoothstep(24.0, 40.0, dist);
		if (th > 0.0) {
			meadow_col *= mix(1.0, thatch(p), th);
		}
		hill = smoothstep(26.0, 60.0, dist);
		if (hill > 0.0) {
			meadow_col *= mix(vec3(1.0), hillside(wpos, slope, abs(dot(wn, normalize(CAMERA_POSITION_WORLD - wpos))), hill_tilt), hill);
		}
	}

	vec3 col;
	vec3 nrm = wn;
	float rough;
	float h = 0.5;
	float spec = 0.4;
	if (textured) {
		vec2 dpx = dwx.xz;     // (p is wpos.xz)
		vec2 dpy = dwy.xz;
		// The way across the trail (lat's gradient), for the wheel line's dip and striped trail sets.
		float dlx = dFdx(lat);
		float dly = dFdy(lat);
		float det = dpx.x * dpy.y - dpx.y * dpy.x;
		vec2 across = abs(det) > 1e-9 ? vec2(dpy.y * dlx - dpx.y * dly, dpx.x * dly - dpy.x * dlx) / det : vec2(1.0, 0.0);
		across = normalize(across + vec2(1e-5, 0.0));
		float along_x = smoothstep(0.55, 0.85, abs(across.y));
		vec3 far_col = look_far(ground_a, trail, n1, n2);
		if (k_b > 0.0) {
			far_col = mix(far_col, look_far(ground_b, trail, n1, n2), k_b);
		}
		far_col = mix(far_col, meadow_col, meadow);
		far_col = mix(far_col, rock_tint * (0.55 + 0.6 * n3) * (0.8 + 0.3 * n2), rock * (1.0 - trail));
		if (alpine) {
			vec3 rub = moraine > 0.0 ? alpine_rubble(p, dist) : vec3(0.0, 0.0, 1.0);
			vec3 bare = mix(alpine_land(air, wpos.y) * mix(1.0, rub.z, moraine), stone_tint, rock * 0.75);
			far_col = mix(mix(bare, alpine_white(wpos, air), white), mix(slot_mean[S_GRAVEL], slot_mean[S_SNOWTRAIL], white) * trail_tint[ground_a], trail);
			nrm = normalize(wn + stone_bump * rock - vec3(rub.x, 0.0, rub.y) * moraine * (1.0 - trail));
		} else if (canyon) {
			far_col = mix(mix(canyon_air(wpos, stone_tint), stone_tint, smoothstep(0.86, 0.62, wn.y)), look_far(ground_a, 1.0, n1, n2), trail);
			nrm = normalize(wn + stone_bump * rock);
		}
		float wk = far_woods(p, dist, rock);
		if (wk > 0.0) {
			far_col = mix(far_col, woods_tone(p, snowy), wk);
			vec2 wt = woods_tilt(p) * wk;
			nrm = normalize(wn - vec3(wt.x, 0.0, wt.y));
		}
		hill_tilt *= hill * meadow * (1.0 - wk) * (1.0 - rock);
		if (!canyon) {
			nrm = normalize(nrm - vec3(hill_tilt.x, 0.0, hill_tilt.y));
		}
		col = far_col;
		rough = mix(0.92, 0.85, rock);
		rough = mix(rough, 0.97, wk);
		float near_k = 1.0 - smoothstep(FAR_FROM, NEAR_END, dist);
		if (near_k > 0.0) {
			vec2 warp = (vec2(nw, n1) - 0.5) * 0.5;
			float k2 = 0.25 + 0.2 * smoothstep(8.0, 40.0, dist);
			float patch_w = smoothstep(0.66, 0.78, n3 * 0.5 + n2 * 0.35 + n1 * 0.25) * (1.0 - trail) * smoothstep(45.0, 20.0, dist);   // bare litter here and there, close by
			float r_a;
			patch_w = max(patch_w, litter);
			Surf s = look_near(ground_a, p, warp, dpx, dpy, k2, trail, rut, packed, patch_w, along_x, n1, n2, r_a);
			if (k_b > 0.0) {
				float r_b;
				Surf sb = look_near(ground_b, p, warp, dpx, dpy, k2, trail, rut, packed, patch_w, along_x, n1, n2, r_b);
				s = mix_surf(s, sb, k_b);
				r_a = mix(r_a, r_b, k_b);
			}
			if (moraine * (1.0 - trail) > 0.01) {
				// Stones of every size over grit, in the colour the picture has here.
				Surf g = layer(S_GRAVEL, p * 0.85, warp, dpx * 0.85, dpy * 0.85, k2, 2.2);
				Surf big = layer(S_GRAVEL, p * 0.42, warp, dpx * 0.42, dpy * 0.42, 0.0, 0.7);
				g = mix_surf(g, big, height_blend(g.h, big.h, smoothstep(0.35, 0.7, n2 * 0.6 + n3 * 0.4), 0.2));
				g.col = g.col / max(slot_mean[S_GRAVEL], vec3(0.02)) * mix(alpine_land(air, wpos.y), vec3(0.17, 0.16, 0.15), 0.3);
				g.tilt *= 1.4;
				float k = height_blend(s.h, g.h, moraine * (1.0 - trail), 0.2);
				s = mix_surf(s, g, k);
			}
			if (white * (1.0 - trail) > 0.01) {
				// Late summer's snow is dished all over by the sun: cups a pace across with sharp rims.
				float amp = white * (1.0 - trail) * smoothstep(55.0, 25.0, dist);
				vec2 q = p * 0.034;
				const float CUP = 0.0035;
				float c0 = abs(n(q) - 0.5);
				vec2 cup = vec2(abs(n(q + vec2(CUP, 0.0)) - 0.5), abs(n(q + vec2(0.0, CUP)) - 0.5)) - c0;
				s.tilt += cup * 7.0 * amp;
				s.col *= mix(1.0, 0.9 + 0.8 * c0, amp);
			}
			// Colour follows height a little: hollows darker, tops lighter.
			s.col *= 0.82 + 0.36 * s.h;
			s.col = mix(s.col, meadow_col * mix(1.0, 0.45 + 1.1 * s.h, near_k * 0.8), meadow);
			// Fine detail under the wheels: the same material at a quarter the size.
			float fine = smoothstep(12.0, 3.0, dist);
			if (fine > 0.0) {
				int fs = look_slots(g_main).x;
				fs = trail > 0.5 ? look_slots(g_main).z : fs;
				float ft = slot_tile[fs] * 0.27;
				mat2 fr = turn(0.6);
				vec2 fnm = textureGrad(g_normal, vec3(fr * p / ft, float(fs)), fr * dpx / ft, fr * dpy / ft).rg * 2.0 - 1.0;
				s.tilt += transpose(fr) * vec2(fnm.x, -fnm.y) * 0.5 * fine * (1.0 - max(rut, packed * 0.8) * 0.6 * trail);
			}
			// The wheel line's dip: the ground leans in toward the middle.
			// A worn gravel trail has a flatter wheel bed between eroded
			// shoulders. Soften the regular cross-slope without changing
			// tyre height or grade. Scour channels break up the banks.
			float wash = smoothstep(0.38, 0.69, n3 * 0.56 + spill * 0.44);
			float flatten = grassy * trail * (0.51 + 0.32 * wash);
			float slope_x = dot(wn.xz, across);
			float dip = -track * rut * 0.19 * trail * (1.0 - smoothstep(5.0, 30.0, dist));
			vec2 tilt = s.tilt * 1.1 * (1.0 - 0.45 * meadow) + across * (dip - flatten * slope_x);
			// Shallow runoff follows a meandering seam inside either bank.
			// Use the same profile for its facing, loose rim and damp silt.
			float scour = grassy * trail * (1.0 - smoothstep(8.0, 22.0, dist));
			if (scour > 0.0) {
				// Alternate banks with the bend and broad slope noise. A
				// matching pair would read as vehicle tracks.
				float bank = sign(lat) * (nw - 0.5 - 0.22 * bend);
				float seam = (a - (0.52 + 0.37 * (n2 - 0.5) + 0.17 * (n3 - 0.5))) / (0.046 + 0.09 * spill);
				float channel = scour * smoothstep(-0.09, 0.18, bank + 0.44 * (n3 - 0.5));
				float hollow = 1.0 - smoothstep(0.0, 1.12, abs(seam));
				float rim = 1.0 - smoothstep(0.0, 0.64, abs(abs(seam) - 1.12));
				tilt -= across * sign(lat) * seam * hollow * channel * 0.62;
				s.col *= 1.0 + channel * (0.15 * rim - (0.29 + 0.17 * rain_wet) * hollow);
				r_a = mix(r_a, 0.47, channel * hollow);
			}
			vec3 n_near = normalize(wn + vec3(tilt.x, 0.0, tilt.y));
			float r_near = r_a;
			h = s.h;
			// Steep ground: rock, meeting the soil by height too.
			if (rock > 0.01) {
				vec3 ra;
				vec3 rn;
				float rr;
				float rh;
				rock_surface(wpos, dwx, dwy, normalize(wn + stone_bump * 0.25), dist, canyon ? mix(vec3(dot(stone_tint, vec3(0.3333))), stone_tint, 0.86) * 1.25 : stone_tint, vec3(0.0, 1.0, 0.0), rock_moss, rock_snow * snowy, 1000.0, canyon && !alpine ? 0.62 : 10.0, ra, rn, rr, rh);
				float k = height_blend(s.h, rh, rock * (1.0 - trail), canyon ? 0.5 : 0.15);
				s.col = mix(s.col, ra, k);
				n_near = normalize(mix(n_near, rn, k));
				r_near = mix(r_near, rr, k);
				h = mix(h, rh, k);
			}
			if (creek > 0.01) {
				// Coarser shingle, with an irregular wet margin. Fade the
				// mineral colour into the normal soil above the waterline.
				Surf bank = layer(S_GRAVEL, p * 0.56, warp, dpx * 0.56, dpy * 0.56, 0.0, 0.47);
				float shore = smoothstep(0.21, 0.58, creek + 0.58 * (n3 - 0.5) + 0.4 * (bank.h - 0.5));
				float soak = smoothstep(0.32, 0.86, creek + (spill - 0.5) * 0.26);
				vec3 shingle = bank.col * vec3(0.54, 0.69, 0.72) * (0.27 + 1.13 * bank.h);
				s.col = mix(s.col, shingle, shore * (1.0 - 0.55 * rock)) * (1.0 - 0.48 * soak);
				n_near = normalize(n_near + vec3(bank.tilt.x, 0.0, bank.tilt.y) * shore);
				r_near = mix(r_near, 0.34, soak);
			}
			col = mix(far_col, s.col, near_k);
			nrm = normalize(mix(nrm, n_near, near_k));
			rough = mix(rough, r_near, near_k);
		}
	} else {
		float n4 = n(p * 2.9 + 0.1);
		vec3 field;
		vec3 path;
		float field_rough;
		float path_rough;
		float bump;
		ground_look(ground_a, p, n1, n2, n3, n4, rut, trail, field, path, field_rough, path_rough, bump);
		if (k_b > 0.0) {
			vec3 f2; vec3 p2; float fr2; float pr2; float b2;
			ground_look(ground_b, p, n1, n2, n3, n4, rut, trail, f2, p2, fr2, pr2, b2);
			field = mix(field, f2, k_b);
			path = mix(path, p2, k_b);
			field_rough = mix(field_rough, fr2, k_b);
			path_rough = mix(path_rough, pr2, k_b);
			bump = mix(bump, b2, k_b);
		}
		vec3 stone = vec3(0.36, 0.35, 0.34) * (0.55 + 0.6 * n4) * (0.8 + 0.3 * n2);
		col = mix(field, path, trail);
		col = mix(col, stone, rock * (1.0 - trail));
		rough = mix(mix(field_rough, path_rough, trail), 0.8, rock);
		vec3 nm1 = texture(noise_nrm, p * 0.45).xyz * 2.0 - 1.0;
		vec3 nm2 = texture(noise_nrm, p * 2.9).xyz * 2.0 - 1.0;
		vec2 tilt = (nm1.xy * 0.45 + nm2.xy * 0.55) * 0.25 * bump * mix(1.0, 2.0, rock);
		nrm = normalize(wn + vec3(tilt.x, 0.0, -tilt.y));
		h = n3;
	}
	// Dry sand lies in wind ripples a hand apart, crests wandering and running
	// into one another, in some places and smooth in others.
	float dry_sand = sandy * (1.0 - rain_wet) * (1.0 - rock) * (1.0 - trail * 0.85) * (1.0 - meadow);
	if (dry_sand > 0.01 && dist < 45.0) {
		vec2 along = vec2(0.86, 0.51);
		float ph = dot(p, along) * 6.0 + n(p * 0.05 + 1.7) * 5.0 + n(p * 0.17 + 5.1) * 0.9;
		float thin = 1.0 - smoothstep(0.1, 0.35, fwidth(ph));
		float amp = dry_sand * thin * smoothstep(0.34, 0.6, n(p * 0.034 + 7.7)) * smoothstep(45.0, 25.0, dist);
		// (rounded, the lee side a little steeper than the windward)
		float a = ph * TAU;
		float face = cos(a + 0.35 * sin(a));
		nrm = normalize(nrm - vec3(along.x, 0.0, along.y) * face * 0.2 * amp);
		col *= 1.0 + amp * 0.05 * sin(a);
	}
	// Rain: soil darkens and shines, water collects in the low spots and the wheel line.
	// The worn line exposes a cooler, fine soil between gravel pockets.
	// Silt collects in the small hollows first and stays wet in shade.
	float hollow = clamp(0.6 * (1.0 - h) + 0.4 * spill, 0.0, 1.0);
	float silt = smoothstep(0.36, 0.70, (1.0 - n2) * 0.38 + n3 * 0.32 + hollow * 0.30);
	float dirt = grassy * trail * (1.0 - smoothstep(20.0, 47.0, dist));
	float worn = dirt * silt * (0.28 + 0.54 * packed + 0.18 * rut);
	col *= mix(vec3(1.0), vec3(0.63, 0.60, 0.58), worn);
	rough = mix(rough, 0.68, worn);
	float wet = (1.0 - snowy) * rain_wet;
	// Fine soil records a narrow tyre print with two scuffed shoulders.
	// Resolve the shoulders only while they span several pixels, and
	// lose the print altogether over the larger stones.
	float px = fwidth(wander);
	float print_w = abs(wander) + (spill - 0.5) * 0.014;
	float print_k = dirt * (1.0 - smoothstep(0.006, 0.027, px))
			* smoothstep(0.26, 0.72, silt + 0.22 * wet - 0.44 * (h - 0.5));
	float tread = 1.0 - smoothstep(0.021, 0.037, print_w);
	float lip = 1.0 - smoothstep(0.002, 0.014, abs(print_w - 0.042));
	col *= 1.0 + print_k * (0.17 * lip - 0.24 * tread);
	rough = mix(rough, 0.53, print_k * tread);
	float washout = dirt * (1.0 - packed) * smoothstep(0.46, 0.68, 0.56 * n3 + 0.44 * spill);
	col *= mix(vec3(1.0), vec3(0.68, 0.54, 0.44), washout);
	// Sheltered hollows hold moisture between showers. Exclude the
	// wheel-polished high spots and let the rain response take over.
	float shelter = smoothstep(0.18, 1.36, sh.cover) * (1.0 - wet);
	float moist = dirt * shelter * smoothstep(0.38, 0.73, hollow + silt * 0.2) * (1.0 - packed * 0.58);
	col *= mix(vec3(1.0), vec3(0.63, 0.61, 0.58), moist);
	rough = mix(rough, 0.48, moist);
	float damp = wet * dirt * clamp(silt + sh.cover * 0.16, 0.0, 1.0);
	col *= 1.0 - 0.28 * damp;
	rough = mix(rough, 0.22, damp);
	col *= mix(1.0, mix(0.58, 0.7, sandy), wet);
	rough = mix(rough, 0.42 - 0.21 * damp, wet);
	float pool = wet * smoothstep(0.60, 0.72, 0.13 * damp + (1.0 - h) * 0.5 + n3 * 0.3 + rut * 0.4 + (1.0 - n2) * 0.2) * trail;
	if (pool > 0.0) {
		pool *= smoothstep(0.42, 0.58, n(p * 0.16 + 5.0));   // separate pools, not one stream
	}
	if (pool > 0.0) {
		vec2 rip = ripples(p, TIME) * smoothstep(30.0, 6.0, dist);
		col = mix(col, col * 0.3, pool);
		rough = mix(rough, 0.03, pool);
		nrm = normalize(mix(nrm, normalize(wn + vec3(rip.x, 0.0, rip.y) * 0.35), pool));
		spec = mix(spec, 0.5, pool);
	}
	ALBEDO = col;
	ROUGHNESS = rough;
	SPECULAR = mix(canyon ? 0.15 : spec, 0.5, wet);     // (dry sandstone has no sheen, even against a low sun)
	NORMAL = normalize((VIEW_MATRIX * vec4(nrm, 0.0)).xyz);
	SHADE_APPLY(sh)
}
