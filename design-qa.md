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

## EW-031 · Marché multijoueur

Comparaison visuelle des deux onglets — `final result: passed`.

Le bouton Marché du HUD ouvre les onglets Produits et Employés. La vue utilise les offres, le stock, le personnel et les deux soldes du joueur. Les montants des lots et des achats de dix unités viennent du décompte de `TradeRules.settlement`. Une embauche affiche le prix débité par le jeu. Les employés en formation ou engagés dans une production apparaissent avec le motif de leur indisponibilité.

| Onglet | Capture du client Godot à 844 × 390 | Comparaison avec le HTML du kit |
| --- | --- | --- |
| Produits | [Ouvrir la capture Produits](captures/ew-031/produits.png) | Cadre de 820 × 366, en-tête compact, deux cartes visibles à gauche, deux produits en stock et annonces personnelles à droite. Les identités, les quantités et les commissions viennent de la partie de test. |
| Employés | [Ouvrir la capture Employés](captures/ew-031/employes.png) | Trois portraits visibles, rang près du nom, salaire et compétences sous Détails. Le manager indique le niveau de société requis. Le huitième filtre donne accès aux managers. |

Les deux compositions ont été comparées côte à côte aux rendus HTML à la même résolution. Godot utilise Playfair Display, Poppins, les portraits des employés et les pièces de monnaie du jeu. Les chiffres utilisent la police monospace locale de remplacement de Spline Sans Mono. Les boutons conservent les prix, les quantités et les conditions du jeu, y compris les refus. La capture Employés présente une partie avec deux salariés et 57 offres.

### Vérifications exécutées

| Parcours ou suite | Résultat |
| --- | --- |
| `run_market_layout_tests` dans le client natif Windows | 0 échec à 740 × 360, 844 × 390 et 1280 × 720. Entrée par le HUD, recherche, filtrage, dernière carte de la liste, liste vide, raison sociale longue, montants élevés, détails et fermeture. |
| Transactions de ce parcours | Achat de 10 unités puis du reliquat de 17, contrôle du stock et du débit frais compris, publication de 3 unités, changement de prix du même lot et restitution à expiration. Recrutement, mise en vente et retour du même employé après annulation. Contrôle du signal d’achat avec identifiant public sur 64 bits. |
| `run_product_decor_tests --market-only` à 844 × 390 | 0 échec. Identité des portraits en offre, en stock et dans une annonce, tri, filtre, recherche et achat. |
| `run_tests`, `run_multi_tests`, `run_ui_tests` | 2 071, 154 et 507 vérifications réussies. |
| Node et PostgreSQL | 7 scénarios réussis dans `junior_market`, `concurrency`, `journey`, `isolation` et `client`. Les vérifications couvrent les achats concurrents, le renouvellement des recrues, la reprise après redémarrage et la livraison de blé entre deux sociétés. |

La suite complète `run_product_decor_tests` signale cinq échecs dans son parcours de parcelle à 844 × 390. Ils concernent la sélection et l’ouverture de deux bâtiments, puis la modale de recette. Une copie isolée du commit de départ `3a7b17c` reproduit les cinq mêmes échecs.

La [vue Marché](empire/ui/market_panel.gd) et son [raccordement au jeu](main.gd) portent la refonte. Le [parcours de vérification EW-031](empire/tests/run_market_layout_tests.gd), la [suite d’interface](empire/tests/run_ui_tests.gd) et la [suite des portraits de produits](empire/tests/run_product_decor_tests.gd) couvrent les interactions.

## EW-032 · Entreprises et Employés

Les deux captures proviennent du client Godot natif sous Windows, lancé depuis le HUD avec une partie de test. Chaque onglet a été comparé au rendu du HTML fourni à 844 × 390. Le cadre mesure 820 × 366 à cette résolution. L’en-tête reste fixe pendant le défilement, et chaque onglet retrouve la dernière fiche consultée.

| Onglet | Capture en jeu | Données visibles |
| --- | --- | --- |
| Entreprises | [Entreprises, 844 × 390](captures/ew-032/entreprises.png) | Le champ de blé de la Ferme des Rives produit à 12 % du cycle unitaire. Les trois autres lignes indiquent leurs niveaux réels de déblocage. Le terrain nu et l’entrepôt ont chacun leur accès. |
| Employés | [Employés, 844 × 390](captures/ew-032/employes.png) | L’équipe compte trois salariés. Le champ emploie Marc Lefèvre et Yanis Michel reste libre. Leurs portraits, compétences, rangs, salaires et actions proviennent de la partie. |

