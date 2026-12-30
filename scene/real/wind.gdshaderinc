// Shared by the realistic look's plants. Whole-plant sway grows with height
// (UV2.x, metres above the root); leaves flutter on top (UV2.y, 0 wood .. 1 leaf).
// The phase comes from where the plant stands, so neighbours move out of step.
// After Abyssal Garden (MIT, Noniv/abyssal-garden).
uniform float wind_strength = 1.0;
global uniform float rain_wet;   // 0 dry .. 1 soaked, eased by RealRain
global uniform vec3 eye_pos;     // the rider's eye, for per-plant level of detail (same in shadow passes)

// Level of detail, per plant: each version of a plant (close-up, middle,
// flat picture) is drawn between lod_in and lod_out metres from the eye, and
// neighbours crossfade by dithering (each keeps the pixels the other drops, so
// nothing doubles or gaps); everything dithers away toward far_end instead of
// popping (lod_drop's h is dither_moving at the pixel). far_z (strip rides) also fades by distance along the trail, where
// the ground itself ends.
uniform float lod_in = 0.0;        // this version fades in around here (0: from the eye)
uniform float lod_in_fade = 8.0;   // metres that handover takes
uniform float lod_out = 100000.0;  // and hands over to the next around here
uniform float lod_out_fade = 20.0;
uniform float far_end = 300.0;     // beyond this the plant is gone
uniform float far_fade = 60.0;
uniform float far_z = 100000.0;    // gone this far ahead along +z as well (fades over far_fade)
uniform float sway_end = 100000.0; // wind sway dies away over the 20 m before this

float plant_distance(mat4 model) {
	return distance(model[3].xyz, eye_pos);
}

// How far past its end a plant is, 0..1 (far_end by distance, far_z along the trail).
float far_gone(vec3 origin, float d) {
	float k = (d - (far_end - far_fade)) / far_fade;
	k = max(k, (abs(origin.z - eye_pos.z) - (far_z - far_fade)) / far_fade);
	return clamp(k, 0.0, 1.0);
}

// Wholly out of its range: the vertex shader folds the plant away to nothing.
bool lod_gone(float d, float gone) {
	return d < lod_in - lod_in_fade * 0.5 || d > lod_out + lod_out_fade * 0.5 || gone >= 1.0;
}

#include "res://scene/real/dither.gdshaderinc"

bool lod_drop(float d, float gone, float h) {
	if (h < clamp((d - (lod_out - lod_out_fade * 0.5)) / lod_out_fade, 0.0, 1.0)) {
		return true;
	}
	if (lod_in > 0.0 && h >= clamp((d - (lod_in - lod_in_fade * 0.5)) / lod_in_fade, 0.0, 1.0)) {
		return true;
	}
	return h < gone;
}

// Seen from outside (the drone above all), what grows between the camera and the
// rider dissolves: see_rider is the rider and how wide the opening is at the
// camera, 0 in first person. Not in the sun's shadow maps (`still`).
global uniform vec4 see_rider;
bool in_the_way(vec3 p, float h, bool still) {
	if (see_rider.w <= 0.0 || still) {
		return false;
	}
	vec3 to = see_rider.xyz - eye_pos;
	float t = dot(p - eye_pos, to) / dot(to, to);
	if (t > 0.97) {
		return false;
	}
	float r = mix(see_rider.w, 1.6, clamp(t, 0.0, 1.0));
	float off = length(p - eye_pos - to * max(t, 0.0));
	return h < 1.0 - smoothstep(r * 0.6, r, off);
}

float sway_at(float d) {
	return 1.0 - smoothstep(sway_end - 20.0, sway_end, d);
}

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

// A hash for whole-number cells, in integers. hash21's fract(p * 456.21) has no
// fraction left once a cell number passes about 18,000, and noise in world
// space counts its cells from the start of the ride: a few hundred metres on,
// fur, snow, moss and foam drew out into stripes along the trail.
float hash_cell(vec2 i) {
	uvec2 q = uvec2(ivec2(i)) * uvec2(1597334677u, 3812015801u);
	uint n = (q.x ^ q.y) * 1597334677u;
	n ^= n >> 16u;
	n *= 2246822519u;
	n ^= n >> 13u;
	return float(n & 0xffffffu) / 16777216.0;
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash_cell(i), hash_cell(i + vec2(1.0, 0.0)), u.x), mix(hash_cell(i + vec2(0.0, 1.0)), hash_cell(i + vec2(1.0, 1.0)), u.x), u.y);
}

// Wind on a plant, as an offset for a vertex h metres above the root.
// Gusts cross the land with the wind (as over the grass, real_grass): a plant
// leans downwind as one arrives and comes back as it passes, and rocks a
// little at its own pace on top, all of it in step up the stem (a stem bends,
// it does not snake). `flutter` (0 wood .. 1 the tip of a spray): boughs bob
// and leaves shiver, small and quick. Nothing drifts in slow circles: that
// reads as weed under water.
#include "res://scene/real/gust.gdshaderinc"

// Plant instances have individual yaw and scale. Convert the world
// displacement to model space so rotated neighbours lean together.
vec3 wind_offset(mat3 world_to_local, vec3 origin, float h, float flutter, float t) {
	float ph = dot(origin.xz, vec2(0.31, 0.17));
	float gust = wind_gust(origin.xz, t);
	float a = 0.0035 * pow(max(h, 0.0), 1.25) * wind_strength;
	float rock = 0.6 * sin(t * 1.7 + ph) + 0.4 * sin(t * 2.9 + ph * 1.7);
	vec2 lean = WIND_DIR * a * (1.2 * gust + 0.35 * rock * (0.3 + gust))
			+ vec2(-WIND_DIR.y, WIND_DIR.x) * a * 0.25 * sin(t * 1.3 + ph * 2.3) * (0.3 + gust);
	vec3 off = vec3(lean.x, 0.0, lean.y);
	float live = flutter * wind_strength * (0.3 + gust);
	float bob = sin(t * 2.6 + h * 1.9 + ph * 5.0);
	off += live * 0.016 * vec3(WIND_DIR.x * bob, 0.7 * sin(t * 3.3 + h * 2.3 + ph * 3.0), WIND_DIR.y * bob);
	off += live * 0.005 * vec3(sin(t * 9.0 + h * 7.0 + ph * 11.0), sin(t * 11.0 + h * 5.0 + ph * 7.0), cos(t * 8.0 + h * 6.0 + ph * 9.0));
	return world_to_local * off;
}

// What wind_offset's push is multiplied by for a plant drawn at some size.
// transpose(MODEL_NORMAL_MATRIX) carries the plant's size once where turning the
// push into its own space wants it taken out: a plant half as big again swayed
// 2.25 times as far. A taller plant does sway further, as its height to the
// 1.25 (wind_offset's own rule), and this leaves just that. One rule for
// leaves, bark and the old foliage, or leaves part from their branches.
float sway_size(mat4 model) {
	return pow(dot(model[0].xyz, model[0].xyz), -0.375);
}

