shader_type canvas_item;
render_mode unshaded, blend_disabled;
// Monde procédural de la maquette EW-068 : mêmes formules, mêmes constantes, mêmes textures.
//
// Seule l'écriture change, pour le démarrage dans un navigateur sous Windows : la formule d'origine y
// demandait 224 s de compilation. La surface n'est appelée qu'une fois pour le globe et la carte, et
// les boucles dépendent de `octaves` pour que Direct3D ne les déroule pas. Laisser `octaves` à 5.

uniform vec2 resolution = vec2(1920.0, 1080.0);  // pixels rendus
uniform float half_height = 540.0;  // demi-hauteur du cadre 1920×1080 de la maquette, en pixels rendus
uniform float distance_to_center = 3.35;
uniform float focal = 2.4;
uniform float longitude = 0.0;
uniform float latitude = 0.0;
uniform float clouds = 1.0;
uniform float highlight = 0.0;  // rang du continent surligné + 1, ou 0
uniform bool flat_map = false;
uniform vec2 map_center = vec2(0.0);  // longitude, latitude (radians)
uniform vec2 map_scale = vec2(2000.0);  // unités d'écran par radian
uniform int octaves = 5;
uniform sampler2D geo_map : filter_linear_mipmap, repeat_enable;
uniform sampler2D base_map : filter_linear_mipmap, repeat_enable;
uniform sampler2D veg_map : filter_linear_mipmap, repeat_enable;
uniform sampler2D misc_map : filter_linear_mipmap, repeat_enable;
uniform sampler2D continent_map : filter_nearest, repeat_enable;

const vec3 POLE_FIX = vec3(1e-5, 0.0, 0.0);

vec2 uv_of(vec3 w) {
	return vec2(atan(w.x, w.z) / (2.0 * PI) + 0.5, 0.5 - asin(clamp(w.y, -1.0, 1.0)) / PI);
}

float continent_at(vec3 w) {
	return floor(textureLod(continent_map, uv_of(w), 0.0).r * 255.0 / 40.0 + 0.5);
}

float h11(vec3 p) {
	p = fract(p * 0.3183099 + vec3(0.11, 0.17, 0.13));
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

vec3 h33(vec3 p) {
	p = vec3(dot(p, vec3(127.1, 311.7, 74.7)), dot(p, vec3(269.5, 183.3, 246.1)), dot(p, vec3(113.5, 271.9, 124.6)));
	return fract(sin(p) * 43758.5453);
}

float noise(vec3 x) {
	vec3 i = floor(x);
	vec3 f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(mix(h11(i), h11(i + vec3(1.0, 0.0, 0.0)), f.x), mix(h11(i + vec3(0.0, 1.0, 0.0)), h11(i + vec3(1.0, 1.0, 0.0)), f.x), f.y),
		mix(mix(h11(i + vec3(0.0, 0.0, 1.0)), h11(i + vec3(1.0, 0.0, 1.0)), f.x), mix(h11(i + vec3(0.0, 1.0, 1.0)), h11(i + vec3(1.0)), f.x), f.y), f.z);
}

// Bruit fractal dont les détails plus fins que le pixel (fp, en radians) sont effacés.
float fbm(vec3 p, float f, float fp) {
	float a = 0.5;
	float s = 0.0;
	float q = f;
	for (int i = 0; i < octaves; i++) {
		float k = 1.0 - smoothstep(0.25, 0.7, fp * q);
		s += a * mix(0.5, noise(p), k);
		p = p * 2.03 + 7.1;
		q *= 2.03;
		a *= 0.5;
	}
	return s;
}

float ridged(vec3 p, float f, float fp) {
	float a = 0.55;
	float s = 0.0;
	float q = f;
	float w = 1.0;
	for (int i = 0; i < octaves - 1; i++) {
		float k = 1.0 - smoothstep(0.25, 0.7, fp * q);
		float n = 1.0 - abs(noise(p) * 2.0 - 1.0);
		n *= n;
		s += a * mix(0.35, n * w, k);
		w = clamp(n * 1.6, 0.0, 1.0);
		p = p * 2.11 + 3.7;
		q *= 2.11;
		a *= 0.5;
	}
	return s;
}

