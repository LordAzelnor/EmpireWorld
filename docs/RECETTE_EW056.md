# EW-056 V2 · Recette de l’administration privée

Recette locale du 18 décembre 2026 à partir de la révision `a9c3e8e`. La [procédure d’administration](ADMINISTRATION.md) couvre installation, origine HTTPS, création initiale, MFA, délégation, révocation, secours et retour arrière. Aucun appel vers un monde réel. Les identités de recette et les messages destinés au collecteur local sont jetables. L’instance HTTPS contrôlée sur `https://127.0.0.1:18443/` a été arrêtée.

## Correspondance des 17 rubriques

Les composants se trouvent dans `server/admin-web/`. `app.js` gère la session et la navigation, `actions.js` les actions partagées. Dans le tableau, une source telle que `players` désigne `GET /api/data/players` dans `server/src/admin/queries.js`. Les exports suivent `GET /api/export/<rubrique>` avec la même portée de lecture et les mêmes filtres.

Les catégories d’écriture ci-dessous passent par `POST /api/preview`, puis `POST /api/publish`. `/api/draft` conserve le projet par auteur, monde, catégorie et objet. `/api/decision` s’adresse au propriétaire. Les mutations du monde empruntent la file du monde, `admin_preview`, `admin_apply`, puis `persist.commitBatch`. La transaction PostgreSQL enregistre effet, version éventuelle, journal et identité de la requête. La confirmation Godot précède la diffusion aux joueurs après validation en base. Une demande en attente, un brouillon ou une lecture ne publie aucun événement de jeu.

| Rubrique | Composant, source et action | Droit | Effet persistant et notification | Contrôles |
|---|---|---|---|---|
| Tableau de bord | oversight.js · `stats`, période, carte, activité, calendrier et export | stats | Échantillons admin_metrics, lecture agrégée, export tracé | A03, A20, A22 |
| Joueurs | oversight.js · `players`, fiche, `adjust`, `grant` et modération | players puis ducats, tokens, rewards ou moderation | Solde, historique Finance pour les Ducats, AdministrationChanged privé | A05, A08–10, A21 |
| Entreprises | oversight.js · `companies`, détail par `players?account` | players | Lecture de la vue Godot, propriétés et stocks communs. Fiche restreinte du modérateur | A05, A20 |
| Économie | rules.js · `economy`, 12 réglages, simulation et restauration | economy | admin_versions, RulesPublished, contrôle de la commission dans guardTrade | A11–12, A18 |
| Boutique | editors.js · `shop`, prix, contenu, calendrier et archive | shop | Versions, RulesPublished, PremiumOfferBought, prix payé dans les événements | A09, A13, A16 |
| Récompenses | editors.js · `daily`, `grant`, `rewards` | rewards | Version du jour et droits acquis, admin_deliveries par occurrence, AdministrationChanged et AdminNotice | A09–10, A13–15 |
| Missions | editors.js · `missions`, objectif, récurrence et progression | missions | RulesPublished, progression dans la société, MissionClaimed | A09, A16 |
| Événements | editors.js · `events`, période et famille | events | Échéances en UTC, règles datées et RulesPublished | A06, A16 |
| Production | rules.js · `production` par bâtiment et sortie | production | Simulation Godot, versions immuables, RulesPublished et recette figée dans la commande | A12, A23–29 |
| Déblocages | rules.js · `unlocks`, simulation des trois groupes | unlocks | Seuils versionnés et RulesPublished, lignes déjà utilisées conservées | A17 |
| Marché | oversight.js · `market`, annonces, ventes et retrait | market, propriétaire | Restitution du reliquat dans la transaction, PublicListingRemoved et AdministrationChanged | A08, A18 |
| Employés | system.js · `staff`, modèles, personnel de l’autorité et attribution | staff puis rewards | Modèle versionné, copie à l’attribution par grant ou cadeau. Aucun changement sur les instances acquises | A13–14 |
| Communication | editors.js · `news`, ciblage, planification, suspension | news | admin_deliveries et AdminNotice par destinataire | A06, A19 |
| Modération | system.js · `moderation`, file issue de `POST /v1/reports`, sanction ou `POST /api/dismiss` | moderation | Signalement résolu, version de sanction et AdminNotice privé. Classement seul en transaction SQL et journal | A05, A19 |
| Configuration | system.js · `config`, accès, tchat, inscriptions, maintenance | config, propriétaire | Version du monde, application aux routes et fermeture des connexions concernées | A19 |
| Équipe | system.js · `team`, `POST /api/team`, `/api/me`, `/api/decision` | team et approve, propriétaire. Décisions personnelles accessibles à l’auteur | Transactions d’accès, rotation et suppression de sessions, révision des délégations, journal | A01–07, A10, A28 |
| Historique | oversight.js · `history`, détail, filtres et export CSV | history pour le journal global, sinon interventions personnelles autorisées | admin_log en ajout seul, contrôle des colonnes et protection des cellules de tableur | A03, A05, A08, A21, A29 |

