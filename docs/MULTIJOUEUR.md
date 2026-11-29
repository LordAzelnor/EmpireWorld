# Premier monde multijoueur persistant

Deux joueurs (mobile ou PC) rejoignent **le même monde**, qui continue de tourner sans eux. Le serveur décide ; les écrans affichent le dernier état validé.

```
 Téléphone / PC  ──HTTPS (sessions, commandes, état)──┐
 (Godot, RemoteAuthority) ◄─WSS (événements en direct)─┤
                                                       ▼
                                          Caddy (TLS) → Passerelle Node (Express, ws, pg)
                                                           │            │
                                          TCP local 127.0.0.1           │ SQL (une transaction par commande)
                                                           ▼            ▼
                                       Serveur de monde Godot      PostgreSQL (Neon / local)
                                       (règles du dépôt, headless) 
```

- **Les règles économiques restent dans Godot** (`empire/core`, `LocalAuthority`) : la passerelle ne calcule rien. Une règle est écrite une seule fois ; la vente entre joueurs passe par `TradeRules` + `LocalAuthority.apply_player_sale/apply_player_purchase`.
- **Le client ne parle qu'au service de jeu** (HTTPS/WSS). Vercel ne sert que le site et le back-office (lecture de `GET /v1/market`).
- **PostgreSQL fait foi.** Godot décide en mémoire, la passerelle valide en base dans une transaction, *puis* confirme et diffuse. En cas d'échec, Godot revient à l'état d'avant (`revert`) et se recharge depuis la base.
- **Le jeu démarre en ligne par défaut** (monde persistant). Au lancement : session gardée sur l'appareil → le monde s'ouvre directement ; sinon écran de connexion. **Aucun repli silencieux en solo** : si le serveur est injoignable, l'écran de connexion s'affiche avec le message « serveur injoignable » et on réessaie. Le solo (`LocalAuthority`, sauvegarde v3) n'est plus qu'un outil de développement : drapeau `--solo`.
- **Adresse du serveur**, par ordre de priorité : `--solo` (force le solo) › `--server URL` › variable `EMPIRE_SERVER` › réglage `server_url` › `res://empire/data/online.json` (valeur livrée avec le jeu ; aujourd'hui `https://staging.empworld.fun`).
- **Session sur l'appareil** : `user://online_session.json` (adresse, pseudo, jeton de session — jamais le mot de passe). Supprimé à la déconnexion ou si le serveur refuse le jeton (401 → retour à l'écran de connexion). `--user` explicite ignore la session gardée.

## 1. Démarrer en local (deux développeurs ou deux fenêtres)

Prérequis : Node ≥ 20, Godot 4.7 (le même binaire sert de client et de serveur), aucune installation de PostgreSQL requise.

```bash
cd server
npm install
cp .env.example .env            # adapter GODOT_BIN (chemin de l'exécutable Godot) et GODOT_PROJECT (racine du projet)
```

Cinq terminaux (ou lancer les trois premiers en arrière-plan) :

```bash
# 1. PostgreSQL 17 local, persistant (server/.data/pg), 127.0.0.1:55432 — OU : docker compose up -d
npm run db:local
# 2. Migrations (versionnées, prisma/migrations/*) — le service les applique aussi au démarrage si AUTO_MIGRATE=1
npm run migrate
# 3. Serveur de monde Godot (écoute 127.0.0.1:47001, jamais exposé)
npm run godot
# 4. Passerelle HTTPS/WSS sur http://127.0.0.1:8080
npm start
# 5. Deux clients (depuis la racine du projet, deux fenêtres) :
godot --path . -- --server http://127.0.0.1:8080 --user alice --password motdepasse-alice --register
godot --path . -- --server http://127.0.0.1:8080 --user bruno --password motdepasse-bruno --register
```

- `--register` crée le compte (à la première fois) ; sans lui, c'est une connexion. Sans `--user/--password`, la session gardée est reprise, sinon l'écran de connexion s'affiche (pseudo + mot de passe, « Se connecter » / « Créer le compte »). Après une première connexion, `godot --path .` suffit (adresse par défaut : `online.json`).
- `--server URL` peut être remplacé par la variable d'environnement `EMPIRE_SERVER` ; `--solo` lance le mode local de développement. Les outils de test et de capture (`run_ui_tests`, `screenshot`, `tut_tour`) forcent `online_default=false` pour rester hors ligne.
- Deux développeurs : l'un lance les étapes 1 à 4, l'autre met l'adresse de la machine dans `--server` (ou chacun a sa pile locale). Pour repartir de zéro : supprimer `server/.data/pg`.
- Pour voir la production et les ventes en quelques secondes : `TICK_MS=3000` dans `.env` (un tick = 1 h de jeu ; 150000 ms en réel). **Fixé à la création du monde** ; changer ensuite nécessite un monde neuf.

