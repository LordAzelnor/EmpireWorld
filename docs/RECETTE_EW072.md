# EW-072 · Recette du 2 janvier 2027

Travail local sur `ew-072` à partir du build 209, révision `6ff371c`. Ressources `42cd3a3`, jeu et serveur `40166ba`, tests et dossiers de preuve jusqu’à `89ca963`. Les identifiants de cette page s’appliquent à toutes les lignes de recette. Aucun changement de version de distribution. Aucun compte de joueur, accès aux données du monde, déploiement ou publication.

Le dossier local `../EW-072-validation/` accompagne cette branche. Ouvrir `Comparatif-EW072.html` avec ses répertoires relatifs ou extraire l’archive de preuves complète avant ouverture. Les PNG du kit et le HTML de référence restent hors du client.

## Ce qui change

- **A · Contrats.** Le refus unique mélangeait le plafond local, celui du partenaire, les actifs et les propositions. Sur des comptes de test, deux demandes dont une filtrée, un partenaire saturé ou un doublon de miroir pouvaient produire le même message avec zéro actif. Le témoin à zéro des deux côtés fonctionnait. Comptage commun, filtres indépendants, motifs privés distincts et première livraison transactionnelle. [Diagnostic, réparation et restauration](EW072_CONTRATS.md).
- **B · Énergie.** Les trois valeurs de référence évoluent dans `levels.json`. Les bonus, frais et paliers du monde restent en place. Vente et livraison additionnent les unités pondérées selon leur provenance avant d’arrondir une fois au point supérieur. Le calcul du maximum respecte la même limite. La production et la mise en rayon mémorisent la dépense et sa part solaire. L’annulation ne rend que le prorata des unités restantes, dans la place libre. Aucun prélèvement supplémentaire à la sortie des produits.
- **C · Centrale et marché.** « Construire » propose une centrale par terrain, sur un site d’activité accessible. La fiche Énergie permet de la retrouver ou d’ouvrir un devis de remplacement si nécessaire. Coût de référence 3 200 ducats, +100 de capacité, une contribution naturelle et 12 solaires par heure de jeu. Aucun remplissage initial, salarié, stock physique ni recette. La centrale est accessible dès le niveau 1, autonome, sans amélioration additionnelle. Le marché applique la cotation existante, la saturation à la vente et les commissions. Les valeurs de contrôle 1,20 et 1,08 ne fixent pas le cours. Faute de barème de marché imposé, `energy.solar_market` démarre à 100 centimes, profondeur 2 000, volatilité 80 ‰. Le volume horaire par société est partagé entre achat et vente. Ces choix restent à valider avant publication.
- **D · Apparences.** La restriction aux zones tempérées et la sélection globale disparaissent. Le droit acheté est réutilisable. La pose vise un titre par défaut, l’ensemble après confirmation explicite. Une acquisition débute en Original. [Parcours et portée des droits](EW072_APPARENCES.md).
- **E · Décors.** Les graphismes proviennent de la V2, vérifiée hors ligne. Les six ancres sont conservées. Les masques ont révélé des chevauchements avec les surfaces réelles de construction. Les décalages nécessaires sont reproductibles par `tools/prepare_ew072.gd`. Aucun changement des bonus ou du climat de simulation. [Rendu et régénération des images](EW072_APPARENCES.md).
- **F · Parcours.** Devis net de remplacement ou démolition seule, contrôle des cibles du bourg, tiroir de tchat et filtres, mini-carte, stocks réservés, personnel depuis Production et rattachement des îles. Les modifications du HUD se limitent aux collisions et à la lisibilité. [Détails et causes](EW072_PARCOURS.md).

## Intégrité de l’énergie et exploitation

`EnergyRules`, `TradeRules`, `MarketRules` et l’autorité locale utilisée par l’hôte assurent les calculs. La part solaire G est incluse dans la réserve E. Les achats augmentent uniquement E. La dépense ordinaire utilise d’abord le non solaire, puis borne G à E. La vente retire la quantité entière à E et à G. L’énergie engagée dans une production ou sur un rayon est déjà déduite. La vente de solaire n’engage ni énergie supplémentaire ni marchandises. Aucun achat automatique ou contrat d’énergie.

