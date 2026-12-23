# EW-066 · Horloge du monde et reprise

Cette procédure prépare une migration. Aucune opération sur le monde actif n’est incluse dans les tests.

## Cadence

Une heure vaut 3 600 000 ms, un jour 24 heures et une semaine 168 heures. Le solo utilise `time_scale=1`. Les passerelles de jeu utilisent `TICK_MS=3600000`. Les horloges accélérées restent disponibles dans les tests isolés de la passerelle. La migration SQL 0023 ajoute une colonne nullable. Elle n’active aucune bascule de rythme.

Chaque société conserve son heure entière, sa fraction `phase_ms` et les reliquats de travail par ligne. La file conserve la recette d’origine. Un chantier en cours conserve ses durées totale et restante. `cycle_minutes` règle la durée indépendamment des heures nominales servant au calcul de l’énergie. Les durées des travaux figurent dans Production, par type et par niveau. Les autres intervalles économiques figurent dans Durées.

La passerelle mémorise le premier réveil de chaque société. Un contrôle de l’horloge sans échéance ne sollicite ni Godot ni PostgreSQL. Aux frontières du calendrier ou d’un événement global, le serveur traite le monde. Entre ces frontières, il traite les seules sociétés concernées, leurs partenaires éventuels et les données de la commande. Le serveur découpe le rattrapage aux mêmes échéances, même si plusieurs unités tombent dans un seul réveil. Les modifications et les échéances SQL partagent la transaction habituelle du monde. Une coupure après validation SQL se résout par relecture du dernier état validé.

Les contrats livrent à l’acceptation, puis 24 h ou 7 jours plus tard par défaut. Un échec conserve la règle de report. Une annonce standard réserve son lot 72 h. Le calendrier du monde détermine minuit, les paies et les recrutements. Le calendrier civil des récompenses et les dates UTC des sessions, du journal et des publications administratives restent indépendants. Les enchères gardent leur durée réelle et leurs prolongations.

## Préparer une nouvelle mise en service

1. Tester sur une restauration isolée avec la même version du monde et du schéma. Relever `id, code, epoch_ms, tick_ms, last_tick` de la ligne concernée dans `worlds`. Vérifier l’identité de la cible et l’état des autres migrations, dont les séquestres. Utiliser Node 24.
2. En fenêtre de maintenance autorisée uniquement, verrouiller l’accès des joueurs, des tâches administratives et des autres processus d’écriture. Suspendre les mises à jour automatiques pendant cette opération. Garder l’ancien moteur et la passerelle jusqu’au rattrapage sous l’ancien rythme.
3. Effectuer un premier `pg_dump -Fc` sur connexion directe, vers un fichier privé inédit. Vérifier `pg_restore --list` et une restauration intégrale sur une base isolée vide avec `pg_restore --exit-on-error --single-transaction`. Conserver le dump et les versions précédentes des exécutables, des variables et du contenu publié.
4. Laisser finir le rattrapage de l’ancien serveur. Arrêter la passerelle et le moteur, consigner immédiatement la coupure en UTC avec la précision de la milliseconde. La condition requise est `floor((coupure − epoch_ms) / tick_ms) = last_tick`. Si un tick manque, reprendre le rattrapage avec l’ancienne version, arrêt des autres écritures maintenu, et fixer une nouvelle coupure. Vérifier les dates des enchères et attendre leur règlement avant coupure si nécessaire.
5. Sauvegarder à nouveau la base arrêtée et vérifier la restauration de cette sauvegarde de coupure. Établir le relevé des soldes, des quantités, des engagements et des échéances à comparer après opération. Appliquer les migrations de schéma par le mécanisme habituel jusqu’à 0023, sans lancer la nouvelle passerelle.
6. Depuis `server/`, fournir `DIRECT_URL`, `WORLD_ID` et `WORLD_CODE` par le gestionnaire de secrets local. Ne transmettre aucune URL sensible en argument. Lancer `node scripts/ew066-clock.js "$COUPURE_UTC" --dry-run`. Le rapport donne l’ancienne cadence, le compteur, la fraction, l’ancrage, les nombres de promesses traitées et les blocages par société. Un code de sortie 2 interdit la bascule. Analyser toute échéance absente, incohérente ou déjà passée. Ne corriger aucune date arbitrairement.
7. Si la restauration est vérifiée et le rapport conforme, lancer `node scripts/ew066-clock.js "$COUPURE_UTC" --apply-after-backup` avec exactement la même coupure. Les tables de temps sont verrouillées pendant une seule transaction. Les blocages interdisent toute application partielle. Avant validation, une interruption provoque le rollback PostgreSQL. Après validation, relancer la même commande retourne `alreadyReal` sans modifier les données.
8. Régler `TICK_MS=3600000` dans le fichier persistant de la passerelle, conserver l’identité du monde, puis redémarrer les versions compatibles sous maintenance. Comparer les relevés, les échéances et la première progression observée. Contrôler un second redémarrage, l’activation de l’administration liée à l’époque de naissance et le client avant réouverture. Rétablir les mises à jour automatiques.

## Calcul de l’ancrage

Soient `T` le dernier tick, `P` sa durée antérieure et `C` la coupure en ms UTC. Avec `E = epoch_ms`, on pose `r = C − E − T × P`. La nouvelle phase vaut `floor(r × 3600000 / P)`. L’origine de simulation devient `clock_epoch_ms = C − T × 3600000 − phase`. L’identité `epoch_ms` ne change jamais. Une promesse exprimée en ticks anciens conserve sa date absolue `E + tick_promis × P`. Une enchère exprimée en millisecondes change uniquement d’origine. Les lots déjà engagés gardent leurs anciennes frontières jusqu’à leur terme. Les ordres suivants et les récurrences suivantes utilisent la cadence actuelle. Une ancienne production sans limite (`left = -1`) n’a pas de terme promis : elle est conservée, prend la cadence actuelle et figure dans `unlimited`. Un ordre sans personnel ou sans matières reste sujet à ces contraintes.

En solo, le dernier état enregistré fait office de coupure. Les anciennes sauvegardes ne stockaient pas la fraction d’heure. La reprise utilise donc le dernier tick entier fiable et préserve la sauvegarde originale avant conversion. Le rattrapage applique le plafond d’absence configuré, y compris si aucun résumé n’est affiché.

## Restauration

Maintenir la maintenance et arrêter tous les écrivains. Restaurer la sauvegarde vérifiée de coupure dans une base de restauration vide, conserver la base issue de la migration pour diagnostic. Contrôler le compteur, les sociétés, les engagements et les soldes. Revenir aux anciennes versions et à leur configuration de cadence, pointer les connexions vers la restauration validée et vérifier l’ancien rattrapage avant réouverture. Ne jamais inverser uniquement `tick_ms`. Si des écritures publiques ont eu lieu depuis la réouverture, les réconcilier avant toute restauration pour éviter une perte de progression.

## Tests locaux

- `godot --headless --path . --script res://empire/tests/run_realtime_tests.gd` contrôle les durées, les passages calendaires, les Jetons et la reprise.
- Depuis `server/` avec `GODOT_BIN` configuré, `node --test --test-concurrency=1 --test-force-exit test/realtime.test.js` utilise PostgreSQL temporaire, la passerelle et Godot. Le scénario historique utilise des données de test générées à l’ancienne cadence, avec panne avant validation et reprise complète. Le scénario neuf vérifie le réveil autonome sous-horaire et la persistance.
