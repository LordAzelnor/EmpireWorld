# Réglages économiques du propriétaire · EW-066

Ouvrir la [console d’administration](ADMINISTRATION.md) et contrôler le monde et l’environnement affichés dans le bandeau. Les permissions **Économie**, **Recettes de production** et **Déblocages** restent séparées. La permission de production couvre aussi les besoins des bâtiments. Une modification de formulaire ou un brouillon privé ne change pas le monde.

## Régler les ventes

Dans **Économie → Joueurs et progression → XP gagnée sur les ventes**, saisir un nombre entier d’XP et le montant **brut cumulé** correspondant en Ducats. Le réglage initial donne 1 XP pour 10,00 D, soit 1 000 centimes. **Expérience requise** agit séparément sur les seuils de niveau.

Comparer la vente unique et les ventes fractionnées. L’exemple démarre à zéro XP fractionnaire. **Simuler une vente** permet aussi de choisir la quantité de blé et le nombre de versements. Avec 100 blés à 0,60 D et 1 % de commission, le vendeur encaisse 59,40 D et gagne 6 XP au taux initial, en une, deux ou dix ventes égales. Après publication, seuls les prochains encaissements éligibles utilisent le nouveau taux. Chaque entreprise conserve sa fraction déjà acquise.

## Choisir les durées

| Accès | Réglage et effet |
|---|---|
| **Production → Recettes** | Durée nominale du lot en minutes. L’aperçu calcule la durée effective de la prochaine commande avec les limites du moteur. Une modification de durée seule conserve le coût énergétique du lot. Si le plafond s’applique, le simulateur signale la durée allongée. |
| **Production → Besoins des bâtiments** | Durée en minutes par bâtiment de production, de vente ou de service, action et niveau cible. Choisir **Parcelle** pour l’amélioration du terrain. Une construction ordinaire instantanée accepte zéro minute. Les autres travaux exigent au moins une minute. |
| **Économie → Durées** | Intervalles des contrats, validité des annonces, durée maximale d’une commande et plafond hors connexion en heures, durée de formation en minutes. Le coefficient de production reste accessible dans ce groupe. |

À l’échelle réelle, une heure de jeu vaut une heure réelle. Les échéances des travaux engagés restent acquises. Vérifier la portée et l’effet indiqués pour chaque cadence avant publication. Le changement de cadence ne remplace pas la migration d’horloge du serveur.

## Comparer prix et marges

1. Dans **Économie → Prix et bâtiments**, sélectionner un produit et modifier son prix en Ducats par unité. Pour le blé, le lien renvoie à son réglage unique dans **Marché et commissions**. Sélectionner un bâtiment pour régler son coût initial en Ducats.
2. Choisir la recette à comparer. L’aperçu utilise les prix de référence et les recettes en vigueur. Examiner les autres recettes touchées par les prix modifiés. Le tarif d’une offre déjà publiée reste celui convenu.
3. Dans **Production → Recettes**, modifier les quantités, les intrants ou la durée. Basculer entre **Prix de référence** et **Cours actuels**. La comparaison par lot prend le rendement nominal. Les cours tiennent compte de la saturation de l’entreprise si un contexte d’entreprise a été choisi. La commande simulée affiche ses propres besoins et son énergie.
4. Lire séparément les valeurs de sortie et de matières, la marge par lot, par heure réelle et par point d’énergie. Le nombre de lots pour couvrir la construction arrondit au supérieur le coût initial en Ducats divisé par la marge positive. Cette estimation exclut salaires, commissions et matériaux ponctuels de chantier. Une marge nulle ou négative ne couvre pas ce coût.

## Régler les remboursements de démolition · EW-071

Dans **Économie → Parcelles et travaux → Remboursement de démolition**, saisir un pourcentage entier de 0 à 100. Le taux initial est de 50 %. Comparer le taux en vigueur et le projet, puis utiliser **Vérifier et publier**. Les mêmes permissions, validations et versions que pour les autres réglages économiques s’appliquent.

Le nouveau taux agit sur les prochaines démolitions, y compris pour les bâtiments déjà construits. Chaque publication économique actualise la version du devis. Les joueurs doivent relire et confirmer les devis encore ouverts. Une restauration depuis **Versions** crée également une nouvelle version. Une ancienne publication sans ce réglage reprend le taux initial.

Le calcul utilise les Ducats nets de la construction et des améliorations terminées. Les matériaux, le terrain, les frais, les accélérations et les achats premium sont exclus. L’arrondi inférieur au centime se fait après addition. Avec 10 000 D et 4 000 D investis, 50 % rendent 7 000 D. Un taux nul laisse un reçu dans Finance sans crédit.

## Limiter les employés du monde

Dans **Économie → Joueurs et progression → Employés du monde**, fixer le nombre d'employés par compagnie fondée. La limite du monde suit le nombre de compagnies. La baisser ne retire personne : le bureau cesse seulement de créer des débutants.

## Régler l’énergie

Une production, une mise en rayon ou une livraison prend toute son énergie au lancement. L’arrêter rend la part des unités non produites ou non vendues.

Dans **Économie → Énergie**, régler :

