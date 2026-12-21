# EW-058 · Enchères de parcelles entre joueurs

> Archive de recette. [EW-066](EW066.md) remplace le calcul de la réserve et le contrôle du patrimoine pour les nouvelles reventes. Les montants consignés ici restent ceux de la version EW-058.

Recette locale du 18 décembre 2026 sur la branche `ew-047-interface-v2`, base `3d92530`. Aucune publication, aucune intervention sur le monde actif. Le kit HTML et les preuves de recette restent en dehors du projet Godot. Les captures utilisent des comptes fictifs locaux.

## Parcours et décisions

Dans Marché → Enchères, « En cours », « Mes offres » et « Mes ventes » permettent de consulter une vente, de miser et de retrouver son résultat. La fiche du terrain occupé et les visites publiques donnent accès à la vente. Le vendeur peut partir de Détails → Vendre aux enchères ou du marché. Le lot complet est immobilisé à confirmation. L’acheteur confirme séparément sa mise et le droit d’expansion. Aucun supplément n’est prélevé à la clôture.

Le personnel directement affecté et les retours de formation vers les lignes cédées sont détachés. La formation continue. Un manager affecté à l’entreprise reste en fonction, car cette affectation ne dépend pas du terrain. Le bureau local est un service transmis avec son niveau. Une annonce indépendante de produits ne mobilise pas une ligne de la parcelle.

Un lot actif se retrouve par son titre. Les résultats, reçus et notifications se retrouvent par l’identifiant de vente, composé de la société vendeuse et de son compteur persistant. Les enchères système A/S restent dans `land_bids`. La cession nue reste distincte. En solo, l’onglet explique que le marché de parcelles nécessite le monde en ligne.

Le monde ordonne les clôtures par échéance puis par identifiant de vente en ordre naturel. Pour des échanges croisés au même tick, le nombre de titres de départ est pris avant les sorties du tick. Chaque gain consomme un rang. Une deuxième adjudication dont le devis a changé est remboursée avec son motif.

## Fichiers et stockage

| Zone | Fichiers et responsabilité |
| --- | --- |
| Moteur | `empire/core/game/{parcel_auction,acquisition_rules,game_state,stock_rules,ranking_rules}.gd` pour éligibilité, devis en centimes, blocages, séquestres, capacité et patrimoine |
| Autorités | `empire/net/authority/{local_authority,remote_authority}.gd`, `empire/server/{world_host,parcel_exchange}.gd` pour les verrous, commandes, clôtures hors ligne, remappage et vues privées |
| Passerelle | `server/src/{world,persist}.js` pour la validation des entiers, la file, le rejeu, la transaction et la récupération des avis |
| Marché | `empire/ui/{auction_market,economy_window,market_panel,market_contracts}.gd` pour les quatre onglets, les fiches et les confirmations |
| Entrées du jeu | `main.gd`, `empire/features/world_map/world_map_view.gd`, `empire/services/notification_center.gd`, `empire/ui/{hud,parcel_view,parcel_mobile_overview,ranking_view,social_parcels}.gd` |
| Tests | `empire/tests/{auction_fixture,run_auction_tests,run_auction_ui_tests}.gd`, `server/test/parcel_auction.test.js`. Les nouveaux scripts Godot ont leur fichier UID. |

**Aucune migration SQL ou Prisma.** Les champs facultatifs `sale_seq`, `parcel_sales`, `sale_history`, `parcel_escrows` et `parcel_offers` utilisent la partie société de l’instantané versionné `holdings.extra`. Les données antérieures sans ces champs restent lisibles. Le catalogue `world_sales` est reconstruit par destinataire. Une vente ouverte ne divulgue ni le compte du premier enchérisseur, ni les affectations, stocks ou soldes. L’historique est réservé aux participants.

Les commandes `PublishParcelSale`, `BidParcelSale` et `WithdrawParcelSale` passent par la session du joueur, sans appel à l’administration. Le monde recalcule les conditions et le devis, puis la passerelle verrouille et contrôle les lignes concernées. Les suppressions des anciens titres précèdent toutes les réinsertions dans une même transaction. L’unicité continue d’être imposée par `parcel_owners`. Les événements ne partent qu’après validation. Les avis privés récents peuvent être relus sur une resynchronisation complète, dans la limite de 50.

