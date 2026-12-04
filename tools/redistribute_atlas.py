"""Rebuild atlas v2 from the two known v1 revisions and local geographic sources.

Usage and source filenames: empire/atlas/Cartographie.md. No network access.
"""
import argparse
from collections import Counter, defaultdict
import gzip
import hashlib
import io
import json
import math
from pathlib import Path
import subprocess
from zipfile import ZipFile

import numpy as np
import shapefile
import shapely as geo
from scipy.optimize import linear_sum_assignment
from scipy.spatial import cKDTree, distance
from shapely.geometry import MultiPoint, Polygon, shape

from build_parcel_continents import CODES

ROOT = Path(__file__).resolve().parents[1]
ATLAS = ROOT / "empire/atlas"
V1 = "f8d6066e117167333510f84ba4e96ed48f626315"
PINNED = {1, 5, 570}  # Named reference farms in the playable walkthroughs.
TERRAIN = ["", "Glacier", "Toundra", "Taïga", "Bois", "Steppe", "Garrigue",
           "Désert", "Savane", "Forêt", "Hauteurs", "Plaine sèche"]
DIRECTIONS = ("au nord", "au nord-est", "à l’est", "au sud-est", "au sud", "au sud-ouest", "à l’ouest", "au nord-ouest")


def compact(value):
    return json.dumps(value, ensure_ascii=False, separators=(",", ":"), allow_nan=False)


def historical(filename, revision=V1):
    return json.loads(subprocess.check_output(
        ["git", "show", f"{revision}:empire/atlas/{filename}"], cwd=ROOT))


def xyz(points):
    lon, lat = np.radians(points).T
    return np.column_stack((np.cos(lat)*np.cos(lon), np.cos(lat)*np.sin(lon), np.sin(lat)))


def polygons(geometry):
    if geometry.is_empty:
        return
    if geometry.geom_type == "Polygon":
        yield geometry
    elif hasattr(geometry, "geoms"):
        for part in geometry.geoms:
            yield from polygons(part)


def layer_mask(rings):
    mask = Polygon()
    for flat in rings:
        coords = np.array(flat).reshape(-1, 2) / 1000
        coords[:, 0] -= 180
        coords[:, 1] = 84 - coords[:, 1]
        if len(coords) >= 3:
            mask = mask.symmetric_difference(geo.make_valid(Polygon(coords)))
    return geo.union_all(list(polygons(mask)))


def continents(source):
    tiles = json.loads((ATLAS / "tuiles.json").read_bytes())["tiles"]
    land = geo.union_all([layer_mask(tile.get("land", [])).difference(layer_mask(tile.get("lakes", [])))
                          for tile in tiles.values()])
    parts = defaultdict(list)
    for f in json.loads(source.read_bytes())["features"]:
        code = CODES.get(f["properties"]["CONTINENT"])
        if code is not None:
            parts[code].append(geo.make_valid(shape(f["geometry"])))
    return {code: geo.union_all(items).intersection(land) for code, items in parts.items()}


def candidates(data, masks):
    runs = np.array(data["rle"])
    grid = np.repeat(runs[::2], runs[1::2]).reshape(data["height"], data["width"])
    row, col = np.nonzero(grid)
    xy = np.column_stack((data["lon_min"] + (col + 0.5) * 0.25,
                          data["lat_max"] - (row + 0.5) * 0.25))
    result = {}
    for code, mask in masks.items():
        inside = geo.contains_xy(mask, *xy.T)
        result[code] = (xy[inside], grid[row[inside], col[inside]])
    return result


def spread(points, fixed, count):
    # Farthest-point sampling on the sphere covers isolated islands as well as interiors.
    # Relax to the centre of each terrestrial catchment using physical surface weights.
    vectors = xyz(points)
    if len(fixed):
        nearest = cKDTree(xyz(fixed)).query(vectors)[0] ** 2
    else:
        nearest = np.full(len(points), np.inf)
    indices = []
    for _ in range(count - len(fixed)):
        i = int(nearest.argmax())
        indices.append(i)
        delta = vectors - vectors[i]
        np.minimum(nearest, np.einsum("ij,ij->i", delta, delta), out=nearest)
    weights = np.cos(np.radians(points[:, 1]))
    for _ in range(3):
        seeds = np.vstack((fixed, points[indices]))
        group = cKDTree(xyz(seeds)).query(vectors)[1]
        for j, members in enumerate(np.split(np.argsort(group, kind="stable"),
                                              np.cumsum(np.bincount(group, minlength=count))[:-1])):
            if j < len(fixed) or not len(members):
                continue
            center = np.average(vectors[members], axis=0, weights=weights[members])
            indices[j-len(fixed)] = members[np.argmax(vectors[members] @ center)]
    return indices


