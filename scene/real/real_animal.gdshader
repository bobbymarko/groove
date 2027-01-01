shader_type spatial;
// Wild animals (R44, AnimalGen / WildAnimal): the coat is in the vertex
// colours, or for a generated model in its coat texture (and normal map); this gives it a fine fur grain, a soft sheen, darkening when wet,
// and the same canopy, cloud and contact shade as the plants (shade.gdshaderinc).
#include "res://scene/real/wind.gdshaderinc"
#define SHADE_BACKLIGHT
#include "res://scene/real/shade.gdshaderinc"

instance uniform vec3 tint = vec3(1.0);     // each animal a little different
instance uniform float ground_y = 0.0;      // where its feet are (shade at the foot)
instance uniform float shown = 1.0;         // under 1, only that share of its pixels; under 0, the share the other leaves (a model giving way to another)
uniform sampler2D coat_tex : source_color, hint_default_white, filter_linear_mipmap_anisotropic;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic;
uniform float normal_depth = 0.0;
uniform bool rest_place = false;            // a built animal (AnimalGen) carries each point's place before its bones moved it, in CUSTOM0

varying vec3 wp;
varying vec3 coat_at;   // where on the animal, in its own space at its real size: the fur's grain is laid out by this

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	// (VERTEX comes already moved by the bones: laid out by it, the grain slid over
	// a leg as it swung. A fitted model has no CUSTOM0 and keeps VERTEX: its grain is faint.)
	coat_at = (rest_place ? CUSTOM0.xyz : VERTEX) * length(MODEL_MATRIX[0].xyz);
}

void fragment() {
	if (shown < 1.0) {
		float d = fract(52.9829189 * fract(dot(floor(FRAGCOORD.xy), vec2(0.06711056, 0.00583715))));
		if (shown >= 0.0 ? d >= shown : d < 1.0 + shown) { discard; }
	}
	// Fur: fine streaks that run with the body, a little lighter at the tips.
	// (a model's coat already has its fur: only a touch of the grain on it)
	// (by its place on the animal, not in the world: there the grain slid over
	// the coat as the animal walked, and far into a ride went blocky)
	float f = vnoise(coat_at.xz * 55.0 + coat_at.y * 23.0) * 0.6 + vnoise(coat_at.zy * 90.0) * 0.4;
	float grain = normal_depth > 0.0 ? 0.08 : 0.22;
	vec3 col = COLOR.rgb * texture(coat_tex, UV).rgb * tint * (1.0 - grain * 0.5 + grain * f);
	vec3 nm = vec3(0.5, 0.5, 1.0);
	if (normal_depth > 0.0) {       // (a built animal has no normal map to read)
		nm = texture(normal_tex, UV).rgb;
	}
	NORMAL_MAP = nm;
	NORMAL_MAP_DEPTH = normal_depth;
	ALBEDO = col * mix(1.0, 0.7, rain_wet);
	ROUGHNESS = mix(0.82, 0.45, rain_wet);
	SPECULAR = 0.3;
	// A coat is lit softly from all round (light scatters into the fur).
	BACKLIGHT = col * 0.12;
	Shade sh = shade_plant(wp, length(VERTEX), max(wp.y - ground_y, 0.0), 0.0, 0.35, 0.25);
	SHADE_APPLY(sh)
}
