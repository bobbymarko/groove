shader_type spatial;
render_mode cull_disabled;
// Hard riding gear on a MakeHuman rider (MhCharacter): helmet, shoes, glasses, as tools/build_kit.py
// makes them. The picture's alpha says how much of the chosen colour a texel takes (black rubber and
// a mirrored lens: none), and UV2 holds roughness and metal.

uniform sampler2D gear_tex : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D gear_normal : hint_normal, filter_linear_mipmap_anisotropic;
uniform bool has_normal = false;
uniform vec3 tint : source_color = vec3(1.0);
uniform float layer_bias = 0.0;  // metres toward the camera, as mh_cloth.gdshader

void vertex() {
	vec4 view = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	if (!IN_SHADOW_PASS) {
		view.xyz += normalize(-view.xyz) * layer_bias;
	}
	POSITION = PROJECTION_MATRIX * view;
}

void fragment() {
	vec4 paint = texture(gear_tex, UV);
	ALBEDO = paint.rgb * mix(vec3(1.0), tint, paint.a);
	if (has_normal) {
		NORMAL_MAP = texture(gear_normal, UV).rgb;
	}
	ROUGHNESS = UV2.x;
	METALLIC = UV2.y;
	SPECULAR = 0.45;
}
