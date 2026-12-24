shader_type spatial;
render_mode cull_back, shadows_disabled;
// A few days' stubble: short dots of hair over a soft shadow on the skin, see-through
// so the face shows between them. Its shape is made like the beards' (mh_beard.gdshader):
// UV is where on the face, in metres; UV2.x how thickly it grows there.

uniform vec3 tint : source_color = vec3(0.2, 0.14, 0.1);
uniform float hair = 0.0011;       // metres from one hair to the next

float hash(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

void fragment() {
	vec2 at = UV / hair;
	vec2 cell = floor(at);
	vec2 root = 0.5 + 0.5 * (vec2(hash(cell + 17.3), hash(cell + 91.7)) - 0.5);
	vec2 off = (fract(at) - root) * vec2(1.6, 1.0);
	float px = max(fwidth(at.x), fwidth(at.y));
	float dots = smoothstep(0.36 + 0.5 * px, 0.36 - 0.5 * px, length(off)) * step(hash(cell + 41.1), 0.8);
	dots = mix(dots, 0.25, smoothstep(0.7, 1.6, px));      // from afar only the shade is left
	ALPHA = smoothstep(0.0, 1.0, UV2.x) * (0.16 + 0.42 * dots);
	ALBEDO = tint * 0.6;
	ROUGHNESS = 0.8;
	SPECULAR = 0.2;
}
