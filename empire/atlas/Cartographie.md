# Géographie des parcelles

L’atlas v2 répartit 5 250 numéros persistants sur les terres des six continents jouables. Chaque numéro conserve son continent, sa rareté et ses activités. Les exploitations de référence de Shasta (1), Youbou (5) et Fonte Boa (570) gardent leur point cartographique et leur nom. [Comparaison des deux atlas](../../captures/atlas-repartition/avant-apres.png)

## Placement et cadastre

Le générateur croise les polygones continentaux Esri avec les terres et les lacs dessinés par le jeu. Il échantillonne les centres terrestres de la grille de biomes au quart de degré et retient les points situés dans une subdivision administrative. Pour chaque continent, il place successivement un point dans la zone la moins desservie, puis rapproche les points du centre de leur zone en pondérant les surfaces par la latitude. Chaque parcelle rejoint la région de jeu dont le repère est le plus proche sur son continent. Les chiffres de couverture avant et après figurent dans `provenance_noms.json` et portent sur cette grille. Les très petites îles peuvent se trouver entre deux points de la grille.

Le contour sélectionnable provient d’une cellule de Voronoï découpée aux limites des terres du continent, lacs exclus. La construction tient compte des voisins de l’autre côté du méridien 180°. La position du marqueur, le biome, la recherche et le cadastre utilisent les mêmes coordonnées.

## Noms

Le toponyme vient d’une localité GeoNames à 55 km au plus, située dans le même pays et la même subdivision que la parcelle, ou du nom de la subdivision Natural Earth. Le nom de jeu ajoute le terrain et sa direction géographique depuis le repère. Les coordonnées distinguent les homonymes restants. Les noms français des subdivisions et pays sont privilégiés lorsqu’ils sont disponibles. GeoNames est utilisé sous licence [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). [Données GeoNames](https://www.geonames.org/) · [Données Natural Earth](https://www.naturalearthdata.com/downloads/10m-cultural-vectors/)

## Reconstruction

Depuis une copie Git incluant le commit `f8d6066` et son parent, installer NumPy, SciPy 1.16.3, Shapely 2.1.2 (GEOS 3.12 ou ultérieur) et PyShp 2.3.1. Réunir ces quatre fichiers dans un dossier de sources. Les empreintes SHA-256 de l’édition utilisée sont dans `provenance_noms.json`. Le téléchargement GeoNames évolue au fil du temps.

- `continents.geojson` — [polygones Esri World Continents](https://services.arcgis.com/P3ePLMYs2RVChkJx/arcgis/rest/services/World_Continents/FeatureServer/0/query?where=1%3D1&outFields=CONTINENT&outSR=4326&maxAllowableOffset=0.01&f=geojson).
- `admin.zip` — [subdivisions Natural Earth](https://naturalearth.s3.amazonaws.com/10m_cultural/ne_10m_admin_1_states_provinces.zip).
- `countries.zip` — [pays Natural Earth](https://naturalearth.s3.amazonaws.com/10m_cultural/ne_10m_admin_0_countries.zip).
- `cities500.zip` — [localités GeoNames](https://download.geonames.org/export/dump/cities500.zip).

```sh
python tools/redistribute_atlas.py /chemin/vers/sources
godot --headless --path . --script res://empire/tests/run_atlas_tests.gd
```

La commande régénère également le registre v1 utilisé pour migrer les deux versions antérieures connues. PostgreSQL reconnaît les anciennes coordonnées, le nom et la région de chaque numéro avant de mettre à jour sa géographie dans une transaction.
