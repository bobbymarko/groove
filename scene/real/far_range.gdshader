shader_type spatial;
render_mode unshaded, fog_disabled, cull_disabled;
// Distant mountains: lit by the sun (global sun_dir) and the sky, coloured by
// height and slope (rock, scrub, snow above the snow line), then hazed toward
// the sky's colour with distance the way far ranges turn blue-violet.
#include "res://scene/real/wind.gdshaderinc"
#define SHADE_NO_LIGHT
#include "res://scene/real/shade.gdshaderinc"

uniform vec3 rock = vec3(0.36, 0.3, 0.27);
uniform vec3 scrub = vec3(0.22, 0.24, 0.14);
uniform float snow_line = 9999.0;
uniform float haze = 0.5;
uniform float murk = 0.0;             // rain's fog density (RealLook.RAIN_FOG x rain)
uniform vec3 sun_light = vec3(3.0);   // sun or moon colour times energy (FarRange.set_light)
uniform vec3 sky_light = vec3(0.3);   // the sky's light in shade
global uniform vec3 water_sky;
// Woods on the lower slopes, up to a tree line (SurfaceTex.far_woods sets these as for the ground).
uniform float woods_amount = 0.0;
uniform float tree_line = 9999.0;
uniform vec3 woods_share = vec3(0.0, 1.0, 0.0);  // needle, broadleaf, bare
uniform vec3 woods_needle = vec3(0.06, 0.15, 0.07);
uniform vec3 woods_leaves[3];
uniform vec3 woods_bare = vec3(0.25, 0.22, 0.2);

varying vec3 wp;
varying vec3 wn;
varying float h;
varying vec2 lp;   // the range's own ground plan: its patterns travel with it, as it travels with the rider

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	h = VERTEX.y;
	lp = VERTEX.xz;
}

float spread(float v) {
	return clamp((v - 0.5) * 2.4 + 0.5, 0.0, 1.0);
}

// Seen from kilometres off a wood is a dark mottle in the colours of its trees:
// stands of one kind, thinning toward the tree line and off the steep rock.
vec4 woods(vec2 p, float steep, float hh, float n) {
	if (woods_amount <= 0.0) {
		return vec4(0.0);
	}
	float st = vnoise(p * 0.0016 + 3.0) * 0.6 + vnoise(p * 0.006 + 7.0) * 0.4;
	float cut = 1.0 - woods_amount;
	float k = smoothstep(cut - 0.06, cut + 0.06, st);
	k *= 1.0 - smoothstep(tree_line - 120.0, tree_line + 60.0, hh + (n - 0.5) * 200.0);
	k *= 1.0 - smoothstep(0.3, 0.55, steep);
	float kind = spread(vnoise(p * 0.0012 + 11.0) * 0.7 + vnoise(p * 0.008 + 5.0) * 0.3);
	float pick = spread(vnoise(p * 0.011 + 2.0) * 0.6 + vnoise(p * 0.05 + 4.0) * 0.4);
	// So far off the crowns' colours run together.
	vec3 leaves = mix(mix(woods_leaves[0], woods_leaves[1], smoothstep(0.25, 0.55, pick)), woods_leaves[2], smoothstep(0.55, 0.85, pick) * 0.6);
	float b1 = woods_share.x, b2 = woods_share.x + woods_share.y;
	vec3 c = mix(woods_needle, mix(leaves, woods_bare, smoothstep(b2 - 0.05, b2 + 0.05, kind)), smoothstep(b1 - 0.05, b1 + 0.05, kind));
	c *= 0.3 + 0.18 * vnoise(p * 0.09 + 9.0);
	return vec4(c, k);
}

void fragment() {
	float n = vnoise(lp * 0.004) * 0.6 + vnoise(lp * 0.02) * 0.4;
	float steep = 1.0 - wn.y;
	vec3 alb = mix(scrub, rock, smoothstep(0.25, 0.55, steep + (n - 0.5) * 0.3));
	alb = mix(alb, vec3(0.9, 0.92, 0.96), smoothstep(snow_line, snow_line + 120.0, h + (n - 0.5) * 220.0) * (1.0 - smoothstep(0.55, 0.8, steep)));
	vec4 wd = woods(lp, steep, h, n);
	alb = mix(alb, wd.rgb, wd.a);
	float lit = max(dot(wn, sun_dir), 0.0) * smoothstep(-0.05, 0.1, sun_dir.y);
	lit *= 1.0 - 0.6 * wd.a;   // a canopy shades itself: lit crowns, dark gaps
	vec3 col = alb * (sun_light * lit * shade_cloud_sun(wp) + sky_light * (1.0 - 0.3 * wd.a));
	float d = length(wp.xz - CAMERA_POSITION_WORLD.xz);
	float k = haze * smoothstep(1500.0, 9000.0, d) + 0.15;
	col = mix(col, water_sky * 1.05, clamp(k, 0.0, 0.9));
	ALBEDO = mix(col, water_sky, 1.0 - exp(-murk * d));
}
