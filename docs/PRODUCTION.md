# Production

Une machine, une base, un monde et des secrets à part. Rien n'est partagé avec le staging, qui continue de suivre `main` tout seul.

Scripts : `server/deploy/production/`. **Jamais lancés sur une vraie machine à ce jour** (voir « Ce qui est essayé »). Le nom du serveur, le domaine et l'hébergeur attendent la réponse 5.

## Avant tout : la clé des sauvegardes

Sur ton ordinateur, dans PowerShell. La clé privée y reste, avec une copie dans ton coffre de mots de passe : **sans elle, aucune sauvegarde ne se relit.**

```powershell
$d = "$env:USERPROFILE\.empire-world-sauvegardes-production"; New-Item -ItemType Directory -Force $d | Out-Null; & "C:\Program Files\Git\usr\bin\openssl.exe" req -x509 -newkey rsa:4096 -nodes -days 7300 -subj "/CN=sauvegardes-production" -keyout "$d\cle-privee.pem" -out "$d\certificat.pem"
```

Seul `certificat.pem` part sur le serveur. Écrire aussi `serveur.txt` dans ce dossier, une ligne : `compte@adresse`.

## Installer la machine

Serveur neuf : Ubuntu 64 bits, 2 cœurs, 4 Go de mémoire. PostgreSQL 18, Node 24 et Caddy, comme sur le staging. Les deux noms de domaine pointent déjà vers lui. Copier le dossier `server/deploy` et le certificat, puis :

```bash
sudo DOMAINE=<jeu> DOMAINE_ADMIN=<administration> CERTIFICAT=certificat.pem bash deploy/production/installer.sh
```

Le script refuse un domaine du staging, une clé privée et une machine de staging. Il n'ouvre pas le jeu. Compléter ensuite `/etc/empire-world/gateway.env` : relais SMTP, puis clés de paiement ([PAIEMENTS.md](PAIEMENTS.md)).

## Mettre en ligne

1. Fusionner dans `main`, essayer sur le staging.
2. Poser l'étiquette sur le commit essayé. Son nom est la version affichée dans le jeu : `v0.1.` suivi de `git rev-list --count <commit>`.
3. Sur le serveur : `sudo empire-deployer v0.1.<nombre>`.

Le script refuse une branche, une étiquette hors de `main`, mal numérotée ou plus ancienne. Le jeu continue pendant la préparation. Une sauvegarde vérifiée précède le changement. Il attend ensuite le bon commit **et un monde qui avance** ; sinon l'ancienne version reprend. `sudo empire-deployer --retour` revient à la précédente.

Le client web publié vise la production : le script écrit l'adresse dans sa copie d'`online.json`. L'application Android la reçoit de la variable `EMPIRE_SERVER_URL` ([GOOGLE_PLAY.md](GOOGLE_PLAY.md)). Le fichier du dépôt garde le staging, pour le développement.

Premier propriétaire de l'administration : [EXPLOITATION_EW057.md](EXPLOITATION_EW057.md).

## Version minimale du jeu

Administration › Configuration › « Version minimale du jeu ». Le numéro est le dernier nombre de la version : 184 pour v0.1.184. `0` ne refuse personne, et le minimum ne dépasse jamais la version du serveur.

- Une application trop ancienne ne peut ni se connecter, ni jouer. Un joueur en ligne est prévenu tout de suite.
- Le jeu affiche « Mise à jour nécessaire ». Android ouvre la fiche Google Play, le web recharge la page.
- Les applications d'avant EW-070 n'envoient pas leur numéro. Dès qu'un minimum est fixé, elles sont refusées avec leur ancien message de mise à jour.
- Les pages publiques restent ouvertes : textes légaux, suppression de compte, rétractation.

**Ne monter ce nombre qu'une fois la version disponible sur Google Play**, sinon les joueurs restent bloqués.

## Sauvegardes

Chaque heure et avant chaque mise en ligne :

1. copie de la base, puis **restauration dans une base à part** et comparaison avec le jeu ;
2. chiffrement avec les réglages du serveur ;
3. alors seulement, la date est notée. L'administration l'affiche et alerte après 30 heures sans sauvegarde.

