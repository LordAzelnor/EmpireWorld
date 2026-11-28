# EMPIRE WORLD — TECHNICAL ARCHITECTURE

> Version 0.1. Décisions à valider marquées **[DÉCISION D-xx]**. Ce document décrit l'architecture cible ; le projet part de zéro (§1).

---

## 1. Point de départ : projet Godot vierge

### 1.1 État
**Il n'existe aucun projet Godot** : le développement démarre de zéro, sans code, assets ni données à reprendre. Il n'y a donc ni audit ni migration ; l'architecture ci-dessous s'applique telle quelle dès le premier commit.

### 1.2 Configuration initiale du projet
| Point | Réglage proposé |
|-------|-----------------|
| Version | Godot 4.x stable récente, figée dans le dépôt (README + CI) |
| Renderer | Compatibility (D-20) |
| Orientation | Paysage ; résolution de référence 1920×1080, `stretch = canvas_items`, `aspect = expand` |
| Typage | GDScript typé partout (`static typing` en avertissement → erreur dans `core/`) |
| Dépôt | Git dès le début, `.gitignore` Godot, branches par phase, tags par jalon |
| Autoloads | Uniquement ceux du §4, créés vides en phase 0 |
| Tests | Framework de test GDScript (type GUT) dans `addons/`, exécution `--headless` |
| Export | Presets Windows et Android créés dès la phase 0 pour détecter tôt les problèmes de build |

### 1.3 Conséquences
- Le dossier `_legacy/` et `MIGRATION.md` ne sont **pas nécessaires** ; la racine du projet peut être `res://` directement, avec l'arborescence du §3 sans préfixe `empire/` si vous le souhaitez (les chemins du document restent valables, il suffit de retirer le préfixe).
- Les assets (thème UI, polices, icônes) sont à créer ou à sourcer ; la phase 0 produit un **thème de base minimal** pour ne pas bloquer l'UI.

---

## 2. Principes d'architecture

1. **Séparation stricte logique / présentation** : toute règle de jeu vit dans un code **sans dépendance à l'arbre de scène** (classes `RefCounted`/`Resource`) et reste exécutable en mode headless.
2. **Autorité unique** : une interface `GameAuthority` reçoit des **commandes** et émet des **événements**. Deux implémentations : `LocalAuthority` (prototype/solo) et `RemoteAuthority` (serveur). Le reste du jeu ne sait pas laquelle est active. **[DÉCISION D-01]**
3. **Données, pas code** : produits, recettes, bâtiments, raretés, niveaux sont des définitions chargées au démarrage (JSON ou `.tres`), versionnées, validées.
4. **Événements** : les modules ne s'appellent pas directement ; ils publient/consomment des événements typés (bus d'événements). Cela évite les systèmes qui ne communiquent pas ou qui se couplent en réseau d'appels.
5. **Entiers pour l'argent et les quantités**, déterminisme des calculs de simulation (RNG avec graine par entité).
6. **Mobile d'abord** : budgets de mémoire, de draw calls, de batterie ; aucun calcul de simulation dans `_process`.
7. **Versionnage des schémas** : toute donnée persistée/transmise porte une version et une migration.

---

## 3. Structure du projet