Parcours graphique complet à deux comptes (captures dans `$OUT`) : `server/scripts/ui-journey.sh` (voir l'en-tête du script ; `xvfb-run` requis).

## 2. Ce que le client fait

| Élément | Où | Rôle |
|---|---|---|
| `RemoteAuthority` | `empire/net/authority/remote_authority.gd` | Même interface que `LocalAuthority`. File de commandes, un `command_id` stable par action, réessais sans doublon, état = dernier état validé, événements WSS, curseur de reprise. |
| `RemoteNet` | `…/remote_net.gd` | HTTPRequest + WebSocketPeer (aucune règle). |
| `Authority.send(cmd, on_done)` | `empire/services/authority.gd` | Envoi non bloquant. Solo : le callback part tout de suite. En ligne : après la réponse **et** la mise à jour de l'état affiché. |
| `LoginScreen` | `empire/ui/login_screen.gd` | Connexion/création de compte, motifs de refus lisibles. |
| Bandeau HUD | `Hud.set_connection` | « Reconnexion au monde… », « Envoi en cours… », « n actions en attente ». Rien d'affiché quand tout va bien. |
| `GameClock` | `empire/services/game_clock.gd` | Heure de jeu et compte à rebours calés sur l'horloge **du serveur** (décalage mesuré), pas sur celle du téléphone. |

Comportement :

- Une commande reste « en attente » tant que le serveur n'a pas répondu définitivement ; coupure réseau, 5xx ou 429 → même `command_id` rejoué (jamais déclarée refusée à tort). Refus définitifs (`reason`) : affichés par `_reason_text` (`listing_gone`, `quantity_unavailable`, `parcel_taken`, `command_conflict`…).
- Le client rejoue les événements manqués depuis son curseur (les 30 plus récents sont notifiés) ou reçoit un état neuf si le trou est trop grand.
- Les annonces publiques d'autres joueurs arrivent dans `foreign_listings` (vendeur « autre joueur ») ; les parcelles des autres sociétés dans `world_owners` (carte, fiche parcelle). Soldes, stocks, résultats : seulement pour le compte concerné.

### Numéro de version (bas à droite du jeu)
Le coin bas-droite affiche `v0.1.0 (abc1234)` en solo et `v0.1.0 (abc1234) · serveur v0.1.0 (def5678)` en ligne : le numéro vient de `empire/data/version.json` (à incrémenter à la main), l'identifiant de build du commit git. **Avant chaque export** (Android, Web…), lancer `tools/stamp-build.ps1` (Windows) ou `tools/stamp-build.sh` : il écrit `empire/data/build.json` (ignoré par git ; « + » = changements non commités). Sans ce fichier (éditeur) : `(dev)`. Le serveur annonce sa version et son build dans `/healthz` et `/v1/world` (build = variable `BUILD_ID` ou commit git du dépôt). Si le téléphone n'affiche pas le même build que l'éditeur, c'est une ancienne exportation.

### Voir les autres joueurs
L'état renvoyé à chaque joueur contient `world_players` : le **profil public** des autres sociétés fondées (`WorldHost.public_players`, mêmes champs que le Classement : nom, niveau, fortune, valeur des entreprises, chiffre d'affaires, entreprises, parcelles ; rien de privé). En ligne, le Classement, la recherche et les fiches Social (`_all_rank_entries`) affichent ces vrais joueurs à la place des sociétés simulées (solo inchangé). `Proposer un contrat` n'est proposé que pour une société simulée : les contrats entre joueurs ne sont pas encore branchés en ligne. Pas de présence « connecté » pour l'instant.

## 3. Protocole (résumé)

