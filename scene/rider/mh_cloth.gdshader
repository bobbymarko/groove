shader_type spatial;
render_mode cull_disabled;
// Clothes of a MakeHuman rider (MhCharacter): a grey fabric texture tinted the
// chosen colour. Like the skin (mh_skin.gdshader), vertices under a part worn
// on top (trousers under a shirt, shoes under trousers) carry its bit in UV2
// and are tucked in, so a lower layer never shows through an upper one.

uniform sampler2D cloth_tex : source_color, filter_linear_mipmap_anisotropic;
uniform vec3 tint : source_color = vec3(1.0);
uniform int worn = 0;
uniform float tuck = 0.02;
uniform float roughness = 0.85;

void vertex() {
	int lo = int(round(UV2.x));
	int hi = int(round(1.0 - UV2.y));
	if (((lo | (hi << 8)) & worn) != 0) {
		VERTEX -= NORMAL * tuck;
	}
}

void fragment() {
	ALBEDO = texture(cloth_tex, UV).rgb * tint;
	if (!FRONT_FACING) {
		ALBEDO *= 0.3;           // the inside of a sleeve or waistband is in shade
		NORMAL = -NORMAL;
	}
	ROUGHNESS = roughness;
}
