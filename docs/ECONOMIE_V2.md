# Économie V2 — catalogue (implémenté le 28/11/2026, prix à rééquilibrer)

Document de travail issu du cahier des charges du 28/11/2026. Les lignes marquées **\*** sont de nouveaux bâtiments de production. Les prix sont des **premières valeurs** (marge calculée ≈ +30 à +40 % sur le coût des intrants), à rééquilibrer ensuite.

## 1. Principes retenus

- Trois types de produits : **matière première** → **intermédiaire** → **produit fini**. Le type est une donnée (`type`), pas une règle codée en dur : ce qui est vendable aux PNJ est le champ `sellable_pnj` (ex. Fruits, Légumes, Viande sont des matières premières vendables aux PNJ via le Supermarché).
- Chaque produit a au moins un usage : intrant d'une recette, produit fini vendu aux PNJ, ou matériau de construction.
- Données séparées du code : `products.json` (produits), `buildings.json` (production + vente), `sales.json` (courbes de vente par niveau).
- Vente aux PNJ : 1 énergie pour 10 unités, prise au lancement (depuis le 30/12/2026 ; gratuite auparavant). Contrats humains jamais acceptés automatiquement.

## 2. Produits (79)

### Agriculture

| Produit | Type | Prix | Recette (par cycle) | Producteur | Vendable PNJ | Vendu par |
|---|---|---|---|---|---|---|
| Blé | Matière première | 0.60 $ | → 100 en 4 h | Champ de blé | non | — |
| Maïs | Matière première | 0.55 $ | → 100 en 4 h | Champ de maïs * | non | — |
| Pommes de terre | Matière première | 0.50 $ | → 110 en 4 h | Champ de pommes de terre * | non | — |
| Légumes | Matière première | 0.90 $ | → 100 en 4 h | Serre | oui | Supermarché |
| Fruits | Matière première | 0.80 $ | → 80 en 4 h | Verger | oui | Supermarché |
| Lait | Matière première | 0.70 $ | → 120 en 6 h | Élevage laitier | non | — |
| Coton | Matière première | 0.65 $ | → 90 en 5 h | Plantation de coton * | non | — |
| Bois | Matière première | 0.50 $ | → 120 en 5 h | Exploitation forestière * | non | — |

### Élevage

| Produit | Type | Prix | Recette (par cycle) | Producteur | Vendable PNJ | Vendu par |
|---|---|---|---|---|---|---|
| Viande | Matière première | 2.00 $ | → 50 en 6 h | Élevage de bétail * | oui | Supermarché |
| Œufs | Matière première | 1.20 $ | → 80 en 5 h | Poulailler * | non | — |
| Cuir | Matière première | 1.50 $ | → 20 en 6 h | Élevage de bétail * | non | — |

### Extraction

| Produit | Type | Prix | Recette (par cycle) | Producteur | Vendable PNJ | Vendu par |
|---|---|---|---|---|---|---|
| Pierre | Matière première | 0.40 $ | → 150 en 4 h | Carrière | non | — |
| Sable | Matière première | 0.30 $ | → 150 en 4 h | Sablière * | non | — |
| Minerai de fer | Matière première | 1.20 $ | → 60 en 5 h | Mine de fer | non | — |
| Minerai de cuivre | Matière première | 1.60 $ | → 50 en 5 h | Mine de cuivre * | non | — |
| Bauxite (aluminium) | Matière première | 1.40 $ | → 50 en 5 h | Mine de bauxite * | non | — |
| Charbon | Matière première | 0.90 $ | → 80 en 5 h | Mine de charbon * | non | — |
| Pétrole | Matière première | 1.50 $ | → 60 en 6 h | Puits de pétrole | non | — |
| Eau | Matière première | 0.10 $ | → 300 en 3 h | Station de pompage * | non | — |

### Alimentaire