```
res://
├─ project.godot
├─ empire/
│  ├─ core/                      # Logique pure, sans Node (RefCounted/Resource)
│  │  ├─ sim/                    # Boucle de simulation, ticks, scheduler
│  │  ├─ economy/                # Marchés, prix, ordres, inventaires, contrats
│  │  ├─ employees/              # Génération, productivité, marché du travail
│  │  ├─ land/                   # Parcelles, régions, génération, transactions
│  │  ├─ finance/                # Banque, crédit, parts, bourse
│  │  ├─ progression/            # Niveaux, déblocages, objectifs
│  │  ├─ util/                   # Fixed-point/money, RNG, temps, validation
│  │  └─ model/                  # Entités et DTO (sérialisables)
│  ├─ data/                      # Définitions (JSON/.tres) + schémas + loader
│  │  ├─ products.json, recipes.json, buildings.json, rarities.json, levels.json
│  │  └─ schema/                 # Schémas de validation
│  ├─ net/
│  │  ├─ protocol/               # Commandes, événements, versionnage
│  │  ├─ authority/              # GameAuthority, LocalAuthority, RemoteAuthority
│  │  └─ transport/              # WebSocket/HTTP client, reconnexion, file d'attente
│  ├─ services/                  # Autoloads minces (voir §4)
│  ├─ features/                  # Un dossier par fonctionnalité visible
│  │  ├─ companies/ market/ land_market/ employees/ map/ finance/ progression/ onboarding/
│  │  └─ (chacun : scenes/, ui/, presenters/)
│  ├─ ui/                        # Thème, composants réutilisables, layout responsive
│  └─ tests/                     # Tests unitaires et de simulation
├─ assets/                       # thème, polices, icônes, audio
├─ addons/                       # framework de test, etc.
└─ tools/                        # Générateur de monde, simulateur d'économie, validateur de données
```

### Règles de dépendance
`features → core` autorisé ; `core → features` **interdit**. `core` ne référence ni `Node`, ni `SceneTree`, ni `Input`. Les `features` ne modifient jamais l'état directement : elles envoient une commande à l'autorité et réagissent aux événements.

---

## 4. Services (autoloads minces)

| Autoload | Rôle |
|----------|------|
| `EventBus` | Publication/abonnement d'événements typés |
| `GameClock` | Temps de jeu dérivé du temps serveur et de `time_scale` ; émet `tick` côté UI (affichage) |
| `Session` | Joueur courant, jeton d'authentification, monde |
| `Authority` | Point d'accès à `GameAuthority` courante (local ou distante) |
| `DataRegistry` | Définitions chargées et validées |
| `Store` | Cache local de l'état (lecture seule pour l'UI) alimenté par événements/deltas |
| `Settings` / `Localization` | Préférences, langue (clés de traduction dès le début) |
| `Notifications` | Notifications locales/push, rapport d'absence |
| `Telemetry` (optionnel) | Métriques anonymes d'usage et de performance |

Limiter le nombre d'autoloads et leur logique : ils **orchestrent**, la logique est dans `core/`.

---

## 5. Commandes et événements

### 5.1 Commandes (client → autorité)
Chaque commande : `command_id` (idempotence), `type`, `payload`, `client_version`, `issued_at`.
Exemples : `FoundHolding`, `CreateCompany`, `BuyParcel` (rattachée à une entreprise compatible), `ListParcelAuction`, `CancelAuction`, `PlaceBid`, `BuildBuilding`, `SetRecipe`, `PlaceOrder`, `CancelOrder`, `ProposeContract`, `AcceptContract`, `ListEmployee`, `CancelEmployeeListing`, `BuyEmployee`, `BuyCandidate`, `AssignEmployee`, `TakeLoan`, `BuyShares`.

### 5.2 Résultat et événements (autorité → client)
- Réponse : `accepted` | `rejected(reason_code)` pour chaque commande.
- Événements d'état : `ParcelOwnerChanged`, `OrderMatched`, `ProductionCompleted`, `EmployeeHired`, `PriceUpdated`, `LevelUp`, etc., regroupés en **deltas** par tick.
- Codes de rejet explicites (« fonds insuffisants », « parcelle vendue », « niveau requis ») traduits en messages UI.

### 5.3 Pourquoi ce modèle
- Même code côté solo et multi.
- Rejouable (journal de commandes) pour le débogage et les simulations.
- Sûr : le client ne peut pas tricher car il ne calcule pas l'état autoritaire.
- Tolérant aux coupures : file de commandes locale, réessai idempotent.

---

## 6. Données et sérialisation

