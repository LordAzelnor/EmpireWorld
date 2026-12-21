# Atelier foncier et recette joueur

## Prix d'un terrain

Le rang est le nombre de titres détenus dans le monde, toutes entreprises du joueur confondues, plus un. Acheter et céder modifient le rang suivant. Les déblocages de métier et de rareté s'appliquent au moment de la commande. L'atlas garde ses 5 250 identifiants.

Le plancher H passe par 700, 4 500, 19 000 et 58 000 dollars aux rangs 1, 10, 20 et 30. Au rang 40, il vaut 60 fois le bénéfice quotidien de référence des empires à 39 parcelles. Les rangs intermédiaires suivent une interpolation géométrique. À partir du 41ᵉ, chaque plancher est le maximum du plancher précédent augmenté de 8 % et de 60 fois le bénéfice quotidien de référence au rang précédent. Cette référence est commune aux joueurs du monde.

Le prix est le plancher multiplié par la somme de deux coefficients. Le premier est le rapport entre le prix de base du grade et les 700 $ du grade H. Le second est le gain de marge par heure de jeu apporté par les spécialités, divisé par 15 $/h. Les bases H à S de l'atlas valent respectivement 700, 1 000, 1 500, 2 000, 2 400, 3 600, 6 000, 12 000 et 24 000 $.

| Secteur | Exploitation témoin de niveau 1 | Effet mesuré |
| --- | --- | --- |
| Agriculture | Verger | Cadence des cycles |
| Extraction | Puits de pétrole | Quantité produite à intrants constants |
| Transformation | Boulangerie | Économie sur les intrants |
| Industrie manufacturière | Usine automobile | Économie sur les intrants |
| Commerce | Supermarché, rayon fruits | Débit de vente, marge témoin de 25 % |
| Services et technologie | Centre de données | Cadence des cycles |

Les grades, secteurs et identifiants proviennent de l'atlas persistant. La table de spécialités versionnée associe les effets à chaque identifiant. H et G ont un bonus nul, F et E un effet de 10 %, D à S un effet de 15 %. À partir de C, la deuxième famille de l'atlas contribue lorsqu'elle est présente. A et S cumulent aussi 5 % de cadence sur les secteurs à rendement ou à économie de matière. Chaque famille utilise au plus un bâtiment témoin, dans la limite des trois emplacements physiques. Le calcul combine d'abord les effets sur la même recette. Il additionne ensuite les marges des secteurs distincts aux prix de référence, en supposant une équipe par site et un débouché pour chaque sortie. Une recette aval paie ses intrants à leur valeur de référence. Un transfert interne ne constitue pas un revenu.

Le moteur applique ces effets aux productions et aux rayons. La valorisation utilise la première recette du bâtiment témoin et un rayon fruits standard. Le revenu réel dépend aussi de l'équipe, des niveaux, de l'énergie, du cours, de la demande et du stock. Le devis de travaux permet de changer de bâtiment et de niveau, détaille chaque étape et tient compte de la remise de manager applicable aux améliorations. Le prix foncier reste attaché à la parcelle et au rang. Pour un propriétaire, le devis indique zéro foncier.

Sur le foncier libre, les grades A et S passent aux enchères système. Une offre immobilise la mise et le droit d'expansion, égal à la différence positive entre référence foncière et réserve. La surenchère rembourse l'ancien engagement. Une enchère système dure 24 heures réelles. La surenchère minimale vaut 1 % de la mise courante, avec un plancher régional configurable de 1 $ par défaut. Une mise dans les dix dernières minutes prolonge la vente de dix minutes, dans la limite de six heures cumulées. Au premier tick de règlement suivant l’échéance, le gagnant reçoit le titre, ou récupère ses fonds si sa référence tarifaire a changé et doit faire une nouvelle offre. La cession volontaire d'un terrain nu crédite le prix de base du grade. Les titres, stocks, soldes et travaux déjà payés sont conservés à la reprise de sauvegarde.

Une revente par un joueur suit les [règles EW-066](EW066.md). Le vendeur choisit le prix, les enchérisseurs voient un minimum commun et la réserve correspond exactement à la mise. Le droit d’expansion est limité au foncier libre.

## Calibration initiale

**Mesure dans le moteur.** À Fonte Boa n° 570, avec un verger et un supermarché installés, deux employés, un ordre de 80 fruits par jour de jeu et jusqu'à quatre réassorts quotidiens, sept jours de jeu produisent 479,30 $ de ventes finales et 28,00 $ de salaires, soit **451,30 $ nets**. Le transfert des fruits vers le rayon ne crée aucune seconde vente. On peut reproduire cette mesure avec `run_minibase_tests.gd`.

**Contexte historique.** Le barème ci-dessous documente le calcul d’origine des prix fonciers. EW-066 passe la simulation au temps réel en conservant les prix déjà définis. Voir [le guide de l’horloge actuelle](HORLOGE_EW066.md).

