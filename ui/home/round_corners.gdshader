shader_type canvas_item;
// Cuts a picture at its card's round corners (HomeCard).
uniform vec2 card = vec2(300.0, 200.0);
uniform vec2 at = vec2(0.0);
uniform float radius = 16.0;
varying vec2 p;

void vertex() {
	p = VERTEX + at;
}

void fragment() {
	vec2 q = abs(p - card * 0.5) - card * 0.5 + radius;
	float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - radius;
	COLOR.a *= 1.0 - smoothstep(-0.5, 0.5, d);
}
