"""Build the 4,200-plot atlas from the published v2 geography. Python standard library."""
from collections import Counter
import json
import math
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parents[1]
ATLAS = ROOT / "empire/atlas"
REFERENCE = "61f7a79ad031dc4674cdf9445a7c04744701f335"
# Map landmarks and sites used by the playable tutorials and illustrated examples.
LANDMARKS = {1, 5, 414, 570, 2359, 3941, 4566}


def keep_order(region):
    plots = region["plots"]
    vectors = {}
    for p in plots:
        lon, lat = map(math.radians, (p["lon"], p["lat"]))
        vectors[p["id"]] = (math.cos(lat)*math.cos(lon), math.cos(lat)*math.sin(lon), math.sin(lat))
    markers = {p["id"] for p in plots if (p["lon"], p["lat"]) == (region["lon"], region["lat"])}
    fixed = sorted((LANDMARKS | markers).intersection(vectors))
    nearest = dict.fromkeys(sorted(vectors), math.inf)
    order = []
    while nearest:
        pid = fixed[len(order)] if len(order) < len(fixed) else max(nearest, key=nearest.get)
        order.append(pid)
        del nearest[pid]
        for other in nearest:
            nearest[other] = min(nearest[other], math.dist(vectors[pid], vectors[other]))
    return order


def build():
    world = json.loads(subprocess.check_output(
        ["git", "show", f"{REFERENCE}:empire/atlas/monde.json"], cwd=ROOT))
    regions = world["regions"]
    # Largest remainders give exactly four fifths globally and <1 plot of error per region.
    quotas = {r["id"]: 4*r["count"]//5 for r in regions}
    extra = 4*world["parcel_count"]//5 - sum(quotas.values())
    for r in sorted(regions, key=lambda r: (-(4*r["count"] % 5), r["id"]))[:extra]:
        quotas[r["id"]] += 1
    reserve = {}
    for r in regions:
        order = keep_order(r)
        keep = set(order[:quotas[r["id"]]])
        reserve[r["id"]] = {"plots": [p for p in r["plots"] if p["id"] not in keep],
                            "retire_first": order[::-1]}
        plots = [p for p in r["plots"] if p["id"] in keep]
        bounds = [min(p["lon"] for p in plots), min(p["lat"] for p in plots),
                  max(p["lon"] for p in plots), max(p["lat"] for p in plots)]
        r.update(plots=plots, count=len(plots), bounds=bounds, imageBounds=bounds,
                 mix=dict(Counter(p["type"] for p in plots)),
                 dominantBiomes=[k for k, _ in Counter(p["biome"] for p in plots).most_common(3)])
    world["parcel_count"] = sum(quotas.values())
    for filename, data in [("monde.json", world), ("retrait.json", reserve)]:
        (ATLAS / filename).write_bytes(json.dumps(data, ensure_ascii=False, separators=(",", ":")).encode())


if __name__ == "__main__":
    build()
