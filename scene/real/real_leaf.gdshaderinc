// Leaf cards: a crown is built from flat cards, each showing a whole cluster of
// leaves (or a spruce bough, or a spray of bare twigs) from the leaf atlas
// PlantBake draws at startup. The card's own normal carries the cluster's
// relief; it is bent toward the outside of the crown (CUSTOM0) so the crown
// shades as one rounded mass; light shines through (BACKLIGHT); baked AO from
// COLOR.a darkens the inside; snow settles on what faces up.
// Vertices with UV.x < 0 are solid wood (a distant tree's trunk and limbs
// ride in the same surface, to halve its draws).
#include "res://scene/real/wind.gdshaderinc"
#include "res://scene/real/bake.gdshaderinc"

uniform sampler2D leaf_albedo : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D leaf_data : filter_linear_mipmap, repeat_disable;   // rg normal, b shade (wood under 0.5), a cover
uniform float far_cut = 0.3;                     // the cover a far card keeps leaves at (needles more: a low one ran boughs together into drips)
uniform float snow = 0.0;
uniform float edge_fade = 0.0;                   // 1: a card seen edge-on dissolves (it showed as a long streak of smeared leaves)
uniform float skyward = 0.0;                     // how far normals turn to the sky, as the grass's do: thin upright stalks, black under a high sun without it
uniform float petals = 0.0;                      // 1: blossom, whose colour holds in the shade and on top (leaves go cooler and yellower)
uniform float translucency = 0.75;
uniform float roundness = 0.6;                   // how far the cards' normals bend to the crown's
uniform vec3 wood_color = vec3(0.2, 0.16, 0.12);  // twigs drawn in a cluster
uniform float shade_own = 0.9;                   // a tree's own crown in the canopy map (0: a bush, which adds none)

varying float ao;
varying vec3 tint;
varying float plant_d;
varying float gone;
varying vec3 wp;
varying vec3 v_bent;
varying vec3 v_tan;
varying vec3 v_bin;
varying vec3 v_face;
varying float above;    // metres above the root
#ifndef BAKE
varying vec4 v_shade;   // the land's Shade here (rgb ambient, a sun), from the vertex as the grass has it
#endif

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
#ifdef BAKE
	wp = VERTEX;
	tint = vec3(1.0);
#else
	plant_d = plant_distance(MODEL_MATRIX);
	gone = far_gone(origin, plant_d);
	bool folded = lod_gone(plant_d, gone);
	if (folded) {
		VERTEX = vec3(0.0);
	} else {
#ifndef STILL
		// (past sway_end nothing sways: its dozen sines are left out)
		float sway_k = sway_at(plant_d);
		if (sway_k > 0.0) {
			// (sway_size: a bigger tree must not sway by its size twice over; the same in real_bark / real_leaf, so leaves stay on their branches)
			VERTEX += wind_offset(transpose(MODEL_NORMAL_MATRIX), origin, UV2.x, UV2.y, TIME) * (sway_k * sway_size(MODEL_MATRIX));
		}
#endif
	}
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	tint = INSTANCE_CUSTOM.a > 0.0 ? INSTANCE_CUSTOM.rgb : vec3(1.0);
	above = wp.y - origin.y;
	// The land's shade (canopy, cloud, hill: three map lookups) once a vertex,
	// not once a pixel of every card: it changes over metres, a card is a
	// hand or two across. Not for the sun's shadow maps, which draw no colour.
	v_shade = vec4(1.0);
	if (!folded && PROJECTION_MATRIX[3][3] < 0.5) {
		float eye_d = length((VIEW_MATRIX * vec4(wp, 1.0)).xyz);
		// Solid wood (a far tree's trunk and limbs) stands under its own crown as bark does (real_bark).
		// (no dark foot here: fragment() adds it, see there)
		Shade sh = shade_plant(wp, eye_d, above, UV.x < -0.5 ? min(shade_own, 0.4) : shade_own, 0.0, 1.0);
		v_shade = vec4(sh.amb, sh.sun);
	}
