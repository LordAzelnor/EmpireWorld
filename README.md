# Empire World

Jeu de gestion économique multijoueur — Godot 4 (GDScript), mobile en priorité (paysage), PC ensuite.
Conception complète dans `docs/` (GDD, ECONOMY, EMPLOYEES, MAP_AND_LAND, PROGRESSION, TECHNICAL_ARCHITECTURE, ROADMAP).

## Administration privée · EW-056 V2

La console reste fermée tant que son origine HTTPS et le propriétaire du jeu n’ont pas été configurés explicitement. Consulter le [guide d’accès et d’exploitation](docs/ADMINISTRATION.md), les [résultats des 29 scénarios de recette](docs/RECETTE_EW056.md) et le [raccordement au monde actif](docs/EXPLOITATION_EW057.md).

## État : phase 0 — fondations

Le projet contient la structure, les types de base et la chaîne commande → autorité → événement. Il n'y a pas encore de gameplay.

> **Ce code n'a pas pu être exécuté lors de sa création** (Godot n'était pas disponible dans l'environnement de rédaction). Premier réflexe : lancer les tests ci-dessous et me transmettre les messages d'erreur éventuels.

## Démarrage

1. Installer **Godot 4.3 ou plus récent** (version « Standard », pas .NET) : https://godotengine.org/download
2. Dans Godot : *Importer* → sélectionner `project.godot`.
3. Lancer avec F5 : un écran sombre doit afficher « Données : OK », l'échelle de temps (×1, tick = 3 600 s) et « Autorité locale : OK ».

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
  data/        Définitions en JSON : raretés S→H, familles, niveaux, emplacements et prix fonciers, monde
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
Pour un terrain sans propriétaire, le prix dépend du rang d’achat dans le monde, de la rareté et de la marge supplémentaire des activités favorisées. Le devis de travaux utilise le bâtiment et le niveau choisis. Les trois emplacements du siège accueillent les bâtiments d’entreprise. [Barème, simulation et vérifications](docs/ATELIER_FONCIER.md)

[EW-066 · Progression, temps réel et mise en service](docs/EW066.md) décrit les nouveaux devis. Dans une revente entre joueurs, seul le montant de la mise est réservé. Les acquisitions de terrains libres gardent le barème foncier.

L’atlas v3 propose 4 200 parcelles dans 32 régions sur six continents. Dans les parties existantes, chaque région retire en priorité les terrains libres pour conserver les propriétés et les enchères à leur emplacement. La parcelle 570 demeure « Fonte Boa · Forêt du nord-ouest », en Amazonie. [Sources, quotas et migration](empire/atlas/Cartographie.md)
Le monde s’ouvre sur un globe. Toucher un continent ouvre sa carte, où chaque parcelle est un emplacement ([EW-068](docs/EW-068.md)).

```
godot --headless --path . --script res://tools/world_stats.gd -- --seed 2026 --out monde.json
```

## Prochaines étapes

