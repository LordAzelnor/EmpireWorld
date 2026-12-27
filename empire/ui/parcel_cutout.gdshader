shader_type canvas_item;

// Terrain détouré sur sa silhouette (EW-068) : l'image du sol garde son papier ivoire pour les visites.
uniform sampler2D silhouette : filter_linear_mipmap, repeat_disable;

void fragment() {
	COLOR.a *= texture(silhouette, UV).r;
}