- **Définitions** (statiques) : JSON versionné au MVP (éditable, diffable) ; conversion en `Resource` binaire plus tard si nécessaire pour la performance.
- **État** : entités `RefCounted` avec `to_dict()`/`from_dict()` ; format JSON au MVP, MessagePack/binaire quand la bande passante le justifiera.
- **Identifiants** : entiers 64 bits (ou UUID courts) générés par le serveur ; jamais de références d'objets dans la sérialisation.
- **Migrations** : `schema_version` par type ; fonctions de migration enregistrées.
- **Validation** : un outil (`tools/validate_data`) vérifie les définitions (références croisées, recettes bouclées, produits sans source) en CI.

### Modèle de propriété
```
Player (compte) ─► Holding (société : liquidités uniques, notation, niveau)
                     ├─► Employee (possédé par la société ; affecté à un Building ou disponible)
                     └─► Company (entreprise : type = famille, statistiques propres)
                              └─► Parcel (1..n, compatibles avec le type de l'entreprise)
                                    └─► Building ─► Slots ─► Inventory local
```
- Les **liquidités** et les **employés** appartiennent à la société (le joueur) ; les **parcelles, bâtiments et stocks** à l'entreprise ; l'entreprise ne tient pas de caisse, seulement un journal de statistiques.
- Invariants testés en continu : toute parcelle occupée a exactement une entreprise propriétaire ; `company.type ∈ parcel.compatible_types` ; nombre d'entreprises ≤ nombre de parcelles à la création ; les bâtiments de production appartiennent à la famille de l'entreprise (les bâtiments de soutien sont libres) ; un employé affecté l'est à un bâtiment du même propriétaire et de la bonne famille ; un employé a un seul propriétaire ; les stocks suivent la parcelle, **pas les employés** ; aucune entité orpheline ; la somme des liquidités ne change que par faucets/puits déclarés ; les liquidités séquestrées ne sont jamais dépensables.
- Une commande porte toujours le `holding_id` agissant ; le serveur vérifie qu'il appartient au compte authentifié.

---

## 7. Simulation et temps

### 7.1 Horloge
- Le **temps de jeu autoritaire** : `game_tick = floor((server_time − world_epoch) × time_scale / tick_real_seconds)`, avec `time_scale` par monde. À ×24 et tick = 1 h de jeu : un tick toutes les 150 s réelles. **[DÉCISION D-02]**
- Le client **ne simule pas** : il interpole l'affichage (compte à rebours, barres de progression) à partir du dernier état connu.
- Les définitions utilisent des **heures de jeu** : changer `time_scale` n'oblige pas à rééquilibrer les recettes.

### 7.2 Phases d'un tick (ordre déterministe)
1. Avancer l'horloge, appliquer les événements planifiés.
2. Règlement des cycles de production dus (bâtiments « échus »).
3. Arrivées de transports.
4. Exécution des contrats (échéances).
5. Compensation des marchés (appariement des ordres, teneur PNJ).
6. Demande PNJ (consommation via magasins).
7. Mise à jour des employés (vieillissement, expérience, retraites, renouvellement du pool PNJ).
8. Finance : entretien des employés, intérêts, taxes, entretien, défauts.
9. Progression : points d'empire, objectifs.
10. Indicateurs mondiaux, instantané, diffusion des deltas.

Certaines phases ont leur propre cadence (bourse : 1×/jour de jeu ; population : 1×/semaine de jeu).

### 7.3 Règlement différé (lazy settlement)
- Chaque bâtiment : `last_settled_tick`, `active_recipe`, état. Le règlement calcule en **forme fermée** le nombre de cycles complets possibles entre deux ticks, limités par stocks d'entrée, capacité de sortie, main-d'œuvre et énergie.
- Déclencheurs : lecture de l'état par le joueur, vente/achat impliquant le stock, changement de recette, tick de **garde** (au moins tous les N ticks pour limiter les écarts).
- Avantage : le coût serveur est proportionnel à l'**activité** (interactions) plutôt qu'au nombre total de bâtiments × ticks.
- Contrainte : toute modification de paramètre d'un bâtiment doit **régler d'abord** le passé avant d'appliquer le nouveau.

