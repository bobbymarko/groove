shader_type spatial;
render_mode cull_disabled;
// The meadow (RealGrass). Every instance is one tuft's slot on a fixed grid in
// the world; the whole tuft is made here from that slot's coordinates: where
// it roots (jittered), how tall, which way it leans, whether it carries a
// flower. The ground comes from the "field" texture RealGrass keeps round the
// eye (height, distance from the trail, how thick grass grows, which biome).
// Blades take the ground's normal, bent a little along their own curve close up,
// so the meadow is lit like the land under it but each blade catches the sun; their roots take the ground shader's colour at that spot,
// so gaps between tufts vanish. Gusts cross the field in step with the trees.
// The rings of tufts are one meadow. The finest ring's grid holds every tuft;
// each coarser ring's cell (twice the size) carries one of its four finer
// cells' tufts, its "heir", made from the same numbers: so a tuft far off is
// the very tuft that stands there close up. A tuft that is no heir stands only
// in the finest ring; an heir of one level stands to the middle ring's end,
// of two to the far ring's. Each kind dissolves away one by one (each tuft has
// a rank) before its ring ends, blades grow wider with distance to cover for
// the tufts gone, and at a ring's end the tufts that live on pass to the next
// ring's mesh at one distance, drawn the same by both: nothing pops or swaps.
// A tuft comes and goes at its full height, by a dither the TAA smooths, never
// by shrinking (Bob, 2026-12-05: tufts that rose as he rode up to them read as
// grass growing out of the ground).
// The far ring draws its tufts as cards (`card`): one upright quad a tuft,
// turned to the eye, showing a stretch of a strip of many fine blades
// (card_tex), rooted, coloured, lit and blown like the blades. Round the
// middle ring's end the middle ring's blades and the cards overlap over
// card_band metres either side and cross-fade by dither.

global uniform float rain_wet;
global uniform vec3 eye_pos;

uniform sampler2D field : filter_linear, repeat_enable;       // r height, g signed metres from the trail's middle, b density, a biome index
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;   // the ground shader's noise
uniform float field_size = 128.0;      // texels across (one metre each)
uniform float pitch = 0.25;            // metres between the finest ring's tuft slots
uniform int level = 0;                 // which ring this mesh is (0 the finest; its slots are pitch * 2^level apart)
uniform int levels = 3;                // how many rings there are
uniform float ring_out[3];             // where each ring ends: its own tufts are gone, the rest pass to the next ring
uniform float ring_fade[3];            // metres over which they shrink away before that
uniform float ring_width[3];           // blade width in each ring (it widens over the fade before)
uniform float ring_radius[3];          // tuft radius, by the furthest ring the tuft stands in
uniform float ring_flower[3];          // flower head size in each ring (0: none)
uniform float trail_half_width = 0.75;
uniform float groove_depth = 0.22;
uniform float bank_width = 0.7;
// Per biome (index from the field): blade colour, height in metres, share of
// tufts with a flower, whether the ground under is the grass ground (whose
// colour the roots take), and up to four flower colours.
uniform vec3 tip_color[8];
uniform float blade_height[8];
uniform float flower_share[8];
uniform bool sparse_flowers = false;
uniform float on_grass[8];
uniform vec3 flower_color[32];
uniform float flower_count[8];
// Per biome: the bare field's colour under it (rgb, SurfaceTex.grass_field) and
// how thick its meadow grows (a); a < 0: no scanned ground, the old noise colour.
uniform vec4 root_ground[8];
uniform float meadow_end = 56.0;       // the ground takes the meadow's colour past here (ground_tone)
uniform vec2 meadow_thin = vec2(5.0, 9.0);   // and part of it where the finest ring thins out
uniform bool card = false;             // this ring's tufts are cards
uniform sampler2D card_tex : filter_linear_mipmap_anisotropic, repeat_enable;   // r up the blade, g its shade, b dead, a cover
uniform float card_width = 1.5;        // metres
uniform float card_sharp = -1.05;       // read the strip this many size steps sharper than the screen asks: blades stay strokes, as thin geometry does, and the TAA smooths them
uniform float card_hold = 0.35;        // how much a card's cover is raised a size step down its texture
uniform float card_band = 0.0;         // blades and cards overlap this far either side of ring_out[1] (0: no cards)

