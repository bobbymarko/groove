shader_type canvas_item;
render_mode blend_disabled, unshaded;
// One tile of the cloud panorama (RealClouds): the sky's light and the clouds
// along each texel's direction (sky_march.gdshaderinc), before the exposure,
// with the clouds' transmittance in alpha. The march's dither is a fixed
// pattern on the panorama, so it turns with the sky, not with the screen.
#include "res://scene/real/sky_march.gdshaderinc"

uniform vec2 pano_size = vec2(4096.0, 1024.0);

varying vec2 px;

void vertex() {
	px = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
}

void fragment() {
	COLOR = sky_color(pano_dir(px / pano_size), px, false);
}
