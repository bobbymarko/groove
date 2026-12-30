shader_type spatial;
render_mode cull_disabled;
// Rooted in the same batches as the undergrowth. The instance origin is
// the ground below a flower group or a broadleaf tree.
#include "res://scene/real/wind.gdshaderinc"

uniform bool butterfly = false;
global uniform vec3 sun_dir;
global uniform vec3 water_sky; // daylight tint, also distinguishes the moon from the sun

void vertex() {
	vec3 root = MODEL_MATRIX[3].xyz;
	float seed = fract(dot(root.xz, vec2(0.157, 0.371)) + UV2.x);
	float phase = TAU * seed;
	float t = TIME * (0.83 + 0.32 * seed) + phase;
	vec3 centre;
	float yaw;
	float fold;
	float show = 1.0 - smoothstep(14.0, 22.0, distance(root, eye_pos));
	if (butterfly) {
		show *= (1.0 - smoothstep(0.02, 0.32, rain_wet)) * smoothstep(0.14, 0.38, sun_dir.y) * smoothstep(0.08, 0.3, water_sky.g);
	}
	if (show <= 0.0) {
		// Not shown (past 22 m; a butterfly in rain or at night): folded to a point
		// at its root, and none of its flight worked out.
		VERTEX = vec3(0.0);
	} else {
		if (butterfly) {
			// Head along the tangent of a small looping flight around the flowers.
			centre = vec3(0.88 * sin(t), 1.05 + 0.27 * sin(2.6 * t), 0.65 * sin(2.0 * t + phase));
			yaw = atan(0.88 * cos(t), 1.3 * cos(2.0 * t + phase));
			fold = 0.39 + 0.92 * sin(49.0 * t);
		} else {
			float age = fract(TIME * (0.098 + 0.046 * seed) + seed);
			float gust = wind_gust(root.xz, TIME);
			centre = vec3(1.2 * cos(phase) + 0.48 * sin(2.1 * t),
					5.1 - 4.96 * age + 0.12 * sin(3.6 * t), 1.35 * sin(phase) + 0.36 * cos(t));
			centre.xz += WIND_DIR * (1.45 * age + 0.25 * gust);
			yaw = t + 0.74 * sin(3.0 * t);
			fold = 0.28 + UV2.y * (1.75 * sin(2.3 * t));
			show *= smoothstep(0.0, 0.09, age) * (1.0 - smoothstep(0.84, 1.0, age));
		}
		show *= smoothstep(1.05, 2.25, distance(root + centre, eye_pos));
		float roll = fold * UV2.y;
		vec3 along = vec3(sin(yaw), 0.0, cos(yaw));
		vec3 across = vec3(along.z * cos(roll), sin(roll), -along.x * cos(roll));
		NORMAL = cross(along, across);
		VERTEX = centre + (VERTEX.x * across + VERTEX.z * along) * show;
	}
}

void fragment() {
	NORMAL = normalize(NORMAL) * (FRONT_FACING ? 1.0 : -1.0);
	ALBEDO = COLOR.rgb;
	BACKLIGHT = COLOR.rgb * 0.42;
	ROUGHNESS = 0.84;
}