#include "res://scene/real/ground_tone.gdshaderinc"
#include "res://scene/real/gust.gdshaderinc"
#include "res://scene/real/dither.gdshaderinc"
#define SHADE_BACKLIGHT
#include "res://scene/real/shade.gdshaderinc"

varying float v_k;
varying vec3 v_tip;
varying vec3 v_flower;      // rgb of the flower head, or -1
varying float v_var;
varying vec4 v_ground;
varying vec4 v_shade;      // the ground's Shade at the tuft: rgb ambient, a sun
varying float v_gust;      // the wind gust over the tuft, 0..1: blades bent by it show paler
varying float v_dead;      // 1 on a dead, straw-coloured blade
varying float v_fade;      // how much of the tuft is there (1 all of it; the rest dithered away)
varying vec2 v_card;       // a card's place on card_tex (x < -50: a blade, not a card)

uint hash_u(uvec2 q) {
	q = q * uvec2(1597334677u, 3812015801u);
	uint n = (q.x ^ q.y) * 1597334677u;
	n ^= n >> 16u;
	n *= 2246822519u;
	n ^= n >> 13u;
	return n;
}

float hf(uint n) {
	return float(n & 0xffffffu) / 16777216.0;
}

float n_at(vec2 p) {
	return textureLod(noise_tex, p, 0.0).r;
}

// The trail's groove and banks (TerrainStreamer's), which the field's height leaves out.
float groove(float a) {
	if (a < trail_half_width) {
		float q = a / trail_half_width;
		return -groove_depth * (1.0 - q * q);
	}
	if (a < trail_half_width + bank_width) {
		return 0.09 * sin(PI * (a - trail_half_width) / bank_width);
	}
	return 0.0;
}

// Which of a cell's four finer cells carries its tuft (l: the cell's level).
ivec2 heir(ivec2 c, int l) {
	uint h = hash_u(uvec2(c) + uvec2(uint(l) * 7919u, 104729u));
	return ivec2(int((h >> 8u) & 1u), int((h >> 9u) & 1u));
}

