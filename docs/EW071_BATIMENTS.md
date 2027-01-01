# EW-071 · Démolition et remplacement

## Parcours et règles

Dans le bourg, toucher le bâtiment ou son étiquette et descendre au pied de la fiche. Le premier appui sur **Démolir** ne fait que calculer un devis. Fermer, revenir ou annuler ne commande rien. Après confirmation, attendre le reçu avant de proposer **Construire ici**. Le second devis appartient au parcours normal de travaux et reste facultatif. En visite et sur une parcelle en vente, la commande est absente.

- `demolition.gd` projette le retrait de l'instance et les affectations sur une copie. Les capacités et bonus sont lus par les fonctions habituelles de stockage, de production et d'énergie. Seule la cible doit être à l'arrêt. Un retour réservé au marché, en rayon ou dans les intrants d'une ligne compte dans le stockage. Un contrat actif ne peut perdre la capacité nécessaire à une livraison. Aucun ordre, contrat ni vente n'est annulé.
- `investment.gd` conserve le débit net par niveau, y compris pendant un chantier. Seuls les niveaux achevés entrent dans le montant. Le taux de **Administration → Économie → Parcelles et travaux** vaut initialement 50 % et accepte les entiers de 0 à 100. Le remboursement en centimes est la partie entière du produit du total par le taux divisé par 100. L'empreinte inclut la révision du bloc Économie. Une publication de ce bloc, même si le taux revient à sa valeur précédente, impose un nouveau devis.
- `LocalAuthority` reconstruit le devis, compare la commande, prépare la trésorerie et le reçu, écrit la sauvegarde, puis publie les changements. La passerelle contrôle aussi le titre, la révision et le reçu dans la transaction PostgreSQL. `RemoteAuthority` redemande le même résultat en cas de perte de réponse. Les investissements restent privés. Aux enchères, le bénéficiaire reçoit les mêmes dépenses avec de nouvelles identités, sans ajout du prix d'achat.
- Une démolition incrémente la version de parcelle et marque la dalle comme exigeant un devis de travaux, même sans intrants. L'XP de chantier et la progression des missions sont acquises une fois par société, parcelle et niveau de site d'activité, quel que soit le type reconstruit. Pour les services uniques, la clé est le type du service sur la parcelle. Un nouveau niveau reste récompensé. Le reliquat de cycle de production est reporté et la réserve d'énergie déjà initialisée ne se remplit pas à la reconstruction.

## Correctif du build 208 · plafond d’énergie

Le dépassement du futur plafond ne bloque plus la démolition. Le devis indique la perte définitive du surplus avant confirmation. Par exemple, avec une réserve à 240 et un futur plafond à 100, il restera 100. Avec 75 en réserve, il restera 75. Si le dernier bâtiment disparaît, le plafond passe à zéro. Reconstruire ne remplit pas la réserve. Un bâtiment de service qui ne modifie pas le plafond ne consomme aucune énergie.

Le calcul du remboursement en Ducats ne change pas. Le moteur inscrit la perte éventuelle en millièmes dans le devis, l’événement et le reçu Finance. Un changement du surplus invalide le devis. L’annulation et les erreurs de sauvegarde ou de transaction ne prélèvent rien. Les autres contrôles restent en vigueur, notamment pour le stockage et les contrats.

Aucune nouvelle migration. Après la mise à jour du serveur, recharger le client Web ou installer l’APK 208 sur la version 207. Le client 207 bloque localement avant d’envoyer la commande quand la réserve dépasse le futur plafond. Un retour à la version 207 ne rétablit pas l’énergie perdue lors des démolitions déjà confirmées.

## Migration et retour arrière

L'évolution est additive. Le fichier solo conserve sa version générale 6 et reçoit `investment_schema: 1`. Avant réécriture, le jeu vérifie une copie de sécurité par empreinte. Le suffixe est `.pre-ew071` pour une sauvegarde EW-070, ou celui de la migration antérieure si elle doit aussi être effectuée. Les sauvegardes déjà migrées gardent leurs propres montants.

En ligne, appliquer `0031_remboursement_demolition` avant de lancer les nouveaux services. Elle autorise une écriture nulle uniquement avec le motif de démolition et une identité d'instance. À la première lecture, les sociétés concernées sont enrichies dans `holdings.extra` sous contrôle des versions et verrou du monde. Les anciens reçus et le journal existant servent de justificatifs sans être réinsérés. L'écriture n'ajoute ni monnaie ni progression.

Les dépenses absentes ou ambiguës sont estimées une fois à partir du barème figé du build 205 dans `investment_ew070.json`. La construction d'activité utilise son coût de base. Les travaux de service et améliorations utilisent le coefficient minimal autorisé de 10 %. Les améliorations d'activité appliquent en plus la meilleure remise manager du catalogue historique, soit 15 %. Un niveau offert identifié compte pour zéro. Un niveau sans référence est signalé, exclu et tracé au reçu.

Pour une future mise en service, sauvegarder ensemble base, fichiers solo et version applicative avant migration et contrôler la restauration hors ligne. Pour revenir en arrière avant la réouverture, arrêter les écritures, restaurer sur une copie la version précédente et la sauvegarde correspondante, vérifier les soldes et les titres puis basculer. Après des opérations réelles, conserver le journal et les reçus. Corriger en avant ou réconcilier les opérations postérieures avant toute restauration. Un ancien serveur réécrirait les données privées sans registre. Ne pas rétablir l'ancienne contrainte SQL si des reçus nuls existent.

## Recette reproductible

Utiliser Godot 4.7.2 avec un profil de test séparé, puis Node 24 et le PostgreSQL éphémère des tests du dépôt.

```sh
godot --headless --path . --script res://empire/tests/run_demolition_tests.gd
godot --headless --path . --script res://empire/tests/run_multi_tests.gd
godot --rendering-method gl_compatibility --resolution 740x360 --path . --script res://empire/tests/run_demolition_ui_tests.gd -- --viewport 740x360 --capture-dir <dossier>
cd server
node --test --test-concurrency=1 --test-force-exit test/demolition.test.js
```

Répéter le rendu à 844 × 390, 1366 × 768 et 1920 × 1080. Les contrôles couvrent les annulations, le devis périmé, les doublons, les employés et retours de formation, deux bâtiments identiques, les services, les enchères, la reconstruction, les limites, la migration relue deux fois et les pannes de sauvegarde. Les scénarios serveur créent leurs propres comptes et testent le registre historique, les visites WebSocket, la réservation concurrente, le redémarrage et la reprise.

## Résultats locaux

Le contrôle de la commande comporte 180 vérifications réussies depuis le correctif du build 208. Lors de la recette initiale du build 207, les tests de parcours sont passés sur Windows dans les quatre formats et dans une APK de recette sur Android 14 émulé à 740 × 360 et 844 × 390. Les captures utilisent une société de test. L'APK utilise une scène de recette temporaire, le moteur de compatibilité et le GPU du PC. Aucun téléphone physique testé. La première tentative sous Vulkan s'est arrêtée et le rendu logiciel de l'émulateur a produit des captures vides. Les réglages du projet distribué sont restés intacts.

Sous Node 24 et PostgreSQL isolé, les trois cas de `demolition.test.js` et les treize cas de `admin_energy.test.js`, `client.test.js`, `concurrency.test.js`, `parcel_auction.test.js` et `parcel_progression.test.js` ont réussi. La reprise a aussi été rejouée avec arrêt et relance du serveur Node et de Godot. La publication administrative est testée par l'API. La migration 0031 n'a été appliquée qu'aux bases de test.