Le client utilise les polices locales du Marché. Les vignettes de bâtiments montrent le visuel correspondant à leur niveau et les portraits portent le badge de rareté du jeu. Les trois lignes verrouillées du champ occupent plus de hauteur que l’exemple HTML, qui en illustre une seule.

| Vérification | Résultat |
| --- | --- |
| [Parcours EW-032](empire/tests/run_management_layout_tests.gd) | Aucun échec à 640 × 360, 844 × 390 et 1280 × 720. Toucher simulé sur les deux petits formats, souris sur bureau. |
| Entreprises et Finance | Ouverture depuis le HUD, bâtiment actif, deuxième bâtiment de la même parcelle, terrain nu, entreprise sans bâtiment, stock de l’entreprise ciblée, entrepôt retrouvé depuis la recherche et onglet Évolution. |
| Employés | Filtres métier et Managers, affectation et libération d’un salarié et d’un manager, choix d’une compétence, débit de formation, indisponibilité de Former et Vendre pendant celle-ci, vente et accès au recrutement au marché. |
| Navigation et contenu | Dernière fiche d’une longue liste, noms longs, suspension, état vide de chaque onglet, positions de défilement indépendantes et confirmation de formation contenue dans la fenêtre. |
| Suites Godot | `run_tests` 2 071 vérifications réussies, `run_multi_tests` 154 et `run_ui_tests` 507. |

Comparaison visuelle EW-032 — `final result: passed`.

## EW-033 · Finance → Évolution

Comparaison du client Godot avec la maquette Finance de Stitch et la référence paysage de 832 × 382. Les captures proviennent d’un compte connecté au monde de recette PostgreSQL, après un achat de terrain, une vente et le règlement de salaires.

| Format du client | Capture et résultat |
| --- | --- |
| 844 × 390 | [Évolution sur 5 jours](captures/ew-033/finance-844x390.png). Trois encarts en ligne, onglet souligné et point du 6 décembre sélectionné au toucher. Le dernier solde vaut 9 294,95 ducats et le maximum tracé atteint 9 296,95 ducats. |
| 640 × 320 | [Évolution sur 30 jours](captures/ew-033/finance-640x320.png). Les valeurs passent sous leurs libellés, sur la même rangée que les périodes. La variation affichée est de −705,05 ducats. |
| 1440 × 900 | [Évolution sur 30 jours](captures/ew-033/finance-1440x900.png). La date du 24 novembre est sélectionnée à la souris. Les graduations sont espacées et chaque journée peut être sélectionnée. |

| Contrôle | Résultat |
| --- | --- |
| `server/test/finance.test.js` avec `FINANCE_CAPTURE_DIR` | Test Node réussi. Le client graphique a exécuté `run_finance_tests.gd` aux trois résolutions, avec zéro échec. |
| Indicateurs et sélection | Clôture et portefeuille du compte, variation depuis l’ouverture, maximum des clôtures sur 5, 15, 30 et 90 jours, sélection initiale, date UTC, points voisins et extrémités d’une série de 90 jours. Toucher simulé dans les deux fenêtres mobiles et clic souris sur bureau. |
| Réponses particulières | Réponses de test contrôlées pour le chargement, l’échec puis Réessayer, l’historique vide ou partiel, le point unique sans ouverture, la série plate et le grand montant. Une ouverture supérieure à toutes les clôtures est exclue du point haut. |
| Navigation | Aller-retour par Mes stocks, conservation de la période et du point, ouverture de l’entrepôt depuis la recherche, action de vente et réouverture d’Entreprises et d’Employés. |
| Régression | `run_ui_tests.gd` a réussi ses 507 vérifications. Le parcours EW-032 de `run_management_layout_tests.gd` a réussi à 844 × 390. |

Le client utilise les icônes de monnaie et les polices embarquées dans le jeu. Le solde local sans journal quotidien affiche un tiret pour la variation. Le point haut et les montants du cartouche sont issus des mêmes observations que la courbe.