## Origine et fraîcheur des données

- Les totaux affichés à l’ouverture viennent des comptes rattachés au monde par `holdings`. La date de création est celle du compte. Les présences correspondent aux identifiants de société distincts des sessions de jeu connectées. Deux appareils sur un compte comptent une fois.
- Les devises additionnent `holdings.cash_cents` et les Jetons de `holdings.extra`. Les montants sont en centimes de Ducat et en Jetons entiers. La moyenne et la médiane proviennent des soldes des sociétés dans le monde sélectionné.
- Le premier passage du planificateur de chaque heure UTC avec une origine d’administration configurée conserve un instantané. Le point horodaté à l’heure H contient aussi les inscriptions, sociétés distinctes ayant eu une commande acceptée et volume brut des ventes de marchandises entre joueurs pendant l’heure écoulée. Les ventes viennent de `goods_settlements` rapproché de `commands` par monde, compte et commande. Les ventes de la boutique viennent des événements d’achat. Les anciens achats sans valeur enregistrée ne peuvent pas être évalués au tarif actuel.
- Périodes proposées de 24 h, 7, 30 ou 90 jours avec la période précédente. Aucune réécriture des heures absentes avant activation ou pendant un arrêt. Une base neuve ne fournit pas de comparaison historique. L’activité récente agrège les événements enregistrés de la période. Le calendrier est limité aux catégories visibles par le membre.
- La carte regroupe les parcelles possédées par région de l’atlas et place le repère à la moyenne des coordonnées des terrains concernés. Elle ne contient aucune localisation physique des personnes.

## Règles d’exploitation et limites

Chaque publication est liée au monde, à la révision de délégation et à la version observée. Le scellement de l’aperçu expire après cinq minutes. Une demande soumise à accord expire après 24 h. Une modification du contenu ou des données déterminantes impose un nouvel aperçu. Restaurer depuis l’historique d’une fiche crée une nouvelle version avec motif. Revenir aux valeurs du jeu prépare une proposition. Annuler efface le projet privé.

Pour les campagnes, les destinataires sont recensés à la validation. Le critère « en ligne » correspond à cet instant. Le budget, exprimé en nombre de lots, doit couvrir la population et les occurrences. Le prix total par devise est présenté avant confirmation. Une campagne répétée requiert une date de début et une fin dans les 366 jours. La réservation est identifiée par monde, catégorie, objet, occurrence et société. Si le lot reste bloqué par la capacité, son contenu et sa version restent réservés. Le planificateur se réveille toutes les cinq secondes, traite au plus 32 attributions par passage et revérifie l’habilitation. L’arrêt ou la reprise ne doit jamais provoquer un second paiement. Une révocation suspend aussi les tâches différées de la délégation. Les achats normaux ne consomment aucun plafond administratif.

La modification d’une recette accepte des entiers de 1 à 100 000 par intrant et sortie principale, de 1 à 1 000 heures par lot et au plus 100 000 unités de simulation par tranche. Le coût et la valeur doivent rester dans la plage monétaire exacte du moteur. La durée maximale d’une commande du joueur et la disponibilité d’une ligne demeurent celles du jeu. L’énergie est calculée. Les prix de référence et le coût direct des intrants déterminent la marge matière. Les stocks de simulation ne sont jamais écrits. Les anciennes commandes restent liées à leur recette, y compris les files d’une sauvegarde sans version. Lorsqu’une recette ou l’économie a déjà été publiée, un client qui omet la révision reçoit `recipe_changed`. Le nouveau client redemande une confirmation. Vérifier la distribution d’un client compatible avant toute ouverture externe.

