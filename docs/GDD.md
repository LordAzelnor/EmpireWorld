# EMPIRE WORLD — Game Design Document (GDD)

> Version 0.1 — document fondateur. Les règles incertaines sont marquées **[DÉCISION D-xx]** : ce sont des propositions argumentées, à valider avant implémentation. Le registre complet des décisions est en section 12.

Documents associés : `ECONOMY.md`, `EMPLOYEES.md`, `MAP_AND_LAND.md`, `PROGRESSION.md`, `TECHNICAL_ARCHITECTURE.md`, `ROADMAP.md`.

---

## 1. Vision

**Empire World** est un jeu de gestion économique multijoueur persistant. Chaque joueur fonde une société, y installe une première entreprise sur une parcelle de terrain, puis insère le groupe dans des chaînes de production partagées avec les autres joueurs, recrute des employés uniques sur un marché libre, emprunte, investit et finit par peser sur l'économie d'une région puis du monde.

### Piliers de conception

1. **L'économie est faite par les joueurs.** Les PNJ stabilisent (liquidité minimale, demande de base) mais ne remplacent jamais le marché entre joueurs.
2. **Tout est connecté.** Aucun système isolé : une parcelle conditionne une production, qui exige des employés, qui coûtent des salaires, financés par des ventes ou un crédit, évalués par la bourse, qui débloquent la progression.
3. **Le temps travaille pour le joueur.** Le monde tourne même hors connexion ; ouvrir le jeu 2 minutes par session doit rester utile, y passer 2 heures doit rester riche.
4. **Sérieux mais lisible.** Interface colorée dans l'esprit de Clash of Clans (gros boutons, retours de gains immédiats) et carte du monde façon Grepolis, mais avec une lecture « tableau de bord » : chaque chiffre doit s'expliquer (« pourquoi mon rendement baisse ? »).
5. **Mobile d'abord.** Chaque écran est conçu pour le paysage tactile ; le PC est une extension (souris, raccourcis, vues plus denses), jamais l'inverse.

### Public cible et sessions

- Joueurs de jeux de gestion/idle/tycoon, 18-45 ans, sessions mobiles de 2 à 10 minutes, 3 à 8 fois par jour, plus une session longue (30 min+) sur PC ou tablette.
- Boucle de rétention : récolter/relancer, réagir au marché, négocier, optimiser.

---

## 2. Boucle de jeu

### Boucle courte (2-10 min)
Collecter la production → vendre / stocker → relancer les cycles → répondre aux offres et contrats → ajuster salaires/affectations.

### Boucle moyenne (1 jour réel ≈ 24 jours de jeu)
Analyser les marges → acheter ou vendre une parcelle → recruter/former → signer un contrat d'approvisionnement → lever un crédit pour agrandir.

### Boucle longue (semaines)
Intégrer verticalement une chaîne (matière → produit fini → commerce) → monter en niveau → entrer en bourse → influencer une région.

---

## 3. Les six familles d'activité

| # | Famille | Rôle dans l'économie | Dépend de | Fournit à |
|---|---------|----------------------|-----------|-----------|
| 1 | Agriculture | Matières organiques renouvelables (saisonnières) | Fertilité, eau, main-d'œuvre | Transformation, Commerce |
| 2 | Extraction | Matières non renouvelables (gisements épuisables) | Gisement, énergie, machines | Transformation, Industrie |
| 3 | Transformation | Raffinage/première transformation (T1) | Matières T0, énergie | Industrie, Commerce |
| 4 | Industrie manufacturière | Produits finis et composants (T2/T3) | Produits T1, machines, cadres | Commerce, Services, PNJ |
| 5 | Commerce | Distribution, grossistes, détail, logistique | Produits finis, attractivité | PNJ (demande finale), joueurs |
| 6 | Services et technologie | Énergie, transport, banque, R&D, logiciels | Capital, cadres qualifiés | Toutes (bonus, débloquages) |

Détail des produits et recettes : `ECONOMY.md`.

---

## 4. Systèmes du jeu (vue d'ensemble)

Chaque système est détaillé dans son document. Ici, leur rôle et leurs interfaces.

