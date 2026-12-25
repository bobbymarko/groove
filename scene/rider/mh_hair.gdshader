shader_type spatial;
render_mode cull_disabled, depth_prepass_alpha;
// Hair and beards of a MakeHuman rider (MhCharacter): cards whose grey picture
// is the strands. Each strand gets its own light and shade: dark gaps between
// strands (albedo and shadow from the picture), a bump per strand
// (hair_normal, made from the picture by tools/mh_textures.py) so the shine
// breaks up along the strands, a shine that runs across them (anisotropy), and
// light from behind glowing through. The solid middle of each card is drawn first
// (depth prepass); its thin edges are then blended in, so the hairline and the tips
// fade out softly instead of ending in a jagged cut.

uniform sampler2D hair_tex : filter_linear_mipmap_anisotropic;
uniform sampler2D hair_normal : hint_normal, filter_linear_mipmap_anisotropic;
uniform bool has_normal = false;
uniform vec4 tint : source_color = vec4(0.3, 0.2, 0.12, 1.0);
uniform float strand_contrast = 2.2;
uniform float normal_depth = 0.7;

void fragment() {
	vec4 t = texture(hair_tex, UV);
	// Strand brightness, 0..1. Made linear here: a grey picture with transparency that is not
	// VRAM compressed has no sRGB format, so source_color would leave it too bright.
	float g = pow(clamp(t.r, 0.0, 1.0), 2.2);
	float s = pow(g, strand_contrast);
	// Gaps between strands are a darker shade of the hair; lit strands a lighter one.
	vec3 dark = tint.rgb * 0.16;
	vec3 light = min(tint.rgb * 1.45 + vec3(0.025), vec3(1.0));
	ALBEDO = mix(dark, light, s);
	AO = mix(0.35, 1.0, g);
	AO_LIGHT_AFFECT = 0.5;
	ROUGHNESS = mix(0.9, 0.6, s);
	SPECULAR = 0.3;
	ANISOTROPY = 0.3;
	if (has_normal) {
		NORMAL_MAP = texture(hair_normal, UV).rgb;
		NORMAL_MAP_DEPTH = normal_depth;
	}
	BACKLIGHT = tint.rgb * 0.45 + vec3(0.03);
	RIM = 0.2;
	RIM_TINT = 0.8;
	ALPHA = smoothstep(0.08, 0.75, t.a);     // the solid middle reaches 1 (drawn first)
}
