shader_type spatial;
// Wheel dust in the realistic look (WheelDust): thin, uneven puffs that face the
// camera. Each is torn open by noise as it ages, melts into the ground instead of
// cutting it in a line, thins out before the lens, and is lit through as much as
// on: it hangs grey with the sun behind you and glows with the sun ahead.
render_mode blend_mix, depth_draw_never, cull_disabled, shadows_disabled, specular_disabled;

uniform sampler2D puff : filter_linear, repeat_enable;       // soft noise
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;

varying float age;       // 0 new .. 1 gone
varying float seed;      // each puff's own

void vertex() {
	age = INSTANCE_CUSTOM.y;
	seed = INSTANCE_CUSTOM.z;
	float size = length(MODEL_MATRIX[0].xyz);
	// Right at the lens, or as good as gone: no pixels at all (these are the ones that fill the screen).
	if (-(VIEW_MATRIX * MODEL_MATRIX[3]).z < 0.8 || COLOR.a < 0.004) {
		size = 0.0;
	}
	float a = seed * 6.2831 + (seed - 0.5) * age * 1.6;      // turned its own way, turning slowly
	VERTEX.xy = mat2(vec2(cos(a), sin(a)), vec2(-sin(a), cos(a))) * VERTEX.xy * size;
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
}

void fragment() {
	vec2 q = UV * 2.0 - 1.0;
	vec2 at = vec2(seed * 7.3, seed * 3.1);
	float n = texture(puff, UV * 0.42 + at).r * 0.62 + texture(puff, UV * 1.15 - at).r * 0.38;
	float body = 1.0 - smoothstep(0.1, 0.95, length(q) + (n - 0.5) * 0.8);
	float torn = smoothstep(0.2 + 0.28 * age, 0.78 + 0.1 * age, n + 0.14);
	vec4 g = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, textureLod(depth_tex, SCREEN_UV, 0.0).r, 1.0);
	float behind = VERTEX.z - g.z / g.w;                     // metres of air to what is behind it
	float soft = smoothstep(0.0, 0.3, behind);
	float lens = smoothstep(0.7, 2.6, -VERTEX.z);
	ALBEDO = COLOR.rgb;
	// (some puffs are hardly there: a wheel throws dust in fits)
	ALPHA = clamp(COLOR.a * body * torn * soft * lens * (0.25 + 1.2 * fract(seed * 13.7)), 0.0, 1.0);
	NORMAL = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
	ROUGHNESS = 1.0;
}

void light() {
	float round_it = clamp((dot(NORMAL, LIGHT) + 0.7) / 1.7, 0.0, 1.0);
	float through = pow(max(dot(-VIEW, LIGHT), 0.0), 5.0) * 1.1;
	DIFFUSE_LIGHT += (round_it + through) * ATTENUATION * LIGHT_COLOR / PI;
}
