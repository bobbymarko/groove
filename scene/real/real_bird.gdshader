shader_type spatial;
render_mode cull_disabled;
// Birds (R44, WildFlock): one MultiMesh a flock. The wings beat, glide and fold
// here from each bird's numbers (INSTANCE_CUSTOM: r its wingbeat's phase 0..1,
// g how far its wings are spread 0 folded .. 1 open, b the beat's size, a the
// wings' set when gliding), the hand a little behind the arm so a wing bends
// at the wrist, in the manner of forest-walk's birds. Wing vertices carry
// UV2 = (share of the way from shoulder to tip, 1), the shoulder's x in UV.x.
#include "res://scene/real/wind.gdshaderinc"
#define SHADE_BACKLIGHT
#include "res://scene/real/shade.gdshaderinc"

varying vec3 wp;
varying vec3 coat_at;   // where on the bird (wings at rest), in its own space at its real size: the feathers' grain is laid out by this

void vertex() {
	coat_at = VERTEX * length(MODEL_MATRIX[0].xyz);
	if (UV2.y > 0.5) {
		float s = UV2.x;
		float sh = UV.x;
		float side = sign(VERTEX.x);
		float ph = INSTANCE_CUSTOM.r * TAU;
		float amp = INSTANCE_CUSTOM.b;
		float set = INSTANCE_CUSTOM.a;
		float spread = INSTANCE_CUSTOM.g;
		float arm = sin(ph) * amp + set;
		float hand = sin(ph - 0.8) * amp * 1.35 + set * 0.6;
		float ang = mix(arm, hand, smoothstep(0.35, 0.9, s));
		// Folded: the wing lies along the body's side, its tip tucked back over the tail.
		float reach = abs(VERTEX.x) - sh;
		float out_x = reach * mix(0.05, 1.0, spread);
		float z = mix(VERTEX.z * 0.55 - reach * 0.32, VERTEX.z, spread);
		VERTEX = vec3(side * (sh + out_x * cos(ang)), VERTEX.y + out_x * sin(ang) * mix(0.25, 1.0, spread), z);
		NORMAL = normalize(vec3(-side * sin(ang), cos(ang), 0.0));
	}
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	// (by its place on the bird, not in the world: there the grain slid over it as it flew)
	float f = vnoise(coat_at.xz * 70.0 + coat_at.y * 31.0);
	vec3 col = COLOR.rgb * (0.9 + 0.2 * f);
	ALBEDO = col * mix(1.0, 0.75, rain_wet);
	ROUGHNESS = 0.7;
	SPECULAR = 0.35;
	BACKLIGHT = col * 0.2;
	Shade sh = shade_at(wp, length(VERTEX), 1.0, 0.0);
	SHADE_APPLY(sh)
}