Le changement touche `main.gd`, `empire/ui/companies_panel.gd`, `empire/ui/finance_report.gd`, `empire/ui/finance_chart.gd` et `empire/tests/run_finance_tests.gd`.

Comparaison visuelle EW-033 — `final result: passed`.

## EW-035 · Classement

Le classement a été comparé à la maquette interactive aux trois résolutions ci-dessous. Les captures proviennent du client Godot connecté à un monde PostgreSQL temporaire comptant huit sociétés fondées. Les huit comptes sont au niveau 1. Les achats de parcelles et les constructions distinguent leurs fortunes et leurs valeurs d’entreprise.

| Écran | Capture du jeu |
| --- | --- |
| Paysage de référence | [Classement à 844 × 390](captures/ew-035/classement-844x390.png) |
| Paysage étroit | [Classement à 640 × 320](captures/ew-035/classement-640x320.png) |
| Bureau | [Classement à 1440 × 900](captures/ew-035/classement-1440x900.png) |
| Valeur des entreprises | [Ma position sur le podium, 1 500 ducats](captures/ew-035/entreprises-844x390.png) |
| Fiche publique | [Profil, statistiques exactes et accès à Message](captures/ew-035/fiche-844x390.png) |

Les podiums utilisent les médailles, les animations de rang et les portraits du jeu. Sans avatar public, le joueur est représenté par ses initiales. L’autorité transmet toutes les sociétés fondées du monde dans `world_players`. Le client affiche jusqu’à 32 joueurs par page à droite, en plus du podium. La barre personnelle utilise le rang dans le classement complet.

| Vérification | Résultat |
| --- | --- |
| `server/test/ranking.test.js` | Huit comptes créés via le service local. Les quatre tris, leurs départages, les avatars, les pseudos et les valeurs correspondent aux données publiques. Le client graphique a réussi le parcours aux trois résolutions. |
| Interactions | Toucher simulé sur les deux petits formats, souris sur bureau. Ouverture des fiches du podium et de la liste, conversation privée du joueur sélectionné, Mes contrats, retour au critère et à la position précédente, fermeture. Les flèches, Début, Fin et Échap sont testés. |
| `run_ranking_profiles_tests.gd` en solo | Proposition de contrat depuis une fiche de société simulée. Données de test complémentaires pour 0, 1, 2 et 125 joueurs, rang indisponible, noms longs, montants élevés et accès direct au rang 115. La dernière fiche est accessible. |
| Suites de régression Godot | `run_tests` a réussi 2 071 vérifications, `run_multi_tests` 154 et `run_ui_tests` 497. |

Le changement porte sur `main.gd`, `empire/ui/info_panel.gd`, `empire/ui/ranking_view.gd` et son UID, ainsi que `empire/ui/rank_banners/rang_fx.gdshader`. Les vérifications se trouvent dans `empire/tests/run_ranking_profiles_tests.gd`, `empire/tests/run_ui_tests.gd` et `server/test/ranking.test.js`.

Comparaison visuelle EW-035 — `final result: passed`.

## EW-037 · Contrats, récompenses quotidiennes, stock et vente

La planche place le prototype du kit à gauche et le client Godot à droite, à 740 × 360. L’espace libre du côté gauche de l’APK correspond à la zone sûre renvoyée par Android. Les prix, les partenaires, les soldes et les jours affichés proviennent de la société de recette. [Comparaison des trois fenêtres](captures/ew-037/comparaison.webp)

