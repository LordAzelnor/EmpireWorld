# EW-072 F · Remplacement, tchat, carte, stock et personnel

Recette locale sur la base EW-071 ADD-01 `6ff371c`. Godot 4.7.2 pour Windows, Node 24.24.0 et PostgreSQL temporaire du dépôt. Le dossier de preuves extérieur au dépôt est `../EW-072-validation`. Les comptes, le temps avancé, les sauvegardes et les tests de panne appartiennent aux fixtures locales.

## Démolir ou remplacer

Depuis le pied de la fiche du bourg, « Démolir » conserve le parcours EW-071. « Remplacer… » permet de choisir une activité ou un service de même catégorie. « Démolir seul… » ramène au devis initial. Depuis Énergie, une parcelle pleine propose le même devis sur chacun des sites occupés, ou « Voir la centrale » si elle existe. Les boutons restent fixes quand le contenu doit défiler.

Le champ optionnel `replacement` de `DemolishBuilding` porte une référence du catalogue. Le client et le serveur utilisent `empire/core/game/demolition.gd` et le devis normal de `work_materials.gd`. Le montant vient de l’autorité. L’empreinte couvre l’instance retirée, les employés libérés, le coût réel et les matériaux du chantier, les soldes, le taux et toute perte annoncée. Une modification nécessite une nouvelle confirmation. Les anciennes règles d’identification et d’estimation des investissements restent applicables.

`local_authority.gd` construit un état temporaire après démolition, abaisse le plafond intermédiaire, borne le solaire et les fractions puis lance la construction ordinaire. Le jeu valide en une fois l’état, le débit net ou le crédit net, l’unique écriture Finance et le reçu. `server/src/world.js` vérifie le format de la demande. `server/src/persist.js` vérifie sous verrou le titre, l’ancien et le nouveau bâtiment, le taux et l’écriture. L’interface de devis et le reçu se trouvent dans `demolition_order.gd` et `finance_journal.gd`.

| Cas | Résultat observé |
|---|---|
| D01 | Verger de niveau 2, 2 200 + 2 640, taux de 50 %. Remboursement de 2 420, chantier de 1 500, gain de 920. Une transaction, même case, nouvel identifiant, employé libéré. Un entrepôt peut aussi laisser place à un chantier de gestion. |
| D02 | Réserve 240 dont 157 solaires. Perte annoncée 140 dont 57 solaires. Réserve finale 100 dont 100 solaires pour un plafond remonté à 200. Sans écrêtage les fractions en attente sont conservées. |
| D03 | Annulation, variation de la perte annoncée d’un millième, changement d’instance, nouveau tarif ou besoin en matériau, commande active, échec disque et échec SQL n’appliquent aucune démolition partielle. Deux requêtes concurrentes produisent un seul succès. Rejeu du reçu après redémarrage sans nouvel effet. |
| D04 | Démolition simple puis reconstruction testées. Refus de la mauvaise catégorie, des fonds insuffisants, d’une case verrouillée et d’un second solaire. Une parcelle pleine accepte la centrale pour 3 200 ducats, y compris via le lien Énergie. |

La recette serveur a révélé que quelques millièmes acquis avant la publication d’un changement de vitesse peuvent être versés à l’échéance suivante. Le contrôle EW-071 compare désormais la perte exacte du devis et le solde réel au minimum de l’ancien solde et du nouveau plafond. Il vérifie encore l’absence de remplissage à la reconstruction.

## Corrections de parcours

| Cas | Cause et contrôle |
|---|---|
| U01 | La réduction du tiroir conservait l’ancien défilement. Le dernier message finissait sous la saisie. En privé il restait 22 px de lecture sur 844 × 390 pour la zone de clavier simulée. Le suivi du clavier et la réduction des bandeaux réservent maintenant 74 px aux deux canaux. Le texte utile mesure 345 px sur 361. Vérification des URL longues, brouillons, mentions, retour, mouvement réduit et de la course aller et retour. |
| U02 | Les cadeaux repoussaient le filtre et le voile du tchat interceptait le filtre. Avec les trois raccourcis, le filtre passait à x = 738 sur 844 × 390. Il reste à x = 794, mesure 44 × 44 et finit à 6 px du bord sans découpe. Les raccourcis libèrent son espace. La détection tient compte du tiroir et de sa languette. Les deux sens d’ouverture restaurent les critères et le panneau précédent sans rouvrir celui que le joueur a fermé. Les gestes laissent la carte immobile. |
| U03 | Le masque de sélection omettait des îlots. Le balayage avant correction donnait 4 168 bons rattachements sur 4 200 et le seuil antérieur de 97 % laissait passer le défaut. La cellule exacte du masque contenant un point canonique ou affiché est désormais complétée par son rattachement. 4 200 sur 4 200 après correction. Ibiza 1123 et Campbell Bay 4986 passent aux deux limites du zoom. Trois points de pleine mer dont deux de part et d’autre de l’antiméridien restent sans sélection. Aucun changement de propriété ni de règle d’achat. |
| U04 | Un produit entièrement réservé disparaissait. Les quantités libres et réservées sont distinguées, y compris à zéro libre. Une annulation restaure la quantité initiale. À faible largeur la recherche et la valeur disposent de lignes dédiées. Le bouton Personnel de Production ouvre l’équipe de la ligne. Le salaire impayé bloque l’affectation avec un motif, un employé libre est affecté et ramène à sa ligne. Les frais du marché sont traités avec le lot énergie. |

