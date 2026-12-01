shader_type canvas_item;
render_mode unshaded;
#include "res://empire/features/world_map/atlas_palette.gdshaderinc"

void fragment() {
	COLOR.rgb = atlas_paper(COLOR.rgb);
}
