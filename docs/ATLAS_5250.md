# Essayer l’atlas Empire World

Avec Godot 4.7.2, ouvrir le projet de la branche et lancer le jeu en solo. Sous Linux, cette commande réserve un dossier neuf à la partie de démonstration.

```bash
XDG_DATA_HOME="$(mktemp -d)" godot --path . -- --solo
```

L’export de démonstration utilise un nom d’application distinct et une configuration solo. Sur Android, il s’installe sous `fun.empworld.atlaspreview`. Pour exporter sur son poste avec les modèles Godot de la même version, créer un dossier de sortie et lancer l’une de ces commandes.

```bash
python3 tools/build_atlas_preview.py web /tmp/empire-preview/index.html
python3 -m http.server 8000 --bind 127.0.0.1 --directory /tmp/empire-preview
```

Ouvrir ensuite `http://127.0.0.1:8000`. La tâche GitHub Actions « Aperçu jouable de l’atlas » prépare également une archive `EmpireWorld-Atlas-Web` pour la PR. Une fois l’archive décompressée, la deuxième commande suffit en indiquant son dossier.

```bash
python3 tools/build_atlas_preview.py android /tmp/EmpireWorld-Atlas.apk
```

L’option `--android-compatibility` choisit OpenGL ES pour un émulateur dont la surface Vulkan échoue. Elle n’affecte que la copie de démonstration.

## Parcours de la parcelle 570

1. Fonder une société agricole et rechercher « Fonte Boa » ou « 570 ».
2. Ouvrir la fiche en Amazonie puis « Voir la parcelle ». Toucher le nom d’un bâtiment proposé pour en afficher l’aperçu.
3. Acquérir la parcelle, construire un champ de blé, affecter l’employé de départ et commander du blé. Les quatre dessins suivent la commande de la ligne affichée. La livraison apparaît dans l’entrepôt.
4. Toucher le bâtiment pour retrouver ses améliorations. La silhouette change lorsque les travaux sont terminés. La préférence « Réduire les animations » se trouve dans les paramètres.

| Vue | Capture du client Godot |
| --- | --- |
| Vue mondiale, même fenêtre | [Premier rendu de la branche](../captures/atlas-5250/monde-avant.webp) · [Palette réchauffée et océan prolongé](../captures/atlas-5250/monde.webp) |
| Fenêtre panoramique, 1 920 × 650 | [Cadrage mondial et raccord au détroit de Béring](../captures/atlas-5250/panoramique.webp) |
| Cadastre en Amazonie | [Carte et fiche de la 570](../captures/atlas-5250/cadastre.webp) |
| Coupes de sol, de gauche à droite | [Youbou n° 5 · racines, Fonte Boa n° 570 · alluvions, Shasta n° 1 · roche fracturée](../captures/atlas-5250/sols.webp) |
| Ordinateur, 1 440 × 900 | [Champ de blé en production](../captures/atlas-5250/pc.webp) |
| Téléphone, 390 × 844 et 844 × 390 | [Portrait](../captures/atlas-5250/telephone.webp) · [Paysage](../captures/atlas-5250/telephone-large.webp) |

La forêt tropicale utilise la terrasse alluviale (40 unités SVG). La forêt tempérée, la taïga, la savane et la steppe utilisent le sol racinaire (34). Les autres biomes terrestres utilisent le socle fracturé (43). Chaque parcelle reprend le plateau et le premier plan de son biome. Le bâtiment, les cultures et les employés sont dessinés par le jeu.

Pour régénérer uniquement les terrains, lancer `python3 tools/import_atlas_art.py /chemin/du/kit --terrain-only`. Les dessins des coupes et des détails de surface sont dans `tools/illustrations/sols`.

## Parties existantes et multijoueur

Le serveur et le client utilisent la version 2 du registre. Les 5 250 identifiants conservent leur continent. Le placement couvre les terres des 32 régions, et le cadastre et les noms suivent les nouvelles positions. Le nombre de parcelles disponibles par région est recalculé à partir des propriétaires. [Carte avant et après](../captures/atlas-repartition/avant-apres.png)

En solo, les propriétés sont reprises par numéro. La correspondance avec les sauvegardes antérieures au format 4 concerne le monde historique de graine 2026. En multijoueur, la passerelle vérifie d’abord la version de l’atlas du serveur Godot, verrouille le monde dans une transaction puis fait migrer les anciennes lignes reconnues. La comparaison couvre la version publiée et le correctif local des 69 régions de parcelles. Une ligne géographique inconnue provoque l’annulation de la transaction. Le client vérifie la version et l’effectif annoncés par la passerelle avant de reprendre une session.

Les recettes ont utilisé une copie synthétique de sauvegarde et des bases PostgreSQL temporaires. Pour la recette multijoueur, démarrer le service Node et le serveur Godot issus du même commit, puis indiquer leur URL au client avec `-- --server URL`. Le guide du dépôt donne les commandes de démarrage. [Guide multijoueur](MULTIJOUEUR.md)

## Vérifications reproductibles

```bash
godot --headless --editor --import --path .
godot --headless --path . --script res://tools/world_stats.gd
godot --headless --path . --script res://empire/tests/run_atlas_tests.gd
godot --headless --path . --script res://empire/tests/run_solo_reload_tests.gd
godot --headless --path . --script res://empire/tests/run_map_bounds_tests.gd
(cd server && npm ci && GODOT_BIN="$(command -v godot)" npm test)
```

La recette dédiée couvre la géographie, les recherches par nom, région et numéro, l’aperçu, l’achat, les quatre stades d’une commande de 200 blés, le stock et une amélioration effective. Les vérifications de rendu couvrent aussi les dix niveaux, les trois bâtiments d’entreprise, la cheminée en activité, le changement de ligne, l’arrêt hors écran et le mouvement réduit. Les suites existantes exercent les règles économiques, les rangs, les messages privés, les mentions et la reprise de session. Les tests de carte injectent les déplacements souris et un pincement à deux doigts jusqu’au zoom maximal.

Les planches de construction contiennent 69 modèles de dix niveaux. Les dix combinaisons bâtiment–culture possèdent chacune 40 illustrations, une par niveau et stade. Pour régénérer les planches depuis le dossier du kit, utiliser `tools/import_atlas_art.py` (Pillow et librsvg). `tools/bake_atlas_tiles.py` prépare les triangles de remplissage pair-impair avec un compilateur C++ et GLU. Les exports utilisent directement les ressources déjà préparées. [Crédits cartographiques](../empire/atlas/Cartographie.md)
