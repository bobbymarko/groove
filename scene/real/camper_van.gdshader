shader_type spatial;
render_mode cull_disabled;
// CamperVan's skin. UV and UV2.x say where on the body a point is (metres; the
// sliding door keeps the place it closes on, UV2.y 1), and everything on the
// body is painted from that: glass, lamps, seams, black trim and the stripes.
uniform vec2 door;            // the doorway, from and to along the van
uniform vec2 axles;
uniform vec3 paint : source_color = vec3(0.86, 0.84, 0.78);
uniform vec3 stripe_a : source_color = vec3(0.86, 0.55, 0.16);
uniform vec3 stripe_b : source_color = vec3(0.79, 0.3, 0.12);
uniform vec3 stripe_c : source_color = vec3(0.2, 0.36, 0.38);

varying vec3 q;               // on the body
varying vec3 qn;
varying float part;

void vertex() {
	q = vec3(UV.x, UV.y, UV2.x);
	qn = NORMAL;
	part = UV2.y;
}

float box(vec2 p, vec2 c, vec2 h, float r) {
	vec2 d = abs(p - c) - h + r;
	return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0) - r;
}

float aa(float d) {
	return clamp(0.5 - d / max(fwidth(d), 1e-4), 0.0, 1.0);
}

// The cab's side window: its front edge leans with the windscreen.
float cab_window(vec2 p) {
	float lean = (p.x + (p.y - 1.45) * 0.72 - 1.83) * 0.81;
	return max(box(p, vec2(1.2, 1.79), vec2(0.7, 0.35), 0.06), lean);
}

