shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_always, cull_disabled;
// The open sea for the coast (realistic look). One sheet out to the horizon,
// travelling with the rider; its level and the shore's place come per metre of
// trail from sea_tex (RealSea), so it meets the land TerrainStreamer built.
// Swells roll in toward the shore, steepen and break into white water over the
// shallows and against the rocks, then wash up the sand. Drawn like the river
// (real_water): the bed seen through the shallows, reflections traced across
// the screen, Fresnel, a sun glint, with the swells' sunlit backs glowing
// green-blue where light passes through them.
#include "res://scene/real/wind.gdshaderinc"

uniform sampler2D screen_tex : hint_screen_texture, filter_linear, repeat_disable;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform sampler2D ripples : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D sea_tex : filter_linear, repeat_disable;   // per trail metre: level, trail x, shore offset, beach
uniform float sea_z0 = 0.0;
uniform float sea_len = 640.0;
uniform vec3 deep = vec3(0.006, 0.03, 0.045);
uniform vec3 shallow = vec3(0.5, 0.74, 0.7);    // what the water does to the bed's colour
uniform vec3 glow = vec3(0.05, 0.22, 0.2);      // light through a swell's thin crest
uniform vec3 lagoon = vec3(0.006, 0.03, 0.045);  // the water's own colour over a bed a few metres down (clear water over pale sand)
uniform float murk = 0.32;                       // how soon the water hides the bed
uniform float swell = 1.0;                       // how big the sea runs
global uniform vec3 water_sky;
global uniform vec3 sun_dir;
global uniform sampler2D shade_cloud : filter_linear, repeat_disable;   // (as shade.gdshaderinc)
global uniform vec4 shade_cloud_at;
global uniform vec4 shade_amount;

// Sunlight left by the clouds at wp (shade.gdshaderinc's, which this unlit shader cannot include whole).
float shade_cloud_sun(vec3 p) {
	if (shade_amount.y <= 0.0) {
		return 1.0;
	}
	float ly = max(sun_dir.y, 0.08);
	vec2 q = p.xz + sun_dir.xz / ly * (shade_cloud_at.w - p.y);
	vec2 uv = (q - shade_cloud_at.xy) * shade_cloud_at.z;
	float edge = smoothstep(0.4, 0.49, max(abs(uv.x - 0.5), abs(uv.y - 0.5)));
	return mix(1.0, textureLod(shade_cloud, uv, 0.0).r, shade_amount.y * (1.0 - edge));
}

varying vec3 wp;
varying vec4 row;        // level, trail x, shore offset, beach
varying float crest;     // 0..1 how near a swell's top this point is
varying float fade;

vec4 sea_row(float z) {
	return textureLod(sea_tex, vec2(clamp((z - sea_z0) / sea_len, 0.0, 1.0), 0.5), 0.0);
}

// Swells: a few long waves running in toward the shore (−x), crossing a little.
// Returns height and its x/z slope.
vec3 swells(vec2 p, float t) {
	vec3 o = vec3(0.0);
	// (amplitude, wavelength, direction angle off −x, phase speed factor)
	vec4 w[4] = vec4[](vec4(0.42, 46.0, 0.12, 1.0), vec4(0.24, 27.0, -0.3, 1.0), vec4(0.13, 14.0, 0.5, 1.0), vec4(0.07, 7.5, -0.7, 1.0));
	for (int i = 0; i < 4; i++) {
		float k = 6.2832 / w[i].y;
		vec2 dir = vec2(-cos(w[i].z), sin(w[i].z));
		float c = sqrt(9.81 / k);
		float ph = k * dot(p, dir) - k * c * t;
		float a = w[i].x * swell;
		// Sharper crests, flatter troughs.
		float s = sin(ph);
		float hgt = a * (s + 0.25 * (1.0 - cos(2.0 * ph)) - 0.25);
		float dh = a * k * (cos(ph) + 0.5 * sin(2.0 * ph));
		o += vec3(hgt, dh * dir);
	}
	return o;
}

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	row = sea_row(wp.z);
	float dcam = length(wp.xz - CAMERA_POSITION_WORLD.xz);
	fade = 1.0 - smoothstep(250.0, 700.0, dcam);
	float s_off = wp.x - row.y - row.z;       // metres out from the water's edge
	vec3 sw = swells(wp.xz, TIME);
	// Over the shallows the swells shorten and stand up before they break.
	float shoal = mix(1.0, 1.35, 1.0 - smoothstep(4.0, 40.0, s_off)) * smoothstep(-2.0, 6.0, s_off);
	float hgt = sw.x * fade * shoal;
	crest = smoothstep(0.1, 0.55, sw.x / max(swell, 0.01));
	wp.y = row.x + hgt;
	VERTEX = (inverse(MODEL_MATRIX) * vec4(wp, 1.0)).xyz;
}