| Parcours | Vérification |
| --- | --- |
| Social → Contrats | Propositions d’achat et de vente, aide, acceptation, refus, données de livraison, détail du contrat actif, résiliation, historique et fermeture. Une réponse arrivée après fermeture garde la fenêtre fermée. |
| Missions → Récompenses quotidiennes | Cycle complet des données du jeu, navigation jusqu’au dernier jour, trois états, gain accordé une fois et mise à jour du solde. Les autres récompenses gardent leur accès dans Missions. |
| Entreprise → Stock et vente | Retour Produits, raccourcis Tout et Au cours, stock nul, prix français à deux décimales, publication et suivi de l’annonce. Le débit emploie les heures de jeu et le délai affiché utilise la durée réelle du cycle. |
| Commerce | Supermarché construit sur une parcelle de commerce de la partie de test. La mise en rayon réserve le pain, une vente partielle crédite la société et les actions de suivi restent disponibles. Le blé présente la raison d’indisponibilité du canal Commerce. |
| Attente et refus | Un transport de test retient puis refuse la réponse aux trois commandes. Le scénario vérifie le nombre d’envois, l’erreur affichée, la conservation de la saisie et le portefeuille. Les transactions réussies utilisent l’autorité locale du jeu. |
| Bureau | Mesures sur les trois fenêtres à 1280 × 720 et 1920 × 1080. Au second format, le cadre mesure 1344 × 756 en (288, 162). Les redimensionnements à 1420 × 800 et 960 × 540 conservent les marges de 15 %. |
| Android | APK de débogage isolée sur émulateur Android 14 x86_64, avec le moteur de rendu de compatibilité OpenGL. À 740 × 360 et 844 × 390, le scénario ouvre les trois fenêtres, atteint le dernier jour, revient au produit et publie. Le clavier décimal système s’ouvre par toucher ADB. Le champ actif et la commande de publication restent dans la zone visible. Le téléphone simulé reste en paysage lors du changement de position du capteur. |

**Captures de l’APK**

| Format | Contrats | Récompenses | Stock et vente | Clavier système |
| --- | --- | --- | --- | --- |
| 740 × 360 | [Contrats](captures/ew-037/android-740x360/contrats.png) | [Calendrier](captures/ew-037/android-740x360/recompenses.png) | [Vente](captures/ew-037/android-740x360/vente.png) | [Saisie du prix](captures/ew-037/android-740x360/clavier-android.png) |
| 844 × 390 | [Contrats](captures/ew-037/android-844x390/contrats.png) | [Calendrier](captures/ew-037/android-844x390/recompenses.png) | [Vente](captures/ew-037/android-844x390/vente.png) | [Saisie du prix](captures/ew-037/android-844x390/clavier-android.png) |

**Suites exécutées**

- Godot 4.7.2 a réussi les 2 071 vérifications de `run_tests`, les 154 de `run_multi_tests` et les 494 de `run_ui_tests`.
- `run_interface_layout_tests` couvre les interactions EW-037. `run_management_layout_tests` et `run_ranking_profiles_tests` ont terminé à 1280 × 720 avec zéro échec.
- `server/test/finance.test.js` a réussi sur PostgreSQL 17 et Node 22, avec ses clients Godot à 640 × 320, 844 × 390 et 1440 × 900.

**Fichiers concernés**

`main.gd` relie les écrans aux commandes du jeu. Dans `empire/ui`, `society_dialog.gd` présente les contrats et le calendrier. `product_sheet.gd`, `parcel_view.gd` et `sale_overlay.gd` portent la fiche produit et ses accès. `screen_modal.gd`, `management_style.gd` et `ui_theme.gd` gèrent le cadre commun, la zone sûre et le clavier. Les scénarios de recette et les ajustements aux simulations téléphoniques sont dans `empire/tests`.

Comparaison visuelle EW-037 — `final result: passed`.

## EW-038 · Profil personnel

Les captures de la maquette proviennent des deux pages HTML du kit ouvertes dans Chrome. Les captures du jeu proviennent du profil ouvert depuis la scène principale de Godot 4.7.2. La compagnie de recette a été fondée en solo et possède un champ de blé. Les ventes, le stock et le personnel affichés reflètent sa sauvegarde.

| Plateforme et fenêtre | Empire | Économie | Déblocages |
| --- | --- | --- | --- |
| APK Android, 740 × 360 | [Empire](captures/ew-038/android-740x360/empire.png) | [Économie](captures/ew-038/android-740x360/economie.png) | [Déblocages](captures/ew-038/android-740x360/deblocages.png) |
| APK Android, 844 × 390 | [Empire](captures/ew-038/android-844x390/empire.png) | [Économie](captures/ew-038/android-844x390/economie.png) | [Déblocages](captures/ew-038/android-844x390/deblocages.png) |
| PC, 1280 × 720 | [Empire](captures/ew-038/1280x720/empire.png) | [Économie](captures/ew-038/1280x720/economie.png) | [Déblocages](captures/ew-038/1280x720/deblocages.png) |
| PC, 1920 × 1080 | [Empire](captures/ew-038/1920x1080/empire.png) | [Économie](captures/ew-038/1920x1080/economie.png) | [Déblocages](captures/ew-038/1920x1080/deblocages.png) |

