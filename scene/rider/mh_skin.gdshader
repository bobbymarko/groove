shader_type spatial;
// Skin of a MakeHuman rider (MhCharacter). UV2 carries, per vertex, a bit for
// every part that lies over it (tools/build_mh_parts.py: low byte in U, high
// byte as 1 - V after the glTF flip). Skin under a part being worn is tucked a
// little inward, so it never shows through cloth when the body bends.
// Looks: light soaks into the skin (subsurface scattering), creases from the
// skin picture (skin_normal) and fine pores on top: a tiled pattern (pores),
// and the skin's own painted ones (detail) when it has them. A skin with an
// orm picture takes its shadow in folds (red) and roughness (green) from it.

uniform sampler2D skin_tex : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D skin_normal : hint_normal, filter_linear_mipmap_anisotropic;
uniform sampler2D pores : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float pore_scale = 22.0;     // pore tiles across the body's texture
uniform float pore_strength = 0.9;
uniform float crease_strength = 1.0;
uniform sampler2D detail : hint_normal, filter_linear_mipmap_anisotropic;
uniform bool has_detail = false;
uniform float detail_strength = 3.0;
uniform float cavity = 0.35;     // pores and fine creases a little darker
uniform sampler2D orm : filter_linear_mipmap_anisotropic;
uniform bool has_orm = false;
uniform vec3 tone = vec3(1.0);   // for a skin whose picture is paler than its name
uniform int worn = 0;            // bits of the parts worn now (CharacterLook part "bit")
uniform float tuck = 0.004;      // metres; little, so skin and cloth meet at a collar or cuff (the cloth is drawn in front)
uniform int deep = 0;            // bits of the bottoms: skin under them tucks in further,
uniform float tuck_deep = 0.015; // as trouser legs and seats bend more
uniform bool shod = false;       // in shoes: the feet are not drawn (toes and heels came through)
uniform vec3 foot_l;             // the ankles, and which way each shin points down,
uniform vec3 foot_r;             // set each frame (mh_character.gd)
uniform vec3 down_l = vec3(0.0, -1.0, 0.0);
uniform vec3 down_r = vec3(0.0, -1.0, 0.0);
uniform vec3 ball_l = vec3(0.0, -1000.0, 0.0);   // and the balls of the feet: toes come up level with
uniform vec3 ball_r = vec3(0.0, -1000.0, 0.0);   // the ankle at the top of a pedal stroke
varying vec3 at;

float hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float blotch(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

void vertex() {
	int lo = int(round(UV2.x));
	int hi = int(round(1.0 - UV2.y));
	int mask = lo | (hi << 8);
	at = VERTEX;
	if ((mask & worn) != 0) {
		VERTEX -= NORMAL * ((mask & deep) != 0 ? tuck_deep : tuck);
	}
}

// Two normal maps as one: add their slopes ("whiteout" blend). Only .xy are
// read, as Godot keeps two channels of a normal map.
vec3 blend_normals(vec2 a, vec2 b) {
	vec2 xy = a + b;
	return vec3(xy, sqrt(max(0.0, 1.0 - dot(xy, xy))));
}

void fragment() {
	if (shod) {
		// This leg's own foot only: the other passes close by its calf on the pedals.
		bool left = (at.x - 0.5 * (foot_l.x + foot_r.x)) * (foot_l.x - foot_r.x) > 0.0;
		vec3 from = at - (left ? foot_l : foot_r);
		// From 3 cm above the ankle down; every shoe has a sock that reaches higher.
		if ((length(from) < 0.3 && dot(from, left ? down_l : down_r) > -0.03) || distance(at, left ? ball_l : ball_r) < 0.12) {
			discard;
		}
	}
	vec3 c = texture(skin_tex, UV).rgb;
	// Deep skin is rich and warm, and smoother in its shine: its pictures come out
	// ashy under this light, and pores that read on fair skin look like pits on it.
	float rich = 1.0 - smoothstep(0.1, 0.24, dot(c, vec3(0.3, 0.59, 0.11)));
	if (rich > 0.0) {
		vec3 warm = max(mix(vec3(dot(c, vec3(0.3, 0.59, 0.11))), c, 1.06), 0.0) * vec3(1.42, 1.24, 1.12);
		vec2 lip = (UV - vec2(0.908, 0.515)) / vec2(0.017, 0.03);
		warm *= mix(vec3(1.0), vec3(1.12, 0.88, 0.9), 1.0 - smoothstep(0.5, 1.1, length(lip)));
		c = mix(c, warm, rich);
	}
	// And the palest parts of the fair pictures are chalk white: some colour back in them.
	c *= mix(vec3(1.0), vec3(0.94, 0.79, 0.71), smoothstep(0.38, 0.72, dot(c, vec3(0.3, 0.59, 0.11)))) * tone;
	ALBEDO = c;
	vec2 crease = (texture(skin_normal, UV).xy * 2.0 - 1.0) * crease_strength;
	// Tiled pores on every skin, two sizes of them so no tiling shows.
	// (Past a dozen metres a pore is far smaller than a pixel: other riders go without the three lookups.)
	float pored = 1.0 - smoothstep(9.0, 13.0, -VERTEX.z);
	vec2 pore = vec2(0.0);
	if (pored > 0.0) {
		pore = (texture(pores, UV * pore_scale).xy * 2.0 - 1.0) * pore_strength
			+ (texture(pores, mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)) * UV * pore_scale * 0.43).xy * 2.0 - 1.0) * pore_strength * 0.7;
	}
	if (has_detail && pored > 0.0) {
		pore += (texture(detail, UV).xy * 2.0 - 1.0) * detail_strength;
	}
	// The body's part of the picture is stretched over more skin: its pores would come out as spots.
	float body = 1.0 - smoothstep(0.6, 0.66, UV.x);
	pore *= (1.0 - 0.6 * rich) * (1.0 - 0.5 * body) * pored;
	NORMAL_MAP = blend_normals(crease, pore) * 0.5 + 0.5;
	// Where the surface dips (pores, creases), less light gets in and it is rougher.
	float dip = smoothstep(0.04, 0.35, length(pore) + length(crease) * 0.5);
	ALBEDO *= 1.0 - cavity * dip * (1.0 - 0.7 * rich);
	// Never one even colour: blood nearer the surface here, sallow there, a few freckles.
	float close = 1.0 - smoothstep(3.0, 9.0, length(VERTEX));
	float uneven = 0.5;
	if (close > 0.0) {
		float big = blotch(UV * 34.0) * 0.6 + blotch(UV * 81.0 + 7.0) * 0.4;
		float small = blotch(UV * 230.0 + 3.0) * 0.35 + blotch(UV * 520.0) * 0.65;
		uneven = mix(0.5, small, close);
		ALBEDO *= mix(vec3(1.0), mix(mix(vec3(1.05, 1.03, 0.97), vec3(1.0, 0.86, 0.84), smoothstep(0.25, 0.75, big)),
				mix(vec3(1.06, 1.05, 1.03), vec3(0.98, 0.93, 0.9), smoothstep(0.25, 0.75, big)), rich), close * 0.8);
		ALBEDO *= 1.0 + (small - 0.5) * 0.09 * close;
		float speck = smoothstep(0.8, 0.9, blotch(UV * 300.0 + 41.0)) * smoothstep(0.45, 0.75, blotch(UV * 21.0 + 5.0));
		ALBEDO *= 1.0 - vec3(0.05, 0.1, 0.13) * speck * close * (1.0 - rich) * (1.0 - 0.6 * body);
	}
	NORMAL_MAP_DEPTH = 1.0;
	// Darker spots (pores, creases, stubble) are a little rougher than the skin around them.
	float lum = dot(c, vec3(0.3, 0.59, 0.11));
	ROUGHNESS = mix(0.58, 0.44, smoothstep(0.1, 0.6, lum));
	if (has_orm) {
		vec3 o = texture(orm, UV).rgb;
		ROUGHNESS = mix(0.36, 0.62, o.g);
		AO = mix(1.0, o.r, 0.8);
		AO_LIGHT_AFFECT = 0.3;
	}
	// Skin's shine is broken up and faint; an even one is what makes it look like plastic.
	ROUGHNESS = clamp(ROUGHNESS + 0.08 + dip * 0.2 + (uneven - 0.5) * mix(0.3, 0.12, rich), 0.0, 1.0);
	SPECULAR = 0.36 * (1.0 - 0.6 * dip);
	SSS_STRENGTH = 0.28;
}
