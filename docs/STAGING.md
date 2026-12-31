# Staging — staging.empworld.fun

Environnement persistant servant de « production de test » : mêmes composants que la production (voir `docs/MULTIJOUEUR.md` §6), base et monde séparés. Production : [PRODUCTION.md](PRODUCTION.md).

| Élément | Valeur |
|---|---|
| Adresse du jeu | `https://staging.empworld.fun` (HTTPS) · `wss://staging.empworld.fun/v1/live` (WSS) |
| Nom de domaine | `empworld.fun`, enregistré chez Infomaniak ; DNS géré par Cloudflare (le CNAME `staging` est créé par le tunnel) |
| Hébergement | **Portable Ubuntu** (depuis le 23/12/2026, administré en SSH par clé, réseau local ou Tailscale) : `cloudflared` (tunnel sortant) → Caddy `empire-web` `127.0.0.1:8080` → passerelle Node `127.0.0.1:18081` → serveur Godot `127.0.0.1:47001`. Aucun port entrant pour le jeu. L’ancienne machine, **PC IDF**, est arrêtée et verrouillée. |
| Base | PostgreSQL 18 **local** (`empire-postgresql.service`), base `empire_staging`, socket Unix `/run/empire-postgresql`, port 55453, sans accès réseau ni mot de passe (identité du compte système). L’ancienne base Neon est abandonnée depuis le 20/12/2026 : ses données sont **périmées**, ne pas s’y reconnecter. |
| Monde | `WORLD_CODE=staging`, graine 2026. Vérifier `worlds.tick_ms` sur la cible. EW-066 requiert `TICK_MS=3600000` après [migration de l’horloge](HORLOGE_EW066.md). |
| Client | `empire/data/online.json` pointe sur le staging ; `--server` / `EMPIRE_SERVER` pour viser une autre pile |

## Services sur le portable

| Service | Rôle |
|---|---|
| `empire-postgresql` | Base du jeu |
| `empire-godot` | Monde |
| `empire-gateway` | Passerelle Node, réglée par `/etc/empire-world/gateway.env` |
| `empire-web` | Client Web et relais local (Caddy) |
| `cloudflared` | Tunnel public |
| `empire-staging-update.timer` | Mise à jour depuis `main`, toutes les deux minutes |
| `empire-sauvegarde.timer` | Sauvegarde chiffrée, toutes les heures |

Tous démarrent avec la machine. Contrôle : `systemctl status empire-gateway` et `https://staging.empworld.fun/healthz`. Le tick doit valoir `(heure actuelle en ms − worlds.epoch_ms) / worlds.tick_ms` (`clock_epoch_ms` à la place de `epoch_ms` depuis EW-066), arrondi à l’entier inférieur : **`"ok":true` ne prouve pas à lui seul que le monde avance.**

## Sauvegardes

- **Portable** : `install-sauvegarde.sh` installe une sauvegarde horaire dans `/var/backups/empire-world/auto`. Chaque fichier contient la base et la configuration, secrets compris, chiffrées avec un certificat public.
- **PC Windows** : `recupere-sauvegardes.ps1`, lancé par une tâche planifiée toutes les trois heures, copie et vérifie ces fichiers. Il attend `cle-privee.pem` et `serveur.txt` dans `%USERPROFILE%\.empire-world-sauvegardes`.
- **Conservation** : tout pendant 48 heures, puis une par jour pendant 30 jours. Le PC garde toujours au moins les 48 plus récentes.
- **La clé privée n’est ni sur le portable ni dans le dépôt.** En garder une copie hors du PC : sans elle, aucune sauvegarde n’est lisible.
- **Sauvegarde immédiate**, par exemple avant une migration : `sudo systemctl start empire-sauvegarde`.

Pour restaurer (le jeu revient à l’état de la sauvegarde) :
1. Sur le PC : `recupere-sauvegardes.ps1 -Ouvrir <fichier>`, puis copier `base.dump` sur le portable.
2. Sur le portable : `sudo bash restaure-sauvegarde.sh base.dump`. La base remplacée est renommée, pas effacée.
3. Supprimer les copies en clair sur les deux machines.

## Changer de machine

Scripts utilisés le 23/12/2026, dans `server/deploy/staging/` :
1. `prepare-laptop.sh` : veille, SSH, pare-feu, Tailscale.
2. `export-pc-idf.sh` sur l’ancienne machine, puis `install-laptop.sh` sur la nouvelle : essai local, sans tunnel ni e-mails.
3. `bascule-pc-idf.sh` puis `bascule-portable.sh` : arrêt, sauvegarde finale, contrôle et ouverture du tunnel.