#endif
	ao = COLOR.a;
	mat3 mv = mat3(MODELVIEW_MATRIX);
	v_bent = normalize(mv * CUSTOM0.xyz);
	v_tan = normalize(mv * TANGENT);
	v_face = normalize(mv * NORMAL);
	v_bin = cross(v_face, v_tan);
}

void fragment() {
#ifndef BAKE
	bool still = PROJECTION_MATRIX[3][3] > 0.5;
	float h = dither_moving(FRAGCOORD.xy, TIME, still);
	if (lod_drop(plant_d, gone, h) || in_the_way(wp, h, still)) {
		discard;
	}
#endif
	vec3 face = normalize(v_face);
	vec3 alb;
	vec3 n;
	float shade = ao;
	float leafy = 1.0;
	float heap = 0.0;
	if (UV.x < -1.5) {
		// Snow lying on a bough (PlantGen._snow_load).
		heap = 1.0;
		vec2 q = wp.xz + wp.y * vec2(0.6, 0.8);
		float fine = vnoise(q * 34.0);
		float soft = vnoise(q * 12.0 + 7.3);
		if (ao < 0.34 * fine + 0.2 * soft - 0.06) {
			discard;      // its rim frays into the needles
		}
		alb = vec3(0.88, 0.9, 0.95);
		vec3 rough = vec3(soft - 0.5, 0.0, vnoise(q * 12.0 + 31.7) - 0.5) * 0.7 + vec3(fine - 0.5, 0.0, vnoise(q * 34.0 + 11.0) - 0.5) * 0.3;
#ifndef BAKE
		rough *= 1.0 - smoothstep(10.0, 30.0, plant_d);     // (finer than a pixel further off)
#endif
		n = normalize(face * (FRONT_FACING ? 1.0 : -1.0) + (VIEW_MATRIX * vec4(rough, 0.0)).xyz);
		shade = mix(0.72, 1.0, smoothstep(0.0, 0.5, ao));
		leafy = 0.0;
	} else if (UV.x < -0.5) {
		// Solid wood.
		alb = COLOR.rgb * (0.7 + 0.5 * vnoise(wp.xy * vec2(9.0, 2.0) + wp.z * 5.0));
		n = face * (FRONT_FACING ? 1.0 : -1.0);
		leafy = 0.0;
	} else {
		// Relax the negative mip bias once clusters shrink to a few pixels.
		// Coverage and colour must use the same mip.
#ifdef BAKE
		float bias = 0.0;
		float cut = 0.5;
#else
		float bias = mix(-0.52, 0.18, smoothstep(7.0, 32.0, plant_d));
		// Far off the atlas's small copies blur thin leaves to a faint haze: keep
		// more of it, so a crown holds its mass instead of thinning away.
		float cut = mix(0.5, far_cut, smoothstep(12.0, 70.0, plant_d));
#endif
		vec4 data = texture(leaf_data, UV, bias);
		if (data.a < cut) {
			discard;
		}
#ifndef BAKE
		if (edge_fade > 0.0 && PROJECTION_MATRIX[3][3] < 0.5) {
			float facing = abs(dot(face, VIEW));
			if (dither_moving(FRAGCOORD.xy + vec2(11.0, 5.0), TIME, false) >= smoothstep(0.06, 0.26, facing) * edge_fade + 1.0 - edge_fade) {
				discard;
			}
		}
#endif
		vec3 tex = texture(leaf_albedo, UV, bias).rgb;
		float wood = step(data.b, 0.47);
		float tex_shade = wood > 0.5 ? clamp(data.b * 2.1, 0.0, 1.0) : clamp((data.b - 0.5) * 2.0, 0.0, 1.0);
		alb = tex * mix(COLOR.rgb * tint, wood_color, wood);
		// Close by, leaves lying under others are properly dark and each leaf turns
		// its own way to the light; further off (and in the pictures) the crown
		// shades as a mass. Eased with distance, so nothing changes in a step.
#ifdef BAKE
		float close = 0.0;
#else
		float close = 1.0 - smoothstep(7.0, 26.0, plant_d);
#endif
		shade *= mix(mix(mix(0.45, 0.22, close), 0.6, petals), 1.0, tex_shade);
		// Shaded leaves are deeper and cooler, the top ones paler and yellower.
		alb *= mix(vec3(1.0), mix(vec3(0.8, 0.92, 1.0), vec3(1.1, 1.05, 0.86), tex_shade), (1.0 - wood) * mix(0.5, 1.0, close) * (1.0 - petals));
		leafy = 1.0 - wood;
		vec3 t = data.rgb * 2.0 - 1.0;
		t.z = sqrt(max(1.0 - dot(t.xy, t.xy), 0.0));
		vec3 nc = normalize(v_tan) * t.x + normalize(v_bin) * t.y + face * t.z;
		if (!FRONT_FACING) {
			nc = -nc;
		}
		n = normalize(mix(nc, normalize(v_bent), roundness * mix(1.0, 0.5, close)));
		n = normalize(mix(n, VIEW_MATRIX[1].xyz, skyward));     // (the world's up, as the eye sees it)
	}
	// Snow lies in clumps on the upper faces of the outer branches.
	float s = 0.0;
	if (snow > 0.0 && heap < 0.5) {
		// (none on a face turned down or deep in the crown: there the clumps' noise is not worked out)
		float lie = smoothstep(0.4, 0.8, (INV_VIEW_MATRIX * vec4(n, 0.0)).y) * smoothstep(0.3, 0.7, ao);
		if (lie > 0.0) {
			// (small ragged clumps caught among the needles: one wash over a whole card read as grey paper)
			float clumps = smoothstep(0.42, 0.62, vnoise(wp.xz * 2.3 + wp.y * 1.7) * 0.45 + vnoise(wp.xz * 11.0 + wp.y * 7.0) * 0.55);
			s = min(snow * 1.6 * lie * clumps, 1.0);
			alb = mix(alb, vec3(0.88, 0.9, 0.95), s);
			shade = mix(shade, max(shade, ao), s);     // it lies on top of the needles, out of the shade between them
		}
	}
	s = max(s, heap);
	vec3 lit = alb * mix(0.42, 1.0, shade);
#ifdef BAKE
	ALBEDO = bake_out(lit, n, shade, leafy * (1.0 - s));
#else
	NORMAL = n;
	ALBEDO = lit * mix(1.0, 0.82, rain_wet);
	AO = shade;
	AO_LIGHT_AFFECT = 0.5;
	ROUGHNESS = mix(mix(0.72, 0.6, s), 0.32, rain_wet);
	SPECULAR = 0.35;
	// The diffuse lighting pass already multiplies transmitted light
	// by albedo. Ease the second tint where sun reaches the outer leaves.
	float transmit = shade_bounce.w * smoothstep(0.29, 0.95, shade);
	vec3 filter_col = mix(alb, sqrt(max(alb, vec3(0.0))) * vec3(1.25, 1.04, 0.82), 0.56 * transmit);
	BACKLIGHT = filter_col * translucency * leafy * (1.0 - s) * mix(0.4, 1.0, shade);
	Shade sh;       // (worked out in vertex())
	// All but the dark foot (shade_plant's rule: 0.4 over 1.2 m for solid wood,
	// 0.3 over 0.5 m for leaves). That is done here, a pixel at a time: a far
	// tree's trunk has a ring of vertices only every few metres, and from the
	// vertex the foot's shade ran up the whole of the first length of it.
	float foot_k = UV.x < -0.5 ? 1.0 - 0.4 * (1.0 - smoothstep(0.0, 1.2, above)) : 1.0 - 0.3 * (1.0 - smoothstep(0.0, 0.5, above));
	sh.amb = v_shade.rgb * foot_k;
	sh.sun = v_shade.a * mix(1.0, foot_k, 0.4);
	SHADE_APPLY(sh)
#endif
}