Les planches placent le HTML à gauche et le jeu à droite. Android réserve la marge déclarée par le système. Les noms longs occupent plusieurs lignes et l’identité défile indépendamment des statistiques. [Comparaison Android](captures/ew-038/comparaison-mobile.webp) · [Comparaison PC](captures/ew-038/comparaison-pc.webp)

### Vérifications exécutées

- **Android paysage** — APK de recette installée sur émulateur. Le scénario a réussi 131 vérifications à chaque taille, puis 131 avec une encoche simulée à 844 × 390. Un toucher envoyé par Android a changé d’onglet. La fermeture, les onglets et le bouton d’avatar atteignent 44 unités logiques dans les formats testés. [Profil avec encoche](captures/ew-038/encoche-844x390/empire.png)
- **PC** — 132 vérifications réussies à chacune des deux résolutions. Les trois modales ont été mesurées à 896 × 504 en 1280 × 720 et à 1344 × 756 en 1920 × 1080. Le redimensionnement à 1000 × 620 conserve le centrage du profil. Les flèches changent d’onglet, Tab reste dans le détail et Échap restitue le focus au palier ouvert.
- **Contenu du profil** — fondation sans société, niveaux 1 et maximum, capacité calculée, équipe vide, salaire de l’employé de départ, stock nul puis approvisionné, fortune calculée au prix de vente, cycles à zéro, grand montant et noms longs. Les trois filtres ont été comparés à tous les paliers du catalogue. Le détail consulté contient chaque déblocage de son niveau.
- **Avatars** — sélection parmi les 100 portraits, filtre par série, annulation et changement en solo. La relecture de la sauvegarde et le HUD retrouvent l’avatar choisi. Une autorité de test différée couvre l’attente, le double toucher, le refus serveur et le retrait confirmé avec retour à l’initiale. Le test serveur `account.test.js` a également réussi sur PostgreSQL avec changement, validation, persistance et retrait d’avatar.
- **Suites Godot** — `run_tests` 2 071 vérifications, `run_multi_tests` 154 et `run_ui_tests` 494. `run_interface_layout_tests` a réussi. À 1280 × 720, `run_management_layout_tests` et `run_ranking_profiles_tests` ont réussi.
- **Écart préexistant** — à 844 × 390, le test du classement public échoue sur la visibilité intégrale de la ligne « Ma position ». Le même test reproduit cet échec dans la copie EW-037 antérieure à la refonte du profil. Le test sans fenêtre le reproduit également.

Le profil et ses deux sous-fenêtres se trouvent dans `empire/ui/personal_profile.gd`, `empire/ui/profile_frame.gd` et `empire/ui/avatar_picker.gd`. `main.gd` alimente les écrans depuis les règles et l’autorité actives. `modal_backdrop.gd` prend en charge les entrées derrière le profil et `remote_authority.gd` transmet le retrait d’avatar au compte. Le scénario est rejouable avec `--script res://empire/tests/run_profile_layout_tests.gd`.

Comparaison visuelle du profil EW-038 — `final result: passed`.

## EW-040 · Récompenses quotidiennes, cadeau et packs d’employés

Depuis la carte, le premier bouton ouvre le calendrier de sept jours du catalogue. Son badge disparaît après récupération. Le deuxième bouton apparaît après le premier bâtiment et donne accès à l’employé offert. Une équipe complète conserve le droit au cadeau. La petite fenêtre indique la gratuité et les rangs autorisés par la mission.

Les captures proviennent de Godot 4.7.2. Les planches présentent la maquette à gauche et le jeu à droite. Les couleurs de rang proviennent de la palette utilisée par le jeu pour ses employés. Chaque fiche présente le portrait attribué, la spécialité et les six compétences réelles. [Comparaison Android](captures/ew-040/comparaison-mobile.webp) · [Comparaison PC](captures/ew-040/comparaison-pc.webp)

