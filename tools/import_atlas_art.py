"""Rebake the supplied EmpireWorld kit as level sheets (librsvg + Pillow)."""
import argparse
from concurrent.futures import ThreadPoolExecutor
from io import BytesIO
import json
import re
from pathlib import Path
import shutil
import subprocess
from xml.etree import ElementTree as ET
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "empire/atlas"
W, H = 384, 288
SOIL_STYLE = {
    "taiga": "sol-racinaire", "temperate": "sol-racinaire",
    "savanna": "sol-racinaire", "steppe": "sol-racinaire",
    "rainforest": "terrasse-alluviale",
    "mountain": "socle-fracture", "mediterranean": "socle-fracture",
    "desert": "socle-fracture", "semiarid": "socle-fracture",
    "tundra": "socle-fracture", "ice": "socle-fracture",
}


def render(svg, width):
    png = subprocess.run(["rsvg-convert", "-w", str(width)], input=svg, capture_output=True, check=True)
    return Image.open(BytesIO(png.stdout)).convert("RGBA")


def bake_terrain(parcels):
    svg_tag = "{http://www.w3.org/2000/svg}"
    terrain = OUT / "terrain"
    terrain.mkdir(parents=True, exist_ok=True)
    layers_by_biome = json.loads((parcels / "terrains.json").read_text())["biomes"]
    anchors = {}
    for biome, layers in layers_by_biome.items():
        ground = ET.parse(parcels / layers["sol"]).getroot()
        # Le losange du plateau marque la fin des deux anciennes faces verticales.
        surface = ground.find(f"{svg_tag}path[@d='M400 55L745 224L400 393L55 224Z']")
        if surface is None or ground[0].tag != svg_tag + "defs":
            raise ValueError(f"Plateau isométrique non reconnu pour {biome}")
        style = ROOT / "tools/illustrations/sols" / SOIL_STYLE[biome]
        cut = ET.parse(style / "tranche.svg").getroot()
        details = ET.parse(style / "details_surface.svg").getroot()
        plateau = list(ground).index(surface)
        ground[:] = [ground[0], *cut, *ground[plateau:], *details]
        # Les props de bordure seront dessinés dans le même tri que les bâtiments.
        # Le plateau, les chemins et les petites marques du terrain restent dans le fond.
        foreground = ET.parse(parcels / layers["premier_plan"]).getroot()
        points = []
        for layer in (ground, foreground):
            for prop in list(layer):
                anchor = re.match(r"translate\(([-.\d]+) ([-.\d]+)\)scale\(", prop.get("transform", ""))
                if prop.tag == svg_tag + "g" and anchor:
                    points.append([float(anchor[1]), float(anchor[2])])
                    layer.remove(prop)
        # Reprendre les ancrages d'origine les plus proches des trois zones dégagées.
        anchors[biome] = [min(points, key=lambda p: (p[0]-x)**2 + (p[1]-y)**2)
                          for x, y in [(416, 88), (320, 114), (598, 230)]]
        render(ET.tostring(ground), 1000).save(terrain / (biome + "-sol.webp"), lossless=True)
        render(ET.tostring(foreground), 1000).save(terrain / (biome + "-premier_plan.webp"), lossless=True)

    (OUT / "ancrages_decors.json").write_text(json.dumps(anchors, indent=2) + "\n")


def bake(job):
    path, files, columns = job
    sheet = Image.new("RGBA", (W * columns, H * ((len(files) + columns - 1) // columns)))
    for i, file in enumerate(files):
        sheet.paste(render(file.read_bytes(), W), (i % columns * W, i // columns * H))
    sheet.save(path, lossless=True, method=3)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("kit", type=Path)
    parser.add_argument("--terrain-only", action="store_true", help="Rebuild only the terrain and foreground layers")
    args = parser.parse_args()
    kit = args.kit
    parcels = kit / "parcelles"
    bake_terrain(parcels)
    if args.terrain_only:
        return
    for folder in ("buildings", "crops"):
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
