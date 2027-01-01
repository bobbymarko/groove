shader_type spatial;
render_mode cull_disabled;
// Clothes of a MakeHuman rider (MhCharacter): a grey fabric texture tinted the
// chosen colour, with the fabric's bumps (weave, seams, folds) from cloth_normal.
// Like the skin (mh_skin.gdshader), vertices under a part worn on top
// (trousers under a shirt, shoes under trousers) carry its bit in UV2 and are
// tucked in, so a lower layer never shows through an upper one. Where the
// layers still meet (a hem over a waistband as the rider leans), the outer one
// is drawn as if layer_bias metres nearer the camera, so it wins the overlap.

uniform sampler2D cloth_tex : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D cloth_normal : hint_normal, filter_linear_mipmap_anisotropic;
uniform bool has_normal = false;
uniform vec3 tint : source_color = vec3(1.0);    // the picture's alpha says how much of it a texel takes (zips, trim: little)
uniform sampler2D weave : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float weave_tiles = 0.0;  // the knit, this many times across the picture; 0 for none (tools/build_kit.py)
uniform int worn = 0;
uniform float tuck = 0.02;
uniform float roughness = 0.85;
uniform float sheen = 0.35;      // the soft bright edge of fabric, 0 for leather and rubber
uniform float layer_bias = 0.0;  // metres toward the camera: more for outer layers
uniform float hip_bias = 0.0;    // the same near the hips, where a top hangs over the trousers and bends most
uniform float foot_bias = 0.0;   // the same round the feet: a trouser leg hangs over its shoe
uniform vec3 foot_l = vec3(0.0, -1000.0, 0.0);  // the ankles now, like hips
uniform vec3 foot_r = vec3(0.0, -1000.0, 0.0);
uniform vec3 hips = vec3(0.0, -1000.0, 0.0);   // the pelvis now, in the skeleton's space (MhCharacter keeps it up to date)

void vertex() {
	int lo = int(round(UV2.x));
	int hi = int(round(1.0 - UV2.y));
	int mask = lo | (hi << 8);
	if ((mask & worn & 0x7FFF) != 0) {
		// The top bit: an inner layer, whose normal points into the body.
		VERTEX -= NORMAL * ((mask & 0x8000) != 0 ? -tuck : tuck);
	}
	vec4 view = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	float bias = max(layer_bias, hip_bias * (1.0 - smoothstep(0.26, 0.36, distance(VERTEX, hips))));
	float ankle = min(distance(VERTEX, foot_l), distance(VERTEX, foot_r));
	bias = max(bias, foot_bias * (1.0 - smoothstep(0.14, 0.22, ankle)));
	view.xyz += normalize(-view.xyz) * bias;
	if (IN_SHADOW_PASS) {
		view = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);   // nearer the sun, cloth would shade itself
	}
	POSITION = PROJECTION_MATRIX * view;
}

void fragment() {
	vec4 paint = texture(cloth_tex, UV);
	vec3 t = paint.rgb;
	ALBEDO = t * mix(vec3(1.0), tint, paint.a);
	if (has_normal) {
		NORMAL_MAP = texture(cloth_normal, UV).rgb;
		// Stitches are under a pixel past a few metres: no look-up for riders up the road.
		float knit = weave_tiles > 0.0 ? 1.0 - smoothstep(4.0, 7.0, -VERTEX.z) : 0.0;
		if (knit > 0.0) {
			NORMAL_MAP.xy += (texture(weave, UV * weave_tiles).xy - 0.5) * 0.7 * knit;
		}
		NORMAL_MAP_DEPTH = 1.0;
	}
	if (!FRONT_FACING) {
		ALBEDO *= 0.3;           // the inside of a sleeve or waistband is in shade
		// (NORMAL is left as it comes: the engine has already turned it for this side.
		// Turned again it was the outside's, and the inside caught the outside's light and sheen.)
	}
	// Creases in the fabric picture hold a little shadow (cheap cavity light).
	float cav = smoothstep(0.05, 0.45, dot(t, vec3(0.333)));
	AO = mix(0.55, 1.0, cav);
	AO_LIGHT_AFFECT = 0.4;
	ROUGHNESS = roughness;
	SPECULAR = 0.3;
	RIM = sheen;
	RIM_TINT = 0.85;
}
