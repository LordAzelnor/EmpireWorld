# EMPIRE WORLD — EMPLOYEES

> Version 0.3 — sans bonheur ni moral : les employés apportent des statistiques et des bonus, selon l'affinité avec le type d'entreprise ; révisée : **les employés appartiennent au joueur** et s'achètent sur un marché entre joueurs. Valeurs indicatives, à calibrer par simulation. Décisions à valider marquées **[DÉCISION D-xx]**.

---

## Règles en production depuis EW-041

Un employé conserve deux effets individuels. Le bonus métier demande une ligne de sa spécialité. Le trait s’applique aux catégories indiquées sur la fiche. Le profil enregistre ses types d’effets, ses valeurs, une identité d’origine et la version du barème. Les employés créés avant EW-041 reçoivent leur profil à partir de leur société, de leur identité et de leur rang. Les annonces, les reçus de recrutement et les effectifs passent par le même lecteur. Un transfert peut attribuer un nouvel identifiant local à la recrue et conserve son profil.

| Rang | Métier / trait |
| --- | --- |
| H | 3 % / 1 % |
| G | 4 % / 2 % |
| F | 6 % / 2 % |
| E | 8 % / 3 % ou 7 % / 4 % |
| D | 10 % / 4 % |
| C | 12 % / 5 % |
| B | 14 % / 6 % ou 12 % / 8 % |

- **Cadence.** Le bonus augmente la contribution de l’employé au travail horaire de sa ligne ou au débit de son rayon. En production, la compétence de famille conserve sa courbe et la formation améliore cette compétence. Le bonus métier remplace l’ancienne prime d’affinité. Les contributions de l’équipe gardent les rendements dégressifs et les bornes du catalogue.
- **Énergie.** La réduction porte sur le coût en millièmes du lot de référence. Deux effets du même employé se combinent sur ce coût. Entre employés, la plus forte réduction s’applique entièrement, puis les suivantes s’appliquent au solde avec le poids collectif du catalogue (60 %). Le coût du lot est mémorisé au lancement. Chaque unité consomme sa part cumulée avec l’arrondi du moteur. Les anciens ordres gardent leur coût de référence et les unités déjà payées gardent leur paiement.
- **Salaire.** Le trait Sobre réduit uniquement le salaire journalier de son titulaire, arrondi au centime. Les autres employés gardent leur salaire. Le montant économisé dépend du salaire de base. Le gain de temps d’une ligne dépend aussi du travail disponible, de l’énergie et des intrants. Le jeu évalue chaque effet sur sa propre base économique.
- Les effets individuels sont bornés à 20 %. La formation conserve son prix, sa durée et sa limite de compétence. Le manager conserve ses fonctions d’entreprise. Ses effets de ligne utilisent la famille de chaque bâtiment qu’il supervise. Les bonus propres à la parcelle et les prix d’achat de terrains conservent leurs calculs.

Le formulaire conserve le choix des recrues jusqu’à la confirmation. La commande `StartProduction` revalide l’équipe attendue, les affectations, les postes partagés entre lignes du bâtiment, la recette, la durée, l’énergie, les matières et la place pour la première unité. Le reçu, l’énergie de toute la commande et les matières de la première unité sont enregistrés avec l’ordre. Le serveur utilise l’idempotence PostgreSQL par compte. La sauvegarde solo conserve le reçu pour une reprise après redémarrage. [Configuration](../empire/data/employee_effects.json) · [Calcul des employés](../empire/core/game/employee_rules.gd) · [Calcul des lignes](../empire/core/game/production_rules.gd)

## 1. Principes