| Produit | Type | Prix | Recette (par cycle) | Producteur | Vendable PNJ | Vendu par |
|---|---|---|---|---|---|---|
| Farine | Intermédiaire | 0.97 $ | 100 Blé → 80 en 4 h | Moulin | non | — |
| Beurre | Produit fini | 2.73 $ | 60 Lait → 20 en 5 h | Laiterie | oui | Supermarché |
| Fromage | Produit fini | 2.18 $ | 60 Lait → 25 en 6 h | Laiterie | oui | Supermarché |
| Yaourts | Produit fini | 0.78 $ | 60 Lait → 70 en 5 h | Laiterie | oui | Supermarché |
| Pain | Produit fini | 0.84 $ | 80 Farine → 120 en 4 h | Boulangerie | oui | Supermarché |
| Pâtes | Produit fini | 1.14 $ | 60 Farine, 10 Œufs → 80 en 4 h | Fabrique de pâtes * | oui | Supermarché |
| Biscuits | Produit fini | 1.47 $ | 50 Farine, 15 Beurre, 10 Œufs → 90 en 5 h | Biscuiterie * | oui | Supermarché |
| Jus de fruits | Produit fini | 1.23 $ | 80 Fruits, 20 Eau → 70 en 4 h | Usine de boissons * | oui | Supermarché |
| Boissons | Produit fini | 1.00 $ | 60 Eau, 30 Fruits, 20 Plastique → 90 en 4 h | Usine de boissons * | oui | Supermarché |
| Eau en bouteille | Produit fini | 0.64 $ | 100 Eau, 20 Plastique → 100 en 3 h | Usine de boissons * | oui | Supermarché |
| Conserves | Produit fini | 2.00 $ | 60 Légumes, 20 Emballages → 60 en 5 h | Conserverie * | oui | Supermarché |
| Viande transformée | Produit fini | 3.22 $ | 40 Viande, 10 Emballages → 40 en 5 h | Atelier de charcuterie * | oui | Supermarché |
| Produits surgelés | Produit fini | 1.31 $ | 50 Pommes de terre, 30 Légumes, 15 Emballages → 80 en 5 h | Usine de surgelés * | oui | Supermarché |
| Plats préparés | Produit fini | 2.40 $ | 30 Pommes de terre, 20 Viande, 20 Légumes, 10 Emballages → 50 en 6 h | Cuisine industrielle * | oui | Supermarché |

### Bois et papier

| Produit | Type | Prix | Recette (par cycle) | Producteur | Vendable PNJ | Vendu par |
|---|---|---|---|---|---|---|
| Planches (bois de construction) | Intermédiaire | 0.87 $ | 80 Bois → 60 en 4 h | Scierie | non | — |
| Papier | Intermédiaire | 0.87 $ | 80 Bois → 60 en 5 h | Papeterie * | non | — |
| Carton | Intermédiaire | 1.36 $ | 60 Papier → 50 en 5 h | Cartonnerie * | non | — |
| Emballages | Intermédiaire | 1.92 $ | 40 Carton, 10 Plastique → 50 en 4 h | Usine d'emballage * | non | — |

### Métaux et chimie

| Produit | Type | Prix | Recette (par cycle) | Producteur | Vendable PNJ | Vendu par |
|---|---|---|---|---|---|---|
| Acier | Intermédiaire | 2.57 $ | 60 Minerai de fer, 30 Charbon → 50 en 6 h | Aciérie * | non | — |
| Pièces métalliques | Intermédiaire | 3.34 $ | 40 Acier → 40 en 5 h | Atelier de pièces métalliques | non | — |
| Cuivre raffiné | Intermédiaire | 2.96 $ | 60 Minerai de cuivre, 20 Charbon → 50 en 5 h | Affinerie * | non | — |
| Aluminium raffiné | Intermédiaire | 3.31 $ | 60 Bauxite (aluminium), 20 Charbon → 40 en 5 h | Affinerie * | non | — |
| Plastique | Intermédiaire | 1.95 $ | 60 Pétrole → 60 en 5 h | Usine pétrochimique * | non | — |
| Caoutchouc | Intermédiaire | 2.24 $ | 40 Pétrole, 10 Charbon → 40 en 5 h | Usine pétrochimique * | non | — |
| Verre | Intermédiaire | 0.70 $ | 60 Sable, 10 Charbon → 50 en 5 h | Verrerie * | non | — |

