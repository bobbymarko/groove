shader_type spatial;
// A tyre's print in the realistic look (TreadMarks). It only darkens and lightens
// what is already drawn (multiplied over it), so the gravel, dirt or snow keeps
// its own grain: pressed under the tread, a low crumb of a lip either side, the
// walls catching the sun or falling in shade. It is patchy, as soft ground is.
// UV.x: across, -1..1 over `reach` metres; UV.y: metres along. COLOR.r: how
// snowy it is there, COLOR.a: how fresh. NORMAL carries the way across.
render_mode blend_mul, unshaded, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

global uniform vec3 sun_dir;
uniform sampler2D puff : filter_linear_mipmap, repeat_enable;
uniform float reach = 0.12;
uniform float tyre = 0.024;      // half the tread's width

varying vec3 across;
varying vec3 at;

void vertex() {
	across = NORMAL;
	at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float snow = COLOR.r;
	float px = max(fwidth(UV.x) * reach, 1e-4);
	float rough = texture(puff, vec2(UV.x * 0.09, UV.y * 0.9)).r - 0.5;
	float x = abs(UV.x * reach + rough * 0.022);
	float t = tyre;
	float tread = 1.0 - smoothstep(t - 0.004 - px, t + 0.004 + px, x);
	float lip = smoothstep(t, t + 0.008 + px, x) * (1.0 - smoothstep(t + 0.012, t + 0.034 + px, x));
	float wall = smoothstep(t - 0.018 - px, t, x) * (1.0 - smoothstep(t, t + 0.012 + px, x));
	// Soft ground takes a print, stones hardly do; snow takes it everywhere.
	float soft = texture(puff, at.xz * 0.23).r * 0.6 + texture(puff, at.xz * 0.9 + 0.4).r * 0.4;
	float take = mix(0.26 + 0.74 * smoothstep(0.35, 0.65, soft), 0.72 + 0.28 * smoothstep(0.35, 0.6, soft), snow);
	// Knobs, slanting back either side of the middle; gone where they are finer than a pixel.
	float run = (UV.y + x * 0.7) * 38.0;
	float knob = smoothstep(-0.2, 0.5, sin(run * 6.2831)) * (1.0 - smoothstep(0.18, 0.45, fwidth(run)));
	float side = -sign(UV.x) * dot(normalize(sun_dir.xz + vec2(1e-4)), across.xz) * clamp(sun_dir.y * 5.0, 0.0, 1.0)
			* clamp(1.35 - sun_dir.y, 0.2, 1.0);
	vec3 press = mix(vec3(0.79, 0.77, 0.75), vec3(0.8, 0.86, 0.95), snow);
	vec3 k = mix(vec3(1.0), press * (1.0 - 0.13 * knob), tread);
	k *= 1.0 + lip * mix(0.12, 0.05, snow);
	k *= 1.0 + wall * side * mix(0.2, 0.26, snow);
	ALBEDO = mix(vec3(1.0), k, take * COLOR.a);
}
