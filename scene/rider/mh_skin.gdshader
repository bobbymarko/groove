shader_type spatial;
// Skin of a MakeHuman rider (MhCharacter). UV2 carries, per vertex, a bit for
// every part that lies over it (tools/build_mh_parts.py: low byte in U, high
// byte as 1 - V after the glTF flip). Skin under a part being worn is tucked a
// little inward, so it never shows through cloth when the body bends.

uniform sampler2D skin_tex : source_color, filter_linear_mipmap_anisotropic;
uniform int worn = 0;            // bits of the parts worn now (CharacterLook part "bit")
uniform float tuck = 0.02;       // metres

void vertex() {
	int lo = int(round(UV2.x));
	int hi = int(round(1.0 - UV2.y));
	if (((lo | (hi << 8)) & worn) != 0) {
		VERTEX -= NORMAL * tuck;
	}
}

void fragment() {
	ALBEDO = texture(skin_tex, UV).rgb;
	ROUGHNESS = 0.62;
	SPECULAR = 0.35;
	RIM = 0.12;
	RIM_TINT = 0.6;
}
