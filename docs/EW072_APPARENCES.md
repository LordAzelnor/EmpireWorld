# EW-072 · Apparences et décors

Base locale `ew-072` sur `6ff371c`, Godot 4.7.2. Aucun accès à un monde distant.

## Parcours et portée

- Dans le bourg, toucher le titre de la parcelle, puis **Apparence**. L’entrée **Skins** de la liste des parcelles ouvre la même fenêtre. Dans **Boutique → Skins**, toucher l’illustration pour prévisualiser une offre avant l’achat.
- Les flèches changent la parcelle cible. L’aperçu en lecture seule reprend ses constructions et le niveau du terrain. **Appliquer à cette parcelle** ne modifie que la parcelle affichée. **Appliquer à mes N parcelles** énumère la portée avant une deuxième confirmation. Un changement de propriétés ou de choix rend l’ancienne demande caduque. Les nouvelles acquisitions restent en Original.
- L’achat en jetons ajoute le droit existant au profil. Le reçu permet d’ouvrir l’aperçu. Le choix reste gratuit, y compris si l’offre disparaît de la boutique. Le retour depuis un aperçu abandonne le choix non confirmé.
- **Améliorer** affiche le palier suivant du terrain à côté des informations existantes sur la productivité, la durée, le prix et les déblocages. Les niveaux des bâtiments sont maintenus.

## Cause et données

Dans le build 209, `skins.json` n’autorisait que `temperate`. Le rendu écartait les autres biomes et `ChooseSkin` modifiait un seul champ global. Le serveur publiait alors ce choix pour tous les titres, même ceux d’un autre climat. Le niveau du terrain n’entrait pas dans la sélection des calques.

La version 1 de `appearance_schema` est une migration JSON lors du chargement. Elle s’applique aux sauvegardes solo et aux lignes `holdings.extra` via `GameState` et `HoldingCodec`. Aucun changement de tables SQL. La collection privée reste dans `owned_skins`. Le champ `parcel_development[pid].skin` est local au propriétaire et disparaît avec son titre. Une clé vide est le choix explicite Original. Un ancien choix `society.parcel_skin` est affecté aux seuls terrains déjà détenus sans choix individuel, puis retiré. Un profil dont les droits sont absents conserve les demandes sur chaque titre et attend le rétablissement de la collection avant de les publier ou d’accepter une nouvelle pose. Les titres acquis ou transférés utilisent les règles existantes de création d’un terrain vierge.

Le serveur reçoit la cible, son époque et le choix précédent, ou l’empreinte de la liste triée des titres avec leurs époques et leurs choix. Le devis est revérifié avant la sauvegarde. Une requête ancienne sans cible est refusée. Le reçu solo est atomique avec les choix. En ligne, les commandes et les données de l’hôte suivent la transaction de la passerelle. Seul l’identifiant du skin affiché est visible en visite. Les titres modifiés déclenchent `ParcelDisplayChanged`.

## Géométrie

Les six ancres et la toile de 1 672 × 941 sont communes au manifeste du jeu et au kit. Chaque état additionne au sol un seul décor complet, à partir du niveau 2. Les skins gardent leurs propres chemins. Le niveau 1 ne porte aucun mobilier du kit. Le cache des grands décors est limité à trois entrées, distinct de celui des illustrations. Les miniatures utilisent des textures réduites. La sélection des calques utilise le climat normalisé pour le dessin, sans modifier la spécialité ou le climat économiques.

L’analyse des PNG d’origine a trouvé 432 199 pixels cumulés sur les ellipses réelles de construction, zéro sur les chemins. Les bancs du fond, les massifs latéraux, les deux lampadaires du bas et le feuillage de lisière sont décalés symétriquement. Le test V02 compare l’alpha aux trois chemins natifs, aux six disques et à la zone extérieure du masque de terre intérieure de la V2. Les identifiants de calques de la table du kit sont conservés. Le sprite de la centrale solaire est indépendant du décor.

Pour régénérer les visuels dans des répertoires neufs avec le kit d’origine et comparer les 298 PNG, placer `$kit` sur la racine absolue du kit et `$work` sur un dossier de travail vide.

```powershell
godot --headless --path . --script res://tools/prepare_ew072.gd -- "$kit/02_Ressources/vectoriel" "$work/svg"
godot --headless --path . --script "$kit/02_Ressources/outils/rasteriser.gd" -- "$work/svg" "$work/png"
```

Conserver `centrale_solaire.png` dans `empire/atlas/parcel/`, les autres PNG dans `empire/atlas/parcel/decor/`, leurs imports avec mipmaps et la table `vectoriel/calques.json` dans `empire/data/parcel_decor.json`. Les présélections d’export couvrent les images importées et les JSON du dossier `empire/data`.

## Compatibilité et retour arrière

Avant une future publication, suspendre les écritures et sauvegarder le monde avec toutes ses tables, les profils et les reçus de commande. Pour le solo, copier le fichier complet avant le premier démarrage. Contrôler la restauration sur une copie isolée. Mettre à jour ensemble le serveur Godot, la passerelle et les clients avant d’autoriser les commandes de pose.