Le moteur intègre les fractions de temps avec le taux alors applicable. Le versement horaire crédite le solaire dans la limite de la place disponible, puis le naturel. La reprise utilise les mêmes pas de simulation et l’horloge du monde. Une baisse de plafond borne les soldes et les fractions. Pendant un remplacement, cette baisse est prise en compte avant le nouveau chantier. La réserve du vendeur ne suit jamais une enchère.

`TradeEnergy` revalide sens, quantité entière, cours, brut et frais. Le montant client ne sert pas au règlement. Un devis obsolète ou un échec d’enregistrement laisse le solde intact. L’autorité enregistre ensemble réserve, saturation, volume, journal et reçu. La passerelle et l’hôte réemploient la transaction, les versions et la déduplication persistante du jeu.

### Versions, reprise et retour arrière

1. Aucune migration DDL. Les champs sont conservés par le JSON de la partie, le codec des sociétés et `holdings.extra`. La version 1 de `energy_schema` enregistre `solar_pool`, `natural_remainder` et `solar_remainder`. Les ordres et rayons conservent `energy_paid` et `solar_paid`. Une provenance inconnue vaut zéro solaire. Les niveaux de schéma futurs sont refusés. `appearance_schema` vaut 1. Les anciens choix globaux s’appliquent aux titres éligibles déjà détenus, en préservant les exceptions.
2. En solo, la première migration est précédée d’une copie vérifiée par empreinte. Les suffixes sont `.pre-ew072` ou `.pre-ew072-contracts` en présence de doublons, sauf migration antérieure prioritaire. La répétition du chargement ne recrée pas de droits ni de crédit. Le test E12 vérifie le contenu de la copie et le prorata de l’ancien tarif après deux lectures.
3. Avant toute future mise en service, suspendre les écritures, sauvegarder ensemble base, instantanés, versions de règles, reçus et journaux. Vérifier la restauration sur une base isolée. Lancer d’abord le diagnostic en lecture seule de [l’outil des contrats](EW072_CONTRATS.md). La réparation `EW-072/contracts/1` avec sauvegarde privée est explicite. Les conflits ambigus restent à examiner. Aucun traitement automatique d’un compte distant n’a été réalisé.
4. Mettre à niveau la passerelle, l’hôte Godot et les clients compatibles au cours de la même fenêtre. Ne pas laisser un ancien client enregistrer les nouveaux états. Contrôler les publications du monde dans Administration → Économie. Pour adopter le barème V2 sur un monde déjà personnalisé, prévisualiser `energy_hour=6`, `energy_sale_units=20`, `energy_regen=3750`, avec `energy_speed=1000` et `energy_coverage=700` comme références normales. Conserver les surcharges volontaires. Les limites de référence des contrats sont 5 actifs et 2 propositions. Un zéro publié reste un zéro.
5. Pour annuler avant de rouvrir les écritures, restaurer le point de contrôle complet et les trois versions correspondantes. Pour la réparation des contrats seule, vérifier le mode `--restore` à blanc puis conserver une nouvelle copie avant restauration. Après de nouvelles opérations, suspendre les commandes concernées et effectuer un rapprochement sur copie. Préserver les droits, états par titre, centrales, dépenses engagées, énergie, reçus et écritures financières. Le build 209 ne peut pas représenter tous ces champs. Éviter tout retour binaire isolé ou rejeu d’opération financière.

## Résultats de la recette

Les 39 scénarios sont couverts localement. Les tableaux détaillés des [contrats C01–C10](EW072_CONTRATS.md), des [apparences et décors S01–S04 et V01–V03](EW072_APPARENCES.md) et des [remplacements et interactions D01–D04 et U01–U04](EW072_PARCOURS.md) complètent les 14 lignes ci-dessous.

Le support **G** désigne Godot 4.7.2 sur Windows, **N** la passerelle Node 24.24 et le serveur Godot avec PostgreSQL de test, **I** les parcours d’interface Godot. Les journaux correspondants sont `livraison-solar.log`, `livraison-energy.log`, `livraison-realtime.log`, `corrections-parcel_v3.log`, `node-livraison.log`, `node-final.log`, `derniers/<format>/session.log` et `e14/<format>/session.log`.

