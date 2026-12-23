// Cactus skin: waxy green, corky at an old column's foot. A ribbed plant's
// pleats, and the rows of spine clusters down their crests, are drawn here from
// UV2.y (the rib's number round the stem, + 10), so the far versions, plain
// tubes, wear the same ribs as the close one; what is finer than a pixel
// averages into the crest's pale line. UV2.y -1: a prickly pear's pad, dotted; and for cholla (`fuzz`) a coat of pale spines that glows against the light.
#include "res://scene/real/wind.gdshaderinc"
#include "res://scene/real/bake.gdshaderinc"

uniform float fuzz = 0.0;
uniform vec3 fuzz_color = vec3(0.92, 0.86, 0.6);

varying float plant_d;
varying float gone;
varying float root_y;
varying float ribs;      // see UV2.y above
varying float up_m;      // metres above the root

// Spines from one cluster: short pale needles round a pale dot. `d`: metres from it.
float spines(vec2 d, float seed) {
	float r = length(d);
	float ang = atan(d.y, d.x) + seed * 6.28;
	float ray = smoothstep(0.75, 0.95, abs(cos(ang * 3.5))) * smoothstep(0.024, 0.004, r);
	return max(ray, smoothstep(0.0065, 0.0045, r));
}

void vertex() {
	ribs = UV2.y;
	up_m = UV2.x;
#ifndef BAKE
	plant_d = plant_distance(MODEL_MATRIX);
	gone = far_gone(MODEL_MATRIX[3].xyz, plant_d);
	root_y = MODEL_MATRIX[3].y;
	if (lod_gone(plant_d, gone)) {
		VERTEX = vec3(0.0);
	}
#endif
}

void fragment() {
#ifndef BAKE
	if (lod_drop(plant_d, gone, dither_moving(FRAGCOORD.xy, TIME, PROJECTION_MATRIX[3][3] > 0.5))) {
		discard;
	}
#endif
	vec3 nrm = normalize(NORMAL);
	vec3 alb = COLOR.rgb * mix(0.45, 1.0, COLOR.a) * (0.86 + 0.28 * vnoise(UV * vec2(3.0, 5.0)));
	float rough = 0.5;
	if (ribs > 5.0) {
		alb = COLOR.rgb * (0.84 + 0.32 * vnoise(UV * vec2(5.0, 1.7) + 3.0));
		// Old skin at the foot goes brown and corky.
		float cork = smoothstep(1.5, 0.1, up_m + 0.7 * vnoise(UV * vec2(9.0, 4.0))) * step(1.2, up_m + 1.2);
		alb = mix(alb, vec3(0.2, 0.16, 0.11), cork * 0.6);
		float rc = ribs - 10.0;
		float px = fwidth(rc);
		float seen = 1.0 - smoothstep(0.22, 0.6, px);            // the pleats themselves, till a rib is two pixels
		float crest = cos(TAU * rc);
		// The groove between two ribs is deep and holds its shade.
		alb *= mix(0.68, mix(0.3, 1.08, smoothstep(-1.0, 0.45, crest)), seen);
		// Lean the normal across the pleat: the surface gradient of rc.
		vec3 dpx = dFdx(VERTEX);
		vec3 dpy = dFdy(VERTEX);
		vec3 across = cross(dpy, nrm) * dFdx(rc) + cross(nrm, dpx) * dFdy(rc);
		float det = dot(dpx, cross(dpy, nrm));
		if (length(across) > 1e-9) {
			nrm = normalize(nrm + normalize(across) * (det < 0.0 ? -1.0 : 1.0) * sin(TAU * rc) * 0.75 * seen);
		}
		// Clusters of spines every few centimetres down each crest.
		float rib_w = fwidth(UV.x) / max(px, 1e-5);               // metres round one rib
		float off = (fract(rc + 0.5) - 0.5) * rib_w;
		float id = floor(rc + 0.5);
		float along = UV.y / 0.045 + hash21(vec2(id, 7.0));
		float fine = 1.0 - smoothstep(0.004, 0.012, fwidth(UV.y));
		float sp = spines(vec2(off, (fract(along) - 0.5) * 0.045), hash21(vec2(id, floor(along))));
		float line = smoothstep(0.7, 1.0, crest) * 0.32 * seen + 0.05 * (1.0 - seen);
		float pale = mix(line, sp * 0.85, fine);
		alb = mix(alb, vec3(0.62, 0.56, 0.42), pale);
		rough = mix(0.46, 0.85, pale);
	} else if (ribs < -0.5) {
		// A pad: clusters in slanting rows.
		vec2 q = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)) * UV * 3.6;
		vec2 c = (fract(q) - 0.5) * 0.055;
		float fine = 1.0 - smoothstep(0.05, 0.16, max(fwidth(UV.x), fwidth(UV.y)));
		float rim = smoothstep(0.8, 1.0, length(UV));
		alb = mix(alb, vec3(0.66, 0.6, 0.44), max(spines(c, hash21(floor(q))) * 0.85 * fine, rim * 0.18));
	} else {
		float speck = step(0.9, hash21(floor(UV * vec2(45.0, 60.0))));
		alb = mix(alb, vec3(0.78, 0.74, 0.6), speck * 0.35 * (1.0 - fuzz));
	}
	alb = mix(alb, fuzz_color, fuzz * 0.45);
#ifdef BAKE
	ALBEDO = bake_out(alb, nrm, 1.0, 0.0);
#else
	NORMAL = nrm;
	ALBEDO = alb * mix(1.0, 0.75, rain_wet);
	ROUGHNESS = mix(mix(rough, 0.85, fuzz), 0.3, rain_wet);
	SPECULAR = 0.3;
	BACKLIGHT = fuzz_color * fuzz * 0.7;
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	EMISSION = fuzz_color * rim * fuzz * 0.12;
	vec3 cwp = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	Shade sh = shade_plant(cwp, length(VERTEX), cwp.y - root_y, 0.0, 0.4, 0.5);
	SHADE_APPLY(sh)
#endif
}