### 4.1 Société, entreprises et bâtiments
- **Structure de propriété (validée)** : `Joueur → Société → Entreprise(s) → Parcelles → Bâtiments`.
  - La **société** est la personne morale du joueur : elle porte les **liquidités** (un total unique, toutes entreprises confondues, que le joueur utilise librement), la notation de crédit, le niveau d'empire, la direction, les parts émises en bourse et les contrats.
  - L'**entreprise** est **créée par le joueur dès le début du jeu**. Elle a un **type** (l'une des six familles d'activité) qui détermine les parcelles sur lesquelles elle peut s'installer et les bâtiments de production qu'elle peut construire (D-28). Elle **possède les parcelles que le joueur achète**, ses bâtiments, ses stocks et ses employés, et a **ses propres statistiques** (production, chiffre d'affaires, charges, marge). **Il n'y a pas de location.**
  - **Pas de plafond d'entreprises propre** (D-25) : un joueur peut avoir **autant d'entreprises que de parcelles** ; c'est le plafond de **parcelles** (D-29, selon le niveau) qui limite. L'**intégration verticale** passe par plusieurs entreprises de familles différentes.
  - Chaque parcelle achetée est rattachée à une entreprise du joueur dont le **type est compatible** avec celui de la parcelle (D-28).
  - **Vendre = mettre une parcelle aux enchères** (construite ou non) : la parcelle, ses bâtiments et les stocks de ces bâtiments changent de propriétaire ; **les employés restent au joueur** et deviennent disponibles ; l'entreprise continue d'exister (D-23 et D-26). Voir `MAP_AND_LAND.md` §7.
  - **Les employés appartiennent au joueur**, pas à l'entreprise ni à la parcelle : ils s'**achètent** (à un autre joueur ou au pool PNJ) et s'affectent aux bâtiments de n'importe laquelle de ses entreprises (D-07, `EMPLOYEES.md`).
- **Fonctionnement** : chaque parcelle contient des emplacements (« slots ») où l'on construit des bâtiments typés (ferme, mine, moulin, fonderie, usine, magasin, entrepôt, centrale, bureau/labo, agence bancaire). Les bâtiments de production sont ceux de la famille de l'entreprise ; les bâtiments de soutien (entrepôt, bureau) sont autorisés partout.
- **Pourquoi deux niveaux** : la société permet de diversifier (plusieurs familles, plusieurs régions) avec un seul portefeuille de liquidités, de mesurer chaque entreprise séparément, et de concentrer crédit et bourse au niveau du groupe.
- **Règles** : un bâtiment a un niveau, une capacité, des slots d'employés (opérationnels, cadre), une consommation d'énergie, un coût d'entretien.
- **Interactions** : parcelle (bonus), employés (productivité), économie (recettes), finance (entretien, amortissement), progression (déblocage).
- **Données** : `BuildingDef` (statique), `BuildingState` (dynamique : niveau, état d'usure, recette active, stocks locaux).
- **Limites** : nombre de slots plafonné par la surface ; nombre de parcelles plafonné par niveau (D-29), nombre d'entreprises ≤ nombre de parcelles.
- **Risques d'équilibrage** : bâtiments « obligatoires » écrasant la diversité ; rendement du niveau supérieur trop rentable (pas de rendements décroissants).
- **Évolutions** : fusions, filiales, améliorations spécialisées, usure et maintenance.

### 4.2 Production et stocks
- Cycles de production définis par des recettes (entrées → sorties, durée en heures de jeu). Stocks par bâtiment et entrepôts régionaux. Voir `ECONOMY.md`.

### 4.3 Marchés (monde, régions), contrats, PNJ
- Prix dynamiques par produit × région, carnets d'ordres entre joueurs, teneur de marché PNJ, contrats d'approvisionnement. Voir `ECONOMY.md`.

### 4.4 Employés
- Individus uniques sur un marché libre entre joueurs, trois niveaux hiérarchiques. Voir `EMPLOYEES.md`.

### 4.5 Carte et parcelles
- Monde en régions, parcelles avec raretés, ressources, bonus ; échangeables. Voir `MAP_AND_LAND.md`.

### 4.6 Finance : banque, crédits, investissement, bourse
- Crédit adossé à une notation, actions d'entreprises de joueurs, bourse simplifiée à enchère périodique. Voir `ECONOMY.md` §9-10.

### 4.7 Progression
- Niveau d'empire, maîtrise par famille, déblocages, objectifs. Voir `PROGRESSION.md`.

### 4.8 Temps et simulation
- Voir section 5.

### 4.9 Social et compétition (hors MVP)
- Classements régionaux/mondiaux, alliances/syndicats d'entreprises, chat de marché. Désactivés dans le MVP mais l'architecture réserve les identifiants et événements nécessaires.

---

## 5. Temps, simulation et progression hors connexion

### 5.1 Principes
- Le monde est **persistant et autoritaire côté serveur** : il tourne que les joueurs soient connectés ou non. La « progression hors connexion » est donc naturelle en mode serveur ; elle devient un **rattrapage calculé** uniquement en mode local (prototype, solo).
- Échelle de départ : **1 heure réelle = 1 jour de jeu** (facteur ×24). Paramètre `time_scale` global (par monde de jeu), modifiable sans redéploiement.

### 5.2 Calendrier dérivé (avec ×24)
| Unité de jeu | Durée réelle |
|--------------|--------------|
| 1 heure de jeu | 2 min 30 s |
| 1 jour de jeu | 1 h |
| 1 semaine de jeu | 7 h |
| 1 mois de jeu (30 j) | 30 h |
| 1 saison (91 j) | ≈ 3,8 jours |
| 1 année de jeu (365 j) | ≈ 15,2 jours |

### 5.3 Tick de simulation
- **Tick de base = 1 heure de jeu** (2 min 30 s réelles à ×24). Toutes les formules sont exprimées « par heure de jeu » et multipliées par un `dt` entier de ticks, jamais en secondes réelles.
- Les calculs lourds sont étalés : marchés et bourse à des cadences distinctes (voir `TECHNICAL_ARCHITECTURE.md` §7).
- **[DÉCISION D-02]** Tick = 1 h de jeu. Argument : granularité suffisante pour des cycles de production de 4-24 h, charge serveur raisonnable, et à ×24 un tick toutes les 2,5 min est cohérent avec des sessions mobiles courtes. Alternative : tick = 15 min de jeu (plus fluide mais ×4 de charge).

### 5.4 Règlement différé (« lazy settlement »)
Chaque bâtiment mémorise `last_settled_tick`. À chaque interaction (ouverture, vente, changement de recette), le serveur règle les cycles écoulés par calcul direct. Les marchés, eux, tournent en tick global. Détail : `TECHNICAL_ARCHITECTURE.md` §7.

### 5.5 Plafonds hors connexion
Pour éviter l'accumulation infinie et préserver la pression économique :
- Les bâtiments s'arrêtent quand leur stock de sortie est plein (capacité d'entrepôt).
- Les ventes automatiques ne s'exécutent que selon les règles préconfigurées (ordres permanents, contrats).
- **[DÉCISION D-03]** Pas de plafond de temps dur, mais : stocks plafonnés, salaires et charges prélevés en continu (la société peut faire défaut hors connexion), et protection de faillite de 72 h réelles pour les comptes de moins de niveau 5. Argument : un plafond de temps frustre sans protéger l'économie ; ce sont les plafonds de stock et les coûts fixes qui régulent naturellement.