def parcel_paths(points, mask):
    # Periodic neighbours prevent artificial edges in the Bering Strait.
    wrapped = np.vstack((points, points + [360, 0], points - [360, 0]))
    cells = geo.voronoi_polygons(MultiPoint(wrapped), ordered=True).geoms
    islands = list(polygons(mask))
    tree = geo.STRtree(islands)
    for i, point in enumerate(points):
        pieces = []
        for index in (i, i+len(points), i+2*len(points)):
            cell = cells[index]
            for j in tree.query(cell):
                pieces.extend(polygons(cell.intersection(islands[j])))
        assert any(p.contains(geo.Point(point)) for p in pieces)
        paths = []
        for p in pieces:
            for ring in [p.exterior, *p.interiors]:
                xy = np.asarray(ring.coords)[:-1] * [1, -1] + [180, 84]
                paths.append("M" + " ".join(f"{x:.4f},{y:.4f}" for x, y in xy) + "Z")
        yield "".join(paths)


def administrative_areas(path):
    areas, records = [], []
    with shapefile.Reader(str(path)) as reader:
        for item in reader.iterShapeRecords(fields=["name_fr", "name", "admin", "adm0_a3", "iso_a2",
                                                   "adm1_code", "longitude", "latitude"]):
            record = item.record.as_dict()
            for poly in polygons(geo.make_valid(shape(item.shape.__geo_interface__))):
                records.append(record)
                areas.append(poly)
    return geo.STRtree(areas), records


def direction(origin, destination):
    lon1, lat1 = np.radians(origin)
    lon2, lat2 = np.radians(destination)
    east = math.sin(lon2-lon1) * math.cos(lat2)
    north = math.cos(lat1)*math.sin(lat2) - math.sin(lat1)*math.cos(lat2)*math.cos(lon2-lon1)
    return DIRECTIONS[round(math.atan2(east, north) / (math.pi / 4)) % 8]


def make_names(plots, source, originals, tree, areas):
    with shapefile.Reader(str(source / "countries.zip")) as reader:
        countries = {r["ADM0_A3"]: r["NAME_FR"] for r in reader.iterRecords(fields=["ADM0_A3", "NAME_FR"])}
    points = np.array([(p["lon"], p["lat"]) for p in plots])
    cities, coords = [], []
    with ZipFile(source / "cities500.zip") as archive:
        with archive.open("cities500.txt") as stream:
            for line in io.TextIOWrapper(stream, encoding="utf-8"):
                fields = line.rstrip("\n").split("\t")
                cities.append((fields[0], fields[1], fields[8]))
                coords.append((float(fields[5]), float(fields[4])))
    city_tree = cKDTree(xyz(coords))
    names = {}
    for plot, point, vector in zip(plots, points, xyz(points), strict=True):
        pid = str(plot["id"])
        if plot["id"] in PINNED:
            names[pid] = originals[pid]
            continue
        matches = tree.query(geo.Point(point), predicate="within")
        if not len(matches):
            raise ValueError(f"No administrative area for {pid} at {point}")
        area = areas[min(matches)]
        label = area["name_fr"] or area["name"] or area["admin"]
        record = {"area": label, "country": countries.get(area["adm0_a3"]) or area["admin"]}
        terrain = TERRAIN[plot["biome"]]
        origin = (area["longitude"], area["latitude"])
        record["name"] = f"{label} · {terrain} {direction(origin, point)}"
        ds, indices = city_tree.query(vector, k=16, distance_upper_bound=2*math.sin(55/12742))
        for chord, idx in zip(ds, indices):
            if not np.isfinite(chord):
                break
            gid, city, country = cities[idx]
            if country != area["iso_a2"] or not any(areas[k]["adm1_code"] == area["adm1_code"]
                    for k in tree.query(geo.Point(coords[idx]), predicate="within")):
                continue
            km = 12742 * math.asin(chord/2)
            suffix = " " + direction(coords[idx], point) if km >= 1 else ""
            record.update(locality=city, geoname=gid, km=round(km, 1), name=f"{city} · {terrain}{suffix}")
            break
        names[pid] = record
    duplicates = Counter(n["name"] for n in names.values())
    for p in plots:
        n = names[str(p["id"])]
        if duplicates[n["name"]] > 1:
            lon, lat = p["lon"], p["lat"]
            n["name"] += f" ({abs(lat):.2f}°{'N' if lat >= 0 else 'S'}, {abs(lon):.2f}°{'E' if lon >= 0 else 'O'})"
    assert len(set(n["name"] for n in names.values())) == len(plots)
    return names