### 7.4 Progression hors connexion
- **Mode serveur** : naturelle (le monde continue). À la reconnexion, le client reçoit le **rapport d'absence** (journal agrégé).
- **Mode local** (prototype) : au lancement, calcul de `ticks_écoulés = (now − last_save_time) × time_scale / tick_s`, puis rattrapage par règlement différé + simulation simplifiée du marché (prix mis à jour par paquets). Plafond de sécurité sur le nombre de ticks simulés au démarrage (ex. 30 jours de jeu en un lot), le reste en tâche de fond.
- **Notifications** : planification locale (fin de cycle) et push serveur (événements importants).

### 7.5 Déterminisme
RNG basé sur `(world_seed, entity_id, tick, purpose)` : mêmes entrées → mêmes sorties, vital pour le test et l'enquête sur des bugs/triche.

---

## 8. Architecture serveur future

### 8.1 Vue d'ensemble
```
Clients Godot (mobile/PC)
      │  WebSocket (temps réel)  +  REST (actions idempotentes, auth)
      ▼
 Gateway / API  ──  Auth, rate limiting, versionnage de protocole
      │
 ┌────┴───────────────────────────────────────────────┐
 │ Monde de jeu (shard)                                │
 │  ├─ Scheduler de ticks                              │
 │  ├─ Moteur de simulation (core/ partagé)            │
 │  ├─ Marchés (carnets par produit×région)            │
 │  ├─ Registre foncier, marché du travail, finance    │
 │  └─ Journal d'événements (append-only)              │
 └────┬───────────────────────────────────────────────┘
      ▼
 Base de données (PostgreSQL)  +  cache (en mémoire / Redis)  +  stockage de sauvegardes
      ▼
 Services annexes : notifications push, analytics, administration
```

### 8.2 Choix technologique
**[DÉCISION D-09 — validée]** Serveur = **Godot en mode headless** exécutant le **même code `core/`** que le client.
- Avantages : une seule base de code (pas de divergence de règles), un seul langage, tests partagés, développement solo réaliste.
- Inconvénients : performance moindre qu'un langage compilé ; écosystème serveur plus limité (HTTP/WebSocket/BDD à écrire ou via GDExtension) ; montée en charge limitée par le thread principal.
- **Alternative** : un serveur dans un autre langage (Python, Go, Rust, TypeScript) avec réécriture de la simulation — meilleure scalabilité à long terme, mais **double implémentation** des règles (risque d'écarts) ; envisageable si la charge l'exige, avec des **tests de conformité croisés** (mêmes scénarios exécutés des deux côtés).
- Recommandation : démarrer en headless Godot pour valider les règles ; isoler `core/` pour pouvoir le porter plus tard.

### 8.3 Persistance
**[DÉCISION D-10]** PostgreSQL pour l'état durable + **journal d'événements/commandes** append-only (audit, relecture, anti-triche). L'état « chaud » (carnets d'ordres, prix) est en mémoire dans le processus du monde, avec instantanés périodiques.
Transactions atomiques pour tout ce qui engage deux parties (vente de parcelle, exécution d'ordre, contrat).

### 8.4 Transport
**[DÉCISION D-11]** WebSocket pour les événements et deltas, REST pour authentification, commandes idempotentes et listes volumineuses (historiques). Compression des messages ; **deltas** plutôt que réenvoi d'état complet ; abonnements par région/portée (le client ne reçoit que ce qu'il consulte).

### 8.5 Découpage et montée en charge
- Un **monde = un processus** (200-500 joueurs) ; plusieurs mondes en parallèle.
- Au-delà : découpage par région (partition des marchés et du foncier), file de commandes ordonnée par région.
- Les opérations inter-régions (transport, contrats) passent par des messages asynchrones.

