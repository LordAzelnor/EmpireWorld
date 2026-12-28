shader_type canvas_item;
render_mode unshaded;
// Limites des parcelles : un trait sombre de 3 px puis un trait clair de 1,2 px, à largeur constante.
// Le maillage est en degrés. UV.x : côté du trait ; CUSTOM0 : segment d'arrivée, segment de départ.

uniform vec2 scale = vec2(40.0);  // unités de conception par degré
uniform float unit = 1.0;

varying float across;

void vertex() {
	vec2 a = normalize(CUSTOM0.xy * scale);
	vec2 b = normalize(CUSTOM0.zw * scale);
	vec2 side = vec2(-a.y, a.x);
	vec2 miter = side + vec2(-b.y, b.x);
	miter = dot(miter, miter) < 0.001 ? side : normalize(miter);
	across = UV.x * 2.5 * unit;
	VERTEX = VERTEX * scale + miter * across / max(dot(miter, side), 0.5);
}

void fragment() {
	float away = abs(across);
	float pixel = max(fwidth(across), 0.0001);
	float dark = 0.28 * clamp((1.5 * unit - away) / pixel + 0.5, 0.0, 1.0);
	float light = 0.34 * clamp((0.6 * unit - away) / pixel + 0.5, 0.0, 1.0);
	float alpha = light + dark * (1.0 - light);
	vec3 ink = vec3(20.0, 30.0, 20.0) / 255.0;
	COLOR = vec4((vec3(light) + ink * dark * (1.0 - light)) / max(alpha, 0.0001), alpha);
}