| Format vérifié | Carte | Calendrier | Cadeau fermé | Ouverture | Trois recrues |
| --- | --- | --- | --- | --- | --- |
| APK Android, 740 × 360 | [Carte](captures/ew-040/android-740x360/carte.png) | [Calendrier](captures/ew-040/android-740x360/calendrier.png) | [Cadeau](captures/ew-040/android-740x360/cadeau.png) | [Ouverture](captures/ew-040/android-740x360/ouverture.png) | [Résultat](captures/ew-040/android-740x360/pack-trois.png) |
| APK Android, 844 × 390 avec encoche simulée | [Carte](captures/ew-040/encoche-844x390/carte.png) | [Calendrier](captures/ew-040/encoche-844x390/calendrier.png) | [Cadeau](captures/ew-040/encoche-844x390/cadeau.png) | [Ouverture](captures/ew-040/encoche-844x390/ouverture.png) | [Résultat](captures/ew-040/encoche-844x390/pack-trois.png) |
| PC, 1280 × 720 | [Carte](captures/ew-040/1280x720/carte.png) | [Calendrier](captures/ew-040/1280x720/calendrier.png) | [Cadeau](captures/ew-040/1280x720/cadeau.png) | [Ouverture](captures/ew-040/1280x720/ouverture.png) | [Résultat](captures/ew-040/1280x720/pack-trois.png) |
| PC, 1920 × 1080 | [Carte](captures/ew-040/1920x1080/carte.png) | [Calendrier](captures/ew-040/1920x1080/calendrier.png) | [Cadeau](captures/ew-040/1920x1080/cadeau.png) | [Ouverture](captures/ew-040/1920x1080/ouverture.png) | [Résultat](captures/ew-040/1920x1080/pack-trois.png) |

### Vidéos des trois familles

Les vidéos ont été enregistrées dans le client Godot à 844 × 390, à 24 images par seconde, avec un cadeau et des achats de recette réellement attribués. Chaque clip va jusqu’aux fiches des employés.

| Famille | Meilleur rang du reçu filmé | Vidéo |
| --- | --- | --- |
| H / G / F | F | [Ouverture simple](captures/ew-040/ouverture-bas.mp4) |
| E / D | D | [Double anneau](captures/ew-040/ouverture-moyen.mp4) |
| C / B | C | [Rayons](captures/ew-040/ouverture-haut.mp4) |

### Résultats de recette

- Le scénario EW-040 a réussi 58 vérifications par format sur émulateur Android et 60 par format sur PC. Il couvre le calendrier direct, les badges indépendants, l’équipe complète, le double appui, le refus simulé de l’autorité, le rechargement du reçu depuis une sauvegarde et le cadeau déjà consulté.
- Le même scénario a acheté les packs de un, deux et trois employés, contrôlé le débit et l’effectif avant et après « Passer » et « Continuer », ainsi que le passage direct aux résultats avec la réduction des animations. Le rang B reste le meilleur dans les deux ordres F/D/B et B/D/F.
- Le toucher Android a ouvert le cadeau depuis la carte. La petite fenêtre reste centrée dans la zone sûre, avec une largeur maximale de 475 unités. Sur PC, le calendrier et la révélation occupent 70 % du viewport dans chaque dimension. Le contrôle a également redimensionné la fenêtre pendant le résultat.
- Sur PostgreSQL, `server/test/premium_shop.test.js` a retrouvé les trois mêmes recrues après redémarrage. Deux requêtes d’achat portant le même identifiant produisent un seul débit. Un autre compte ne voit pas le reçu. Deux confirmations de lecture conservent le même solde et le même effectif.
- Les suites Godot `run_tests`, `run_multi_tests`, `run_ui_tests`, `run_premium_shop_tests` et `run_interface_layout_tests` ont réussi. Les reçus passent par la sauvegarde de la société et les lignes PostgreSQL existantes. La reprise en ligne après reconnexion utilise le serveur EW-040. Pour un cadeau ancien sans reçu, le client respecte la mission déjà accomplie.

Les tests d’interface se relancent avec `--script res://empire/tests/run_reward_reveal_tests.gd`. Les fichiers principaux sont `main.gd`, `missions_dock.gd`, `recruit_reveal.gd`, `recruit_glow.gdshader`, `local_authority.gd` et `game_state.gd`.