float scene_dist(vec2 uv, mat4 inv_proj) {
	float d = textureLod(depth_tex, uv, 0.0).r;     // (called in a loop that breaks: no screen derivatives there)
	vec4 v = inv_proj * vec4(uv * 2.0 - 1.0, d, 1.0);
	return -v.z / v.w;
}

void fragment() {
	vec2 p = wp.xz;
	float s_off = wp.x - row.y - row.z;
	if (s_off < -6.0) {
		discard;      // the land's side of the shore (the land itself covers it, and past the built ground it must not flood)
	}
	float beach = row.w;
	float dist = length(VERTEX);
	// (past 700 m the swells' slope is weighed by nought: their four waves are not worked out there)
	vec2 slope = vec2(0.0);
	if (fade > 0.0) {
		slope = swells(p, TIME).yz * fade;
	}
	vec3 n1 = texture(ripples, p * 0.045 + vec2(-0.6, 0.2) * TIME * 0.02).xyz * 2.0 - 1.0;
	vec3 n2 = texture(ripples, p * 0.16 + vec2(-0.2, -0.5) * TIME * 0.035).xyz * 2.0 - 1.0;
	float near_detail = 1.0 - smoothstep(60.0, 400.0, dist);
	// (the finest ripples count for nothing past 400 m, which is most of the sea: not looked up there)
	vec3 n3 = vec3(0.0, 0.0, 1.0);
	if (near_detail > 0.0) {
		n3 = texture(ripples, p * 0.5 + vec2(0.4, -0.3) * TIME * 0.06).xyz * 2.0 - 1.0;
	}
	vec2 rip = (n1.xy * 0.16 + n2.xy * 0.14 + n3.xy * 0.1 * near_detail) * mix(0.55, 1.0, near_detail);
	vec3 nw = normalize(vec3(-slope.x + rip.x, 1.0, -slope.y + rip.y));
	vec3 nv = normalize((VIEW_MATRIX * vec4(nw, 0.0)).xyz);
	vec3 vdir = normalize(VERTEX);
	float water_d = -VERTEX.z;
	float thick = max(scene_dist(SCREEN_UV, INV_PROJECTION_MATRIX) - water_d, 0.0);
	float sky_l = clamp(dot(water_sky, vec3(0.3, 0.5, 0.2)) / 0.6, 0.0, 1.4);

	// The bed through the shallows, bent by the surface.
	vec2 ruv = SCREEN_UV + nv.xy * 0.03 * clamp(thick, 0.0, 1.0);
	// At the screen boundary there is no refracted image beyond the
	// frame. Fade the offset before it can pull in the opposite edge.
	vec2 rim = min(SCREEN_UV, 1.0 - SCREEN_UV);
	ruv = mix(SCREEN_UV, ruv, smoothstep(0.0, 0.055, min(rim.x, rim.y)));
	if (scene_dist(ruv, INV_PROJECTION_MATRIX) < water_d) {
		ruv = SCREEN_UV;
	}
	vec3 below = textureLod(screen_tex, ruv, 0.0).rgb;
	vec3 body_deep = mix(lagoon, deep, smoothstep(15.0, 170.0, s_off) * (1.0 - 0.4 * vnoise(p * 0.012))) * sky_l;
	vec3 body = mix(below * shallow, body_deep, 1.0 - exp(-thick * murk));
	// Light through the swells' thin tops, strongest looking toward the sun.
	vec3 lw = sun_dir;
	float back = pow(clamp(dot(-vdir, -(VIEW_MATRIX * vec4(lw, 0.0)).xyz) * 0.5 + 0.5, 0.0, 1.0), 3.0);
	float sun_up = smoothstep(-0.05, 0.15, sun_dir.y);
	float cloud = shade_cloud_sun(wp);
	body += glow * crest * (0.25 + 0.75 * back) * sun_up * cloud * fade;

	// Reflection: march the mirrored ray across the screen.
	vec3 r = reflect(vdir, nv);
	vec3 rw = (INV_VIEW_MATRIX * vec4(r, 0.0)).xyz;
	vec3 refl = water_sky * mix(0.8, 1.2, clamp(rw.y * 2.0, 0.0, 1.0));
	vec3 pos = VERTEX;
	float stepl = 0.5 + dist * 0.01;
	float fres = 0.02 + 0.98 * pow(1.0 - max(dot(-vdir, nv), 0.0), 5.0);
	// Looking steeply down into the water the mirror's share is 2 or 3 parts in
	// a hundred: the march (up to 28 looks at the depth) is not made for that.
	// Eased in just above, so no line shows where it starts.
	float mirror = smoothstep(0.03, 0.05, fres);
	for (int i = 0; i < (dist < 1500.0 && mirror > 0.0 ? 28 : 0); i++) {
		pos += r * stepl;
		stepl *= 1.25;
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
			refl = mix(refl, textureLod(screen_tex, uv, 0.0).rgb, edge * mirror * (1.0 - smoothstep(600.0, 1500.0, dist)));
			break;
		}
	}
	vec3 col = mix(body, refl, clamp(fres, 0.0, 1.0));
	vec3 lv = normalize((VIEW_MATRIX * vec4(sun_dir, 0.0)).xyz);
	col += vec3(1.0, 0.95, 0.85) * pow(max(dot(r, lv), 0.0), 500.0) * 6.0 * sun_up * cloud;
	// A broad sheen of the sun on the water toward it.
	col += vec3(1.0, 0.9, 0.75) * pow(max(dot(r, lv), 0.0), 30.0) * 0.12 * sun_up * cloud * smoothstep(0.0, 300.0, dist);

	// (all the foam is weighed by nought past 900 m, and its noises are skipped there)
	float white = 0.0;
	if (dist < 900.0 || fade > 0.0) {
		// Surf. Each swell stands up over the shallows and breaks: a white line
		// along its crest, then a foam sheet thinning behind it as it runs in.
		// Off a beach the surf zone is wide; under a cliff the sea bursts on the
		// rocks close in.
		float zone_w = mix(14.0, 45.0, beach);
		float zone = smoothstep(zone_w, zone_w * 0.45, s_off) * smoothstep(-6.0, 0.0, s_off);
		float k = 6.2832 / mix(22.0, 34.0, beach);
		float ph = k * s_off + TIME * 0.9 + vnoise(vec2(p.y * 0.02, 0.0)) * 3.0;
		float saw = fract(ph / 6.2832);               // 0 at a crest, rising behind it
		float line = smoothstep(0.86, 0.97, 1.0 - saw) + smoothstep(0.0, 0.06, saw) * (1.0 - smoothstep(0.06, 0.12, saw));
		float sheet = exp(-saw * 4.5) * 0.75;
		float lace = vnoise(p * 0.35 + vec2(TIME * 0.4, 0.0)) * 0.6 + vnoise(p * 1.3 - vec2(TIME * 0.7, 0.0)) * 0.4;
		float broken = smoothstep(0.35, 0.75, vnoise(vec2(p.y * 0.05, ph * 0.3)));   // not every crest breaks all along
		float surf = zone * max(line, sheet * smoothstep(0.35, 0.7, lace)) * mix(0.2, 1.0, broken);
		// The wash: foam over the last thin water at the edge, sliding up and back.
		float wash_edge = 0.15 + 0.25 * (0.5 + 0.5 * sin(TIME * 0.7 + p.y * 0.03));
		float wash = (1.0 - smoothstep(0.0, wash_edge, thick)) * smoothstep(0.35, 0.65, lace) * 0.85;
		// Rocks in the sea: water churns white about anything just under or through it.
		float churn = (1.0 - smoothstep(0.0, 1.2, thick)) * (1.0 - beach) * smoothstep(0.4, 0.7, lace) * step(4.0, s_off);
		white = clamp(max(max(surf, wash), churn), 0.0, 1.0) * (1.0 - smoothstep(500.0, 900.0, dist));
		// A little foam streaked over the open sea where the swells top out.
		white = max(white, crest * smoothstep(0.78, 0.9, lace) * 0.08 * fade);
	}
	vec3 foam_col = vec3(0.86, 0.9, 0.9) * (0.35 * sky_l + 0.75 * sun_up * mix(0.4, 1.0, cloud) * max(sun_dir.y, 0.15));
	col = mix(col, foam_col, white);
	ALBEDO = col;
	ALPHA = 1.0;
}
