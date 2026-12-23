shader_type spatial;
render_mode cull_disabled, depth_draw_never, shadows_disabled;
// Eyebrows of a MakeHuman rider (MhCharacter): fine hairs laid on the skin. The
// picture's own colour is nearly black, so only its transparency is used and the
// colour comes from the hair; the edges blend softly into the skin.

uniform sampler2D brow_tex : source_color, filter_linear_mipmap_anisotropic;
uniform vec4 tint : source_color = vec4(0.2, 0.14, 0.1, 1.0);

void fragment() {
	float a = texture(brow_tex, UV).a;
	ALBEDO = tint.rgb;
	ROUGHNESS = 0.9;
	SPECULAR = 0.1;
	ALPHA = smoothstep(0.0, 0.7, a) * 0.85;
}
