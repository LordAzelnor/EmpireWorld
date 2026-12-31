# Administrer Empire World · EW-056 V2

Consulter le [guide propriétaire des réglages économiques EW-066](ADMINISTRATION_EW066.md) pour les XP de vente, durées, prix, matériaux et déblocages.

La console s’ouvre à la racine d’un hôte HTTPS dédié. Elle est désactivée sans origine explicite ou [profil EW-057 du monde actif](EXPLOITATION_EW057.md). Même avec l’hôte configuré, la console et ses API répondent 404 jusqu’à l’initialisation explicite du propriétaire. Le jeu reste accessible. Aucun compte n’acquiert de droits par son nom, son adresse ou sa date de création.

L’adresse **https://127.0.0.1:18443/** a été vérifiée sur une instance locale éphémère avec un certificat approuvé pour ce test. Le test a couvert la fermeture initiale, l’enrôlement, la MFA, la lecture de l’équipe et la déconnexion. Cette instance a été arrêtée. Le test local ne valide pas le raccordement public.

## Préparer une instance locale

Utiliser Node 24, PostgreSQL 17 et Godot 4.7.2. Travailler dans une copie isolée et vérifier la cible des deux connexions PostgreSQL avant toute migration. Toutes les commandes Node ci-dessous partent de `server/`.

1. Lancer `npm ci`. En l’absence de base dédiée, lancer `npm run db:local` dans un terminal utilisateur et le laisser ouvert. Ce serveur local conserve ses données dans `server/.data/pg`, sur le port 55432 par défaut.
2. Préparer un `.env` privé à partir de `.env.example`, sans écraser un fichier existant. Remplacer impérativement les destinations distantes. Utiliser un collecteur SMTP local sans relais sortant pour les comptes de recette.
3. Vérifier les variables ci-dessous. Laisser `ADMIN_ORIGIN` absent si seul le jeu doit démarrer. Dès que cette variable est renseignée, une clé ou une origine invalide bloque le démarrage du service.
4. Lancer `npm run migrate`. Le migrateur applique toutes les migrations manquantes sous verrou, vérifie les sommes de contrôle et effectue une transaction par migration. `0019_administration` complète `0018_amis` sans créer de propriétaire. Une seconde exécution doit indiquer que la base est à jour. Conserver les contraintes et déclencheurs SQL de la migration. Toute évolution ultérieure exige une nouvelle migration.
5. Depuis la racine du dépôt, effectuer l’import initial si nécessaire avec `godot --headless --path . --import`. Depuis `server/`, lancer `npm run godot` puis `npm start` dans deux terminaux. Si `GODOT_SPAWN=1`, `npm start` suffit. Vérifier `/healthz` sur l’hôte du jeu.

| Variable | Réglage de recette |
|---|---|
| `DATABASE_URL` et `DIRECT_URL` | Même base locale dédiée. La seconde connexion, directe, sert aux migrations et à la commande propriétaire. |
| `WORLD_ID` et `WORLD_CODE` | Identifiant et code du même monde, par exemple `1` et `main`. |
| `GODOT_BIN`, `GODOT_PROJECT` | Chemin de l’exécutable et racine du jeu, généralement `..` depuis `server/`. |
| `HOST`, `PORT`, `TRUST_PROXY` | `127.0.0.1`, `8080` et `1` pour un seul proxy local de confiance. |
| `PUBLIC_ORIGIN` | `http://localhost:8080` pour le jeu local. |
| `ADMIN_ORIGIN` | `https://127.0.0.1:18443` exactement, sans chemin ni barre finale. Le nom d’hôte doit différer de celui du jeu, même si les ports diffèrent. |
| `ADMIN_ENVIRONMENT` | `local` pour cet exemple. Ce libellé est visible en console et vérifié par la commande propriétaire. |
| `ADMIN_MFA_KEY` | Clé aléatoire persistante de 32 octets en Base64 standard avec remplissage. Les mondes d’une même base partagent cette clé. La conserver dans un coffre distinct de la base. |
| `SMTP_URL` et `MAIL_FROM` | Collecteur de test sur `smtp://127.0.0.1:1025` s’il écoute sur ce port, expéditeur de recette. |

Pour créer la clé une seule fois sans l’imprimer, exécuter dans le terminal PowerShell de la passerelle puis conserver sa valeur dans le gestionnaire de secrets pour les redémarrages.

```powershell
$env:ADMIN_MFA_KEY = node -p "require('node:crypto').randomBytes(32).toString('base64')"
```

