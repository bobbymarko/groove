// Sitting on the saddle (shared by mh_skin and mh_cloth). A seated body squashes
// onto the saddle; without this the saddle pokes out through the seat of the
// shorts, because the body is posed by its bones and never feels the saddle.
// Every vertex of the skin or a garment that would end up inside the saddle is
// lifted onto its top (and a little above it for each outer layer, so the layers
// keep their order). MhCharacter.set_saddle sets these from Rider every frame.

uniform mat4 model_to_rider;     // this mesh's space -> the rider's (the bike's) space
uniform mat4 rider_to_model;
uniform vec4 saddle = vec4(0.0); // x: top (y), y: rear end (z), z: nose (z), w: 1 = on
uniform vec2 saddle_half = vec2(0.058, 0.015);   // half width at the back, at the nose
uniform float saddle_gap = 0.0;  // how far above the saddle top this layer rests

vec3 sit_on_saddle(vec3 v) {
	if (saddle.w < 0.5) {
		return v;
	}
	vec3 r = (model_to_rider * vec4(v, 1.0)).xyz;
	if (r.z < saddle.y || r.z > saddle.z) {
		return v;
	}
	float t = (r.z - saddle.y) / (saddle.z - saddle.y);     // 0 at the back, 1 at the nose
	float hw = mix(saddle_half.x, saddle_half.y, smoothstep(0.3, 1.0, t));
	float side = 1.0 - smoothstep(hw, hw + 0.03, abs(r.x));  // fades out into the thighs
	float below = saddle.x + saddle_gap - r.y;
	if (below <= 0.0 || below > 0.12 || side <= 0.0) {
		return v;
	}
	r.y += below * side;
	return (rider_to_model * vec4(r, 1.0)).xyz;
}
