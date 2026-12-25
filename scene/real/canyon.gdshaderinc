// A canyon's stone and its colour from the air (showcase routes), shared by the
// ground near (real_ground) and far (canyon_far). Zion's walls: dark red ledges
// at the foot, orange-red cliffs, salmon and then cream toward the rims; level
// beds, slanting cross-beds, cracks from top to bottom, dark varnish running down.
// Needs noise_tex.
uniform bool canyon = false;
uniform sampler2D air_near : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D air_far : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D plants_near : filter_linear_mipmap, repeat_disable;
uniform vec4 air_near_box = vec4(0.0, 0.0, 1.0, 1.0);   // corner, 1 / size
uniform vec4 air_far_box = vec4(0.0, 0.0, 1.0, 1.0);

float cn(vec2 p) { return texture(noise_tex, p).r; }

// The rock's own colour by height above the sea, before weather.
vec3 canyon_beds(float y) {
	vec3 c = mix(vec3(0.26, 0.1, 0.055), vec3(0.42, 0.155, 0.07), smoothstep(1330.0, 1460.0, y));
	c = mix(c, vec3(0.5, 0.235, 0.12), smoothstep(1580.0, 1740.0, y));
	return mix(c, vec3(0.58, 0.45, 0.31), smoothstep(1770.0, 1900.0, y));
}

// Relief of a wall seen square on: s along it, y up. 0 deep .. 1 proud.
float canyon_relief(vec2 q) {
	// Nothing runs dead straight or right across: beds sag and pinch out, cracks
	// start and stop, and walls stay smooth in one place and broken in the next.
	float where = cn(q * 0.0009 + 0.2);
	vec2 b = q + (vec2(cn(q * 0.0031), cn(q * 0.0031 + 0.5)) - 0.5) * 22.0;
	float ledge = cn(vec2(b.x * 0.0014, b.y * 0.0085));
	float bed = cn(vec2(b.x * 0.0052 + 0.3, b.y * 0.037 + 0.2));
	float block = cn(b * vec2(0.0065, 0.0042) + 0.7);
	// (from the noise's small copy: its fine octaves made the cracks writhe)
	float crack = abs(textureLod(noise_tex, vec2((q.x + (b.x - q.x) * 0.15) * 0.0052, q.y * 0.0005) + 0.6, 4.0).r - 0.5);
	float deep = smoothstep(0.0, 0.014, crack);
	return ledge * 0.45 + bed * mix(0.1, 0.32, smoothstep(0.4, 0.6, where)) + block * 0.55 + deep * mix(0.4, 0.12, smoothstep(0.45, 0.6, where));
}

// Stone at p with normal nn. out bump: what to add to the normal.
vec3 canyon_stone(vec3 p, vec3 nn, float dist, out vec3 bump) {
	vec2 h = nn.xz;
	float steep = smoothstep(0.25, 0.75, length(h));
	vec2 w = h * h;
	w = w * w + 1e-5;
	w /= w.x + w.y;
	float e = clamp(dist * 0.004, 0.5, 6.0);
	bump = vec3(0.0);
	float r = 0.0;
	float streak = 0.0;
	if (w.x > 0.03) {
		vec2 q = p.zy;
		float r0 = canyon_relief(q);
		vec2 d = vec2(canyon_relief(q + vec2(e, 0.0)), canyon_relief(q + vec2(0.0, e))) - r0;
		bump -= vec3(0.0, d.y, d.x) / e * w.x;
		r += r0 * w.x;
		streak += cn(vec2(p.z * 0.011 + 0.4, p.y * 0.0008)) * w.x;
	}
	if (w.y > 0.03) {
		vec2 q = p.xy;
		float r0 = canyon_relief(q);
		vec2 d = vec2(canyon_relief(q + vec2(e, 0.0)), canyon_relief(q + vec2(0.0, e))) - r0;
		bump -= vec3(d.x, d.y, 0.0) / e * w.y;
		r += r0 * w.y;
		streak += cn(vec2(p.x * 0.011 + 0.4, p.y * 0.0008)) * w.y;
	}
	bump *= 2.6 * steep;
	float warp = cn(p.xz * 0.0013) * 70.0 + cn(p.xz * 0.006 + 0.5) * 14.0;
	vec3 c = canyon_beds(p.y + warp - 42.0);
	// Beds a few metres thick, some redder, some paler.
	float band = cn(vec2(p.x * 0.0006 + p.z * 0.0007, p.y * 0.021 + cn(p.xz * 0.004) * 0.1));
	c *= mix(vec3(0.86, 0.76, 0.7), vec3(1.12, 1.16, 1.2), smoothstep(0.35, 0.65, band));
	c *= mix(1.0, 0.45 + 0.8 * r, steep);
	float varnish = smoothstep(0.55, 0.7, streak * 0.6 + cn(vec2(p.x + p.z, p.y * 0.35) * 0.0035) * 0.5) * steep;
	c = mix(c, c * vec3(0.45, 0.36, 0.36) + vec3(0.01, 0.009, 0.012), varnish * 0.7);
	return c;
}

// The land's colour from the air at p, its baked-in shadows lifted out.
vec3 canyon_air(vec3 p, vec3 stone) {
	vec2 un = (p.xz - air_near_box.xy) * air_near_box.zw;
	vec2 uf = (p.xz - air_far_box.xy) * air_far_box.zw;
	vec2 m = min(un, 1.0 - un);
	float k = smoothstep(0.0, 0.03, min(m.x, m.y));
	vec3 a = mix(texture(air_far, uf).rgb, texture(air_near, un).rgb, k);
	float l = dot(a, vec3(0.3, 0.5, 0.2));
	float lit = smoothstep(0.035, 0.16, l);
	float green = clamp((a.g - max(a.r, a.b)) / max(l, 0.01) * 4.0 + 0.1, 0.0, 1.0);
	vec3 shaded = mix(stone * 0.85, vec3(0.075, 0.095, 0.04), max(green, texture(plants_near, un).r * k * 1.5));
	// Pinyon and juniper stand on it as dark dots, thickest where the picture is green.
	vec3 land = a * mix(0.62, 0.72, k);
	land = max(mix(vec3(dot(land, vec3(0.33))), land, 1.35), 0.0) * vec3(1.06, 0.98, 0.9);
	return mix(shaded, land, lit);
}
