# EMPIRE WORLD — PROGRESSION

> Version 0.1. Valeurs indicatives, à calibrer par simulation et tests joueurs. Décisions à valider marquées **[DÉCISION D-xx]**.

---

## 1. Principes

1. **Progresser = élargir ses options**, pas seulement augmenter des chiffres : chaque palier ouvre de nouvelles familles, produits, rôles ou outils financiers.
2. **La progression est économique et non payante** : elle découle de la performance réelle (valeur, diversification, réputation), jamais d'un achat (cf. D-14).
3. **Onboarding progressif** : le jeu est complexe ; on le révèle par couches pour que les 30 premières minutes sur mobile soient compréhensibles.
4. **Rattrapage possible** : un joueur qui arrive tard doit pouvoir devenir pertinent sans que le marché soit verrouillé par les anciens.
5. **Chaque déblocage répond à un besoin ressenti** (ex. : on débloque le transport quand le joueur subit un écart de prix régional).

---

## 2. Trois axes de progression

### 2.1 Niveau d'empire (axe principal)
- Niveau 1 à 50 au lancement (extensible).
- Gagné par des **points d'empire (PE)** issus de :
  - **Valeur nette** (actifs − dettes) : jalons.
  - **Chiffre d'affaires** cumulé et rentabilité.
  - **Diversification** : nombre de familles et de régions actives.
  - **Réputation** : fiabilité des contrats, notation de crédit.
  - **Objectifs** et réalisations (une fois chacun).
- Formule de départ : `PE = a × log10(valeur_nette) + b × log10(CA_cumulé) + c × familles_actives + d × réputation + objectifs`. Le logarithme évite que les plus riches écrasent la courbe et rend le rythme compréhensible.
- **Pas de perte de niveau** : un revers économique n'enlève pas les déblocages (frustration), mais fait baisser le **score de réputation** et d'autres indicateurs qui conditionnent l'accès au crédit, par exemple.

### 2.2 Maîtrise par famille (6 axes, niveaux 1-10)
- Chaque famille a son niveau de maîtrise, gagné par l'activité dans cette famille (production, ventes).
- Effets : débloque les recettes avancées (T2/T3), améliore le rendement de base de la famille (+1 à +2 % par niveau, plafonné), réduit certains coûts.
- Encourage la spécialisation (profondeur) en plus de la diversification (largeur).

