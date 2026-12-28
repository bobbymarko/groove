shader_type sky;
// Physically based sky with raymarched volumetric clouds, ported from
// Cloudscape (MIT, Fishypants/cloudscape): Hillaire-style single scattering
// (multiple scattering approximated), Schneider / Nubis cloud shapes and light.
// Units are kilometres. The costly march (sky_march.gdshaderinc) is not run
// here: RealClouds marches it into a picture of the whole sky, fixed to the
// compass, a few tiles a frame (the ones in view first), and this reads that
// picture smoothly at full resolution, then adds the sun or moon disk and the
// stars. Drawn on the screen at half resolution, as it was, the clouds' edges
// were blocky and their grain, a pattern fixed to the screen, crawled across
// them whenever the view turned. Only the radiance cubemap's cheap pass
// marches here. No TIME or POSITION: Godot would then redraw the radiance
// cubemap every frame, so both come in as uniforms.

#include "res://scene/real/sky_march.gdshaderinc"

float star_field(vec3 rd) {
	vec3 p = rd * 300.0;
	vec3 id = floor(p);
	vec3 f = fract(p) - 0.5;
	float h = fract(sin(dot(id, vec3(127.1, 311.7, 74.7))) * 43758.5453);
	if (h < 0.985) return 0.0;
	float d = length(f);
	return smoothstep(0.2, 0.0, d) * (h - 0.985) * 66.0;
}

// The camera's automatic exposure (RealLook._expose), which Godot applied to
// the sky only through its half-resolution pass: the sky drawn from the
// panorama takes it here, so it brightens and darkens with the land as before
// (measured: the same picture at noon and at dusk).
uniform float screen_exposure = 1.0;
uniform sampler2D pano : filter_linear, repeat_enable;   // RealClouds: rgb light before exposure, a the clouds' transmittance

void sky() {
	if (AT_CUBEMAP_PASS) {
		COLOR = sky_color(EYEDIR, vec2(0.0), true).rgb * exposure;
	} else {
		vec2 uv = pano_uv(EYEDIR);
		uv.y = clamp(uv.y, 0.5 / float(textureSize(pano, 0).y), 1.0 - 0.5 / float(textureSize(pano, 0).y));
		vec4 s = textureLod(pano, uv, 0.0);
		vec3 col = s.rgb * exposure * screen_exposure;
		float clear = s.a;
		float c = dot(EYEDIR, light_dir);
		vec3 P0 = cam_km + vec3(0.0, Rg, 0.0);
		if (EYEDIR.y > -0.02) {
			// Sun: 0.75 degrees with limb darkening. Moon: a pale disc.
			float radius = sun_disk > 0.5 ? 0.0065 : 0.0045;
			float ang = acos(clamp(c, -1.0, 1.0));
			float edge = 1.0 - smoothstep(radius * 0.85, radius * 1.15, ang);
			if (edge > 0.0) {
				vec3 disk = sun_disk > 0.5 ? light_illum * 4000.0 : vec3(0.75, 0.8, 0.9) * 0.6;
				col += disk * edge * trans_to_light(P0) * clear * exposure;
			}
			if (stars > 0.0) {      // (none by day)
				col += vec3(0.8, 0.85, 1.0) * star_field(EYEDIR) * stars * clear * smoothstep(0.0, 0.15, EYEDIR.y);
			}
		}
		COLOR = col;
	}
}