### 8.6 Sécurité et anti-triche
**[DÉCISION D-15]**
- Authentification par jetons (comptes liés à un fournisseur d'identité ou compte propre), sessions renouvelables.
- **Validation serveur de toutes les commandes** (propriété, fonds, niveau, plafonds).
- Limites de débit par compte et par type de commande.
- Journal d'audit ; détection d'anomalies (volumes anormaux, comptes liés, transferts à sens unique).
- Données statiques embarquées côté client uniquement à titre d'affichage ; le serveur fait foi.
- Chiffrement du transport (TLS), pas de secret dans le client.

### 8.7 Chemin de migration local → serveur
1. **Phase locale** : `LocalAuthority` + sauvegarde fichier (JSON versionné).
2. **Phase serveur alpha** : `RemoteAuthority` communique avec un serveur headless ; le même protocole de commandes.
3. **Phase persistance** : BDD, journal, reprise après incident.
4. **Phase multi-monde** : orchestration, administration, observabilité.
Le protocole de commandes est défini **dès la phase locale** pour que la bascule soit mécanique.

### 8.7b Premier monde multijoueur persistant (réalisé)
Détail et commandes : `docs/MULTIJOUEUR.md`. Écarts assumés par rapport au schéma 8.1 :
- **Une passerelle Node.js** (Express, `ws`, `pg`) porte HTTPS/WSS, les sessions, la base et l'idempotence ; **aucune règle économique** n'y est écrite. Le serveur de monde reste **Godot headless** (`tools/server.gd`, `empire/server/world_host.gd`) et réutilise les règles du dépôt ; il n'écoute que la boucle locale (TCP, un JSON par ligne).
- **Protocole de transaction** : Godot décide en mémoire (`process_command` / `advance_to`) et rend lignes + événements ; la passerelle les valide en **une transaction PostgreSQL** puis `confirm` (ou `revert` : Godot revient à l'état d'avant et se recharge depuis la base). Rien n'est diffusé avant la validation.
- **Un `LocalAuthority` par société** dans un seul monde ; registre commun des parcelles ; vente entre joueurs par `TradeRules` (une seule règle) + `apply_player_sale / apply_player_purchase`.
- **Client** : `RemoteAuthority` (même interface `GameAuthority`), commandes asynchrones `Authority.send(cmd, on_done)`, état = dernier état validé, curseur d'événements pour la reprise, horloge calée sur le serveur.
- Migrations SQL versionnées (format Prisma), argent en centimes entiers, `world_id` explicite sur chaque ligne.

### 8.8 Enchères foncières
- **Horloge réelle** : les enchères se terminent à une heure réelle précise, hors tick de jeu ; un planificateur dédié clôture chaque enchère à l'échéance (et à l'échéance prolongée).
- **Commandes** : `ListParcelAuction`, `CancelAuction` (refusée après la première mise), `PlaceBid` (porte `expected_current_bid` pour la concurrence optimiste et une clé d'idempotence).
- **Événements** : `AuctionOpened`, `BidPlaced`, `Outbid` (déclenche une notification push), `AuctionExtended`, `AuctionClosed`, `ParcelTransferred` (avec bâtiments et stocks ; les employés restent au vendeur, `EmployeeUnassigned`).
- **Atomicité** : la clôture (transfert de parcelle, bâtiments, stocks, contrats d'employés, déblocage et prélèvement des fonds, frais et taxe) est **une seule transaction**.
- **Liste du marché foncier** : requête paginée côté serveur avec filtres et tris (région, type, rareté, état) ; l'écran d'une parcelle s'abonne en WebSocket à l'enchère ouverte pour recevoir mises et prolongations en direct.
- **Charge** : l'état d'une enchère est léger (mise, meneur, échéance) ; les fiches certifiées de parcelles sont calculées à la mise en vente et rafraîchies périodiquement.

### 8.9 Marché des employés
- **Commandes** : `ListEmployee` (prix dans la fourchette 50-300 % de la valeur estimée), `CancelEmployeeListing`, `BuyEmployee`, `BuyCandidate` (pool PNJ), `AssignEmployee`.
- **Événements** : `EmployeeListed`, `EmployeeSold`, `EmployeeAssigned`, `EmployeeUnassigned`, `EmployeeRetired`.
- **Atomicité** : l'achat (prélèvement des fonds, transfert de propriété, taxe) est une seule transaction ; deux acheteurs simultanés sont départagés par ordre de réception, le second est refusé.
- **Listes** : requêtes paginées côté serveur (filtres rareté, âge, famille, bonus, prix, région) avec index dédiés ; les annonces sont des lignes légères, la fiche complète n'est chargée qu'à l'ouverture.
- **Charge** : le pool PNJ est régénéré par lots à cadence lente (1×/jour de jeu).

---

## 9. Performance mobile

### 9.1 Budgets (cibles de départ)
| Poste | Cible |
|-------|-------|
| Fréquence UI | 60 fps ; 30 fps acceptable sur la carte lourde, 20-30 fps en arrière-plan |
| Mémoire | < 600 Mo sur appareils moyens ; textures compressées (ETC2/ASTC) |
| Draw calls | < 150 par frame en vue standard |
| Taille de l'application | < 200 Mo initial, contenu additionnel téléchargeable |
| Batterie | Pas de `_process` inutile ; rendu à la demande hors animations (mode low-processor) |
| Réseau | Deltas compacts ; tolérance aux coupures ; réessai exponentiel |

### 9.2 Techniques
- **Renderer** : Compatibility par défaut (portée maximale sur mobiles modestes), Mobile en option. **[DÉCISION D-20]**
- **UI** : nœuds `Control` avec thème partagé ; **listes virtualisées/recyclées** (marché, employés) ; pas d'instanciation de centaines de lignes.
- **Carte** : maillages pré-triangulés, atlas, niveaux de détail, recoloration par shader pour les couches d'information.
- **Calcul** : aucune simulation lourde sur le client ; si calcul local (mode solo), le faire par paquets étalés sur plusieurs frames ou dans un `Thread`/`WorkerThreadPool`.
- **Chargement** : chargement asynchrone (`ResourceLoader.load_threaded_request`) des scènes lourdes ; écran de chargement léger.
- **Mémoire** : libération des vues non actives ; pools d'objets pour les éléments répétitifs.
- **GC** : éviter la création de dictionnaires/tableaux en boucle serrée ; privilégier `PackedArray` pour les grandes données.

---

## 10. Interface responsive (paysage)

- Résolution de référence 1920×1080, `stretch mode = canvas_items`, `aspect = expand`, gestion des **zones sûres** (`DisplayServer.get_display_safe_area()`).
- Gabarit unique à trois zones (navigation, contenu, contexte) avec **points de rupture** : compact (téléphone), moyen (tablette), large (PC).
- Composants communs : barre de ressources, tableaux triables, graphiques de prix, fiche employé, fenêtre de transaction, bandeau de notification.
- Entrées : tactile (cibles ≥ 48 px, gestes simples, long appui pour détails) et souris/clavier (survol, raccourcis, molette).
- Accessibilité : tailles de police ajustables, contraste suffisant, indicateurs non basés sur la couleur seule.
- Localisation : clés de traduction partout dès le départ (français/anglais au minimum) ; nombres et monnaies formatés par locale.

### 10.1 Direction artistique et pipeline graphique (D-31)
- **Références** : Clash of Clans (menus, boutons, fenêtres, barre de ressources, feedback de récompense) et Grepolis (carte du monde stratégique). Aucune reprise d'assets ni de signes distinctifs : tout est créé ou acheté sous licence claire.
- **Kit d'interface** : un `Theme` Godot central, `StyleBoxTexture` en 9-slice pour boutons et panneaux, atlas d'icônes, bibliothèque de composants (gros bouton, panneau, fenêtre modale, barre de ressources, onglets, jauge, étiquette de rareté) réutilisés partout.
- **Animations** : `Tween` et `AnimationPlayer` pour les retours de gains et les transitions ; particules en `CPUParticles2D` sur mobile ; sons courts (clic, gain, enchère surpassée).
- **Carte du monde** : voir `MAP_AND_LAND.md` §12 (pyramide de tuiles, polygones pré-triangulés, `MultiMesh`, indexation spatiale).
- **Charge de production (réduite, validé)** : le style doit seulement **ressembler** aux références ; kit d'interface minimal, icônes simples (packs sous licence ou génération assistée avec retouches), carte en aplats colorés. Guide de style d'une page en phase 0.
- Les écrans de données gardent des panneaux sobres et lisibles, dans le même style.

---

## 11. Tests et qualité

| Niveau | Contenu |
|--------|---------|
| Unitaires (`core/`) | Formules (prix, productivité, notation), génération déterministe, séquestre, appariement d'ordres |
| Propriétés | Invariants : la monnaie et les stocks ne se créent pas hors faucets/recettes ; pas de montant négatif |
| Intégration | Scénarios de commandes (achat → production → vente → paiement) en headless |
| Simulation d'équilibrage | Bots économiques sur des mois de jeu (voir `ECONOMY.md` §14) ; sorties comparées aux indicateurs cibles |
| Conformité de données | Validation des définitions en CI |
| UI | Captures de référence pour les écrans clés, tests de navigation basiques |
| Charge (serveur) | N joueurs simulés, mesure de latence de tick, tests d'endurance |

Outils : framework de test GDScript (type GUT) dans `addons/` si compatible, exécuté en ligne de commande/CI avec `--headless`.

---

## 12. Build, export et opérations

- Export **Android** (priorité) et **Windows** ; **iOS** nécessite un environnement macOS (à prévoir : machine/CI dédiée) — risque de planning pour une cible mobile double.
- Intégration continue : validation des données, tests headless, build des exports, versionnage sémantique, canaux (dev/bêta/prod).
- **Compatibilité client/serveur** : le serveur refuse les versions de protocole non supportées avec message de mise à jour.
- Observabilité : journaux structurés, métriques (durée de tick, longueur de file, ordres/s), alertes.
- Sauvegardes : instantanés réguliers + journal ; procédure de restauration testée.

---

## 13. Interactions entre modules (flux type)

Exemple : « Vendre 500 kg de farine »
1. UI (`features/market`) → commande `PlaceOrder`.
2. `Authority` (locale ou distante) valide : stock, propriété, niveau, limites.
3. `core/economy` place l'ordre en séquestrant le stock.
4. Au tick de marché, appariement avec un ordre d'achat (joueur ou PNJ).
5. Événement `OrderMatched` → transfert de fonds/marchandises, écritures comptables, taxe de transaction.
6. `core/progression` met à jour PE et maîtrise (événement abonné).
7. Deltas diffusés ; `Store` met à jour ; l'UI se rafraîchit.
Aucun module n'appelle directement un autre ; tout passe par la commande et les événements.

---

## 14. Limites

- Le client ne peut pas être autoritaire : en mode solo, l'intégrité n'est pas garantie (acceptable pour le prototype).
- Un serveur Godot headless a des limites de montée en charge ; prévoir la possibilité de porter `core/`.
- Données volumineuses (historiques de marché) : agrégation côté serveur, pagination.

---

## 15. Risques techniques et parades

| Risque | Parade |
|--------|--------|
| Divergence entre règles locales et serveur | Interface unique `GameAuthority`, même `core/`, tests croisés |
| Dérive des flottants | Entiers pour argent/quantités ; formules avec arrondi défini |
| Charge de tick | Règlement différé, phases étalées, partitionnement par région |
| Interface trop lourde sur mobile | Virtualisation, composants réutilisables, budgets mesurés |
| Triche | Autorité serveur, journal, limites, détection d'anomalies |
| Changement du modèle de données | Versionnage de schéma et migrations dès le premier jour |
| Dépendance à un seul développeur | Documentation (ces fichiers), tests, simplicité des conventions |

---

## 16. Évolutions possibles

Portage de `core/` vers un langage serveur compilé, binaire compact (FlatBuffers/MessagePack), sharding multi-régions, replay de simulation, outils d'administration et d'équilibrage en direct, mods/données externes, client web, ouverture d'une API publique (statistiques de marché).
