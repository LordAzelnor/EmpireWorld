# EW-025 · Bandeau compact et monnaies

Le bandeau bleu nuit regroupe le profil, les ressources et les actions sur une seule ligne. La pièce argentée indique les ducats et la pièce à l’aigle indique les Jetons d’Empire. Le compteur premium et le bouton Boutique de la carte ouvrent la même fiche de solde.

## Captures du client Godot

- [Carte et bandeau sur ordinateur, 1 859 × 846](bandeau-1859x846.png)
- [Carte et bandeau en paysage, 740 × 360](bandeau-740x360.png)
- [Pseudo long et grands soldes en paysage, 568 × 320](grands-soldes-568x320.png)

Les images proviennent du jeu exécuté sous Windows avec Godot 4.7.2. Les données de la société de test permettent de comparer un solde premium nul avec un solde de 123 456 789 jetons, ainsi qu’une trésorerie de 1 234 567 890,12 ducats.

## Vérifications

| Suite | Résultat et couverture |
| --- | --- |
| `run_tests.gd` | 2 071 vérifications réussies. Format français, calculs en centimes, ancienne sauvegarde solo avec trésorerie intacte et zéro jeton, puis rechargement d’un solde de 73 jetons depuis le disque. |
| `run_multi_tests.gd` | 154 vérifications réussies. Les soldes privés des sociétés sont distincts et survivent à la conversion du format de stockage. |
| `run_ui_tests.gd` | 488 vérifications réussies. Recherche, notifications, Boutique, marché et parcours mobile de vente, y compris le retour à la vue des flux. |
| `run_status_bar_tests.gd` | Rendus à 568 × 320, 640 × 360, 740 × 360, 844 × 390 et 1 859 × 846. Bandeau sur une ligne, grandes sommes lisibles, cibles des boutons du bandeau d’au moins 44 unités, filtre centré, ouverture de la recherche sans déplacement, changements de solde confirmés et énergie rafraîchie au tick. Vérification supplémentaire avec une densité Android simulée de 480 dpi. |
| `run_parcel_mobile_tests.gd` | Parcours des parcelles et raccourcis du HUD à 740 × 360, zéro échec. |
| `node --test test/recovery.test.js` | 2 scénarios réussis avec PostgreSQL. Après le redémarrage du service et du serveur de jeu, le compte crédité récupère ses 37 jetons à la reconnexion WebSocket. Un ancien compte sans ce champ retrouve zéro. Le test vérifie aussi le débit et le crédit en ducats. |

## Fichiers du dépôt concernés

| Rôle | Chemins relatifs à la racine du dépôt |
| --- | --- |
| Bandeau, recherche et Boutique | `main.gd`, `empire/ui/hud.gd`, `empire/ui/search_bar.gd` |
| Textes monétaires et formulaires | `empire/core/util/money.gd`, `empire/data/world.json`, `empire/ui/order_dialog.gd`, `empire/ui/product_sheet.gd` |
| État privé et synchronisation | `empire/core/game/game_state.gd`, `empire/net/authority/remote_authority.gd` |
| Pièces du kit | `empire/atlas/monnaies/ducat.png`, `empire/atlas/monnaies/jeton_empire.png` et leurs fichiers `.import` |
| Tests | `empire/tests/run_tests.gd`, `empire/tests/run_multi_tests.gd`, `empire/tests/run_ui_tests.gd`, `empire/tests/run_status_bar_tests.gd` et son `.uid`, `server/test/recovery.test.js` |
