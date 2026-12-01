"""Rebake the supplied EmpireWorld kit as level sheets (librsvg + Pillow)."""
import argparse
from concurrent.futures import ThreadPoolExecutor
from io import BytesIO
import json
from pathlib import Path
import shutil
import subprocess
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "empire/atlas"
W, H = 384, 288


def render(path, width):
    svg = subprocess.run(["rsvg-convert", "-w", str(width), str(path)], capture_output=True, check=True)
    return Image.open(BytesIO(svg.stdout)).convert("RGBA")


def bake(job):
    path, files, columns = job
    sheet = Image.new("RGBA", (W * columns, H * ((len(files) + columns - 1) // columns)))
    for i, file in enumerate(files):
        sheet.paste(render(file, W), (i % columns * W, i // columns * H))
    sheet.save(path, lossless=True, method=3)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("kit", type=Path)
    kit = parser.parse_args().kit
    parcels = kit / "parcelles"
    for folder in ("terrain", "buildings", "crops"):
        (OUT / folder).mkdir(parents=True, exist_ok=True)
    manifest = json.loads((parcels / "manifest.json").read_text())
    recipes = json.loads((parcels / "productions.json").read_text())["batiments"]
    jobs = []
    for model in manifest["models"]:
        if model["sector"] == "cultures":
            continue
        levels = sorted((f for f in manifest["files"] if f["id"] == model["id"]), key=lambda f: f["level"])
        jobs.append((OUT / "buildings" / (model["id"] + ".webp"), [parcels / f["path"] for f in levels], 5))
    for building, products in recipes.items():
        for product, levels in products.items():
            files = [parcels / asset for level in range(1, 11) for asset in levels[str(level)]]
            jobs.append((OUT / "crops" / (building + "-" + product + ".webp"), files, 4))
    with ThreadPoolExecutor(max_workers=4) as pool:
        list(pool.map(bake, jobs))
    for biome, layers in json.loads((parcels / "terrains.json").read_text())["biomes"].items():
        for key in ("sol", "premier_plan"):
            render(parcels / layers[key], 1000).save(OUT / "terrain" / (biome + "-" + key + ".webp"), lossless=True)
    for name in ("monde.json", "noms.json", "parcelles.json", "tuiles.json", "monde.webp"):
        shutil.copyfile(kit / "carte" / name, OUT / name)
    for name in ("ancrages.json", "marche.svg"):
        shutil.copyfile(kit / "animations" / name, OUT / name)
    for folder in ("navigation", "pictogrammes"):
        (OUT / folder).mkdir(exist_ok=True)
    for file in (kit / "interface/navigation").glob("*.webp"):
        shutil.copyfile(file, OUT / "navigation" / file.name)
    icons = "map building pin coin people chart trophy mail gear clock lock x left home plus minus leaf pick market chat".split()
    for icon in icons:
        svg = (kit / "interface/pictogrammes" / (icon + ".svg")).read_text()
        (OUT / "pictogrammes" / (icon + ".svg")).write_text(svg.replace('viewBox=', 'width="96" height="96" viewBox=', 1).replace("#243f35", "#e4d3a9"))
    for name in ("Cartographie.md", "provenance_noms.json"):
        shutil.copyfile(kit / "credits" / name, OUT / name)


if __name__ == "__main__":
    main()
