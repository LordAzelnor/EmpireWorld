# EMPIRE WORLD — MAP AND LAND

> Version 0.1. Valeurs indicatives, à calibrer par simulation. Décisions à valider marquées **[DÉCISION D-xx]**.

---

## 1. Principes

1. **La géographie crée l'économie** : climat, relief, gisements, population et distances génèrent des différences de prix, donc des échanges.
2. **Le foncier est un actif et un outil** : une parcelle se choisit pour ce qu'elle permet de produire, de vendre ou de revendre.
3. **Rareté lisible** : une lettre (S → H) résume la qualité, mais chaque attribut reste consultable.
4. **Monde généré, puis figé** : la carte est générée de façon procédurale à partir d'une graine, validée à la main, puis stockée comme donnée. Elle ne change pas pendant la vie d'un monde de jeu (sauf découvertes de gisements).
5. **Mobile-friendly** : le zoom par paliers (monde → région → parcelle → slots) évite de dessiner des milliers d'objets à la fois.

---

## 2. Structure du monde

### 2.1 Hiérarchie
```
Monde de jeu
 └─ Continent / zone (cosmétique + climat dominant)
     └─ Région (unité économique : un marché par produit)
         └─ Parcelle (propriété foncière)
             └─ Slots (emplacements de bâtiments)
```

### 2.2 Carte stylisée semi-réaliste
Monde **inspiré de la géographie réelle sans en reprendre les pays** : continents reconnaissables, noms fictifs, climats variés. Avantages : lisibilité immédiate (« ici, c'est tempéré, là, c'est aride »), pas de contraintes de représentation politique ou de marque.

### 2.3 Taille du monde
**[DÉCISION D-08 révisée, D-35]** Le nombre de parcelles est dimensionné pour que le **plafond par joueur (D-29) suffise à empêcher tout accaparement** : un joueur ne peut pas tout prendre, et il reste toujours des parcelles disponibles.
- **Règle de dimensionnement** : au moins **40 parcelles par joueur** du monde (joueurs maximum). Même si tous les joueurs atteignaient le plafond de 20 parcelles, **au plus 50 % des parcelles seraient occupées**. En pratique (moyenne de 6 à 10 parcelles par joueur), l'occupation reste autour de 15 à 25 %.
- **MVP / alpha** : 1 continent, **6 régions**, **≈ 4 200 parcelles** (≈ 700 par région), pour 100 joueurs au plus.
- **Cible** : monde de 300 à 500 joueurs, 12 puis 24 régions, **12 000 à 25 000 parcelles**.
- **Parcelles petites** : la surface d'une parcelle est faible (quelques hectares) pour en loger beaucoup ; les raretés élevées sont plutôt « meilleures » que « plus grandes ».
- **Extension du monde** : quand l'occupation moyenne d'une région dépasse **50 %**, une nouvelle région est ouverte (par vagues, sans toucher aux parcelles existantes). Surplus de parcelles libres visé : **au moins 50 %** en permanence.
- **Anti-contournement** : le plafond est vérifié par le serveur à chaque achat et chaque enchère, et s'applique à l'ensemble des comptes liés (`ECONOMY.md` §10, détection de collusion).
- **Conséquences techniques** : charger les parcelles **par région et à la demande** (`MAP_AND_LAND.md` §12), données statiques compactes, générateur de monde capable de produire plusieurs milliers de parcelles par région.

---

## 3. Régions

### 3.1 Attributs d'une région (`RegionDef` / `RegionState`)
| Attribut | Rôle |
|----------|------|
| `climate` | Tempéré, méditerranéen, aride, tropical, froid : conditionne cultures et saisons |
| `population`, `growth_rate` | Demande finale et offre de travail |
| `wealth_index` | Pouvoir d'achat (demande, salaires) |
| `wage_index`, `living_cost_index` | Indice de coût régional : prix du pool de candidats PNJ |
| `land_price_index` | Multiplicateur de prix des parcelles |
| `tax_profile` | Impôts, taxe foncière, taxe de transaction |
| `deposits` | Gisements disponibles (types, richesse) |
| `trade_hubs` | Ports, gares : réduisent les coûts de transport |
| `neighbors` | Graphe de distances et modes de transport |
| `demand_profile` | Consommation par habitant par produit |
| `specialty_tags` | Bonus sectoriels régionaux (ex. « Vallée fertile ») |

