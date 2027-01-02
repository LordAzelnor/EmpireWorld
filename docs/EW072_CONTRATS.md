# EW-072 A · Contrats bilatéraux

Base locale `6ff371c`, build 209, branche `ew-072`. Recette du 2 janvier 2027 sur Windows, avec des profils jetables, Godot 4.7.2, Node 24.24.0 et PostgreSQL embarqué. Aucun accès au monde des joueurs.

## Diagnostic

Après création de trois sociétés et rechargement par `HoldingCodec`, le moteur du build 209 a renvoyé `too_many_deals` dans les quatre cas ci-dessous. Le texte de `main.gd` affirmait systématiquement que le joueur avait trop de contrats actifs. Le filtre pouvait en outre rendre les demandes invisibles. Le témoin à zéro des deux côtés fonctionnait. Ces constats expliquent plusieurs voies de reproduction sans permettre de désigner celle d’un compte réel.

| Situation après rechargement | Décision EW-072 |
| --- | --- |
| A n’a aucun actif et a reçu une demande et envoyé l’autre | `deal_proposal_limit`, 0/5 et 2/2 |
| A n’a rien, B a deux demandes | `peer_proposal_limit` |
| A n’a rien, B a cinq actifs | `peer_active_limit` |
| A a une demande dupliquée à l’identique | Proposition autorisée pour la place restante |

Le quatrième motif de plafond, `deal_active_limit`, concerne les actifs du demandeur. Le partenaire ne transmet aucun de ses totaux. Les refus distinguent aussi fonds, place, énergie, stock, quantité, prix et partenaire. L’ancien code de refus reste lisible par le client.

La preuve de reproduction locale se trouve dans `../EW-072-validation/contrats/`. Le script `repro.gd` y conserve les identifiants de commande, l’horloge, les états privés synthétiques, les limites et le filtre retenu dans `avant2.log` et `apres.log`. Le parcours réel des filtres est vérifié séparément par le test d’interface.

## Règles et intégration

- `empire/core/game/deal_rules.gd` projette les identifiants locaux stables, sépare demandes reçues ou envoyées et actifs, écarte doublons, états terminaux, échéances dépassées et dossiers isolés. Les échéances explicites sont lues sur l’horloge de jeu. Aucun délai supplémentaire n’est imposé aux anciennes demandes sans date.
- `empire/data/sales.json` fournit 5 actifs et 2 demandes par société. Les deux valeurs sont réglables dans la section des durées de l’Économie via `economic_content.gd` et `server/admin-web/economics.js`. Les anciennes publications sans ces clés gardent les réglages du monde. Un zéro publié est conservé. Un chargement invalide produit un refus technique.
- `local_authority.gd` et `world_host.gd` partagent le calcul. La proposition vérifie les deux plafonds des deux sociétés. L’acceptation vérifie les deux limites actives et les ressources des deux parties. Le moteur contrôle les liens réciproques, rôles, termes, quantités et bilans. Le premier transfert est immédiat. Les livraisons suivantes restent pilotées par leur échéance. L’énergie du vendeur est tracée dans la livraison et Finance. Le produit énergie est exclu des contrats.
- Le serveur conserve la transaction PostgreSQL, son verrou de monde, l’ordre croissant des sociétés, les versions et le résultat par clé de commande. Les deux états privés sont diffusés après validation. Les champs additionnels `society.deal_limits` et `deal_quota` transportent les limites du monde et les compteurs du seul demandeur. Une réponse rejouée ou refusée relance la synchronisation.
- `market_contracts.gd` et `main.gd` affichent les compteurs indépendants des filtres. Un appui enlève le filtre de partenaire et ouvre la bonne liste. Le formulaire reste disponible pendant un refus et après un retrait via « Reprendre la proposition ». Une demande acceptée entre-temps ne peut pas être résiliée par la confirmation de retrait devenue obsolète.

## Migration et retour arrière

La structure supplémentaire tient dans les JSON du jeu. Aucune migration DDL pour les contrats. Une sauvegarde solo avec des doublons stricts est copiée et vérifiée avant réécriture, avec le suffixe `.pre-ew072-contracts` si cette correction intervient seule. Une commande solo validée conserve son reçu, y compris après redémarrage. Pour revenir en arrière sur une copie de test, fermer le jeu et restaurer cette copie uniquement avant toute nouvelle partie ou écriture.

La réparation en ligne est une **opération de maintenance explicite**. Elle n’est pas déclenchée par le simple démarrage du serveur. L’outil versionné `EW-072/contracts/1` utilise `DIRECT_URL` et `WORLD_ID` fournis par l’environnement. Toute répétition hors de la recette exige d’abord une sauvegarde cohérente complète et l’arrêt des écritures. Utiliser un répertoire privé hors dépôt, des chemins absolus et un nom de sauvegarde neuf à chaque opération. Depuis `server/`, après avoir fixé localement les chemins `$copie` et `$retour` dans PowerShell, exécuter dans cet ordre sur une base de test isolée.

```powershell
node scripts/ew072-contracts.js
node scripts/ew072-contracts.js --apply "--backup=$copie"
node scripts/ew072-contracts.js
```