vec3 tx(sampler2D s, vec3 w, float fp) {
	float texel = 2.0 * PI / float(textureSize(s, 0).x);
	return textureLod(s, uv_of(w), max(0.0, log2(fp / texel))).rgb;
}

float relief(vec3 w, float mt, float fp) {
	float h = (fbm(w * 26.0, 26.0, fp) - 0.5) * 0.45;
	if (mt > 0.01) {
		h += mt * ridged(w * 52.0 + fbm(w * 40.0, 40.0, fp) * 1.3, 52.0, fp) * 2.1;
	}
	return h;
}

// Semis d'arbres : couverture, ombre portée et éclairage de la couronne.
vec3 trees(vec3 w, vec3 east, vec3 north, float freq, float dens, float conif, float fp) {
	vec3 p = w * freq;
	vec3 c = floor(p - 0.5);
	float cov = 0.0;
	float sh = 0.0;
	float lit = 0.0;
	float best = -9.0;
	for (int m = 0; m < octaves + 3; m++) {
		vec3 id = c + vec3(float(m & 1), float((m >> 1) & 1), float(m >> 2));
		vec3 r = h33(id);
		if (h11(id + 31.7) > dens) {
			continue;
		}
		vec3 d = p - (id + 0.2 + 0.6 * r);
		if (abs(dot(d, w)) > 0.55) {
			continue;
		}
		vec2 q = vec2(dot(d, east), dot(d, north));
		float rad = 0.34 + 0.14 * r.x;
		float aa = fp * freq * 0.8 + 0.02;
		bool pine = h11(id + 9.3) < conif;
		float sdl;
		float sds;
		vec2 qs = q - vec2(0.2, -0.17);
		if (pine) {
			sdl = max(abs(q.x) * 1.7 + q.y - rad * 1.15, -q.y - rad * 0.85);
			sds = max(abs(qs.x) * 1.7 + qs.y - rad * 1.15, -qs.y - rad * 0.85);
		} else {
			float bump = 0.045 * sin(atan(q.y, q.x) * 6.0 + r.y * 9.0);
			sdl = length(q) - rad - bump;
			sds = length(qs) - rad;
		}
		float cv = 1.0 - smoothstep(-aa, aa, sdl);
		sh = max(sh, 1.0 - smoothstep(-aa, aa, sds));
		float order = -q.y + r.z;
		if (cv > 0.01 && order > best) {
			best = order;
			lit = pine ? step(q.x, 0.0) * 0.9 + 0.1 : clamp(0.55 + (-q.x + q.y) * 1.5, 0.0, 1.0);
		}
		cov = max(cov, cv);
	}
	return vec3(cov, sh * (1.0 - cov), lit);
}

