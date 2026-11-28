shader_type spatial;
// Wild animals (R44, AnimalGen / WildAnimal): the coat is in the vertex
// colours; this gives it a fine fur grain, a soft sheen, darkening when wet,
// and the same canopy, cloud and contact shade as the plants (shade.gdshaderinc).
#include "res://scene/real/wind.gdshaderinc"
#define SHADE_BACKLIGHT
#include "res://scene/real/shade.gdshaderinc"

instance uniform vec3 tint = vec3(1.0);     // each animal a little different
instance uniform float ground_y = 0.0;      // where its feet are (shade at the foot)

varying vec3 wp;

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	// Fur: fine streaks that run with the body, a little lighter at the tips.
	float f = vnoise(wp.xz * 55.0 + wp.y * 23.0) * 0.6 + vnoise(wp.zy * 90.0) * 0.4;
	vec3 col = COLOR.rgb * tint * (0.88 + 0.22 * f);
	ALBEDO = col * mix(1.0, 0.7, rain_wet);
	ROUGHNESS = mix(0.82, 0.45, rain_wet);
	SPECULAR = 0.3;
	// A coat is lit softly from all round (light scatters into the fur).
	BACKLIGHT = col * 0.12;
	Shade sh = shade_plant(wp, length(VERTEX), max(wp.y - ground_y, 0.0), 0.0, 0.35, 0.25);
	SHADE_APPLY(sh)
}
