shader_type canvas_item;

void fragment() {
	vec2 d = TEXTURE_PIXEL_SIZE * 3.0;
	float center = texture(TEXTURE, UV).a;
	float edge = max(max(texture(TEXTURE, UV + vec2(d.x, 0)).a, texture(TEXTURE, UV - vec2(d.x, 0)).a),
		max(texture(TEXTURE, UV + vec2(0, d.y)).a, texture(TEXTURE, UV - vec2(0, d.y)).a));
	COLOR = vec4(1.0, 0.84, 0.49, max(edge - center, 0.0));
}