// Couleur du sol dans la direction w, et part de terre (alpha).
vec4 surface(vec3 w, float fp) {
	vec3 east = normalize(cross(vec3(0.0, 1.0, 0.0), w) + POLE_FIX);
	vec3 north = cross(w, east);
	vec3 wp = vec3(0.0);
	vec3 wq = vec3(0.0);
	for (int i = 0; i < octaves - 2; i++) {
		vec3 k = vec3(float(i == 0), float(i == 1), float(i == 2));
		wp += k * noise(w * 55.0 + dot(k, vec3(0.0, 19.1, 47.7)));
		wq += k * noise(w * 19.0 + dot(k, vec3(0.0, 5.3, 11.9)));
	}
	wp -= 0.5;
	wq -= 0.5;
	vec3 wb = normalize(w + wp * 0.012 + wq * 0.035);
	vec3 base = tx(base_map, wb, fp);
	vec3 veg = tx(veg_map, wb, fp);
	vec3 misc = tx(misc_map, wb, fp);
	vec3 geo = tx(geo_map, w, fp);
	float sdf = geo.r - 0.5;
	sdf += (noise(w * 330.0) - 0.5) * 0.07 * (1.0 - smoothstep(0.3, 0.8, fp * 330.0)) + (noise(w * 900.0) - 0.5) * 0.03 * (1.0 - smoothstep(0.3, 0.8, fp * 900.0));
	float deg = degrees(fp);
	float land = smoothstep(-max(deg, 0.004), max(deg, 0.004), sdf);
	vec3 sun = normalize(vec3(-0.6, 0.62, 0.5));
	vec3 col = vec3(0.0);
	// ---- océan ----
	if (land < 1.0) {
		float off = geo.g * geo.g * 12.0;
		off = max(0.0, off + (fbm(w * 36.0, 36.0, fp) - 0.5) * 0.9);
		vec3 sea = mix(vec3(0.36, 0.76, 0.73), vec3(0.14, 0.53, 0.66), smoothstep(0.0, 0.75, off));
		sea = mix(sea, vec3(0.075, 0.34, 0.54), smoothstep(0.5, 2.6, off));
		sea = mix(sea, vec3(0.043, 0.2, 0.38), smoothstep(2.2, 8.0, off));
		float sw = fbm(w * 11.0 + fbm(w * 7.0, 7.0, fp) * 2.2, 11.0, fp);
		sea *= 0.9 + 0.2 * sw;
		// vaguelettes
		float wk = 1.0 - smoothstep(0.18, 0.45, fp * 260.0);
		if (wk > 0.0) {
			vec2 g = vec2(atan(w.x, w.z) * cos(asin(w.y)), asin(w.y)) * vec2(150.0, 260.0);
			vec2 id = floor(g);
			vec2 f = fract(g) - 0.5;
			float r = h11(vec3(id, 4.0));
			f += (vec2(h11(vec3(id, 7.0)), h11(vec3(id, 8.0))) - 0.5) * 0.35;
			float arc = abs(f.y - 0.14 * cos(f.x * 9.0) * step(abs(f.x), 0.34));
			float wv = (1.0 - smoothstep(0.02, 0.02 + fp * 520.0, arc)) * step(abs(f.x), 0.3) * step(0.8, r);
			sea = mix(sea, vec3(0.78, 0.93, 0.96), wv * wk * 0.45 * smoothstep(0.15, 0.8, off));
		}
		// banquise
		float lat = abs(asin(w.y));
		float pack = smoothstep(1.2, 1.34, lat + (fbm(w * 30.0, 30.0, fp) - 0.5) * 0.35);
		sea = mix(sea, vec3(0.86, 0.93, 0.96), pack * smoothstep(0.45, 0.52, fbm(w * 95.0, 95.0, fp)));
		// écume et rides le long des côtes
		float fk = 1.0 - smoothstep(0.04, 0.14, deg);
		float n = noise(w * 520.0);
		float foam = smoothstep(-0.085, -0.02, sdf + (n - 0.5) * 0.045);
		float ring = (1.0 - smoothstep(0.008, 0.008 + deg, abs(sdf + 0.17 + (noise(w * 240.0) - 0.5) * 0.05))) * smoothstep(0.42, 0.62, noise(w * 150.0));
		sea = mix(sea, vec3(0.93, 0.98, 0.98), max(foam * 0.85, ring * 0.6) * mix(0.35, 1.0, fk));
		// ombre de la côte sur l'eau
		vec3 ws = normalize(w + (-east + north) * 0.0022);
		float cs = smoothstep(-0.02, 0.05, tx(geo_map, ws, fp).r - 0.5);
		sea *= 1.0 - 0.28 * cs;
		col = sea;
	}
	// ---- terres ----
	if (land > 0.0) {
		float mt = smoothstep(0.12, 0.92, veg.g);
		float forest = veg.r;
		float dune = veg.b;
		float conif = misc.r;
		float ice = misc.g;
		float grass = misc.b;
		vec3 g = base;
		float n1 = fbm(w * 45.0, 45.0, fp);
		float n2 = fbm(w * 190.0 + 3.0, 190.0, fp);
		g *= 0.84 + 0.34 * n1;
		g = mix(g, g * vec3(1.1, 1.04, 0.82), smoothstep(0.45, 0.7, fbm(w * 15.0 + 9.0, 15.0, fp)));
		g *= 0.92 + 0.16 * n2;
		float eps = max(fp * 1.3, 0.0007);
		vec3 hs = vec3(0.0);
		for (int i = 0; i < octaves - 2; i++) {
			float h = relief(i == 0 ? w : normalize(w + (i == 1 ? east : north) * eps), mt, fp);
			if (i == 0) {
				hs.x = h;
			} else if (i == 1) {
				hs.y = h;
			} else {
				hs.z = h;
			}
		}
		float h0 = hs.x;
		vec2 sl = vec2(hs.y - h0, hs.z - h0) / eps * 0.0105;
		vec3 nr = normalize(vec3(-sl, 1.0));
		float shade = clamp(dot(nr, sun) / sun.z, 0.45, 1.5);
		// roche et neige
		float rocky = mt * smoothstep(0.35, 1.0, h0 + 0.12);
		vec3 rock = mix(vec3(0.47, 0.41, 0.36), vec3(0.63, 0.57, 0.5), noise(w * 140.0));
		rock = mix(rock, vec3(0.66, 0.48, 0.33), dune);
		g = mix(g, rock, clamp(rocky * 1.15, 0.0, 1.0));
		float lat = abs(asin(w.y));
		float snow = smoothstep(1.02, 1.3, h0 + mt * 0.25 + smoothstep(0.6, 1.1, lat) * 0.45 - dune * 0.5 + (n2 - 0.5) * 0.5) * mt;
		// dunes
		float dk = (1.0 - smoothstep(0.12, 0.33, fp * 240.0)) * smoothstep(0.45, 0.8, dune) * (1.0 - mt);
		if (dk > 0.0) {
			float patchy = smoothstep(0.42, 0.62, fbm(w * 21.0 + 31.0, 21.0, fp));
			float ph = dot(w, vec3(0.55, 0.62, 0.56)) * 1500.0 + fbm(w * 42.0, 42.0, fp) * 30.0 + noise(w * 110.0) * 5.0;
			float s = sin(ph);
			float crest = smoothstep(0.55, 1.0, s);
			float trough = smoothstep(0.2, 1.0, -sin(ph + 1.1));
			g = mix(g, vec3(1.0, 0.9, 0.66), crest * dk * patchy * 0.75);
			g *= 1.0 - trough * dk * patchy * 0.17;
		}
		// herbes et cailloux
		float gk = 1.0 - smoothstep(0.15, 0.4, fp * 520.0);
		if (gk > 0.0) {
			float t = noise(w * vec3(520.0));
			g *= 1.0 - 0.2 * smoothstep(0.68, 0.8, t) * grass * gk;
			g += 0.07 * smoothstep(0.72, 0.86, noise(w * 610.0 + 8.0)) * grass * gk;
			g *= 1.0 - 0.18 * smoothstep(0.78, 0.86, noise(w * 380.0 + 2.0)) * dune * gk;
		}
		g *= shade;
		g = mix(g, vec3(0.95, 0.97, 1.0) * clamp(shade * 0.92 + 0.12, 0.66, 1.12), snow);
		// forêts : bosquets puis arbres un à un
		float clump = smoothstep(0.36, 0.6, fbm(w * 62.0 + 13.0, 62.0, fp));
		float dens = clamp(forest * (0.25 + 1.25 * clump), 0.0, 0.96) * (1.0 - snow) * (1.0 - rocky * 0.8) * smoothstep(0.02, 0.14, sdf);
		if (dens > 0.01) {
			vec3 leaf = mix(vec3(0.27, 0.49, 0.2), vec3(0.14, 0.33, 0.24), conif);
			leaf = mix(leaf, vec3(0.1, 0.38, 0.18), smoothstep(0.8, 1.0, forest) * (1.0 - conif));
			leaf = mix(leaf, vec3(0.45, 0.47, 0.19), dune + grass * 0.6);
			leaf *= 0.85 + 0.3 * noise(w * 170.0 + 4.0);
			float tk = 1.0 - smoothstep(0.16, 0.36, fp * 235.0);
			vec3 grove = mix(g, leaf * shade, dens * 0.62);
			if (tk > 0.0) {
				vec3 t = trees(w, east, north, 235.0, dens, conif, fp);
				vec3 tr = mix(g, g * 0.55, t.y * 0.8);
				tr = mix(tr, leaf * (0.74 + 0.62 * t.z) * mix(1.0, shade, 0.6), t.x);
				if (ice > 0.1 || conif > 0.9) {
					tr = mix(tr, vec3(0.93, 0.96, 0.98), t.x * smoothstep(0.55, 1.0, t.z) * smoothstep(1.0, 1.15, lat) * 0.7);
				}
				g = mix(grove, tr, tk);
			} else {
				g = grove;
			}
		}
		// glace et fissures
		if (ice > 0.3) {
			float cr = 1.0 - smoothstep(0.0, 0.05 + fp * 140.0, abs(noise(w * 70.0 + fbm(w * 30.0, 30.0, fp) * 3.0) - 0.5));
			g = mix(g, vec3(0.62, 0.8, 0.9), cr * smoothstep(0.55, 0.9, ice) * 0.45);
		}
		// plage
		float beach = (1.0 - smoothstep(0.035, 0.075, sdf)) * (1.0 - smoothstep(0.15, 0.35, ice));
		g = mix(g, vec3(0.95, 0.86, 0.62), beach * 0.9);
		// rivières
		float rv = geo.b + (noise(w * 420.0) - 0.5) * 0.2 * (1.0 - smoothstep(0.3, 0.8, fp * 420.0));
		float wd = clamp(deg * 1.2, 0.02, 0.3);
		float bank = smoothstep(0.52, 0.62, rv);
		float water = smoothstep(0.74 - wd * 0.4, 0.74 + wd * 0.4, rv);
		g = mix(g, g * 0.78, bank * (1.0 - water) * 0.6);
		g = mix(g, mix(vec3(0.2, 0.56, 0.72), vec3(0.78, 0.91, 0.95), ice), water * (1.0 - smoothstep(0.1, 0.3, deg) * 0.5));
		col = mix(col, g, land);
	}
	return vec4(col, land);
}

