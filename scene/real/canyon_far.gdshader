shader_type spatial;
render_mode cull_back;
// The canyon beyond the near tiles (MapTerrain, showcase routes): one still
// mesh over all the land, cut away where the tiles already stand.

uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D rough_nrm : filter_linear_mipmap_anisotropic, repeat_disable;   // the near ground's normals
uniform vec3 cut = vec3(0.0);        // xz of its middle, radius: the tiles stand inside

#include "res://scene/real/canyon.gdshaderinc"
#include "res://scene/real/shade.gdshaderinc"

varying vec3 wpos;
varying vec3 wn;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wn = NORMAL;
}

void fragment() {
	if (distance(wpos.xz, cut.xy) < cut.z) {
		discard;
	}
	float dist = length(VERTEX);
	vec3 n = normalize(wn);
	vec2 un = (wpos.xz - air_near_box.xy) * air_near_box.zw;
	vec2 m = min(un, 1.0 - un);
	n = normalize(mix(n, texture(rough_nrm, un).xyz * 2.0 - 1.0, smoothstep(0.0, 0.03, min(m.x, m.y))));
	vec3 bump;
	vec3 stone = canyon_stone(wpos, n, dist, bump);
	float wall = smoothstep(0.86, 0.62, n.y);
	vec3 col = mix(canyon_air(wpos, stone), stone, wall);
	n = normalize(n + bump * wall);
	ALBEDO = col;
	ROUGHNESS = 0.93;
	SPECULAR = 0.25;
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	Shade sh = shade_ground(wpos, dist);
	SHADE_APPLY(sh)
}