En l’absence de nouvelles écritures, revenir aux binaires et aux sauvegardes du même point de contrôle. Si des joueurs ont joué depuis, conserver l’état courant, ses droits, ses soldes et ses reçus. Geler les poses, conserver une sauvegarde de contrôle supplémentaire et isoler les choix par titre avec les époques. Une interface 209 ne sait représenter qu’une seule apparence. Utiliser une version de compatibilité qui conserve les champs EW-072 et refuse les commandes implicites jusqu’au rétablissement du client complet. Ne pas restaurer une sauvegarde antérieure au détriment des transactions postérieures.

## Recette

Tout a été exécuté en local. Les dimensions téléphone reproduisent une fenêtre paysage et les gestes tactiles dans Godot sur Windows. Aucun téléphone physique ni serveur public n’a été utilisé.

| Référence | Vérification effectuée | Résultat |
| --- | --- | --- |
| S01 | Boutique, achat d’Hiver enchanté, prévisualisation de trois terrains de climats différents, équipement du deuxième, retour à la fiche et à Parcelles | Un seul débit, un seul terrain modifié, les trois aperçus conservent leur niveau |
| S02 | Annulation puis application groupée, périmètre modifié, exception Original, reconnexion, visite et ancien reçu | Nouvelle confirmation exigée si les titres changent, l’exception est durable et visible pour le visiteur |
| S03 | Deux commandes d’achat simultanées, refus d’un choix manquant, inconnu ou étranger, panne de sauvegarde, transfert d’un terrain équipé d’une centrale | Un seul achat, aucun transfert des droits ni du stock solaire. La centrale ajoute 100 de capacité chez l’acquéreur |
| S04 | Ancien profil avec choix global, individuel et Original, double lecture, droits manquants puis rétablis, version inconnue | Choix stables, aucune attribution de droit automatique |
| V01 | 11 climats × 5 apparences × 10 niveaux, géométrie des six ancres, texture et calque | 550 états vérifiés. Comparatifs de la forêt tempérée, du désert, du jardin tropical et de la montagne enneigée aux niveaux 1, 4, 6, 9 et 10 |
| V02 | 297 PNG, trois chemins, contour de terre utile, six emplacements calculés par la scène | Zéro intersection avec les masques protégés. Les calques n’interceptent aucune interaction |
| V03 | Terrain partiellement puis entièrement construit, bâtiments hauts de niveau 10, visite, aperçu d’amélioration, changements rapides | 30 changements d’apparence, cache de décor borné à 3. Le contrôle complémentaire de 45 changements conserve au plus 20 illustrations |
| E09 à E11 | Passerelle et hôte réels sur une base PostgreSQL jetable, devis lus par le client Godot | Les refus du marché ne débitent rien. Deux ventes simultanées de 20 avec 25 disponibles n’en vendent que 20. Le redémarrage et le rejeu laissent 5 de solaire. Le deuxième bâtiment est refusé sur le même terrain et autorisé ailleurs au prix de 3 200 ducats |

Pour reproduire, depuis la racine du dépôt avec un profil Godot jetable. Utiliser Node 24, les dépendances de test du serveur et définir `GODOT_BIN` sur Godot 4.7.2 pour les scénarios serveur.

```powershell
$env:APPDATA = Join-Path $env:TEMP ('ew072-apparences-' + [guid]::NewGuid())
godot --headless --path . --script res://empire/tests/run_parcel_skins_tests.gd
godot --headless --path . --script res://empire/tests/run_premium_transactions_tests.gd
godot --headless --path . --script res://empire/tests/run_parcel_decor_masks.gd
godot --path . --resolution 740x360 --script res://empire/tests/run_parcel_visuals_tests.gd -- --viewport 740x360
godot --path . --resolution 740x360 --script res://empire/tests/run_premium_shop_tests.gd -- --viewport 740x360
godot --path . --resolution 740x360 --script res://empire/tests/run_parcel_appearance_ui_tests.gd -- --viewport 740x360
Set-Location server
node --test --test-force-exit --test-concurrency=1 --test-timeout=180000 test/skins.test.js test/solar_market.test.js
```

- Les tests Godot du modèle ont validé 32 contrôles des apparences et 159 contrôles des transactions premium. Node 24.24.0 a validé 5 tests de la boutique et 4 du marché solaire, totaux incluant les tests parents. La mise à jour des visiteurs a été contrôlée par WebSocket. La reprise relance le moteur et la passerelle.
- Les captures locales sont dans `../EW-072-validation/apparences/`. Les dossiers `parcel_appearance_ui_tests`, `premium_shop_tests` et `parcel_visuals_tests` contiennent les parcours réels à 740 × 360 et 1 366 × 768. Le premier couvre aussi 640 × 300, 844 × 390 et 1 920 × 1 080. Le dernier contient les fichiers `comparatif-*` et les visites. Le cadrage conserve le fond du jeu sur les sols Original et le ciel spécifique des skins. Les positions des bancs, lampes et massifs ont été ajustées pour les vraies zones tactiles.
- Les journaux du bac à sable Windows mentionnent l’accès au magasin de certificats. Les essais utilisent exclusivement les connexions locales. Les cas de panne de sauvegarde et de skin inconnu déclenchent volontairement des avertissements. Des avertissements d’ancrage du HUD et de libération des ressources du moteur à la fermeture du script de masque ont également été observés. Les codes de sortie ont été contrôlés.
