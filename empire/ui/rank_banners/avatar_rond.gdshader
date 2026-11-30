shader_type canvas_item;
render_mode unshaded;

void fragment() {
    vec2 source_size = 1.0 / TEXTURE_PIXEL_SIZE;
    float side = min(source_size.x, source_size.y);
    vec2 sample_uv = (UV - 0.5) * vec2(side) / source_size + 0.5;
    vec4 ink = texture(TEXTURE, sample_uv);
    float radius = length(UV - vec2(0.5));
    float edge = max(fwidth(radius), 0.001);
    ink.a *= 1.0 - smoothstep(0.49 - edge, 0.49 + edge, radius);
    COLOR = ink;
}