À 640 × 300, le bouton du serveur peut se placer à côté du tchat. La fiche du terrain s’ouvre du côté dégagé et le marqueur « À toi » passe devant le contour de sélection. Les corrections restent localisées dans `hud.gd`, `parcel_filter.gd`, `missions_dock.gd`, `chat_dock.gd`, `chat_thread.gd`, `globe_view.gd`, `world_map_view.gd`, les fiches Stocks, Production et Équipe et leur raccordement dans `main.gd` et `parcel_view.gd`.

## Rejouer la recette

Utiliser un APPDATA temporaire et un projet déjà importé. Ouvrir PowerShell à la racine avec Godot 4.7.2 dans le chemin de recherche. Pour les tests du serveur, GODOT_BIN doit désigner l’exécutable Godot.

```powershell
$env:APPDATA = Join-Path $env:TEMP 'ew072-parcours'
foreach ($suite in 'demolition','demolition_ui','global_stock','globe','map_bounds','mobile_edges','session_chat','management_layout') {
    godot --headless --path . --script "res://empire/tests/run_${suite}_tests.gd" -- --viewport 844x390
}
Set-Location server
node --test --test-concurrency=1 --test-timeout=180000 --test-force-exit test/demolition.test.js
```

Pour les captures, utiliser `--rendering-method gl_compatibility --resolution 844x390` à la place du mode sans affichage. Ajouter `--capture-dir` et un chemin de sortie après `--` pour les scripts d’interface.

- Démolition solo, 233 contrôles réussis dans `parcours/run5-demolition.log`. Les avertissements d’écriture dans des dossiers fictifs sont attendus.
- Node et PostgreSQL, 4 tests réussis dans `parcours/serveur4.log` puis le cinquième avec `--test-name-pattern=centrale` dans `parcours/serveur5.log`. Le test supplémentaire couvre un remplacement solaire, un remplacement de service et la conservation des deux écritures après redémarrage.
- La suite de gestion EW-032 et la fiche d’affectation en Production passent à 844 × 390 dans `parcours/run9-management_layout.log` et `parcours/run9-demolition_ui.log`.
- Globe et limites, aucun échec. Comparer `parcours/avant-globe.log` à `parcours/run3-globe.log`. Les traces de cadrage sont dans `parcours/run3-map_bounds.log`.
- Démolition, tchat et stock, captures Godot en 640 × 300, 740 × 360, 844 × 390 et 1 366 × 768. Aucun échec des suites graphiques. Tchat sur 21 vues et 67 mesures par format, y compris 1 920 × 1 080 en mode sans affichage.
- Les mesures complémentaires de `parcours/edges.gd` couvrent aussi 640 × 320, 720 × 350, 865 × 352 et 864 × 742. Journaux `avant-*`, `apres2-*`, `apres3-*` et `apres4-*`. Le contrôle du clavier très court en privé sur PC a été corrigé puis rejoué sur les deux formats PC. `parcours/run6-mobile_edges.log` vérifie poinçons gauche et droit, absence de découpe, ouverture des deux panneaux, gestes et changement de surface Fold en 2 376 × 968 puis 2 160 × 1 856.
- Les avertissements de magasin de certificats Windows en mode isolé et d’ancrage du HUD ne bloquent pas les assertions. Les formats mobiles, gestes tactiles, claviers virtuels et découpes de ce lot sont simulés sur PC. Aucun téléphone physique utilisé ici.

## Preuves et compatibilité

Comparer les PNG de même nom sous `avant/<format>` et `apres/<format>`. Dans `parcours/<format>`, regarder `demolition_ui/06-choix-avant-demolition.png`, `07-bilan-net.png`, `08-remplacement-direct.png`, `09-personnel.png`, les captures solaires 10 à 12 en 844 × 390 et `global_stock/07b-reserve.png`. Les séquences d’ouverture et fermeture du général et du privé sont dans `session_chat`. La vidéo `parcours/tchat-844x390-ralenti.mp4` assemble les cinq positions capturées par canal au ralenti. Elle ne mesure pas la fréquence de rendu.

Aucune migration SQL propre au lot F. Le nouveau champ est facultatif. Les détails de reçu utilisent les structures existantes. Les champs et migrations énergétiques relèvent du lot énergie. Mettre à niveau l’autorité Godot et la passerelle ensemble avant d’activer les nouveaux clients. Pour revenir sur F, retirer l’accès aux nouveaux devis, laisser les commandes en cours finir puis rétablir les versions compatibles du client, de l’autorité et de la passerelle. Conserver instantanés, investissements des nouveaux bâtiments, écritures Finance et identifiants des commandes déjà exécutées. Ne pas rejouer une démolition pour annuler un remplacement. Aucun déploiement réalisé.