Le test HTTPS a utilisé TLS directement. Pour accéder à la passerelle HTTP locale avec un navigateur, voici un exemple de fichier Caddy à adapter. Démarrer avec `caddy run --config Caddyfile --adapter caddyfile` et faire approuver l’autorité locale dans le profil de test. Vérifier le certificat avant de saisir les identifiants.

```caddy
https://127.0.0.1:18443 {
    bind 127.0.0.1
    tls internal
    reverse_proxy 127.0.0.1:8080
}
```

Le proxy doit conserver le champ `Host` avec son port, indiquer HTTPS à la passerelle, remplacer les en-têtes de transfert fournis par le client et empêcher l’accès externe direct au port Node. Garder la console hors des origines CORS publiques. L’adresse de jeu locale reste `http://localhost:8080`.

## Initialiser le propriétaire

Un seul propriétaire couvre tous les mondes d’une même base. Chaque monde a sa propre origine et requiert sa propre connexion. L’opération d’initialisation requiert un terminal interactif sur la machine d’exploitation et un compte Empire World vérifié.

1. Pour la recette, lancer `godot --path . -- --server http://localhost:8080` depuis la racine avec un profil de test, créer le compte et confirmer son adresse depuis le collecteur local. Vérifier que le jeu est connecté au monde prévu.
2. Faire confirmer l’identifiant immuable **Account.id** par le propriétaire. Le conserver en chaîne décimale, sans conversion en nombre JavaScript. Pour recouper l’identité, utiliser cette requête en lecture seule sur la base choisie, avec le numéro exact à la place de `123`.

```sql
SELECT a.id::text, a.username
FROM accounts a
JOIN account_emails e ON e.account_id = a.id AND e.confirmed
WHERE a.id = 123;
```

3. Préparer un répertoire privé hors du dépôt et de toute synchronisation. Sous Windows, restreindre ses permissions au compte opérateur. Sous Unix, utiliser un répertoire de mode `0700`. Le fichier de destination doit être inexistant.
4. Dans `server/`, adapter l’environnement, le monde, le numéro et le chemin. La CLI exige `DIRECT_URL` et `ADMIN_ENVIRONMENT`. L’option `--env-file=.env` charge le fichier local si les variables ne sont pas déjà injectées par l’exploitation. Vérifier aussi les variables héritées du terminal, qui ont priorité.

```powershell
node --env-file=.env scripts/admin-owner.js init local main 123 C:\Prive\premier-acces.txt
```

5. Contrôler le récapitulatif affiché, notamment la base, le monde, l’opération, le pseudo et le numéro. Ressaisir le numéro uniquement si tout correspond. Une seconde initialisation est refusée, même en concurrence. Le code à usage unique est écrit dans le fichier privé, jamais dans le terminal. Il expire après 24 h. Le remettre au propriétaire par un canal confidentiel séparé, puis supprimer le fichier dès utilisation. Si la commande est interrompue, vérifier le journal avant toute reprise.

## Première connexion et sessions

Ouvrir directement l’adresse de la console, contrôler l’hôte puis saisir le pseudo, le mot de passe du jeu et le code dans **Code d’invitation ou de premier accès**. Enregistrer la clé affichée dans une application TOTP avec SHA-1, six chiffres et une période de 30 secondes. Saisir le premier code. Sauvegarder immédiatement les dix codes de secours hors ligne, séparément du téléphone. Ils sont affichés une seule fois.

Aux connexions suivantes, laisser le champ d’invitation vide et fournir un nouveau code TOTP. Une même période validée ne peut pas être réutilisée. Si nécessaire, vérifier la synchronisation de l’horloge et attendre le code suivant.

La session provisoire dure 5 minutes. Une session active reste ouverte, même après fermeture du navigateur, jusqu’à **Déconnexion**, **Déconnecter** ou **Retirer** dans l’équipe, ou un changement de mot de passe ou d’adresse. Une session inutilisée pendant 400 jours, le plafond des navigateurs, s’éteint. Pour tous les rôles, le mot de passe et le TOTP sont demandés à la connexion uniquement. Pendant la session, chaque action reste soumise aux droits et plafonds du compte, aux confirmations et aux accords du propriétaire prévus pour cette action. Un aperçu de publication expire au bout de 5 minutes. Dans ce cas, refaire l’aperçu. Toute personne ayant accès au navigateur déverrouillé peut utiliser les droits de la session en cours. Verrouiller le poste en cas d’absence et ne jamais ouvrir la console sur un appareil partagé. En cas de limitation des tentatives, attendre une minute. Utiliser **Déconnexion** à la fin de chaque intervention.

