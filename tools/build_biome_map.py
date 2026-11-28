#!/usr/bin/env python3
"""Construit empire/data/biome_map.json : carte du monde (terre/mer + biome) en projection
équirectangulaire, résolution 0,25 degré, encodée en RLE.

Sources (domaine public, Natural Earth) :
  ne_50m_land, ne_50m_lakes, ne_50m_geography_regions_polys
  https://github.com/nvkelso/natural-earth-vector (dossier geojson/)
Le climat est une approximation volontairement simple (latitude + zones d'aridité/humidité
dessinées à la main + déserts et massifs réels de Natural Earth). Voir DÉCISION D-36.

Usage : python3 tools/build_biome_map.py <dossier_geojson> <sortie.json>
"""
import json
import sys
import numpy as np
from PIL import Image, ImageDraw

LON_MIN, LON_MAX, LAT_MIN, LAT_MAX, RES = -180.0, 180.0, -58.0, 84.0, 0.25
W = int((LON_MAX - LON_MIN) / RES)
H = int((LAT_MAX - LAT_MIN) / RES)

OCEAN, ICE, TUNDRA, TAIGA, TEMPERATE, STEPPE, MEDITERRANEAN, DESERT, SAVANNA, RAINFOREST, MOUNTAIN, SEMIARID = range(12)


def px(lon, lat):
    return ((lon - LON_MIN) / RES, (LAT_MAX - lat) / RES)


def draw_geom(draw, geom, fill):
    polys = geom["coordinates"] if geom["type"] == "MultiPolygon" else [geom["coordinates"]]
    for poly in polys:
        for i, ring in enumerate(poly):
            pts = [px(x, y) for x, y in ring]
            if len(pts) >= 3:
                draw.polygon(pts, fill=fill if i == 0 else 0)


def mask_from(features, pred=None):
    img = Image.new("L", (W, H), 0)
    d = ImageDraw.Draw(img)
    for f in features:
        if pred is None or pred(f["properties"]):
            draw_geom(d, f["geometry"], 255)
    return np.array(img) > 127


def blob(lons, lats, cx, cy, sx, sy):
    return np.exp(-(((lons - cx) / sx) ** 2 + ((lats - cy) / sy) ** 2))


def smooth_noise(seed, cells_x, cells_y):
    rng = np.random.default_rng(seed)
    small = (rng.random((cells_y, cells_x)) * 255).astype(np.uint8)
    big = Image.fromarray(small).resize((W, H), Image.BICUBIC)
    return np.array(big).astype(np.float32) / 255.0


