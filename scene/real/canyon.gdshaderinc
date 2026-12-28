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
// A high volcano instead (Mount Rainier): grey and rust lava, moraine, snow and
// ice where the picture is white, and the ranges beyond it to the horizon.
uniform bool alpine = false;

float cn(vec2 p) { return texture(noise_tex, p).r; }

// The rock's own colour by height above the sea, before weather.
vec3 canyon_beds(float y) {
	if (alpine) {
		return vec3(0.165, 0.158, 0.15);
	}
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
	// (all of the relief is weighed by `steep`: level ground skips its forty-odd samples)
	if (steep > 0.0 && w.x > 0.03) {
		vec2 q = p.zy;
		float r0 = canyon_relief(q);
		vec2 d = vec2(canyon_relief(q + vec2(e, 0.0)), canyon_relief(q + vec2(0.0, e))) - r0;
		bump -= vec3(0.0, d.y, d.x) / e * w.x;
		r += r0 * w.x;
		streak += cn(vec2(p.z * 0.011 + 0.4, p.y * 0.0008)) * w.x;
	}
	if (steep > 0.0 && w.y > 0.03) {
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
	c *= alpine ? mix(vec3(1.12, 0.93, 0.83), vec3(0.9, 0.96, 1.02), smoothstep(0.38, 0.55, band)) : mix(vec3(0.86, 0.76, 0.7), vec3(1.12, 1.16, 1.2), smoothstep(0.35, 0.65, band));
	c *= mix(1.0, 0.45 + 0.8 * r, steep);
	float varnish = smoothstep(0.55, 0.7, streak * 0.6 + cn(vec2(p.x + p.z, p.y * 0.35) * 0.0035) * 0.5) * steep;
	c = mix(c, c * vec3(0.45, 0.36, 0.36) + vec3(0.01, 0.009, 0.012), varnish * (alpine ? 0.35 : 0.7));
	return c;
}

// How much of the ground at p lies under snow or ice, from the picture's white.
float alpine_snow(vec3 p, vec3 a) {
	float low = min(a.r, min(a.g, a.b));
	float s = smoothstep(0.5, 0.66, low + (cn(p.xz * 0.05) - 0.5) * 0.12);
	// Shaded snow is blue: no rock or plant here is.
	return max(s, smoothstep(1.12, 1.45, a.b / max(a.r, 0.01)) * smoothstep(0.05, 0.13, a.b) * smoothstep(1900.0, 2200.0, p.y));
}

// Snow by day: white, old and grey with grit low down, glacier blue in its cracks.
vec3 alpine_white(vec3 p, vec3 a) {
	float l = dot(a, vec3(0.3, 0.5, 0.2));
	vec3 ice = mix(vec3(0.2, 0.42, 0.58), vec3(0.82, 0.86, 0.9), smoothstep(0.1, 0.62, l));
	float grit = (1.0 - smoothstep(2100.0, 2700.0, p.y)) * smoothstep(0.45, 0.7, cn(p.xz * 0.009 + 0.3));
	return ice * mix(vec3(1.0), vec3(0.83, 0.79, 0.74), grit * 0.7);
}

// Past the last picture: forest, then bare ridges, then the volcanoes' snow, by
// the height above the sea (which the earth's curve has lowered in the mesh).
vec3 alpine_beyond(vec3 p, vec3 nn) {
	float y = p.y + dot(p.xz, p.xz) / 14.8e6;
	float n0 = cn(p.xz * 0.00023);
	float n1 = cn(p.xz * 0.0011 + 0.4);
	vec3 c = vec3(0.028, 0.052, 0.034) * (0.6 + 0.9 * n1);
	c = mix(c, vec3(0.1, 0.12, 0.06), smoothstep(0.55, 0.65, n1 * 0.6 + n0 * 0.4) * 0.6);       // old cuts and clearings
	float high = y + (n1 - 0.5) * 420.0;
	c = mix(c, vec3(0.17, 0.155, 0.14), smoothstep(1650.0, 1950.0, high));
	return mix(c, vec3(0.8, 0.84, 0.9), smoothstep(2050.0, 2380.0, high - 500.0 * smoothstep(0.9, 0.7, nn.y)));
}

// The picture itself at p.
vec3 alpine_picture(vec3 p) {
	vec2 un = (p.xz - air_near_box.xy) * air_near_box.zw;
	vec2 uf = (p.xz - air_far_box.xy) * air_far_box.zw;
	vec2 m = min(un, 1.0 - un);
	return mix(texture(air_far, uf).rgb, texture(air_near, un).rgb, smoothstep(0.0, 0.03, min(m.x, m.y)));
}

// Bare or green ground from the picture: its shadows lifted, its colour kept.
vec3 alpine_land(vec3 a, float y) {
	float l = dot(a, vec3(0.3, 0.5, 0.2));
	// (what grows keeps its colour; ash and lava are grey, whatever the haze made of them)
	float green = smoothstep(0.02, 0.12, (max(a.g, a.r) - a.b) / max(l, 0.02) - 0.42) * smoothstep(2450.0, 2250.0, y);
	vec3 c = max(mix(vec3(l), a, mix(0.55, 1.3, green)), 0.0) * mix(vec3(1.0), vec3(0.98, 0.98, 0.84), green);
	return c * mix(1.35, 0.6, smoothstep(0.02, 0.3, l));
}

// Bare slopes are strewn with rock down to the size of a fist: their relief and shade
// where the ground's own shape is too smooth to show it. xy: tilt, z: brightness.
vec3 alpine_rubble(vec2 q, float dist) {
	float e = clamp(dist * 0.003, 0.4, 5.0);
	float fine = 1.0 - smoothstep(60.0, 420.0, dist);
	float h0 = cn(q * 0.013) + 0.45 * cn(q * 0.052 + 0.3) * fine;
	float hx = cn((q + vec2(e, 0.0)) * 0.013) + 0.45 * cn((q + vec2(e, 0.0)) * 0.052 + 0.3) * fine;
	float hz = cn((q + vec2(0.0, e)) * 0.013) + 0.45 * cn((q + vec2(0.0, e)) * 0.052 + 0.3) * fine;
	return vec3(vec2(hx - h0, hz - h0) / e * mix(3.2, 8.0, smoothstep(80.0, 600.0, dist)), 0.55 + 0.75 * cn(q * 0.021 + 0.7));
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