Pour un nouveau déménagement, remplacer d’abord le certificat de `export-pc-idf.sh` : sa clé privée était propre à cette bascule. **Ne jamais laisser deux serveurs actifs sur le même monde.**

Retour vers PC IDF : `bascule-portable.sh --arret` sur le portable, restaurer sur PC IDF la base ainsi sauvegardée, puis `bascule-pc-idf.sh --retour`. Sans cette restauration, tout ce qui a été joué depuis la bascule est perdu.

## Variante : machine non exposée (Tailscale, box) — Cloudflare Tunnel
Sans port public, `provision.sh` accepte `TUNNEL_TOKEN='…'` : il installe `cloudflared` (connexion sortante vers Cloudflare) au lieu de Caddy ; le pare-feu ne garde que SSH. Dans Cloudflare : Zero Trust › Networks › Tunnels › créer un tunnel « empire-staging » (type Cloudflared), copier le jeton, puis ajouter un *Public hostname* `staging.empworld.fun` → service `HTTP` `localhost:8080` (le CNAME DNS est créé tout seul). WSS passe par le tunnel (ping du jeu toutes les 25 s < délai d'inactivité de 100 s).

## Déployer à distance par le compte `deploy` (PC IDF, inactif sur le portable)
Principe : SSH par clé via Tailscale vers un utilisateur `deploy` qui n'a le droit de lancer **qu'une seule commande** en root (`/usr/local/sbin/empire-deploy` : pull, `npm ci`, redémarrage des services, contrôle). Ce script est hors du dépôt : un `git pull` ne peut pas le modifier.
1. **PC SELM** (PowerShell, une fois) : `ssh-keygen -t ed25519 -C "PC-SELM"` puis afficher la clé publique : `type $env:USERPROFILE\.ssh\id_ed25519.pub`.
2. **PC IDF** (une fois, en root, par SSH ou Codex) : `sudo bash /opt/empire-world/server/deploy/staging/setup-remote-deploy.sh 'ssh-ed25519 AAAA… PC-SELM'` (la clé **publique** seulement).
3. **Chaque déploiement**, depuis PC SELM : commit + `git push origin main`, puis `.\tools\deploy-staging.ps1` (`-Hote` = nom Tailscale de PC IDF si différent de `pc-idf`). Le script refuse de partir s'il reste des changements non commités ou non poussés.
Sécurité : jamais de mot de passe SSH, pas de commande libre à distance, la clé privée reste sur PC SELM.

## Mises à jour

Sur le portable, le minuteur `empire-staging-update.timer` vérifie `origin/main` toutes les deux minutes.
Une fusion déclenche l’export Firefox et la mise à jour du serveur. L’export est préparé dans un répertoire temporaire, puis publié sous `/jeu/<commit>/` après vérification du serveur. Actualiser un onglet ou ouvrir un ancien favori charge la version en service. Les fichiers des versions précédentes restent accessibles aux parties déjà ouvertes. Une branche de travail peut ainsi être testée avant sa fusion.

Pour installer ou actualiser le minuteur, lancer en root `bash server/deploy/staging/setup-auto-update.sh /chemin/web_nothreads_release.zip` depuis une copie relue du dépôt. Utiliser le template Web de la version de Godot installée. L’argument est facultatif si le compte `empire` possède déjà le template. La publication Firefox utilise le service `empire-web` et son Caddyfile sur le portable.

Consulter le prochain passage avec `systemctl list-timers empire-staging-update.timer` et le résultat avec `journalctl -u empire-staging-update.service -n 50`. Une mise à jour en échec est retentée au passage suivant. Pour suspendre les passages automatiques, utiliser `systemctl disable --now empire-staging-update.timer`.

`bash /opt/empire-world/server/deploy/staging/update.sh` (pull, dépendances, redémarrage, contrôle). Les migrations s'appliquent au démarrage (`AUTO_MIGRATE=1`).

## Administration du monde actif

Le client vise le monde `staging` n° 1. Conserver son code, son époque, la base et la route du jeu. Le frontal web et l’écoute de la passerelle peuvent avoir des ports différents. Pour ajouter le nom d’hôte de la console, suivre le [guide EW-057](EXPLOITATION_EW057.md) et contrôler le port Node dans le dernier résultat interne `service.admin`. L’ouverture de l’interface exige aussi la publication de la route du tunnel. Vérifier le DNS, le certificat, les protections de l’API et le jeu après publication.
