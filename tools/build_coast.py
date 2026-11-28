#!/usr/bin/env python3
"""Construit empire/data/coast.json : côtes vectorielles lissées (angles arrondis).

Source : Natural Earth 50m (land, lakes), domaine public.
Étapes : simplification (Douglas-Peucker) puis lissage de Chaikin (2 passes) ; les petits îlots
sont écartés. Coordonnées entières en centièmes de degré : [lon*100, lat*100, ...].
Usage : python3 tools/build_coast.py <dossier_geojson> <sortie.json>
"""
import json
import sys
import numpy as np

LAT_MIN, LAT_MAX = -58.0, 84.0
TOL = 0.04          # tolérance de simplification (degrés)
CHAIKIN = 2
MIN_LAND_AREA = 0.03
MIN_LAKE_AREA = 0.4


def rings_of(geom):
    polys = geom["coordinates"] if geom["type"] == "MultiPolygon" else [geom["coordinates"]]
    for poly in polys:
        yield poly[0], poly[1:]


def area(pts):
    x, y = pts[:, 0], pts[:, 1]
    return abs(0.5 * float(np.dot(x, np.roll(y, -1)) - np.dot(y, np.roll(x, -1))))


def dp(points, tol):
    n = len(points)
    keep = np.zeros(n, bool)
    keep[0] = keep[-1] = True
    stack = [(0, n - 1)]
    while stack:
        a, b = stack.pop()
        if b <= a + 1:
            continue
        p = points[a + 1:b]
        s, e = points[a], points[b]
        d = e - s
        L = np.hypot(d[0], d[1])
        if L == 0:
            dist = np.hypot(p[:, 0] - s[0], p[:, 1] - s[1])
        else:
            dist = np.abs(d[0] * (p[:, 1] - s[1]) - d[1] * (p[:, 0] - s[0])) / L
        i = int(np.argmax(dist))
        if dist[i] > tol:
            k = a + 1 + i
            keep[k] = True
            stack.append((a, k))
            stack.append((k, b))
    return points[keep]


def chaikin(pts, it):
    for _ in range(it):
        nxt = np.roll(pts, -1, axis=0)
        q = 0.75 * pts + 0.25 * nxt
        r = 0.25 * pts + 0.75 * nxt
        out = np.empty((len(pts) * 2, 2))
        out[0::2] = q
        out[1::2] = r
        pts = out
    return pts


def process(ring, min_area):
    pts = np.array(ring, dtype=float)
    if len(pts) > 3 and (pts[0] == pts[-1]).all():
        pts = pts[:-1]
    if len(pts) < 3 or area(pts) < min_area:
        return None
    if pts[:, 1].max() < LAT_MIN + 0.5 or pts[:, 1].min() < LAT_MIN - 2:
        return None  # Antarctique et hors carte
    closed = np.vstack([pts, pts[:1]])
    s = dp(closed, TOL)[:-1]
    if len(s) < 3 or area(s) < min_area:
        return None
    s = chaikin(s, CHAIKIN)
    q = np.round(s * 100.0).astype(int)
    # retire les doublons consécutifs
    keep = np.ones(len(q), bool)
    keep[1:] = (q[1:] != q[:-1]).any(axis=1)
    q = q[keep]
    if len(q) < 3:
        return None
    return q.reshape(-1).tolist()


def main(src, out):
    land, lakes = [], []
    for f in json.load(open(f"{src}/ne_50m_land.geojson"))["features"]:
        for outer, _holes in rings_of(f["geometry"]):
            r = process(outer, MIN_LAND_AREA)
            if r:
                land.append(r)
    for f in json.load(open(f"{src}/ne_50m_lakes.geojson"))["features"]:
        for outer, _holes in rings_of(f["geometry"]):
            r = process(outer, MIN_LAKE_AREA)
            if r:
                lakes.append(r)
    json.dump({"land": land, "lakes": lakes}, open(out, "w"), separators=(",", ":"))
    print("terres", len(land), "points", sum(len(r) // 2 for r in land), "| lacs", len(lakes), "points", sum(len(r) // 2 for r in lakes))


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