---

## 6. Interface et expérience

### 6.1 Orientation et ergonomie
- Paysage uniquement. Résolution de référence 1920×1080, étirement `canvas_items`, ratio `expand` pour couvrir 16:9 à 21:9 ; gestion des zones sûres (encoches).
- Cibles tactiles ≥ 48 px à la résolution de référence ; aucune action critique sur geste caché.
- Trois zones : **rail de navigation gauche** (Entreprises, Marché, Employés, Carte, Finance, Progression), **zone centrale** (vue courante), **panneau contextuel droit** (détails, actions, explications). Barre supérieure : monnaie, date de jeu, niveau, notifications.
- PC : mêmes écrans, panneaux redimensionnables, raccourcis clavier, infobulles riches.

### 6.2 Direction artistique (D-31)
Références : **Clash of Clans** pour les graphismes et les menus, **Grepolis** pour la carte du monde et ses parcelles. Elles **remplacent la référence initiale Idle Hero TD**.

- **Graphismes et menus (esprit Clash of Clans)** : 2D illustrée et colorée, volumes marqués, gros boutons épais et très lisibles, panneaux arrondis avec bordures, icônes riches, barre de ressources en haut, fenêtres modales, animations de récompense (comptage, éclats) et effets de particules légers. Pour rester crédible comme jeu de gestion, les **écrans de données** (marché, comptes, employés) gardent des panneaux sobres et denses, avec des chiffres très lisibles.
- **Carte du monde (esprit Grepolis)** : vue stratégique 2D du dessus, monde peint (océans, continents, relief), zoom par paliers ; **les parcelles apparaissent quand on zoome assez**, colorées selon leur état (libre, à moi, occupée, en enchère) et **cliquables** ; couches d'information activables (fertilité, ressources, prix du foncier, propriétaires, types).
- **Niveau de finition : simple (validé)** : il suffit que cela y **ressemble** (gros boutons, panneaux arrondis colorés, icônes simples, carte à parcelles colorées) ; pas de rendu élaboré ni d'animations complexes. Priorité à la lisibilité et à la rapidité de production.
- **Originalité** : on s'inspire des principes de lisibilité et d'interaction, **sans reprendre d'assets, de personnages, de marques ni de mises en page protégées** de ces jeux.
- **Explicabilité** : chaque indicateur (rendement, prix, affinité) ouvre une décomposition des facteurs.

