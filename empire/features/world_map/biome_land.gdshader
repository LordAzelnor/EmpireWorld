shader_type canvas_item;
// Terres : lit la grille d'indices de biome (0,25° par case) et dessine des frontières nettes,
// arrondies (interpolation bilinéaire des poids, puis choix du biome dominant) et légèrement
// irrégulières (bruit), avec un fin liseré entre biomes et un grain discret.

uniform sampler2D ids : filter_nearest;
uniform sampler2D palette : filter_nearest;
uniform vec2 grid_size = vec2(1440.0, 568.0);
uniform float wobble = 0.42;
uniform float edge_strength = 0.2;
uniform float grain = 0.05;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

float id_at(vec2 t) {
	t = clamp(t, vec2(0.0), grid_size - 1.0);
	return floor(texture(ids, (t + 0.5) / grid_size).r * 255.0 + 0.5);
}

void fragment() {
	vec2 g = UV * grid_size;
	float texel_px = length(fwidth(g));
	vec2 p = g - 0.5;
	p += (vec2(vnoise(p * 1.7), vnoise(p * 1.7 + 17.3)) - 0.5) * 2.0 * wobble;
	vec2 i = floor(p);
	vec2 f = fract(p);
	float id[4];
	id[0] = id_at(i);
	id[1] = id_at(i + vec2(1.0, 0.0));
	id[2] = id_at(i + vec2(0.0, 1.0));
	id[3] = id_at(i + vec2(1.0, 1.0));
	float w[4];
	w[0] = (1.0 - f.x) * (1.0 - f.y);
	w[1] = f.x * (1.0 - f.y);
	w[2] = (1.0 - f.x) * f.y;
	w[3] = f.x * f.y;
	float s[4];
	for (int a = 0; a < 4; a++) {
		float acc = 0.0;
		bool dup = false;
		for (int b = 0; b < 4; b++) {
			if (id[b] == id[a]) {
				acc += w[b];
				if (b < a) {
					dup = true;
				}
			}
		}
		s[a] = dup ? 0.0 : acc;
	}
	float best = -1.0;
	float second = 0.0;
	float best_id = 0.0;
	for (int a = 0; a < 4; a++) {
		if (s[a] > best) {
			second = max(best, 0.0);
			best = s[a];
			best_id = id[a];
		} else if (s[a] > second) {
			second = s[a];
		}
	}
	vec3 col = texture(palette, vec2((best_id + 0.5) / 16.0, 0.5)).rgb;
	// Liseré entre biomes (largeur ~1,5 px quel que soit le zoom).
	float m = best - second;
	float edge = 1.0 - smoothstep(0.0, fwidth(m) * 1.6 + 0.0001, m);
	col *= 1.0 - edge * edge_strength;
	// Variation douce du terrain + grain fin (estompé quand on dézoome).
	float soft = vnoise(g * 0.45) - 0.5;
	float fine = vnoise(g * 3.0) - 0.5;
	float fade = 1.0 - smoothstep(0.25, 0.7, texel_px);
	col *= 1.0 + soft * 0.1 * fade + fine * grain * fade;
	COLOR = vec4(col, 1.0);
}