Finance → Flux lit `cash_entries`. Une nouvelle offre réserve mise et droit et rembourse le précédent premier. À l’adjudication, la réservation du gagnant devient « Acquisition aux enchères » avec la marque de règlement. Elle garde sa date de débit et ne crée pas une deuxième sortie. Le vendeur reçoit uniquement la mise. Les classements et le patrimoine comptent les réserves une seule fois.

## Résultats des 17 scénarios

G désigne le moteur Godot avec trois sociétés de test, I le rendu Godot avec entrées souris ou tactiles simulées et N le serveur Godot, la passerelle Node et PostgreSQL local. Le témoin hors monde utilise une deuxième instance de monde sur le même PostgreSQL de recette. Les échéances sont franchies avec l’horloge du banc d’essai.

| Cas | Vérification réalisée | Résultat observé |
| --- | --- | --- |
| 01 · Lot complet | G et I, trois activités et trois services | Même lot avant et après, emplacements et niveaux conservés, identifiants locaux distincts, lignes recalculées et employé chez le vendeur. |
| 02 · Admissibilité | G, activité seule, service unique transmis, services seuls, terrain nu | Publication des lots développés, refus du terrain nu et cession classique acceptée. |
| 03 · Blocages | G, travaux, ordre en file, exécution, rayon, matières et énergie réservées, effectif dépassé, équipe modifiée | Refus motivés avec comparaison des états. Détachement après confirmation, retour de formation neutralisé et manager conservé. Les cas de ligne sont injectés dans les structures du moteur. |
| 04 · Publication | G et N, deux envois concurrents puis rejeu de la clé acceptée | Une vente et un seul détachement, deuxième publication refusée. |
| 05 · Capacité | G et I, base 1 000, contribution de 810 | 820 acceptées, 1 001 refusées avec déficit de 1. Deux lots immobilisés sans double déduction. Retour exceptionnel à 1 020 conservé, places libres à zéro. |
| 06 · Première offre | G, I et N, égalité, moins un centime, fractions et dépassement numérique | Égalité acceptée. Montants non représentables rejetés, y compris par la passerelle. |
| 07 · Surenchère | G, référence de test calibrée sur le deuxième titre | De 8 450,00 à 8 534,50. Réserve réelle de 9 784,50 avec droit de 1 250,00. Remboursement intégral et contrôle du plancher régional. Le droit des captures est celui du monde de recette, soit 881,06 pour le profil affiché. |
| 08 · Restrictions | G et N, vendeur, premier, niveau, disponibilité des fonds et autre monde | Mises rejetées. Catalogue vide dans l’autre monde, aucun privilège administrateur utilisé. |
| 09 · Concurrence | G, I et N, double envoi, deux acheteurs et retrait concurrent | Un seul résultat accepté pour la version proposée. La confirmation périmée disparaît, la saisie est conservée et aucun relèvement automatique n’a lieu. |
| 10 · Temps | G, première offre tardive puis surenchères successives | Durée de 24 h, prolongation de 10 min par surenchère tardive, plafond à 30 h. Refus à l’échéance exacte. |
| 11 · Retrait et remise en vente | G, I et N, retrait avant offre, échec sans offre et republication | Capacité libérée, retrait interdit après mise. L’ancien identifiant ouvre encore le résultat « Invendue » après republication. |
| 12 · Adjudication hors ligne | G et N, deux titres échangés dans le même lot de ticks avec des champs de blé homonymes | Deux sens de transfert, pas de collision de titre, un paiement par vendeur, aucun nouveau débit. |
| 13 · Panne et reprise | N, interruption SQL injectée après réécriture des titres, nouvelle tentative, redémarrages complets et rejeu | Titres d’origine conservés après échec, aucune diffusion de terrain libre, deux règlements uniques après reprise, avis retrouvés. |
| 14 · Rang modifié | G, titre supplémentaire avant échéance, deux gains possibles au même tick | Annulation motivée et remboursement sans supplément. La première vente ordonnée est attribuée, la suivante est réévaluée. |
| 15 · Conservation | G et N, totaux par produit, ancienne réservation de stock, trésoreries, séquestre et expérience | Provisions rendues au vendeur, stocks conservés. Seul le droit sort du total des deux sociétés, sans nouvel octroi d’expérience. |
| 16 · Navigation | I et N, marché et contrats, Détails, carte, Parcelles, notifications, visite et Finance | Six tailles vérifiées. Publication via le bouton dans Détails et mise via la carte dans deux clients connectés. Contrôle du flux par l’API du joueur. Vérifications des résumés, de la projection publique, de la pastille et du ciblage de l’ancienne vente. |
| 17 · Non-régression | G, I et N | Terrains libres A/S, cession, devis, sauvegardes, marché, contrats, personnel, stocks, Finance, profils, droits et reprise couverts par les suites du dépôt. |