### Construction

| Produit | Type | Prix | Recette (par cycle) | Producteur | Vendable PNJ | Vendu par |
|---|---|---|---|---|---|---|
| Briques | Intermédiaire | 0.76 $ | 50 Pierre, 20 Sable, 10 Charbon → 60 en 4 h | Briqueterie * | non | — |
| Tuiles | Intermédiaire | 0.91 $ | 50 Pierre, 20 Sable, 10 Charbon → 50 en 4 h | Briqueterie * | non | — |
| Ciment | Intermédiaire | 1.09 $ | 60 Pierre, 20 Charbon → 50 en 5 h | Cimenterie * | non | — |
| Béton | Intermédiaire | 0.78 $ | 30 Ciment, 40 Sable, 30 Eau → 80 en 4 h | Centrale à béton * | non | — |
| Matériaux isolants | Intermédiaire | 1.74 $ | 40 Verre, 20 Plastique → 50 en 5 h | Usine d'isolants * | non | — |
| Plaques de plâtre | Intermédiaire | 1.37 $ | 40 Pierre, 30 Papier → 40 en 4 h | Usine de plâtre * | non | — |
| Fenêtres | Intermédiaire | 6.45 $ | 20 Verre, 10 Aluminium raffiné, 5 Bois → 10 en 5 h | Menuiserie * | non | — |
| Portes | Intermédiaire | 7.74 $ | 30 Planches (bois de construction), 10 Pièces métalliques → 10 en 5 h | Menuiserie * | non | — |

### Textile

| Produit | Type | Prix | Recette (par cycle) | Producteur | Vendable PNJ | Vendu par |
|---|---|---|---|---|---|---|
| Fil | Intermédiaire | 1.05 $ | 60 Coton → 50 en 5 h | Filature * | non | — |
| Tissu | Intermédiaire | 1.77 $ | 50 Fil → 40 en 5 h | Usine textile | non | — |
| Vêtements | Produit fini | 4.78 $ | 40 Tissu → 20 en 5 h | Atelier de confection * | oui | Magasin de vêtements |
| Chaussures | Produit fini | 7.44 $ | 10 Cuir, 10 Caoutchouc, 10 Tissu → 10 en 6 h | Fabrique de chaussures * | oui | Magasin de vêtements |

### Mobilier

| Produit | Type | Prix | Recette (par cycle) | Producteur | Vendable PNJ | Vendu par |
|---|---|---|---|---|---|---|
| Tables et chaises | Produit fini | 7.21 $ | 40 Planches (bois de construction), 5 Pièces métalliques → 10 en 6 h | Atelier de menuiserie * | oui | Magasin de meubles |
| Lits | Produit fini | 20.82 $ | 30 Planches (bois de construction), 20 Tissu, 5 Acier → 5 en 6 h | Atelier de menuiserie * | oui | Magasin de meubles |
| Canapés | Produit fini | 16.55 $ | 20 Tissu, 10 Planches (bois de construction), 10 Cuir → 5 en 8 h | Atelier d'ameublement * | oui | Magasin de meubles |
| Armoires | Produit fini | 23.87 $ | 40 Planches (bois de construction), 10 Pièces métalliques → 4 en 8 h | Atelier de menuiserie * | oui | Magasin de meubles |

### Électroménager

| Produit | Type | Prix | Recette (par cycle) | Producteur | Vendable PNJ | Vendu par |
|---|---|---|---|---|---|---|
| Réfrigérateurs | Produit fini | 65.75 $ | 30 Acier, 10 Plastique, 10 Composants électroniques → 3 en 8 h | Usine d'électroménager * | oui | Magasin de meubles |
| Machines à laver | Produit fini | 65.75 $ | 30 Acier, 10 Plastique, 10 Composants électroniques → 3 en 8 h | Usine d'électroménager * | oui | Magasin de meubles |

### Électronique

