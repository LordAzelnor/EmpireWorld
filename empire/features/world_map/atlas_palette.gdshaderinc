// Les tons de terre portent la chaleur. Les encres bleu-vert et la neige gardent leur contraste.
vec3 atlas_paper(vec3 ink) {
	float light = dot(ink, vec3(0.2126, 0.7152, 0.0722));
	float earth = smoothstep(-0.09, 0.12, ink.r - ink.b + 0.45 * (ink.g - ink.b));
	float midtones = smoothstep(0.10, 0.42, light) * (1.0 - 0.84 * smoothstep(0.76, 0.96, light));
	float warmth = earth * midtones;
	vec3 pigment = mix(vec3(light), ink, 1.0 + 0.09 * warmth);
	return clamp(pigment + vec3(0.060, 0.016, -0.035) * warmth, 0.0, 1.0);
}
