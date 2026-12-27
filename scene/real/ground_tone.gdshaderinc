// The ground's broad colour, shared by real_ground.gdshader and the meadow
// (real_grass.gdshader), so grass roots take exactly the colour of the bare
// ground round them, and beyond the meadow's last ring the ground carries the
// meadow's own colour: no edge where the grass ends.

// Both the gravel and the grass follow the same slow changes in verge width.
// The finer spill noise breaks up the boundary inside this band.
float trail_edge(float half_width, float n2, float n3) {
	return half_width + (n3 - 0.5) * 0.32 + (smoothstep(0.2, 0.8, n2) - 0.5) * 0.34;
}

// Large-scale tint over the field (lush and dry patches, lighter and darker
// stretches): n1 is the ground noise at p * 0.011, n2 at p * 0.07 + 0.3.
vec3 ground_macro(int look, float n1, float n2) {
	if (look == 1) {
		return mix(vec3(0.88, 1.06, 0.86), vec3(1.14, 1.0, 0.76), smoothstep(0.35, 0.75, n1)) * (0.8 + 0.4 * n2);
	}
	return vec3((0.88 + 0.24 * n2) * (0.94 + 0.12 * n1));
}

// How much the bare field gives way to the meadow's colour at `dist` metres
// from the eye: half of it from the first metre (the ground under a meadow is
// the shade among its blades, not bare soil: with soil there, every tuft that
// came in changed the picture), a little more where the finest ring of blades
// thins out (`thin`: from, to), growing as the outer rings thin, all of it a
// little past where the last ring has gone (`end`, RealGrass's).
const float MEADOW_NEAR = 0.5;
const float MEADOW_THIN = 0.6;
float meadow_share(float dist, float amount, float end, vec2 thin) {
	float near = mix(MEADOW_NEAR, MEADOW_THIN, smoothstep(thin.x, thin.y, dist));
	return amount * mix(near, 1.0, smoothstep(max(end * 0.3, thin.y), end + 4.0, dist));
}

// The meadow's patches, some 10-20 m across: deeper, cooler green here,
// yellower and drier there. `np`: the ground noise at p * 0.045 + 5.3. The
// blades (real_grass) and the ground under and beyond them take the same tint,
// so the patches carry on where the blades end. Averages to about 1.
vec3 meadow_patch(float np) {
	return mix(vec3(0.71, 0.9, 0.98), vec3(1.19, 1.04, 0.72), smoothstep(0.32, 0.68, np));
}

// Sunlit gaps retain grass. Leaf litter gathers around the trunks and
// breaks into islands at the edge of a stand. Use the same noise on blades.
float woodland_floor(vec2 cover, float n2, float n3) {
	float shade = 1.0 - exp(-cover.x);
	return smoothstep(0.32, 0.81, shade + 0.48 * min(cover.y, 1.0)
			+ 0.42 * (n3 - 0.5) + 0.27 * (n2 - 0.5));
}

// The meadow seen from afar: its blades' colour, a little darker for the
// shade between them.
vec3 meadow_tone(vec3 blades, float n3) {
	return blades * 0.78 * (0.88 + 0.24 * n3);
}

// Close by, the eye looks down between the blades into their shade; further off
// it meets only their tops. Without it the near meadow is blades on a lawn.
float meadow_deep(float dist) {
	return mix(0.5, 1.0, smoothstep(3.0, 26.0, dist));
}