| Produit | Type | Prix | Recette (par cycle) | Producteur | Vendable PNJ | Vendu par |
|---|---|---|---|---|---|---|
| Composants électroniques | Intermédiaire | 4.43 $ | 20 Cuivre raffiné, 20 Plastique, 10 Aluminium raffiné → 40 en 5 h | Usine de composants * | non | — |
| Batteries | Intermédiaire | 9.78 $ | 20 Aluminium raffiné, 20 Cuivre raffiné, 10 Plastique → 20 en 6 h | Usine de batteries * | non | — |
| Écrans | Intermédiaire | 15.17 $ | 20 Verre, 20 Composants électroniques, 5 Plastique → 10 en 6 h | Usine d'écrans * | non | — |
| Téléphones | Produit fini | 65.93 $ | 20 Composants électroniques, 10 Batteries, 10 Écrans, 10 Aluminium raffiné, 10 Plastique → 8 en 8 h | Usine électronique * | oui | Magasin électronique |
| Ordinateurs | Produit fini | 152.99 $ | 30 Composants électroniques, 10 Batteries, 10 Écrans, 20 Acier, 10 Plastique → 4 en 10 h | Usine électronique * | oui | Magasin électronique |
| Tablettes | Produit fini | 83.52 $ | 20 Composants électroniques, 10 Batteries, 10 Écrans, 10 Aluminium raffiné → 6 en 8 h | Usine électronique * | oui | Magasin électronique |
| Téléviseurs | Produit fini | 70.15 $ | 20 Composants électroniques, 10 Écrans, 10 Plastique → 5 en 8 h | Usine électronique * | oui | Magasin électronique |
| Consoles | Produit fini | 49.14 $ | 30 Composants électroniques, 10 Plastique, 10 Cuivre raffiné → 5 en 8 h | Usine électronique * | oui | Magasin électronique |
| Serveurs | Intermédiaire | 164.16 $ | 50 Composants électroniques, 30 Acier, 20 Aluminium raffiné → 3 en 10 h | Usine d'équipements pro * | non | — |
| Équipements réseau | Intermédiaire | 62.40 $ | 30 Composants électroniques, 20 Plastique, 20 Cuivre raffiné → 5 en 8 h | Usine d'équipements pro * | non | — |

### Automobile

| Produit | Type | Prix | Recette (par cycle) | Producteur | Vendable PNJ | Vendu par |
|---|---|---|---|---|---|---|
| Pneus | Intermédiaire | 12.34 $ | 20 Caoutchouc, 10 Acier → 8 en 5 h | Usine de pneus * | non | — |
| Moteurs | Intermédiaire | 194.46 $ | 60 Pièces métalliques, 10 Composants électroniques, 10 Aluminium raffiné → 2 en 10 h | Usine de moteurs * | non | — |
| Carrosseries | Intermédiaire | 499.00 $ | 100 Acier, 30 Aluminium raffiné → 1 en 10 h | Usine de carrosseries * | non | — |
| Voitures | Produit fini | 1190.00 $ | 1 Carrosseries, 1 Moteurs, 4 Pneus, 20 Verre, 10 Composants électroniques, 20 Plastique, 1 Batteries → 1 en 16 h | Usine automobile * | oui | Concession automobile |
| Utilitaires | Produit fini | 1298.00 $ | 1 Carrosseries, 1 Moteurs, 4 Pneus, 20 Verre, 10 Composants électroniques, 20 Plastique, 1 Batteries, 30 Acier → 1 en 18 h | Usine automobile * | oui | Concession automobile |
| Camions | Produit fini | 2422.00 $ | 2 Carrosseries, 2 Moteurs, 6 Pneus, 10 Verre, 20 Composants électroniques, 60 Acier, 2 Batteries → 1 en 24 h | Usine automobile * | oui | Concession automobile |
| Bus | Produit fini | 2365.00 $ | 2 Carrosseries, 2 Moteurs, 6 Pneus, 60 Verre, 20 Composants électroniques, 40 Plastique, 2 Batteries → 1 en 24 h | Usine automobile * | oui | Concession automobile |

