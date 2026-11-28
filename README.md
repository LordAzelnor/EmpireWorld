# Empire World

Jeu de gestion économique multijoueur — Godot 4 (GDScript), mobile en priorité (paysage), PC ensuite.
Conception complète dans `docs/` (GDD, ECONOMY, EMPLOYEES, MAP_AND_LAND, PROGRESSION, TECHNICAL_ARCHITECTURE, ROADMAP).

## État : phase 0 — fondations

Le projet contient la structure, les types de base et la chaîne commande → autorité → événement. Il n'y a pas encore de gameplay.

> **Ce code n'a pas pu être exécuté lors de sa création** (Godot n'était pas disponible dans l'environnement de rédaction). Premier réflexe : lancer les tests ci-dessous et me transmettre les messages d'erreur éventuels.

## Démarrage

1. Installer **Godot 4.3 ou plus récent** (version « Standard », pas .NET) : https://godotengine.org/download
2. Dans Godot : *Importer* → sélectionner `project.godot`.
3. Lancer avec F5 : un écran sombre doit afficher « Données : OK », l'échelle de temps (x24, tick = 150 s) et « Autorité locale : OK ».

## Tests (headless)

```
godot --headless --path . --import
godot --headless --path . --script res://empire/tests/run_tests.gd
```

Sous Windows, utiliser l'exécutable console de Godot (`Godot_v4.x-stable_win64_console.exe`) à la place de `godot`.
La première commande (import) est nécessaire une seule fois : elle génère le cache des classes (`class_name`). Le code de sortie est 0 si tout est vert.

## Structure

```
empire/
  core/        Logique pure (sans Node) : util (Money, Units, GameRng), sim (GameTime), data (Ruleset, DataValidator)
  data/        Définitions en JSON : raretés S→H, familles, niveaux et plafonds de parcelles, monde
  net/         Protocole (GameCommand, GameEvent, CommandResult) et autorités (GameAuthority, LocalAuthority)
  services/    Autoloads minces : DataRegistry, EventBus, Session, Store, Authority, GameClock
  features/    Un dossier par fonctionnalité visible (boot pour l'instant)
  ui/          Style « jeu mobile » : UiTheme (couleurs, boutons, étiquettes), UiIcon (icônes vectorielles), Hud (barres, navigation, fiche)
  tests/       Tests headless
docs/          Documents de conception
tools/         Générateur de monde, simulateur d'économie (à venir)
```

## Règles d'architecture (extraits de `docs/TECHNICAL_ARCHITECTURE.md`)

- `core/` ne dépend jamais de `Node`, `SceneTree` ni `Input` ; `features/` peut dépendre de `core/`, jamais l'inverse.
- Les écrans n'écrivent jamais l'état : ils envoient une **commande** à l'autorité et réagissent aux **événements**.
- Argent en **centimes** (`Money`), quantités en **milli-unités** (`Units`) : jamais de float.
- Tout aléa de simulation passe par `GameRng.derive(world_seed, entity_id, tick, purpose)` : résultats reproductibles.
- Les règles sont des **données** (`empire/data/*.json`), validées au chargement.
- Godot lit les nombres JSON comme des float : convertir avec `int()`.

## Monde et carte

Le monde reprend la géographie réelle : `empire/data/biome_map.json` (terre/mer et biome tous les 0,25°, projection équirectangulaire) est produit par `tools/build_biome_map.py` à partir de Natural Earth (domaine public). Le climat est une approximation (latitude + zones sèches/humides + déserts et massifs réels).
`empire/core/world/world_generator.gd` place les parcelles (des points sur la terre ferme) dans 32 régions définies dans `empire/data/regions.json`, en fonction de la densité de chaque biome (`biomes.json`). Le type de parcelle dépend aussi du biome (peu d'agriculture dans le désert, beaucoup d'extraction en montagne).
Sur la carte, dézoomé : une bulle par région avec le nombre de parcelles disponibles ; un clic ouvre la région et fait apparaître les parcelles (des ronds).

```
godot --headless --path . --script res://tools/world_stats.gd -- --seed 2026 --parcels 4200 --out monde.json
```

