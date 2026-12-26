shader_type spatial;
// The campsite's floor: needles and leaves under the trees, trodden bare earth
// and gravel in the clearing, darker under the van and round the fire.
uniform sampler2D floor_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D floor_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D dirt_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D dirt_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform bool scanned = false;
uniform vec4 fire = vec4(0.0, 0.0, 1.0, 0.0);     // x, z, radius
uniform vec4 rider = vec4(0.0, 1.0, 0.0, 0.3);       // which way they face (x, z), half their length on the ground, half their width
uniform mat4 van_inv;                              // into the van's own frame

varying vec3 wp;

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = wp.xz;
	float n = texture(noise_tex, p * 0.09).r;
	float n2 = texture(noise_tex, p * 0.41 + 0.3).r;
	float open = 1.0 - smoothstep(0.7, 1.25, length((p - vec2(0.2, -1.4)) / vec2(4.6, 3.8)) + (n - 0.5) * 0.9 + (n2 - 0.5) * 0.35);
	vec3 fl = vec3(0.09, 0.065, 0.04) * (0.7 + 0.6 * n2);
	vec3 di = vec3(0.17, 0.13, 0.09) * (0.8 + 0.4 * n2);
	vec3 nm = vec3(0.5, 0.5, 1.0);
	if (scanned) {
		vec2 q = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)) * p;
		vec2 f1 = p / 1.5;
		vec2 f2 = q / 2.3 + 0.37;
		float mixer = smoothstep(0.35, 0.65, texture(noise_tex, p * 0.23).r);
		fl = mix(texture(floor_albedo, f1).rgb, texture(floor_albedo, f2).rgb, mixer) * 1.1;
		di = texture(dirt_albedo, q / 1.6).rgb * vec3(0.82, 0.76, 0.68);
		nm = mix(mix(texture(floor_normal, f1).rgb, texture(floor_normal, f2).rgb, mixer), texture(dirt_normal, q / 1.6).rgb, open);
	}
	vec3 col = mix(fl, di, open) * (0.75 + 0.5 * n);
	// Ash and char round the fire.
	float r = length(p - fire.xy) / fire.z;
	col = mix(vec3(0.03, 0.028, 0.026) + 0.05 * n2, col, smoothstep(0.55, 1.25, r + (n2 - 0.5) * 0.4));
	// Little sky reaches under the van.
	vec3 v = (van_inv * vec4(wp, 1.0)).xyz;
	vec2 d = max(abs(v.xz) - vec2(2.6, 0.7), 0.0);
	float under = 1.0 - smoothstep(0.0, 0.75, length(d));
	// Nor under the rider's feet, or their wheels.
	vec2 c = p - rider.xy * clamp(dot(p, rider.xy), -rider.z, rider.z);
	float foot = exp(-dot(c, c) / (rider.w * rider.w)) * 0.62;
	ALBEDO = col * (1.0 - 0.88 * under) * (1.0 - foot);
	AO = 1.0 - 0.8 * under;
	NORMAL_MAP = nm;
	NORMAL_MAP_DEPTH = 1.1;
	ROUGHNESS = 0.92;
	SPECULAR = 0.25;
}
