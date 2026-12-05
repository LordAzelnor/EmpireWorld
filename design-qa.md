# EW-015 · Parcelles sur téléphone en paysage

La maquette interactive `EW-015_Parcelles_Paysage.html` a été parcourue dans Chrome. Les trois JPEG du kit et les captures natives de Godot 4.7.2 ont été comparés à dimensions identiques, à un pixel de capture par pixel de fenêtre.

| État | Référence du kit | Capture Godot | Contrôle visuel |
| --- | --- | --- | --- |
| Terrain libre, 740 × 360 | `EW-015_Parcelle_libre.jpg` | [Mopti](captures/ew-015/terrain-libre-740x360.png) | Le relief tient entre les deux barres. Le cartouche affiche le prix du terrain et le niveau requis. |
| Bâtiment sélectionné, 844 × 390 | `EW-015_Parcelle_achetee.jpg` | [Champ de blé](captures/ew-015/batiment-selectionne-844x390.png) | Le contour doré suit le champ. La bulle « Ouvrir » lui est rattachée et les deux cadenas restent visibles. |
| Entreprise, 844 × 390 | `EW-015_Entreprise.jpg` | [Volet ouvert](captures/ew-015/entreprise-844x390.png) | Le volet occupe la droite. La route, le champ et la rivière gardent leur position à l’arrière-plan. |

Le cadrage du champ et la hauteur du HUD ont été ajustés après la première comparaison. À 740 × 360, les cartes de construction s’empilent dans le volet pour rendre le bouton de construction accessible. Les prix, les lieux et les statistiques proviennent des parcelles jouées.

Dans les deux formats, les essais en émulation ont couvert l’achat avec annulation puis confirmation, la première construction, le passage entre deux bâtiments, les cadenas, le stock et le retour à la sélection. Un glissement laisse le volet fermé. Le test de parcelle sur ordinateur a également réussi à 1 440 × 810 avec la gestion en colonne.

final result: passed

# EW-011 · Chargement du monde

La comparaison avec `maquette-chargement.png` a été faite à 1 672 × 941 pixels. Le logo industriel fourni et la barre occupent la même position que sur la référence. Le halo du globe et le contraste des côtes ont été ajustés après la première capture. La capture utilise deux unités de travail sur trois pour vérifier l’affichage de 67 %. En jeu, la progression tient compte des ressources graphiques chargées, des blocs de géométrie lus et des régions préparées. La carte et son interface sont dessinées sous l’écran avant son retrait. [Rendu sur ordinateur](captures/chargement/ordinateur.png)

À 390 × 844, une astuce tient sur deux lignes et la barre reste fixe. À 844 × 390, Chrome affiche le segment indéterminé sans pourcentage. Avec la réduction des animations activée dans le navigateur, deux captures prises pendant le même message sont identiques et le texte suivant apparaît à l’heure prévue. [Portrait](captures/chargement/portrait.png) · [Paysage Web](captures/chargement/paysage-web.png)

final result: passed

# EW-011 · Sélecteur de continent

Les captures montrent le cartouche à l’ouverture de l’Afrique de l’Est, après le passage en Amérique du Nord et sur l’exemple Europe de la maquette. [Comparaison avec la référence](captures/ew-011/comparaison.webp) · [Recette Godot et Firefox](docs/EW-011.md)

# EW-010 · Bleu d’atelier et navigation entre continents

Branche `ishidav/ew-010-bleu-atelier`. Code testé sur `6d2d6f5df9aa`, avec Godot 4.7.2 et le rendu Compatibility. Le kit EW-009 a été appliqué après vérification sur `0bd981d`, la révision EW-008 qui inclut les paysages et le correctif du classement. EW-010 définit les critères de cette recette.

## Comparaison visuelle

Les quatre références du dossier `references/` du kit EW-009 mesurent 960 × 598 pixels. Pour comparer à taille égale, les quatre écrans du jeu ont aussi été capturés à 960 × 598, puis les deux colonnes ont été réduites à la même échelle. [Plaquette et jeu côte à côte](captures/ew-010/comparaison.webp)

