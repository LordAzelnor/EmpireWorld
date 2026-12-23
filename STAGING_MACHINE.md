# Brief d'installation — machine de staging Empire World (pour Codex / tout agent d'exploitation)

> **Document historique.** Le serveur est depuis le 23/12/2026 sur un portable Ubuntu avec une base PostgreSQL locale, sans Neon. Voir [STAGING.md](docs/STAGING.md).

**Objectif** : transformer une machine Linux physique (Paris) en serveur de jeu `https://staging.empworld.fun`, persistant, qui redémarre seul. Pas besoin de VM : la machine joue le rôle du VPS. Aucune ouverture de port entrant : l'accès public passe par un Cloudflare Tunnel (connexion sortante), l'administration par SSH via Tailscale.

```
Joueurs (PC / mobile)  ──HTTPS/WSS──►  Cloudflare  ◄──tunnel sortant──  cloudflared (machine)
                                                                              │ http://127.0.0.1:8080
                                              passerelle Node (empire-gateway) ──TCP 127.0.0.1:47001──► serveur Godot headless (empire-godot)
                                                                              │ TLS (sslmode=require)
                                                                       PostgreSQL Neon (Frankfurt, base empire_staging)
```

Le dépôt contient déjà un script qui fait l'essentiel : `server/deploy/staging/provision.sh` (idempotent, root). **Il n'a jamais été exécuté sur une vraie machine** : l'utiliser, et corriger/signaler ce qui casse plutôt que tout réécrire. Documentation : `docs/STAGING.md`, `docs/MULTIJOUEUR.md` §6.

## 0. Ce qu'il faut avoir avant de commencer (demander à Benoit si absent)
| Élément | Où | Remarque |
|---|---|---|
| Accès SSH root/sudo à la machine | Tailscale | — |
| `REPO_URL` du dépôt git + droit de lecture | Benoit | si privé : jeton ou clé de déploiement **lecture seule** |
| `DATABASE_URL` et `DIRECT_URL` (Neon) | fichier `server/deploy/staging/.secrets.env` du projet (ignoré par git) | secrets : ne jamais les committer, ni les afficher dans les journaux |
| `TUNNEL_TOKEN` Cloudflare | Benoit, Cloudflare › Zero Trust › Networks › Tunnels › « empire-staging » › jeton | secret |
| Valeur de `TICK_MS` | Benoit | **fixée à la création du monde** : `150000` (règle du jeu, 1 tick = 1 h de jeu = 150 s) ou `3000` pour tester vite. Défaut : `150000` |

Côté Cloudflare (fait par Benoit dans son navigateur) : tunnel `empire-staging` avec un *Public hostname* `staging.empworld.fun` → service `HTTP` → `localhost:8080`. Cloudflare crée le CNAME. Prérequis : la zone `empworld.fun` est active dans Cloudflare.

## 1. Prérequis de la machine
- Ubuntu **22.04 ou 24.04** (x86_64 ou arm64), ≥ 2 cœurs, ≥ 2 Go de RAM, ≥ 16 Go de disque.
- Accès **sortant** : `github.com`, `deb.nodesource.com`, `registry.npmjs.org`, Cloudflare (443 et 7844 TCP/UDP pour cloudflared), Neon (`*.neon.tech`, port 5432). Aucun port entrant à ouvrir sur la box.
- **Horloge exacte (important)** : le serveur calcule le tick de jeu depuis l'heure système. `timedatectl set-ntp true` ; vérifier `timedatectl` → « System clock synchronized: yes ».
- **Redémarrage après coupure de courant** : régler le BIOS/UEFI sur « Restore on AC power loss = Power On » (impossible à faire à distance : le demander à Benoit). Services systemd en `enable` (déjà dans les unités).
- Swap 1–2 Go recommandé (`fallocate -l 2G /swapfile` …) pour absorber un pic mémoire.
- Mises à jour de sécurité automatiques : `apt install unattended-upgrades`.

## 2. Installation (chemin recommandé)
En root sur la machine :
```bash
apt-get update && apt-get -y upgrade
git clone "$REPO_URL" /opt/empire-world            # ou laisser le script cloner
set -a; . /chemin/vers/.secrets.env; set +a        # DATABASE_URL, DIRECT_URL (lignes « export … »)
export REPO_URL TUNNEL_TOKEN DOMAIN=staging.empworld.fun
# Si TICK_MS != 150000 : ne pas utiliser la valeur par défaut, la modifier dans /etc/empire-world/gateway.env AVANT le 1er démarrage
bash /opt/empire-world/server/deploy/staging/provision.sh
```
Ce que fait le script (à vérifier, pas à refaire) : paquets (curl, unzip, git, ufw), Node 22 (NodeSource), utilisateur système `empire`, Godot 4.7.2-stable dans `/opt/godot/godot`, clone/`pull` du dépôt dans `/opt/empire-world`, import Godot, `npm ci --omit=dev` dans `server/`, `/etc/empire-world/gateway.env` (chmod 600, propriétaire `empire`), unités `empire-godot` et `empire-gateway` (systemd, `Restart=always`), `cloudflared service install "$TUNNEL_TOKEN"`, pare-feu `ufw` (SSH seulement).