1. Valider les tests chez vous (et corriger ce qui doit l'être).
2. Écran parcelle complet (acquérir / enchérir) et parcelles possédées sur la carte.
3. Phase 1 : tranche verticale solo (société, entreprise, parcelle, blé → farine → pain → vente).

## Carte (rendu)
- Le globe et la carte d’un continent sont dessinés par le même shader, `globe/globe.gdshader`, à partir des textures de la maquette EW-068 : terres, relief, fleuves, arbres, vagues.
- Limites des parcelles : `empire/atlas/geometrie.bin`, produit par `tools/bake_map_geometry.gd` à partir de `parcelles.json`.
- Repères (drapeaux, anneaux, rangs) : `continent/reperes.webp`, produit par `tools/bake_map_markers.js`.

## Phase 2 — construction et production
- Données : `empire/data/buildings.json` (produits + 20 bâtiments ; seuls Champ de blé, Moulin et Boulangerie ont une recette pour l'instant).
- Commandes : `BuildBuilding {parcel_id, slot, building_id}` (parcelle à toi, emplacement libre, métier débloqué, niveau, fonds) et `SellProduct {product, qty?}` (prix de base fixe en attendant le marché).
- Le monde avance en [temps réel](docs/HORLOGE_EW066.md). Chaque bâtiment produit unité par unité, à partir de la date de lancement mesurée en millisecondes. Les heures entières restent les repères du calendrier.
- Chaîne actuelle : Champ de blé (100 blé / 4 h) → Moulin (100 blé → 80 farine) → Boulangerie (80 farine → 120 pain). Le moulin et la boulangerie exigent une entreprise de Transformation (donc une parcelle de ce métier).
- Interface : fiche de parcelle (boutons CONSTRUIRE, état de production) et écran Entreprises (bâtiments, entrepôt, VENDRE).

## Phase 2b — expérience et niveaux
- `levels.json` › `xp` : XP pour passer du niveau n au suivant = 100 × n^1,5 (100, 283, 520, 800, 1 118…). Gains : parcelle achetée +20, bâtiment construit +40, cycle de production terminé +10, vente +1 par 10 € encaissés.
- Chaque parcelle commence avec un emplacement. Un bâtiment d’activité arrivé au niveau 7 sur le premier ou le deuxième emplacement ouvre le suivant sur cette parcelle. Le niveau du joueur débloque les bâtiments (`unlock_level`) et raretés de parcelles. Événements `XpGained` / `LevelUp` (fenêtre « NIVEAU X ! » listant les déblocages).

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
- **Filtres par catégorie** : le marché (matières premières et employés) et l'écran Employés ont une barre de filtre « TOUTES / Agriculture / Extraction / … ». Un employé relève de la catégorie de son métier (spécialité) ; une matière de la famille du bâtiment qui la fabrique (`Ruleset.product_family`). Le marché propose aussi un tri : catégorie, prix croissant, prix décroissant.

## Phase 2f — écran de la parcelle et améliorations
- Une parcelle s'ouvre dans un **écran dédié qui remplace la carte** (`ParcelView`). La barre du haut reste et le menu du bas change (`Hud.set_nav`). Depuis EW-068, cet écran est un bourg avec des fiches : voir « EW-068 — Le monde en globe ».
- La fiche de parcelle de la carte ne sert plus que d'aperçu.

## EW-068 — Le monde en globe

« Monde » affiche un globe (`GlobeView`, `empire/features/world_map/globe_view.gd`), à la place de la carte du monde. Toucher un continent y descend, puis un fondu ouvre sa carte (`WorldMapView`) ; « Monde » et Retour ramènent au globe. Chaque étiquette donne les parcelles libres (selon le filtre) et celles du joueur. Shader : `globe/globe.gdshader`, commun à `mobile` et `gl_compatibility`.

La carte d’un continent est à plat, à échelle fixe, et se déplace au doigt, à la souris ou au clavier. Elle montre les contours des parcelles, les noms des régions, une mini-carte et une légende. Toucher une parcelle ouvre sa fiche (`PlotSheet`, `empire/ui/plot_sheet.gd`) avec son prix et ce que le joueur peut y faire.

Une parcelle s’ouvre comme un bourg (`ParcelView`) : terrain et bâtiments au centre, région floutée derrière, une étiquette par emplacement. Toucher un bâtiment ou un emplacement ouvre sa fiche ; toucher le titre donne le terrain, les statistiques, le devis et la vente. Les flèches passent d’une parcelle à l’autre, « ‹ Continent » ramène à la carte.

Le bouton « Serveur 1 · changer » du globe ouvre « Choisis ton serveur » (`ServerPicker`, `empire/ui/server_picker.gd`) : une carte par monde, avec sa vitesse, ses joueurs, ses parcelles libres et la progression du joueur. La liste vient de `GET /v1/worlds` et de la variable `WORLDS` de la passerelle.

**Style des fenêtres.** Les barres et toutes les fenêtres suivent le style « nuit et or » ([EW-069](docs/EW-069.md)) : `UiNight` pour les couleurs et les boutons, `NightWindow` pour une grande fenêtre, `NightPopup` pour une petite fenêtre accrochée à son bouton, `NightDialog` pour un devis ou une confirmation, `NightKit` pour les pièces communes. `UiTheme` garde les tailles d’écran et l’habillage du monde et du bourg.

Gestes, états, mesures, comparaison avec la maquette et tests : [docs/EW-068.md](docs/EW-068.md).

## Phase 2g — Interaction avec une parcelle (carte → fiche → vue détaillée)

Flux : clic sur une parcelle de la carte → fiche d'information (HUD) → **VOIR LA PARCELLE** → vue détaillée interactive → **Carte** (retour au continent de la parcelle).

- Fiche (`Hud.show_parcel`, contenu fourni par `main._plot_sheet`) : région, terrain, type, rang, propriétaire, prix et boutons selon l’état de la parcelle.
- Vue détaillée (`ParcelView`) : le bourg et ses fiches (EW-068). Terrain libre ou occupé : consultation, achat ou enchère depuis le titre.
- Captures : `--select PID` (fiche), `--parcel-view PID --section building_card|production|team|upgrade|stats|details…`, `--back`.

## Phase 2h — Vue parcelle « terrain + entreprise » (remplace la carte du monde)

- `ParcelScene` (`empire/ui/parcel_scene.gd`) : terrain vu de dessus, bâtiment au centre, animé (fumée, fenêtres allumées, employés qui portent des caisses, grue pendant les travaux). Le bâtiment évolue avec son niveau : atelier (1) → annexe, 2e cheminée, clôture et 4 parcelles exploitées (2) → grand complexe avec tour, panneaux solaires et 6 parcelles exploitées (3). Décor propre à chaque famille.
- Menu du bas (dans la vue) : **Monde · Parcelles · Production · Employés · Améliorer · Entreprise** (terrain nu : Construire / Entreprise ; parcelle libre : Terrain).
- **Production au choix** : chaque bâtiment a une liste `recipes` (buildings.json) ; **rien ne démarre tout seul** (ni la construction, ni l'affectation d'un employé) : le joueur lance la production avec `StartProduction {parcel_id, line, recipe, count}`. Les intrants sont consommés au démarrage de chaque unité.
- **Améliorations avec travaux** : `UpgradeBuilding` débite le coût et lance des travaux (`levels.json` → `building.upgrade_hours` = 0/0/12/36 h de jeu) ; pas de production pendant les travaux ; niveau appliqué à la fin (événement `BuildingUpgraded`).
- **Entreprise (stats)** : société, entreprise, bâtiment (compteur `cycles` par bâtiment).
- Captures : `--parcel-view PID --section production|team|upgrade|stats|parcels`, `--level N`.

### Niveaux de bâtiment 1 → 10
`levels.json` → `building` : `max_level` 10, bonus de production +0,25 par niveau (×1 → ×3,25), coûts et durées de travaux croissants (12 h → 7 j), niveau de société requis de 1 à 18. Le dessin (`ParcelScene`) grandit sans palier brutal : dépendances (niv. 3/5), cheminées (1/4/8), clôture (4), silos (5/8), drapeau (6), panneaux solaires (7+), camion d'expédition (8), antenne (9), tour de verre + héliport (10) ; 2 → 4 → 6 parcelles exploitées autour.

### Lignes de production, postes et files (Phase 2i)
- Un bâtiment a des **lignes** (`levels.json` → `building.lines` : 1 jusqu'au niv. 3, 2 au niv. 4-6, 3 au niv. 7-9, 4 au niv. 10) et des **postes** d'employés (`staff_slots` : 2 → 8) répartis librement sur ses lignes (`AssignEmployee {employee_id, building_id, line}`).
- Chaque ligne porte **un seul ordre à la fois** : `StartProduction` (refus : `line_busy`, `no_staff`, `invalid_count`, `unknown_recipe`, `upgrading`, `too_long`), `RemoveOrder {parcel_id, line, index}` pour l'arrêter. Durée d'un ordre plafonnée à `max_order_hours` (sales.json, 24 h réelles par défaut) : au-delà, `too_long`. Plus de production continue (les anciens ordres continus sont arrêtés au chargement d'une sauvegarde). Les intrants de chaque unité sont consommés au démarrage de l'unité, et ceux de l'unité en cours rendus si on arrête l'ordre (voir « Production et ventes progressives »).
- Une ligne sans employé est en pause ; plusieurs employés sur une ligne la rendent plus rapide (rendements dégressifs), un par ligne permet plusieurs productions. De nouvelles lignes (vides) apparaissent à la fin des travaux.
- Captures : `--level N --queue`.

## Phase V1-1 — Jouabilité mobile
- Globe : pincement à deux doigts et inertie au lâcher. Carte d’un continent : glisser, avec inertie ; échelle fixe.
- Listes : défilement tactile avec zone morte (pas de clic accidentel), barre plus large, boutons ≥ 58 px.
- Retour : bouton Retour Android / Échap ferment dans l'ordre dialogue > marché > employés > entreprises > vue parcelle > fiche > continent.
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
- Paramètres (EW-043) : roue crantée → `SettingsPanel` (`empire/ui/settings_panel.gd`, hérite d'`InfoPanel` pour ses seuls signaux ; les autres fenêtres génériques ne changent pas). En-tête fixe (roue, titre, onglets **Général** / **Compte** centrés, soldes réels en ducats et jetons, croix). **Général** est généré depuis `GameSettings.SCHEMA` : sélecteur exclusif `ui_scale` (Auto / Normale / Réduite), interrupteurs `reduced_motion`, `show_tutorial`, `music`, `sound` et, dans l'application Android, `notifications` (toute la ligne est activable) ; ajouter une ligne au schéma suffit. À droite, l'encadré de raccourcis (Échap, loupe, molette, clic glissé ; commandes tactiles sur téléphone) avec un décor dessiné sur la texture du monde (`monde.webp`), sans seconde carte. **Compte** : avatar, pseudo, niveau et compagnie réels, « Modifier mon profil » (fiche existante), « Compte et confidentialité » et « Changer de compte » selon `_settings_buttons()` (masqués en solo / session imposée), et « Nouvelle partie » isolée en bas avec sa confirmation (Échap, retour système, Annuler ou clic extérieur la referment sans rien effacer ; seule « Effacer et recommencer » émet l'action `reset`). Un changement émet `setting_changed` une seule fois ; `main.gd` l'applique (`GameSettings.set_value`, tutoriel, `apply_ui_scale`) puis rappelle `show_settings`, qui met la fenêtre à jour sur place (onglet, défilement et focus conservés). PC : 80 % × 80 % centrée ; téléphone paysage : presque tout l'écran dans la zone sûre. Sous les raccourcis, « Crédits et licences » ([EW-070](docs/EW-070.md), `empire/ui/credits_page.gd`) ouvre les sources et leurs licences dans la même fenêtre ; Échap et Retour reviennent à Général. Tests : `empire/tests/run_settings_tests.gd` ; captures : `tools/screenshot.gd --settings [compte|confirm|credits] [--phone]`.
- Monnaie : finalement `$` (l'emoji 💲 s'affichait en carré).

## Phase V1-6 — Marché refondu
- Onglet « Produits » (au lieu de « Matières premières »), recherche texte (nom, vendeur, spécialité), tri : catégorie / prix ▲▼ / nom / quantité-niveau, filtre de catégories + « Managers ».
- Offres : quantité, prix unitaire et total, écart au cours, vendeur, durée avant renouvellement (offres PNJ renouvelées chaque minuit de jeu).
- Annonces du joueur : durée de 72 h (`ListingRules.LISTING_HOURS`), « Expire dans … », bouton PRIX (`RelistListing` : nouveau prix + durée renouvelée), expiration automatique qui rend le stock / l'employé (`ListingExpired`).
- Pas de notion de qualité sur les produits dans le jeu actuel : le tri « niveau » s'applique aux employés (valeur/rareté).

## Phase V1-7 — Carte : légende et filtre
- Légende toujours visible en bas à droite de la carte d’un continent : Libre, Enchère, À toi, Niveau requis. Un badge donne le rang (S → H) des parcelles accessibles.
- **Filtre de parcelles** (`empire/ui/parcel_filter.gd`) : un bouton « Filtrer les parcelles », sous la barre du haut ou sous le sélecteur de continent, déroule une liste à trois onglets — **État** (À toi / Achetable / Enchère / Verrouillé), **Type** (les six familles : agriculture, extraction, transformation, industrie, commerce, services) et **Rareté** (S → H, en badges). Chaque ligne affiche ou masque l'élément sur la carte : une parcelle disparaît si son état ou sa rareté est masqué, ou si tous ses types le sont (une parcelle à deux types reste tant que l'un des deux est affiché). Les parcelles masquées ne sont ni dessinées ni touchables, la parcelle sélectionnée reste visible, « Tout afficher » rétablit tout. Le bouton indique « Filtre actif · n masqués » ; il est présent sur le globe comme sur un continent, pas dans la vue parcelle. **Les nombres de parcelles disponibles suivent le filtre** : étiquettes du globe (`main.gd` `_update_counts`, règle commune `ParcelFilter.hides`). Les lignes affichées sont teintées d'accent avec une case cochée, les lignes masquées sont grisées avec une case vide ; un clic à côté ou Retour/Échap referme la liste. Le choix est conservé d'un continent à l'autre pendant la session. Capture : `tools/screenshot.gd --open Europe --filter "state=locked;family=commerce;rarity=G,H;open=rarity"`.
- Le nom d’une parcelle s’affiche au survol, et dans sa fiche.

## Phase V1-8 — Classement & bases sociales
- `RankingRules` : entrées au format commun (niveau, valeur des entreprises, chiffre d'affaires, fortune, entreprises, parcelles) pour le joueur et 7 sociétés simulées déterministes qui progressent avec le temps. Des joueurs réels s'ajouteront dans `entries` sans toucher à l'écran.
- Écran Classement (`InfoPanel.show_ranking`) : critères au choix, FICHE publique de chaque société. Le chiffre d'affaires cumulé (`society.sales_total`) est enregistré à chaque vente.

## Phase V1-9 — Tutoriel pas à pas (remplace l'ancienne carte d'aide)
- Au lancement d'une nouvelle société : écran de bienvenue (« Commencer le tutoriel » / « Passer le tutoriel »). Les parties déjà commencées reprennent directement à leur étape.
- 15 étapes dans `empire/data/tutorial.json` (carte, profil, parcelle, entreprise, construction, matières premières, recrutement, affectation, lancement, **énergie**, **entrepôts**, vente, amélioration, **recherche**, suite). Champs : `title`, `text`, `check` (condition de réussite, voir `TutorialRules`), `targets` (éléments à entourer, du plus précis au plus général), `lock` (écran verrouillé sauf la cible), `wait` / `wait_text` (attente explicite : rien à vendre tant qu'aucun cycle n'a livré, travaux d'amélioration en cours).
- `TutorialGuide` (`empire/ui/tutorial_guide.gd`, couche 36) : halo lime + flèche sur la cible, reste de l'écran assombri et verrouillé (4 volets autour de la cible : le clic sur la cible passe, le reste est bloqué), carte « Tutoriel · étape n / 15 » avec « Passer l'étape » (ou « OK » pour une étape manuelle) et « Quitter le tutoriel », placée sans recouvrir la cible ni le menu du bas. Une cible n'est désignée que si elle est visible **et atteignable** (aucune fenêtre ne la recouvre) ; sans cible atteignable, ni halo ni verrou : le joueur n'est jamais bloqué.
- Cibles = meta `tut` posée sur les boutons de l'interface (menus `nav_<id>`, `hud_profile` / `hud_energy` / `hud_search`, `build`, `hire`, `assign`, `upgrade`, `publish`, `panel_close`, `modal_close`…) ou meta `atlas_action` (`action_acquire`, `action_open`…). Ajouter une étape = une ligne JSON (+ une meta si le bouton n'en a pas, + une condition dans `TutorialRules` si nouvelle).
- Progression sauvegardée (`GameSettings.tutorial_step`), remise à zéro par « Nouvelle partie » ; « Quitter » = `show_tutorial` à faux, réactivable dans Paramètres › Aide de jeu.
- Contrôles : `tools/tut_tour.gd` (parcours automatique qui clique chaque cible et journalise l'étape → cible → verrou, à lancer avec `--headless --fixed-fps 60`), tests d'interface `_run_tutorial`, captures `--tuto welcome|N` dans `tools/screenshot.gd`.

## Phase V1-10 — Énergie, catégories par niveau, bâtiments d'entreprise
- **Entrepôt** : la fiche du bâtiment d'entreprise « Entrepôt » (vue parcelle) liste le stock de l'entreprise (quantité / capacité par produit).
- **Énergie par parcelle** (`EnergyRules`, `levels.json` > `energy`) : chaque cycle de production consomme de l'énergie au lancement (durée × 10 × coefficient de famille, soit 40 pour un cycle de blé) ; chaque livraison de contrat aussi (1 énergie pour 10 unités, prélevée sur les parcelles de l'entreprise, −3 % par niveau de pôle logistique) et n'est effectuée que dans la limite de l'énergie disponible. **Pas assez d'énergie = pas de production** : `StartProduction` est refusé (`no_energy`) si la réserve ne couvre pas l'énergie de TOUTE la commande ; la modale affiche l'énergie nécessaire (« − 40 énergie ») et plafonne « Max » à ce que la réserve permet. Les livraisons de contrat suivent la même règle. Recharge automatique chaque heure = base de recharge des lignes (`regen_milli_per_line_hour` = 2,5 par ligne agricole, coût ×2 mais recharge ÷2 par rapport à avant) × coefficient de famille × couverture ; couverture = 70 % + longévité de la partie (+1 %/jour de jeu, max +20 %) + rétention (+2,5 % par jour de connexion consécutif, max +20 %, commande `CheckIn`) + pôle logistique. Capacité = 100 + 40 par niveau de bâtiment. Le joueur n'a rien à faire ; la vue parcelle affiche la jauge et la raison d'un arrêt (« En attente d'énergie »).
- **Catégories débloquées par niveau** (`levels.json` > `family_unlock_level`) : agriculture 1, extraction 5, transformation 10, industrie 15, commerce 5, services/tech 25. Verrouille la société de départ, l'achat de parcelles (`family_locked`) et la construction.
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
- **Vente aux PNJ** (`StartSale` / `CancelSale`, 1 énergie pour 10 unités comme les contrats, voir « Énergie au lancement ») : X unités à un prix libre ; vitesse = vitesse de base du produit × courbe du niveau du bâtiment (`sales.json > level_curve_permille`) × bonus managers/bureau × facteur de prix. Plus de valeur fixe universelle.
- **Contrats** (`ProposeDeal` / `AnswerDeal` / `CancelDeal`) : proposés depuis Social → fiche d'une société ; gérés dans Social → Mes contrats (jamais dans le menu principal). Première livraison à l'acceptation, puis toutes les 24 h. Un manquement (stock, énergie de livraison, fonds) annule le contrat, sans pénalité, avec notification. 5 actifs et 2 propositions en attente au maximum. Un camion décoratif tourne sur la parcelle concernée tant qu'un contrat est actif.
- Captures : `--contracts`, `--deal role:produit:qté:prix`, `--sales-view`, `--stock id:qty`, `--sale produit:qté:prix`, `--missions`.

## Rétention : Missions, récompense quotidienne, « Pendant ton absence »

- `empire/data/retention.json` : calendrier de 7 jours (argent + XP, énergie pleine aux jours 4 et 7), plafond hors ligne (12 h réelles).
- `ClaimDaily` (une fois par jour, série gérée par `CheckIn`). L'écran Missions ne contient plus que la récompense quotidienne.
- `LocalAuthority.apply_offline` fait avancer la partie du temps passé hors ligne (plafonné) et le résumé s'affiche à l'ouverture ; `touch` mémorise la dernière activité.
- Captures : `--missions`, `--sales-view`, `--stock id:qty`, `--sale produit:qté:prix`.

## Onglet Missions flottant
Petite languette carrée (icône étoile) en haut à droite sous la roue crantée, visible seulement sur la vue carte du monde (`empire/ui/missions_dock.gd`) : ouvre un panneau coulissant avec la récompense quotidienne (pastille rouge quand elle est récupérable). 
## Notifications
La cloche en haut à droite (à la place de l'ancienne enveloppe) ouvre le panneau **Notifications** (`notifications_panel.gd`, fermeture par clic extérieur / Échap) ; sa pastille rouge donne le total de non lues (« 99+ » au-delà). `NotificationCenter` (`empire/services/notification_center.gd`, alimenté par `main.gd`) regroupe : **messages privés** (une entrée par conversation non lue, retirée dès qu'elle est lue dans le tchat), **fin de production** (nouvel événement `ProductionOrderDone`, une fois par commande terminée), **travaux** (bâtiment, siège), **ventes** (bâtiment de vente, annonces), **contrats**, **formations**, **finances** (salaires impayés) et **événements** (niveau atteint). Un clic sur une entrée l'ouvre au bon endroit (conversation, parcelle du bâtiment, menu). Des **pastilles** apparaissent aussi sur les menus du bas (Entreprises, Marché, Employés, Finance, Social = messages) et disparaissent à l'ouverture du menu (`HUD.set_nav_badge`). L'historique (60 entrées max) vit le temps de la session ; les demandes d'amis rejoindront le même centre (`push("friend", …)`) quand ce système existera. **EW-042** : la fenêtre est désormais une liste unique groupée par jour (Toutes / Non lues, « Tout marquer comme lu »), sur sa propre couche (36, au-dessus de la loupe et du tchat). Les **messages privés n'y figurent plus** : la cloche, le filtre « Non lues » et l'état vide ne comptent que les alertes (`NotificationCenter.alerts()` / `alert_unread_total()`), tandis que les conversations, `set_messages()` et le badge Social gardent leurs règles. Ouvrir la fenêtre ne marque rien comme lu ; une ligne se lit à l'activation (`mark_read`), « Tout marquer comme lu » ne touche pas aux messages. Tests : `empire/tests/run_notifications_tests.gd`. Capture : `tools/screenshot.gd --notif-demo [panel|empty|unread] [--phone]`.

## Icônes et appareils
Les icônes du HUD ne sont plus des glyphes de police : énergie (éclair) et flèche de la languette du tchat sont des pictogrammes Atlas dessinés (`empire/atlas/pictogrammes`, `UiIcon`), comme la cloche. Pour les signes restants dans les textes (flèches, ✕, ✓, ★, ▲▼…), `UiTheme.install_symbol_font()` ajoute en secours un sous-ensemble de DejaVu Sans (`empire/fonts/symboles.ttf`, licence libre : `LICENSE-DejaVu.txt`) : l'affichage ne dépend plus des polices de l'appareil (Web, mobiles).

## Profil
**Onglet profil du HUD** (`hud.gd`, `set_identity`) : avatar de profil rond choisi parmi 100 (initiale si aucun avatar choisi), modifiable par le bouton « Changer d'avatar » du profil (`avatar_picker.gd`, grille des 100 avatars ; en ligne : compte via `/v1/account/update`, en solo : commande `SetAvatar` stockée sur la société), pseudo du compte (nom de la société en solo) et, dessous, « Niv. N » avec la barre d'expérience. Cliquer sur le profil (en haut à gauche) affiche le niveau, la barre d'expérience et une frise horizontale « Déblocages par niveau » (défilement latéral, niveau actuel en jaune : bâtiments, catégories, raretés, améliorations).

## Direction visuelle « Atlas de terrain »
Appliquée à tout le jeu via `empire/ui/ui_theme.gd` (palette sombre vert-bleu, texte crème, action vert lime #CEF071, boutons rectangulaires rayon 4 / bord 1 / relief 2, texte en casse normale, focus clavier #A4DBEE). Les noms de constantes historiques sont conservés : aucun écran ni mécanisme n'a changé de logique.
- **Fiche de parcelle** (`hud.gd`, `show_parcel`) : panneau à droite, ordre métier › parcelle › disponibilité › détails › aide › actions. « Acquérir » affiche la pièce à gauche et le prix à droite ; états achetable / verrouillé (cause réelle : niveau ou fonds) / « À toi » (Ouvrir la parcelle). En 844×390 les métadonnées se replient derrière « Détails du terrain ». L'aide du tutoriel occupe un emplacement réel au-dessus des actions (`Hud.help_slot()`), avec OK / Passer, Replier et Masquer.
- **Production** (`parcel_view.gd`) : une carte par ligne (Libre / En production · % / En pause · cause), bouton « Démarrer une production » → modale (`order_dialog.gd`).
- **Tests d'interface** : `godot --headless --path . --script res://empire/tests/run_ui_tests.gd` (clic réel au centre de « Acquérir » aux deux résolutions, un seul débit, états verrouillé / possédé, quatre états de production).
- **Captures** : `tools/screenshot.gd --size 844x390` (à lancer avec `--resolution 844x390`). Dossier `captures/` ignoré par Godot (`.gdignore`), donc hors export.

## Contrats : récurrence et ressources
- À l'envoi, le joueur choisit la récurrence : **ponctuel** (une livraison puis contrat terminé), **tous les jours** (24 h) ou **chaque semaine** (168 h).
- Impossible d'envoyer (ou d'accepter) un contrat sans les ressources de la première livraison : stock et énergie pour le vendeur, argent pour l'acheteur. Une proposition reçue reste en attente tant qu'on ne peut pas honorer la première livraison.
- Contrat récurrent actif : si une échéance manque de stock, d'énergie ou d'argent, le contrat n'est pas rompu, la livraison est reportée à l'échéance suivante (compteur « Livraisons reportées »). Toujours sans pénalité.

## Production, stock et ventes : trois vues reliées
Depuis une exploitation (`ParcelView`), un sélecteur propose **Production** (ou **Rayons** pour un bâtiment de commerce), **Stock et ventes** et **Vue des flux** ; le diorama reste visible.
- **Production** : une carte par ligne. Ligne libre : « Démarrer une production » ouvre une **modale** (produit, quantité, boutons 10 / 50 / 100 / Max, « Durée : … » recalculée en direct, plafond 24 h de jeu, « Lancer la production »). Ligne occupée : produit, avancement, reste, « Arrêter ». Une ligne en pause affiche la cause et l'action utile (affecter un employé ; intrant manquant / stockage plein → « Voir le stock »). Même modale pour lancer une **vente** depuis un bâtiment de commerce (durée selon le produit, le prix et le niveau, plafonnée par `max_order_hours`).
- **Stock et ventes** (`empire/ui/product_sheet.gd`) : toucher un produit (stock de l'exploitation ou du marché) ouvre sa fiche : stock disponible, cours, quantité et prix unitaire (centimes entiers, `ProductSheet.parse_cents`), canaux Marché / Commerce calculés depuis le catalogue, les bâtiments possédés et leurs emplacements, raison d'indisponibilité, total potentiel, validation locale puis revalidation par l'autorité. Suivi : annonces (restant, échéance, vendu/encaissé grâce à `qty0/sold/earned` stockés sur l'annonce, retrait, remise en vente) et rayons (vendu, restant, cadence, encaissé bonus compris, cause d'un écoulement nul, « Retirer du rayon »). Depuis le panneau Marché, la même fiche s'ouvre dans `SaleOverlay`.
- **Vue des flux** (`empire/ui/flow_view.gd`) : Ligne de production → Stock de la société → Marché / Commerce, quantités réelles, canal incompatible en pointillés avec sa raison, choix de la source/du rayon ; chaque étape ouvre la bonne vue présélectionnée, `←` / Échap / retour Android restituent le contexte. Aucun transport automatique.
- Rafraîchissement par événements (`ProductionQueued` ajouté) ; le focus, le curseur et la saisie en cours survivent aux ticks (brouillon partagé `draft`).
- `UiTheme` : helpers adaptatifs `window_size / compact_mode / design_k / fs / sp / tap` (compact < 1100 px de large, cibles ≥ 44 px).
- **Version téléphone (paysage)** : sous 1100 px CSS de large (`compact_mode` ; dans le navigateur la taille du canvas est divisée par `devicePixelRatio`, voir `UiTheme.pixel_ratio`), les fenêtres Entreprises, Employés, Marché, Classement, Profil, Paramètres, Contrats et les sections de la fiche de parcelle passent par `UiTheme.mobile_fit` : polices ≥ 12 px réels, boutons / champs / puces ≥ 44 px, icônes agrandies, fenêtre large (`modal_w`, 84 % de l'écran), commençant sous la barre du haut (`modal_top`) et zone défilante bornée à l'écran (`modal_h`). Les lignes reconstruites après coup sont adaptées aussi. Sur grand écran, ces helpers rendent exactement les tailles d'origine (test dédié dans `run_ui_tests.gd`). Un composant dessiné sur mesure s'exclut avec `set_meta("mfit_skip", true)`.
- **Fenêtre de production sur téléphone en paysage (EW-029)** : la rubrique Production d'un bâtiment s'ouvre en fenêtre quasi plein écran (marge extérieure régulière de 10 px de maquette, centrée, couche 38 : elle recouvre la barre du haut, le tchat et la recherche) au lieu du volet latéral. Les deux écrans reproduisent les maquettes de référence « Champ de blé » (palette, cotes et proportions relevées, mises à l'échelle de l'écran ; planchers de 38 px réels pour les commandes tactiles et 11 px pour le texte) avec les polices Poppins et Playfair Display (licence OFL, `empire/fonts/`). Le cadre est un composant réutilisable, `ScreenModal` (`empire/ui/screen_modal.gd`) : en-tête (icône du bâtiment, titre serif, niveau « niv. 3/10 », sous-titre parcelle · rang · cadence, onglets segmentés Production / Stock et vente / Vue des flux, ducats, jetons, croix), corps, pied (statut à gauche, actions à droite) ; `setup`, `set_tabs`, `set_wallet`, `set_status`, `add_footer_button`, `set_body_padding`, `body`, et les briques `ScreenModal.text/box/rule/style_button` réutilisables par les autres écrans. **Écran 1, lignes** (`ParcelView._screen_lines`) : une grande carte par ligne (4 au maximum, les lignes pas encore débloquées sont verrouillées avec leur niveau de déblocage), état, produit, avancement, bonus parcelle ; pied : « Statut actuel : … · Ligne N sélectionnée » et « Lancer la production » (ou « Affecter un employé », « Arrêter » / « Accélérer »). **Écran 2, configuration** : `OrderDialog` passe en mode fenêtre (`ctx.screen`) avec deux colonnes : produit (ligne, famille, illustration, nom, type) à gauche ; quantité (− / saisie / +, ×10, ×50, ×100, Max, « Max. du lot »), durée (cadence incluse), énergie (disponible / réserve), valeur estimée et stock actuel, terrain favorable à droite, réparties sur toute la hauteur. Aucune règle de production, de durée ni de coût n'est modifiée : la valeur et le stock viennent des fiches « Stock et vente » existantes. Grand écran et mode vente inchangés. Le devis « Accélérer » ouvert depuis cet écran passe sur une couche 39 (`main.gd` `_boost_layer`) pour rester au-dessus de la fenêtre (couche 38). Capture : `tools/screenshot.gd --parcel-view N --section production [--assign-starter N] [--dialog 50]`.
- **APK Android à partager** : workflow GitHub Actions `android-apk.yml`, à lancer à la main (Actions › « APK Android à partager » › Run workflow). Il installe Godot 4.7.2 et ses modèles Android, signe avec une clé de débogage créée à chaque exécution, applique `export_presets.cfg` (arm64 + x86_64) et publie `EmpireWorld.apk` dans les artefacts de l'exécution (archive zip à décompresser). L'APK s'installe hors Play Store (sources inconnues) ; la clé changeant à chaque exécution, il faut désinstaller l'ancienne version avant d'installer la nouvelle. Le numéro de version est `version/code` dans `export_presets.cfg`.
- **Boutique premium sur téléphone en paysage (EW-030)** : refonte purement visuelle de `PremiumShop` (`empire/ui/premium_shop.gd`) d'après les maquettes Stitch (`reference/stitch_shop/`), active seulement sur téléphone en paysage (`_phone` : `compact_mode()` et fenêtre plus large que haute) ; grand écran et portrait inchangés (`_build_desktop`, code d'origine). Cadre quasi plein écran (marge 12 px de maquette), en-tête (titre « Boutique » Playfair, onglets segmentés Packs / Employés / Ducats / Skins / Jetons, soldes ducats et jetons, croix), cartes `#1D2937` à bordure fine (dorée pour les offres à la une), bouton de prix doré pour un achat en jetons, discret pour un paiement en euros (en vente depuis EW-070 quand le serveur l'ouvre, voir plus bas). Packs : trois colonnes, visuel, titre, puces, prix. Employés, Ducats, Jetons : autant de colonnes que d'offres réelles (3 à 5, défilement horizontal au-delà), carte centrée ; le pack d'employés montre un paquet de cartes sans portrait ni rang (l'employé est tiré au sort à l'achat) et le choix 1 / 2 / 3 employés est conservé. Skins : l'original et quatre décors de parcelle ([EW-070](docs/EW-070.md), lot 10). Aucun badge (« Populaire », « +10 % »…) tant que le jeu n'en prévoit pas. Fenêtres de confirmation et de recrutement : même structure, couleurs et polices alignées sur la palette `ScreenModal`. Achats, prix, monnaies, jetons, ducats, stocks, conditions, serveur et sauvegardes ne sont pas touchés (mêmes membres `_tabs`, `_cards`, `_scroll`, `_buttons`, `_selector`, `_empty`, mêmes noms `CloseShop`, `Price`, `TokenPrice`, `ConfirmPurchase`…). Capture : `tools/screenshot.gd --shop [Packs|Employés|Ducats|Skins|Jetons]`. Test : `run_premium_shop_tests.gd` (en headless, `-- --844x390`, `-- --1920x1080` ou 740×360 par défaut).
- **Textes et boutons agrandis sur téléphone** : `UiTheme.MOBILE_BOOST` (1,15) s'applique à toutes les tailles passées à `UiTheme.fs` en mode compact (barre du haut, menu du bas, vue parcelle…). Boutons de zoom, bouton Monde, languette Missions, fiche de région, légende de la carte (`legend_top / legend_scale / legend_bottom`) et filtre de parcelles suivent, et se placent sous la barre du haut agrandie. Grand écran inchangé.
- **Tchat sur téléphone** (mode compact) : un tiers de la largeur de l'écran au plus et toute la hauteur (il recouvre la barre du haut tant qu'il est ouvert), textes à leur taille d'origine, en-tête et onglets plus compacts, saisie « Écrire… » ; la mise en page se recalcule dans `ChatDock._layout`. Grand écran inchangé.
- **Tchat et fenêtre réduite (navigateur PC)** : sous 1100 px de large, le tchat rétrécit avec la fenêtre (jusqu'à 60 % de sa taille, `ChatDock.shrink_for`) au lieu de garder une taille fixe ; inchangé dès 1100 px, sur téléphone en paysage et en portrait.
- **Languette du tchat** : elle n'apparaît que sur le globe ou sur la carte d'un continent. Elle est masquée dès qu'un onglet (Entreprises, Marché, Employés, Finance, Social…), une fiche de parcelle, la vue parcelle, la boutique, un réglage, une notification, le filtre, la recherche ou une fenêtre est ouvert (`main.gd` `_map_only_view`, `ChatDock.set_map_context`) ; le tiroir du tchat, lui, s'ouvre toujours depuis les messages et les profils. Taille : `ChatDock.TAB_WIDTH` (1,05, avant 1,25) × `TAB_HEIGHT` (1,4, avant 1,25) de la cible tactile.
- **Onglet Boutique** (`Hud._build_shop_tab`) : coin inférieur droit, plus gros que les onglets du bas, visible sur la carte (masqué dans la vue parcelle). Il n'a pas encore de contenu : il émet `nav_pressed("shop")` et main.gd répond « Bientôt disponible ».
- Outil de capture : nouveaux drapeaux `--pvset clé=val;…`, `--stock0`, `--overlay <pid>` (voir `tools/screenshot.gd`).
- Tests : `test_production_sales` (autorité) et bloc production/ventes de `run_ui_tests.gd` (vrais clics, 1920×1080 et 844×390).

## Entrepôts, formation, énergie commune et recherche
Source de vérité : le prompt « Entrepôts, formation, énergie commune et recherche ». L'interface affiche et envoie des commandes ; `LocalAuthority` valide, modifie l'état et sauvegarde.
- **Entrepôts par entreprise** (`StockRules`, `state.stocks {enterprise_id → {produit → qté}}`) : chaque cycle crédite l'entrepôt de l'entreprise propriétaire du bâtiment, capacité du pôle Entrepôt de **cette** entreprise (par produit). Un cycle qui ne trouve pas de place reste en attente (« Entrepôt plein »), rien n'est perdu. Lectures et mouvements sont centralisés : on prélève d'abord chez l'entreprise qui lance l'action (ou l'entrepôt d'où part la vente), puis chez les autres dans l'ordre des identifiants ; un prélèvement insuffisant ne change aucun solde. La provenance est conservée (`taken` des lignes, `src` des annonces et ventes) pour restituer le reliquat à l'origine à l'annulation ou l'expiration. Un achat sans destination va à l'entreprise de la famille du produit, sinon à la plus ancienne ; la capacité est vérifiée avant le paiement. Les sélecteurs affichent « Disponible au total » + détail par entrepôt ; la fiche entreprise affiche son propre stock (bouton « Vendre » depuis un entrepôt).
- **Formation** (« Former » sur la fiche d'un employé) : une compétence au choix, progression exacte avant validation (« Agriculture 62 → 63 »), coût, durée, effet sur le poste. Barème dans `empire/data/employees.json` → `training` : **coût = base_cents 5000 + (niveau de formation − 1) × step_cents 2000**, durée **24 h de jeu**, plafond de compétence **100**. Niveau de formation individuel (`train_level`, initialisé à 1, +1 par formation terminée, visible sur la fiche). L'employé quitte son poste pendant la formation (contribution suspendue) et le retrouve à la fin si l'affectation est encore valide ; formation et mise en vente s'excluent. Le prix n'est débité qu'une fois (`already_training`), le point n'est donné qu'une fois (rattrapage hors ligne inclus).
- **Énergie commune** : une réserve par joueur (`energy_pool`, millièmes ; plafond = Σ des plafonds des bâtiments, régénération = Σ des débits avec leurs bonus, × la vitesse de recharge réglée dans l'administration, 100 % par défaut), régénérée une fois par heure de jeu ; augmenter le plafond ne crée pas d'énergie ; tous les consommateurs et remboursements (cycles, annulations, contrats, recharge quotidienne) passent par elle. HUD « Énergie x/y » cliquable → fiche de détail (régénération par heure). Bug corrigé au passage : la recharge quotidienne comparait des flottants JSON à des entiers.
- **Recherche du HUD** (`SearchRules`, `SearchBar`, `SearchModal`) : barre centrale compacte, qui s'élargit au survol / focus / toucher, délai de 200 ms, seule la dernière requête met à jour le champ, casse et accents ignorés, flèches / Entrée / Échap. Quatre groupes (types de parcelles, joueurs du classement, produits en cours de production = lignes actives uniquement, produits en entrepôt) ; groupe ou aperçu ouvre la modale de TOUS les résultats (paginée, 25 par page) ; chaque ligne a son bouton : « Voir sur la carte », « Voir la fiche », « Voir la ligne », « Ouvrir l'entrepôt ». La cible est revérifiée au clic.
- **Sauvegarde** : `SAVE_VERSION = 2`, `_load` accepte les versions 1 à 2 et `_migrate_state()` (idempotent) : ancien stock → entreprise de la famille du produit, sinon la plus ancienne, sinon conservé (clé 0) jusqu'à la première création ; quantités historiques (même au-dessus d'un plafond) et réservations conservées ; énergie = Σ des soldes de parcelles valides bornée par Σ des plafonds ; affectations, cycles et files conservés ; charger deux fois donne le même état. Bug corrigé au passage : `qty0/sold/earned` des annonces n'étaient pas relus.
- Tests : `run_tests.gd` (1520, dont `test_warehouses`, `test_training`, `test_shared_energy`, `test_migration_v1`, `test_search`) et `run_ui_tests.gd` (formation, recherche et tutoriel inclus). Captures : `--train`, `--energy`, `--search texte [--search-modal groupe]` dans `tools/screenshot.gd`.

## Production et ventes progressives (unité par unité)
Source de vérité : le prompt « les ressources augmentent au fur et à mesure… ». L'interface affiche et envoie des commandes ; `LocalAuthority` valide, modifie l'état et sauvegarde.
- Chaque recette décrit un lot de référence. Au rendement neutre, 100 blés en 4 h donnent une unité toutes les 144 s. Les durées administrées par recette sont en minutes. L’énergie et les intrants suivent les quantités du lot.
- **Dès qu'une unité est finie, elle est créditée** dans l'entrepôt de l'entreprise propriétaire (la place est vérifiée unité par unité : entrepôt plein = la ligne attend sans rien prélever ; une unité terminée qui n'a plus de place attend).
- **Intrants par unité** : prélevés au démarrage de CHAQUE unité (provenance mémorisée dans `taken`), par parts cumulées arrondies vers le haut : un lot complet coûte exactement la recette (ex. moulin 100 blés → 80 farines : 2, 1, 1, 2… blés). Sous-produits répartis par parts cumulées arrondies vers le bas.
- **Commandes en quantité** : `StartProduction {parcel_id, line, recipe, count}` — `count` = **nombre d'unités** (≥ 1 ; plafond `MAX_ORDER_UNITS` = 100 000, au-delà `invalid_count`), et durée ≤ `max_order_hours`. Une commande porte `left` (restantes), `made` (faites) et `qty0` (total).
- **Arrêt en cours de route** (`RemoveOrder`) : les unités déjà produites **restent en stock** ; les intrants de l'unité en cours reviennent à l'entrepôt d'origine, et la part d'énergie des unités non produites revient à la réserve.
- **Énergie au lancement** : `StartProduction` et `StartSale` débitent d'un coup l'énergie de TOUTE la commande (`energy_paid`, noté sur la commande ou la vente), ou refusent (`no_energy`) sans rien prendre. Plus aucun débit ensuite : une réserve vide n'arrête pas ce qui est lancé. `RemoveOrder` et `CancelSale` rendent `energy_paid × reste ÷ quantité` (l'unité en cours compte comme non produite), dans la limite de la place dans la réserve. Une vente coûte 1 énergie pour 10 unités, moins la remise du pôle logistique sur le stock qui en dépend. Les commandes et ventes lancées avant cette règle n'ont pas `energy_paid` : elles finissent comme avant (énergie par unité, vente gratuite). Tests : `run_energy_tests.gd` et `server/test/admin_energy.test.js`. Réglages : [guide d'administration](docs/ADMINISTRATION_EW066.md).
- **Bonus** : rendement d'équipe × manager (production) × siège (gestion) × niveau du bâtiment = multiplicateur en ‰ (`ProductionRules.line_mult_permille`, même calcul pour le moteur et l'affichage) ; il **accélère** la production (durée d'une unité ÷ multiplicateur) sans changer ce que coûte une unité. Côté ventes : la qualité de vente (manager de vente + siège) accélère l'écoulement, le manager de vente et le niveau de société majorent l'encaissement.
- **Ventes aux PNJ** : les rayons étaient déjà progressifs ; les **annonces du Marché** le sont maintenant aussi : flux régulier à chaque heure de jeu (accumulateur `acc` par annonce, plus de tirage aléatoire de 30–100 % du reste). Débit = vitesse de vente du produit (`sale_speed_milli`, sinon débit de fabrication de sa meilleure recette : `Ruleset.market_flow_milli`) × qualité de vente × facteur de prix (table `price_speed_permille` de `sales.json` : moins cher = plus vite, trop cher = 0). Les ventes d'employés restent un tirage unique.
- **Interface** : la commande se saisit en **quantité** ; juste sous le champ s'affichent les contreparties (intrants avec stock, énergie, produits obtenus, durée en temps de jeu et réel, « 1 produit toutes les X s », bonus appliqué). Le formulaire de vente affiche en dessous le total encaissé (bonus compris) et le débit / durée d'écoulement. Barres d'avancement : unité en cours et commande (unités faites / total, temps restant) ; ventes : barre « vendu sur mis en vente ».
- **Sauvegarde v3** : `SAVE_VERSION = 3` ; `_migrate_production()` convertit une v1-v2 (cycles entiers) : cycle en cours → unités déjà faites (`progress × lot / cycle_hours`) créditées, intrants du reste rendus au prorata, `left` en cycles → unités ; files, affectations et progression conservées.
- Tests : `run_tests.gd` (1603 vérifications, dont `test_unit_production`, `test_migration_v3`, `test_market_flow`) et `run_ui_tests.gd` (266, formulaire de commande et fiche de vente inclus). Captures : `--order pid:ligne:recette:qté[:remplace]`, `--advance-after h`, `--notuto` dans `tools/screenshot.gd`.

## Monde multijoueur persistant (premier monde)
Deux joueurs (mobile/PC) partagent un même monde qui continue sans eux. Détail, protocole, déploiement VPS/Neon/TLS : **`docs/MULTIJOUEUR.md`**. **Le jeu démarre en ligne par défaut** (session gardée sur l'appareil, écran de connexion sinon, pas de repli silencieux en solo) ; le solo reste un mode de développement (`--solo`, `LocalAuthority` et sauvegarde locale v4, compatible avec les parties v3 de même géographie). URL du serveur : `--server` › `EMPIRE_SERVER` › `empire/data/online.json` (aujourd'hui le staging `https://staging.empworld.fun`, voir `docs/STAGING.md`).
- **Architecture** : client Godot (`RemoteAuthority`) ⇄ HTTPS/WSS ⇄ passerelle Node (`server/`) ⇄ serveur de monde Godot headless (`tools/server.gd`, règles du dépôt) + PostgreSQL (local ou Neon). Les calculs économiques restent dans Godot ; PostgreSQL fait foi (une transaction par commande, `BuyListing` protégé contre les achats simultanés, `command_id` durable par monde et compte).
- **Démarrer en local** (`cd server && npm install && cp .env.example .env`, puis) : `npm run db:local` · `npm run godot` · `npm start` · clients : `godot --path . -- --server http://127.0.0.1:8080 --user alice --password … --register --email alice@example.test --company Atlas` (idem `bruno`). Sans `--user/--password` : session gardée reprise, sinon écran de connexion.
- **Client** : `Authority.send(cmd, on_done)` (non bloquant : « en attente » → accepté/refusé avec motif), bandeau « Reconnexion au monde… » dans le HUD, annonces et parcelles des autres joueurs dans le Marché et la carte ; versions du client et du serveur dans **Paramètres → Général** (`tools/stamp-build.ps1` avant export, voir `docs/MULTIJOUEUR.md`) ; Classement, recherche et fiches Social = les vrais joueurs du monde (profil public minimum : nom, niveau, fortune, valeur des entreprises, chiffre d'affaires, entreprises, parcelles ; plus de sociétés simulées en ligne).
- **Tests** : `cd server && npm test` (pile réelle PostgreSQL + Godot + service : parcours à deux, concurrence, reprise après coupure, monde vide, isolation, client Godot réel — 10 tests) ; `run_multi_tests.gd` (86), `run_solo_reload_tests.gd` (16) ; les suites existantes restent vertes (`run_tests.gd` 1603, `run_ui_tests.gd` 266).
- **Déploiement** : exemples sans secret dans `server/deploy/` (Caddy, systemd, variables). Parcours graphique à deux comptes : `server/scripts/ui-journey.sh`.

## Publication (EW-070)
Suivi des lots : `docs/EW-070.md`.
- **Textes légaux et comptes** : CGU, CGV, mentions légales et confidentialité sur `/v1/legal/<texte>`, acceptation datée, demande de suppression dans le jeu et sur le web. L'identité de l'éditeur se saisit dans l'administration, jamais dans le dépôt. `docs/COMPTES.md`
- **Paiements en euros** : Google Play sur Android, Stripe sur le web. Le serveur seul crédite. La vente est fermée par défaut. `docs/PAIEMENTS.md`
- **Google Play** : workflow manuel « Google Play », qui produit l'AAB signé. `docs/GOOGLE_PLAY.md`
- **Sons et musique** : fichiers CC0 dans `empire/audio/`, lecteur `empire/services/game_audio.gd`, réglables dans les Paramètres. `empire/audio/LISEZMOI.md`
- **Bloquer un joueur** depuis le tchat, sa fiche ou les Paramètres ; **supprimer son compte** sous 7 jours, sans intervention. `server/src/blocks.js`, `server/src/deletion.js`
- **Notifications Android** des fins de production, de vente, de travaux et de formation, posées par le téléphone lui-même. `empire/services/local_notices.gd`, `tools/android/`
- **Skins de parcelle** achetés en jetons, purement décoratifs : `empire/data/skins.json`, `empire/atlas/skins/`. Vignettes de la boutique : `tools/bake_skin_previews.gd`
- **Production** : machine séparée, mise en ligne par étiquette, version minimale du jeu, sauvegardes, surveillance (`GET /v1/status`). `docs/PRODUCTION.md`
