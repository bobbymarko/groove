shader_type canvas_item;
render_mode unshaded, blend_disabled;
// The realistic look's last step: contrast-adaptive sharpening. The TAA that
// steadies leaves and grass also softens them; this gives their edges back,
// most where the picture is flat and least where contrast is already high, and
// never past the brightest or darkest neighbour, so nothing gets a halo.
uniform float strength = 0.55;

void fragment() {
	vec2 px = TEXTURE_PIXEL_SIZE * 1.25;     // (the picture was brought up from a smaller one: its finest detail is wider than a pixel)
	vec3 c = texture(TEXTURE, UV).rgb;
	vec3 n = texture(TEXTURE, UV - vec2(0.0, px.y)).rgb;
	vec3 s = texture(TEXTURE, UV + vec2(0.0, px.y)).rgb;
	vec3 w = texture(TEXTURE, UV - vec2(px.x, 0.0)).rgb;
	vec3 e = texture(TEXTURE, UV + vec2(px.x, 0.0)).rgb;
	vec3 lo = min(c, min(min(n, s), min(w, e)));
	vec3 hi = max(c, max(max(n, s), max(w, e)));
	vec3 room = sqrt(clamp(min(lo, 1.0 - hi) / max(hi, vec3(1e-3)), 0.0, 1.0));
	vec3 k = -room * mix(0.125, 0.2, strength) * strength;
	COLOR = vec4(clamp((c + (n + s + w + e) * k) / (1.0 + 4.0 * k), lo, hi), 1.0);
}
