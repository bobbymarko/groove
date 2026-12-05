// A per-pixel threshold for dissolving things in and out (plants' level of
// detail, wind.gdshaderinc; the meadow's tufts, real_grass.gdshader).

float dither(vec2 frag) {
	return fract(52.9829189 * fract(dot(floor(frag), vec2(0.06711056, 0.00583715))));
}

// The same pattern shifted every frame, so the TAA averages a
// crossfade into a smooth blend instead of a fixed screen-door. `still` (the
// sun's shadow maps): keep it fixed, or shadows would shimmer.
float dither_moving(vec2 frag, float t, bool still) {
	return dither(frag + (still ? 0.0 : 5.588238 * floor(mod(t * 60.0, 64.0))));
}