### 2.3 Arbre technologique / R&D (famille 6)
- Technologies achetées en points de R&D produits par des laboratoires (bâtiments « bureau/labo »).
- Exemples : efficacité énergétique, irrigation, automatisation (moins de main-d'œuvre), logistique (transport moins cher), finance (taux plus bas).
- Les technologies sont **permanentes pour l'entreprise** et créent des choix (embranchements) pour différencier les stratégies.
- **Hors MVP** (arrive en phase d'extension).

---

## 3. Table de déblocage (proposition de départ)

| Niveau | Déblocages principaux |
|--------|-----------------------|
| 1 | Fondation de la **société** et de sa **première entreprise** (type au choix), première parcelle de ce type (zone protégée), agriculture de base, magasin simple, marché régional (lecture + vente) |
| 2 | Premiers employés opérationnels (marché des candidats), stockage |
| 3 | Transformation de base (moulin, scierie), achat d'ordres au marché |
| 4 | Contrats PNJ ponctuels, ordres permanents |
| 5 | **Fin de la protection débutant** ; **marché foncier entre joueurs (enchères)** ; **marché des employés entre joueurs** ; contrats entre joueurs |
| 6 | Extraction légère (carrière, bois) ; première banque (crédit d'investissement) |
| 8 | Cadres (chefs de site), deuxième région accessible, entrepôts |
| 10 | Industrie légère (meubles, textile), transport inter-régional |
| 12 | Énergie (centrale), rail |
| 15 | Industrie lourde (acier, mécanique) ; contrats d'exclusivité |
| 18 | Direction : premier poste (DG ou CFO) ; services (conseil, logistique de fret) |
| 20 | **Introduction en bourse** ; émission de parts |
| 25 | R&D (laboratoires), exploration de gisements |
| 30 | Troisième et quatrième régions |
| 35 | Direction complète (4 postes) ; produits financiers avancés |
| 40 | Services bancaires de joueur (banque privée) |
| 50 | Conglomérat : influence régionale (vote sur des taxes/subventions locales), classement mondial |

> Chaque ligne est **une donnée** (`UnlockDef`) : condition + effet. Les déblocages peuvent être ré-agencés sans toucher au code.

---

## 4. Rythme cible et courbe

### 4.1 Durées (cible de conception, à valider)
| Phase | Niveaux | Durée réelle visée | Ressenti |
|-------|---------|--------------------|----------|
| Découverte | 1-5 | 1-3 jours | Tutoriel guidé, premières victoires rapides |
| Développement | 6-15 | 1-3 semaines | Premiers choix de spécialisation, premiers contrats |
| Expansion | 16-30 | 1-3 mois | Intégration verticale, crédit, direction |
| Maîtrise | 31-50 | 3-12 mois | Bourse, conglomérats, influence |

### 4.2 Courbe de PE par niveau
Croissance sous-exponentielle : `PE_requis(n) = base × n^p` avec `p ≈ 2` au départ ; ajustée pour que le temps entre niveaux passe de ~2 h (niveau 2) à ~3-5 jours (niveau 40).

### 4.3 Lien avec le temps accéléré
À ×24, 1 jour réel = 24 jours de jeu : les cycles de production courts (heures de jeu) donnent des récompenses rapides (minutes réelles), les cycles longs (cultures de 72 h de jeu = 3 h réelles) rythment les sessions. La progression doit **utiliser** ces échelles : actions rapides pour le feedback immédiat, projets longs pour l'engagement.

---

## 5. Onboarding (premières 30 minutes)

1. **Création** : nom de la société, **fondation de la première entreprise** (son type est la famille de départ, Agriculture recommandée), région de départ (zone protégée).
2. **Première parcelle** du type de l'entreprise, attribuée gratuitement (rareté D à F), capital de départ, un employé de départ.
3. **Mission 1 – produire** : lancer une culture (cycle court, récolte en quelques minutes réelles).
4. **Mission 2 – vendre** : vendre au marché (comprendre prix et spread PNJ).
5. **Mission 3 – recruter** : consulter le pool de candidats, acheter un candidat.
6. **Mission 4 – améliorer** : agrandir le bâtiment ou acheter du stock.
7. **Mission 5 – regarder le marché** : comparer deux régions, découvrir l'arbitrage (teasing du transport).
8. Notification : « Votre production est prête dans X min » — première expérience de la boucle hors connexion.

Les écrans non encore utiles restent **masqués** (révélation progressive de l'interface).

---

## 6. Objectifs et missions

- **Objectifs permanents** (succès) : jalons uniques (première vente, 10 employés, 3 régions…) donnant PE et récompenses modestes.
- **Missions quotidiennes** (3 par jour réel) : adaptées au niveau et à la famille du joueur (ex. « Vendre 500 kg de farine »). Récompenses limitées pour ne pas devenir une obligation.
- **Missions de région/événement** (hors MVP) : défis collectifs (la région doit produire X pour débloquer un bonus commun).
- **Garde-fou** : les récompenses d'objectifs en monnaie restent ≤ 5-10 % du revenu naturel d'un niveau, pour que l'économie des joueurs reste le moteur.

---

## 7. Plafonds par niveau

| Plafond | Rôle |
|---------|------|
| Nombre de parcelles | Évite l'accaparement |
| Nombre d'entreprises | Pas de plafond propre : ≤ nombre de parcelles (D-25) |
| Nombre d'employés | Lisibilité mobile |
| Nombre d'ordres/contrats actifs | Charge serveur, anti-spam |
| Plafond de crédit | Maîtrise du levier |
| Annonces d'employés actives | Anti-abus |

Tous paramétrés par table de données (`LevelCapsDef`).

**[DÉCISION D-25 — validée, révisée]** **Pas de plafond d'entreprises propre** : un joueur peut avoir **autant d'entreprises que de parcelles**. Le vrai plafond est celui des parcelles (D-29). Règles : l'entreprise de départ est créée à la fondation ; on ne peut pas créer une nouvelle entreprise si le nombre d'entreprises atteint le nombre de parcelles possédées ; une entreprise qui a vendu sa dernière parcelle subsiste mais ne peut plus produire. Chaque entreprise a un type (D-28) : multiplier les entreprises de familles différentes rend l'intégration verticale possible.

**[DÉCISION D-29]** Plafond de **parcelles** (toutes entreprises confondues), proposition de départ :

| Niveau de la société | Parcelles max |
|----------------------|---------------|
| 1-4 | 3 |
| 5-14 | 6 |
| 15-24 | 10 |
| 25-34 | 15 |
| 35+ | 20 |

**Plafond strict (validé)** : il ne se contourne ni par les enchères ni par les comptes liés ; le serveur le vérifie à chaque acquisition. Pour que ce plafond protège réellement la carte, **le monde contient beaucoup de parcelles** (au moins 40 par joueur, D-35, `MAP_AND_LAND.md` §2.3).

**[DÉCISION D-30]** **Niveau requis pour acquérir une parcelle, selon sa rareté** (proposition de départ) :

| Rareté | Niveau requis | Mode d'acquisition |
|--------|---------------|--------------------|
| H, G, F | 1 | Prix d'achat |
| E | 3 | Prix d'achat |
| D | 6 | Prix d'achat |
| C | 10 | Prix d'achat |
| B | 16 | Prix d'achat |
| A | 24 | Enchère système (validé) |
| S | 32 | Enchère système (validé) |

Les parcelles mixtes suivent le niveau de leur rareté. Le niveau requis s'applique aussi aux enchères entre joueurs. L'écran de la parcelle affiche le niveau manquant au lieu de masquer l'option. Argument : la rareté devient un objectif de progression visible, et les nouveaux joueurs ne peuvent pas se faire souffler les meilleures parcelles.

---

## 8. Interactions avec les autres systèmes

| Système | Lien |
|---------|------|
| Économie | Les indicateurs économiques nourrissent les PE ; les déblocages ouvrent produits et marchés |
| Employés | Niveau → rôles (cadres, direction), nombre d'employés ; la direction apporte des bonus |
| Parcelles/Régions | Caps de parcelles, régions débloquées, zone protégée |
| Finance | Réputation et notation → crédit ; introduction en bourse = déblocage de niveau |
| Multijoueur | Les PE sont calculés côté serveur ; classements |
| Temps | Rythme cible lié à `time_scale` ; si l'échelle change, les durées de cycle ne changent pas de façon opaque (les formules sont en heures de jeu) |

---

## 9. Données nécessaires

`LevelDef` (PE requis), `LevelCapsDef`, `UnlockDef` (condition → effet), `MasteryState` (par famille), `ObjectiveDef`/`ObjectiveProgress`, `DailyMission`, `TechDef`/`TechState` (hors MVP), `PlayerProgress` (PE, niveau, réputation), `TutorialState`.

---

## 10. Limites

- Pas de **prestige/reset** au lancement (complexité et risque de rupture du marché partagé) ; à reconsidérer plus tard sous forme de **saisons** de classement séparées.
- Plafond de niveau 50 : au-delà, la progression passe par des classements et des projets collectifs.
- La progression ne doit pas être gardée par des temps d'attente achetables (cf. D-14).

---

## 11. Risques d'équilibrage

| Risque | Conséquence | Parade |
|--------|-------------|--------|
| Courbe trop lente | Abandon entre niveau 5 et 15 | Missions, jalons rapprochés au début, tests de rétention |
| Courbe trop rapide | Contenu épuisé | Ajuster `p` ; contenu de maîtrise par famille |
| Formule PE exploitable | Farming de PE sans valeur économique | Utiliser des mesures robustes (valeur nette, réputation), plafonner les gains par période |
| Anciens joueurs écrasent les nouveaux | Marché verrouillé | Zone protégée, régions neuves, contrats PNJ de rattrapage, caps |
| Déblocage trop tardif d'une mécanique clé | Frustration | Teasing visible (« débloqué au niveau X ») |
| Écart de rythme mobile/PC | Inégalité de session | Progression liée à l'économie, pas au temps passé à l'écran |

---

## 12. Évolutions possibles

Saisons de classement, branches de prestige légères, réalisations de région, alliances avec progression collective, événements mondiaux à objectifs partagés, arbre de R&D étendu, cosmétiques de profil gagnés par la progression.

### Décision liée
**[DÉCISION D-22]** Pas de perte de niveau ni de reset de progression au lancement ; la baisse de performance se traduit par la réputation et la notation. Argument : évite le découragement et simplifie la persistance ; alternative : saisons avec reset (relance régulière, mais perte de l'attachement aux entreprises).
