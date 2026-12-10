shader_type canvas_item;
render_mode unshaded;

uniform bool reduced_motion = false;
uniform bool organic = true;
uniform bool medal_only = false;
uniform float phase = 0.0;
uniform vec4 accent : source_color = vec4(1.0, 0.75, 0.38, 1.0);

float glint(vec2 uv, vec2 center, float t) {
    vec2 p = abs((uv - center) * vec2(960.0, 116.0));
    float ray = max(exp(-p.x * 1.8 - p.y * 0.48), exp(-p.y * 1.8 - p.x * 0.48));
    return ray * pow(max(0.0, cos(t)), 9.0);
}

void fragment() {
    vec2 uv = UV;
    float t = TIME * 0.59 + phase;
    float panel = smoothstep(0.27, 0.38, uv.x) * (1.0 - smoothstep(0.91, 0.95, uv.x));
    panel *= smoothstep(0.11, 0.24, uv.y) * (1.0 - smoothstep(0.79, 0.92, uv.y));
    if (organic && !reduced_motion) {
        uv.x += 0.012 * sin(t + UV.y * 0.9) * panel;
        uv.y += 0.008 * cos(t + UV.x * 7.0) * panel;
    }
    // En format compact, seule la médaille à gauche du bandeau sert de fond au rang.
	vec2 sample_uv = medal_only ? (vec2(19.0, 17.0) + uv * 80.0) / vec2(960.0, 116.0) : uv;
	vec4 ink = texture(TEXTURE, sample_uv);
	if (medal_only) {
		ink.a *= 1.0 - smoothstep(0.45, 0.50, length(UV - vec2(0.5)));
	}
    if (!organic && !reduced_motion) {
        float shine = glint(uv, vec2(0.486, 0.233), t * 1.5) +
            glint(uv, vec2(0.585, 0.7), t * 1.5 + 2.0) +
            glint(uv, vec2(0.834, 0.13), t * 1.5 + 4.4) +
            glint(uv, vec2(0.976, 0.852), t * 1.5 + 3.2);
        ink.rgb = mix(ink.rgb, accent.rgb, clamp(shine * 0.74, 0.0, 1.0));
    }
    COLOR = ink;
}
