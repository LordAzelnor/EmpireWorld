shader_type canvas_item;

// Fondu elliptique du terrain EW-064 dans le papier ivoire.
void fragment() {
	float radius = length((UV - vec2(0.5)) / vec2(0.64, 0.66));
	COLOR.a *= clamp((0.99 - radius) / 0.20, 0.0, 1.0);
}