### 6.3 Écrans principaux
Tableau de bord, **Carte du monde** (zoom jusqu'aux parcelles, clic sur une parcelle pour ouvrir l'**écran de la parcelle** : infos, acquisition ou enchère), **Marché foncier** (liste complémentaire des parcelles disponibles et en enchère, par région et type), Entreprise/Bâtiment, Marché (carnet, graphique, ordres), Contrats, Employés (marché, fiche, équipes), Finance (banque, portefeuille, bourse), Progression (niveau, objectifs), Notifications/rapport d'absence.

### 6.4 Rapport « pendant votre absence »
À la reconnexion : production réalisée, ventes, entretien des employés payé, événements de marché, offres reçues, alertes (stock plein, employés suspendus, échéance de crédit).

---

## 7. Multijoueur : principes de conception

- **Autorité serveur** : le client envoie des **commandes** ; le serveur valide, applique et renvoie des **événements**. Le client n'invente jamais un état économique.
- **Un monde = une économie** : un « monde de jeu » (serveur logique) regroupe jusqu'à N joueurs et a sa propre horloge, ses prix et ses régions. **[DÉCISION D-08]** Voir §12.
- **Asynchrone** : aucune action ne nécessite deux joueurs connectés simultanément (offres, contrats, enchères avec délai).
- **Protections** : nouveaux joueurs protégés (zone de départ, plafond d'agression d'achat), limites de transactions, journal d'audit immuable.
- **Monétisation** : hors périmètre de ce document ; contrainte de conception : **aucun avantage économique direct achetable avec de l'argent réel** pour préserver le marché entre joueurs. **[DÉCISION D-14]**

---

## 8. Interactions entre systèmes (matrice)

Lecture : la ligne **influence** la colonne.

| ↓ influence → | Parcelles | Production | Employés | Marchés | Finance | Progression |
|---------------|-----------|-----------|----------|---------|---------|-------------|
| **Parcelles** | — | Fertilité, gisement, slots | Coût de vie régional (salaires) | Prix foncier, attractivité (demande) | Valeur d'actif, taxe foncière | Cap de parcelles |
| **Production** | Épuisement gisement | — | — | Offre (prix ↓) | Recettes, entretien | XP, maîtrise |
| **Employés** | — | Rendement, plafond de cadres | — | Marché du travail (salaires) | Masse salariale | Bonus de direction |
| **Marchés** | Prix du foncier (demande) | Rentabilité des recettes | Salaires de marché | — | Revenus, valorisation | Objectifs |
| **Finance** | Achat de parcelles | Capex bâtiments | Capacité à payer | Spéculation, liquidité | — | Notation → cap crédit |
| **Progression** | Déblocage de zones | Déblocage de recettes | Déblocage de rôles | Déblocage de produits | Déblocage de produits financiers | — |

Règle de revue : **toute nouvelle fonctionnalité doit remplir au moins une case de cette matrice** (sinon elle est isolée et refusée).

---

## 9. Données centrales (aperçu)

Entités persistantes : `Player`, `Holding` (société), `Company` (entreprise), `Parcel`, `Building`, `Employee`, `Product`/`Recipe` (définitions statiques), `Inventory`, `Order`, `Trade`, `Contract`, `Loan`, `Share`/`Listing`, `Transaction` (journal comptable), `WorldState` (horloge, indices). Schémas détaillés dans chaque document spécialisé ; transport et persistance dans `TECHNICAL_ARCHITECTURE.md`.

Principe : **les définitions (produits, recettes, bâtiments, raretés, courbes) sont des données, pas du code**, versionnées et rechargeables, pour équilibrer sans republier.

---

## 10. Limites et risques transverses

