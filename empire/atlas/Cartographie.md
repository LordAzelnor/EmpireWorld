# Noms de parcelles

Chaque nom de jeu associe un toponyme réel à un terrain et une direction. Le numéro de parcelle reste son identifiant. Le nom composé est une création pour Empire World.

Le générateur rattache les coordonnées à la subdivision administrative correspondante. Lorsqu’une côte du jeu et la côte du fond géographique diffèrent, il utilise le marqueur terrestre déjà corrigé par l’atlas ou une côte voisine sans ambiguïté entre deux pays. Il vérifie l’appartenance spatiale des localités à la même subdivision et le code du pays. Le seuil de recherche est de 55 km. La direction est l’azimut géographique depuis le repère.

Dans les zones peu habitées, il cherche ensuite un cours d’eau à moins de 8 km dont le point le plus proche appartient à la subdivision, ou un relief, bassin, plateau, désert ou autre région naturelle qui contient effectivement la parcelle. La subdivision fournit le dernier repère. Pour une région étendue, la direction est donnée par rapport au point représentatif de cette région. Une distance, une subdivision ou un repère de latitude et longitude distingue les noms encore identiques. Les 5 250 noms sont rattachés aux identifiants persistants du jeu.

## Données

- Les localités et leurs coordonnées proviennent de GeoNames, extractions cities1000 et cities500 du 30 novembre 2026. La sélection, le rapprochement avec les parcelles et les noms descriptifs sont des adaptations pour le jeu. [GeoNames](https://www.geonames.org/) · [Données](https://www.geonames.org/export/) · [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)
- Les subdivisions, les pays et les formes françaises disponibles proviennent de Natural Earth, cartes culturelles au 1:10 millions, couches Admin 1 et Admin 0 v5.1.1 et Populated Places v5.1.2. La sélection et les rapprochements sont propres à la maquette. [Données culturelles](https://www.naturalearthdata.com/downloads/10m-cultural-vectors/)
- Les cours d’eau et régions naturelles utilisent Natural Earth, couches physiques au 1:10 millions v5.0.0. [Données physiques](https://www.naturalearthdata.com/downloads/10m-physical-vectors/) · [Domaine public](https://www.naturalearthdata.com/about/terms-of-use/)

Les références et les empreintes des données sources figurent dans provenance_noms.json. Les géométries, les noms et la grille utilisés par cette version sont livrés dans le dossier carte.

## Continents des propriétés

Chaque numéro possède un continent dans `continents.json`. Le classement utilise le point affiché dans l’atlas, en longitude et latitude WGS84. Une région ne regroupe que des parcelles d’un même continent : les 69 parcelles qui se trouvaient dans une région d’un autre continent ont été rattachées à la région de leur continent la plus proche (`tools/fix_region_continents.py`, positions et noms inchangés). Parmi les 5 250 points, 17 tombent entre le littoral de l’atlas et celui du fond de référence. Ces points sont rattachés au segment côtier le plus proche. La table livrée avec le jeu fixe les résultats pour tous les clients. Les polygones de référence proviennent de la couche [World Continents d’Esri](https://services.arcgis.com/P3ePLMYs2RVChkJx/arcgis/rest/services/World_Continents/FeatureServer/0).

Pour reconstruire la table avec Python et NumPy depuis la racine du dépôt, utiliser le fond GeoJSON suivant. L’empreinte SHA-256 du téléchargement de référence figure dans `continents.json`.

```sh
curl -fsSL 'https://services.arcgis.com/P3ePLMYs2RVChkJx/arcgis/rest/services/World_Continents/FeatureServer/0/query?where=1%3D1&outFields=CONTINENT&outSR=4326&maxAllowableOffset=0.01&f=geojson' -o /tmp/empire-continents.geojson
python3 tools/build_parcel_continents.py /tmp/empire-continents.geojson
```
