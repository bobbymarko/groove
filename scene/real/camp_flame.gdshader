shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, shadows_disabled, depth_draw_never;
// One sheet of a campfire, turned to the eye about its upright: tongues of
// noise rising, broad and white-hot low down, thin and red at the tips.
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform float seed = 0.0;
uniform float strength = 1.0;

void vertex() {
	vec3 at = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	vec3 to = normalize(vec3(CAMERA_POSITION_WORLD.x - at.x, 0.0, CAMERA_POSITION_WORLD.z - at.z));
	vec3 right = cross(vec3(0.0, 1.0, 0.0), to);
	vec3 s = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), 1.0);
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(at + right * VERTEX.x * s.x + vec3(0.0, VERTEX.y * s.y, 0.0), 1.0);
}

void fragment() {
	vec2 p = vec2(UV.x * 2.0 - 1.0, 1.0 - UV.y);          // x -1..1, y 0 at the logs
	float t = TIME + seed * 7.0;
	float bend = texture(noise_tex, vec2(seed, p.y * 0.35 - t * 0.35)).r - 0.5;
	p.x += bend * 0.9 * p.y;
	float n = texture(noise_tex, vec2(p.x * 0.32 + seed, p.y * 0.3 - t * 0.62)).r * 0.65
			+ texture(noise_tex, vec2(p.x * 0.75 - seed, p.y * 0.62 - t * 1.1)).r * 0.35;
	float wide = 0.78 * pow(max(1.0 - p.y, 0.0), 0.75) * smoothstep(-0.12, 0.16, p.y);
	float body = 1.0 - abs(p.x) / max(wide, 0.001);
	float f = body * 0.9 + (n - 0.5) * 2.3 - p.y * 0.72 + 0.16;
	float a = smoothstep(0.0, 0.34, f) * smoothstep(0.0, 0.12, p.y) * step(0.001, wide);
	float heat = clamp(f * 1.05 - p.y * 0.3, 0.0, 1.0);
	vec3 c = mix(vec3(1.0, 0.13, 0.015), vec3(1.0, 0.42, 0.07), smoothstep(0.08, 0.4, heat));
	c = mix(c, vec3(1.0, 0.8, 0.38), smoothstep(0.42, 0.95, heat));
	ALBEDO = c * a * mix(0.7, 2.4, heat) * strength;
}