## Commandes de recette

Node 24.24.0, PostgreSQL 17 embarqué dans les tests, Godot 4.7.2 et Chromium. Utiliser un terminal utilisateur, des profils de jeu vierges et des chemins absolus pour les variables ci-dessous. Le dossier de validation est extérieur au dépôt. Définir `GODOT_BIN` sur l’exécutable local. Pour le parcours Chromium, rendre Playwright disponible dans le chemin de modules Node, et définir si nécessaire `OPENSSL_BIN` et `CHROMIUM_BIN`. Ces outils de recette ne sont pas chargés par le serveur en fonctionnement.

Depuis `server/` avec Node 24 en tête du PATH, les repères N, S, F et M désignent respectivement `admin.test.js`, `admin_security.test.js`, `admin_flows.test.js` et `admin_world.test.js`. T désigne la suite complète, B le navigateur. Les tests démarrent les services sur des ports éphémères. La variante Windows a utilisé le lanceur npm-cli.js avec le binaire Node 24 pour éviter le Node du système.

```powershell
$preuves = (Resolve-Path ../../EW-056-V2-validation).Path
$kit = Join-Path $preuves 'kit/EW-056_V2'
$env:EW056_CATALOGUE_CSV = Join-Path $kit '05_Catalogue_recettes.csv'
$env:APPDATA = Join-Path $preuves 'npm-final'
npm test
node --test --test-timeout=240000 --test-concurrency=1 --test-force-exit test/admin.test.js test/admin_security.test.js test/admin_flows.test.js test/admin_world.test.js
node test/admin_browser.mjs (Join-Path $preuves 'console') --maquette (Join-Path $kit 'EW-056_Administration_17_onglets.html')
```

Le script Chromium crée un certificat éphémère, restreint la navigation à l’instance locale et accepte ce certificat dans son contexte de test. L’option `--maquette` capture les modales de référence. Le script place aussi les captures d’écran manquantes dans `maquette/<taille>/0.png` à `16.png`, à côté du dossier `console`. Le dossier de validation livré contient ces images et les planches. Un tirage de modèle, un pseudo ou une date peuvent varier entre les exécutions.

Depuis la racine du dépôt, G désigne la suite d’administration, J le parcours visuel dans le jeu, P le contrôle d’export. Les autres suites sont incluses pour la non-régression.

```powershell
$preuves = (Resolve-Path ../EW-056-V2-validation).Path
foreach ($nom in 'administration_tests','tests','multi_tests','ui_tests','solo_reload_tests','premium_transactions_tests','premium_shop_tests','reward_reveal_tests','friends_tests','ranking_profiles_tests') {
    $env:APPDATA = Join-Path $preuves "user-$nom"
    & $env:GODOT_BIN --headless --path . --script "res://empire/tests/run_$nom.gd"
}
$env:APPDATA = Join-Path $preuves 'user-notifications'
& $env:GODOT_BIN --headless --path . --script res://empire/tests/run_notifications_tests.gd -- --844x390
$env:APPDATA = Join-Path $preuves 'user-line-team'
& $env:GODOT_BIN --headless --path . --script res://empire/tests/run_line_team_tests.gd -- --viewport 844x390
foreach ($taille in '844x390','1440x900') {
    $env:APPDATA = Join-Path $preuves "user-capture-$taille"
    & $env:GODOT_BIN --path . --rendering-method gl_compatibility --resolution $taille --script res://empire/tests/run_administration_capture.gd -- --capture-dir $preuves
}
& $env:GODOT_BIN --headless --path . --export-pack Firefox (Join-Path $preuves 'controle.pck')
```

## Les 29 scénarios

Le numéro de chaque ligne renvoie au contrôle du même nom dans les tests ou, pour l’interface et la non-régression, aux scripts ci-dessus. Les captures d’interface proviennent du serveur de recette, les captures du jeu d’un profil Godot local contrôlé. Les tests de persistance et de concurrence utilisent le vrai serveur Godot et des bases jetables.