## Prochaines étapes

1. Valider les tests chez vous (et corriger ce qui doit l'être).
2. Écran parcelle complet (acquérir / enchérir) et parcelles possédées sur la carte.
3. Phase 1 : tranche verticale solo (société, entreprise, parcelle, blé → farine → pain → vente).

## Carte (rendu)
- Terres : côtes vectorielles (`coast.json`) colorées par le shader `biome_land.gdshader`, qui lit la grille de biomes (`BiomeMap.to_id_image`) : frontières nettes, arrondies et légèrement irrégulières.
- Fleuves : `rivers.json` (Natural Earth 50m, `tools/build_rivers.py`), affichés selon le zoom (les plus grands d'abord).
- Décors : `map_decor.gd` génère par région (à l'ouverture) arbres, montagnes, cactus, dunes, vagues… en un seul mesh, placement déterministe.

## Phase 2 — construction et production
- Données : `empire/data/buildings.json` (produits + 20 bâtiments ; seuls Champ de blé, Moulin et Boulangerie ont une recette pour l'instant).
- Commandes : `BuildBuilding {parcel_id, building_id}` (parcelle à toi, un bâtiment par parcelle, métier de l'entreprise, niveau, fonds) et `SellProduct {product, qty?}` (prix de base fixe en attendant le marché).
- Temps : l'horloge (1 h de jeu = 150 s réelles) appelle `Authority.advance(h)` ; chaque bâtiment consomme ses intrants au début d'un cycle (4 h) et livre ses sorties à la fin. Stock commun à la société.
- Chaîne actuelle : Champ de blé (100 blé / 4 h) → Moulin (100 blé → 80 farine) → Boulangerie (80 farine → 120 pain). Le moulin et la boulangerie exigent une entreprise de Transformation (donc une parcelle de ce métier).
- Interface : fiche de parcelle (boutons CONSTRUIRE, état de production) et écran Entreprises (bâtiments, entrepôt, VENDRE).

## Phase 2b — expérience et niveaux
- `levels.json` › `xp` : XP pour passer du niveau n au suivant = 100 × n^1,5 (100, 283, 520, 800, 1 118…). Gains : parcelle achetée +20, bâtiment construit +40, cycle de production terminé +10, vente +1 par 10 € encaissés.
- Le niveau débloque : plafond de parcelles (3 → 6 au niveau 5 → 10 au 15 → 15 au 25 → 20 au 35), bâtiments (`unlock_level`) et raretés de parcelles. Événements `XpGained` / `LevelUp` (fenêtre « NIVEAU X ! » listant les déblocages).

## Phase 2c — marché
- `MarketRules` : prix = prix de base × fluctuation quotidienne déterministe (±10 % blé, ±8 % farine, ±6 % pain, lissée sur la journée) × facteur de saturation. Vendre sature le marché (prix jusqu'à −40 %), la saturation se résorbe de 1,5 % par heure de jeu. Profondeur et volatilité par produit dans `buildings.json`.
- L'autorité garde 48 h d'historique de prix par produit (sauvegardé) ; l'écran Marché affiche prix, variation, courbe, saturation, stock et ventes (tout / 100). L'entrepôt de l'écran Entreprises vend au même prix.

## Phase 2d — employés et recettes complètes
- `employees.json` + `EmployeeRules` : candidats générés de façon déterministe (8 par « époque » de 24 h de jeu, raretés B à H, prix = valeur × 1,15), valeur = 500 $ × rareté × (0,5 + compétence moy./100) × âge, salaire = 0,4 % de la valeur par jour de jeu (prélevé sur la société ; impayé = employés suspendus).
- Un bâtiment ne produit que si au moins un employé (actif) y est affecté (2 max). Rendement d'équipe = (compétence/100)^0,8 × (1 + 10 % si spécialité), le 2ᵉ employé compte pour 60 %, borné à 0,3–1,6 ; les sorties d'un cycle sont multipliées par ce rendement. Plafond d'employés : 2 + 2 × niveau.
- Commandes : `HireEmployee`, `AssignEmployee` (building_id 0 = libérer), `DismissEmployee`. Un employé de départ (rareté E, spécialisé dans ton premier métier) est offert à la fondation.
- Les 20 bâtiments ont une recette (extraction, transformation, manufacture, commerce, services) ; test de cohérence : intrants produisibles et recettes rentables aux prix de base.

## Phase 2e — marché entre joueurs et affectation depuis la parcelle
- Le marché est désormais un marché d'annonces : matières premières et employés (cartes) se vendent **au prix fixé par le vendeur** (`ListProduct`, `ListEmployee`, `CancelListing`, `BuyListing`). Les objets mis en vente sont placés en réserve (stock retiré / carte retirée de l'équipe) jusqu'à la vente ou le retrait de l'annonce. 12 annonces max par joueur.
- En solo, des vendeurs et acheteurs PNJ remplacent les autres joueurs (`ListingRules`) : offres renouvelées chaque jour de jeu (8 employés + 8 lots de matières) ; les acheteurs PNJ prennent tes annonces d'autant plus vite que ton prix est proche ou sous le cours (matières) / la valeur estimée (employés). Le cours dynamique reste la référence affichée.
- UI : `MarketPanel` (onglets Matières premières / Employés, offres à gauche, stock/équipe et annonces à droite), `PriceDialog` (quantité, prix ±1 %/±10 %, indication de rapidité de vente).
- Vue parcelle : section « Équipe » avec 2 postes ; « + AFFECTER UN EMPLOYÉ » ouvre un menu trié par rendement dans ce bâtiment (★ = spécialiste) ; un tap sur un employé affecté le libère. L'écran Employés ne sert plus qu'à gérer ses cartes (affecter/libérer/vendre).
- **Filtres par catégorie** : le marché (matières premières et employés) et l'écran Employés ont une barre de filtre « TOUTES / Agriculture / Extraction / … » (`FilterBar`). Un employé relève de la catégorie de son métier (spécialité) ; une matière de la famille du bâtiment qui la fabrique (`Ruleset.product_family`). Le marché propose aussi un tri : catégorie, prix croissant, prix décroissant.

## Phase 2f — écran de la parcelle et améliorations
- Une parcelle possédée s'ouvre dans un **écran dédié qui remplace la carte** (`ParcelView`, bouton « GÉRER LA PARCELLE » de la fiche). La barre du haut (profil, argent, temps) reste, et le **menu du bas change** selon le contexte (`Hud.set_nav`) :
  - terrain libre : Construire · Marché · Carte ;
  - bâtiment construit : Aperçu · Améliorer · Employés · Stock · Marché · Carte (« Carte » ramène à la carte monde).
- À gauche : le terrain (couleur du biome, bâtiment qui grandit avec son niveau, fumée et anneau de progression), l'état et la progression. À droite, la section choisie :
  - **Construire** : bâtiments constructibles (recette, coût, niveau requis) ;
  - **Aperçu** : recette, rendement réel, équipe, prochaine amélioration ;
  - **Améliorer** (`UpgradeBuilding`) : 3 niveaux, production ×1 / ×1,25 / ×1,5, coût ×1,2 puis ×2,5 le prix du bâtiment, niveau 3 réservé aux sociétés de niveau ≥ 5 (+30 XP) ;
  - **Employés** : 2 postes, liste des employés disponibles triée par rendement dans ce bâtiment (★ spécialiste, filtre par catégorie), affecter / libérer ;
  - **Stock** : produits de la société (ceux produits/consommés ici en premier) avec mise en vente à prix libre.
- La fiche de parcelle de la carte ne sert plus que d'aperçu.

## Phase 2g — Interaction avec une parcelle (carte → fiche → vue détaillée)

Flux : clic sur une parcelle de la carte → fiche d'information (HUD) → **VOIR LA PARCELLE** → vue détaillée interactive → **Carte** (retour : la carte n'a jamais été modifiée, la fiche se rouvre sur la même parcelle).

- Fiche (`Hud.show_parcel`, lignes fournies par `main._parcel_sheet_rows`) : propriétaire, emplacement (lat/lon), région, statut, entreprise, développement, valeur/prix. Pas de superficie ni de pays : ces données n'existent pas encore dans les parcelles.
- Vue détaillée (`ParcelView`) : terrain cliquable (survol + sélection) avec bâtiment, 2 postes d'employés, stock, jauge d'activité, zone libre ; badges d'alerte (!) et d'amélioration possible (▲). Chaque élément ouvre dans le panneau de droite ses infos/actions via les systèmes existants (construction, amélioration, affectation, stock). Parcelle libre : consultation + achat.
- Captures : `--select PID` (fiche), `--parcel-view PID --section overview|activity|emp:0|stock|…`, `--back`.

## Phase 2h — Vue parcelle « terrain + entreprise » (remplace la carte du monde)

- `ParcelScene` (`empire/ui/parcel_scene.gd`) : terrain vu de dessus, bâtiment au centre, animé (fumée, fenêtres allumées, employés qui portent des caisses, grue pendant les travaux). Le bâtiment évolue avec son niveau : atelier (1) → annexe, 2e cheminée, clôture et 4 parcelles exploitées (2) → grand complexe avec tour, panneaux solaires et 6 parcelles exploitées (3). Décor propre à chaque famille.
- Menu du bas (dans la vue) : **Monde · Parcelles · Production · Employés · Améliorer · Entreprise** (terrain nu : Construire / Entreprise ; parcelle libre : Terrain).
- **Production au choix** : chaque bâtiment a une liste `recipes` (buildings.json) ; commande `SetProduction {parcel_id, recipe}`. Les intrants sont consommés au démarrage du cycle (rendus si on change en cours de cycle).
- **Améliorations avec travaux** : `UpgradeBuilding` débite le coût et lance des travaux (`levels.json` → `building.upgrade_hours` = 0/0/12/36 h de jeu) ; pas de production pendant les travaux ; niveau appliqué à la fin (événement `BuildingUpgraded`).
- **Entreprise (stats)** : société, entreprise, bâtiment (compteur `cycles` par bâtiment).
- Captures : `--parcel-view PID --section production|team|upgrade|stats|parcels`, `--level N`.

### Niveaux de bâtiment 1 → 10
`levels.json` → `building` : `max_level` 10, bonus de production +0,25 par niveau (×1 → ×3,25), coûts et durées de travaux croissants (12 h → 7 j), niveau de société requis de 1 à 18. Le dessin (`ParcelScene`) grandit sans palier brutal : dépendances (niv. 3/5), cheminées (1/4/8), clôture (4), silos (5/8), drapeau (6), panneaux solaires (7+), camion d'expédition (8), antenne (9), tour de verre + héliport (10) ; 2 → 4 → 6 parcelles exploitées autour.

### Lignes de production, postes et files (Phase 2i)
- Un bâtiment a des **lignes** (`levels.json` → `building.lines` : 1 jusqu'au niv. 3, 2 au niv. 4-6, 3 au niv. 7-9, 4 au niv. 10) et des **postes** d'employés (`staff_slots` : 2 → 8) répartis librement sur ses lignes (`AssignEmployee {employee_id, building_id, line}`).
- Chaque ligne a sa **file de commandes** (6 max) : `QueueProduction {parcel_id, line, recipe, count}` (count ≤ 0 = en continu, jusqu'à la commande suivante), `RemoveOrder {parcel_id, line, index}`, `SetProduction` (remplace la file). Les intrants d'un cycle (affichés pour chaque commande) sont consommés au démarrage, et rendus si on retire la commande en cours.
- Une ligne sans employé est en pause ; plusieurs employés sur une ligne la rendent plus rapide (rendements dégressifs), un par ligne permet plusieurs productions. De nouvelles lignes (vides) apparaissent à la fin des travaux.
- Captures : `--level N --queue`.

## Phase V1-1 — Jouabilité mobile
- Carte : pincement à deux doigts (zoom + déplacement), inertie au lâcher, double-tap pour zoomer, zones de toucher élargies.
- Listes : défilement tactile avec zone morte (pas de clic accidentel), barre plus large, boutons ≥ 58 px.
- Retour : bouton Retour Android / Échap ferment dans l'ordre dialogue > marché > employés > entreprises > vue parcelle > fiche > région.
- Paramètres : autoload `GameSettings` (`user://settings.cfg`, schéma extensible). L'interface reste en 1920×1080 adaptatif.

## Phase V1-2/3 — Production selon stocks & managers
- Production : intrants vérifiés/consommés au lancement, ligne à l'arrêt avec raison affichée sinon ; ventes plafonnées au stock réel (tests `test_stock_gating`).
- Managers : employés de rôle `manager` (1 candidat sur 4 au marché, niveau 1–5 selon la rareté, valeur ×1,8). Un seul par entreprise, affecté via l'écran Employés (commande `AssignManager`). Ils ne travaillent pas sur une ligne. Bonus par niveau (`employees.json` > `manager`) : production +4 %, ventes +3 %, coût d'amélioration −3 % (max −50 %), salaires −2,5 % (max −30 %). Sans effet si suspendu.

## Phase V1-4/5a — Progression joueur & monnaie
- `levels.json` > `player` : bonus de vente +0,5 % par niveau de société, managers à partir du niveau 5 (`manager_min_level`). `Ruleset.unlocks_at` liste aussi les niveaux d'amélioration de bâtiment débloqués.
- Monnaie : symbole $ partout (l'emoji 💲 s'affichait en carré) (`Money.format*`, `world.json`). Une seule constante à changer si la police ne l'affiche pas.

## Phase V1-5b — Organisation des menus
- Menu « Entreprises » fusionné avec « Parcelles » : chaque entreprise liste ses bâtiments et ses terrains nus, avec un bouton VOIR qui ouvre la vue parcelle. Le menu Parcelles de la carte monde est supprimé.
- Profil : toucher le bloc niveau/nom en haut à gauche ouvre `InfoPanel` (identité, XP, empire, performance économique ; sections extensibles).
- Paramètres : roue crantée → `InfoPanel.show_settings` généré depuis `GameSettings.SCHEMA` (ajouter une ligne au schéma suffit) ; « Nouvelle partie » y est rangée avec confirmation.
- Monnaie : finalement `$` (l'emoji 💲 s'affichait en carré).

## Phase V1-6 — Marché refondu
- Onglet « Produits » (au lieu de « Matières premières »), recherche texte (nom, vendeur, spécialité), tri : catégorie / prix ▲▼ / nom / quantité-niveau, filtre de catégories + « Managers ».
- Offres : quantité, prix unitaire et total, écart au cours, vendeur, durée avant renouvellement (offres PNJ renouvelées chaque minuit de jeu).
- Annonces du joueur : durée de 72 h (`ListingRules.LISTING_HOURS`), « Expire dans … », bouton PRIX (`RelistListing` : nouveau prix + durée renouvelée), expiration automatique qui rend le stock / l'employé (`ListingExpired`).
- Pas de notion de qualité sur les produits dans le jeu actuel : le tri « niveau » s'applique aux employés (valeur/rareté).

## Phase V1-7 — Carte : légende et zoom automatique
- Bouton « ? » sous les boutons de zoom : légende (couleur = activité, contour = rareté, halo = état : à toi / achetable / enchère / inaccessible, sélection, parcelles d'autres joueurs à venir).
- Zoom très proche (≥ `ENTER_ZOOM` = 210) sur une parcelle d'une région ouverte : ouverture automatique de la vue parcelle (signal `parcel_zoomed`, une seule fois jusqu'à ce qu'on dézoome). Fonctionne avec molette, pincement, boutons et double-tap.

## Phase V1-8 — Classement & bases sociales
- `RankingRules` : entrées au format commun (niveau, valeur des entreprises, chiffre d'affaires, fortune, entreprises, parcelles) pour le joueur et 7 sociétés simulées déterministes qui progressent avec le temps. Des joueurs réels s'ajouteront dans `entries` sans toucher à l'écran.
- Écran Classement (`InfoPanel.show_ranking`) : critères au choix, FICHE publique de chaque société. Le chiffre d'affaires cumulé (`society.sales_total`) est enregistré à chaque vente.

## Phase V1-9 — Aide progressive
- Étapes dans `empire/data/tutorial.json` (12 : carte, profil, parcelle, entreprise, construction, intrants, recrutement, affectation, lancement, ventes, développement, suite). Ajouter une étape = ajouter une ligne ; conditions dans `TutorialRules`.
- Carte d'aide en bas à droite : avance toute seule quand l'étape est réussie, bouton OK/PASSER, MASQUER L'AIDE ; réactivable dans Paramètres (« Aide de jeu »). Progression sauvegardée (`GameSettings.tutorial_step`), remise à zéro par « Nouvelle partie ».

## Phase V1-10 — Énergie, catégories par niveau, bâtiments d'entreprise
- **Énergie par parcelle** (`EnergyRules`, `levels.json` > `energy`) : chaque cycle de production consomme de l'énergie au lancement (durée × 5 × coefficient de famille) ; chaque vente aussi (1 énergie pour 20 unités, prélevée sur les parcelles de l'entreprise, −3 % par niveau de pôle logistique) et n'est effectuée que dans la limite de l'énergie disponible. Recharge automatique chaque heure = besoin des lignes × couverture ; couverture = 70 % + longévité de la partie (+1 %/jour de jeu, max +20 %) + rétention (+2,5 % par jour de connexion consécutif, max +20 %, commande `CheckIn`) + pôle logistique. Capacité = 100 + 40 par niveau de bâtiment. Le joueur n'a rien à faire ; la vue parcelle affiche la jauge et la raison d'un arrêt (« En attente d'énergie »).
- **Catégories débloquées par niveau** (`levels.json` > `family_unlock_level`) : agriculture 1, extraction 5, transformation 10, industrie 15, commerce 20, services/tech 25. Verrouille la société de départ, l'achat de parcelles (`family_locked`) et la construction.
- **Bâtiments d'entreprise** (`hq.json`, commande `UpgradeHq`, écran Entreprises & parcelles) : Bureau de gestion (+3 % de production par niveau), Entrepôt (capacité de stockage par produit : 1000 + 750/niveau, la production s'arrête quand il est plein), Pôle logistique (+2,5 % de recharge d'énergie et −3 % d'énergie par vente par niveau). Niveaux 1→10, chantiers chronométrés, un seul chantier à la fois par entreprise (comme les constructeurs de Clash of Clans), niveau de société requis par palier.

### V1-10b — Bâtiments d'entreprise sur emplacements de parcelle
- Chaque parcelle bâtie affiche **3 emplacements de construction** (colonne de gauche de la vue parcelle) ; les champs/zones de production passent à droite.
- La construction d'un bâtiment d'entreprise (Gestion, Entrepôt, Logistique) se fait **uniquement** en cliquant un emplacement libre (commande `UpgradeHq` avec `parcel_id` + `slot` ; rejets `hq_needs_spot`, `bad_spot`, `spot_taken`). Un exemplaire de chaque par entreprise ; position sauvegardée (`hq.place`, migration des anciennes sauvegardes).
- Clic sur un bâtiment posé : fiche (effet actuel, niveau suivant, table des 10 niveaux, chantier en cours) et bouton **AMÉLIORER**.
- Écran Entreprises & parcelles : trois tuiles par entreprise (niveau, effet, emplacement, avancement) ; « INFOS · AMÉLIORER » ouvre la fiche sur la parcelle, « OÙ CONSTRUIRE » ouvre une parcelle de l'entreprise.
- Captures : `--hq kind:parcelle:slot,…` et `--hq-view N` dans `tools/screenshot.gd`.

## Refonte visuelle — Direction artistique 2.5D (secteur Agriculture = référence)
- Analyse : tout le rendu du jeu est procédural (aucun sprite) ; la refonte reste procédurale, sans toucher au gameplay ni aux signaux (`ParcelScene` garde ses propriétés et `spot_pressed`).
- `empire/ui/iso_kit.gd` (`IsoKit`) : bibliothèque d'assets isométriques modulaires et partagée (projection 2:1, lumière haut-gauche, faces clair/base/sombre, contour discret, ombres douces) : `plate`, `box`, `gabled`, `silo`, `tree`, `pine`, `bush`, `crop_bed`, `road`, `crate`, `fence`, `tractor`, `truck`, `person`.
- `ParcelScene._draw_agri()` : plaque de terrain flottante, grange + silos + serre + annexe qui apparaissent avec le niveau, champs, tracteur et camion animés, caisses de stock, ouvriers, fumée ; les 3 emplacements d'entreprise sont des dalles iso (bâtiments Gestion/Entrepôt/Logistique dessinés sur place).
- Les 6 secteurs utilisent désormais la même bibliothèque et la même mise en scène (`_main_building`, `_slot_draw`, `_extras`, `_decor` dans `ParcelScene`) : extraction (fosse à gradins, excavateur, camions-bennes, chevalet de pompage), transformation (usine, cuves, cheminées), industrie (hall à toit en dents de scie, conteneurs, bras robotisé), commerce (magasin à auvent, parkings, station), services & techno (tours vitrées, antennes, data center). Capture : `--plevel N --auto famille:bâtiment --auto-view niveau` dans `tools/screenshot.gd`.
- Carte du monde, icônes et UI restent à traiter.


## Économie V2 : produits, bâtiments de vente, contrats (voir `docs/ECONOMIE_V2.md`)

- **Catalogue** (`empire/data/buildings.json`) : 82 produits (`type` raw / intermediate / finished, `category`, `sellable_pnj`, `sold_by`, `sale_speed_milli`) et les bâtiments de production correspondants (chaînes blé → farine → pain, minerai → acier → pièces → voiture, pétrole → plastique → composants → téléphone…). Services et énergie : inchangés pour l'instant.
- **Marché** : matières premières et produits se vendent aux autres joueurs (annonces au prix libre ; en solo, acheteurs simulés). Pas de vente instantanée aux PNJ.
- **Bâtiments de vente** (famille Commerce, `"sales"` dans `buildings.json`) : Supermarché, Magasin de vêtements, de meubles, électronique, Concession automobile. Chacun ne vend que les produits qui le citent dans `sold_by`, avec sa tolérance de prix, son stockage par niveau et son nombre de références (`lines_every`).
- **Vente aux PNJ** (`StartSale` / `CancelSale`, sans énergie) : X unités à un prix libre ; vitesse = vitesse de base du produit × courbe du niveau du bâtiment (`sales.json > level_curve_permille`) × bonus managers/bureau × facteur de prix. Plus de valeur fixe universelle.
- **Contrats** (`ProposeDeal` / `AnswerDeal` / `CancelDeal`) : proposés depuis Social → fiche d'une société ; gérés dans Social → Mes contrats (jamais dans le menu principal). Première livraison à l'acceptation, puis toutes les 24 h. Un manquement (stock, énergie de livraison, fonds) annule le contrat, sans pénalité, avec notification. 5 actifs et 2 propositions en attente au maximum. Un camion décoratif tourne sur la parcelle concernée tant qu'un contrat est actif.
- Captures : `--contracts`, `--deal role:produit:qté:prix`, `--sales-view`, `--stock id:qty`, `--sale produit:qté:prix`, `--missions`.

## Rétention : Missions, récompense quotidienne, « Pendant ton absence »

- `empire/data/retention.json` : calendrier de 7 jours (argent + XP, énergie pleine aux jours 4 et 7), plafond hors ligne (12 h réelles).
- `ClaimDaily` (une fois par jour, série gérée par `CheckIn`). L'écran Missions ne contient plus que la récompense quotidienne.
- `LocalAuthority.apply_offline` fait avancer la partie du temps passé hors ligne (plafonné) et le résumé s'affiche à l'ouverture ; `touch` mémorise la dernière activité.
- Captures : `--missions`, `--sales-view`, `--stock id:qty`, `--sale produit:qté:prix`.
