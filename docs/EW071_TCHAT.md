# EW-071 · Tchat fixe Nuit et Or

## Intégration

La scène principale crée un seul `ChatDock` pour la session. En solo ou hors ligne, le bouton est absent. En reconnexion, le bouton fermé reste visible et inactif. Les liens personnels ouvrent le canal privé du même tiroir. Le sélecteur de monde et la connexion restent hors session de jeu.

Le bouton mesure 72 × 50 unités logiques. Sa bulle, son contour, le point de messages non lus et le badge de mention restent dans cette surface. Quand le tiroir est ouvert, la même cible permet de le replier. Les transitions de carte, le zoom, le défilement et l’ouverture du clavier ne déplacent pas l’ancrage à dimensions et zone sûre constantes.

- `chat_dock.gd`, `chat_skin.gd`, `ui_theme.gd` et `main.gd` centrent le bouton dans `safe_rect`. La hauteur entière de la cible est transmise à `row_area`. La marge physique de la découpe est celle du jeu, soit `ceil(4 × pixel_ratio())`, sans seconde marge. La liste des découpes, les marges, la densité et les dimensions sont surveillées indépendamment du changement de vue.
- `night_window.gd`, `night_dialog.gd`, `night_popup.gd`, `hud.gd`, `plot_sheet.gd` et `world_map_view.gd` dégagent la place du bouton et des commandes voisines. Les raccourcis des rayons dans `night_kit.gd` peuvent passer à la ligne sur téléphone pour garder leur cible tactile.
- Le tchat est sur la couche 43. Les confirmations `NightDialog` ont priorité, y compris les actions de blocage et de signalement. Pendant la confirmation, la languette reste visible sous le voile et inactive. Les gestionnaires de clic extérieur de la recherche et des fenêtres ignorent les gestes du tchat. Un voile transparent reçoit les clics hors du tiroir ouvert. Retour et Échap replient le tchat avant de quitter la page, y compris depuis un MP. La flèche de la conversation ramène à la liste des MP.

## Recette locale

Windows, Godot 4.7.2, rendu OpenGL en mode de compatibilité. Les vues sont celles du jeu. L’autorité de partie est locale et `session_chat_fixture.gd` simule uniquement le transport de messagerie. Les petits formats utilisent les contrôles mobiles et des événements tactiles Godot. Aucune connexion au monde réel, aucun téléphone physique et aucun échange de messages avec un serveur distant pendant cette recette.

Mesures en pixels de fenêtre, arrondies au pixel. Les 21 vues ont chacune été mesurées avant ouverture, tiroir ouvert et après fermeture. Les 270 relevés incluent aussi les badges, le zoom, le défilement et le clavier simulé. La tolérance de 1 px est respectée pour chaque format, sans échec.

| Format | x | y | Largeur | Hauteur | Relevés |
| --- | ---: | ---: | ---: | ---: | ---: |
| 1920 × 1080 | 0 | 515 | 72 | 50 | 67 |
| 1366 × 768 | 0 | 359 | 72 | 50 | 67 |
| 844 × 390 | 0 | 170 | 72 | 50 | 68 |
| 740 × 360 | 0 | 155 | 72 | 50 | 68 |

Les vues parcourues comprennent le globe, le continent, les filtres, la fiche de carte, les parcelles, les employés, les stocks, le marché, les enchères, les contrats, la finance, le social, la boutique, le profil, les paramètres, le bourg, la fiche du bâtiment, la production, l’équipe, le catalogue et la visite. La recette vérifie aussi la conservation des brouillons, de la position de lecture et de la vue sous-jacente, la saisie avec clavier simulé, l’absence de clic traversant et la priorité de la confirmation.

`run_mobile_edges_tests.gd` vérifie les découpes et les marges système. À 740 × 360, le poinçon centré à gauche va de x = 6 à x = 30. La cible commence à x = 34. Après rotation à droite sans redimensionnement, elle revient à x = 0 et reste à y = 155. Aucun recouvrement avec les découpes élargies. Les deux écrans du Galaxy Z Fold6 ont été simulés dans la même exécution sans affichage, avec des densités de test de 2,75 à 2376 × 968 puis de 2,5 à 2160 × 1856. Les valeurs de découpe et de densité ne proviennent pas de mesures sur appareil.

Une APK de recette isolée avec Godot 4.7.2 et le rendu de compatibilité a également été exécutée dans un émulateur Android 14 x86_64. Le lanceur de test charge les mêmes suites dans un nœud de démarrage. Aucun accès au serveur public. Les commandes tactiles sont injectées dans Godot. Le mode de prévisualisation est désactivé sur Android pour lire les vraies coordonnées fournies par le système invité.

L’émulateur déclare une découpe en bas à gauche, de 119 × 119 à 740 × 360 et de 136 × 136 à 844 × 390. Elle épargne le centre. La cible reste donc à x = 0 avec y = 155 ou 170. Les 68 mesures et les 21 vues sont conformes pour chaque taille. La pile Monde / Serveur utilise également la zone libre à sa hauteur pour dégager le filtre et la fiche de carte. L’essai initial avec le retrait latéral appliqué à toute la hauteur recouvrait le sélecteur. Le test vérifie maintenant aussi la séparation du serveur et du filtre.

Autres suites réussies en local avec le pilote sans affichage, sans échec de scénario.

| Suite | Contrôle |
| --- | --- |
| `run_ui_tests` | 519 vérifications, notamment les modales, le zoom, la molette, les MP et les mentions |
| `run_blocks_tests` | Fermeture du menu de message et blocage |
| `run_blueprint_navigation_tests`, `run_minibase_tests` | Navigation à 844 × 390 |
| `run_interface_v2_tests` | Retour à la parcelle à 740 × 360 |
| `run_parcel_mobile_tests` | 740 × 360 et 844 × 390 |
| `run_night_tests` | 740 × 360 et 1366 × 768, y compris les cibles de vente |

## Reproduire les relevés

Utiliser un profil Godot de test isolé et un projet déjà importé. Remplacer les dimensions pour reproduire les quatre formats.

```sh
godot --rendering-method gl_compatibility --resolution 740x360 --path . --script res://empire/tests/run_session_chat_tests.gd -- --viewport 740x360 --capture-dir ../EW-071-validation/chat/740x360
godot --rendering-method gl_compatibility --resolution 740x360 --path . --script res://empire/tests/run_mobile_edges_tests.gd -- --viewport 740x360 --capture-dir ../EW-071-validation/chat/740x360-bords
godot --headless --path . --script res://empire/tests/run_mobile_edges_tests.gd -- --viewport 844x390 --fold
```

Chaque dossier de format contient `mesures.json` et 19 captures. Dans `740x360-bords/Camera-tchat.png`, le cercle noir simule la caméra, le contour rouge délimite la zone protégée et le cyan délimite la cible réelle. Ces repères sont exclusivement dessinés par le test.

## Retour arrière

Ce lot modifie le client et ses tests. Il ne modifie ni le stockage ni le protocole de messagerie. Pour le retirer indépendamment de la démolition, inverser uniquement le commit du tchat avec `git revert <commit-tchat>` dans une branche de validation. Contrôler les portions communes de `main.gd`, `parcel_view.gd` et `plot_sheet.gd`, puis rejouer les suites d’interface et de démolition avant tout nouvel export. Aucune migration à annuler pour le tchat.
