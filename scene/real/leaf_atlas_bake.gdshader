shader_type spatial;
render_mode unshaded, cull_disabled;
// Draws the leaf atlas's source shapes (PlantGen.atlas_cell: leaves, needles and
// twigs as real geometry, seen from straight above): their grey in one pass,
// their normal and shade in another. A photographed leaf (UV2 not zero: the
// sheet's right in the cell, times its set's number plus one) takes its
// colour, outline and surface from the leaf sheet (PlantGen._photo_leaf): the
// brightness over its set's mean (and a quarter of its hue), so the plant's
// own colour still tints it.
uniform int bake_channel = 0;
uniform sampler2D photo_albedo : source_color, filter_linear_mipmap;
uniform sampler2D photo_normal : filter_linear_mipmap;
uniform vec3 photo_mean[4];

varying vec3 vn;
varying vec3 v_across;     // the photo's right and up, in view space
varying vec3 v_up;

void vertex() {
	vn = normalize((MODELVIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vec2 a = UV2;
	v_across = vec3(0.0);
	v_up = vec3(0.0);
	if (dot(a, a) > 0.25) {
		vec2 r = normalize(a);
		v_across = normalize((MODELVIEW_MATRIX * vec4(r, 0.0, 0.0)).xyz);
		v_up = normalize((MODELVIEW_MATRIX * vec4(-r.y, r.x, 0.0, 0.0)).xyz);
	}
}

void fragment() {
	vec3 n = normalize(vn);
	if (n.z < 0.0) {
		n = -n;
	}
	vec3 col = COLOR.rgb;
	float photo = length(UV2);
	if (photo > 0.5) {
		vec4 leaf = texture(photo_albedo, UV);
		if (leaf.a < 0.5) {
			discard;
		}
		int set = clamp(int(photo + 0.5) - 1, 0, 3);
		// Mostly the photo's light and dark (veins, a paler edge, blemishes), and a
		// little of its hue: the plant's own colour (COLOR) stays in charge.
		vec3 mean = max(photo_mean[set], vec3(0.01));
		const vec3 LUM = vec3(0.2126, 0.7152, 0.0722);
		float bright = dot(leaf.rgb, LUM) / dot(mean, LUM);
		vec3 hue = (leaf.rgb / mean) / max(bright, 0.05);
		col *= clamp(bright * mix(vec3(1.0), hue, 0.25), vec3(0.0), vec3(1.8));
		vec3 tn = texture(photo_normal, UV).rgb * 2.0 - 1.0;
		n = normalize(v_across * tn.x + v_up * tn.y + n * max(tn.z, 0.2));
		if (n.z < 0.0) {
			n = -n;
		}
	}
	ALBEDO = bake_channel == 0 ? col : vec3(n.xy * 0.5 + 0.5, COLOR.a);
}