| Cas | Support | Résultat observé |
|---|---|---|
| E01 | G, N | Référence de 100 blés en 4 h à 24 points. Vente de 100 à 5. Débit unique et contrôle de la commande réellement payée avec son équipe. |
| E02 | G, N | 1, 20, 21 et 100 unités coûtent 1, 1, 2 et 5. Avec les deux provenances du test EW-045, 62 unités coûtent 3 et 63 coûtent 4. |
| E03 | G | 21 points gagnés en 8 h et en 480 pas avec rechargement. |
| E04 | G, I | Une centrale seule pendant 4 h donne E = 58,500 dont G = 48, plafond 100, sans salarié ni ligne interactive. |
| E05 | G | Passage de 97 dont 2 à 100 dont 5. Aucun surplus après 10 h supplémentaires. |
| E06 | G | Depuis 60 dont 25, les dépenses de 30 puis 10 donnent 30 dont 25 puis 20 dont 20. |
| E07 | G, I | 25 à 1,20 coûtent 30,30 avec commission. E passe de 10 à 35, G reste à 0. |
| E08 | G, I | 25 à un cours moyen de 1,08 après saturation rapportent 26,73. E = 55 et G = 0, sans prélèvement additionnel. |
| E09 | G, N | Plafond, solaire épuisé, fonds et frais, cours modifié et panne de sauvegarde. Aucun débit partiel. |
| E10 | N | Deux ventes de 20 avec 25 disponibles. Un seul règlement. Il reste 5 après redémarrage et rejeu. |
| E11 | G, N, I | Refus du doublon local. Deuxième parcelle acceptée. 3 200 ducats et +100 par pose. |
| E12 | G | Ancienne commande à 40, sauvegarde vérifiée, double chargement, annulation au prorata d’origine sans création de G. Les parts payées après la migration sont restaurées. |
| E13 | G, N | Deux demi-heures à des vitesses distinctes, cession à mi-heure, nouveau propriétaire à 7,312 dont 6 solaires en un ou trente pas. Reprise et temps hors connexion couverts séparément par les suites de temps réel. |
| E14 | G, I | 104 × 67,09 + 69,77 de frais = 7 047,13. Solde 7 000, achat bloqué, maximum 103. Voir `e14/844x390/frais-detail.png` et `e14/1366x768/frais-detail.png`. |

### Exécution et preuves

- Godot, suite générale 2 087 vérifications, multi 215, interface 519, énergie 110, solaire 66, contrats 90, apparences 32, démolition 233, rechargement 57, temps réel 71, enchères 134, transactions premium 159. Aucun échec résiduel sur les suites exécutées. Les résultats des passages corrigés prévalent sur les journaux de diagnostic. En particulier, la suite principale teste une réserve volontairement insuffisante, car les bonus permettent désormais de financer 24 h avec une réserve pleine. La vérification EW-045 a été adaptée à l’arrondi entier, avec deux contrôles de seuil de remise. Le marché vide tient compte de l’entrée Énergie.
- Serveur, 28/28 dans `node-final.log`, 17/17 dans `node-regression.log`, 6/6 dans `contrats/recette-complete.log`. Après les dernières modifications de migration, 18/18 dans `node-livraison.log`. Les groupes se recouvrent. Finance exige un serveur et a été exécuté via le lanceur Node. Une invocation Godot directe sans serveur a été écartée. Base embarquée jetable, horloge déterministe et profils synthétiques uniquement.
- 4 200 rattachements de parcelles sur 4 200, contre 4 168 avant correction. Les contrôles incluent Ibiza et Campbell Bay, le zoom et des points de pleine mer. Les 550 états graphiques et 297 masques ont été parcourus. Le test de masques ne signale aucune intersection. Les comparaisons visuelles manuelles portent sur un échantillon de paliers et de biomes.
- Neuf vues aux onze formats du kit, 99 paires en `avant/` et `derniers/`. L’outil `mesurer.gd` compare les dimensions et échantillonne un pixel par carré de 4 × 4 avec un seuil de 4 % par composante. `mesures-finales.json` ne signale pas d’écart mesuré dans les bandes haute et basse du globe, de la région, de la fiche et du bourg. Les différences des fenêtres Stocks, Contrats et Production ont été examinées séparément. Les six cibles du bourg sont contrôlées deux à deux. Le décalage sur petit écran s’applique seulement en cas de conflit. La vidéo du tchat assemble les positions relevées au ralenti.
- Exports de débogage réalisés à partir d’une copie instrumentée, avec une scène d’entrée de recette locale et un identifiant Android indépendant. Windows 1 366 × 768 et Android 14 émulé 1 688 × 780, vingt PNG décodés et non uniformes pour chaque exécutable. Voir `windows-final/`, `android-final/`, `images-finales.log`, `qa-win-livraison.log` et `qa-android-final.log`. Pour E14, les captures de référence sont les reprises Godot dans `e14/`. La version initiale du scénario injectait le solde de 7 000 dans la seule fenêtre de marché et laissait l’ancien solde dans le bandeau. Le scénario corrigé utilise une annonce PNJ et le solde de la société de test. Aucun changement de code de jeu entre cet export et la reprise.
- La première tentative Android sous SwiftShader produisait des images vides malgré le succès des interactions. Le rendu a été revérifié avec le pilote Intel de l’hôte, Vulkan désactivé sur l’émulateur et repli OpenGL ES 3.1. Les avertissements de magasin de certificats en environnement isolé, d’ancrage du HUD, de compilation du cache de shaders et de ressources encore référencées à la sortie sont consignés. Aucun téléphone physique, pliage réel, clavier d’un constructeur ni session avec le monde des joueurs. Le clavier court, les découpes et le Fold sont simulés. Les binaires de recette se ferment en fin de parcours et ne constituent pas une version distribuable.

