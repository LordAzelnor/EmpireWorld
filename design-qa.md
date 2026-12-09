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

## EW-026 · Profil, recherche et compteurs

En 1 859 × 846, le bandeau du jeu reprend les trois blocs de la maquette. Le profil utilise les dimensions de la version précédant EW-025 pour l’avatar, le pseudo et la deuxième ligne avec le niveau et la jauge d’XP. La loupe dispose de son propre bouton. Le fond bleu nuit commence au compteur d’énergie et s’étend jusqu’aux paramètres. Le filtre reste centré sur la carte. [Capture sur ordinateur](captures/ew-026/bandeau-1859x846.png) · [Capture en paysage à 740 × 360](captures/ew-026/bandeau-740x360.png)

À 568 × 320, la première version repoussait les paramètres au bord de l’écran avec deux soldes longs. L’espacement des chiffres a été réduit sur les petits écrans. Les montants de 1 234 567 890,12 ducats et 123 456 789 pièces premium restent entièrement lisibles et le bouton Paramètres répond au toucher. La recherche affiche les suggestions puis les résultats en gardant les trois blocs à leur position. [Soldes longs à 568 × 320](captures/ew-026/grands-soldes-568x320.png) · [Recherche à 740 × 360](captures/ew-026/recherche-740x360.png)

| Vérification | Résultat |
| --- | --- |
| `run_status_bar_tests` | 0 échec à 568 × 320, 640 × 360, 740 × 360, 844 × 390 et 1 859 × 846. La simulation Android à 2 400 × 1 080 et 480 dpi passe également. |
| `run_ui_tests` | 488 vérifications d’interface réussies à chaque exécution, sur ordinateur et en paysage mobile. |
| `run_parcel_mobile_tests` et `run_continent_selector_tests` | 0 échec, respectivement à 740 × 360 et 844 × 390. |

Les captures proviennent de fenêtres du client Godot 4.7.2 sous Windows. Les entrées tactiles et la densité Android ont été simulées. Les exécutions sans fenêtre ont signalé un problème de lecture du magasin de certificats Windows et ont terminé leurs vérifications.

Les changements portent sur [le HUD](empire/ui/hud.gd), [la recherche](empire/ui/search_bar.gd) et [les tests du bandeau](empire/tests/run_status_bar_tests.gd).

final result: passed

## EW-027 · Boutique premium

La maquette de 1 857 × 847 a été comparée côte à côte avec le client Godot à la même résolution, sur l’onglet Packs. Les trois illustrations, les filets et l’ornement proviennent de la maquette. Les onglets, les quantités, les monnaies et les prix sont des contrôles Godot. Le jeu conserve sa carte interactive autour du panneau. [Boutique sur ordinateur](captures/ew-027/boutique-1857x847.png)

La première comparaison a révélé une pièce superposée au prix de l’Atelier, une croix décentrée et des illustrations de hauteurs différentes. La version corrigée centre la croix, sépare le pictogramme du montant et aligne les illustrations et les prix. À 568 × 320, la première disposition laissait moins de 45 pixels de hauteur aux images. Les récompenses du pack occupent désormais deux lignes et les cartes défilent au toucher. Le test vérifie que le glissement dévoile les autres offres sans déclencher d’achat. [Paysage à 740 × 360](captures/ew-027/boutique-740x360.png) · [Paysage à 568 × 320](captures/ew-027/boutique-568x320.png) · [Après le glissement](captures/ew-027/boutique-defilee-568x320.png)

| Vérification exécutée | Résultat |
| --- | --- |
| `run_premium_shop_tests` sous Godot 4.7.2 | 0 échec à 568 × 320, 740 × 360, 844 × 390 et 1 857 × 847. Ouverture par les deux accès, cinq filtres, retour aux mêmes coordonnées et au même zoom, confirmation, annulation et refus faute de jetons. [Confirmation d’achat](captures/ew-027/confirmation-740x360.png) |
| Inventaire et sauvegarde solo | De 120 à 30 jetons pour un seul skin, y compris après un double appui. Un pack de recette combinant quatre types de récompenses a également été relu sur disque. Un échec d’écriture et un skin déjà acquis laissent les soldes et l’équipe intacts. |
| `server/test/premium_shop.test.js` | 1 scénario réussi avec le serveur Godot, la passerelle Node et PostgreSQL. Deux requêtes simultanées avec le même identifiant produisent un seul achat. Après redémarrage, le compte retrouve 30 jetons et le skin, le second compte garde son propre inventaire. |
| Suites de régression | `run_tests` 2 071 vérifications, `run_multi_tests` 154 et `run_ui_tests` 488. Le test du bandeau et du portefeuille passe également. |

