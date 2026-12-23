shader_type spatial;
// Skin of a MakeHuman rider (MhCharacter). UV2 carries, per vertex, a bit for
// every part that lies over it (tools/build_mh_parts.py: low byte in U, high
// byte as 1 - V after the glTF flip). Skin under a part being worn is tucked a
// little inward, so it never shows through cloth when the body bends.
// Looks: light soaks into the skin (subsurface scattering), creases from the
// skin picture (skin_normal) and fine pores on top: the skin's own painted
// pores (detail) when it has them, else a tiled pattern (pores). A skin with an
// orm picture takes its shadow in folds (red) and roughness (green) from it.

uniform sampler2D skin_tex : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D skin_normal : hint_normal, filter_linear_mipmap_anisotropic;
uniform sampler2D pores : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float pore_scale = 22.0;     // pore tiles across the body's texture
uniform float pore_strength = 1.0;
uniform float crease_strength = 1.0;
uniform sampler2D detail : hint_normal, filter_linear_mipmap_anisotropic;
uniform bool has_detail = false;
uniform float detail_strength = 3.0;
uniform float cavity = 0.35;     // pores and fine creases a little darker
uniform sampler2D orm : filter_linear_mipmap_anisotropic;
uniform bool has_orm = false;
uniform int worn = 0;            // bits of the parts worn now (CharacterLook part "bit")
uniform float tuck = 0.004;      // metres; little, so skin and cloth meet at a collar or cuff (the cloth is drawn in front)
uniform int deep = 0;            // bits of the bottoms: skin under them tucks in further,
uniform float tuck_deep = 0.015; // as trouser legs and seats bend more

void vertex() {
	int lo = int(round(UV2.x));
	int hi = int(round(1.0 - UV2.y));
	int mask = lo | (hi << 8);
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
	vec3 c = texture(skin_tex, UV).rgb;
	ALBEDO = c;
	vec2 crease = (texture(skin_normal, UV).xy * 2.0 - 1.0) * crease_strength;
	vec2 pore = has_detail
		? (texture(detail, UV).xy * 2.0 - 1.0) * detail_strength
		: (texture(pores, UV * pore_scale).xy * 2.0 - 1.0) * pore_strength;
	NORMAL_MAP = blend_normals(crease, pore) * 0.5 + 0.5;
	// Where the surface dips (pores, creases), less light gets in and it is rougher.
	float dip = smoothstep(0.04, 0.35, length(pore) + length(crease) * 0.5);
	ALBEDO *= 1.0 - cavity * dip;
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
	ROUGHNESS = min(ROUGHNESS + dip * 0.18, 1.0);
	SPECULAR = 0.42;
	SSS_STRENGTH = 0.45;
	RIM = 0.06;
	RIM_TINT = 0.7;
}