Comparaison visuelle EW-040 — `final result: passed`.

## EW-041 — Employés, équipes de production et interface PC

Dans la gestion d’un bâtiment, chaque ligne affiche son équipe. Le formulaire de production conserve le produit, la quantité et la sélection pendant la consultation d’une fiche employé. Une confirmation engage l’équipe, l’ordre et la première consommation ensemble. Les postes disponibles sont communs aux lignes d’un même bâtiment. La fiche précise le métier, le trait, leur portée et leur activation dans la famille choisie.

Les trois HTML du kit ont servi de références visuelles. Les captures suivantes proviennent du jeu exécutant le scénario de recette. Le numéro en filigrane des captures de développement peut différer de celui de l’APK installable.

| Support | Résolution | Captures | Vérifications du scénario |
| --- | --- | --- | --- |
| Windows | 1280 × 720 | [Production](captures/ew-041/1280x720/production.png) | 174 réussies |
| Windows | 1366 × 768 | [Carte](captures/ew-041/1366x768/carte.png) · [Lignes](captures/ew-041/1366x768/lignes.png) · [Production](captures/ew-041/1366x768/production.png) · [Fiche](captures/ew-041/1366x768/fiche.png) | 174 réussies |
| Windows | 1920 × 1080 | [Production](captures/ew-041/1920x1080/production.png) | 174 réussies |
| Windows | 2560 × 1440 | [Production](captures/ew-041/2560x1440/production.png) | 175 réussies, dont la taille réelle de la fenêtre |
| Android sur émulateur | 844 × 390 | [Lignes](captures/ew-041/android-844x390/lignes.png) · [Production](captures/ew-041/android-844x390/production.png) · [Fiche](captures/ew-041/android-844x390/fiche.png) | 165 réussies dans l’APK de recette |
| Android sur émulateur | 915 × 412 | [Production](captures/ew-041/android-915x412/production.png) | 165 réussies dans la même APK |
| Chrome, export Godot WebGL | 1280 × 720 | Parcours production et menus PC | 169 réussies |

Le scénario a vérifié la migration répétée d’un employé ancien, le salaire individuel, les bonus hors métier, le plafond par effet et l’identité des 50 recrues du Bureau. Il a composé une équipe de deux personnes, consulté une fiche, annulé, puis lancé et rechargé une commande. Les refus pour énergie, intrants, équipe ou postes, ainsi qu’un échec d’écriture simulé, ont laissé les affectations et les ressources intactes. Les tests ont aussi contrôlé la commande voisine et la reprise avec le même identifiant de requête.

Les suites Godot solo, multijoueur et interface ont respectivement validé 2 071, 157 et 491 contrôles. Les suites marché, disposition générale, boutique premium et révélation EW-040 ont réussi. Sur PostgreSQL, les deux tests d’intégration de `minibases.test.js` et `premium_shop.test.js` ont réussi. Le premier couvre le même lancement soumis simultanément, la reconnexion, la persistance du profil et sa transmission lors d’une vente.

Les grandes fenêtres PC utilisent la zone centrée à 70 % du viewport. La recherche clavier, le choix d’équipe et le retour depuis une fiche ont été exercés dans le client. Les essais Android ont utilisé un émulateur en paysage. Le téléphone physique et le changement de mise à l’échelle du système restent à vérifier. À la fermeture automatique du scénario Web, Godot a signalé des ressources et des objets encore en mémoire après la dernière assertion.

### Lancer et reproduire

Depuis la racine du dépôt, lancer le jeu avec `godot --path .`. Pour reproduire le scénario interactif de recette à une taille donnée, utiliser par exemple `godot --path . --rendering-method gl_compatibility --resolution 1366x768 --script res://empire/tests/run_line_team_tests.gd`. Pour exporter un commit propre, exécuter `powershell -File tools/stamp-build.ps1`, puis `godot --headless --path . --export-debug Android EmpireWorld.apk` avec les modèles d’export et le SDK Android du projet.

