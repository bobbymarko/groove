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
	float rough = 0.93;
	if (alpine) {
		vec3 a = alpine_picture(wpos);
		float snow = alpine_snow(wpos, a);
		wall *= 1.0 - snow;
		float grown = texture(plants_near, un).r * smoothstep(0.0, 0.03, min(m.x, m.y));
		float loose = (1.0 - snow) * (1.0 - smoothstep(0.1, 0.25, grown)) * smoothstep(1700.0, 1900.0, wpos.y);
		vec3 rub = loose > 0.0 ? alpine_rubble(wpos.xz, dist) : vec3(0.0, 0.0, 1.0);
		col = mix(mix(alpine_land(a, wpos.y) * mix(1.0, rub.z, loose), stone, wall * 0.75), alpine_white(wpos, a), snow);
		n = normalize(n - vec3(rub.x, 0.0, rub.y) * loose);
		vec2 uf = (wpos.xz - air_far_box.xy) * air_far_box.zw;
		vec2 mf = min(uf, 1.0 - uf);
		float beyond = 1.0 - smoothstep(0.004, 0.05, min(mf.x, mf.y));
		col = mix(col, alpine_beyond(wpos, n), beyond);
		wall *= 1.0 - beyond;
		rough = mix(rough, 0.7, snow);
	}
	n = normalize(n + bump * wall);
	ALBEDO = col;
	ROUGHNESS = rough;
	SPECULAR = 0.25;
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	Shade sh = shade_ground(wpos, dist);
	SHADE_APPLY(sh)
}
