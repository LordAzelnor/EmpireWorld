# EW-066 · Devis de travaux et récompenses

## Parcours et portée

Dans **Production → Besoins des bâtiments**, choisir le bâtiment ou service, l’action puis le niveau visé. Le coût en Ducats vient d’Économie. Les produits et la durée sont distincts des intrants et de la durée d’une recette. « Ducats seuls » vide les besoins du brouillon. Une publication validée concerne les nouveaux travaux. Les montants, bonus de série et conditions du calendrier quotidien restent inchangés.

Le joueur ouvre le devis depuis un emplacement, un bâtiment ou un service. L’amélioration de la parcelle garde son parcours propre en Ducats.

1. Le devis distingue le stock disponible, sa valeur au cours du jeu et les dépenses effectives. Les produits mis en vente ne font plus partie du stock utilisable.
2. « Acheter les matériaux manquants » demande à l’autorité un devis portant sur les seuls déficits. Les annonces propres et expirées sont exclues. Les frais sont arrondis par annonce selon les règles du marché.
3. « Confirmer l’achat » valide l’ensemble du panier. En cas d’offre, de place ou de solde insuffisants, aucune dépense partielle n’est engagée. Les achats confirmés vont au stock commun, même si le joueur quitte l’écran.
4. La confirmation des travaux est une seconde commande. La disponibilité, le niveau, la propriété, la révision, le coût et les ressources sont contrôlés de nouveau. La consommation et la création du chantier sont enregistrées ensemble.

Le client transmet des empreintes. L’autorité recalcule elle-même la sélection et les montants. En ligne, la commande, les soldes, les annonces, le stock, les fractions d’XP des vendeurs et les événements passent dans la même transaction. Une commande rejouée retourne son reçu. Hors ligne, la sauvegarde et le reçu sont écrits ensemble. Une commande ancienne sans devis reste compatible si aucune personnalisation ne requiert de confirmation.

Dans **Récompenses quotidiennes**, sélectionner un jour composé pour lire le détail par groupe. Le calendrier affiche les rangs possibles des packs à partir des poids admis par le moteur. Seule la réclamation révèle les recrues tirées. Le bouton reste dans le pied de fenêtre.

## Migration 0022 et retour arrière

La migration `0022_chantiers_ventes` ajoute le vendeur et l’identifiant d’annonce à la clé primaire de `goods_settlements`. Une commande peut ainsi produire plusieurs règlements, y compris chez un même vendeur. L’unicité de la commande reste assurée par le registre des commandes. Les lignes existantes sont conservées.

Procédure pour une future intervention autorisée, depuis `server/`, écritures arrêtées et déploiement automatique suspendu. Vérifier la cible, la sauvegarde cohérente et sa restauration isolée avant toute migration. Répéter d’abord la procédure sur cette restauration. Utiliser les paramètres de connexion directe de l’environnement protégé. Le migrateur applique **toutes** les migrations en attente dans l’ordre. Contrôler leur liste et suivre séparément la procédure de l’horloge et des réservations avant la reprise.

```sh
node src/migrate.js
```

Avant la réouverture, vérifier les commandes et les soldes dans la copie isolée puis coordonner les versions client, Godot et passerelle. Éviter la publication de besoins avant la disponibilité du nouveau client.

Pour annuler **uniquement** 0022, utiliser `psql` sur la même base arrêtée, avec une connexion directe déjà configurée via le service PostgreSQL ou les variables `PG*`. Vérifier le nom de la base et la liste des migrations avant de continuer.

```sh
psql -X -v ON_ERROR_STOP=1 -c "SELECT current_database(), migration_name FROM _prisma_migrations WHERE rolled_back_at IS NULL ORDER BY migration_name"
psql -X -v ON_ERROR_STOP=1 -f prisma/migrations/0022_chantiers_ventes/rollback.sql
```

Le retour est transactionnel, relançable et marque la migration comme annulée. Après un premier règlement multiple, l’ancienne clé ne peut plus représenter les données. Le script refuse alors toute modification. Garder la clé étendue, les reçus et toutes les écritures. Corriger la version en place ou restaurer le point de sauvegarde sur une base séparée pour réconciliation. Ne jamais écraser des opérations intervenues depuis la sauvegarde. Un redémarrage avec le nouveau migrateur automatique réappliquerait la migration annulée.

## Vérifications reproductibles sur données de test

Utiliser une copie de projet importée avec Godot 4.7.2 et un profil utilisateur temporaire vide. Depuis la racine du jeu, exécuter les scripts suivants. Pour les captures, répéter le deuxième lancement à 844 × 390 et 1280 × 720 en changeant le dossier de sortie.

```sh
godot --headless --path . --script res://empire/tests/run_material_tests.gd
godot --path . --resolution 740x360 --script res://empire/tests/run_material_ui_tests.gd -- --capture-dir /tmp/ew066-740
```

Depuis `server/`, avec Node 24, `GODOT_BIN` et `GODOT_PROJECT` visant les binaires et la copie de recette, les tests créent leur propre PostgreSQL éphémère.

```sh
node --test --test-force-exit --test-concurrency=1 test/materials.test.js test/concurrency.test.js test/recette_foncier.test.js
```

Le scénario de boulangerie utilise exclusivement des règles de test. Il couvre 50 briques et 2 fenêtres manquantes, l’annulation après achat, une amélioration et un service. Le contrôle serveur vérifie notamment un conflit sur la dernière annonce, deux acheteurs concurrents, deux vendeurs, la reprise après redémarrage, les reliquats d’XP et le refus de revenir à l’ancienne clé après plusieurs règlements. Les scénarios graphiques utilisent des événements tactiles simulés en paysage et la souris sur PC.

## Résultats locaux des points 11 et 14

Sur la copie isolée du 21 décembre 2026, Godot 4.7.2 a validé 37 contrôles de matériaux et 527 contrôles d’interface généraux. La recette graphique du devis et du calendrier a réussi à 740 × 360, 844 × 390 et 1280 × 720, avec contrôle du double clic, de l’action fixe, des cinq groupes du cadeau et de la révélation des recrues après une seule attribution. Les suites graphiques EW-037 et EW-040 ont réussi à 740 × 360. Aucun appareil Android physique n’a été utilisé pour ces mesures.

Les six tests Node 24 des trois fichiers ci-dessus ont réussi avec PostgreSQL éphémère. Le test du chantier passe sous la nouvelle horloge et vérifie aussi le retour 0022 avant puis après les premières ventes groupées. L’environnement headless Windows signale une erreur de lecture du magasin de certificats. Les tests emploient uniquement les services locaux. Aucun serveur distant, compte réel ou équilibre économique actif n’a été touché.
