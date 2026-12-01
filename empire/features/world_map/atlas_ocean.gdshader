shader_type canvas_item;
render_mode unshaded;
#include "res://empire/features/world_map/atlas_palette.gdshaderinc"

uniform vec2 northwest;
uniform vec2 extent;
uniform float grid_degrees = 15.0;
uniform bool overview = true;

float shoreline(vec3 ink) {
	return smoothstep(-0.085, 0.055, ink.r - ink.b + 0.45 * (ink.g - ink.b));
}

void fragment() {
	vec2 world = northwest + UV * extent;
	vec2 degrees = world + vec2(180.0, 84.0);
	vec2 atlas_size = vec2(360.0, 144.0);
	vec2 image_uv = degrees / atlas_size;
	vec2 border = min(degrees, atlas_size - degrees);
	float distance_to_edge = min(border.x, border.y);

	// Le même océan et le même graticule continuent derrière la carte, quel que soit le format.
	vec2 to_grid = abs(fract(world / grid_degrees + 0.5) - 0.5) * grid_degrees;
	vec2 px = to_grid / max(fwidth(world), vec2(0.0001));
	float line = 1.0 - smoothstep(0.12, 0.82, min(px.x, px.y));
	float wash = 0.5 + 0.25 * sin(world.x * 0.041 + world.y * 0.029) + 0.25 * cos(world.y * 0.073 - world.x * 0.017);
	vec3 ocean = mix(vec3(0.115, 0.245, 0.263), vec3(0.143, 0.285, 0.297), wash);
	ocean += line * vec3(0.024, 0.027, 0.022);
	vec3 ink = ocean;
	// En fenêtre très large, le trait de côte se poursuit de quelques degrés au détroit de Béring.
	// La seule zone interactive reste le registre compris entre −180° et +180°.
	if (overview && border.y >= 0.0 && border.x > -14.0) {
		image_uv.x = fract(image_uv.x);
		vec3 image = texture(TEXTURE, clamp(image_uv, vec2(0.0), vec2(1.0))).rgb;
		float earth = shoreline(image);
		if (border.x < 0.0) {
			// Continuer uniquement une terre qui touche effectivement le bord, jamais une île isolée.
			float meridian = degrees.x < 0.0 ? 1.0 - TEXTURE_PIXEL_SIZE.x : TEXTURE_PIXEL_SIZE.x;
			float connected = shoreline(texture(TEXTURE, vec2(meridian, image_uv.y)).rgb);
			earth *= mix(1.0, connected, smoothstep(0.0, 1.5, -border.x));
		}
		float sea_weight = smoothstep(0.0, 9.0, distance_to_edge);
		float coast_bleed = 1.0 - smoothstep(0.0, 14.0, max(0.0, -border.x));
		ink = mix(ocean, atlas_paper(image), max(earth, sea_weight) * coast_bleed);
	}
	COLOR = vec4(ink, 1.0);
}