Le cookie `__Host-ew-admin` est limité à l’hôte, marqué `Secure`, `HttpOnly` et `SameSite=Strict`. La session administrative est distincte du jeu. L’origine et le jeton CSRF sont contrôlés par la passerelle. Les clés TOTP sont chiffrées et les codes de secours conservés sous forme de condensats. Exclure les corps de requête, cookies, codes et en-têtes d’authentification des journaux, captures et tickets.

## Inviter, contrôler et retirer un membre

Dans **Équipe → Ajouter un administrateur**, rechercher un compte vérifié par pseudo ou numéro et contrôler son identité et le monde affiché. La délégation vise le monde courant. Un compte ne peut avoir qu’une adhésion à l’équipe dans cette base. Choisir le rôle, réduire les droits au strict nécessaire, régler les deux plafonds et l’accord du propriétaire, puis saisir le motif.

| Rôle | Droits initiaux retirables | Options explicites |
|---|---|---|
| Administrateur | Statistiques, joueurs, modération, boutique, employés, missions, récompenses, événements et communication | Ducats, Jetons, énergie, économie, recettes de production et déblocages |
| Modérateur | Statistiques, joueurs avec fiche limitée, modération | Communication |
| Animateur | Statistiques, missions, récompenses, événements et communication | Création d’employés |

Le propriétaire conserve l’équipe, la configuration, les approbations finales, le retrait d’annonce du marché et le journal global. Chaque membre peut consulter ses propres opérations. Le droit **Recettes de production** est indépendant d’Économie et de Déblocages.

- L’invitation arrive à l’adresse vérifiée. Le destinataire ouvre la console, utilise ses identifiants et le code reçu puis termine sa propre MFA. Il peut aussi cocher **Refuser cette invitation**. Aucun accès n’est accordé avant la validation du premier TOTP.
- En cas d’échec SMTP ou après 24 h, vérifier le relais, puis choisir **Réémettre**. Le code précédent devient invalide. **Retirer** annule aussi une invitation en attente.
- **Droits** modifie la délégation. **Déconnecter** ferme les sessions administratives en conservant la délégation. **Retirer** révoque l’accès et efface les facteurs administratifs. Ces opérations invalident immédiatement les sessions concernées et les demandes en attente. Les tâches différées contrôlent la délégation à l’exécution. Le compte de jeu et ses biens restent intacts.
- Vérifier le statut, les sessions, l’activité et l’historique dans **Équipe**. Après retrait, contrôler qu’une ancienne session ne peut plus lire la console ni exporter de données.

## Valider une intervention

Vérifier l’environnement, le monde, le bénéficiaire, les quantités, le budget et les différences dans l’aperçu. Le brouillon reste privé. L’aperçu signé est valable cinq minutes. En cas de conflit, reprendre le contenu actuel et refaire la simulation.

L’accord du propriétaire est activé par défaut pour les interventions sensibles déléguées. Les distributions indirectes de monnaie par contenu nécessitent toujours sa validation et sont alors exécutées sous son autorité. Les ajustements directs délégués restent soumis aux plafonds distincts de Ducats, de Jetons et d’énergie, même après accord. Zéro interdit l’ajustement. Les montants absolus s’additionnent sans compensation jusqu’à 00 h UTC. Un achat ordinaire du joueur ne consomme aucun plafond d’équipe.

Consulter les demandes dans les notifications, vérifier le contenu exact et motiver la décision avant 24 h. Une modification nécessite une nouvelle demande. L’auteur peut suivre le statut de sa demande. Le journal conserve les décisions et les expirations. Corriger un solde par un mouvement compensatoire lié à l’original, sans effacer l’historique.

## Ventes, droits et comptes (EW-070)

| Rubrique | Ce qu'on y fait | Droit |
| --- | --- | --- |
| Achats | Voir chaque achat et sa provenance, rembourser, accepter ou refuser une rétractation, relancer une livraison bloquée, classer un compte signalé, exporter | Propriétaire |
| Demandes | Répondre par e-mail aux demandes d'accès et de rectification, suivre ou annuler une suppression programmée, télécharger les données d'un compte | Propriétaire |
| Paiements | Ouvrir ou fermer la vente, régler les pays et les comptes testeurs, voir ce qui manque | Propriétaire |
| Textes légaux | Saisir l'éditeur, l'hébergeur et le médiateur, publier les textes relus | Propriétaire |
| État du service | Avance du monde, moteur, e-mails, paiements en échec, sauvegarde, registre des suppressions, alertes envoyées par e-mail | Propriétaire |
| Configuration › Version minimale | Refuser les applications trop anciennes ([PRODUCTION.md](PRODUCTION.md)) | Propriétaire |
| Messages | Retirer ou rétablir un message du tchat général | Modération |
| Fiche joueur › Compte | Renommer le joueur ou sa compagnie, fermer ses sessions, envoyer un lien de mot de passe ou de confirmation, couper ses achats, exporter ses données | Selon l'action |

