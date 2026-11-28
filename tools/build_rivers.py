#!/usr/bin/env python3
"""Construit empire/data/rivers.json : fleuves vectoriels lissés.

Source : Natural Earth 50m rivers_lake_centerlines (domaine public). Seuls les fleuves sont gardés.
Sortie : {"rivers": [{"rank": 1..6, "name": "...", "pts": [lon*100, lat*100, ...]}]}  (rank 1 = plus grand)
Usage : python3 tools/build_rivers.py <rivers.geojson> <sortie.json>
"""
import json
import sys
import numpy as np

TOL = 0.03
CHAIKIN = 2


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
        dist = np.hypot(p[:, 0] - s[0], p[:, 1] - s[1]) if L == 0 else np.abs(d[0] * (p[:, 1] - s[1]) - d[1] * (p[:, 0] - s[0])) / L
        i = int(np.argmax(dist))
        if dist[i] > tol:
            k = a + 1 + i
            keep[k] = True
            stack += [(a, k), (k, b)]
    return points[keep]


def chaikin(p, n):
    for _ in range(n):
        if len(p) < 3:
            break
        q = [p[0]]
        for i in range(len(p) - 1):
            a, b = p[i], p[i + 1]
            q.append(0.75 * a + 0.25 * b)
            q.append(0.25 * a + 0.75 * b)
        q.append(p[-1])
        p = np.array(q)
    return p


def main():
    d = json.load(open(sys.argv[1], encoding="utf-8"))
    out = []
    for f in d["features"]:
        pr = f["properties"]
        if pr.get("featurecla") != "River":
            continue
        for line in f["geometry"]["coordinates"]:
            pts = np.array(line, float)[:, :2]
            if len(pts) < 2:
                continue
            pts = dp(pts, TOL)
            pts = chaikin(pts, CHAIKIN)
            if pts[:, 1].max() < -58 or pts[:, 1].min() > 84:
                continue
            flat = [int(round(v * 100)) for xy in pts for v in xy]
            out.append({"rank": int(pr.get("scalerank", 6)), "name": pr.get("name_en") or pr.get("name") or "", "pts": flat})
    json.dump({"rivers": out}, open(sys.argv[2], "w", encoding="utf-8"), separators=(",", ":"), ensure_ascii=False)
    print(len(out), "tracés")


main()