| Réglage | Effet |
|---|---|
| Réserve d’un bâtiment, réserve par niveau | Plafond commun de chaque joueur, somme de ses bâtiments |
| Vitesse de recharge | Tout le regain d’énergie de tous les joueurs, en une fois. 100 % est la vitesse normale, 200 % double le regain, 0 % l’arrête |
| Recharge par ligne et par heure, part de base, bonus d’ancienneté et de connexion | Énergie qui revient toute seule |
| Énergie d’une heure de lot, coefficient par filière | Coût d’une production |
| Unités vendues par point | Coût d’une vente en rayon ou d’une livraison. Zéro rend les ventes gratuites |

L’aperçu compare un petit et un grand bâtiment, un lot de référence et une vente de 100 unités, en vigueur et en projet. Un avertissement signale une recharge coupée ou un produit devenu hors de portée d’un bâtiment neuf. Une publication s’applique aux prochains lancements ; ce qui est déjà lancé garde l’énergie payée.

Pour un seul joueur, ouvrir sa fiche puis **Ajuster le solde** et choisir **Énergie**. L’ajout s’arrête au plafond de sa réserve, le retrait à zéro. L’opération est journalisée comme les autres. Un administrateur délégué a besoin du droit **Énergie** et d’un plafond quotidien, nul par défaut.

## Définir les besoins de chantier

Dans **Production → Besoins des bâtiments**, choisir le type, **Construire** pour le niveau 1 ou **Améliorer** pour les niveaux suivants et sélectionner le niveau visé. Ajouter des produits distincts et des quantités entières positives. **Copier les matériaux** reprend les besoins du niveau source, en priorité son brouillon privé. **Ducats seuls** vide la liste. La parcelle conserve un tarif en Ducats seuls.

Les propositions **Centre de données** et **Boulangerie** remplacent la liste du projet de construction correspondant. Les modifier avant de les conserver ou de les soumettre. Le devis juxtapose le montant fixe, le cours indicatif des produits et le coût complet. Il ne passe aucun ordre de marché. Un devis établi avant une modification du tarif ou des besoins doit être actualisé avant le débit. Les produits sont consommés une fois au lancement du chantier. Les intrants des futurs lots se règlent dans **Recettes**.

Le contrôle examine aussi les déblocages et les variantes de production. Une dépendance sans voie autonome bloque la publication. Un matériau productible plus tard déclenche un avertissement. Conserver les premières constructions de niveau 1 en Ducats seuls et une filière de départ finançable avec le capital initial.

## Vérifier les déblocages

Ouvrir **Déblocages → Joueur** pour les niveaux 1 à 50. Une case atténuée indique un niveau sans nouveauté. Choisir un niveau pour filtrer, ou **Simuler un niveau** pour vérifier les accès. Les onglets **Parcelle** et **Bâtiment** utilisent chacun leurs propres seuils. Le niveau effectif d’un bâtiment est le plus élevé entre sa famille et son seuil propre. La comparaison présente les changements indirects avant validation. Les biens et affectations acquis sont conservés.

## Publier ou restaurer

Relire **En vigueur** et **Projet**, puis choisir **Garder le brouillon** pour différer, ou **Vérifier et publier** pour ouvrir la comparaison. Contrôler les avertissements, saisir le motif et confirmer. Le circuit d’approbation du rôle s’applique. Si une version ou un devis a changé, recharger et vérifier à nouveau. Pour revenir à un réglage antérieur, sélectionner sa version dans l’historique puis vérifier et publier la restauration. Les opérations déjà exécutées restent acquises.

## Mise en service et contrôle isolé

La console réutilise les versions, brouillons et journaux existants. Elle n’exige aucune table supplémentaire. Les anciennes publications gardent leurs paramètres historiques. Sans règle de chantier, les matériaux restent vides. Les réglages économiques complémentaires absents sont lus dans les règles du jeu.

Avant toute activation, terminer séparément la migration des données et de l’horloge, puis mettre en service ensemble le moteur, la passerelle, les clients compatibles et les fichiers de la console, dont `economics.js`. Vérifier en lecture seule le monde et les paramètres en vigueur. Aucun exemple de cette page n’est publié automatiquement.

Pour reproduire la recette sur une copie locale isolée avec Godot 4.7.2 et Node 24, exécuter les scripts Godot `res://empire/tests/run_economic_content_tests.gd` et `res://empire/tests/run_administration_tests.gd`. Depuis `server/`, avec le serveur de test et le navigateur de recette disponibles, lancer les commandes suivantes.

```sh
node --test --test-concurrency=1 --test-force-exit test/admin.test.js test/admin_economy.test.js test/admin_flows.test.js test/admin_hosting.test.js test/admin_world.test.js test/admin_security.test.js
node test/admin_browser.mjs ../captures/ew-066 --economics
node test/admin_browser.mjs ../captures/ew-066/formulaires --forms
node test/admin_browser.mjs ../captures/ew-066/ecrans --views
```

Le parcours navigateur utilise Chromium, Playwright, OpenSSL, un certificat éphémère et une base de test. Il couvre les comparaisons, les besoins de chantier, la copie de niveau et les paliers sur ordinateur et en paysage.