void vertex() {
	vec3 slot = MODEL_MATRIX[3].xyz;
	// This slot's cell on its ring's grid, then down to the finest grid by heirs.
	int grid = sparse_flowers && COLOR.b > 0.25 ? 1 : level;
	ivec2 cell = ivec2(floor(slot.xz / (pitch * float(1 << grid)))) + ivec2(1 << (20 - grid));
	for (int l = grid; l > 0; l--) {
		cell = cell * 2 + heir(cell, l);
	}
	uint h0 = hash_u(uvec2(cell));
	float r1 = hf(h0);
	float r2 = hf(hash_u(uvec2(h0, 1u)));
	float r4 = hf(hash_u(uvec2(h0, 3u)));
	vec2 root = (vec2(cell - ivec2(1 << 20)) + 0.5 + (vec2(r1, r2) - 0.5) * 0.95) * pitch;
	// Thinning: each tuft has a rank; it stands while its kind's fade (and, below, the density) is over
	// it, and is drawn by the one ring whose stretch it is in.
	float d = distance(root, eye_pos.xz);
	// Plainly outside this ring's stretch, whatever its reach (the tests below
	// bring `ring` to 0 for it): its reach is not worked out.
	float band = max(card_band, 0.0);
	bool outside = d >= ring_out[level] + band || d < (level > 0 ? ring_out[level - 1] - band : -1.0);
	// The furthest ring this tuft stands in: how many levels up it is the heir.
	int reach = 0;
	if (!outside) {
		ivec2 up = cell;
		for (int l = 1; l < levels; l++) {
			ivec2 parent = up >> 1;
			if (parent * 2 + heir(parent, l) != up) {
				break;
			}
			reach = l;
			up = parent;
		}
	}
	float ring = 1.0 - smoothstep(ring_out[reach] - ring_fade[reach], ring_out[reach], d);
	float ring_lo = level > 0 ? ring_out[level - 1] : -1.0;
	float ring_hi = ring_out[level];
	float handover = 1.0;
	if (card_band > 0.0) {
		// Blades give way to cards round the middle ring's end.
		float t = smoothstep(ring_out[1] - card_band, ring_out[1] + card_band, d);
		if (level == 1) {
			ring_hi += reach == 2 ? card_band : 0.0;
			handover = reach == 2 ? 1.0 - t : 1.0;
		} else if (level == 2) {
			ring_lo -= card_band;
			handover = t;
		}
	}
	if (d >= ring_hi || d < ring_lo) {
		ring = 0.0;
	}
	// Each tuft dissolves in over three quarters of its ring's fade, its rank
	// setting where: one that came in over two fifths (1.6 m of road for the
	// near ring, a quarter of a second at speed) still read as popping in
	// (Bob, 2026-12-05).
	float stand = smoothstep(0.0, 1.0, clamp((ring - r4 * 0.25) / 0.75, 0.0, 1.0)) * handover;
	// (the field is read, and a flower chosen, only for a tuft that may stand)
	vec4 nearest_field = vec4(0.0);
	int biome = 0;
	if (stand > 0.0) {
		nearest_field = texelFetch(field, ivec2(mod(floor(root + 0.5), field_size)), 0);
		biome = int(nearest_field.a + 0.5);
		// A flower's stalk and head are only on the tufts chosen for one.
		if (COLOR.b > 0.25) {
			float rank = hf(hash_u(uvec2(h0, 5u)));
			float share = flower_share[biome];
			if (flower_count[biome] < 0.5 || rank >= share * (sparse_flowers ? 4.0 : 1.0)) {
				stand = 0.0;
			} else if (rank >= share) {
				// Extra close flowers disappear with the fine blades.
				stand *= 1.0 - smoothstep(ring_out[0] - ring_fade[0], ring_out[0], d);
			}
		}
	}
	// Most vertices are of tufts not standing here or flowers not shown: those stop
	// now, before the costly part (the ground, the shade, the wind), as a point.
	v_k = 0.0;
	v_tip = vec3(0.0);
	v_flower = vec3(-1.0);
	v_var = 0.0;
	v_ground = vec4(0.0);
	v_shade = vec4(0.0);
	v_gust = 0.0;
	v_dead = 0.0;
	v_fade = stand;
	v_card = vec2(-100.0);
	if (stand <= 0.0) {
		VERTEX = vec3(0.0);
	} else {
		float r3 = hf(hash_u(uvec2(h0, 2u)));
		float r5 = hf(hash_u(uvec2(h0, 4u)));
		float r6 = hf(hash_u(uvec2(h0, 7u)));
		// The ground here.
		vec2 fuv = (root + 0.5) / field_size;
		vec4 f = textureLod(field, fuv, 0.0);
		float hx = textureLod(field, fuv + vec2(1.0 / field_size, 0.0), 0.0).r;
		float hz = textureLod(field, fuv + vec2(0.0, 1.0 / field_size), 0.0).r;
		vec3 gn = normalize(vec3(f.r - hx, 1.0, f.r - hz));
		// Interpolate signed offsets before taking the distance, or an
		// off-grid trail has no centre. Between unrelated route legs the
		// sign may reverse far from the path, so bound the cancellation.
		float lat = max(abs(f.g), abs(nearest_field.g) - 1.0);
		// The trail's ragged edge, as the ground shader draws it.
		float n2 = n_at(root * 0.07 + 0.3);
		float n3 = n_at(root * 0.45 + 0.7);
		float edge = trail_edge(trail_half_width, n2, n3);
		// Thinning out over the worn verge, broken up as the ground's edge is (real_ground's spill).
		float spill = n_at(root * 1.3 + 0.4);
		float margin = lat + (spill - 0.5) * 0.3 - edge;
		float off_trail = smoothstep(-0.06, 0.36, margin) * smoothstep(0.51, 0.73, lat);
		float steep = 1.0 - smoothstep(0.4, 0.54, 1.0 - gn.y + (n2 - 0.5) * 0.25);     // rock shows on steep ground (real_ground starts it at the same slope: a gap between the two was a bare strip)
		// Under thick leaf cover grass grows thin, and none at a trunk's or rock's foot.
		vec2 cover = shade_cover(root);
		float density = f.b * off_trail * steep * (0.7 + 0.3 * exp(-cover.x)) * (1.0 - 0.3 * min(cover.y, 1.0));
		float litter = woodland_floor(cover, n2, n3) * on_grass[biome];
		density *= 1.0 - 0.45 * litter;
		float grow = clamp((density - r3 * 0.92) / 0.08, 0.0, 1.0);     // (where it is, not how far off: never `stand`)
		// Behind the verge and under dense cover every vertex in the
		// tuft agrees. Collapse it before the wind and lighting work.
		if (grow <= 0.0) {
			VERTEX = vec3(0.0);
		} else {
			// How far through each handover this spot is: blades widen and flowers change size with it.
			float s0 = smoothstep(ring_out[0] - ring_fade[0], ring_out[0], d);
			float s1 = smoothstep(ring_out[1] - ring_fade[1], ring_out[1], d);
			float blade_width = mix(mix(ring_width[0], ring_width[1], s0), ring_width[2], s1);
			float flower_size = mix(ring_flower[0], ring_flower[1], s0);
			float flower_keep = 1.0;
			if (ring_flower[2] > 0.0) {
				flower_size = mix(flower_size, ring_flower[2], s1);
			} else {
				flower_keep = 1.0 - s1;        // a ring with no flowers: heads dissolve as they pass to it
			}
			float tuft_radius = ring_radius[reach];
			float patchy = 0.75 + 0.5 * n_at(root * 0.13 + 3.0);          // taller and shorter stretches
			float verge = smoothstep(0.0, 0.85, margin);
			float size = grow * mix(0.7, 1.25, r5) * patchy * (1.0 - 0.42 * litter) * mix(0.32, 1.0, verge);
			// The same rooted patch lies over across all three rings.
			// Move the flower and its stalk as a unit.
			float laid = smoothstep(0.51, 0.78, n2) * on_grass[biome] * (1.0 - 0.65 * litter);
			size *= 1.0 - 0.23 * laid;
			float H = blade_height[biome] * UV2.y * size;
			// The blade (or flower) within its tuft.
			float turn = r5 * TAU * 7.0;
			mat2 rot = mat2(vec2(cos(turn), sin(turn)), vec2(-sin(turn), cos(turn)));
			// Crop the whole tuft at the worn edge, including the distant
			// ring's wide feet when drawn as blades close to the camera.
			vec2 base = rot * VERTEX.xz * min(tuft_radius * (0.5 + r4), max(lat - 0.58, 0.0));
			float la = UV2.x + turn;
			vec2 lean = vec2(cos(la), sin(la));
			float k = UV.y;
			float bend = COLOR.r * mix(0.68, 1.85, r6 * r6) * mix(0.58, 1.0, verge);     // some clumps stand upright, a few flop open
			// Wind: gusts travelling across the field, a little flutter in each tuft.
			float gust = wind_gust(root, TIME) * (1.0 - 0.46 * litter);
			vec2 push = WIND_DIR * (0.06 + 0.3 * laid + 0.42 * gust) + lean * 0.032 * sin(TIME * (2.0 + 3.0 * r1) + r2 * TAU) * (0.4 + gust);
			// (out of snow or sand it stands deeper: a cut foot shows there)
			vec3 p = vec3(root.x + base.x, f.r + groove(lat) - mix(0.1, 0.03, on_grass[biome]), root.y + base.y);
			bool flower = COLOR.b > 0.75 && !card;
			v_flower = vec3(-1.0);
			float fc = flower_count[biome];
			if (COLOR.b > 0.25) {
				// A head on a stalk: only on the tufts chosen for one (the stalk is a
				// straight blade, COLOR.b 0.5, that goes the way of the head).
				H *= min(flower_size * 4.0, 1.0);
				v_fade *= flower_keep;
			}
			if (flower) {
				v_flower = flower_color[biome * 4 + int(min(hf(hash_u(uvec2(h0, 6u))) * fc, fc - 1.0))];
				float stalk = H * 1.12;
				p.y += stalk;
				p.xz += push * stalk;
				// UV.x, COLOR.g: the petal's corner in the head's disc: five wedges
				// round the middle, a shallow cup tilted a little toward the lean.
				vec2 corner = vec2(UV.x, COLOR.g * 2.0 - 1.0);
				vec2 pet = rot * corner * (H > 0.0 ? 0.038 * flower_size : 0.0);
				p += vec3(pet.x, dot(pet, lean) * 0.4 + length(pet) * 0.3, pet.y);
				k = 1.0 + length(corner);          // past 1: how far out from the head's middle (the fragment's eye and petal)
			} else if (card) {
				// A card: upright, turned to the eye, its top blown with the gusts;
				// each shows its own stretch of the strip (which repeats side to side).
				vec2 to_eye = normalize(eye_pos.xz - root + vec2(1e-4));
				vec2 across = vec2(-to_eye.y, to_eye.x);
				// Narrower by the trail, so a card never reaches over the gravel.
				float w = min(card_width * mix(0.85, 1.15, r2), 2.0 * max(lat - edge + 0.2, 0.15));
				H *= 1.1;                      // the strip's tallest blades: a little over the tallest tuft's
				p.y += H * k;
				p.xz += push * H * k * k + across * UV.x * w * 0.5;
				// The strip is 4 wide for 1 high; a card w wide and H high shows as
				// much of it as keeps its blades their shape.
				v_card = vec2(r1 * 7.0 + (UV.x * 0.5 + 0.5) * w / max(H, 0.05) * 0.25, 1.0 - k);
			} else {
				// Long blades have a stiff base and a flexible last third.
				// As a tip bows, spend its height on lateral reach. Stalks
				// have zero bend, so the flower stays on the stem.
				float curl = bend * k;
				p.y += H * k * (1.0 - curl * (0.12 + 0.26 * k));
				p.xz += (lean * bend * (0.74 + 0.26 * k) + push) * H * k * k;
				// Width: across the lean, turned part way to face the eye so blades are never edge-on.
				vec2 side = vec2(-lean.y, lean.x);
				vec2 to_eye = normalize(eye_pos.xz - root + vec2(1e-4));
				vec2 facing = vec2(-to_eye.y, to_eye.x);
				side = normalize(mix(side, facing * sign(dot(side, facing) + 1e-4), 0.6));
				// Blades only this ring and nearer ones have narrow to nothing before it ends.
				blade_width *= mix(0.5, 1.0, on_grass[biome]);       // dry blades are wires
				blade_width *= VERTEX.y > 1.5 ? 1.0 - s0 : (VERTEX.y > 0.5 ? 1.0 - smoothstep(ring_out[1] - min(ring_fade[1], 6.0), ring_out[1], d) : 1.0);
				gn = normalize(gn + (vec3(lean.x, 0.0, lean.y) * (0.15 + 0.45 * k) + vec3(side.x, 0.0, side.y) * UV.x * 0.35) * (1.0 - smoothstep(8.0, 22.0, d)));
				p.xz += side * UV.x * blade_width * COLOR.g * (1.0 - k * k * 0.91) * min(size * 1.5, 1.0) * (0.6 + 0.8 * r2);
			}
			VERTEX = p - slot;
			NORMAL = gn;
			v_k = k;
			// (dry grass standing out of snow or sand keeps its own straw: the meadow's yellow patches turned it orange)
			v_tip = tip_color[biome] * mix(0.86, 1.16, r1) * mix(vec3(1.0), mix(vec3(1.12, 1.04, 0.86), vec3(0.82, 0.84, 0.9), 1.0 - on_grass[biome]), r3)
					* mix(vec3(1.0), meadow_patch(n_at(root * 0.045 + 5.3)), on_grass[biome]);
			// Cool new growth in sheltered patches, straw tips on exposed blades.
			v_tip *= mix(vec3(1.0), vec3(0.78, 0.92, 0.96), min(cover.x, 1.0) * on_grass[biome]);
			v_gust = gust;
			// Straw collects in patches where long grass has fallen over.
			v_dead = COLOR.b < 0.25 && fract(COLOR.a * 3.7 + r6 * 5.3) < 0.04 + 0.12 * laid ? 1.0 : 0.0;
			// Colour follows the root through a gust. Reuse the tuft's noise
			// here instead of sampling it per fragment through overlapping cards.
			float n1 = n_at(root * 0.011);
			float dryness = smoothstep(0.35, 0.75, n1);
			v_tip *= mix(vec3(1.0), vec3(1.3, 1.08, 0.75), dryness * 0.6 * on_grass[biome]) * (0.76 + 0.46 * n3);
			vec4 soil = root_ground[biome];
			vec3 ground = soil.rgb * ground_macro(1, n1, n2);
			if (soil.a < 0.0) {
				ground = mix(vec3(0.07, 0.13, 0.035), vec3(0.15, 0.16, 0.06), dryness) * (0.75 + 0.45 * n3);
			} else {
				float share = meadow_share(d, soil.a, meadow_end, meadow_thin);
				ground = mix(ground, meadow_tone(tip_color[biome], n3) * meadow_deep(d), share);
			}
			v_ground = vec4(mix(v_tip * 0.45, ground * 0.8, on_grass[biome]), 0.85 + 0.3 * n3);
			v_var = COLOR.a;
			Shade sh = shade_ground_from(cover, p, distance(p, eye_pos));
			v_shade = vec4(sh.amb, sh.sun);
		}
	}
}