### Périmètre des preuves

- **Maquette HTML** — consultation de la référence autonome dans un navigateur et comparaison visuelle de la liste, de la fiche et de la vente. Les montants, sociétés et commandes de démonstration ne sont pas des données du jeu. Aucun HTML intégré au client.
- **Rendu Godot** — 1366 × 768, 1440 × 900 et 1920 × 1080 avec vérification de la modale centrée à 70 % sur les deux axes. En paysage, 667 × 375, 844 × 390 et 932 × 430, dont les cas liste puis fiche et la liste conservée quand la largeur suffit. Poinçons à gauche ou à droite et hauteur de clavier simulés via la zone sûre. Quatre PNG par taille dans le dossier `captures` de la livraison. Les images du marché utilisent le monde de test en mémoire. Les deux clients reliés au serveur font l’objet d’un essai supplémentaire.
- **Preuves économiques** — `preuves/ew058.jsonl` contient 102 opérations avec les trois états fictifs avant et après chaque commande ou règlement instrumenté. Les assertions PostgreSQL comparent séparément les titres, séquestres, flux, identifiants, événements et réponses réseau. Aucune copie de base de joueurs.
- **Appareils** — aucun appareil Android ou iOS physique, aucun clavier natif et aucune APK testés. Pas de test de charge à grande échelle. Les simulations de géométrie ne valident pas le comportement d’un clavier constructeur.

## Exécution et reproduction

Godot 4.7.2 stable, OpenGL Compatibility pour les fenêtres Windows et Node 24.24.0. Les tests Node emploient le PostgreSQL embarqué du dépôt, des ports locaux, des comptes temporaires et l’autorité Godot headless. Utiliser un profil de données de test neuf pour chaque suite graphique. Ne pas définir de connexion vers un serveur existant. `GODOT_BIN` pointe sur l’exécutable Godot.

| Exécution | Résultat |
| --- | --- |
| `run_auction_tests` | 120 contrôles réussis. En mode `--trace`, 121 avec l’ouverture du journal. |
| `run_auction_ui_tests` | 6 résolutions sans échec, 24 captures. Prix modifié, reprise, fenêtre de confirmation et historique inclus. |
| `run_tests`, `run_multi_tests`, `run_ui_tests`, `run_solo_reload_tests` | Respectivement 2 084, 194, 527 et 57 contrôles réussis. |
| `run_parcel_specialties_tests`, `run_minibase_tests` | Aucun échec. |
| `run_market_layout_tests`, `run_global_stock_tests`, `run_parcel_v3_tests`, `run_ranking_profiles_tests` | Aucun échec à 1440 × 900 et 844 × 390 en mode graphique. |
| Suite Node complète | 65 sur 65. |
| Série ciblée après les corrections d’interface, avec `AUCTION_UI=1` | 8 sur 8, dont le parcours connecté vendeur PC → acheteur au format téléphone. Les sept autres contrôles recoupent la suite complète. |
| Finance avec `FINANCE_CAPTURE_DIR` | 1 sur 1 via le serveur local. Client graphique à 844 × 390, 640 × 320 et 1440 × 810. |

