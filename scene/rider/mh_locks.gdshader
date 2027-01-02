shader_type spatial;
render_mode cull_disabled, alpha_to_coverage;
// Locks of hair grown on a MakeHuman rider's own head (tools/build_hair.py): ribbons,
// each a picture of some twenty hairs. Light runs along hair, not across it: a pale
// gleam near where a shiny surface would have one, and a broad one in the hair's own
// colour beside it, both broken up hair by hair. UV2: a number of each ribbon's own,
// and how deep in the hair it lies (0 on the skin, 1 on top), which shades it. The
// first also counts, in whole eighths, how much of the ribbon lies on clothes here.

uniform sampler2D hair_tex : filter_linear_mipmap_anisotropic, repeat_disable;      // (or the roots show past the tips)
uniform vec3 tint : source_color = vec3(0.3, 0.2, 0.12);
uniform float shine = 1.0;
uniform float layer_bias = 0.0;  // metres toward the camera where it lies on clothes, which are drawn nearer too (mh_cloth.gdshader)

varying vec3 out_of_head;
varying vec3 along;
varying float strand;
varying float own_number;

void vertex() {
	out_of_head = NORMAL;
	along = BINORMAL;
	own_number = fract(UV2.x);
	if (!IN_SHADOW_PASS) {
		vec4 view = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
		view.xyz += normalize(-view.xyz) * layer_bias * floor(UV2.x) / 8.0;
		POSITION = PROJECTION_MATRIX * view;
	} else {
		POSITION = PROJECTION_MATRIX * (MODELVIEW_MATRIX * vec4(VERTEX, 1.0));
	}
}

void fragment() {
	vec4 t = texture(hair_tex, UV);
	strand = t.r;
	// From afar the hairs average out thinner than they are.
	float far = max(0.0, textureQueryLod(hair_tex, UV).x);
	ALPHA = smoothstep(0.1, 0.62, t.a * (1.0 + far * 0.15));
	ALPHA_SCISSOR_THRESHOLD = 0.45;       // drawn as solid hairs: a bunch of riders can't afford blended ones
	ALPHA_ANTIALIASING_EDGE = 0.3;
	ALPHA_TEXTURE_COORDINATE = UV * vec2(textureSize(hair_tex, 0));
	float deep = mix(0.5, 1.0, smoothstep(0.0, 0.75, UV2.y));
	float root = mix(0.88, 1.0, smoothstep(0.0, 0.35, UV.y));
	ALBEDO = pow(tint, vec3(mix(1.08, 0.98, t.r))) * mix(0.36, 1.35, t.r) * (0.72 + 0.5 * own_number) * deep * root + vec3(0.004);
	NORMAL = normalize(out_of_head);      // (either side of a ribbon is lit as the head is)
	AO = deep;
	AO_LIGHT_AFFECT = 0.3;
	ROUGHNESS = 0.7;
	SPECULAR = 0.12;
}

void light() {
	vec3 T = normalize(along);
	float facing = clamp((dot(NORMAL, LIGHT) + 0.3) / 1.3, 0.0, 1.0);
	DIFFUSE_LIGHT += facing * ATTENUATION * LIGHT_COLOR / PI;
	vec3 H = normalize(LIGHT + VIEW);
	float shift = strand - 0.55;
	float a = dot(normalize(T - NORMAL * (0.10 + 0.25 * shift)), H);
	float b = dot(normalize(T + NORMAL * (0.14 - 0.35 * shift)), H);
	float pale = pow(max(1.0 - a * a, 0.0), 70.0) * 0.028;
	float own = pow(max(1.0 - b * b, 0.0), 11.0) * 0.22;
	SPECULAR_LIGHT += (mix(vec3(pale), sqrt(tint) * pale, 0.5) + own * sqrt(tint) * 0.35) * strand * shine * facing * ATTENUATION * LIGHT_COLOR;
}
