shader_type sky;
// Evening over the campsite: the last warm light low down, clear blue above, thin cloud catching it.
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;

void sky() {
	float h = max(EYEDIR.y, 0.0);
	vec3 c = mix(vec3(1.0, 0.55, 0.28) * 0.95, vec3(0.62, 0.5, 0.52) * 0.72, smoothstep(0.0, 0.16, h));
	c = mix(c, vec3(0.16, 0.26, 0.45) * 0.75, smoothstep(0.1, 0.5, h));
	c = mix(c, vec3(0.05, 0.1, 0.22) * 0.75, smoothstep(0.45, 1.0, h));
	vec2 uv = EYEDIR.xz / (h + 0.18);
	float n = texture(noise_tex, uv * vec2(0.09, 0.2)).r * 0.65 + texture(noise_tex, uv * vec2(0.24, 0.55)).r * 0.35;
	c += vec3(0.75, 0.36, 0.26) * smoothstep(0.52, 0.78, n) * smoothstep(0.03, 0.2, h) * (1.0 - smoothstep(0.35, 0.9, h)) * 0.7;
	COLOR = c * mix(1.0, 0.25, step(EYEDIR.y, -0.02));
}