void fragment() {
	vec2 s = q.xy;
	bool near_side = q.z > 0.0;
	float side = smoothstep(0.55, 0.75, abs(qn.z));
	float front = smoothstep(0.25, 0.45, qn.x) * step(1.0, q.x);
	// Cut out: the wheel arches, and the doorway.
	float arch = min(length(s - vec2(axles.x, 0.4)), length(s - vec2(axles.y, 0.4))) - 0.47;
	if (arch < 0.0 && abs(q.z) > 0.5) {
		discard;
	}
	float hole = box(s, vec2((door.x + door.y) * 0.5, 1.5), vec2((door.y - door.x) * 0.5, 0.96), 0.12);
	if (part < 0.5 && near_side && hole < 0.0 && abs(q.z) > 0.6) {
		discard;
	}
	if (!FRONT_FACING) {
		// Inside: pale boards, and the door's own lining.
		float b = fract(q.y / 0.11);
		vec3 lining = mix(vec3(0.5, 0.4, 0.28), vec3(0.62, 0.52, 0.38), fract(sin(floor(q.y / 0.11) * 12.9) * 43758.5));
		ALBEDO = lining * mix(0.45, 1.0, smoothstep(0.0, 0.06, min(b, 1.0 - b)));
		ROUGHNESS = 0.7;
		// (NORMAL is left as it comes: the engine has already turned it to face in
		// here, so the lamps inside light the boards and the sun outside does not)
	} else {
		vec3 col = paint;
		float rough = 0.32;
		float metal = 0.0;
		float coat = 0.6;
		vec3 glow = vec3(0.0);
		// Three stripes along the side, sweeping up toward the tail.
		float sweep = 1.12 + 0.75 * smoothstep(-0.9, -2.7, s.x);
		for (int i = 0; i < 3; i++) {
			float d = abs(s.y - sweep - float(i) * 0.085 * (1.0 + 0.6 * smoothstep(-0.9, -2.7, s.x))) - 0.034;
			vec3 c = i == 0 ? stripe_c : (i == 1 ? stripe_b : stripe_a);
			col = mix(col, c, aa(d) * side);
		}
		// Black below: sills, bumper, arches.
		float trim = max(aa(s.y - 0.62), aa(arch - 0.075));
		trim = max(trim, front * aa(s.y - 0.74));
		// Glass.
		float glass = aa(cab_window(s)) * side;
		float back_glass = min(box(s, vec2(-1.9, 1.8), vec2(0.6, 0.33), 0.07), 10.0);
		float door_glass = box(s, vec2((door.x + door.y) * 0.5, 1.8), vec2(0.46, 0.33), 0.07);
		glass = max(glass, side * aa(part > 0.5 ? door_glass : back_glass));
		float edge = 0.86 - 0.12 * smoothstep(1.5, 2.5, s.y);
		glass = max(glass, front * aa(max(abs(q.z) - edge, max(1.47 - s.y, s.y - 2.5))));
		float cowl = front * aa(max(1.38 - s.y, s.y - 1.47));
		trim = max(trim, cowl);
		// The grille's bars, and the lamps round the nose's corners.
		float nose = step(2.35, q.x);
		float grille = nose * front * aa(box(vec2(q.z, s.y), vec2(0.0, 0.93), vec2(0.5, 0.13), 0.05));
		float lamp = nose * aa(box(vec2(abs(q.z), s.y + (abs(q.z) - 0.7) * -0.12), vec2(0.72, 0.95), vec2(0.17, 0.115), 0.045)) * (1.0 - grille);
		// Seams: doors, hood; a handle on each.
		float seam = 10.0;
		if (part < 0.5) {
			seam = min(seam, max(abs(s.x - 0.44), max(0.6 - s.y, s.y - 2.3)));
			seam = min(seam, max(abs(s.x - (1.72 + 0.1 * smoothstep(1.4, 0.7, s.y))), max(0.62 - s.y, s.y - 1.42)));
			seam = min(seam, max(abs(hole), near_side ? -10.0 : 10.0));
			seam = min(seam, max(abs(s.x + 2.72), max(0.6 - s.y, s.y - 2.6)));
		} else {
			seam = abs(hole + 0.02);
		}
		float line = (1.0 - smoothstep(0.004, 0.004 + max(fwidth(s.x), 0.002) * 1.5, seam)) * side;
		line = max(line, front * nose * (1.0 - smoothstep(0.004, 0.012, abs(s.y - 1.1))) * (1.0 - lamp));
		float handle = side * aa(part > 0.5 ? box(s, vec2(door.y - 0.12, 1.3), vec2(0.03, 0.09), 0.02) : box(s, vec2(0.58, 1.3), vec2(0.09, 0.025), 0.02));
		col = mix(col, vec3(0.022), max(trim, handle));
		rough = mix(rough, 0.68, max(trim, handle));
		coat *= 1.0 - trim;
		// The pressed line at the waist turns the light a little.
		float press = side * (1.0 - trim) * (1.0 - glass);
		vec3 up = (VIEW_MATRIX * MODEL_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz;
		float crease_a = (s.y - 1.36) / 0.02;       // (squared by hand: pow of a negative is undefined)
		float crease_b = (s.y - 0.78) / 0.025;
		NORMAL = normalize(NORMAL + up * press * (0.35 * exp(-crease_a * crease_a) - 0.3 * exp(-crease_b * crease_b)));
		col = mix(col, vec3(0.012) + 0.02 * step(0.55, fract(s.y / 0.055)), grille);
		rough = mix(rough, 0.4, grille);
		// Tinted glass with a black band round it.
		col = mix(col, vec3(0.012, 0.016, 0.018), glass);
		rough = mix(rough, 0.05, glass);
		coat = mix(coat, 0.0, glass);
		// Lamps: a bright ring in a dark house.
		float ring = abs(box(vec2(abs(q.z), s.y + (abs(q.z) - 0.7) * -0.12), vec2(0.72, 0.95), vec2(0.13, 0.08), 0.04)) - 0.008;
		col = mix(col, vec3(0.05), lamp);
		rough = mix(rough, 0.12, lamp);
		glow += lamp * aa(ring) * vec3(1.0, 0.86, 0.66) * 2.5;
		float tail = step(q.x, -2.75) * aa(box(vec2(abs(q.z), s.y), vec2(0.95, 1.25), vec2(0.12, 0.33), 0.04));
		col = mix(col, vec3(0.35, 0.015, 0.01), tail);
		col *= 1.0 - 0.85 * line;
		ALBEDO = col;
		ROUGHNESS = rough;
		METALLIC = metal;
		CLEARCOAT = coat;
		CLEARCOAT_ROUGHNESS = 0.12;
		EMISSION = glow;
		SPECULAR = 0.5;
	}
}