### Fichier `/etc/empire-world/gateway.env` attendu (staging)
```
DATABASE_URL=<URL pooled Neon, sslmode=require>        # secret
DIRECT_URL=<URL directe Neon, sslmode=require>         # secret (migrations)
AUTO_MIGRATE=1
PG_POOL_MAX=10
WORLD_CODE=staging
WORLD_SEED=2026
TICK_MS=150000
GODOT_HOST=127.0.0.1
GODOT_PORT=47001
GODOT_SPAWN=0
HOST=127.0.0.1
PORT=8080
TRUST_PROXY=1
CORS_ORIGINS=https://empworld.fun,https://www.empworld.fun
SESSION_DAYS=30
NODE_ENV=production
```
Ne pas utiliser `channel_binding=require` dans les URL (le pilote Node `pg` ne s'en sert pas) : garder `sslmode=require` seul.

### Points qui peuvent casser (à vérifier en premier)
1. **Godot headless** ne démarre pas : `/opt/godot/godot --headless --version` ; sinon installer les bibliothèques manquantes (`libfontconfig1 libx11-6 libxcursor1 libxi6 libxinerama1 libxrandr2 libgl1 libasound2t64` selon le message d'erreur). Dans la variante arm64, télécharger le binaire `linux.arm64` (et non `x86_64`).
2. **URL de téléchargement de Godot** (`GODOT_VERSION`, 4.7.2-stable) : vérifier qu'elle existe ; sinon prendre la version stable 4.7.x disponible (le projet cible Godot 4.7).
3. **Pooler Neon** : le service est conçu pour le pooler en mode transaction mais ce n'est **pas encore confirmé** sur Neon ; les migrations passent par `DIRECT_URL` (connexion directe, verrou consultatif). Si une erreur de session/prepared statement apparaît, le signaler (ne pas modifier le code sans en parler).
4. **Neon gratuit** : la base se met en veille après ~5 min d'inactivité ; la 1ʳᵉ requête attend son réveil (quelques secondes). Normal.

## 3. Vérifications à passer (toutes doivent être vertes)
```bash
systemctl is-active empire-godot empire-gateway cloudflared        # 3 × active
curl -fsS http://127.0.0.1:8080/healthz                            # {"ok":true,"tick":…,"godot":true}
bash /opt/empire-world/server/deploy/staging/check.sh https://staging.empworld.fun   # STAGING OK
journalctl -u empire-gateway -n 50 --no-pager                      # 4 migrations appliquées au premier démarrage
```
- Migrations : la table `_prisma_migrations` de `empire_staging` contient `0001_comptes_et_mondes`, `0002_etat_du_monde`, `0003_commandes_et_evenements`, `0004_echeances`.
- **Test de reprise** : `systemctl restart empire-godot` → la passerelle se reconnecte seule (`godot:true` revient dans `/healthz`).
- **Test de redémarrage** : `reboot` → les trois services reviennent sans intervention ; `/healthz` répond ; le `tick` a avancé (le monde continue hors ligne).
- **WSS** : ouvrir `wss://staging.empworld.fun/v1/live` n'exige pas d'authentification (il en faut une après connexion) ; vérifier au minimum que la poignée de main WebSocket n'est pas coupée par le tunnel (réponse 101 ou message d'authentification attendu, pas 4xx/5xx de Cloudflare).
- Test fonctionnel de bout en bout (par Benoit) : depuis le jeu (`godot --path .`), créer un compte, fonder une société.

## 4. Règles pour l'agent d'installation
- **Aucun secret** dans le dépôt, les journaux, les messages ou les captures. `gateway.env` en `chmod 600`, propriétaire `empire`.
- **Aucun port entrant** ouvert, pas de redirection de port sur la box. `ufw` : SSH seulement.
- Ne **pas modifier le code du jeu ni du serveur** ni les migrations ; seuls les scripts de `server/deploy/staging/` et la configuration de la machine sont du ressort de l'installation. Toute modification de dépôt est proposée à Benoit.
- Ne pas changer `TICK_MS`, `WORLD_CODE`, `WORLD_SEED` après le premier démarrage sans accord de Benoit (nouveau monde).
- Idempotent : relancer `provision.sh` doit être sans danger. Ne pas supprimer la base Neon ni ses données.
- Pas de configuration inventée : en cas de doute (valeur absente, comportement inattendu), s'arrêter et demander à Benoit.

## 5. Compte rendu attendu (à rendre à Benoit)
1. Versions installées (OS, Node, Godot, cloudflared) et ressources (RAM/disque libres).
2. Résultat de chaque vérification du §3 (sortie de `check.sh` et `/healthz`).
3. Ce qui a dû être corrigé dans les scripts (diff proposé, non appliqué au dépôt sans accord).
4. Ce qui reste à faire par Benoit (BIOS « Power On après coupure », jeton, etc.).
5. Commandes d'exploitation : mise à jour `bash /opt/empire-world/server/deploy/staging/update.sh`, journaux `journalctl -u empire-gateway -f`, redémarrage `systemctl restart empire-godot empire-gateway`.
