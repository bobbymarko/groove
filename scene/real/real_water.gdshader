shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_always, cull_disabled;
// River and lake water for the realistic look. Drawn whole by this shader:
// the bed seen through the water (bent by the ripples, sinking into the deep
// colour with depth), reflections traced across the screen (trees, hills,
// clouds; the sky colour where the ray finds nothing), Fresnel between the
// two, a sun glint, ripples drifting with the current, foam where it is shallow.
#include "res://scene/real/wind.gdshaderinc"

uniform sampler2D screen_tex : hint_screen_texture, filter_linear, repeat_disable;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform sampler2D ripples : hint_normal, filter_linear_mipmap, repeat_enable;
uniform vec3 deep = vec3(0.012, 0.045, 0.05);
uniform vec3 shallow = vec3(0.62, 0.78, 0.72);   // what the water does to the bed's colour
uniform float flow = 0.35;
uniform vec2 flow_dir = vec2(0.0, 1.0);   // which way the ripples run (side streams cross the trail)
uniform bool rapids_on = false;            // side streams: COLOR.r is whitewater where they run steep
global uniform vec3 water_sky;   // sky colour for reflections that leave the screen (RealLook, by time of day)
#define SHADE_NO_LIGHT
#include "res://scene/real/shade.gdshaderinc"

varying vec3 wp;
varying float rap;
varying vec3 flow_field; // wake, lateral deflection, cascade
varying vec3 surface;
varying float sky_access;

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	rap = rapids_on ? COLOR.r : 0.0;
	flow_field = vec3(0.0);
	surface = vec3(0.0, 1.0, 0.0);
	sky_access = 1.0;
	if (rapids_on) {
		flow_field = vec3(COLOR.g, COLOR.b * 2.0 - 1.0, COLOR.a);
		surface = NORMAL;
		// Static compression at a rock, broken into short standing waves.
		float heave = (vnoise(wp.xz * 1.65) - 0.5) * 0.19 * rap + COLOR.g * 0.086;
		VERTEX.y += heave;
		wp.y += heave;
		sky_access = 0.44 + 0.56 * exp(-shade_cover(wp.xz).x);
	}
}

float scene_dist(vec2 uv, mat4 inv_proj) {
	float d = textureLod(depth_tex, uv, 0.0).r;     // (called in a loop that breaks: no screen derivatives there)
	vec4 v = inv_proj * vec4(uv * 2.0 - 1.0, d, 1.0);
	return -v.z / v.w;
}