def build(source):
    world = historical("monde.json")
    names_v1 = historical("noms.json")
    table = historical("continents.json")
    masks = continents(source / "continents.geojson")
    samples = candidates(json.loads((ROOT / "empire/data/biome_map.json").read_bytes()), masks)
    # Retain only points for which the subdivision can be identified unambiguously on land.
    admin, areas = administrative_areas(source / "admin.zip")
    regions = world["regions"]
    centers = xyz([(r["lon"], r["lat"]) for r in regions])
    region_codes = np.array([table["by_id"][r["plots"][0]["id"]-1] for r in regions])
    plots = sorted((p for r in regions for p in r["plots"]), key=lambda p: p["id"])
    published = historical("monde.json", V1 + "^")
    old_regions = {p["id"]: r["id"] for r in published["regions"] for p in r["plots"]}
    legacy = {p["id"]: [old_regions[p["id"]], r["id"], p["lon"], p["lat"], names_v1[str(p["id"])]["name"]]
              for r in regions for p in r["plots"]}
    for r in regions:
        r["plots"] = []
    shapes, report = {}, {}
    for code, (points, biomes) in sorted(samples.items()):
        print(f"Continent {code}", flush=True)
        matched = np.unique(admin.query(geo.points(points), predicate="within")[0])
        points, biomes = points[matched], biomes[matched]
        members = [p for p in plots if table["by_id"][p["id"]-1] == code]
        anchors = [p for p in members if p["id"] in PINNED]
        fixed = np.array([(p.get("displayLon", p["lon"]), p.get("displayLat", p["lat"])) for p in anchors]).reshape(-1, 2)
        indices = spread(points, fixed, len(members))
        sites = points[indices]
        moving = [p for p in members if p["id"] not in PINNED]
        costs = distance.cdist(xyz([(p["lon"], p["lat"]) for p in moving]), xyz(sites), "sqeuclidean")
        # Prefer similar ground for existing farms while keeping each identifier near its former site.
        costs += 0.04 * (np.array([p["biome"] for p in moving])[:, None] != biomes[indices])
        _, assigned = linear_sum_assignment(costs)
        positions = np.vstack((fixed, sites[assigned]))
        for p, idx in zip(moving, np.array(indices)[assigned]):
            p["biome"] = int(biomes[idx])
        regional = np.flatnonzero(region_codes == code)
        nearest = cKDTree(centers[regional]).query(xyz(positions))[1]
        for p, pos, ri, path in zip(anchors + moving, positions, nearest, parcel_paths(positions, masks[code]), strict=True):
            p.pop("displayLon", None)
            p.pop("displayLat", None)
            p["lon"], p["lat"] = map(float, pos)
            regions[regional[ri]]["plots"].append(p)
            shapes[str(p["id"])] = path
        before = [(legacy[p["id"]][2], legacy[p["id"]][3]) for p in members]
        for label, coords in [("before", before), ("after", positions)]:
            d = cKDTree(xyz(coords)).query(xyz(points))[0]
            report.setdefault(table["labels"][code], {})[label+"_max_km"] = round(12742*np.arcsin(d.max()/2))
    for r in regions:
        items = sorted(r["plots"], key=lambda p: p["id"])
        xy = np.array([(p["lon"], p["lat"]) for p in items])
        # Anchor the label on a real parcel near the geographic centre.
        vectors = xyz(xy)
        r["lon"], r["lat"] = xy[np.argmax(vectors @ vectors.mean(axis=0))].tolist()
        r.update(plots=items, count=len(items), bounds=[*xy.min(axis=0), *xy.max(axis=0)],
                 mix=dict(Counter(p["type"] for p in items)),
                 dominantBiomes=[k for k,_ in Counter(p["biome"] for p in items).most_common(3)])
        r["imageBounds"] = r["bounds"]
    names = make_names(plots, source, names_v1, admin, areas)
    table.update(nearest_coast_count=0, source_sha256=hashlib.sha256((source/"continents.geojson").read_bytes()).hexdigest())
    provenance = {"count": len(plots), "coverage": report, "locality": sum("locality" in n for n in names.values()),
                  "sha256": {p: hashlib.sha256((source/p).read_bytes()).hexdigest()
                             for p in ("continents.geojson", "admin.zip", "countries.zip", "cities500.zip")}}
    for name, data in [("monde", world), ("continents", table), ("parcelles", shapes), ("noms", names)]:
        (ATLAS / (name+".json")).write_bytes(compact(data).encode("utf-8"))
    (ATLAS / "provenance_noms.json").write_bytes(
        (json.dumps(provenance, indent=2, ensure_ascii=False) + "\n").encode("utf-8"))
    old = [legacy[p["id"]] for p in plots]
    (ROOT/"server/src/atlas-v1.json.gz").write_bytes(gzip.compress(compact(old).encode("utf-8"), mtime=0))
    print(compact(provenance))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("sources", type=Path)
    build(parser.parse_args().sources)
