shader_type canvas_item;
uniform vec2 logical_size = vec2(844.0, 291.0);

void fragment() {
	vec2 cell = mod(UV * logical_size, 24.0);
	float grid = 1.0 - smoothstep(0.0, 1.0, min(cell.x, cell.y));
	float light = max(0.0, 1.0 - length((UV - vec2(0.54, 0.49)) * vec2(1.4, 1.0)));
	vec3 paper = mix(vec3(0.09, 0.20, 0.27), vec3(0.20, 0.33, 0.37), light);
	COLOR = vec4(mix(paper, vec3(0.66, 0.78, 0.82), grid * 0.05), 1.0);
}