def main(src, out):
    land = mask_from(json.load(open(f"{src}/ne_50m_land.geojson"))["features"])
    lakes = mask_from(json.load(open(f"{src}/ne_50m_lakes.geojson"))["features"])
    land &= ~lakes
    regs = json.load(open(f"{src}/ne_50m_geography_regions_polys.geojson"))["features"]
    deserts = mask_from(regs, lambda p: p.get("FEATURECLA") == "Desert")
    mountains = mask_from(regs, lambda p: p.get("FEATURECLA") == "Range/mtn")
    tundra_poly = mask_from(regs, lambda p: p.get("FEATURECLA") == "Tundra")

    ys, xs = np.mgrid[0:H, 0:W]
    lons = LON_MIN + (xs + 0.5) * RES
    lats = LAT_MAX - (ys + 0.5) * RES
    alat = np.abs(lats)

    n1 = smooth_noise(1, 60, 24)
    n2 = smooth_noise(2, 180, 72)
    noise = n1 * 0.7 + n2 * 0.3 - 0.5  # -0.5 .. 0.5

    # Aridité (0 = humide, 1 = très sec) : zones sèches réelles, dessinées à la main.
    dry = np.zeros((H, W), np.float32)
    for cx, cy, sx, sy, k in [
        (10, 25, 24, 7, 1.0), (45, 24, 12, 6, 1.0), (55, 33, 10, 5, 0.8), (103, 43, 14, 5, 0.9),
        (134, -25, 15, 8, 0.95), (20, -23, 7, 5, 0.9), (-70, -25, 3, 7, 0.9), (-68, -42, 5, 7, 0.7),
        (-112, 34, 7, 5, 0.85), (-110, 42, 7, 4, 0.5), (71, 27, 5, 3, 0.8), (84, 39, 6, 2.5, 0.9),
        (68, 42, 12, 5, 0.6), (-100, 49, 12, 4, 0.35), (38, 12, 4, 4, 0.5), (40, 3, 5, 4, 0.5),
        (30, 50, 14, 3, 0.25), (60, 50, 20, 4, 0.4),
    ]:
        dry = np.maximum(dry, k * blob(lons, lats, cx, cy, sx, sy))
    # Humidité (forêts tropicales, moussons, côtes arrosées)
    wet = np.zeros((H, W), np.float32)
    for cx, cy, sx, sy, k in [
        (-62, -4, 12, 8, 1.0), (22, 0, 9, 6, 1.0), (110, 0, 14, 6, 1.0), (102, 15, 7, 7, 0.9),
        (88, 24, 5, 4, 0.9), (-85, 12, 8, 5, 0.9), (-5, 6, 8, 3, 0.8), (-123, 47, 4, 6, 0.9),
        (-78, 36, 8, 7, 0.7), (115, 30, 10, 6, 0.8), (140, 36, 6, 8, 0.7), (-3, 54, 8, 6, 0.6),
        (150, -30, 4, 8, 0.6), (-50, -25, 6, 8, 0.7), (170, -42, 4, 5, 0.8), (75, 10, 3, 6, 0.7),
    ]:
        wet = np.maximum(wet, k * blob(lons, lats, cx, cy, sx, sy))
    mediterr = np.zeros((H, W), np.float32)
    for cx, cy, sx, sy in [(15, 38, 22, 5), (-121, 36, 3, 4), (-71, -33, 2.5, 4), (20, -33, 4, 2), (117, -33, 5, 3), (140, -35, 4, 2)]:
        mediterr = np.maximum(mediterr, blob(lons, lats, cx, cy, sx, sy))

    dry_n = np.clip(dry + noise * 0.35, 0, 1)
    wet_n = np.clip(wet + noise * 0.3, 0, 1)

    biome = np.full((H, W), TEMPERATE, np.uint8)
    # Zones thermiques
    tropical = alat < 23 + noise * 9
    subtropical = (alat >= 23 + noise * 9) & (alat < 38 + noise * 7)
    temperate = (alat >= 38 + noise * 7) & (alat < 56 + noise * 6)
    boreal = (alat >= 56 + noise * 6) & (alat < 67 + noise * 4)
    polar = alat >= 67 + noise * 4

    biome[tropical] = SAVANNA
    biome[tropical & ((wet_n > 0.45) | ((alat < 4 + noise * 8) & (dry_n < 0.4)))] = RAINFOREST
    biome[subtropical] = TEMPERATE
    biome[subtropical & (mediterr > 0.45)] = MEDITERRANEAN
    biome[subtropical & (dry_n > 0.3) & (dry_n <= 0.55)] = SEMIARID
    biome[temperate] = TEMPERATE
    biome[temperate & (dry_n > 0.3)] = STEPPE
    biome[temperate & (mediterr > 0.5) & (dry_n < 0.3)] = MEDITERRANEAN
    biome[boreal] = TAIGA
    biome[boreal & (dry_n > 0.45)] = STEPPE
    biome[polar] = TUNDRA
    biome[tropical & (dry_n > 0.3) & (dry_n <= 0.55)] = SEMIARID
    biome[tropical & (dry_n > 0.2) & (wet_n < 0.4) & (biome == SAVANNA) & (dry_n <= 0.3)] = SAVANNA
    # Déserts : fort déficit hydrique en zone chaude à tempérée, plus les déserts réels (Natural Earth)
    desert_zone = ((dry_n > 0.55) & (alat < 50)) | (deserts & (alat < 50))
    biome[desert_zone] = DESERT
    biome[(dry_n > 0.55) & (alat >= 50)] = STEPPE
    biome[tundra_poly] = TUNDRA
    # Groenland et hautes latitudes : calotte glaciaire
    greenland = (lons > -75) & (lons < -10) & (lats > 60)
    biome[greenland & (lats > 68)] = ICE
    biome[greenland & (lats <= 68)] = TUNDRA
    biome[(lats > 80)] = ICE
    # Massifs montagneux réels
    biome[mountains & (alat < 66) & (noise > -0.12)] = MOUNTAIN
    biome[~land] = OCEAN

    def rle(arr):
        flat_ = arr.reshape(-1)
        out_ = []
        start_ = 0
        for i_ in range(1, len(flat_) + 1):
            if i_ == len(flat_) or flat_[i_] != flat_[start_]:
                out_.append([int(flat_[start_]), i_ - start_])
                start_ = i_
        return out_

    flat = biome.reshape(-1)
    runs = rle(biome)
    # « Débordement » : les cellules océan reprennent le biome terrestre le plus proche (16 cellules max),
    # pour que le lissage de la texture ne fasse pas de halo sombre le long des côtes vectorielles.
    fill = biome.copy()
    have = biome != OCEAN
    for _ in range(16):
        for dy, dx in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            cand = np.roll(fill, (dy, dx), (0, 1))
            candm = np.roll(have, (dy, dx), (0, 1))
            take = (~have) & candm
            fill[take] = cand[take]
            have = have | take
    fill_runs = rle(fill)
    data = {
        "width": W, "height": H, "lon_min": LON_MIN, "lon_max": LON_MAX, "lat_min": LAT_MIN, "lat_max": LAT_MAX,
        "biomes": ["ocean", "ice", "tundra", "taiga", "temperate", "steppe", "mediterranean", "desert", "savanna",
                   "rainforest", "mountain", "semiarid"],
        "rle": [v for r in runs for v in r],
        "fill_rle": [v for r in fill_runs for v in r],
    }
    with open(out, "w") as f:
        json.dump(data, f, separators=(",", ":"))
    counts = {i: int((flat == i).sum()) for i in range(12)}
    print("runs", len(runs), "land cells", int((flat != 0).sum()), counts)
    # aperçu
    pal = {OCEAN: (27, 58, 92), ICE: (232, 240, 245), TUNDRA: (154, 167, 138), TAIGA: (63, 107, 74), TEMPERATE: (95, 154, 79),
           STEPPE: (184, 183, 101), MEDITERRANEAN: (179, 164, 90), DESERT: (217, 184, 120), SAVANNA: (189, 179, 79),
           RAINFOREST: (31, 122, 58), MOUNTAIN: (138, 129, 121), SEMIARID: (199, 178, 125)}
    img = np.zeros((H, W, 3), np.uint8)
    for k, c in pal.items():
        img[biome == k] = c
    Image.fromarray(img).save(out.replace(".json", "_preview.png"))


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
