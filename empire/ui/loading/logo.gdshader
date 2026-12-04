shader_type canvas_item;
render_mode unshaded;

void fragment() {
	vec3 ink = texture(TEXTURE, UV).rgb;
	// Le fond bleu nuit du PNG fourni se fond dans le plan, en conservant le halo du métal.
	float contrast = max(ink.g - 0.028, max(ink.r - 0.008, ink.b - 0.102));
	float metal = smoothstep(0.0, 0.085, contrast);
	vec2 globe = (UV - vec2(0.50, 0.469)) * vec2(1.5, 1.0);
	float distance_to_rim = abs(length(globe) - 0.374);
	float glow = exp(-distance_to_rim * 48.0) * 0.64 + exp(-distance_to_rim * 19.0) * 0.19;
	glow *= (1.0 - smoothstep(0.44, 0.53, UV.y)) * smoothstep(0.0, 0.055, UV.y);
	float alpha = metal + (1.0 - metal) * glow;
	vec3 light = vec3(0.01, 0.77, 1.0) * glow * (1.0 - metal);
	COLOR = vec4((ink * metal + light) / max(alpha, 0.0001), alpha);
}
