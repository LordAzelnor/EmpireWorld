shader_type canvas_item;

uniform vec4 paper : source_color = vec4(1.0, 0.95686, 0.86667, 1.0);
uniform vec4 middle : source_color = vec4(0.98824, 0.93725, 0.84314, 1.0);
uniform vec4 edge : source_color = vec4(0.96471, 0.89804, 0.76863, 1.0);

void fragment() {
	float radius = length((UV - vec2(0.5, 0.44)) / vec2(0.707107, 0.79196));
	COLOR = mix(mix(paper, middle, clamp((radius - 0.4) / 0.4, 0.0, 1.0)), edge, clamp((radius - 0.8) / 0.2, 0.0, 1.0));
}