**Regroupements / retraits par rapport à ta liste** (règle « pas de doublon de rôle ») :

- *Bois de construction* = **Planches** ; *Produits textiles* = **Tissu / Vêtements** ; *Électroménager* générique = **Réfrigérateurs + Machines à laver** ; *Tables* + *Chaises* = **Tables et chaises** ; *Meubles* (ancien produit) remplacé par Tables et chaises / Lits / Canapés / Armoires.
- *Carburants* et *Produits chimiques* : retirés pour l'instant (aucun usage défini). Le **Caoutchouc** vient du pétrole (usine pétrochimique) pour ne pas ajouter de matière première.
- *Eau* ajoutée comme matière première (boissons, béton) : à confirmer.
- Anciens produits renommés : *Pommes* → **Fruits**. *Panier de courses*, *Outils (détail)*, *Panier premium*, *Outils* (ancien Atelier) sont supprimés ; l'ancien Atelier devient l'**Atelier de pièces métalliques**.
- Services (Conseil, Logiciels, Puissance de calcul, Hébergement cloud, Télécoms, Logistique, Finance) : **non détaillés ici**, voir questions ouvertes.

## 3. Bâtiments de vente (Commerce) — chacun a une spécialité

| Bâtiment | Débloqué | Vend | Volume | Prix tolérés par les PNJ | Stockage | Références (emplacements) |
|---|---|---|---|---|---|---|
| Supermarché | niv. 9 | alimentaire + fruits, légumes, viande, boissons | très fort | +10 % max (marges faibles) | très grand | 1 par niveau, jusqu'à 10 |
| Magasin de vêtements | niv. 6 | vêtements, chaussures | moyen | +35 % | moyen | 1 tous les 2 niveaux |
| Magasin de meubles | niv. 12 | meubles, électroménager | moyen-faible | +40 % | grand | 1 tous les 2 niveaux |
| Magasin électronique | niv. 15 | téléphones, ordinateurs, tablettes, TV, consoles | faible | +40 % | petit | 1 tous les 3 niveaux |
| Concession automobile | niv. 18 | voitures, utilitaires, camions, bus | très faible | +50 % | petit | 1 tous les 4 niveaux |
L'Épicerie et la Boutique actuelles disparaissent (remplacées par ces 5 spécialités) — à confirmer. Un bâtiment ne vend que les produits de sa liste.

**Vitesse de vente** = `vitesse de base du produit` × `courbe du niveau du bâtiment` × `facteur prix` (le facteur prix existant : prix bas = plus vite, prix trop haut = rien). Plus de valeur fixe de 20 unités/h.

Courbe par niveau (`sales.json`, première proposition) : niv. 1 ×1 · 5 ×4 · 10 ×10 · 20 ×25 (valeurs intermédiaires interpolées).

Vitesse de base à l'heure, niveau 1 (par emplacement) : alimentaire 40 · jus/boissons/eau 60 · vêtements 10 · chaussures 6 · meubles 3 · électroménager 2 · téléphones/tablettes 3 · ordinateurs/TV/consoles 2 · voitures/utilitaires 0,3 · camions/bus 0,1.

## 4. Construction et amélioration des bâtiments

Les matériaux de construction (Briques, Tuiles, Ciment, Béton, Verre, Acier, Planches, Isolants, Plaques de plâtre, Fenêtres, Portes) servent aux **améliorations** de bâtiments. Proposition : chaque passage de niveau coûte de l'argent **et** un lot de matériaux croissant (niv. 2-4 : planches, briques, ciment ; 5-7 : + béton, verre, tuiles ; 8-10 : + acier, fenêtres, portes, isolants, plaques de plâtre). Les quantités exactes sont à fixer. La construction initiale reste payée en argent seulement.

## 5. Contrats

