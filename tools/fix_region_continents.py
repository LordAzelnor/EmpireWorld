"""Rattache chaque parcelle à une région de son propre continent (outil hors ligne, sans dépendance).

Le continent de chaque numéro vient de `empire/atlas/continents.json`. Une région dont les parcelles sont
majoritairement d'un continent « donne » ses parcelles d'un autre continent à la région de leur continent la plus
proche (distance à la parcelle de cette région la plus proche, longitudes pondérées par cos(latitude)).
Les positions, les noms, les identifiants et la grille ne changent pas ; seuls changent, pour les régions touchées :
la liste `plots`, `count`, `bounds`, `lon`/`lat` (décalés comme le centre de gravité), `mix` et `dominantBiomes`.
Relancer l'outil sur un atlas déjà corrigé ne change rien.

    python3 tools/fix_region_continents.py
"""
import json
import math
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1] / "empire/atlas"


def point(plot):
    return plot.get("displayLon", plot["lon"]), plot.get("displayLat", plot["lat"])


def distance(a, b):
    return math.hypot((a[0] - b[0]) * math.cos(math.radians(b[1])), a[1] - b[1])


def mean(plots):
    return sum(p["lon"] for p in plots) / len(plots), sum(p["lat"] for p in plots) / len(plots)


def refresh(region, old_mean):
    plots = sorted(region["plots"], key=lambda p: p["id"])
    region["plots"] = plots
    region["count"] = len(plots)
    region["bounds"] = [min(p["lon"] for p in plots), min(p["lat"] for p in plots),
                        max(p["lon"] for p in plots), max(p["lat"] for p in plots)]
    new_mean = mean(plots)
    region["lon"] = round(region["lon"] + new_mean[0] - old_mean[0], 4)
    region["lat"] = round(region["lat"] + new_mean[1] - old_mean[1], 4)
    region["mix"] = dict(Counter(p["type"] for p in plots).most_common())
    region["dominantBiomes"] = [biome for biome, _ in Counter(p["biome"] for p in plots).most_common(3)]


def main():
    path = ROOT / "monde.json"
    world = json.loads(path.read_text(encoding="utf-8"))
    continents = json.loads((ROOT / "continents.json").read_text(encoding="utf-8"))
    labels, by_id = continents["labels"], continents["by_id"]
    regions = world["regions"]

    def continent(plot):
        return labels[by_id[plot["id"] - 1]]

    dominant = {r["id"]: Counter(continent(p) for p in r["plots"]).most_common(1)[0][0] for r in regions}
    old_means = {r["id"]: mean(r["plots"]) for r in regions}
    by_region = {r["id"]: r for r in regions}
    moves = []
    for region in regions:
        for plot in region["plots"]:
            own = continent(plot)
            if own == dominant[region["id"]]:
                continue
            here = point(plot)
            best = min(
                ((min(distance(point(q), here) for q in other["plots"] if continent(q) == own), other["id"])
                 for other in regions if dominant[other["id"]] == own))
            moves.append((region["id"], best[1], plot))
    touched = set()
    for source, target, plot in moves:
        by_region[source]["plots"].remove(plot)
        by_region[target]["plots"].append(plot)
        touched.update((source, target))
    for region_id in touched:
        refresh(by_region[region_id], old_means[region_id])
    assert sum(r["count"] for r in regions) == world["parcel_count"]
    path.write_text(json.dumps(world, separators=(",", ":"), ensure_ascii=False), encoding="utf-8")
    summary = Counter((a, b) for a, b, _ in moves)
    for (a, b), n in sorted(summary.items()):
        print(f"{n:3d} parcelle(s) : {a} -> {b}")
    print(f"{len(moves)} parcelle(s) rattachée(s) à une région de leur continent")


if __name__ == "__main__":
    main()