void fragment() {
	vec2 p = wp.xz;
	// UV.y is the integrated travel coordinate. Translate it uniformly
	// so a speed change cannot stretch the ripples as TIME increases.
	float wake = flow_field.x;
	float turn = flow_field.y;
	float plunge = flow_field.z;
	vec2 current = rapids_on ? UV.yx - vec2(0.24 * wake, 0.48 * turn) : p;
	vec2 moving = current - flow_dir * TIME * flow;
	vec3 n1 = texture(ripples, moving * 0.07).xyz * 2.0 - 1.0;
	vec3 n2 = texture(ripples, moving * 0.19 + flow_dir.yx * TIME * 0.012).xyz * 2.0 - 1.0;
	vec2 chop = n1.xy + n2.xy;
	vec3 nw = normalize(surface + vec3(chop.x, 0.0, chop.y) * (0.16 + 0.31 * rap + 0.16 * wake)
			+ vec3(0.0, 0.0, turn * 0.32));
	vec3 nv = normalize((VIEW_MATRIX * vec4(nw, 0.0)).xyz);
	vec3 vdir = normalize(VERTEX);
	float water_d = -VERTEX.z;
	float thick = max(scene_dist(SCREEN_UV, INV_PROJECTION_MATRIX) - water_d, 0.0);

	// The bed, bent by the surface (never pulling in what stands in front of the water).
	vec2 ruv = SCREEN_UV + nv.xy * 0.025 * clamp(thick, 0.0, 1.0);
	// At the screen boundary there is no refracted image beyond the
	// frame. Fade the offset before it can pull in the opposite edge.
	vec2 rim = min(SCREEN_UV, 1.0 - SCREEN_UV);
	ruv = mix(SCREEN_UV, ruv, smoothstep(0.0, 0.055, min(rim.x, rim.y)));
	if (scene_dist(ruv, INV_PROJECTION_MATRIX) < water_d) {
		ruv = SCREEN_UV;
	}
	vec3 below = textureLod(screen_tex, ruv, 0.0).rgb;
	// Crossed ripple fronts focus light on the stream bed. Fade at the
	// waterline and under foam, cloud or deep water.
	float clear = 0.0;
	if (rapids_on) {
		clear = (1.0 - rap) * (1.0 - smoothstep(12.0, 35.0, water_d));
		float light = smoothstep(0.12, 0.68, sun_dir.y) * smoothstep(0.08, 0.3, water_sky.g) * (1.0 - rain_wet);
		float focus = 1.0 - smoothstep(0.015, 0.14, abs(n1.x + n2.y));
		below *= 1.0 + 0.36 * focus * light * clear * smoothstep(0.02, 0.24, thick);
	}
	vec3 pool = deep * mix(vec3(1.0), vec3(0.57, 1.35, 1.41), clear) * sky_access;
	vec3 body = mix(below * shallow, pool, 1.0 - exp(-thick * (0.6 - 0.12 * clear)));

	// Reflection: march the mirrored ray across the screen.
	vec3 r = reflect(vdir, nv);
	vec3 rw = (INV_VIEW_MATRIX * vec4(r, 0.0)).xyz;
	vec3 refl = water_sky * mix(0.75, 1.15, clamp(rw.y, 0.0, 1.0));
	// Whitewater hides long reflections. Trace nearby rocks, then fade
	// to the sky instead of paying for rays across the entire valley.
	float broken = max(rap, wake);
	float fres = 0.02 + 0.98 * pow(1.0 - clamp(dot(-vdir, nv), 0.0, 1.0), 5.0);
	int steps = rapids_on ? int(mix(22.0, 7.0, broken)) : 30;
	// Looking steeply down into the water the mirror's share is 2 or 3 parts in
	// a hundred: the march (up to 30 looks at the depth) is not made for that.
	// Eased in just above, so no line shows where it starts.
	float mirror = smoothstep(0.03, 0.05, fres);
	if (mirror <= 0.0) {
		steps = 0;
	}
	vec3 pos = VERTEX;
	float stepl = 0.35;
	for (int i = 0; i < steps; i++) {
		pos += r * stepl;
		stepl *= 1.22;
		vec4 c = PROJECTION_MATRIX * vec4(pos, 1.0);
		if (c.w <= 0.0) {
			break;
		}
		vec2 uv = c.xy / c.w * 0.5 + 0.5;
		if (uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0) {
			break;
		}
		float sd = scene_dist(uv, INV_PROJECTION_MATRIX);
		if (-pos.z > sd && -pos.z - sd < stepl * 1.5 + 0.4) {
			float edge = smoothstep(0.0, 0.08, min(min(uv.x, 1.0 - uv.x), min(uv.y, 1.0 - uv.y)));
			refl = mix(refl, textureLod(screen_tex, uv, 0.0).rgb, edge * mirror);
			break;
		}
	}
	vec3 col = mix(body, refl * sky_access, fres * (1.0 - 0.43 * broken));
	vec3 lv = normalize((VIEW_MATRIX * vec4(sun_dir, 0.0)).xyz);
	col += vec3(1.0, 0.95, 0.85) * pow(max(dot(r, lv), 0.0), 700.0) * 5.0 * sky_access * smoothstep(-0.05, 0.1, sun_dir.y);
	// Long ribbons accelerate down the lips. The wake is anchored in
	// the bed, while the broken edges and bubbles move through it.
	vec2 fa = rapids_on ? vec2(moving.x, current.y) : vec2(dot(moving, flow_dir), dot(p, vec2(-flow_dir.y, flow_dir.x)));
	float shore = 1.0 - smoothstep(0.04, 0.32 + 0.42 * rap, thick);
	float foam = 0.0;
	if (broken > 0.01 || shore > 0.01) {
		float eddy = vnoise(fa * vec2(2.1, 5.5) + chop * 0.46);
		float flecks = vnoise(fa * vec2(11.3 + 27.0 * broken, 17.0) + chop * 0.92);
		foam = shore * smoothstep(0.44, 0.76, eddy * 0.6 + flecks * 0.4) * (0.40 + 0.53 * rap);
		if (broken > 0.01) {
			float streak = vnoise(fa * vec2(6.5, 8.5) + chop * 0.41);
			float bubbles = streak * 0.44 + eddy * 0.18 + flecks * 0.38;
			float froth = smoothstep(0.47 - 0.16 * wake - 0.10 * plunge, 0.77, bubbles);
			float white = max(rap * (0.015 + 0.73 * froth), wake * (0.27 + 0.73 * froth));
			foam = max(foam, min(1.0, white + plunge * (0.035 + 0.34 * flecks)));
			col = mix(col, vec3(0.023, 0.113, 0.135) * length(water_sky) * sky_access, broken * 0.54);
		}
	}
	col = mix(col, vec3(0.77, 0.88, 0.94) * length(water_sky) * sky_access, foam * 0.94);
	ALBEDO = col;
	ALPHA = 1.0;
}