- Proposition depuis **Social → Profil du joueur → Proposer un contrat** (pas dans le menu principal). Les sociétés simulées du classement ont un profil et répondent selon le prix ; un humain n'est jamais accepté automatiquement.
- Le destinataire a son **espace de gestion des contrats** (reçus, actifs, historique) : accepter / refuser.
- 5 contrats actifs max, 2 propositions en attente max. Contrat non honoré = **annulé**, sans pénalité, avec notification aux deux parties.

## 6. Plan d'implémentation proposé

1. Données : `products.json` + `buildings.json` + `sales.json` (type, catégorie, vendable PNJ, vitesse, bâtiments vendeurs, stockage), validateur et tests de cohérence (intrants produisibles, marges).
2. Moteur de vente : bâtiments spécialisés, courbes par niveau, stockage et références, suppression du 20 u/h fixe.
3. Matériaux d'amélioration.
4. Contrats : espace de gestion, annulation en cas de manquement, notifications ; Social → Profil → Proposer.
5. Visuels des nouveaux bâtiments (iso 2.5D) par secteur, puis équilibrage.

## 7. Questions ouvertes

- Contrats : livraison **unique sous X heures** (ton exemple : 500 cuivre à 1,20 $, livraison sous X h) ou **récurrente chaque jour** comme aujourd'hui ? Les deux ?
- Niveau maximal d'un bâtiment : 10 aujourd'hui, mais tu cites le niveau 20. On passe à 20 ?
- Quel est l'usage des **Camions / Utilitaires / Bus** dans le jeu (logistique) ? Sinon je les garde comme simples produits vendus.
- **Services** (cloud, télécoms, logistique, finance) : quels intrants (serveurs, équipements réseau ?) et comment se vendent-ils (aux joueurs, aux PNJ via quel bâtiment) ?
- Faut-il **Élevage** comme famille de parcelles distincte, ou ses bâtiments restent dans Agriculture (hypothèse du catalogue) ?
- Les **bâtiments de production marqués \*** (≈ 35 nouveaux) : on les débloque par niveau de société selon la famille ; je proposerai les niveaux et coûts après ta validation du catalogue.
- Épicerie/Boutique : suppression confirmée ? Eau comme matière première : OK ?
- Le fichier du cahier des charges s'arrête au point 23 (« fabricant ») : y a-t-il une suite ?

## 8. Décisions validées (28/11/2026)

- Contrats : première livraison à l'acceptation puis toutes les 24 h ; manquement = contrat annulé.
- Niveau maximal des bâtiments : 10 (augmentation prévue plus tard).
- Camions : décor animé uniquement pendant qu'un contrat est en cours.
- Élevage dans la famille Agriculture. Épicerie/Boutique supprimées (regroupées sous Supermarché), Eau ajoutée.
- Services (énergie en intrant) et toute mécanique d'énergie : reportés (système défini séparément). Gaz naturel retiré pour l'instant. Les matériaux de construction, serveurs et équipements réseau existent mais attendent leurs usages (améliorations de bâtiments, services).
- **Commerce débloqué dès le niveau 5** pour que la vente aux PNJ soit accessible tôt : Supermarché niv. 5 (6 000 $, fruits, légumes et viande de l'agriculture, puis l'alimentaire au fil des usines) ; les autres commerces suivent l'arrivée de leurs produits : vêtements 16, meubles 18, électronique 22, concession 26 ; les bâtiments de production ont des niveaux et coûts proposés, à rééquilibrer.


## Addendum : production et ventes progressives
- Une recette est un lot de référence ; la production est **unité par unité** : durée d'une unité = `cycle_hours / qty`, intrants par unité = part cumulée du lot, énergie de toute la commande prise au lancement, unité créditée dès qu'elle est finie.
- Les commandes se font en **quantité** ; l'arrêt garde les unités produites, rend les intrants de l'unité en cours et la part d'énergie non utilisée.
- Les bonus (équipe, manager, siège, niveau du bâtiment) **accélèrent** la production ; les ventes (rayons et annonces du Marché) s'écoulent en **flux régulier** à chaque heure de jeu, débit selon le produit et le prix, avec les mêmes bonus de vente.
- Détails et formules : README, section « Production et ventes progressives ».