| Cas | Commande | Résultat et preuve |
|---|---|---|
| A01 | S | OK · Installation neuve puis montée de 0018 vers 0019 sur copie de test. Données antérieures comparées et aucune promotion implicite. |
| A02 | F | OK · Deux initialisations simultanées, un propriétaire. Identifiants absents ou invalides refusés, accès conservé après redémarrage. |
| A03 | S, F | OK · Session de jeu isolée, MFA incomplète ou rejouée, origine, CSRF, expiration absolue et inactivité, routes et exports refusés. Aucun canal WebSocket d’administration. |
| A04 | S, F | OK · Mauvais destinataire, changement d’adresse, refus, expiration, réémission et double acceptation contrôlés. |
| A05 | S, F, B | OK · Matrice des rôles et données visibles après retrait. Deux passerelles et deux Godot actifs sur la même base. Le propriétaire est protégé. |
| A06 | S | OK · Deux sessions révoquées, demande invalidée, tâche différée bloquée et jeu toujours accessible. |
| A07 | S | OK · Secours à usage unique, réenrôlement, révocation, reprise réservée au propriétaire initial. Commandes init et recover vérifiées en terminal. |
| A08 | F, M | OK · Crédit, débit, rejet sous zéro, écriture Finance, rejeu, vente concurrente et total final. |
| A09 | F | OK · Deux ordres de 300 sous plafond 500 donnent un succès. Plafond nul avec permission active refusé. Pack et mission monétaires exigent l’accord, remise à zéro UTC contrôlée. |
| A10 | F | OK · Accord, refus, auto-approbation rejetée, empreinte altérée, expiration et seconde décision refusées. |
| A11 | F, B | OK · Vente de 1 000 D, net de 990 à 970 D. Aucun effet du brouillon privé. Publication puis restauration. |
| A12 | F | OK · Deux demandes simultanées sur la même version obtiennent HTTP 200 et 409. Après reprise, même recette sur le client et en base. |
| A13 | M, G, J | OK · Employé B et pack de trois, XP et énergie au jour 7. Quatre instances distinctes, bonus de 14 et 6 %, reçu rejouable, calendrier et révélation capturés. |
| A14 | M, G | OK · Deux appareils, entrepôt plein et modèle remplacé. Un seul retrait, anciennes valeurs préservées. Un lot automatique resté en attente est attribué une fois après libération de deux places. |
| A15 | M | OK · Deux destinataires et deux semaines, douze Jetons au total. Interruption au second bénéficiaire, puis une, deux et quatre attributions constatées. |
| A16 | M, G | OK · Début et fin d’offre, événement et mission, limites d’achat, prix, vente, récompense et redémarrage. |
| A17 | M, G, B | OK · 118 seuils chargés, famille au niveau 9, niveaux 8 et 9, emplacements et postes. Conservation des acquisitions. |
| A18 | M, B | OK · Annonce entamée, tentative d’achat concurrente, reliquat rendu une fois. Contrats et débits vérifiés aussi par T. |
| A19 | M, B | OK · Preuve limitée au message reçu, refus du signalement par un tiers, restriction du tchat, classement sans levée de sanction, rétablissement, notification privée unique, fermeture et réouverture du jeu par le propriétaire. |
| A20 | B | OK · 17 écrans et 17 modales à 1440 × 900, 1366 × 768, 844 × 390 et 390 × 844. Comparaisons, clavier et saisies tactiles émulées. |
| A21 | M, F | OK · Coupure entre validation SQL et confirmation Godot. Rechargement, rejeu du même identifiant et mouvement de 87 centimes présent une seule fois dans le journal. Échec avant validation testé en A29. |
| A22 | T, G, P | OK · 61 tests Node réussis sur 61, aucune exclusion. Suites Godot et contrôle du paquet Firefox réussis. |
| A23 | N, F, G, B | OK · 87 variantes, 82 sorties principales. Clé, produit, site, quantité, durée et intrants rapprochés avec le CSV. Une seule des trois variantes de Légumes modifiée. |
| A24 | F, B | OK · Ajout, remplacement, suppression, modification durée et lot, rechargement du brouillon et annulation. Recette sans intrants toujours éditable. |
| A25 | F, G, B | OK · 1, 120 et 121 pains demandent 1, 80 et 81 farines. Une farine supplémentaire après 120. Avec 90 par lot et 45 en stock, manque de 46 sur 121 pains. Énergie du lot nominal de 52 points. |
| A26 | F, G | OK · Rejets de zéro, débordement, doublon, auto-référence, chaîne Blé → Farine → Pain → Blé et démarrage impossible. Avertissement quand une autre source reste viable. |
| A27 | M, G | OK · Lignes en activité et en pause, dont une file ancienne sans instantané, conservées après publication et reprise hors ligne. Préparation périmée refusée, nouvelle commande sur la révision 1. |
| A28 | F, S | OK · Économie seule refusée, délégation de Production, publication approuvée puis seconde décision bloquée après retrait. Vérification du périmètre de monde. |
| A29 | F, J | OK · Concurrence A12, échec de commit sans version ni notification, reprise et restauration à 80 farines. Une diffusion par publication contrôlée sur le client connecté. Aperçu, confirmation et lancement sur les deux formats de jeu. |