- L'historique garde 12 mois d'interventions, puis les efface tout seul, avec les demandes de validation closes. Passé ce délai, un ajustement ne peut plus être compensé par sa référence : en faire un nouveau.
- Chaque intervention demande un motif et s'inscrit dans l'historique. Les interventions sensibles redemandent la double authentification après le délai habituel.
- Un message retiré disparaît du jeu et reste lisible dans la console. Les messages privés ne sont visibles que joints à un signalement.
- Un nom de compagnie modifié est annoncé au joueur avec le motif.
- Les clés Stripe et Google se saisissent sur le serveur, jamais dans la console : voir [PAIEMENTS.md](PAIEMENTS.md).

## Récupérer un accès perdu

1. **Téléphone perdu avec un code de secours disponible.** Après le mot de passe, fournir un code de secours inutilisé à la place du TOTP. Ce code ouvre uniquement un nouvel enrôlement et révoque les sessions administratives du compte. Terminer l’enrôlement et remplacer la liste de secours. En cas d’interruption, utiliser un autre code.
2. **Membre sans code.** Le propriétaire vérifie son identité, retire l’accès puis réinvite le même compte vérifié avec les seuls droits nécessaires.
3. **Propriétaire sans code ou premier accès expiré.** Contrôler hors ligne l’identité du propriétaire et la cible comme pour `init`. Depuis un terminal d’exploitation, utiliser un nouveau fichier privé. La commande accepte uniquement le propriétaire déjà enregistré.

```powershell
node --env-file=.env scripts/admin-owner.js recover local main 123 C:\Prive\reprise.txt
```

Vérifier le récapitulatif avant confirmation. La reprise révoque toutes les sessions administratives du propriétaire, invalide les anciens facteurs et impose l’enrôlement avec un nouveau code de 24 h. Vérifier ensuite les entrées `owner.recover` et `mfa.enroll` du journal. Cette procédure ne change ni l’identité ni le mot de passe du compte de jeu.

## Sauvegarde, déploiement ultérieur et retour arrière

- **Avant migration**, prendre une sauvegarde PostgreSQL cohérente comprenant les comptes, les mondes, les versions et le journal. Conserver séparément et de manière chiffrée la clé MFA correspondant à cette sauvegarde. Restaurer un exemplaire sur une base isolée sans trafic ni relais de courrier externe. Vérifier les comptes, soldes, versions, échéances et accès avant de valider la sauvegarde.
- **Pour une future mise en service autorisée**, installer ensemble les versions compatibles du serveur, de Godot et des ressources de la console. Inclure `server/admin-web`, `empire/fonts`, `empire/assets` et `empire/atlas`. Configurer un hôte dédié avec certificat reconnu, HTTPS strict, proxy de confiance et journaux sans secrets. Limiter les accès réseau. En fenêtre de maintenance, suspendre les écritures, appliquer `npm run migrate` une seule fois avec la connexion directe, puis lancer les services avec `AUTO_MIGRATE=0`. Contrôler `/healthz`, l’accès au jeu, la fermeture initiale de la console et enfin la MFA sur l’environnement explicitement choisi.
- **Pour couper la console**, fermer son hôte au proxy, retirer `ADMIN_ORIGIN` et redémarrer la passerelle. Cette mesure conserve les données, les règles publiées et les tâches déjà engagées. Vérifier séparément les programmations à suspendre.
- **Pour revenir sur un contenu**, restaurer la version voulue depuis l’historique comme une nouvelle publication contrôlée et journalisée. Pour revenir sur un binaire, vérifier d’abord la compatibilité des versions et opérations engagées sur la copie restaurée. Garder les tables additives de `0019`. Si le binaire précédent ignore des règles déjà publiées, conserver le serveur compatible jusqu’à correction. Une reprise complète de la base exige l’arrêt des écritures, le rapprochement des opérations intervenues depuis la sauvegarde et une vérification des sessions, soldes, versions et distributions avant réouverture.

Les tests d’accès et de migration utilisent des bases temporaires isolées. Pour les rejouer depuis `server/` avec `GODOT_BIN` disponible, utiliser un terminal non élevé.

```powershell
node --test --test-timeout=240000 --test-force-exit --test-concurrency=1 test/admin_security.test.js test/admin_flows.test.js
```

Les [29 scénarios de recette](RECETTE_EW056.md) détaillent le contrôle des 17 rubriques, les indicateurs du tableau de bord et les essais de reprise.