Des tentatives de lancement des tests graphiques sans fenêtre ont donné des erreurs de géométrie à 64 × 64 et des délais dépassés. Finance doit être démarré par son test Node avec le serveur temporaire. Une tentative de ce lancement a également échoué sans diagnostic, avant la reprise réussie en environnement isolé. Le test général d’interface a rencontré une sauvegarde de recette existante et passe sur un profil neuf. Godot headless signale sous le bac à sable Windows une lecture impossible du magasin de certificats racines. Les tests réseau portent sur le serveur local HTTP et WebSocket, sans validation du HTTPS public.

Exemples PowerShell équivalents depuis la racine du jeu, après import Godot et installation des dépendances de test du serveur.

```powershell
$qa = Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString())
New-Item -ItemType Directory -Path $qa | Out-Null
foreach ($suite in 'run_auction_tests','run_tests','run_multi_tests','run_ui_tests','run_solo_reload_tests','run_parcel_specialties_tests','run_minibase_tests') {
    $env:APPDATA = Join-Path $qa $suite
    & $env:GODOT_BIN --headless --path . --script "res://empire/tests/$suite.gd" -- --trace
}
foreach ($size in '1366x768','1440x900','1920x1080','667x375','844x390','932x430') {
    $env:APPDATA = Join-Path $qa $size
    & $env:GODOT_BIN --path . --rendering-method gl_compatibility --resolution $size --script res://empire/tests/run_auction_ui_tests.gd -- --capture-dir $qa
}
foreach ($suite in 'run_market_layout_tests','run_global_stock_tests','run_parcel_v3_tests','run_ranking_profiles_tests') {
    foreach ($size in '1440x900','844x390') {
        $env:APPDATA = Join-Path $qa "$suite-$size"
        & $env:GODOT_BIN --path . --rendering-method gl_compatibility --resolution $size --script "res://empire/tests/$suite.gd"
    }
}
$env:APPDATA = Join-Path $qa 'server'
Set-Location server
node --test --test-force-exit --test-concurrency=1 --test-timeout=240000 "test/*.test.js"
$env:AUCTION_UI = '1'
node --test --test-force-exit --test-concurrency=1 --test-timeout=180000 test/parcel_auction.test.js test/recette_foncier.test.js test/concurrency.test.js
$env:FINANCE_CAPTURE_DIR = Join-Path $qa 'finance'
node --test --test-force-exit --test-timeout=240000 test/finance.test.js
```

## Compatibilité et retour arrière

- Aucun changement de modèle de données relationnel, de catalogue ni de numéro de build. Prévoir une mise à jour coordonnée de la passerelle, de l’autorité Godot et du client avant ouverture. Les anciens clients ignorent ces commandes et ne peuvent pas présenter les immobilisations. Les contrôles sont côté serveur.
- Sur une copie propre de la base Git indiquée, vérifier le correctif avec `git apply --check EW-058.patch`. Le projet de travail contient déjà la modification. Ne pas la réappliquer dessus.
- Avant une future mise en service, conserver un point de restauration cohérent et les versions précédentes. En cas de retour arrière après ouverture, suspendre les nouvelles publications et laisser l’autorité EW-058 régler les ventes engagées, y compris les prolongations. Contrôler que les dictionnaires actifs de ventes et de séquestres sont vides et rapprocher les flux et titres avant tout retour de version.
- Si une clôture demeure bloquée, garder la version capable de la reprendre et diagnostiquer l’écart sur une copie isolée. Ne jamais effacer les réserves, restaurer isolément un titre ou rétablir un ancien instantané par-dessus les progressions des joueurs. Une vente conclue reste acquise.
- Pour annuler le code local sans toucher aux autres modifications, vérifier d’abord `git apply --reverse --check EW-058.patch` et appliquer l’inverse uniquement sur un arbre dont les modifications EW-058 sont inchangées. Aucun retour arrière effectué sur le jeu actif.