// `point` : pixel rendu, origine en bas à gauche comme dans la maquette.
vec3 world(vec2 point) {
	vec2 p = (point - 0.5 * resolution) / half_height;
	vec3 w;
	vec3 bg = vec3(0.0);
	vec3 n = vec3(0.0);
	vec3 rd = vec3(0.0);
	float fp;
	float edge = 1.0;
	if (flat_map) {
		float lon = map_center.x + p.x * 540.0 / map_scale.x;
		float lat = clamp(map_center.y + p.y * 540.0 / map_scale.y, -1.55, 1.55);
		w = vec3(cos(lat) * sin(lon), sin(lat), cos(lat) * cos(lon));
		fp = 1.15 / map_scale.y * 540.0 / half_height;
	} else {
		vec3 ro = vec3(0.0, 0.0, distance_to_center);
		rd = normalize(vec3(p, -focal));
		float b = dot(ro, rd);
		float c = dot(ro, ro) - 1.0;
		float h = b * b - c;
		float dmin = sqrt(max(dot(ro, ro) - b * b, 0.0));
		bg = mix(vec3(0.047, 0.098, 0.145), vec3(0.016, 0.031, 0.047), smoothstep(0.0, 1.3, length(p)));
		vec2 sg = floor(point / 1.6);
		bg += step(0.9972, h11(vec3(sg, 3.0))) * vec3(0.55, 0.62, 0.7) * (0.4 + 0.6 * h11(vec3(sg, 9.0)));
		bg += vec3(0.16, 0.42, 0.62) * exp(-(dmin - 1.0) * 16.0) * step(1.0, dmin) * 0.75;
		edge = clamp((1.0 - dmin) / (distance_to_center / (focal * half_height)) + 0.5, 0.0, 1.0);
		if (edge <= 0.0) {
			return bg;
		}
		float t = -b - sqrt(max(h, 0.0));
		n = normalize(ro + t * rd);
		float cl = cos(latitude);
		float sl = sin(latitude);
		float c0 = cos(longitude);
		float s0 = sin(longitude);
		float z1 = -n.y * sl + n.z * cl;
		float y1 = n.y * cl + n.z * sl;
		w = vec3(n.x * c0 + z1 * s0, y1, -n.x * s0 + z1 * c0);
		fp = t / (focal * half_height) / max(sqrt(clamp(dot(n, -rd), 0.0, 1.0)), 0.3);
	}
	vec4 ground = surface(w, fp);
	vec3 col = ground.rgb;
	if (flat_map) {
		return col * 1.02;
	}
	float land = ground.a;
	float cld = 0.0;
	vec3 L = normalize(vec3(-0.5, 0.38, 0.78));
	float lit = 0.66 + 0.42 * smoothstep(-0.35, 0.85, dot(n, L));
	if (clouds > 0.0) {
		vec3 cw = w * 3.2 + fbm(w * 5.0, 5.0, fp) * 1.1;
		float cs = smoothstep(0.56, 0.82, fbm(cw + vec3(-0.08, 0.06, 0.0), 3.2, fp)) * clouds;
		cld = smoothstep(0.56, 0.82, fbm(cw, 3.2, fp)) * clouds;
		col *= 1.0 - 0.22 * cs;
	}
	if (highlight > 0.5) {
		if (land > 0.5 && abs(continent_at(w) - highlight) < 0.5) {
			col = mix(col, col * vec3(1.1, 1.07, 0.94) + vec3(0.035, 0.025, 0.0), 0.8);
			vec3 east = normalize(cross(vec3(0.0, 1.0, 0.0), w) + POLE_FIX);
			vec3 north = cross(w, east);
			float e = max(fp * 3.0, 0.006);
			float border = step(0.5, abs(continent_at(normalize(w + east * e)) - highlight)) + step(0.5, abs(continent_at(normalize(w - east * e)) - highlight))
				+ step(0.5, abs(continent_at(normalize(w + north * e)) - highlight)) + step(0.5, abs(continent_at(normalize(w - north * e)) - highlight));
			float coast = 1.0 - smoothstep(0.1, 0.32, tx(geo_map, w, fp).r - 0.5);
			col = mix(col, vec3(1.0, 0.83, 0.4), clamp(max(coast, border * 0.5), 0.0, 1.0) * 0.9);
		} else {
			col *= 0.72;
		}
	}
	col *= lit;
	col += pow(max(dot(reflect(-L, n), -rd), 0.0), 40.0) * 0.32 * (1.0 - land) * vec3(1.0, 0.95, 0.8);
	col = mix(col, vec3(0.96, 0.98, 1.0) * (0.55 + 0.5 * lit), cld * 0.62);
	float rim = pow(1.0 - clamp(dot(n, -rd), 0.0, 1.0), 3.0);
	col += vec3(0.2, 0.5, 0.8) * rim * 0.55;
	return mix(bg, col, edge);
}

void fragment() {
	COLOR = vec4(world(vec2(UV.x, 1.0 - UV.y) * resolution), 1.0);
}
