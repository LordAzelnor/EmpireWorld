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
godot --path . -- --server http://127.0.0.1:8080 --user alice --password motdepasse-alice --register --email alice@example.test --company Atlas
godot --path . -- --server http://127.0.0.1:8080 --user bruno --password motdepasse-bruno --register --email bruno@example.test --company Boréal
```

- `--register` crée le compte (à la première fois) ; sans lui, c'est une connexion. Sans `--user/--password`, la session gardée est reprise, sinon l'écran de connexion s'affiche (pseudo + mot de passe, « Se connecter » / « Créer le compte »). Après une première connexion, `godot --path .` suffit (adresse par défaut : `online.json`).
- `--server URL` peut être remplacé par la variable d'environnement `EMPIRE_SERVER` ; `--solo` lance le mode local de développement. Les outils de test et de capture (`run_ui_tests`, `screenshot`, `tut_tour`) forcent `online_default=false` pour rester hors ligne.
- Deux développeurs : l'un lance les étapes 1 à 4, l'autre met l'adresse de la machine dans `--server` (ou chacun a sa pile locale). Pour repartir de zéro : supprimer `server/.data/pg`.
- EW-066 utilise `TICK_MS=3600000`. Les mondes existants requièrent une [bascule contrôlée](HORLOGE_EW066.md). Les horloges accélérées sont réservées aux tests isolés.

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

### Versions dans Paramètres → Général
En bas de l’onglet **Général**, le jeu affiche la version du client, par exemple `v0.1.42 (abc1234)`. En ligne, il ajoute la version du serveur, par exemple `· serveur v0.1.42 (def5678)`.

Les deux premiers nombres viennent de `empire/data/version.json`. Le dernier correspond au nombre de commits du dépôt (`git rev-list --count HEAD`). Dans l’éditeur, Godot utilise `empire/data/build.json` si le compteur y figure. À défaut, il lit Git directement.

Si un ancien export Web contient le commit sans le compteur, Général reprend le numéro du serveur uniquement lorsque le commit Git, la version majeure et la version mineure correspondent. Le compteur inclus dans le client reste prioritaire.

Avant un export manuel, lancer `tools/stamp-build.ps1` sous Windows ou `tools/stamp-build.sh` pour actualiser ce fichier ignoré par Git. Un `+` après le commit signale des changements locaux. Le staging génère le fichier à chaque export. Le serveur calcule sa version à partir de `package.json` et du nombre de commits, avec les éventuelles valeurs de `BUILD_COUNT` et `BUILD_ID`. Il l’annonce dans `/healthz` et `/v1/world`.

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
| `GET /v1/worlds` | Mondes proposés : nom, adresse, vitesse, ouverture, joueurs, parcelles libres. Avec une session : progression du compte dans chaque monde. Chiffres publics gardés 10 s. |
| `POST /v1/worlds/join` | Le compte de la session entre dans ce monde. Une société neuve y est créée ; un second appel ne crée rien. |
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

- Sur le marché de marchandises, chaque exécution prélève la commission acheteur et vendeur de `empire/data/sales.json`. Le serveur journalise les deux frais avec le mouvement de stock. Les acheteurs PNJ continuent de prendre des lots. [Règlement et exemples](ATELIER_FONCIER.md)
- Les cartes employé s'échangent entre joueurs en ligne (annonce publique avec la carte, achat par `BuyListing` d'un identifiant de vue, vendeur payé au prix plein, garde SQL identique aux produits avec qté 1). Il n'y a ni annonce d'employé PNJ ni acheteur PNJ d'employé en ligne ; les employés viennent de l'employé de départ, des missions (`ClaimMission`, `empire/data/missions.json`) et, plus tard, de la boutique premium. `ResetGame` est refusé en ligne (`unsupported_online`).
- Les annonces d'autres joueurs ont un identifiant de vue (`société × 1 000 000 000 + id local`) pour ne pas entrer en collision avec les identifiants locaux.
- Les dates des commandes quotidiennes (`CheckIn`, `ClaimDaily`) sont celles du serveur.
- Pas de résumé « Pendant ton absence » en ligne : les événements manqués (30 derniers) sont notifiés au retour.

## Messagerie du monde

**Interface du tchat** (`chat_dock.gd`, `chat_thread.gd`) : un seul tiroir à gauche (languette, ou une notification de message dans la cloche du HUD), thème Atlas, avec deux onglets. **Général** : le canal du monde. **Privé** : la liste des conversations (avatar, pseudo, aperçu, pastille de non-lus), puis la conversation ouverte avec « ‹ Conversations » pour revenir. Chaque message montre l'avatar rond du joueur (`AvatarAtlas.badge`, repeint quand les profils changent) et son pseudo ; vos propres messages sont en vert ; les mentions « @pseudo » sont en gras (`ChatThread.mention_bbcode`), et en couleur d'accent quand elles vous visent. Un appui en dehors du tiroir le ferme (sans traverser vers la carte), comme pour les modales (`ModalBackdrop`) ; Échap / Retour ferme ou revient à la liste. Capture hors ligne : `tools/screenshot.gd --chat-demo general|private|thread`.

La fiche Social et la recherche ouvrent un MP par l’identifiant stable de la société dans `world_players`. La cloche de notifications en haut à droite signale les messages privés non lus (une entrée par conversation, y compris pendant une absence) et ouvre la conversation au clic ; la liste des discussions reste dans l'onglet Privé du tchat. La languette à gauche ouvre le tchat du monde. Chaque envoi accepte jusqu’à 500 caractères et un auteur peut envoyer huit messages en dix secondes, privé et global confondus.

Dans le tchat du monde, saisir `@` propose les pseudos des autres joueurs connectés. La sélection complète le pseudo au curseur. Une mention affiche une pastille `@` sur la languette de son destinataire jusqu’à la lecture du message. Cette lecture est synchronisée entre ses appareils.

Depuis la racine du dépôt, dans l’environnement PostgreSQL de la passerelle, appliquer les migrations `0005_messagerie` et `0006_mentions_globales` avec la connexion directe habituelle.

```sh
cd server && npm run migrate
```

- Le monde vient de la passerelle et l’auteur de la session. Pour deux passerelles qui partagent une base, configurer un couple `WORLD_ID` / `WORLD_CODE` distinct par monde ainsi qu’un processus Godot par monde. Le monde existant garde l’identifiant 1.
- Pour proposer plusieurs mondes aux joueurs, donner la même variable `WORLDS` à chaque passerelle : `[{"id":1,"name":"Serveur 1","url":"https://…"},{"id":2,…}]`. Les adresses sont en HTTPS. Sans cette variable, seul le monde de la passerelle est proposé. Un client Web demande aussi que l’origine du site figure dans `CORS_ORIGINS` de chaque passerelle. Comptes et sessions sont communs ; société, parcelles et ducats sont propres à chaque monde.
- `GET /v1/chat/inbox` retourne les correspondants, le dernier aperçu et les non-lus. `GET /v1/chat/{global|holding_id}` retourne les trente derniers messages en ordre chronologique. Les paramètres exclusifs `before` et `after` paginent les échanges selon leur identifiant serveur.
- Un POST sur le canal transmet `body` et `send_id`. Un réessai reprend le même identifiant. La paire canonique des deux sociétés est calculée en base. Un POST sur `/v1/chat/{holding_id}/read` transmet les identifiants visibles dans ce fil. Cela permet de garder non lus les messages d’une page encore hors écran.
- La connexion WSS existante envoie les trames `chat_message` après commit aux participants ou au monde. Les autres sessions du lecteur reçoivent aussi `chat_read`. La reconnexion recharge la boîte et rattrape le canal ouvert par HTTP. Le journal de simulation est indépendant.

### Vérifications de cette livraison

| Parcours exercé | Résultat |
|---|---|
| Firefox PC et Chromium en paysage, deux sessions de jeu distinctes | Fiche Social, premier MP, réponse en direct, retour à la fiche et réouverture avec historique. L’arrivée d’un message global a conservé le brouillon et le destinataire privés. Le tiroir s’ouvre sur la carte et dans Entreprises. |
| Trois correspondants, boîte ouverte sur un client tactile simulé | Pastille 3 à la connexion, 3 dans la liste, 1 après le fil à deux messages, puis disparition après l’autre fil. Un envoi global laisse le total à zéro. |
| Historique privé de 62 messages dans Firefox | Le chargement de trente messages supplémentaires a gardé le même message à la même hauteur. Une arrivée pendant la lecture a proposé le retour au plus récent. |
| Coupure de la réponse HTTP après écriture en base | Le jeu conserve le texte et son identifiant. « Réessayer » confirme l’unique copie. |
| PostgreSQL temporaire, passerelles Node et Godot | Envoi au destinataire déconnecté, lecture après reconnexion, redémarrage, idempotence, limites, confidentialité du direct et du rattrapage. Deux mondes sur la même base isolent leur tchat global. |
| Carte en 1920 × 1080 et 844 × 390 | Butées ouest et est à trois zooms, lancer diagonal, retour inverse, redimensionnement, animation et sélection de la parcelle la plus à l’est. Pour 120 mouvements consécutifs en butée ouest, le signal de dessin de la carte est passé de 120 à 0 dans les deux formats. |

Cette mesure portait sur l’ancienne carte. Depuis EW-068, `run_map_bounds_tests.gd` contrôle les butées et le dessin réutilisé de la carte d’un continent.

### Saisie sur le Web mobile

Le HTML du staging au commit `7a7b25a` servait `experimentalVK: false`. Sur les exports Web de diagnostic Godot 4.7.2, les moteurs Chromium et WebKit en profil tactile gardaient un `LineEdit` en édition alors que le document ciblait un `div`. Une insertion de texte du navigateur laissait les deux champs vides. L’export corrigé cible un `input` de type `text` ou `password`. Les observations de focus, d’édition et de changement ont été recueillies sans journaliser les valeurs du formulaire.

Sur Linux, les deux moteurs en profil tactile ont validé l’insertion, l’effacement, la correction, le masquage du mot de passe, la création du compte et la ressaisie sur pseudo prérempli après révocation de la session. Le collage a été exercé dans Chromium et Tab puis Entrée dans Firefox PC. Le bouton de connexion et le compositeur du tchat ont aussi été testés dans une surface réduite en paysage. Les claviers logiciels d’un téléphone Android et d’un iPhone physiques restent à vérifier dans les navigateurs des joueurs. [Options du clavier Web Godot 4.7](https://docs.godotengine.org/en/4.7/classes/class_editorexportplatformweb.html)
