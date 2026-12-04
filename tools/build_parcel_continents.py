"""Associe les points de l'atlas aux continents géographiques (outil hors ligne, NumPy).
Source et commande de téléchargement dans empire/atlas/Cartographie.md.
"""
import argparse
import hashlib
import json
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[1] / "empire/atlas"
LABELS = ["Afrique", "Amérique du Nord", "Amérique du Sud", "Asie", "Europe", "Océanie"]
CODES = {"Africa": 0, "North America": 1, "South America": 2, "Asia": 3,
         "Europe": 4, "Oceania": 5, "Australia": 5}


def classify(source, atlas):
    polygons = []
    for feature in source["features"]:
        name = feature["properties"]["CONTINENT"]
        if name == "Antarctica":
            continue
        for rings in feature["geometry"]["coordinates"]:
            edges = np.concatenate([np.column_stack((ring[:-1], ring[1:])) for ring in rings])
            x, y = edges[:, 0], edges[:, 1]
            polygons.append((CODES[name], x.min(), x.max(), y.min(), y.max(), edges.T))
    coasts = np.concatenate([entry[-1].T for entry in polygons])
    coast_codes = np.concatenate([np.full(len(entry[-1].T), entry[0]) for entry in polygons])
    x1, y1, x2, y2 = coasts.T
    result = [-1] * atlas["parcel_count"]
    offshore = 0
    for region in atlas["regions"]:
        for plot in region["plots"]:
            x, y = plot.get("displayLon", plot["lon"]), plot.get("displayLat", plot["lat"])
            for code, xmin, xmax, ymin, ymax, edges in polygons:
                if not (xmin <= x <= xmax and ymin <= y <= ymax):
                    continue
                ax, ay, bx, by = edges[:, (edges[1] > y) != (edges[3] > y)]
                if np.count_nonzero(x < ax + (bx - ax) * (y - ay) / (by - ay)) % 2:
                    break
            else:
                # Différence de résolution des côtes : distance au segment le plus proche
                # dans le repère tangent local, en repliant les longitudes au méridien 180.
                cos_lat = np.cos(np.radians(y))
                ax = ((x1 - x + 180) % 360 - 180) * cos_lat
                ay = y1 - y
                dx = ((x2 - x1 + 180) % 360 - 180) * cos_lat
                dy = y2 - y1
                t = np.clip(-(ax * dx + ay * dy) / np.maximum(dx * dx + dy * dy, 1e-20), 0, 1)
                code = int(coast_codes[np.argmin((ax + t * dx)**2 + (ay + t * dy)**2)])
                offshore += 1
            index = plot["id"] - 1
            assert result[index] == -1
            result[index] = code
    assert set(result) == set(CODES.values())
    return result, offshore


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("geojson", type=Path)
    args = parser.parse_args()
    raw = args.geojson.read_bytes()
    atlas = json.loads((ROOT / "monde.json").read_bytes())
    reserve = json.loads((ROOT / "retrait.json").read_bytes())
    for region in atlas["regions"]:
        region["plots"].extend(reserve[region["id"]]["plots"])
    atlas["parcel_count"] = sum(len(r["plots"]) for r in atlas["regions"])
    codes, coast_count = classify(json.loads(raw), atlas)
    chunks = [",".join(map(str, codes[i:i + 100])) for i in range(0, len(codes), 100)]
    header = json.dumps({"labels": LABELS, "source_sha256": hashlib.sha256(raw).hexdigest(),
                         "nearest_coast_count": coast_count}, ensure_ascii=False)
    (ROOT / "continents.json").write_text(header[:-1] + ', "by_id": [\n' + ",\n".join(chunks) + '\n]}\n')
    print(len(codes), "parcelles,", coast_count, "rattachements côtiers")