**Hypothèses du calcul historique.** La courbe R95 initiale est une estimation par simulation. Aucun percentile issu des comptes joueurs n'a été mesuré. Dans cette simulation initiale, une heure de jeu valait 150 secondes réelles, soit 576 heures de jeu par jour réel. Une exploitation équivalente à celle mesurée rapporte ainsi environ 1 547,31 $ par jour réel. Le scénario régulier exploite 35 % des parcelles, avec un plafond de 12 équivalents productifs. Le scénario optimisé en exploite 80 %, avec un plafond de 75. Chaque scénario démarre avec un équivalent productif et 10 000 $ de trésorerie. La courbe commune R95 reprend le scénario optimisé. Lorsqu'une mesure exploitable existe, `r95_overrides_daily_cents` permet de remplacer la valeur pour un nombre de possessions précis, en centimes par jour réel, avant la génération du barème. À 39 titres, elle donne environ 48 276,21 $ par jour réel et un plancher H de **2 896 572,34 $** au 40ᵉ achat.

**Projection.** Le simulateur débite chaque achat individuellement au centime et recalcule le revenu avec le nombre de parcelles détenues avant l'achat suivant. Les dépenses ci-dessous correspondent exclusivement à des terrains H sans bonus. Le scénario suppose des sites déjà équipés, la même demande que pendant l'essai et le réinvestissement intégral du revenu net. Il exclut les délais de chantier et les nouveaux investissements en bâtiments.

| Rang atteint | Foncier cumulé | Jours réels d'épargne cumulés, régulier | Jours réels d'épargne cumulés, optimisé |
| ---: | ---: | ---: | ---: |
| 30 | 498 461,97 $ | 42,93 | 18,78 |
| 40 | 9 268 239,05 $ | 518,12 | 210,33 |
| 50 | 54 586 525,34 $ | 2 958,81 | 1 024,84 |
| 100 | 3 929 693 049,27 $ | 211 659,49 | 37 801,83 |

Les 60 acquisitions après la 40ᵉ représentent 3 920 424 810,22 $ et environ **37 591,50 jours réels** d'épargne supplémentaires pour l'empire optimisé. Le joueur régulier atteint le 30ᵉ terrain en six semaines environ et le 40ᵉ en 17 mois. Le 100ᵉ reste techniquement achetable. Avec ces hypothèses de revenu et la récurrence imposée, il se situe au-delà d'une carrière de joueur.

## Reproduire les calculs et les migrations

Depuis la racine du dépôt, `python3 tools/atelier_foncier.py` contrôle les exemples, reconstruit en mémoire le barème et vérifie son identité avec celui lu par le client et le serveur. Après modification des paramètres dans `empire/data/atelier_foncier.json`, utiliser `python3 tools/atelier_foncier.py --write` et versionner le fichier généré `empire/data/foncier_prix.json`. Le calcul conserve 70 chiffres décimaux de précision. Chaque montant payable est arrondi au centime, demi-centime vers le haut. Les prix supérieurs au dernier entier exact du protocole JSON sont représentés en jeu par « Hors capacité de paiement ».

Le scénario de comparaison à R95 constant de 1 000 000 $/jour donne bien 29 969 460,48 $, 60 000 000,00 $, 64 800 000,00 $, 129 535 499,84 $, 6 075 423 820,03 $ et 6 561 457 725,64 $ aux rangs 39, 40, 41, 50, 100 et 101. Les 60 paiements des rangs 41 à 100 totalisent 81 208 221 570,44 $. Avec le seul R95(49) porté à 5 000 000 $, le 50ᵉ achat vaut 300 000 000 $ et le suivant 324 000 000 $. Dans le scénario à un million, Fonte Boa au rang 40 coûte 134 971 428,57 $, ou 134 973 628,57 $ avec le verger. Sur le terrain détenu, les travaux du niveau 1 au niveau 10 inclus totalisent 116 380 $ depuis un emplacement vide.

La migration 0010 reprend les emplacements historiques des mini-bases. La 0011 ajoute la récupération du compte. La 0012 ajoute les règlements du marché entre joueurs. Appliquer les migrations depuis `server/` avec `npm run migrate` et la configuration habituelle de la base (`DIRECT_URL` ou `DATABASE_URL`). Les spécialités sont rétablies à partir de l'identifiant de la parcelle au chargement du site.

## Marché des marchandises

Le marché d'annonces réglait auparavant le prix brut. Les taux acheteur et vendeur dans `empire/data/sales.json` valent initialement 100 points de base chacun. La commission est arrondie séparément au centime à chaque exécution. Publier ou retirer le reste d'une annonce ne déclenche aucun prélèvement. Le journal de règlements entre joueurs identifie l'exécution par la commande. Le stock, les deux portefeuilles et les frais sont enregistrés dans la même transaction. Les ventes aux acheteurs simulés détaillent aussi la commission dans l'événement de règlement. Les transferts entre entrepôts, les cartes d'employés, les contrats et la vente directe en rayon gardent leurs propres règles.

Pour 10 000 $ bruts, l'acheteur paie 10 100 $, le vendeur reçoit 9 900 $ et les deux frais totalisent 200 $. Acheter puis revendre à ce même prix brut coûte donc 200 $ au joueur qui fait l'aller-retour.