Les captures proviennent du client natif sous Windows avec entrées tactiles simulées. Les offres en euros affichent « Bientôt disponible ». Le dépôt ne contient pas de prestataire de paiement intégré.

**Fichiers concernés**

- [Catalogue des offres](empire/data/boutique.json) et [chargement des règles](empire/core/data/ruleset.gd).
- [Fenêtre de boutique](empire/ui/premium_shop.gd), [ressources graphiques](empire/atlas/boutique/), [panneau commun](empire/ui/info_panel.gd) et [raccordement au jeu](main.gd).
- [État privé du joueur](empire/core/game/game_state.gd) et [commande d’achat et sauvegarde](empire/net/authority/local_authority.gd).
- [Tests de boutique Godot](empire/tests/run_premium_shop_tests.gd), [tests du bandeau](empire/tests/run_status_bar_tests.gd), [suite d’interface](empire/tests/run_ui_tests.gd) et [test multijoueur PostgreSQL](server/test/premium_shop.test.js).

final result: passed

## EW-028 · Boutique et accélérations

La boutique propose neuf variantes de recrutement et trois échanges de ducats. Pour chaque recrue, la confirmation affiche la probabilité de chaque rang à partir des poids du catalogue des employés. Un achat qui dépasserait la capacité de l’effectif est refusé en entier. [Boutique sur ordinateur](captures/ew-028/recrutement-1280x720.png) · [Boutique en paysage](captures/ew-028/recrutement-740x360.png) · [Probabilités avant achat](captures/ew-028/probabilites-740x360.png)

Le devis d’accélération utilise la durée du tick actif. Un jeton paie jusqu’à cinq minutes réelles de gain. La simulation vérifie la place en entrepôt, les intrants, l’énergie et le travail déjà payé sur la ligne sélectionnée. L’autorité recalcule le devis à la confirmation. [Devis en paysage](captures/ew-028/acceleration-740x360.png)

| Contrôle exécuté | Résultat |
| --- | --- |
| `run_premium_transactions_tests` | 144 vérifications réussies. Les neuf variantes et leurs poids, 9 000 tirages à graine fixe, les pools invalides, la limite d’effectif, les centimes, le refus de paiement, la conservation de l’ancien skin et la reprise après sauvegarde sont couverts. |
| Chantiers et production dans la même suite | 15, 23 et 60 minutes coûtent respectivement 3, 5 et 12 jetons. Un entrepôt avec deux places limite la livraison à deux unités. Une commande de boulangerie accélérée consomme la même farine et la même énergie que la commande de référence. Une tâche déjà terminée ou remplacée échoue avant le débit. |
| `run_premium_shop_tests` | Aucun échec à 568 × 320, 740 × 360, 844 × 390 et 1 280 × 720 dans le client Godot natif sous Windows. Les entrées tactiles sont simulées en paysage. Le parcours ouvre les cinq onglets, consulte les probabilités, recrute, rejoint l’effectif, convertit des ducats et accélère depuis les fiches du chantier et de production. |
| `server/test/premium_shop.test.js` | Scénario réussi avec deux comptes, le serveur Godot, Node et PostgreSQL. Deux requêtes identiques simultanées produisent un seul débit. Après redémarrage, le compte retrouve les trois mêmes recrues, le stock de jetons, les ducats et le siège amélioré. |
| Suites de régression | `run_tests` 2 071 vérifications réussies, `run_multi_tests` 154, `run_ui_tests` 488. `run_status_bar_tests` termine avec zéro échec. |

Les montants en euros du catalogue sont des exemples affichés dans les builds de test. L’activation des paiements demande des produits validés chez le prestataire, l’affichage de ses prix et la vérification des achats côté serveur avant le crédit de jetons.

### Fichiers EW-028

- Catalogue et règles partagées — [boutique.json](empire/data/boutique.json), [ruleset.gd](empire/core/data/ruleset.gd), [employee_rules.gd](empire/core/game/employee_rules.gd) et [game_state.gd](empire/core/game/game_state.gd).
- Transactions, reprise et horloge — [local_authority.gd](empire/net/authority/local_authority.gd), [remote_authority.gd](empire/net/authority/remote_authority.gd), [world_host.gd](empire/server/world_host.gd), [authority.gd](empire/services/authority.gd) et [game_clock.gd](empire/services/game_clock.gd).
- Interface — [premium_shop.gd](empire/ui/premium_shop.gd), [parcel_view.gd](empire/ui/parcel_view.gd) et [main.gd](main.gd).
- Tests et captures — [suite de transactions et son UID Godot](empire/tests/run_premium_transactions_tests.gd), [parcours de boutique](empire/tests/run_premium_shop_tests.gd), [test serveur](server/test/premium_shop.test.js) et [captures EW-028](captures/ew-028).