| Risque | Effet | Parade prévue |
|--------|-------|---------------|
| Inflation / thésaurisation de monnaie | Prix qui explosent, parcelles inaccessibles | Puits monétaires (taxes, entretien, frais), indice de masse monétaire, taux directeur |
| Monopole d'un chaîne | Marché bloqué pour les autres | Rendements décroissants, plafonds de part de marché, taxe de concentration, PNJ concurrents |
| Marché vide (peu de joueurs) | Prix incohérents, produits invendables | Teneur de marché PNJ à spread élargi, contrats PNJ, démarrage par région pleine |
| Exploitation / bots / multi-comptes | Déséquilibre | Limites de débit, détection d'anomalies, plafonds de transferts entre comptes liés |
| Complexité de l'interface mobile | Abandon | Automatisation (ordres permanents, recettes préfaites), onboarding progressif |
| Charge serveur | Coût, latence | Règlement différé, ticks étalés, régionalisation |
| Un seul développeur / portée | Retard | Roadmap par tranches verticales jouables, MVP restreint |

---

## 11. Périmètre MVP

**Dedans** : 1 monde, 4-6 régions, 3 familles jouables (Agriculture, Transformation, Commerce) + extraction simplifiée, ~20 produits, marché régional avec teneur PNJ, employés opérationnels + 1 niveau de cadre, achat/vente de parcelles, crédit simple, progression niveau 1-15, mode local puis serveur.

