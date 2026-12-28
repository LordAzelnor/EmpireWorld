shader_type canvas_item;

// blur(5px) brightness(.62) de la maquette EW-068. Hors de l'image, le flou laisse paraître la page sombre.
uniform vec2 unit = vec2(0.0005, 0.0009);  // une unité de conception, en UV

const float SIGMA = 5.0;
const float SPACING = 3.75;
const vec3 PAGE = vec3(0.0196, 0.0392, 0.0627);

void fragment() {
	vec3 sum = vec3(0.0);
	float inside = 0.0;
	float total = 0.0;
	for (int y = -4; y <= 4; y++) {
		for (int x = -4; x <= 4; x++) {
			vec2 shift = vec2(float(x), float(y)) * SPACING;
			float weight = exp(-dot(shift, shift) / (2.0 * SIGMA * SIGMA));
			vec2 at = UV + shift * unit;
			vec2 edge = step(vec2(0.0), at) * step(at, vec2(1.0));
			float kept = weight * edge.x * edge.y;
			sum += textureLod(TEXTURE, clamp(at, 0.0, 1.0), 0.0).rgb * kept;
			inside += kept;
			total += weight;
		}
	}
	COLOR = vec4(sum / total * 0.62 + PAGE * (1.0 - inside / total), 1.0);
}
