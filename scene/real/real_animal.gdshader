shader_type spatial;
// Wild animals (R44, AnimalGen / WildAnimal): the coat is in the vertex
// colours, or for a generated model in its coat texture (and normal map); this gives it a fine fur grain, a soft sheen, darkening when wet,
// and the same canopy, cloud and contact shade as the plants (shade.gdshaderinc).
#include "res://scene/real/wind.gdshaderinc"
#define SHADE_BACKLIGHT
#include "res://scene/real/shade.gdshaderinc"

instance uniform vec3 tint = vec3(1.0);     // each animal a little different
instance uniform float ground_y = 0.0;      // where its feet are (shade at the foot)
uniform sampler2D coat_tex : source_color, hint_default_white, filter_linear_mipmap_anisotropic;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic;
uniform float normal_depth = 0.0;

varying vec3 wp;

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	// Fur: fine streaks that run with the body, a little lighter at the tips.
	// (a model's coat already has its fur: only a touch of the grain on it)
	float f = vnoise(wp.xz * 55.0 + wp.y * 23.0) * 0.6 + vnoise(wp.zy * 90.0) * 0.4;
	float grain = normal_depth > 0.0 ? 0.08 : 0.22;
	vec3 col = COLOR.rgb * texture(coat_tex, UV).rgb * tint * (1.0 - grain * 0.5 + grain * f);
	NORMAL_MAP = texture(normal_tex, UV).rgb;
	NORMAL_MAP_DEPTH = normal_depth;
	ALBEDO = col * mix(1.0, 0.7, rain_wet);
	ROUGHNESS = mix(0.82, 0.45, rain_wet);
	SPECULAR = 0.3;
	// A coat is lit softly from all round (light scatters into the fur).
	BACKLIGHT = col * 0.12;
	Shade sh = shade_plant(wp, length(VERTEX), max(wp.y - ground_y, 0.0), 0.0, 0.35, 0.25);
	SHADE_APPLY(sh)
}
