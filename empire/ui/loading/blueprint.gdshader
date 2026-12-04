shader_type canvas_item;
render_mode unshaded;

void fragment() {
	vec2 pixels = 1.0 / max(fwidth(UV), vec2(0.00001));
	vec2 pos = (UV - vec2(0.50, 0.39)) * pixels;
	float unit = min(pixels.y, pixels.x * 0.9);
	float halo = exp(-dot(pos, pos) / (unit * unit * 0.13));
	vec3 navy = mix(vec3(0.002, 0.039, 0.083), vec3(0.002, 0.114, 0.177), halo);
	float step_size = max(34.0, unit * 0.116);
	vec2 grid = abs(fract(pos / step_size + 0.5) - 0.5) * step_size;
	float line = 1.0 - smoothstep(0.0, 0.9, min(grid.x, grid.y));
	float crosshair = 1.0 - smoothstep(2.0, 5.0, max(grid.x, grid.y));
	COLOR = vec4(navy + vec3(0.0, 0.14, 0.20) * line * (0.18 + 0.55 * crosshair), 1.0);
}
