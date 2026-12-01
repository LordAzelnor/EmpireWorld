"""Bake canonical tile fills; coordinates are thousandths of a degree local to each tile."""
import ctypes as c
import json
from pathlib import Path
import struct
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "empire/atlas"
u32 = struct.Struct("<I").pack
vertex = struct.Struct("<HH").pack
Emit = c.CFUNCTYPE(None, c.c_double, c.c_double)


def bake(tess):
    tiles = json.loads((OUT / "tuiles.json").read_text())
    index, data = {}, bytearray()
    for key, entry in tiles["tiles"].items():
        col, row = map(int, key.split(","))
        body = bytearray()
        layers = [(12, entry.get("land", [])), *entry.get("biomes", {}).items(), (13, entry.get("lakes", []))]
        for layer, rings in layers:
            if not rings:
                continue
            points = [n for ring in rings for n in ring]
            sizes = [len(r) // 2 for r in rings]
            buf = bytearray()

            def emit(x, y):
                buf.extend(vertex(round(x) - col * 8000, round(y) - row * 8000))

            error = tess((c.c_int * len(points))(*points), (c.c_int * len(sizes))(*sizes), len(rings), Emit(emit))
            if error or len(buf) % 12:
                raise ValueError((key, layer, error))
            body.extend(bytes([int(layer)]) + u32(len(buf) // 4) + buf)
        index[key] = [len(data), len(body)]
        data.extend(body)
    (OUT / "fills.bin").write_bytes(data)
    (OUT / "fills.json").write_text(json.dumps(index, separators=(",", ":")))


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as tmp:
        lib = Path(tmp) / "tess.so"
        subprocess.run(["c++", "-shared", "-fPIC", "-O2", str(ROOT / "tools/atlas_tessellate.cpp"), "-lGLU", "-o", str(lib)], check=True)
        bake(c.CDLL(str(lib)).tessellate)
