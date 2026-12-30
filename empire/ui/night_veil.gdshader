shader_type canvas_item;
render_mode unshaded;
// Voile des grandes fenêtres sur PC : le monde s'assombrit et se floute légèrement.
uniform vec4 tint : source_color;
uniform sampler2D screen : hint_screen_texture, repeat_disable, filter_linear_mipmap;

void fragment() {
	vec2 step_uv = SCREEN_PIXEL_SIZE * 5.0;
	vec3 sum = textureLod(screen, SCREEN_UV, 2.0).rgb * 2.0;
	for (int i = 0; i < 8; i++) {
		float a = 0.7854 * float(i);
		sum += textureLod(screen, SCREEN_UV + vec2(cos(a), sin(a)) * step_uv * (i % 2 == 0 ? 1.0 : 1.9), 2.0).rgb;
	}
	COLOR = vec4(mix(sum / 10.0, tint.rgb, tint.a), 1.0);
}