Sur place : 48 heures, puis une par jour pendant 30 jours. La copie hors du serveur vient de ton ordinateur, à planifier comme celle du staging :

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File server\deploy\staging\recupere-sauvegardes.ps1 -Monde production
```

Restaurer : ouvrir le fichier avec `-Monde production -Ouvrir <fichier>`, copier `base.dump` sur le serveur, puis `sudo empire-restaurer --essai base.dump` (ne change rien) ou `sudo empire-restaurer base.dump`. **À essayer une fois avant l'ouverture, puis de temps en temps.**

Les comptes supprimés depuis la sauvegarde sont supprimés de nouveau au démarrage, grâce au registre `/var/lib/empire/.config/empire-world/suppressions.jsonl` de la machine. Sur une machine neuve, y remettre d'abord celui de la sauvegarde **la plus récente** (propriétaire `empire`, droits 600). L'ancienne base gardée sous `empire_production_avant_<date>` contient encore ces comptes : l'effacer sous 30 jours.

Après une vraie restauration, les achats faits depuis la sauvegarde ont disparu du jeu alors qu'ils sont payés. Les rapprocher des listes de Stripe et de Google Play avant de rouvrir la vente.

## Surveillance

La passerelle contrôle chaque minute :

| Clé | Ce qui est vérifié |
| --- | --- |
| `world` | Le monde avance : moteur joignable et heure du monde à jour |
| `payments` | Notifications de paiement refusées depuis 24 heures, livraisons ou remboursements en erreur |
| `mail` | E-mails bloqués depuis plus de 15 minutes |
| `backup` | Pas de sauvegarde vérifiée depuis 30 heures |

- Après trois contrôles de suite, un e-mail part aux propriétaires. Un autre part au retour à la normale. Historique : Administration › État du service.
- **`GET /v1/status` est à surveiller depuis l'extérieur** : 200 si tout va bien, 503 sinon, avec les clés en défaut et aucun détail. C'est la seule alerte possible si la machine ou les e-mails tombent. `/healthz` répond `ok` même quand le monde est arrêté : il ne suffit pas.

### Contrôle extérieur, à brancher à la mise en production

Un service extérieur visite le serveur et envoie un e-mail s'il ne répond plus. Rien n'est ajouté au jeu ni au serveur.

UptimeRobot convient : le 31/12/2026, son offre gratuite visite toutes les 5 minutes, prévient par e-mail et [admet l'usage commercial](https://help.uptimerobot.com/en/articles/11604710-who-should-use-uptimerobot-s-free-plan). Relire ses conditions le jour venu. Tout service équivalent se règle de la même façon.

1. Ouvrir un compte avec une adresse lue tous les jours et **qui ne dépend pas de la machine du jeu**.
2. Ajouter un contrôle de type HTTP(S) sur `https://<domaine du jeu>/v1/status`, toutes les 5 minutes.
3. Laisser la règle par défaut : toute réponse autre que 200 compte comme une panne. Un monde arrêté répond 503, une machine éteinte ne répond pas.
4. Activer aussi l'alerte d'expiration du certificat, si l'offre la propose.
5. Vérifier : arrêter la passerelle quelques minutes avant l'ouverture au public. L'e-mail de panne puis celui du retour doivent arriver.

L'adresse ne donne que l'état et le nom des clés en défaut : aucune donnée de joueur ne part chez ce service.

### Plantages de l'application

Aucun outil tiers dans le jeu. Une fois l'application sur Google Play : Play Console › Qualité › Android vitals montre les plantages et les blocages, version par version. Y activer les alertes par e-mail. Un APK installé à la main n'y apparaît pas.

## Ce qui est essayé

| Élément | Essai |
| --- | --- |
| Mise en ligne, refus, retour arrière, ménage | `bash server/deploy/production/essai.sh` : 13 contrôles sur une fausse machine (vrai Git, vrais liens ; systemd, npm et Godot simulés) |
| Chiffrement puis ouverture sur Windows | Fait avec une clé jetable |
| Version minimale, surveillance | `server/test/service.test.js`, vrai client Godot compris |
| `installer.sh`, sauvegarde et restauration PostgreSQL, Caddy, systemd | **Syntaxe seulement** : à essayer sur la vraie machine avant l'ouverture |