Le détail du barème, de la migration, des arrondis et du cumul se trouve dans les [règles des employés](docs/EMPLOYEES.md#règles-en-production-depuis-ew-041). La [configuration](empire/data/employee_effects.json), le [formulaire](empire/ui/order_dialog.gd), la [fiche partagée](empire/ui/employee_details.gd), les [calculs de production](empire/core/game/production_rules.gd) et la [validation autoritaire](empire/net/authority/local_authority.gd) portent les changements principaux.

Comparaison visuelle EW-041 — `final result: passed`.


## EW-042 · Notifications simplifiées

La fenêtre de la cloche est une liste unique, du plus récent au plus ancien, groupée par jour (« Aujourd’hui », « Hier », puis la date). L’en-tête reste fixe (cloche, titre, onglets « Toutes » / « Non lues » avec compteur, « Tout marquer comme lu », croix) ; seule la liste défile. Les messages privés n’y apparaissent plus : ils restent dans Social (`NotificationCenter.is_alert`, `alerts()`, `alert_unread_total()` ; `unread_total()` et `unread_for_menu()` gardent les messages pour le badge Social). La cloche, le filtre « Non lues » et l’état vide ne comptent que les alertes. Les états vides (« Aucune notification », « Tout est lu » + retour à « Toutes ») reprennent la maquette.

| Support | Résolution | Captures |
| --- | --- | --- |
| PC | 1280 × 720 | [Liste](captures/ew-042/liste-1280x720.png) |
| PC | 1920 × 1080 | [Liste](captures/ew-042/liste-1920x1080.png) |
| Téléphone (aperçu `--phone`) | 844 × 390 | [Liste](captures/ew-042/liste-844x390.png) · [Non lues](captures/ew-042/non-lues-844x390.png) |
| Téléphone (aperçu `--phone`) | 915 × 412 | [Liste](captures/ew-042/liste-915x412.png) · [Vide](captures/ew-042/vide-915x412.png) |

Tests : `empire/tests/run_notifications_tests.gd` (`-- --1280x720`, `--1920x1080`, `--844x390 --phone`, `--915x412 --phone`) couvre messages seuls, liste mixte, lecture individuelle et groupée, nouvelle alerte, réouverture, rappel de compte, repère `modal_close` et placement (PC : 70 % centré ; téléphone : 96 % × 94 % dans la zone sûre). Captures : `tools/screenshot.gd --notif-demo [panel|empty|unread] [--phone]`.


## EW-043 · Paramètres

La fenêtre Paramètres suit la maquette EW-043 : en-tête fixe avec roue dentée, titre, onglets « Général » / « Compte » centrés, soldes réels et croix ; deux colonnes (réglages à 61 %, encadré de raccourcis à droite). Écarts assumés : la classe `small` de la maquette (taille « Réduite ») n'est pas rejouée, car le choix applique déjà `content_scale_factor = 0.85` à la fenêtre du jeu ; le segment actif est un aplat or (moyenne du dégradé de la maquette) ; la confirmation « Nouvelle partie » est affichée dans la fenêtre (même texte et mêmes boutons que la confirmation existante du HUD), ce qui permet d'y revenir par Échap ou Annuler.

| Support | Résolution | Captures |
| --- | --- | --- |
| PC | 1280 × 720 | [Général](captures/ew-043/general-1280x720.png) · [Compte](captures/ew-043/compte-1280x720.png) |
| PC | 1920 × 1080 | [Général](captures/ew-043/general-1920x1080.png) |
| Téléphone (aperçu `--phone`) | 667 × 320 | [Général](captures/ew-043/general-667x320.png) |
| Téléphone (aperçu `--phone`) | 844 × 390 | [Général](captures/ew-043/general-844x390.png) · [Compte](captures/ew-043/compte-844x390.png) · [Confirmation](captures/ew-043/confirmation-844x390.png) |
| Téléphone (aperçu `--phone`) | 915 × 412 | [Compte](captures/ew-043/compte-915x412.png) |

Tests : `empire/tests/run_settings_tests.gd` (`-- --1280x720`, `--1920x1080`, `--667x320 --phone`, `--844x390 --phone`, `--915x412 --phone`) couvre les deux onglets, les soldes réels et très grands, les noms longs, les trois tailles d'interface, les interrupteurs (une seule émission, clavier), la réouverture, la persistance après rechargement du fichier, les actions conditionnelles et la confirmation (ouverture, Annuler, Échap, retour système, clic extérieur).