**Dehors (jusqu'à preuve du cœur)** : bourse complète, direction (C-level) complète, alliances, événements mondiaux, social, monétisation.

---

## 12. Registre des décisions à valider

| ID | Sujet | Proposition | Document |
|----|-------|-------------|----------|
| D-01 | Autorité des calculs | Serveur seul autoritaire ; mode local = même interface | TECH |
| D-02 | Tick de simulation | 1 h de jeu (2 min 30 réelles à ×24) | GDD, TECH |
| D-03 | Hors connexion | Pas de plafond temps ; stocks plafonnés, coûts fixes continus, protection de faillite des débutants | GDD |
| D-04 | Échelle de rareté | **Validée** : S/A/B/C/D/E/F/G/H (9 niveaux, S la plus haute) | MAP |
| D-05 | Monnaie | Une seule monnaie « de jeu » ; pas de monnaie premium dans le périmètre | ECO |
| D-06 | Structure de marché | Carnet d'ordres régional + teneur de marché PNJ borné | ECO |
| D-07 | Marché des employés | **Validée (révisée)** : les employés appartiennent au joueur ; achat à un autre joueur (prix fixe) ou au pool PNJ ; ni contrat, ni offre d'emploi, ni débauchage | EMP |
| D-08 | Mondes de jeu | Mondes de 200-500 joueurs ; **au moins 40 parcelles par joueur** (6 régions ≈ 4 200 parcelles au MVP → 12-24 régions, 12 000-25 000 parcelles) | GDD, MAP |
| D-09 | Backend | **Validée** : serveur Godot headless partageant le code de simulation (portage de `core/` possible plus tard si la charge l'exige) | TECH |
| D-10 | Persistance | PostgreSQL + journal d'événements ; cache en mémoire | TECH |
| D-11 | Transport | WebSocket (temps réel) + REST (actions idempotentes) | TECH |
| D-12 | Bourse | Enchère de compensation 1×/jour de jeu ; introduction en bourse dès niveau 20 | ECO |
| D-13 | Vieillissement des employés | 1 année de jeu = âge +1 ; retraite 62-68 ; renouvellement par la population régionale | EMP |
| D-14 | Monétisation | Aucun avantage économique payant ; cosmétique/confort uniquement | GDD |
| D-15 | Anti-triche | Plafonds de transferts, détection multi-comptes, audit | TECH |
| D-16 | Saisons agricoles | Calendrier de jeu (91 j/saison) avec courbes de rendement par culture | ECO |
| D-17 | Part de demande PNJ | ≤ 40 % de la demande finale d'un produit dans une région, dégressive | ECO |
| D-18 | Géométrie des parcelles | Polygones (Voronoï) par région, slots en grille interne | MAP |
| D-19 | Rôle du joueur | **Validée sous forme élargie** : le joueur est Président de sa société (poste fixe, non remplaçable) ; la société possède l'entreprise installée sur la parcelle | EMP |
| D-20 | Rendu | Renderer Compatibility par défaut (portée mobile), Mobile en option | TECH |
| D-21 | Cadence de compensation des marchés | 1 par heure de jeu (aligné sur le tick) | ECO |
| D-22 | Perte de niveau / reset | Aucun au lancement ; les revers pèsent sur la réputation et la notation | PROG |
| D-23 | Propriété de la parcelle | **Validée (révisée)** : l'entreprise est créée par le joueur au début du jeu ; les parcelles achetées lui appartiennent ; pas de location | GDD, MAP |
| D-24 | Liquidités | **Validée** : un seul total de liquidités par joueur, toutes entreprises confondues, utilisable librement ; chaque entreprise a ses propres statistiques mais pas de caisse séparée | ECO |
| D-25 | Plafond d'entreprises | **Validée (révisée)** : pas de plafond propre ; autant d'entreprises que de parcelles, le plafond de parcelles (D-29) limite | PROG |
| D-26 | Vente d'une parcelle construite | **Validée (révisée)** : vendre = enchère de la parcelle ; sont cédés les bâtiments et les stocks de ces bâtiments ; **les employés restent au joueur** ; l'entreprise subsiste | MAP, ECO |
| D-27 | Règles des enchères | **Validée** : durée 6/12/24/48 h réelles (défaut 24 h), un seul bouton « Enchérir +X » (pas prédéfini), prolongation anti-sniping de 10 min, séquestre de la mise, prix de départ ≥ 50 % de la valeur estimée ; raretés S et A vendues par enchère système, les autres au prix d'achat | MAP |
| D-28 | Types de parcelle | **Validée (révisée)** : type de parcelle = type d'entreprise (6 familles) ; une entreprise ne construit que sur une parcelle de son type ; les parcelles **mixtes** (2 types) sont plus rares, rareté C ou supérieure | MAP |
| D-29 | Plafond de parcelles | **Validée, plafond strict** : 3 (niv. 1-4), 6 (5-14), 10 (15-24), 15 (25-34), 20 (35+), toutes entreprises confondues ; le monde contient beaucoup de parcelles pour que personne ne puisse tout prendre (D-35) | PROG, MAP |
| D-30 | Niveau requis par rareté | H/G/F : 1 ; E : 3 ; D : 6 ; C : 10 ; B : 16 ; A : 24 ; S : 32 (S et A uniquement par enchère système) | PROG, MAP |
| D-31 | Direction artistique | **Validée** : graphismes et menus type Clash of Clans, carte du monde type Grepolis ; **style simple, il suffit que ça ressemble** ; aucun asset repris | GDD, TECH |
| D-32 | Pool de candidats PNJ | Achetables à la valeur estimée × 1,15, rareté plafonnée à B ; S et A mis aux enchères système | EMP |
| D-33 | Entretien des employés | Entretien quotidien = valeur estimée × 0,4 %, prélevé sur les liquidités du joueur | EMP, ECO |
| D-34 | Départ des employés | **Supprimée** : les employés n'ont pas de bonheur (version 0.3 de `EMPLOYEES.md`) | EMP |
| D-35 | Dimensionnement du monde | ≥ 40 parcelles par joueur ; même si tous les joueurs atteignent le plafond de 20, au plus 50 % des parcelles sont occupées ; nouvelles régions ouvertes quand l'occupation moyenne dépasse 50 % | MAP |
| D-36 | Monde réel et affichage des parcelles | **Proposée (demande du joueur)** : le monde reprend les continents réels, colorés par biome (climat/végétation, approximation simple : latitude, zones sèches/humides, déserts et massifs réels). Les parcelles sont des points (ronds) sur la terre ferme, regroupées en régions géographiques ; dézoomé, une bulle par région indique le nombre de parcelles disponibles ; les parcelles n'apparaissent qu'après un clic sur la bulle. La densité de parcelles et la répartition des types dépendent du biome (agriculture favorisée en zone tempérée/méditerranéenne, extraction en montagne/désert/toundra). Données : Natural Earth (domaine public) | MAP |

---

## 13. Glossaire

- **Tick** : pas de simulation (1 h de jeu).
- **Slot** : emplacement de bâtiment sur une parcelle ; ou poste d'employé dans un bâtiment.
- **Recette** : transformation entrées → sorties avec durée.
- **Règlement différé** : calcul à la demande des cycles écoulés.
- **Teneur de marché PNJ** : acteur système qui offre une liquidité bornée.
- **Monde de jeu** : instance de serveur avec sa propre économie.
- **Société (`Holding`)** : personne morale du joueur ; possède les liquidités (total unique) et les entreprises.
- **Entreprise (`Company`)** : unité d'exploitation d'une famille d'activité (son type), créée par le joueur, propriétaire des parcelles qu'il achète pour elle, détenue par une société ; a ses propres statistiques.