## Résultats et écarts corrigés

- Node 24.24.0 · 61 tests réussis, aucun échec et aucun test ignoré. Les 37 tests d’administration ont été relancés séparément avec succès, y compris les contrôles de diffusion après restauration et le catalogue CSV. Ces 37 tests sont inclus dans la suite complète. Après ajout du contrôle des messages privés, les 11 tests de `admin_world.test.js` ont été rejoués avec succès.
- Godot · 80 contrôles métier EW-056. Le parcours dans le jeu a validé 33 contrôles dans chaque format, en 1440 × 900 et 844 × 390. Les suites générales, multijoueur, interface et rechargement ont respectivement validé 2 084, 194, 527 et 57 contrôles. Les transactions premium, la révélation et les lignes en ont validé 144, 52 et 171. Les suites boutique, notifications, amis et profils de classement se sont terminées sans échec.
- Export · Le paquet de ressources Firefox contient le projet et les règles Godot. Le contrôle binaire n’a trouvé ni les chemins de la console, du serveur Node et de Prisma, ni la commande propriétaire, ni la variable de chiffrement MFA. Aucune publication ou signature d’application.
- Les premiers essais ont révélé la perte de la version et de l’instantané d’une recette lors de la reconstruction d’une file. Après correction dans GameState, les suites de reprise Fonte Boa et de progression des parcelles passent. Le contrôle de modération compare maintenant l’avatar au champ réel, qui peut être nul.
- Les comparaisons ont conduit à corriger le bandeau en portrait, les axes et intitulés du tableau de bord, les fiches, les modales et la visibilité de la farine sur la commande en paysage. Des différences restent attendues sur les effectifs, les séries historiques, les listes, le monde, les rôles, les portraits et l’environnement. Les délégations demandent par défaut un accord pour les opérations sensibles. Aucune acceptation fictive, remise à zéro de démo ou extraction brute du monde.
- Les captures tactiles de la console sont issues de Chromium avec émulation du toucher. Les images du jeu sont issues d’un rendu OpenGL sur ordinateur aux dimensions indiquées. Le scénario graphique de signalement utilise un transport simulé. Le dépôt et le traitement HTTP des signalements sont testés séparément sur la passerelle réelle de recette. Aucun essai sur téléphone physique ni envoi SMTP réel.
- Le bac à sable Windows a signalé un défaut de lecture du magasin de certificats dans Godot sans écran. La terminaison forcée du lanceur de tests Node produit aussi un avertissement. Ces messages sont conservés dans les journaux. Le certificat du futur domaine, le proxy Caddy et la remise de courriels à de vrais destinataires restent des opérations d’exploitation non réalisées.

## Consulter les preuves

Ouvrir `EW-056-V2-validation/index.html` dans le dossier parent du dépôt, ou extraire l’archive de preuves et ouvrir `index.html`. La galerie fonctionne hors ligne. Elle réunit les références et les prises de vue de la console, les formulaires de confirmation et les douze captures du jeu. Les comparatifs complets se trouvent dans `console/<taille>/comparatif.html` et `console/<taille>/modales.html`. Les fichiers `npm-final.log`, `admin-final.log`, `signalement-final.log` et `godot-*.log` donnent les résultats détaillés. Les captures n’appartiennent pas au paquet de jeu.
