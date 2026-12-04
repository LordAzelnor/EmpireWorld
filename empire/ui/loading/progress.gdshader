shader_type canvas_item;
render_mode unshaded;

uniform float fraction = -1.0;
uniform bool reduced_motion = false;

void fragment() {
	vec2 px = max(fwidth(UV), vec2(0.00001));
	vec2 edge = min(UV, 1.0 - UV) / px;
	float inset = min(edge.x, edge.y);
	float start = 0.0;
	float end = fraction;
	if (fraction < 0.0) {
		start = reduced_motion ? 0.36 : 0.36 * (1.0 - cos(TIME * 2.4));
		end = start + 0.28;
	}
	float fill = smoothstep(start - px.x, start, UV.x) * (1.0 - smoothstep(end - px.x, end, UV.x));
	float shine = 1.0 - abs(UV.y * 2.0 - 0.72);
	vec3 cyan = mix(vec3(0.0, 0.36, 0.58), vec3(0.06, 0.89, 1.0), shine * shine);
	float tick = 1.0 - smoothstep(0.1, 0.9, abs(fract(UV.x * 10.0) - 0.5) / (10.0 * px.x));
	vec3 track = mix(vec3(0.006, 0.064, 0.11), cyan, fill * smoothstep(1.0, 2.0, inset));
	track += vec3(0.15, 0.28, 0.32) * tick * smoothstep(0.09, 0.25, min(UV.y, 1.0 - UV.y));
	COLOR = vec4(mix(vec3(0.08, 0.37, 0.52), track, smoothstep(0.4, 1.5, inset)), 1.0);
}