### 3.2 Spécialisation régionale
Chaque région doit avoir **un fort avantage et un manque** pour forcer les échanges (ex. : riche en minerai mais sans terres fertiles). Test de conception : si deux régions ont les mêmes forces et manques, l'une est redondante.

### 3.3 Interactions
- Région → économie : un marché par produit, indices propres.
- Région → employés : main-d'œuvre, salaires, coût de vie.
- Région → progression : débloquée par niveau (extension du monde jouable).
- Région → multijoueur : unité naturelle de découpage serveur (shard/cache).

### 3.4 Limites et risques
Régions trop grandes (peu d'échanges) ou trop petites (peu de parcelles) ; régions « mortes » si peu de joueurs. Parade : débloquer les régions par vagues, concentrer les nouveaux joueurs sur peu de régions, teneur PNJ plus généreux dans les régions peu peuplées.

---

## 4. Parcelles

### 4.1 Définition (`Parcel`)
| Champ | Description |
|-------|-------------|
| `id`, `region_id`, `geometry` | Identité et forme (polygone) |
| `area_ha` | Superficie |
| `rarity` | S/A/B/C/D/E/F/G/H |
| `parcel_type` | Type (D-28) : agricole, extraction, transformation, industrielle, commerciale, services/tech, ou **mixte** |
| `compatible_types` | Types d'entreprise autorisés à posséder et construire ici (1 type, ou 2 pour une parcelle mixte) |
| `price`, `last_sale_price` | Prix courant et historique |
| `company_id` | Entreprise propriétaire de la parcelle (vide si libre ou système) |
| `holding_id` | Société (dérivée de l'entreprise) |
| `fertility` | 0-100 : rendement agricole |
| `deposit` | Gisement : type, richesse, réserve restante |
| `attractiveness` | 0-100 : attrait pour les clients et les employés |
| `commercial_potential` | 0-100 : trafic de clients potentiels |
| `expansion_potential` | Nombre de parcelles voisines libres ; possibilité d'acheter les parcelles voisines ; potentiel de slots supplémentaires |
| `sector_bonuses` | Liste de bonus (+X % sur une famille ou un produit) |
| `slot_count` | Nombre de slots construits possibles |
| `water_access`, `road_access`, `energy_access` | Contraintes d'implantation |

### 4.2 Géométrie
**[DÉCISION D-18]** Parcelles = **polygones issus d'un diagramme de Voronoï** par région (formes organiques, bien adaptées à une carte stylisée) ; à l'intérieur, **grille de slots** régulière (lisible au toucher). Alternative : grille hexagonale (plus simple à coder, moins naturelle).

### 4.3 Slots
`slot_count = floor(area_ha / slot_size)`, avec `slot_size` dépendant du type de bâtiment. Un slot reçoit un bâtiment ; les bâtiments « larges » occupent plusieurs slots. Les slots non constructibles (marais, roche) se déduisent de la qualité de la parcelle.

---

### 4.4 Propriété et exploitation (D-23)
- L'**entreprise est créée par le joueur dès le début du jeu** (avec sa société). **Les parcelles qu'il achète appartiennent à l'entreprise** à laquelle il les rattache. **Il n'y a pas de location.**
- Une entreprise peut posséder **plusieurs parcelles** ; une parcelle appartient à **une seule** entreprise (ou à personne si elle est libre).
- **Vente** : vendre, c'est mettre la parcelle aux enchères (§7). La parcelle et ce qui s'y trouve changent de propriétaire (§7.4) ; l'entreprise vendeuse continue d'exister, même sans parcelle.
- **Plafonds** : nombre de parcelles (D-29) dépend du niveau de la société ; le nombre d'entreprises est limité par le nombre de parcelles (D-25) (`PROGRESSION.md` §7).

### 4.5 Types de parcelle et d'entreprise (D-28)
Les **types de parcelle** reprennent les **six familles** d'activité, plus les parcelles **mixtes** :

| Type | Attributs dominants |
|------|---------------------|
| Agricole | Fertilité, accès à l'eau |
| Extraction | Gisement |
| Transformation | Accès à l'eau, à l'énergie et aux matières, proximité d'un hub |
| Industrielle | Surface, accès route/rail et énergie |
| Commerciale | Potentiel commercial, attractivité |
| Services / tech | Attractivité, accès réseau et énergie |
| **Mixte** | Deux types à la fois |

**Règle** : **une entreprise ne peut posséder et construire que sur une parcelle de son type.** Une parcelle mixte accepte les entreprises de l'un de ses **deux** types (`compatible_types`).
- Les **bâtiments de production** sont ceux de la famille de l'entreprise ; les **bâtiments de soutien** (entrepôt, bureau) sont autorisés sur toutes les parcelles.
- Les parcelles **mixtes sont plus rares** : elles ne sont générées qu'à partir de la rareté **C** (C, B, A, S), pour environ 6 % des parcelles d'une région. Elles offrent de la flexibilité (changer de stratégie, installer une entreprise d'une autre famille) au prix d'une valeur plus élevée.
- **Intégration verticale** : elle passe par plusieurs entreprises de familles différentes (autant d'entreprises que de parcelles, D-25), chacune sur des parcelles de son type, reliées par les chaînes de production de `ECONOMY.md`.
- **Garantie de génération** : chaque région contient une proportion minimale de chaque type (≈ 8 % ou plus) pour ne bloquer aucune famille, et la zone de départ contient des parcelles de tous les types (raretés D à F).
- Le **type est fixé à la génération**. Argument : règle lisible, qui rend la carte utile (on cherche la bonne parcelle) et crée des échanges entre joueurs de familles différentes.

---

---

## 5. Raretés S/A/B/C/D/E/F/G/H

> **[DÉCISION D-04] Validée** : échelle à **9 niveaux** (la lettre E est ajoutée), **S la plus haute et H la plus basse**. Les définitions étant des données, un renommage futur reste trivial.

### 5.1 Effet de la rareté
La rareté **ne détermine pas** le rendement exact, elle détermine **la plage de tirage** de chaque attribut et le nombre de bonus sectoriels.

| Rareté | Proportion cible | Plage d'attributs (0-100) | Bonus sectoriels | Multiplicateur de prix (départ) |
|--------|------------------|---------------------------|------------------|---------------------------------|
| S | 1 % | 85-100 | 3 | × 12 |
| A | 3 % | 75-95 | 2-3 | × 6 |
| B | 7 % | 65-85 | 2 | × 3 |
| C | 15 % | 55-75 | 1-2 | × 1,8 |
| D | 22 % | 47-65 | 1 | × 1,2 |
| E | 22 % | 38-58 | 0-1 | × 1,0 |
| F | 15 % | 30-50 | 0-1 | × 0,75 |
| G | 10 % | 20-40 | 0 | × 0,5 |
| H | 5 % | 10-30 | 0 | × 0,35 |

### 5.2 Règles de génération
- La rareté résulte d'un **score global** (somme pondérée des attributs + bonus) puis du rang de la parcelle dans la distribution de la région. Les cibles de proportion sont respectées par région.
- Une parcelle de rareté élevée est **spécialisée** : un attribut très haut, les autres moyens, pour éviter des parcelles « bonnes partout ».
- Les parcelles de départ pour les nouveaux joueurs sont de rareté **D à F**, **du type de la première entreprise**, sans pénalité cachée, dans la zone protégée.

### 5.3 Risques d'équilibrage
- S/A trop puissantes → le jeu devient un jeu de collection foncière (parade : rendements décroissants, taxe foncière progressive, rareté qui augmente le prix plus vite que le rendement).
- H/G sans intérêt → les rendre utiles pour des usages précis (entrepôts, logistique, services peu exigeants) et bon marché pour les débutants.

---

## 6. Prix des parcelles

```
prix = area_ha × prix_base_région × mult_rareté × score_attributs × indice_demande
score_attributs = 0,4 × valeur_productive + 0,3 × potentiel_commercial + 0,2 × attractivité + 0,1 × potentiel_expansion
indice_demande = f(ventes récentes dans la région, revenus moyens, crédit disponible)
```
- **Prix de départ** (marché primaire) : fixé par la formule.
- **Prix de revente** : fixé librement par le vendeur, avec **garde-fous** (écart max par rapport à la valeur estimée) pour limiter la manipulation.
- **Valeur estimée** affichée pour chaque parcelle (aide à la décision).

---

## 7. Marché foncier et transactions

### 7.1 Accès : la carte du monde, plus une liste
- **Entrée principale : la carte du monde.** Les parcelles deviennent visibles quand on **zoome suffisamment** ; chacune est colorée selon son état (libre, à moi, occupée, en enchère) et affiche son type et sa rareté. **Un clic sur une parcelle ouvre l'écran de la parcelle** (§7.2).
- **Liste « Marché foncier » (complémentaire)** : liste des parcelles disponibles et en enchère, **regroupées par région puis par type de parcelle**, avec filtres (état, rareté, construite ou vierge, type compatible avec mes entreprises, fourchette de prix, surface) et tris (prix, rareté, temps restant, valeur estimée). Un appui sur une ligne ouvre le même écran de la parcelle et recentre la carte.
- Mobile : régions en accordéon, liste virtualisée. PC : tableau triable.

### 7.2 Écran de la parcelle
Écran unique, avec un contenu qui dépend de l'état de la parcelle :
- **Parcelle occupée** (par un autre joueur) : informations publiques (propriétaire, type d'entreprise, rareté, type, surface, attributs, bonus, bâtiments visibles) ; rien d'autre, sauf si elle est en enchère (fiche certifiée, §7.4).
- **Ma parcelle** : informations complètes et accès à la gestion (construction, bâtiments, employés).
- **Parcelle libre** : fiche de la parcelle, valeur estimée, et deux issues selon sa rareté :
  - **« Acquérir »** au **prix d'achat** pour les raretés B à H, **à condition que le niveau du joueur le permette** (D-30) ; sinon le bouton est grisé et indique le niveau requis.
  - **« Enchérir »** pour les raretés **S et A**, vendues par **enchère système** (validé).
- **Parcelle mise aux enchères par un joueur** : bloc d'enchère avec **mise actuelle**, meneur (« Vous » si c'est vous), **temps restant**, bouton unique **« Enchérir +X »** (nouvelle mise totale et liquidités restantes affichées) et historique des dernières mises.
- **Conditions d'acquisition** (achat ou enchère), vérifiées et expliquées à l'écran : niveau requis (D-30), **type compatible** avec au moins une de mes entreprises (D-28, je choisis laquelle la reçoit), plafond de parcelles non atteint (D-29), liquidités suffisantes.

### 7.3 Règles des enchères (D-27, validées)
- **Pas prédéfini** : X = max(1 % de la mise courante, plancher régional), arrondi. Un seul bouton sur mobile ; sur PC, un montant libre ≥ X est possible par confort.
- **Durée** : choisie par le vendeur parmi 6, 12, 24 ou 48 heures **réelles** (défaut 24 h), indépendamment de `time_scale`.
- **Prolongation anti-sniping** : une mise dans les 10 dernières minutes repousse la fin de 10 minutes (plafond de 6 h cumulées).
- **Prix de départ** : fixé par le vendeur, au minimum 50 % de la valeur estimée (anti-blanchiment par ventes à bas prix entre comptes liés).
- **Séquestre** : la mise est bloquée sur les liquidités ; libérée dès que le joueur est surenchéri. Impossible d'enchérir au-delà de ses liquidités disponibles.
- **Vendeur** : ne peut pas enchérir sur sa propre parcelle ; peut annuler tant qu'il n'y a **aucune mise**.
- **Sans mise** : pas de vente ; la parcelle reste au vendeur ; les frais de mise en vente ne sont pas remboursés.
- **Résolution** : serveur seul, par ordre de réception. Chaque mise porte la mise courante que le joueur a vue ; si elle est dépassée entre-temps, elle est refusée avec le nouveau montant.
- **Notifications** : « vous avez été surenchéri », « enchère gagnée / perdue », « fin dans 10 minutes ».
- **Enchères système** : raretés **S et A** du marché primaire (validé) et parcelles saisies par la banque (`ECONOMY.md` §9). **Toutes les autres parcelles libres** (B à H) sont disponibles **au prix d'achat** (validé).

### 7.4 Parcelle construite vendue aux enchères (D-26)
- **Transférés** : la parcelle, ses **bâtiments**, les **stocks situés dans ses bâtiments** et l'historique de statistiques de la parcelle.
- **Non transférés** : liquidités, dettes (portées par la société), ordres de marché (annulés à la mise en vente) et **employés** : ils appartiennent au joueur (`EMPLOYEES.md` §7.1).
- **Acheteur** : doit posséder une entreprise **dont le type est compatible** avec celui de la parcelle ; les bâtiments transférés sont de ce type (ou de soutien).
- **Conditions préalables** : aucun nantissement sur la parcelle ; aucun contrat d'approvisionnement actif lié à ses bâtiments (résiliation possible avec pénalités à la charge du vendeur).
- **Parcelle gelée pendant l'enchère** : plus de démolition ni de vente de stocks ; la production continue (tant que le vendeur garde ses employés en poste) et les nouveaux stocks sont inclus dans la vente.
- **Fiche certifiée** (calculée par le serveur, non falsifiable) : bâtiments et niveaux, **postes à pourvoir** (nombre et familles de compétence requises), valeur des stocks, chiffre d'affaires et marge de la parcelle sur les 30 derniers jours de jeu (réalisés avec les employés du vendeur : l'acheteur doit recruter les siens).
- **Employés** : ils **ne suivent pas** la parcelle. À la clôture, ceux qui y étaient affectés redeviennent **disponibles chez le vendeur** ; l'acheteur recrute sur le marché des employés (`EMPLOYEES.md` §7).

### 7.5 Frais, taxes et anti-abus
- **Frais de mise en vente** (non remboursables, valeur de départ 0,5 % du prix de départ) et **taxe de transaction** sur le prix final, payée par le vendeur (valeur de départ 3 %) : puits monétaires.
- **Taxe anti-spéculation** progressive en cas de revente rapide (< 14 jours de jeu) et délai minimal de détention avant une nouvelle mise en vente.
- **Détection de collusion** : comptes liés, allers-retours entre les mêmes parties, prix anormalement bas ; plafonds de transactions.
- Une parcelle **nantie** (garantie de crédit) ne peut pas être mise aux enchères tant que le nantissement n'est pas levé.

### 7.6 Autres règles foncières
- **Taxe foncière** : prélevée en continu, progressive selon le nombre de parcelles du joueur ; incite à utiliser le sol (puits monétaire, limite l'accaparement).
- **Parcelles laissées vides** : au-delà d'un délai, taxe majorée.
- **Parcelles voisines** : acheter les parcelles contiguës (du même type) agrandit un site d'exploitation ; le potentiel d'agrandissement (§9) en tient compte.

---

## 8. Gisements et ressources

- Un gisement possède : `type`, `richness`, `reserve_total`, `reserve_left`.
- **Épuisement** : la richesse baisse lorsque la réserve passe sous certains seuils.
- **Exploration** (famille 6) : un service peut découvrir de nouveaux gisements sur des parcelles libres, moyennant un coût et un aléa ; les découvertes sont publiques pour la région (ou privées au propriétaire de la parcelle, à décider).
- **Fertilité** : peut être améliorée (engrais, irrigation) et dégradée (monoculture) ; renouvellement par jachère. Introduit une gestion à long terme de la terre.
- **Eau** : contrainte d'accès qui ouvre ou ferme des cultures (peut être un bonus régional).

---

## 9. Attractivité, potentiel commercial, agrandissement

- **Attractivité** : combine proximité de hub, qualité de l'environnement (bâtiments voisins, cohérence de zone), services publics PNJ. Influence le trafic des magasins.
- **Potentiel commercial** : base de clients PNJ accessibles ; dépend de la densité de population et de la proximité des axes.
- **Potentiel d'agrandissement** : combien de voisines sont libres ou rachetables ; possibilité de lotissement. Évite un cul-de-sac stratégique et crée une compétition pour les voisines clés.
- **Effets de voisinage** : une zone dense en entreprises du même secteur crée un **pôle** (bonus de grappe : +X % de productivité pour la famille concernée si N entreprises du secteur dans la région) ; saturation si trop (rendements décroissants).

---

## 10. Interactions avec les autres systèmes

| Système | Lien |
|---------|------|
| Économie | Fertilité/gisement → rendements ; prix foncier → capital ; taxes |
| Employés | Population → renouvellement du pool PNJ ; indice de coût régional (prix du pool) |
| Finance | Parcelles comme garantie de crédit ; valeur d'actif pour la notation et la bourse |
| Progression | Caps de parcelles, régions débloquées, parcelles premium accessibles par niveau |
| Multijoueur | Registre foncier autoritaire, enchères, séquestres ; zone protégée des débutants |
| Temps | Épuisement, fertilité, saisons, taxes périodiques |

---

## 11. Données nécessaires

`WorldDef` (graine, version), `RegionDef`/`RegionState`, `ParcelDef` (statique : géométrie, attributs d'origine) + `ParcelState` (propriétaire, bâtiments, réserve gisement, fertilité courante, prix), `SlotState`, `DepositState`, `RarityDef`, `LandListing`, `LandAuction`, `LandSale` (historique), `RegionRoad`/`TransportGraph`.

**Séparation statique/dynamique** : la géométrie et les attributs d'origine sont embarqués avec le client (fichiers de données versionnés) ; seul l'état dynamique transite par le réseau. Gain important pour le mobile (données légères).

---

## 12. Rendu, carte du monde et performance mobile

### 12.1 La carte façon Grepolis
Vue stratégique 2D du dessus, monde peint, avec **quatre paliers de zoom** :

| Palier | Ce qu'on voit | Interaction |
|--------|---------------|-------------|
| Z0 Monde | Continents et océans peints, noms de régions, indicateurs agrégés | Appui sur une région pour y zoomer |
| Z1 Région | Frontières, hubs de transport, densité d'occupation par couleur | Pan et zoom |
| Z2 Parcelles | **Polygones de parcelles cliquables**, colorés par état (libre, à moi, occupée, en enchère), icône de type, lettre de rareté | **Clic = écran de la parcelle** (§7.2) |
| Z3 Détail | Icônes de bâtiments sur les parcelles, noms d'entreprises | Aperçu, accès rapide à la gestion |

Les parcelles n'apparaissent qu'à partir de Z2, pour la lisibilité et la performance. Couches d'information activables (fertilité, ressources, prix du foncier, propriétaires, types) et filtres visuels (libres seulement, enchères, mes parcelles, type compatible).

### 12.2 Techniques
- **Fond de carte (simple)** : une ou quelques grandes images peintes, ou des tuiles (par exemple 512×512) chargées selon le zoom ; un style plat suffit (D-31).
- **Parcelles** : polygones **pré-triangulés à l'export** (aucun calcul de Voronoï sur l'appareil), rassemblés en peu de maillages avec **couleur par sommet** ; un changement de propriétaire ou d'état met à jour des couleurs par lots à partir des deltas du serveur.
- **Icônes** (types, bâtiments) : instanciation groupée (`MultiMesh`) et atlas.
- **Sélection** : par grille d'indexation spatiale, jamais en parcourant toutes les parcelles.
- **Gestes** : glisser avec inertie, pincement pour zoomer, double appui pour zoomer ; souris et molette sur PC.
- **Budgets** : au plus quelques centaines de parcelles interactives à l'écran en Z2, mises à jour regroupées par image.

## 13. Limites

- Nombre maximal de parcelles par joueur (selon niveau) ; nombre maximal de parcelles visibles simultanément.
- Pas de modification du terrain (relief) au MVP.
- Carte fixe pendant la vie d'un monde de jeu.

---

## 14. Risques d'équilibrage (synthèse)

| Risque | Parade |
|--------|--------|
| Accaparement de la meilleure terre | Caps par niveau, taxe progressive, taxe de vacance |
| Spéculation pure (flip) | Taxe anti-flip, plafond de variation de prix, délai de revente |
| Bulle foncière alimentée par le crédit | Plafond de LTV (crédit/valeur) sur les parcelles |
| Région vide/surpeuplée | Déblocage par vagues, parcelles supplémentaires, incitations de relocalisation |
| Génération produisant des parcelles injustes | Validation par simulation + revue manuelle du monde généré |
| Aucune parcelle du bon type à proximité (D-28) | Proportion minimale de chaque type par région, parcelles mixtes, zone de départ complète |

---

## 15. Évolutions possibles

Nouveaux continents (mises à jour de contenu), événements géographiques (inondations, sécheresses), infrastructures publiques construites par des joueurs (routes, ports), villes dynamiques, zones franches, droits miniers, cadastre public (historique de propriétés), cartographie 3D légère.


---

## Addendum — Monde réel et biomes (D-36)

- **Carte** : projection équirectangulaire (x = longitude, y = −latitude), grille de biomes de 0,25° (`empire/data/biome_map.json`, générée par `tools/build_biome_map.py` depuis Natural Earth).
- **Biomes** (12) : océan, glace, toundra, taïga, forêt tempérée, steppe, méditerranéen, désert, savane, forêt tropicale, montagne, semi-aride. Chaque biome fixe une **densité de parcelles** et des **multiplicateurs de type** (`biomes.json`).
- **Régions** (`regions.json`) : 32 zones géographiques réelles (centre + rayon en degrés) ; chaque bloc de terre de 1° est rattaché à la région la plus proche ; le nombre de parcelles par région est proportionnel à sa surface pondérée par la densité des biomes (minimum 20).
- **Parcelles** : points sur la terre ferme, séparés par une distance minimale (tirage « dart throwing » déterministe), affichés en ronds.
- **Affichage** : dézoomé, une bulle par région avec le nombre de parcelles disponibles ; un clic sur la bulle zoome sur la région et affiche ses parcelles ; un clic sur un rond ouvre l'écran parcelle. Retour : bouton, clic droit ou dézoom.
- **Côtes** : polygones vectoriels (Natural Earth 50m, simplifiés puis lissés par Chaikin pour arrondir les angles ; `tools/build_coast.py` → `coast.json`), triangulés au chargement et texturés par la carte des biomes ; halo d'eau peu profonde et trait de côte antialiassé. Les lacs sont des polygones à part.
- **Limites connues** : climat approximatif (pas de relief ni de précipitations réelles) ; frontières entre biomes floues (trame de 0,25° adoucie) ; triangulation des côtes ≈ 2 s au chargement (à pré-calculer si besoin sur mobile).