| Route | Rôle |
|---|---|
| `GET /healthz` | Santé (tick, lien Godot). |
| `GET /v1/world` | Graine, horloge (`epoch_ms`, `tick_ms`, `server_time_ms`). |
| `POST /v1/auth/register` · `login` · `logout` | Compte (scrypt), session par jeton (hash SHA-256 en base), limite par IP. |
| `GET /v1/sync?after=N` | État privé complet + événements après le curseur `N` (`reset:true` si curseur invalide ou trou > 1000). `after=-1` : état neuf sans historique. |
| `POST /v1/commands` | `{command_id, type, payload}` → `{accepted, reason, events, cursor, replayed}`. **L'entreprise est celle de la session** (jamais lue dans la requête). |
| `GET /v1/market` | Annonces ouvertes (public, lu en base validée) pour le site. |
| `WSS /v1/live` | 1er message `{type:"auth", token, after}` → `update` {cursor, tick, server_time_ms, events, state, deadlines}. `ping`/`pong` toutes les 20 s côté client, 25 s côté serveur. Diffusé **uniquement après validation en base**. |

Idempotence : `commands(world_id, account_id, command_id)` conserve le résultat d'origine (rejeu après redémarrage compris). Même id avec un autre contenu → `409 command_conflict`.

## 4. Données (migrations `server/prisma/migrations`)

`0001` comptes, mondes, sociétés · `0002` entreprises, parcelles (`PRIMARY KEY (world_id, parcel_id)`), stocks par entrepôt, annonces · `0003` commandes (résultats durables) et journal d'événements (`seq` continu par monde) · `0004` échéances. Argent en **centimes entiers**, stocks en unités entières, énergie en millièmes ; chaque ligne porte `world_id` + société (les identifiants du solo se répètent d'une société à l'autre).

Les migrations sont au format Prisma (`prisma migrate deploy` fonctionne) ; `src/migrate.js` les applique sans le moteur Prisma (même table `_prisma_migrations`).

**Achat entre joueurs** (`BuyListing`) : une seule transaction — verrou du monde, verrous des sociétés (ordre croissant), `SELECT … FOR UPDATE` de l'annonce, contrôle quantité/prix/fonds, `UPDATE` conditionnels (`qty >= n`, `cash >= coût`), comparaison avec la décision de Godot (écart = `Desync`, rien n'est validé), puis lignes, résultat et événements. Deux acheteurs sur le dernier lot : un seul gagne, l'autre garde son argent et reçoit `listing_gone`. L'acquisition d'une parcelle est protégée en dernier ressort par la clé primaire.

## 5. Monde hors ligne