### Rejouer localement

Depuis la racine du jeu importé, utiliser Godot 4.7.2 et un nouveau profil temporaire. Pour les captures, répéter le format et adapter la densité, notamment 2,75 pour 2 376 × 968 et 2,5 pour 2 160 × 1 856. Les procédures propres à chaque lot sont dans les documents liés.

~~~powershell
$env:APPDATA = Join-Path $env:TEMP ('ew072-' + [guid]::NewGuid())
$env:GODOT_BIN = (Get-Command godot).Source
godot --headless --path . --script res://empire/tests/run_tests.gd
$suites = 'multi ui energy solar solar_ui contracts_ew072 contracts_ew072_ui demolition demolition_ui solo_reload realtime economic_content parcel_skins parcel_visuals premium_transactions auction auction_ui global_stock line_team market_layout management_layout idle_lines globe mobile_edges session_chat map_bounds works material material_ui notifications parcel_navigation blueprint_navigation parcel_specialties parcel_v3 parcel_mobile ew066 ew067'.Split(' ')
foreach ($suite in $suites) {
    godot --headless --path . --script "res://empire/tests/run_${suite}_tests.gd"
    if ($LASTEXITCODE) { throw $suite }
}
godot --headless --path . --script res://empire/tests/run_parcel_decor_masks.gd
godot --rendering-method gl_compatibility --resolution 844x390 --path . --script res://empire/tests/run_solar_ui_tests.gd -- --viewport 844x390 --capture-dir ../preuves-844
~~~

Depuis `server/` avec Node 24, dépendances de test installées, aucune variable de connexion distante, aucun fichier `.env` ni profil personnel. Les tests lancent leurs bases éphémères.

~~~powershell
if ($env:DATABASE_URL -or $env:TEST_DATABASE_URL -or $env:DIRECT_URL -or (Test-Path .env)) {throw 'Isoler les tests'}
node --test --test-force-exit --test-concurrency=1 --test-timeout=240000 test/solar_market.test.js test/demolition.test.js test/concurrency.test.js test/bilateral_contracts.test.js test/admin_energy.test.js test/finance.test.js test/ew072_contracts.test.js test/skins.test.js
node --test --test-force-exit --test-concurrency=1 --test-timeout=240000 test/bilateral_contracts.test.js test/admin_energy.test.js test/finance.test.js test/parcel_auction.test.js test/parcel_progression.test.js test/realtime.test.js test/materials.test.js test/chat.test.js
node --test --test-force-exit --test-concurrency=1 --test-timeout=240000 test/solar_market.test.js test/skins.test.js test/ew072_contracts.test.js test/admin_energy.test.js test/finance.test.js
~~~

Depuis la racine du kit extrait, les contrôles `python 03_Recette/verifier_kit.py` et `node 04_Sources_V2/reconstruire.cjs` ont vérifié les ressources et la reconstruction de la V2 hors ligne. Les tests du jeu ont été effectués séparément.
