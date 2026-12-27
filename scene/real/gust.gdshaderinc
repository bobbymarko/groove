// One travelling gust field for crowns, small plants, blades and the
// meadow beyond them. Two oblique ripples break up the broad front.
// World metres and seconds. Match the cloud drift direction in RealLook.
const vec2 WIND_DIR = vec2(0.94386, 0.33035);

float wind_gust(vec2 p, float t) {
	vec2 q = p - t * WIND_DIR * 3.4;
	float wave = sin(dot(q, vec2(0.29, 0.11)) + 0.75 * sin(dot(q, vec2(0.08, -0.23))));
	float ripple = sin(dot(q, vec2(0.52, 0.37)));
	return smoothstep(-0.76, 1.06, 0.69 * wave + 0.31 * ripple);
}