1. **Chaque employé est un individu unique** : âge, statistiques, bonus, rareté, trajectoire.
2. **Les employés appartiennent au joueur** (à sa société), pas à une entreprise ni à une parcelle. On les **obtient en les achetant** : à un autre joueur sur le marché des employés, ou dans le pool de candidats PNJ. Il n'y a ni contrat de travail, ni offre d'emploi, ni débauchage : un employé ne change de propriétaire que par une vente.
3. **Un employé est un actif** : il coûte à l'achat, il se valorise avec l'expérience, il se revend, il disparaît à la retraite.
4. **Trois niveaux hiérarchiques** différenciés par fonction et par impact : opérationnel → cadre → direction.
5. **Pas d'humeur à gérer** : les employés n'ont **ni bonheur ni moral**. Ils **apportent** leurs statistiques et leurs bonus (ou n'en apportent pas) ; leur contribution ne varie que par l'expérience, la formation, l'âge et l'affectation.
6. **Explicabilité** : chaque effet (rendement, bonus, affinité) est décomposé dans l'interface.

---

## 2. Fiche d'un employé (`Employee`)

### 2.1 Champs

| Champ | Type / plage | Rôle |
|-------|--------------|------|
| `id`, `name`, `portrait_seed`, `origin_region` | identité | Génération procédurale du visage et du nom selon la région |

**Portraits (implémenté).** La planche `empire/assets/employees_atlas.webp` (100 portraits, grille 10 × 10 de cases de 128 px, importée en compression avec perte ~400 Ko) donne le visage de chaque employé. Le numéro du portrait n'est pas stocké : `EmployeeRules.portrait_index(rs, employé)` le déduit du nom et de l'âge, parmi les portraits du même genre que le prénom (`employees.json` : `first_name_gender` et `portraits`). Il est donc identique chez tous les joueurs et suit l'employé quand il est vendu. Affichage : `EmployeePortrait` (cadre à la couleur de la rareté, pastille de rareté) dans Employés, Marché et vue parcelle. Source : `EmpireWorld_100_Employes.svg` (planche vectorielle de 6 Mo, non embarquée dans le jeu).

| `age` | 18-70 (années de jeu) | Courbe d'apprentissage, valeur, retraite |
| `skills` | 9 compétences, 0-100 | 6 familles + 3 transversales (§3) |
| `skill_potential` | 0-100 par compétence | Plafond d'évolution (affiché en fourchette) |
| `experience` | XP cumulée par compétence | Fait progresser les compétences vers le potentiel |
| `leadership` | 0-100 | Capacité d'entraînement d'équipe (cadres et direction) |
| `specialization` | famille principale + spécialité de produit (optionnelle) | Affinité renforcée (§5.2) |
| `affinities` | calculé : contribution par type d'entreprise | Montre où l'employé est le plus utile |
| `bonuses` | 0 à 3 bonus (§2.3) | Effets spéciaux, nombre et force selon la rareté |
| `rarity` | S/A/B/C/D/E/F/G/H | Qualité globale, rareté sur le marché, prix |
| `tier` | opérationnel / cadre / direction | Rang actuel |
| `owner_holding_id` | joueur propriétaire | Le système si l'employé est dans le pool PNJ |
| `assignment` | bâtiment où il travaille | Vide si l'employé est disponible |
| `estimated_value` | calculé | Valeur estimée (§7.3) |
| `upkeep` | calculé | Entretien quotidien payé par le propriétaire (§7.6) |
| `listing` | prix, expiration | Annonce de vente en cours, le cas échéant |
| `history` | liste | Propriétaires successifs, prix payés, affectations, promotions |

### 2.2 Raretés S/A/B/C/D/E/F/G/H
La même échelle que les parcelles (`MAP_AND_LAND.md` §5), **S la plus haute et H la plus basse**.

| Rareté | Proportion cible | Compétence moyenne | Potentiel max | Bonus | Multiplicateur de valeur |
|--------|------------------|--------------------|---------------|-------|--------------------------|
| S | 1 % | 85-100 | 95-100 | 3 | × 20 |
| A | 3 % | 75-95 | 85-100 | 2-3 | × 9 |
| B | 7 % | 65-85 | 75-95 | 2 | × 4 |
| C | 15 % | 55-75 | 65-85 | 1-2 | × 2 |
| D | 22 % | 47-65 | 55-75 | 1 | × 1,2 |
| E | 22 % | 38-58 | 48-68 | 0-1 | × 1,0 |
| F | 15 % | 30-50 | 40-60 | 0-1 | × 0,7 |
| G | 10 % | 20-40 | 30-50 | 0 | × 0,5 |
| H | 5 % | 10-30 | 20-40 | 0 | × 0,35 |

Un employé est **spécialisé** : une ou deux compétences hautes, les autres moyennes ou basses. La rareté fixe les plages de tirage, pas le résultat exact.

### 2.3 Bonus
Les bonus sont des effets distincts d'un employé à l'autre. Ils s'appliquent au bâtiment où il travaille (ou à son équipe, pour un cadre).

| Bonus | Effet (ordre de grandeur) |
|-------|---------------------------|
| Productif | + 3 à 12 % de rendement dans une famille |
| Spécialiste de produit | + 5 à 15 % de rendement sur une recette précise |
| Économe | − 5 à 15 % d'énergie consommée |
| Rapide | − 3 à 10 % de durée de cycle |
| Rigoureux | − 10 à 30 % de pertes et de péremption |
| Meneur (cadres) | + 2 à 8 % au bonus d'équipe |
| Négociateur | − 5 à 15 % de frais de transaction ou meilleures marges de vente |
| Logisticien | − 5 à 15 % de frais de transport et de stockage |
| Mentor | + 10 à 25 % d'expérience gagnée par l'équipe |

La force d'un bonus augmente avec la rareté. **Plafond** : au plus + 40 % de rendement total issu des bonus d'employés par bâtiment (rendements décroissants), pour que la rareté ne fasse pas tout.

### 2.4 Visibilité
Tout est visible sur la fiche (calculé par le serveur, non falsifiable), sauf le **potentiel exact**, donné en fourchette ; il se révèle avec l'expérience. L'information est la même pour tous les acheteurs.

---

## 3. Compétences

| Compétence | Utilité |
|------------|---------|
| Agriculture, Extraction, Transformation, Industrie, Commerce, Services/Tech | Rendement dans les bâtiments de la famille correspondante |
| Gestion | Cadres : bonus d'équipe, réduction de pertes |
| Négociation | Achats, ventes, frais |
| Logistique | Transport, stockage, réduction de frais |

La compétence appliquée dans un bâtiment est celle de **sa famille** ; les transversales s'appliquent aux cadres et à la direction.

---

## 4. Niveaux hiérarchiques

### 4.1 Opérationnels
- Occupent les **slots de travail** des bâtiments. Rendement selon la compétence de la famille du bâtiment, l'affinité et les bonus.
- Moins chers, plus nombreux, remplaçables.

### 4.2 Cadres
- Dirigent un **bâtiment**, un **site** (parcelle), un **département** (une famille dans une région) ou une **entreprise entière** (directeur d'entreprise).
- Effets : multiplicateur d'équipe (leadership), réduction du gaspillage, **slots de travail supplémentaires** (un grand bâtiment exige un cadre).
- Prérequis : compétence ≥ seuil, expérience, `gestion` ≥ seuil.

### 4.3 Direction
- Postes de **direction de la société** : DG (COO), directeur financier (CFO), directeur technique (CTO), directeur commercial (CCO) ; nombre limité par niveau de la société. Ils agissent sur l'ensemble des entreprises du groupe.
- Effets **globaux** : bonus de marge, taux de crédit, vitesse de R&D, résilience aux chocs. Un bon dirigeant est très cher et très convoité sur le marché.
- **[DÉCISION D-19] Validée sous forme élargie** : le joueur est le **Président de sa société** (poste fixe, non remplaçable, avec des bonus de départ intégrés). La direction achetée le complète au niveau de la société, les cadres dirigent les sites et entreprises.

### 4.4 Promotion
Un employé passe au niveau supérieur si ses compétences et son expérience dépassent le seuil et si le propriétaire dispose d'un poste. Une promotion augmente la valeur et l'entretien ; une rétrogradation est possible. Un cadre acheté peut être affecté à n'importe quel poste de son niveau.

---

## 5. Contribution, affinité et leadership

### 5.1 Pas de bonheur, pas de moral
Un employé n'a **aucun état d'humeur** : il n'est ni heureux ni malheureux, il n'est pas plus ou moins motivé. Il **apporte** ses statistiques et ses bonus à l'endroit où il travaille, ou n'en apporte pas. Sa contribution ne change que par : l'expérience, la formation, le vieillissement, la promotion et son affectation. Conséquences : rien à surveiller en permanence, rien à « soigner » ; la gestion des employés se résume à **choisir les bons et les placer au bon endroit**.

### 5.2 Affinité avec le type d'entreprise
- La contribution d'un employé dépend de la **famille de l'entreprise** où il travaille (son type, D-28) : il utilise sa compétence dans cette famille. Un employé à 80 en Agriculture est excellent dans une entreprise agricole et médiocre dans une usine.
- **Spécialisation** : sa famille principale lui donne **+ 10 %** de contribution dans les entreprises de cette famille ; sa spécialité de produit donne **+ 10 %** de plus sur la recette correspondante. L'affinité totale est plafonnée à **+ 25 %**.
- Les **bonus** (§2.3) s'ajoutent à l'affinité, dans leur propre plafond.
- Sur la fiche, l'écran affiche pour chaque type d'entreprise du joueur la **contribution estimée** (`affinities`) et le « meilleur emploi » de l'employé.
- Effet de marché : un employé vaut plus pour le joueur qui possède l'entreprise adaptée ; acheter le bon profil pour sa propre entreprise est un vrai choix.

### 5.3 Leadership
Statistique des cadres et de la direction, qui évolue avec l'expérience de cadre. Effet d'équipe : `bonus_équipe = 1 + clamp(0,05 + 0,0015 × leadership, 0, 0,20)` jusqu'à un plafond de taille d'équipe, avec décroissance au-delà (portée de contrôle limitée).

---

## 6. Productivité : formule de référence

Pour un opérationnel dans un bâtiment de famille F :

```
efficacité = (compétence_F / 100)^γ × (1 + affinité) × (1 + bonus_productivité)
```
`γ ≈ 0,8` évite que les très hautes compétences soient linéairement écrasantes ; `affinité` et `bonus_productivité` sont plafonnés (§5.2, §2.3).

Pour l'équipe d'un bâtiment :
```
rendement_équipe = Σ efficacité_i / slots_requis × bonus_cadre × rendement_décroissant(taille)
```
Bornes : rendement équipe ∈ [0,3 ; 1,6]. Un bâtiment sans le **minimum de slots pourvus** ne produit pas. Les employés sont **affectés par le joueur** (ou par une règle automatique) à n'importe quel bâtiment de n'importe laquelle de ses entreprises, à condition que la famille corresponde.

---

## 7. Marché des employés entre joueurs

> **[DÉCISION D-07] Révisée** : employés possédés par le joueur et achetés à un prix, sans contrat ni débauchage. Remplace la version « offres et utilité du candidat ».

### 7.1 Propriété et affectation
- Un employé appartient à **une société** (le joueur). Il est affecté à **un bâtiment** (ou disponible). Affecter ou réaffecter est libre et gratuit dans une même région ; **changer de région** demande un déménagement (indisponible 1 à 3 jours de jeu).
- Quand une parcelle construite est **vendue ou saisie**, ses employés **ne suivent pas** : ils restent au joueur et deviennent **disponibles**.
- Un employé affecté peut aussi être mis en vente (§7.2) ; il reste à son poste jusqu'à la vente.

### 7.2 Vente entre joueurs
1. Le propriétaire **met l'employé en vente à un prix fixe** (durée 24, 48 ou 72 h réelles ; annulable avant achat). L'annonce affiche la fiche complète.
2. Un autre joueur l'**achète** : le prix est prélevé de ses liquidités, la propriété est transférée **immédiatement** (une seule transaction serveur), l'employé arrive **disponible** chez l'acheteur.
3. Le vendeur reçoit le prix moins la **taxe de transaction** (3 %, puits monétaire) ; les **frais d'annonce** (0,5 %) ne sont pas remboursés.

### 7.3 Valeur estimée et prix
```
valeur = base_région × mult_rareté × (0,5 + compétence_moyenne/100) × g(âge) × h(expérience) × tier × (1 + valeur_bonus)
g(âge) : 18-24 → 1,1 ; 25-45 → 1,0 ; 46-55 → 0,85 ; 56-62 → 0,6 ; 63+ → 0,35
h(expérience) = min(1 + XP_totale / 2000, 1,5) ; tier : opérationnel × 1, cadre × 3, direction × 10
```
- Le vendeur **fixe librement** son prix dans une fourchette de **50 % à 300 %** de la valeur estimée (anti-blanchiment entre comptes liés, anti-prix absurdes).
- La valeur estimée est affichée sur chaque annonce ; l'**écart au prix** est visible (« bonne affaire », « cher »).

### 7.3 bis Sources d’employés en ligne
Le Bureau de recrutement publie chaque jour de jeu 50 juniors communs au monde. Chacune des six spécialités reçoit huit ouvriers H, G ou F. Deux managers H ou G complètent la sélection. Tous commencent au niveau de formation 1. Un employé licencié, ou celui d'une compagnie supprimée, revient au bureau et passe avant une création de même profil. Le monde est limité à 20 employés par compagnie fondée (réglable) : au-delà, le bureau ne propose plus que des employés existants ([EW-070](EW-070.md), lot 11). Les joueurs gardent leurs propres annonces et fixent leurs prix. Un employé peut aussi rejoindre la société par les voies suivantes.
- l'**employé de départ** (rareté E) ;
- un **gain** : mission ou tutoriel (`empire/data/missions.json`, premier bâtiment construit → un employé ordinaire de rareté E à H, tirage pondéré, déterministe, une seule fois) ;
- un **achat** à un autre joueur au prix fixé par le vendeur ou un recrutement en **boutique**, toujours livré même quand la limite du monde est atteinte ;
puis il est **utilisé** (affecté à un bâtiment, formé) ou **vendu** à un autre joueur. Le vendeur encaisse le prix plein ; l'acheteur reçoit un nouvel identifiant d'employé (≥ 2 000 000) pour éviter les collisions entre sociétés.
Le mode **solo** garde le pool PNJ ci-dessous (démonstration/entraînement) en complément des juniors.

### 7.4 Pool de candidats PNJ (solo uniquement)
**[DÉCISION D-32]** Le système génère des candidats par région, **achetables au prix de la valeur estimée × 1,15** (marge de convenance). Leur nombre est limité (renouvelé selon la population et la richesse de la région) et leur rareté est **plafonnée à B** pour les achats directs.
- **S et A** ne sont jamais vendus à prix fixe : quand le système en génère un, il est mis aux **enchères système** (mêmes règles que les parcelles, `MAP_AND_LAND.md` §7.3).
- Argument : le pool garantit qu'un nouveau joueur peut toujours embaucher (marché jamais vide) sans tuer le marché entre joueurs, grâce à son surcoût et à son plafond de rareté.
- Distribution de génération (cible) : celle du tableau §2.2, avec S et A rares.

### 7.5 Écran du marché des employés
- Catalogue de toutes les annonces (joueurs et pool PNJ), filtres : rareté, âge, famille, compétence mini, bonus, niveau hiérarchique, région, fourchette de prix ; tris : prix, valeur estimée, rareté, âge.
- Fiche détaillée : compétences, potentiel, bonus, âge, historique, entretien quotidien, rendement estimé dans un bâtiment choisi.
- Mobile : liste virtualisée, filtres sauvegardables ; PC : tableau triable.

### 7.6 Entretien (salaire) — **[DÉCISION D-33]**
- Chaque employé coûte un **entretien quotidien** payé par le propriétaire : `entretien_jour = valeur_estimée × 0,4 %` (valeur de départ), soit à peu près son prix tous les 10 jours réels.
- Il est prélevé sur les **liquidités du joueur** (D-24) ; en cas d'impayé, les employés concernés sont **suspendus** (ni rendement ni bonus) jusqu'au paiement.
- Argument : puits monétaire régulier, qui évite de thésauriser des employés inutilisés. Alternative : aucun entretien, seulement le prix d'achat (plus simple, moins de pression économique).

### 7.7 Anti-abus
- **Délai de détention** : un employé acheté ne peut pas être remis en vente avant 24 h réelles.
- **Bornes de prix** (§7.3), **plafond d'annonces actives** selon le niveau, **taxes** de vente et d'annonce.
- **Détection de collusion** : comptes liés, allers-retours entre les mêmes parties, prix systématiquement aux bornes ; plafonds de transactions.
- **Plafond d'employés** par niveau (`PROGRESSION.md` §7) : on ne peut pas tout accaparer.

### 7.8 Génération des candidats
La population régionale produit de **nouveaux entrants** (18-25 ans) et des profils **expérimentés** à un rythme lié à la population, à la richesse et à la formation disponible. L'offre est donc un phénomène économique, pas un robinet infini. Distribution de rareté (cible) : S 1 %, A 3 %, B 7 %, C 15 %, D 22 %, E 22 %, F 15 %, G 10 %, H 5 %.

---

## 8. Formation, évolution, fin de carrière

- **Formation (implémentée)** : bouton « Former », une compétence +1 par formation, coût 5000 + (niveau de formation − 1) × 2000 centimes, 24 h de jeu, plafond 100 (voir README, section « Entrepôts, formation… »). Principe général : coûte de l'argent et du temps (l'employé est indisponible quelques jours) ; accélère la progression vers le potentiel ; **augmente la valeur** (plus-value à la revente).
- **Vieillissement** : `age` augmente d'un an par année de jeu (≈ 15 jours réels). Apprentissage rapide jusqu'à ~30 ans ; productivité physique en déclin après ~55 (extraction, agriculture) ; leadership et gestion en croissance jusqu'à ~60.
- **[DÉCISION D-13]** Retraite entre 62 et 68 ans. Carrière complète ≈ 40 ans de jeu ≈ 20 mois réels. Un employé retraité sort du jeu : il disparaît du roster de son propriétaire. Argument : un employé est un actif de longue durée mais pas éternel, ce qui entretient le marché. Alternative : vieillissement accéléré (plus de renouvellement, moins d'attachement).
- Un jeune à fort potentiel est un **investissement** (acheté tôt, formé, revendu cher) ; un employé âgé est bon marché mais proche de la retraite.

---

## 9. Interactions avec les autres systèmes

| Système | Lien |
|---------|------|
| Économie | Prix d'achat et entretien = coûts majeurs ; taxes de transaction (puits) ; marché des employés entre joueurs |
| Bâtiments | Slots de travail par bâtiment ; cadre requis au-delà d'une taille ; bonus des employés appliqués au bâtiment |
| Parcelles/Régions | Population → renouvellement du pool PNJ ; indice de coût régional (prix du pool) ; une parcelle vendue libère ses employés |
| Progression | Niveau → plafond d'employés, accès aux cadres et à la direction |
| Finance | La direction (CFO) abaisse les taux ; l'entretien pèse dans la notation de crédit |
| Multijoueur | Annonces, achats, transferts de propriété : toutes les opérations passent par des commandes serveur |

---

## 10. Données nécessaires

`Employee`, `EmployeeSkill`, `EmployeeBonus`, `BonusDef`, `RarityDef`, `EmployeeAssignment`, `EmployeeListing` (annonce de vente), `EmployeeSale` (historique), `CandidatePool` (pool PNJ par région), `TrainingOrder`, `RegionLabor` (population active, renouvellement, indice de coûts).

---

## 11. Limites

- **Plafond d'employés** par niveau (soutenable côté interface mobile et côté serveur).
- Le joueur ne gère pas chaque employé individuellement en permanence : **équipes**, **règles d'affectation automatique** (« remplace un employé retiré par un disponible de profil Y ») et filtres sauvegardés.
- L'interface affiche d'abord les 5 informations les plus déterminantes ; le détail est accessible à la demande.

---

## 12. Risques d'équilibrage

| Risque | Conséquence | Parade |
|--------|-------------|--------|
| Spéculation (achat/revente en boucle) | Instabilité, profit sans production | Taxes, délai de détention, bornes de prix |
| Blanchiment entre comptes liés par les prix | Triche | Bornes 50-300 %, détection de collusion |
| Les raretés hautes (S/A) dominent tout | Les petits joueurs sans chance | γ < 1, plafond de bonus par bâtiment, prix élevés, entretien proportionnel à la valeur |
| Marché vide au démarrage | Impossible d'embaucher | Pool PNJ (D-32) |
| Pool PNJ trop avantageux | Marché entre joueurs inutile | Surcoût × 1,15, plafond de rareté, quantités limitées |
| Employés trop chers ou trop peu chers | Inflation ou thésaurisation | Entretien proportionnel (D-33), plafond de roster, surveillance de la valeur moyenne |
| Micromanagement excessif | Abandon mobile | Équipes, affectation automatique, filtres sauvegardés |
| Opacité des formules | Sentiment d'injustice | Décomposition des effets en UI |

---

## 13. Évolutions possibles

Syndicats et grèves, événements RH (burn-out, accidents), mentorat, écoles et universités de joueurs (services), agences de recrutement tenues par des joueurs, lignées (descendants d'employés retraités), enchères d'employés entre joueurs, location d'employés entre joueurs.