void fragment() {
	float k = v_k;
	float var = v_var;
	float dead = v_dead;
	float cover = 1.0;
	if (v_card.x > -50.0) {
		vec4 t = texture(card_tex, v_card, card_sharp);
		// The strip's smaller copies average its thin blades with the air
		// between, and the blades would thin away with distance: cover is
		// raised with the copy's size step, so the field holds its density.
		vec2 px = v_card * vec2(textureSize(card_tex, 0));
		vec2 dx = dFdx(px);
		vec2 dy = dFdy(px);
		float lod = max(0.0, 0.5 * log2(max(dot(dx, dx), dot(dy, dy))) + card_sharp);
		cover = min(t.a * (1.0 + card_hold * lod), 1.0);
		k = t.r;
		var = t.g;
		dead = step(0.5, t.b);
	}
	float keep = v_fade * cover;
	if (keep < 1.0 && dither_moving(FRAGCOORD.xy, TIME, false) >= keep) {
		discard;
	}
	vec3 tip = mix(v_tip, vec3(0.27, 0.23, 0.12) * v_ground.a, dead);
	tip *= mix(vec3(1.0), vec3(1.35, 1.12, 0.79), smoothstep(0.66, 0.95, k) * smoothstep(0.6, 0.95, var));
	// Root to tip: the foot in the meadow's own shade (the ground's colour, a
	// little deeper), the blade lightening up its length, the tip palest.
	vec3 root = v_ground.rgb;
	vec3 col = mix(root, tip, smoothstep(0.0, 0.85, k));
	col *= mix(0.92, 1.08, var) * mix(1.0, 1.1, smoothstep(0.6, 1.0, k));
	// A gust bends the blades over and their paler sides catch the light: waves run across the field.
	col *= 1.0 + 0.16 * v_gust * smoothstep(0.2, 0.8, k);
	float back = 0.5 * min(k, 1.0);
	if (v_flower.r >= 0.0) {
		// Petals: the flower's colour as a matt surface (pale petals reflect
		// about two thirds of the light, not all of it: at full strength they
		// stood out of a dark meadow as if lit from inside), a little darker
		// toward the middle, round a yellow eye.
		float r = k - 1.0;
		col = v_flower * 0.62 * mix(0.8, 1.0, smoothstep(0.3, 0.9, r));
		col = mix(vec3(0.5, 0.36, 0.05), col, smoothstep(0.24, 0.36, r));
		back = 0.2;
	}
	NORMAL = normalize(NORMAL) * (FRONT_FACING ? 1.0 : -1.0);     // the ground's normal, whichever face shows
	ALBEDO = col * mix(1.0, 0.8, rain_wet);
	// A soft sheen toward the tips (blades are waxy), more when wet.
	ROUGHNESS = mix(mix(0.8, 0.55, smoothstep(0.4, 1.0, k)), 0.4, rain_wet);
	// (low: against a low sun a stronger one turned the whole meadow chalky)
	SPECULAR = mix(0.08, 0.16, smoothstep(0.4, 1.0, k));
	BACKLIGHT = col * back;
	Shade sh;
	sh.amb = v_shade.rgb;
	sh.sun = v_shade.a;
	SHADE_APPLY(sh)
}
