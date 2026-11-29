# Staging — staging.empworld.fun

Environnement persistant servant de « production de test » : mêmes composants que la production (voir `docs/MULTIJOUEUR.md` §6), base et monde séparés.

| Élément | Valeur |
|---|---|
| Adresse du jeu | `https://staging.empworld.fun` (HTTPS) · `wss://staging.empworld.fun/v1/live` (WSS) |
| Nom de domaine | `empworld.fun`, enregistré chez Infomaniak ; DNS géré par Cloudflare (le CNAME `staging` est créé par le tunnel) |
| Hébergement | **PC IDF** (machine Linux physique à Paris, administrée via Tailscale) : `cloudflared` (tunnel sortant) → passerelle Node `127.0.0.1:8080` → serveur Godot `127.0.0.1:47001`. Aucun port entrant. Variante avec VPS public (Caddy) décrite plus bas, non utilisée. |
| Base | Neon, projet `empire-world-staging` (AWS Frankfurt, PostgreSQL 17), base **dédiée** `empire_staging` (jamais celle de la production réelle). **Créée.** Offre gratuite : la mise en veille après inactivité (~5 min) ne peut pas être désactivée (réservé aux offres payantes) ; la première requête après une veille attend le réveil du calcul (quelques secondes au plus). Le monde reprend normalement, le serveur rattrape les ticks manqués. |
| Monde | `WORLD_CODE=staging`, graine 2026, `TICK_MS=150000` (fixé à la création du monde) |
| Client | `empire/data/online.json` pointe sur le staging ; `--server` / `EMPIRE_SERVER` pour viser une autre pile |

## État (29/11) : en ligne
`https://staging.empworld.fun/healthz` répond `{"ok":true,…,"godot":true}` ; `/v1/market` renvoie les annonces de la base Neon. À confirmer : WSS entre deux clients, redémarrage de PC IDF (BIOS « Power On après coupure »), mobile.

## Mise en place (une fois)
1. **Neon** : fait. Les deux URL (*pooled* `DATABASE_URL`, *direct* `DIRECT_URL`) sont dans `server/deploy/staging/.secrets.env` (ignoré par git).
2. **VPS** : créer le serveur, noter l'IP. **Cloudflare** : A `staging` → IP (nuage orange accepté ; sinon « DNS seul »).
3. Sur le VPS, en root :
   ```bash
   source .secrets.env          # exporte DATABASE_URL et DIRECT_URL (à copier sur le VPS, ne pas committer)
   REPO_URL=<adresse git du dépôt> bash server/deploy/staging/provision.sh
   ```
   Le script installe Node, Godot, Caddy, crée l'utilisateur `empire`, écrit `/etc/empire-world/gateway.env` (chmod 600), active les deux services et le pare-feu (22/80/443).
4. **Contrôle** : `bash server/deploy/staging/check.sh https://staging.empworld.fun` → `STAGING OK`.
5. **Client** : `godot --path .` ouvre l'écran de connexion sur le staging ; créer deux comptes (PC + mobile).

## Variante : machine non exposée (Tailscale, box) — Cloudflare Tunnel
Sans port public, `provision.sh` accepte `TUNNEL_TOKEN='…'` : il installe `cloudflared` (connexion sortante vers Cloudflare) au lieu de Caddy ; le pare-feu ne garde que SSH. Dans Cloudflare : Zero Trust › Networks › Tunnels › créer un tunnel « empire-staging » (type Cloudflared), copier le jeton, puis ajouter un *Public hostname* `staging.empworld.fun` → service `HTTP` `localhost:8080` (le CNAME DNS est créé tout seul). WSS passe par le tunnel (ping du jeu toutes les 25 s < délai d'inactivité de 100 s).

## Déployer depuis PC SELM (sans se connecter à la main à PC IDF)
Principe : SSH par clé via Tailscale vers un utilisateur `deploy` qui n'a le droit de lancer **qu'une seule commande** en root (`/usr/local/sbin/empire-deploy` : pull, `npm ci`, redémarrage des services, contrôle). Ce script est hors du dépôt : un `git pull` ne peut pas le modifier.
1. **PC SELM** (PowerShell, une fois) : `ssh-keygen -t ed25519 -C "PC-SELM"` puis afficher la clé publique : `type $env:USERPROFILE\.ssh\id_ed25519.pub`.
2. **PC IDF** (une fois, en root, par SSH ou Codex) : `sudo bash /opt/empire-world/server/deploy/staging/setup-remote-deploy.sh 'ssh-ed25519 AAAA… PC-SELM'` (la clé **publique** seulement).
3. **Chaque déploiement**, depuis PC SELM : commit + `git push origin main`, puis `.\tools\deploy-staging.ps1` (`-Hote` = nom Tailscale de PC IDF si différent de `pc-idf`). Le script refuse de partir s'il reste des changements non commités ou non poussés.
Sécurité : jamais de mot de passe SSH, pas de commande libre à distance, la clé privée reste sur PC SELM.

## Mises à jour

Sur PC IDF, le minuteur `empire-staging-update.timer` vérifie `origin/main` toutes les deux minutes.
Une fusion déclenche l’export Firefox et la mise à jour du serveur. L’export est préparé dans un répertoire temporaire, puis publié sous `/jeu/<commit>/` après vérification du serveur. Actualiser un onglet ou ouvrir un ancien favori charge la version en service. Les fichiers des versions précédentes restent accessibles aux parties déjà ouvertes. Une branche de travail peut ainsi être testée avant sa fusion.

Pour installer ou actualiser le minuteur, lancer en root `bash server/deploy/staging/setup-auto-update.sh /chemin/web_nothreads_release.zip` depuis une copie relue du dépôt. Utiliser le template Web de la version de Godot installée. L’argument est facultatif si le compte `empire` possède déjà le template. La publication Firefox utilise le service `empire-web` et son Caddyfile sur PC IDF.

Consulter le prochain passage avec `systemctl list-timers empire-staging-update.timer` et le résultat avec `journalctl -u empire-staging-update.service -n 50`. Une mise à jour en échec est retentée au passage suivant. Pour suspendre les passages automatiques, utiliser `systemctl disable --now empire-staging-update.timer`.

`bash /opt/empire-world/server/deploy/staging/update.sh` (pull, dépendances, redémarrage, contrôle). Les migrations s'appliquent au démarrage (`AUTO_MIGRATE=1`).

## Repartir d'un monde neuf
Changer `WORLD_CODE` (ex. `staging2`) dans `/etc/empire-world/gateway.env` puis `systemctl restart empire-gateway` : nouveau monde, ancien conservé en base. C'est aussi le moyen de changer `TICK_MS`.

## Non vérifié ici
Cet environnement n'a pas accès à Internet sortant vers votre VPS, Neon, Cloudflare : les scripts n'ont **pas** été exécutés sur un vrai serveur. Points à confirmer au premier déploiement : pooler Neon en mode transaction, URL de téléchargement de Godot (`GODOT_VERSION`), bibliothèques système de Godot headless sur l'image du VPS, WSS à travers le nuage orange Cloudflare.