| Vue | Observation | 844 × 390 | 1 280 × 720 |
| --- | --- | --- | --- |
| Monde | La barre garde ses cinq boutons. Le cadre et le texte ambre désignent Monde. Le quadrillage laisse lire les biomes et les pastilles. | [Monde](captures/ew-010/844x390/01-monde.png) | [Monde](captures/ew-010/1280x720/01-monde.png) |
| Marché | Les produits restent en couleur. Le quai occupe le bas de la colonne de stock, sous les lignes et les prix. Les listes défilent en paysage compact. | [Marché](captures/ew-010/844x390/02-marche.png) | [Marché](captures/ew-010/1280x720/02-marche.png) |
| Entreprises | Les onglets encadrent la sélection. L’usine reste sous la fiche d’entreprise et l’accès à l’entrepôt. | [Entreprises](captures/ew-010/844x390/03-entreprises.png) | [Entreprises](captures/ew-010/1280x720/03-entreprises.png) |
| Tchat | Le tiroir à gauche conserve ses portraits, son titre, sa saisie et le fond distinct d’une mention. Une partie de la carte reste accessible sur les deux formats. Les trois messages et les profils proviennent d’une fixture locale. | [Tchat](captures/ew-010/844x390/04-tchat.png) | [Tchat](captures/ew-010/1280x720/04-tchat.png) |

Les illustrations, les icônes de navigation et les pictogrammes proviennent du kit. Les façades partagent des cadres acier, un fond bleu de Prusse et un accent ambre pour les sélections ou le focus. Le relief diminue à l’appui. Les actions indisponibles utilisent une teinte atténuée. La quantité de texte visible varie avec la largeur, notamment dans le Marché et le tchat.

## Parcours vérifiés

- Depuis Monde, toucher une terre en dehors d’une pastille ouvre son continent. Un zoom progressif sur une région donne aussi accès au niveau continental. Toucher directement une pastille régionale ouvre toujours cette région.
- Avec zéro propriété et un filtre de rareté actif, le test parcourt les six continents, revient au premier, inverse le sens et vérifie le titre et la caméra à chaque étape. Il contrôle l’appartenance individuelle des 5 250 parcelles et les régions partagées. [Europe](captures/ew-010/844x390/05-europe.png) · [Océanie après un appui sur la flèche](captures/ew-010/844x390/06-oceanie.png)
- Le test touche rapidement les flèches, glisse sur le titre et pince la carte en Amérique du Sud. Il ouvre l’Amazonie, sélectionne Fonte Boa n° 570, entre dans la parcelle, touche son verger puis « Ouvrir » et revient au Monde. Le filtre reste actif. En 844 × 390, les deux dimensions de la cible de la flèche atteignent 44 pixels, à l’arrondi de rendu près. [Europe sur PC](captures/ew-010/1280x720/05-europe.png) · [Océanie sur PC](captures/ew-010/1280x720/06-oceanie.png)

| Vérification réellement exécutée | Résultat |
| --- | --- |
| `run_blueprint_navigation_tests` | 0 échec aux trois formats. Contrôle du centrage, des entrées tactiles et des états normal, pressé, focus et désactivé sur les boutons de navigation, les onglets Marché et les flèches. |
| `run_ui_tests`, `run_atlas_tests`, `run_tests` | 467 vérifications d’interface, 5 250 parcelles dans 32 régions et 2 057 vérifications de règles réussies. |
| `run_product_decor_tests`, `run_property_panel_tests`, `run_parcel_landscape_tests`, `run_ranking_profiles_tests` | 0 échec en 844 × 390 et 1 280 × 720. Ces parcours couvrent notamment le pointeur Mes parcelles, l’éclair Énergie, les décors et l’ouverture du classement avec des profils de test. |
| `server/test/finance.test.js` | PostgreSQL, passerelle et autorité locaux. Les quatre périodes, le portefeuille et la navigation des onglets passent en 844 × 390, 640 × 320 et 1 440 × 900. |

**Export Web.** Firefox 159 a chargé l’export Firefox local, en 844 × 390 pixels CSS à densité 1. Un toucher sur Marché a ouvert les offres et le stock d’une sauvegarde de recette. Le quai reste visible sous le produit à vendre. La console signale le clavier virtuel indisponible dans cet environnement et un avertissement WebAssembly de dépréciation. Aucune exception JavaScript observée. [Capture Firefox avec stock](captures/ew-010/firefox-marche.png)

Les gestes tactiles ont été simulés dans des fenêtres Godot et Firefox sur Linux. La prise en main sur téléphone physique reste à vérifier.

final result: passed