Le service pilote l'horloge (`tick = ⌊(maintenant − epoch) / tick_ms⌋`), stocke le dernier tick traité (`worlds.last_tick`) et les échéances (`deadlines`). Au redémar­rage : chargement depuis la base, puis rattrapage par lots de 24 ticks, chaque lot validé atomiquement. Les échéances dépassées sont réglées **une seule fois**, dans l'ordre des ticks ; la production crédite le bon entrepôt même si le propriétaire est absent (plafond d'entrepôt respecté). Le téléphone affiche les compte à rebours sur l'heure du serveur.

## 6. Déployer sur un VPS (Neon + TLS + redémarrage automatique)

Staging prêt à installer : **`docs/STAGING.md`** (scripts dans `server/deploy/staging/`). Exemples sans secret dans `server/deploy/` : `Caddyfile.example`, `empire-godot.service`, `empire-gateway.service`, `gateway.env.example`.

1. **DNS** : le domaine (Infomaniak) délègue le DNS à Cloudflare ; `play.exemple.fr` → IP du VPS (enregistrement A/AAAA). Nuage orange accepté (WSS OK, délai d'inactivité 100 s < nos pings de 25 s) ; en cas de doute, mode « DNS seul ». R2 ne sert pas au service de jeu (ressources/exports éventuels).
2. **Neon** : base `empire`, région proche du VPS, **autosuspension désactivée** (sinon premier démarrage lent). `DATABASE_URL` = URL *pooled*, `DIRECT_URL` = URL *direct* (migrations), `?sslmode=require`. Le service n'utilise aucune fonction de session (pas de verrou consultatif, requêtes sans état nommé) : prévu pour le pooler en mode transaction — **à confirmer sur Neon** (non testé ici, voir §8).
3. **VPS** (Ubuntu) : utilisateur `empire`, Node ≥ 20, binaire Godot 4.7 dans `/opt/godot/godot`, dépôt dans `/opt/empire-world`, puis :
   ```bash
   cd /opt/empire-world/server && npm ci --omit=dev
   sudo install -d -m 700 -o empire /etc/empire-world && sudo cp deploy/gateway.env.example /etc/empire-world/gateway.env   # puis éditer (Neon)
   sudo cp deploy/empire-*.service /etc/systemd/system/ && sudo systemctl daemon-reload
   sudo systemctl enable --now empire-godot empire-gateway
   ```
4. **TLS** : `apt install caddy`, copier `deploy/Caddyfile.example` dans `/etc/caddy/Caddyfile` (adapter le domaine), `systemctl reload caddy`. Caddy obtient le certificat tout seul ; la passerelle n'écoute que `127.0.0.1:8080` (`TRUST_PROXY=1`). Pare-feu : 80/443 seulement.
5. **Redémarrage automatique** : `Restart=always` sur les deux unités ; la passerelle se reconnecte à Godot, recharge le monde depuis la base et rattrape les ticks manqués (voir §5). Un crash de Godot **ou** de la passerelle ne perd aucune commande validée.
6. **Migrations** : `AUTO_MIGRATE=1` les applique au démarrage ; sinon `npm run migrate` (ou `prisma migrate deploy` avec `DIRECT_URL`) dans le déploiement.
7. **Contrôle** : `curl https://play.exemple.fr/healthz`, puis un client avec `--server https://play.exemple.fr`.

## 7. Tests

| Commande | Contenu | Résultat |
|---|---|---|
| `cd server && npm test` | Pile réelle (PostgreSQL embarqué + Godot headless + service) : parcours à deux, concurrence (2 acheteurs, garde SQL, clé primaire), reprise (réponse perdue, panne entre SQL et diffusion + redémarrage complet), monde vide (déconnexion, arrêt du serveur au-delà d'une échéance), isolation, **client Godot réel** | 10 tests |
| `godot --headless --path . --script res://empire/tests/run_multi_tests.gd` | Monde partagé (WorldHost, codec SQL, revert, rattrapage) | 86 vérifications |
| `…run_tests.gd` / `…run_ui_tests.gd` | Règles et interface existantes | 1603 / 266 |
| `…run_solo_reload_tests.gd` | Solo : sauvegarde v3 rechargée, parcours local | 16 |

Injection de pannes (jamais en production) : `EMPIRE_FAULT=drop_response:BuyListing` ou `crash_after_commit:BuyListing`.

## 8. Reste à vérifier (hors de cet environnement)

- **Mobile** : le client en ligne n'a été joué qu'en PC (bureau, rendu logiciel). À essayer sur téléphone : export Android avec `--server https://…` (ou `EMPIRE_SERVER`), permission Internet, reprise après mise en veille / changement de réseau (WSS coupée puis rétablie), lisibilité du bandeau de connexion en paysage compact, saisie du mot de passe au clavier tactile.
- **VPS** : unités systemd, Caddy et certificat, pare-feu, arrêt/redémarrage brutal de la machine ; WSS à travers Cloudflare (nuage orange).
- **Neon** : migrations via l'URL *direct*, exécution via l'URL *pooled* (transactions `FOR UPDATE`), latence VPS ↔ Neon, comportement après autosuspension ; `schema.prisma` et `prisma migrate deploy` n'ont pas pu être exécutés ici (moteur Prisma non téléchargeable) — les migrations SQL, elles, sont appliquées et testées par `src/migrate.js`.
- **Charge** : un seul monde, un verrou par monde ; la diffusion envoie l'état complet à chaque mise à jour (simple, à optimiser avant de grandes parties).

## 9. Choix de jugement à confirmer

- Pas de frais de marché ni de bonus de revenu sur les ventes entre joueurs (règle économique non précisée) ; le flux de ventes PNJ s'applique toujours aux annonces des joueurs.
- Les cartes employé ne s'échangent pas entre joueurs en ligne (`employee_trade_unavailable`) ; `ResetGame` est refusé en ligne (`unsupported_online`).
- Les annonces d'autres joueurs ont un identifiant de vue (`société × 1 000 000 000 + id local`) pour ne pas entrer en collision avec les identifiants locaux.
- Les dates des commandes quotidiennes (`CheckIn`, `ClaimDaily`) sont celles du serveur.
- Pas de résumé « Pendant ton absence » en ligne : les événements manqués (30 derniers) sont notifiés au retour.