Le premier rapport est en lecture seule. La réparation verrouille les sociétés dans l’ordre des identifiants, écrit et relit le fichier privé avant toute mutation. Elle retire les copies strictement identiques, répare les compteurs d’identifiants, restitue un miroir de proposition sans livraison si sa référence est libre et univoque, reprend une fin attestée lorsque les deux comptes concordent et traite les expirations. Une contradiction de termes, un bilan non symétrique ou un actif sans miroir est isolé avec le champ `review`. Le dossier reste conservé pour examen, sans livraison automatique. Vérifier `review` manuellement et le rapprocher des reçus et des écritures Finance. La seconde simulation doit avoir `changed` vide. Ni le solde, ni le stock, ni les droits, ni le journal ne sont réécrits.

Pour annuler la correction immédiatement, monde encore arrêté, contrôler d’abord la simulation.

```powershell
node scripts/ew072-contracts.js "--restore=$copie"
node scripts/ew072-contracts.js "--restore=$copie" --apply "--backup=$retour"
```

Toute nouvelle version d’une société concernée interdit la restauration automatique. Dans ce cas, comparer les documents sur une copie séparée, conserver les opérations postérieures et réconcilier avant toute reprise. Lors d’une future installation autorisée, vérifier ensemble moteur Godot et passerelle, puis le client, avant réouverture. Un ancien serveur continue à produire le motif générique et ne sait pas retirer une proposition.

## Recette

Les chemins de preuve ci-dessous sont relatifs au dossier local `../EW-072-validation/contrats/`. Les captures réelles de fenêtre ont été prises en 640 × 300, 844 × 390 et 1366 × 768. Les deux premiers formats utilisent la simulation tactile PC. Aucun téléphone physique n’a servi à cette vérification.

| Cas | Résultat et preuve |
| --- | --- |
| C01 | Validé. Une proposition de chaque côté après rechargement et deux mises à jour privées WebSocket. |
| C02 | Validé. Zéro actif, deux demandes dont une entrée et une sortie. Filtre de partenaire levé, retrait et récupération de la saisie. Voir `844x390/02-refus.png` et `640x300/03-demandes.png`. |
| C03 | Validé. Refus partenaire distincts et absence de données de quota privé. |
| C04 | Validé. Cinq actifs, fin d’un contrat et nouvelle place immédiatement disponible. |
| C05 | Validé. Expiration en cours d’heure des deux côtés, doublon, réouverture, états terminaux et divergence bloquée. Audit SQL à blanc, double exécution, restauration et refus d’une restauration périmée. |
| C06 | Validé. Acceptation à deux demandes, première livraison unique, puis un transfert à 24 et à 48 heures. |
| C07 | Validé. Livraison ponctuelle puis hebdomadaire, échec de sauvegarde solo et panne injectée avant le commit PostgreSQL. Rejeu du reçu, deux écritures opposées de 665 centimes et sept unités côté acheteur, puis redémarrage. |
| C08 | Validé. Chaque manque de ressource renvoie son propre motif, sans activation ni transfert. Les deux limites actives sont contrôlées à nouveau à l’acceptation. |
| C09 | Validé. Deux requêtes concurrentes sur une seule place et rejeu du gagnant. |
| C10 | Validé. La console de test publie 3/0, le moteur redémarre, puis une publication à 3/1 autorise une demande. L’interface change aussi de compteurs sous filtre. Voir `1366x768/04-plafonds.png`. |

Commandes locales avec `APPDATA` de test et exécutable Godot 4.7.2. La version graphique utilise aussi `--resolution` et `-- --capture-dir` avec une destination distincte pour chaque taille.

```powershell
godot --headless --path . --script res://empire/tests/run_contracts_ew072_tests.gd
godot --headless --path . --script res://empire/tests/run_contracts_ew072_ui_tests.gd
godot --headless --path . --script res://empire/tests/run_multi_tests.gd
godot --headless --path . --script res://empire/tests/run_tests.gd
godot --headless --path . --script res://empire/tests/run_ranking_profiles_tests.gd
Set-Location server
node --test --test-concurrency=1 --test-timeout=180000 --test-force-exit test/ew072_contracts.test.js test/bilateral_contracts.test.js test/blocks.test.js test/ranking.test.js
```

Résultats Godot dans les fichiers de même nom en `.log` avec 90 contrôles dédiés, 215 multijoueurs et 2 087 généraux réussis. L’interface dédiée et le profil de classement ont signalé zéro échec. La recette injecte intentionnellement une destination de sauvegarde impossible. L’environnement Windows a aussi signalé un magasin de certificats inaccessible en isolation et des avertissements de fermeture de ressources Godot. Les essais réseau utilisent uniquement la boucle locale.

Le groupe Node a validé six tests sur six, sans test ignoré. Le journal complet est `recette-complete.log`. Les fichiers `run_contracts_ew072_tests.log` et `run_contracts_ew072_ui_tests.log` consignent les deux scénarios Godot dédiés. La vue de référence non modifiée se trouve dans `../EW-072-validation/avant/<format>/contracts.png`.
