# EMPIRE WORLD — ECONOMY

> Version 0.1. Les valeurs chiffrées sont des **valeurs de départ indicatives**, destinées à être remplacées après simulation d'équilibrage (voir §14). Les règles incertaines sont marquées **[DÉCISION D-xx]**.

---

## 1. Principes

1. **Conservation de la valeur** : tout bien produit consomme des entrées (sauf T0 : sol, soleil, gisement). Tout argent créé (faucets) est compensé par des puits (sinks).
2. **Marché entre joueurs d'abord** : le PNJ fournit un plancher/plafond de prix et une demande finale, pas le cœur des échanges.
3. **Régionalisation** : les prix diffèrent selon la région ; le transport relie les régions et crée de l'arbitrage.
4. **Tout en données** : produits, recettes, bâtiments, courbes de prix sont des définitions chargées (JSON/Resource), pas du code.
5. **Entiers partout** : monnaie en **centimes** (int64), quantités en **milli-unités** (int64). Aucune erreur d'arrondi cumulée ; sérialisation sûre.

**[DÉCISION D-05]** Une seule monnaie (nom provisoire : « l'écu »). Pas de monnaie premium dans le périmètre. Argument : une seconde monnaie crée un second marché à équilibrer et complique la neutralité économique.

---

## 2. Produits et niveaux de transformation

### 2.1 Niveaux (tiers)
| Tier | Nature | Exemples |
|------|--------|----------|
| T0 | Matières premières | Blé, minerai de fer, bois brut, pétrole, eau |
| T1 | Produits transformés | Farine, acier, planches, essence, tissu |
| T2 | Composants / semi-finis | Composants électroniques, pièces mécaniques, textiles techniques |
| T3 | Produits finis | Pain, meubles, vêtements, véhicules, électroménager |
| S  | Services | Énergie, transport, conseil, logiciels, finance |

### 2.2 Définition d'un produit (`ProductDef`)
`id`, `name_key`, `family`, `tier`, `unit` (kg, pièce, kWh…), `base_price` (centimes/unité), `volatility` (0-1), `elasticity_demand`, `elasticity_supply`, `perishable_hours` (0 = non), `storage_volume` (par unité), `transport_weight`, `tags` (alimentaire, énergie, luxe…), `unlock_level`.

### 2.3 Catalogue MVP (≈ 30 produits)

| Famille | T0 | T1 | T2/T3 |
|---------|----|----|-------|
| Agriculture | Blé, maïs, pomme de terre, betterave, lait, coton, raisin | Farine, sucre, huile, fil de coton | Pain, conserves, vin |
| Extraction | Minerai de fer, charbon, cuivre, sable, bois brut, pétrole | Acier, cuivre raffiné, verre, planches, plastique, essence | Pièces mécaniques, câbles |
| Transformation | — | (voir colonne T1 ci-dessus) | — |
| Industrie | — | — | Meubles, vêtements, électroménager, véhicules, composants électroniques |
| Commerce | — | — | (revend T3 ; marge de distribution) |
| Services & tech | — | Électricité (kWh), transport (t·km) | Logiciels, conseil, R&D |

> Extension par paquets de 5-10 produits après stabilisation de l'équilibre (voir `ROADMAP.md`).

---

## 3. Recettes et chaînes de production

### 3.1 Définition d'une recette (`RecipeDef`)
`id`, `building_type`, `inputs[{product, qty}]`, `outputs[{product, qty}]`, `cycle_hours` (heures de jeu), `labor[{role_tier, skill_family, count}]`, `energy_kwh`, `unlock_level`, `byproducts` (optionnel), `season_curve` (agriculture).

### 3.2 Exemples (valeurs de départ)

| Recette | Entrées | Sorties | Cycle | Main-d'œuvre | Énergie |
|---------|---------|---------|-------|--------------|---------|
| Culture de blé | — (parcelle fertile) | 100 kg blé | 72 h | 2 opérationnels agri | 0 |
| Mouture | 100 kg blé | 75 kg farine | 6 h | 1 opérationnel transfo | 20 kWh |
| Boulangerie | 50 kg farine | 70 kg pain | 4 h | 2 opérationnels transfo | 30 kWh |
| Extraction fer | — (gisement) | 200 kg minerai | 24 h | 3 opérationnels extraction | 120 kWh |
| Fonderie | 200 kg minerai + 80 kg charbon | 110 kg acier | 12 h | 2 opérationnels + 1 cadre | 300 kWh |
| Atelier meubles | 40 kg planches + 5 kg acier | 1 meuble | 8 h | 2 opérationnels manuf. | 40 kWh |
| Centrale | 60 kg charbon | 400 kWh | 6 h | 2 opérationnels services | — |

### 3.3 Exemple de chaîne complète
```
Parcelle fertile → Blé ─► Moulin → Farine ─► Boulangerie → Pain ─► Commerce de détail ─► PNJ + joueurs
                                   ▲                          ▲
                              Énergie (centrale)       Main-d'œuvre (marché employés)
```
Chaque maillon peut être détenu par un joueur différent : c'est l'intégration verticale (gain de marge, perte de flexibilité) contre la spécialisation (échanges, contrats). Un même joueur intègre verticalement en possédant plusieurs entreprises de familles différentes (autant d'entreprises que de parcelles, plafond D-29), chacune sur des parcelles de son type (D-28).

### 3.4 Règles de production
- Un bâtiment exécute **une recette active** (changement possible, avec coût d'arrêt et délai).
- Le cycle démarre si les entrées sont en stock local, la main-d'œuvre minimale présente, l'énergie disponible ; sinon il **cale** (état visible, avec cause).
- **Rendement** = base × facteur parcelle (fertilité/gisement) × facteur équipe (voir `EMPLOYEES.md` §6) × facteur état/niveau du bâtiment × facteur saison (agriculture).
- Les sorties vont au stock local du bâtiment ; au-delà de la capacité, le bâtiment s'arrête (sortie pleine).
- Le **règlement différé** calcule tous les cycles écoulés depuis `last_settled_tick` en bloc (voir `TECHNICAL_ARCHITECTURE.md` §7).

### 3.5 Agriculture : saisons
Courbe de rendement par culture sur l'année de jeu (365 j, ≈ 15 jours réels) : semis, croissance, récolte. Un cycle « récolte » ne produit qu'en fenêtre de saison ; hors fenêtre le bâtiment peut faire une culture alternative ou de l'élevage. **[DÉCISION D-16]** Saisons activées dès le MVP ? Argument pour : crée des cycles de prix naturels (opportunités de stockage). Argument contre : complexité d'onboarding. Proposition : saisons actives, avec une culture sans saison (pomme de terre) pour débutants.

### 3.6 Extraction : épuisement
Un gisement a une **réserve totale** et une **richesse** (rendement). Chaque cycle réduit la réserve ; quand elle descend, la richesse chute, puis le gisement s'éteint. Régénération impossible ; de nouveaux gisements peuvent être découverts par des services d'exploration (R&D, famille 6). Source importante de rareté et de valeur du foncier.

---

## 4. Stocks et logistique

### 4.1 Stocks
- **Stock local** par bâtiment (entrées et sorties) ; **entrepôts** régionaux (bâtiment dédié) mutualisent les stocks d'une entreprise dans une région.
- `Inventory` : `owner_id`, `location_id` (bâtiment ou entrepôt), `product_id`, `qty` (milli-unités), `avg_cost` (coût moyen pondéré, pour la comptabilité).
- Péremption : produits `perishable_hours > 0` se dégradent (perte % par tick), rendant l'entrepôt frigorifique utile.
- Frais de stockage : coût par volume et par jour → puits monétaire, incite à vendre.

### 4.2 Transport
- Matrice de distances entre régions (km) ; `shipment` = (origine, destination, produit, qté, départ, arrivée = distance / vitesse du mode).
- Coût = `qty × weight × km × tarif_mode`. Modes : route (débloqué au départ), rail (niveau ~12), fret maritime/aérien (plus tard).
- Les **services de transport** (famille 6) peuvent être fournis par des joueurs (marché de fret) : interaction forte entre familles.
- Intra-région : livraison instantanée avec frais fixes minimes (pour la lisibilité mobile).

### 4.3 Limites
Capacité d'entrepôt, capacité de transport par tick, retards. Risque d'équilibrage : transport trop cher → économies autarciques ; trop bon marché → régions identiques. Réglage via un coefficient global `transport_cost_scale`.

---

## 5. Marchés

### 5.1 Structure à trois niveaux
1. **Marchés régionaux** : un carnet d'ordres par (produit × région). C'est là que s'exécutent les échanges.
2. **Indice mondial** : prix de référence par produit (moyenne pondérée des derniers prix échangés par région). Sert d'ancre, de graphique et de base aux contrats indexés. Pas de carnet global au MVP.
3. **Teneur de marché PNJ** : acteur système qui poste des ordres de part et d'autre du prix de référence.

**[DÉCISION D-06]** Carnet d'ordres + teneur PNJ borné. Argument : le carnet crée un vrai marché entre joueurs (prix émergents) ; le PNJ garantit que le premier vendeur d'un produit peut toujours vendre, mais à un prix désavantageux (spread). Alternative écartée : prix entièrement algorithmique (pas de vrai marché).

### 5.2 Ordres
- Types : ordre **limite** (prix fixé), ordre **au marché** (best price, avec garde-fou de glissement max), ordre **permanent** (vente automatique au-dessus d'un seuil, ou achat de réassort).
- Cycle de vie : créé → partiellement/totalement exécuté → annulé/expiré. Expiration par défaut : 7 jours de jeu.
- Séquestre : le vendeur bloque la marchandise, l'acheteur bloque les fonds. Aucune dette de contrepartie possible.
- Un ordre est passé **par une entreprise** (c'est son stock qui est engagé) ; les fonds viennent des (et retournent aux) **liquidités du joueur**.
- **Appariement** : priorité prix puis temps ; exécuté au tick de marché (pas en continu) pour limiter la charge et le sniping. **[DÉCISION D-21]** Cadence de compensation = 1 par heure de jeu (aligné sur le tick) ; alternative : 4 par heure de jeu.
- Frais : taxe de transaction (0,5-2 %), puits monétaire.

### 5.3 Teneur de marché PNJ
- Prix de référence `P_ref` par (produit, région), mis à jour par EMA des échanges récents + dérive vers `base_price × indice_régional`.
- Ordres PNJ : achat à `P_ref × (1 − spread)`, vente à `P_ref × (1 + spread)`, `spread = s_min + s_ext × (1 − liquidité_joueurs)`.
- **Quantité bornée** par tick et par produit → ne couvre jamais toute la demande.
- Part de la demande PNJ plafonnée à 40 % de la demande finale d'un produit dans une région, dégressive avec le nombre de joueurs actifs (**[DÉCISION D-17]**).

### 5.4 Dynamique des prix
Le prix émerge des ordres. Pour la stabilité et la lisibilité, le prix de référence suit :

```
P_ref(t+1) = P_ref(t) × (1 + α × (ln(D/S)) ) + β × (P_base_régional − P_ref(t))
```
- `D/S` : ratio demande/offre observé sur la fenêtre récente (ordres exécutés + carnet).
- `α` : sensibilité par produit (volatilité) ; `β` : force de rappel vers le prix de base (empêche la dérive infinie).
- Bornes : `P_ref ∈ [0,3 × P_base ; 4 × P_base]` au MVP (garde-fous anti-krach/anti-flambée).
- **Chocs** (hors MVP) : événements saisonniers, pénuries, mauvaises récoltes, grèves.

### 5.5 Demande
- **Demande finale** par région : `population × consommation_par_habitant(produit) × facteur_richesse × facteur_prix`. La demande décroît quand le prix dépasse le prix de confort (élasticité).
- Consommée par les PNJ-clients via les magasins (commerce) : une région sans commerce n'absorbe rien, créant un besoin de joueurs commerçants.
- **Demande intermédiaire** : les recettes des joueurs (entrées) — le cœur du marché entre joueurs.

---

## 6. Vente aux PNJ et commerce

- **Magasin (commerce)** : attire des clients PNJ selon l'**attractivité** et le **potentiel commercial** de la parcelle, la gamme proposée, le prix (relatif au prix de confort) et la réputation.
- Le revenu PNJ du magasin est régulier mais **plafonné par le trafic** et par la part PNJ de la demande (D-17) : il ne peut pas remplacer l'achat de produits aux producteurs.
- **Grossistes/Distributeurs** (famille 5) : achètent en volume, revendent aux détaillants ou entre régions ; leur valeur est le service logistique et le risque de stock.
- Contrats **PNJ** (missions de fourniture ponctuelles) : revenus bonus pour débutants, avec cadence limitée.

---

## 7. Contrats entre joueurs

### 7.1 Types
| Type | Description |
|------|-------------|
| Fourniture récurrente | X unités de Y tous les N jours à prix fixe ou indexé, pour une durée |
| Achat ponctuel (OTC) | Transaction négociée hors carnet |
| Exclusivité | Engagement d'achat/de vente préférentiel contre remise |

### 7.2 Règles
- Création par proposition → contre-proposition possible → acceptation → activation.
- Les contrats engagent la **société** ; l'entreprise désignée fournit ou reçoit les marchandises.
- **Exécution automatique** par le serveur à chaque échéance : transfert marchandise/fonds. Si défaut : pénalité contractuelle (prélevée sur un dépôt de garantie versé à la signature), impact sur la **réputation commerciale**.
- Prix indexé : `prix = référence × (1 ± remise)` ou formule bornée par plancher/plafond.
- Limites : nombre de contrats actifs par niveau, durée maximale, pas de contrats entre comptes liés au-delà d'un volume (anti-triche).

### 7.3 Risques
Collusion entre comptes pour manipuler l'indice (parade : exclusion des contrats liés de l'indice) ; contrats qui bloquent l'offre régionale (plafond de part).

---

## 8. Comptabilité et coûts

Chaque **société** tient un **journal comptable consolidé** (toutes les écritures sont dans `Transaction`) et chaque **entreprise** un sous-journal avec **son propre compte de résultat** (produits, charges, marge). États simples : trésorerie, actifs (stocks, parcelles, bâtiments), dettes, capitaux. Utilisés par la banque (notation), la bourse (valorisation) et le joueur (tableaux de bord).

**[DÉCISION D-24 — validée]** **Un seul total de liquidités par joueur**, toutes entreprises confondues : les recettes de chaque entreprise y arrivent, ses charges (entretien des employés, énergie, entretien) en sortent, et le joueur l'utilise librement (parcelles, enchères, recrutements, investissements, crédits). **Chaque entreprise garde ses propres statistiques** (chiffre d'affaires, charges, marge, rendement) pour juger de sa rentabilité, mais n'a ni caisse séparée ni budget alloué. Conséquences : une entreprise ne fait pas faillite seule (c'est la société qui fait défaut) ; les paiements obligatoires (entretien des employés, énergie, taxes) sont prélevés en priorité et, si les liquidités ne suffisent pas, s'accumulent en impayés avec pénalités (voir §9.1).

**Coûts récurrents** (puits) : entretien des employés, énergie, entretien des bâtiments, taxe foncière, frais de stockage, intérêts, taxe de transaction, impôt sur les bénéfices (progressif).

**Faucets** : ventes aux PNJ (teneur + clients), subventions de démarrage, intérêts sur dépôts, missions PNJ.

Règle de contrôle : surveiller un **indicateur de masse monétaire** (M) et de **vitesse de circulation** ; ajuster taxes/taux si M dérive de plus de X % par mois de jeu.

---

## 9. Banque et crédits

### 9.1 Fonctionnement
- **Banque système** : prête aux joueurs ; taux = `taux_directeur + prime_risque(notation)`. Taux directeur ajusté par une règle de politique monétaire simple (cible : inflation des prix de référence agrégés).
- Types : **crédit d'investissement** (parcelles/bâtiments, durée longue, taux bas), **découvert** (trésorerie, taux élevé, plafonné).
- **Notation de la société** (A à F ou score 0-100) : fonction de valeur des actifs, flux de trésorerie, historique de remboursement, ratio d'endettement.
- Plafond de crédit = `k × notation × actifs nets` ; amortissement mensuel automatique.
- **Défaut** : saisie d'actifs (par ordre de liquidité), chute de notation, blocage de crédit temporaire ; faillite si actifs < dettes. Les **parcelles construites saisies** (bâtiments et stocks de ces bâtiments) sont **mises aux enchères par le système** (`MAP_AND_LAND.md` §7.3), ce qui injecte des opportunités sur le marché foncier.
- **Impayés** : si les liquidités ne couvrent pas entretien des employés, énergie et taxes, les montants dus s'accumulent avec pénalités ; les employés impayés sont suspendus (ni rendement ni bonus), et un impayé prolongé déclenche la saisie.

### 9.2 Évolution
Prêts entre joueurs (v2), obligations d'entreprise, banques tenues par des joueurs (famille 6) avec réserve obligatoire.

### 9.3 Risques d'équilibrage
Spirale d'endettement (le crédit trop facile gonfle les prix du foncier) ; crédit trop restrictif bloquant la croissance. Paramètres `k`, taux, durées dans les données ; surveillance du ratio dette/actifs moyen.

---

## 10. Investissements et bourse simplifiée

### 10.1 Participations
- Une **société** peut émettre des **parts** (jusqu'à 49 % pour conserver le contrôle du fondateur). Les parts sont achetables par d'autres joueurs hors bourse (OTC) ou via la bourse.
- **Dividendes** : distribués périodiquement (politique choisie par l'émetteur, limitée par les bénéfices).

### 10.2 Bourse
- **[DÉCISION D-12]** Introduction en bourse à partir du niveau 20. **Enchère de compensation une fois par jour de jeu** (toutes les heures réelles), un prix d'équilibre unique par titre. Argument : rend la manipulation par micro-trades très difficile, réduit la charge, lisible sur mobile. Alternative : carnet continu (plus réaliste, plus complexe et plus risqué).
- Valeur de référence = `capitaux propres + multiple × bénéfice glissant`, utilisée comme **ancrage affiché** (pas un prix imposé).
- Indices : indice régional et indice mondial des entreprises cotées.

### 10.3 Cession de parcelles construites
**[DÉCISION D-26 — validée]** Il n'y a pas de vente d'entreprise : **vendre, c'est mettre une parcelle (construite ou non) aux enchères** (`MAP_AND_LAND.md` §7). Sont cédés la parcelle, ses bâtiments et les stocks de ces bâtiments ; **les employés restent au joueur** et l'entreprise vendeuse subsiste. La valeur affichée s'appuie sur les statistiques certifiées de la parcelle (actifs + multiple du bénéfice glissant).

### 10.4 Risques
Délits d'initiés (info privée sur la production du joueur, atténuée par la publication périodique de comptes), manipulation de cours (plafond de variation journalière, limites d'ordres), dilution abusive (limites d'émission).

---

## 11. Interactions avec les autres systèmes

| Système | Lien |
|---------|------|
| Employés | Prix d'achat (actif) et entretien quotidien = coûts majeurs ; marché des employés entre joueurs (`EMPLOYEES.md` §7) |
| Parcelles | Fertilité, gisement, attractivité ; prix foncier dépend des revenus potentiels |
| Progression | Déblocage de produits/recettes ; objectifs basés sur indicateurs économiques |
| Multijoueur | Ordres, contrats, parts : toutes les transactions passent par commandes serveur |
| Temps | Tous les flux sont par heure de jeu ; saisons liées au calendrier |

---

## 12. Données nécessaires (tables principales)

`Holding`, `Company`, `ProductDef`, `RecipeDef`, `BuildingDef`, `RegionEconomy` (population, richesse, indices), `PriceState` (produit × région : `P_ref`, `last_trade`, `volume_24h`), `Order`, `Trade`, `Inventory`, `Shipment`, `Contract`, `Loan`, `CreditScore`, `ShareIssue`, `Holding`, `LedgerEntry`, `WorldIndicators` (M, inflation, taux directeur).

---

## 13. Limites et risques d'équilibrage (synthèse)

| Risque | Détection | Parade |
|--------|-----------|--------|
| Inflation | Indice de prix agrégé > cible | Taxes, taux, puits (entretien, frais) |
| Chaîne « dominante » | Part de joueurs dans une chaîne > seuil | Rendements décroissants, rotation de demande |
| Pénurie permanente d'un T0 | Prix à la borne haute > N jours | Gisements/parcelles supplémentaires, contrats PNJ ponctuels |
| Arbitrage régional sans risque | Écarts de prix > coût de transport | Frais, délais, capacité de fret |
| Manipulation d'indice | Volumes anormaux entre comptes liés | Exclusion de l'indice, plafonds |
| Marché peu liquide au démarrage | Spreads PNJ élevés | Liquidité PNJ renforcée tant que joueurs < seuil |

---

## 14. Équilibrage : méthode

1. Construire un **simulateur économique headless** (bots agents) qui exécute des mois de jeu en quelques minutes avec le même code de simulation.
2. Jeux d'essai : économie fermée (stabilité), arrivée de 100 joueurs, choc d'offre, tentative de monopole.
3. Boucle : modifier les données → lancer la simulation → comparer aux indicateurs cibles (marges par famille, ROI parcelle, durée de remboursement, inflation).
4. Cibles initiales (à valider) : marge brute T1 15-30 %, T3 20-40 %, commerce 10-25 % ; retour sur investissement d'une parcelle de départ en 7-14 jours réels.

---

## 15. Évolutions possibles

Événements mondiaux (sécheresse, pénurie), embargos régionaux, droits de douane, brevets et R&D, énergie renouvelable, marchés à terme (futures), banques de joueurs, assurances, syndicats.

## Marché entre joueurs (MVP solo)
- Les employés (cartes) et les matières premières se vendent par annonces à prix libre (plafond : 5 × le prix de référence). Le recrutement passe par le marché (plus de pool à prix fixe).
- Prototype solo : vendeurs/acheteurs PNJ renouvelés chaque jour de jeu à la place des autres joueurs. Le cours dynamique (saturation, bruit) sert de référence et de prix suggéré.
