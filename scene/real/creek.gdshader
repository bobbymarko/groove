shader_type spatial;
render_mode cull_disabled;
// A mountain creek (Creeks): clear shallow water over its stones, breaking white
// where it runs steep, and over a fall in thin strands down wet black rock.

#include "res://scene/real/wind.gdshaderinc"
#include "res://scene/real/shade.gdshaderinc"

varying vec3 wpos;
varying float steep;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	steep = COLOR.r;
	vec4 v = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	POSITION = PROJECTION_MATRIX * v;
	// Far off the ground is drawn too coarsely to hold a creek's bed: there the water
	// is tested a little nearer to the eye than it is.
	float nearer = 0.022 * smoothstep(40.0, 220.0, length(v.xyz));
	vec4 q = PROJECTION_MATRIX * vec4(v.xyz * (1.0 - nearer), 1.0);
	POSITION.z = q.z / q.w * POSITION.w;
}

// Threads of falling water, each wandering down its own course: x the brightest at
// this spot, y that thread's number.
vec2 threads(vec2 q, float gap, float wander, float thick) {
	float c = floor(q.x / gap);
	vec2 best = vec2(0.0);
	for (int i = -1; i <= 1; i++) {
		float k = c + float(i);
		float x = (k + 0.5 + (vnoise(vec2(k * 7.3, q.y * wander)) - 0.5) * 1.5 + (vnoise(vec2(k * 3.1 + 40.0, q.y * wander * 4.0)) - 0.5) * 0.4) * gap;
		float w = thick * (0.4 + 1.2 * vnoise(vec2(k * 5.7 + 11.0, q.y * wander * 2.0)));
		float t = (1.0 - smoothstep(w * 0.35, w, abs(q.x - x))) * (0.55 + 0.45 * hash21(vec2(k, 2.0)));
		if (t > best.x) {
			best = vec2(t, k);
		}
	}
	return best;
}

float waves(vec2 q, float t) {
	return vnoise(vec2(q.x * 2.6, q.y * 1.1 - t * 1.6)) * 0.6 + vnoise(vec2(q.x * 6.5 + 3.0, q.y * 2.8 - t * 3.1)) * 0.4;
}

void fragment() {
	float dist = length(VERTEX);
	float px = fwidth(UV.x) + fwidth(UV.y) * 0.3;
	float half_w = COLOR.b * 8.0;
	// Its edge wanders round the stones.
	float edge = (1.0 - COLOR.g) * half_w;
	float ragged = vnoise(vec2(UV.x * 1.5 + 9.0, UV.y * 1.3)) * 0.5 + vnoise(UV * 4.1) * 0.2;
	if (edge < ragged * smoothstep(0.5, 0.05, px) * min(half_w * 0.6, 1.0)) {
		discard;
	}
	float falls = smoothstep(0.3, 0.62, steep);
	float quick = smoothstep(0.03, 0.3, steep);
	float seen = smoothstep(0.45, 0.06, px);
	// The bed through the water.
	float st = vnoise(UV * vec2(5.5, 4.3)) * 0.55 + vnoise(UV * vec2(13.0, 11.0) + 3.0) * 0.45;
	st = mix(0.5, smoothstep(0.28, 0.72, st), seen);
	vec3 bed = mix(vec3(0.05, 0.045, 0.036), vec3(0.2, 0.18, 0.15), st) * mix(0.75, 1.2, vnoise(UV * 0.6));
	vec3 col = bed * mix(vec3(0.62, 0.72, 0.62), vec3(0.28, 0.38, 0.33), smoothstep(0.2, 1.1, edge));
	// White water: flecks in the riffles, sheets where it quickens.
	float speed = 1.0 + 2.0 * quick;
	float w = waves(UV, TIME * speed);
	float foam = smoothstep(mix(0.86, 0.5, quick), mix(1.0, 0.78, quick), w);
	foam = mix(quick * 0.3 + 0.03, foam, seen);
	// Falls: strands that part and join on their way down.
	float white = 0.0;
	vec3 black = vec3(0.0);
	if (falls > 0.0) {      // (two thirds of this shader's noise, and none of it shows on a level creek)
		vec2 big = threads(UV, 1.5, 0.11, 0.42);
		vec2 fine = threads(UV + vec2(3.7, 0.0), 0.55, 0.23, 0.11);
		white = max(white, big.x * (0.5 + 0.7 * vnoise(vec2(UV.x * 11.0, UV.y * 1.1 - TIME * 5.0 + big.y * 9.0))));
		white = max(white, fine.x * 0.75 * (0.35 + 0.9 * vnoise(vec2(UV.x * 23.0, UV.y * 1.9 - TIME * 6.0 + fine.y * 5.0))));
		white *= mix(1.0, 0.5 + 0.9 * vnoise(vec2(UV.x * 30.0, UV.y * 0.5 - TIME * 3.0)), seen);
		white = clamp(white, 0.0, 1.0);
		white = mix(0.32, white, smoothstep(0.7, 0.15, px));
		float rock = vnoise(vec2(UV.x * 0.9, UV.y * 0.7)) * 0.6 + vnoise(UV * 3.3) * 0.4;
		black = mix(vec3(0.018, 0.018, 0.02), vec3(0.06, 0.056, 0.052), rock);
	}
	col = mix(mix(col, vec3(0.74, 0.8, 0.82), foam * 0.8), mix(black, vec3(0.8, 0.85, 0.88), white), falls);
	// Ripples.
	vec3 nw = normalize((INV_VIEW_MATRIX * vec4(FRONT_FACING ? NORMAL : -NORMAL, 0.0)).xyz);
	vec3 bump = vec3(0.0);
	if (seen > 0.0) {       // (a creek far off shows no ripples: their two extra readings of the waves are left out)
		float e = 0.05;
		vec2 slope = vec2(waves(UV + vec2(e, 0.0), TIME * speed) - w, waves(UV + vec2(0.0, e), TIME * speed) - w) / e;
		bump = vec3(slope.x, 0.0, slope.y) * mix(0.07, 0.2, quick) * seen;
	}
	NORMAL = normalize((VIEW_MATRIX * vec4(normalize(nw - bump), 0.0)).xyz);
	ALBEDO = col;
	ROUGHNESS = mix(mix(0.07, 0.6, foam), mix(0.3, 0.7, white), falls);
	SPECULAR = 0.5;
	Shade sh = shade_ground(wpos, dist);
	SHADE_APPLY(sh)
}
