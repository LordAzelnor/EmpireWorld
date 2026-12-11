shader_type canvas_item;
render_mode unshaded;

uniform vec4 accent : source_color;
uniform float strength = 0.0;
uniform float phase : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	vec2 p = UV - vec2(0.5);
	float r = length(p);
	float glow = max(0.0, 1.0 - 2.0 * r);
	float halo = 0.17 * glow * glow;
	float ring = 0.22 * (1.0 - smoothstep(0.001, 0.007, abs(r - 0.35 - phase * 0.07)));
	if (strength > 0.5) {
		ring += 0.20 * (1.0 - smoothstep(0.001, 0.005, abs(r - 0.45 + phase * 0.03)));
	}
	if (strength > 1.5) {
		float rays = pow(0.5 + 0.5 * cos(atan(p.y, p.x) * 14.0 + phase * 0.45), 5.0);
		halo += 0.33 * rays * glow;
	}
	COLOR = vec4(accent.rgb, (halo + ring) * smoothstep(0.0, 0.25, phase));
}
