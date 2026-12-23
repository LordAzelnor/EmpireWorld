#!/usr/bin/env bash
# Installe Empire World sur le portable Ubuntu, en ESSAI LOCAL, depuis les deux fichiers chiffrés produits par export-pc-idf.sh.
#   sudo bash install-laptop.sh
# - Le jeu public n'est pas touché : aucun tunnel n'est installé, aucun port n'est ouvert, rien n'est lancé au démarrage.
# - Les e-mails sont coupés : la copie de la base ne peut pas écrire aux joueurs.
# - Peut être relancé : une base déjà installée est conservée telle quelle.
# La mise en service (sauvegarde à jour, tunnel, e-mails, démarrage automatique) fait l'objet d'une étape séparée.
set -euo pipefail
umask 022

etape() { printf '\n== %s\n' "$1"; }
arret() { echo "ARRÊT : $1" >&2; exit 1; }

# --- Contrôles préalables.
[ "$(id -u)" = 0 ] || arret "à lancer avec sudo."
[ -n "${SUDO_USER:-}" ] && [ "$SUDO_USER" != root ] || arret "à lancer avec sudo depuis votre compte habituel."
. /etc/os-release
[ "$ID" = ubuntu ] && [ "$(dpkg --print-architecture)" = amd64 ] || arret "ce script est prévu pour Ubuntu 64 bits (amd64)."
! systemctl is-active --quiet cloudflared || arret "le tunnel est actif : cette machine est peut-être déjà en service."
SOURCE="$(getent passwd "$SUDO_USER" | cut -d: -f6)/transfert-pc-idf"
CLE="$SOURCE/cle-privee.pem"
CONFIG="$(ls "$SOURCE"/empire-world-config-*.tar.gz.cms 2>/dev/null | sort | tail -1)" || true
DUMP="$(ls "$SOURCE"/empire-world-base-*.dump.cms 2>/dev/null | sort | tail -1)" || true
[ -f "$CLE" ] && [ -f "$CONFIG" ] && [ -f "$DUMP" ] || arret "clé ou fichiers chiffrés absents de $SOURCE."
DATE_CONFIG="${CONFIG##*config-}"; DATE_DUMP="${DUMP##*base-}"
[ "${DATE_CONFIG%%.*}" = "${DATE_DUMP%%.*}" ] || arret "la configuration et la base ne viennent pas du même export."
cd /   # le dossier personnel n'est pas lisible par les comptes de service
dechiffre() { openssl cms -decrypt -binary -inform DER -in "$1" -inkey "$CLE"; }

APP=/opt/empire-world
WEB=/srv/empire-world-web
MAISON=/var/lib/empire
PG=/usr/lib/postgresql/18/bin
DONNEES=/var/lib/empire-postgresql/18
export PGHOST=/run/empire-postgresql PGPORT=55453
BASE=empire_staging
GODOT_VERSION=4.7.2-stable
REPO=https://github.com/LordAzelnor/EmpireWorld.git
en_empire() { runuser -u empire -- env HOME="$MAISON" GIT_TERMINAL_PROMPT=0 "$@"; }
en_postgres() { (cd / && runuser -u postgres -- "$@"); }

# Secrets déchiffrés en mémoire seulement (/run est un tmpfs), effacés à la fin.
TMP="$(mktemp -d /run/empire-install.XXXXXX)"
TMPWEB=""
trap 'rm -rf -- "$TMP" ${TMPWEB:+"$TMPWEB"}' EXIT
dechiffre "$CONFIG" | tar -xzf - -C "$TMP" --no-same-owner || arret "configuration indéchiffrable."

etape "Dépôts de paquets officiels (Node 24, Caddy, cloudflared)"
export DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=l
APT=(apt-get -o DPkg::Lock::Timeout=600)
CLES=/usr/share/keyrings
curl -fsSL https://deb.nodesource.com/gpgkey/nodesource.gpg.key -o "$TMP/node.asc"
curl -fsSL https://dl.cloudsmith.io/public/caddy/stable/gpg.key -o "$TMP/caddy.asc"
curl -fsSL https://pkg.cloudflare.com/cloudflare-main.gpg -o "$TMP/cloudflare.gpg"
install -m 644 "$TMP/node.asc" "$CLES/nodesource.asc"
install -m 644 "$TMP/caddy.asc" "$CLES/caddy-stable.asc"
install -m 644 "$TMP/cloudflare.gpg" "$CLES/cloudflare-main.gpg"
echo "deb [signed-by=$CLES/nodesource.asc] https://deb.nodesource.com/node_24.x nodistro main" > /etc/apt/sources.list.d/nodesource.list
echo "deb [signed-by=$CLES/caddy-stable.asc] https://dl.cloudsmith.io/public/caddy/stable/deb/debian any-version main" > /etc/apt/sources.list.d/caddy-stable.list
echo "deb [signed-by=$CLES/cloudflare-main.gpg] https://pkg.cloudflare.com/cloudflared any main" > /etc/apt/sources.list.d/cloudflared.list
"${APT[@]}" update

etape "Paquets"
# Le jeu utilise ses propres services : empêcher le Caddy générique (port 80) et la base par défaut (port 5432) de démarrer.
[ -e /etc/systemd/system/caddy.service ] || ln -s /dev/null /etc/systemd/system/caddy.service
"${APT[@]}" install -y postgresql-common
REGLAGE_PG=/etc/postgresql-common/createcluster.conf
if grep -qE '^#?[[:space:]]*create_main_cluster' "$REGLAGE_PG"; then
  sed -i -E 's/^#?[[:space:]]*create_main_cluster.*/create_main_cluster = false/' "$REGLAGE_PG"
else
  echo 'create_main_cluster = false' >> "$REGLAGE_PG"
fi
"${APT[@]}" install -y postgresql-18 nodejs caddy cloudflared git unzip curl
[ "$(/usr/bin/node -p 'process.versions.node.split(".")[0]')" -ge 24 ] || arret "Node 24 attendu, $(/usr/bin/node -v) trouvé."

etape "Godot $GODOT_VERSION"
if [ "$(/opt/godot/godot --version 2>/dev/null | cut -d. -f1-4)" != "${GODOT_VERSION/-/.}" ]; then
  ARCHIVE="Godot_v${GODOT_VERSION}_linux.x86_64.zip"
  URL="https://github.com/godotengine/godot/releases/download/$GODOT_VERSION"
  curl -fsSL "$URL/$ARCHIVE" -o "$TMP/$ARCHIVE"
  curl -fsSL "$URL/SHA512-SUMS.txt" -o "$TMP/sommes"
  (cd "$TMP" && grep -E "[ *]$ARCHIVE\$" sommes | sha512sum -c -) || arret "empreinte de Godot incorrecte."
  unzip -oq "$TMP/$ARCHIVE" -d "$TMP"
  install -D -m 755 "$TMP/Godot_v${GODOT_VERSION}_linux.x86_64" /opt/godot/godot
  rm -f "$TMP/$ARCHIVE" "$TMP/Godot_v${GODOT_VERSION}_linux.x86_64"
fi
/opt/godot/godot --version

etape "Compte de service et configuration"
id empire >/dev/null 2>&1 || useradd --system --user-group --home-dir "$MAISON" --create-home --shell /usr/sbin/nologin empire
install -d -m 700 -o empire -g empire "$MAISON" "$MAISON/.config" "$MAISON/.config/empire-world" /etc/empire-world
MFA="$MAISON/.config/empire-world/admin-mfa.key"
[ -e "$MFA" ] || install -m 600 -o empire -g empire "$TMP$MFA" "$MFA"
# Un seul fichier de réglages : l'ancienne adresse Neon et l'ancien port sont retirés, le réglage de la base locale les remplace.
{
  grep -vE '^[[:space:]]*(export[[:space:]]+)?(DATABASE_URL|DIRECT_URL|PORT)=' "$TMP/etc/empire-world/gateway.env"
  echo; cat "$TMP/etc/empire-world-web/backend.env"
  echo; cat "$TMP/etc/empire-world-postgresql.env"
} > "$TMP/gateway.env"
for v in DATABASE_URL DIRECT_URL; do
  [ "$(grep -cE "^$v=" "$TMP/gateway.env")" = 1 ] && grep -E "^$v=" "$TMP/gateway.env" | grep -qE 'host=(/|%2F)run(/|%2F)empire-postgresql' \
    || arret "réglage $v inattendu : il devrait désigner la base locale."
done
grep -qx 'PORT=18081' "$TMP/gateway.env" || arret "port de la passerelle inattendu."
install -m 600 -o empire -g empire "$TMP/gateway.env" /etc/empire-world/gateway.env

etape "Jeu et dépendances"
install -d -o empire -g empire "$APP"
[ -d "$APP/.git" ] || en_empire git clone --quiet --branch main "$REPO" "$APP"
en_empire git -C "$APP" fetch --quiet origin main
en_empire git -C "$APP" merge --quiet --ff-only origin/main
REVISION="$(en_empire git -C "$APP" rev-parse HEAD)"
EN_LIGNE="$(curl -fsS --max-time 10 https://staging.empworld.fun/healthz | sed -nE 's/.*"build":"([0-9a-f]+)".*/\1/p')" || EN_LIGNE=""
echo "Version installée : ${REVISION:0:7} · version en ligne : ${EN_LIGNE:-inconnue}"
[ -z "$EN_LIGNE" ] || [[ "$REVISION" == "$EN_LIGNE"* ]] || arret "la version en ligne est différente : attendre la fin de la mise à jour de PC IDF."
(cd "$APP/server" && en_empire npm ci --omit=dev --no-audit --no-fund)
en_empire /opt/godot/godot --headless --path "$APP" --import > "$TMP/import.log" 2>&1 || { tail -20 "$TMP/import.log"; arret "import Godot en échec."; }

etape "Services (aucun au démarrage pendant l'essai)"
cat > /etc/systemd/system/empire-postgresql.service <<EOF
[Unit]
Description=Empire World - base PostgreSQL locale réservée au jeu
After=local-fs.target
Before=empire-gateway.service

[Service]
Type=notify
User=postgres
Group=empire
StateDirectory=empire-postgresql
StateDirectoryMode=0700
RuntimeDirectory=empire-postgresql
RuntimeDirectoryMode=0750
UMask=0077
ExecStart=$PG/postgres -D $DONNEES
ExecReload=/usr/bin/kill -HUP \${MAINPID}
KillMode=mixed
KillSignal=SIGINT
TimeoutSec=150
Restart=on-failure
RestartSec=10
NoNewPrivileges=yes
PrivateTmp=yes
PrivateNetwork=yes
ProtectHome=yes
ProtectSystem=strict
PrivateDevices=yes
ProtectControlGroups=yes
ProtectKernelModules=yes
ProtectKernelTunables=yes
RestrictAddressFamilies=AF_UNIX
RestrictRealtime=yes
RestrictNamespaces=yes

[Install]
WantedBy=multi-user.target
EOF
install -m 644 "$APP/server/deploy/empire-godot.service" "$APP/server/deploy/empire-gateway.service" /etc/systemd/system/
install -m 644 "$TMP/etc/systemd/system/empire-web.service" /etc/systemd/system/
install -d /etc/systemd/system/empire-gateway.service.d
cat > /etc/systemd/system/empire-gateway.service.d/90-postgresql-local.conf <<'EOF'
[Unit]
Wants=empire-postgresql.service
After=empire-postgresql.service

[Service]
RestartSec=10s
EOF
# Essai : ce fichier est lu en dernier et vide l'adresse du relais d'e-mail. Il sera retiré à la mise en service.
echo 'SMTP_URL=' > /etc/empire-world/essai.env
chmod 600 /etc/empire-world/essai.env
cat > /etc/systemd/system/empire-gateway.service.d/99-essai.conf <<'EOF'
[Service]
EnvironmentFile=/etc/empire-world/essai.env
EOF
systemctl daemon-reload

etape "Base de données"
systemctl stop empire-web empire-gateway empire-godot 2>/dev/null || true
if [ ! -f "$DONNEES/PG_VERSION" ]; then
  install -d -m 700 -o postgres -g empire /var/lib/empire-postgresql
  en_postgres "$PG/initdb" -D "$DONNEES" -U postgres --locale=C.UTF-8 --encoding=UTF8 --auth=peer > "$TMP/initdb.log" 2>&1 \
    || { tail -20 "$TMP/initdb.log"; arret "création de la base en échec."; }
  cat >> "$DONNEES/postgresql.conf" <<EOF

# Empire World : aucun accès réseau, socket Unix réservé au groupe empire.
listen_addresses = ''
unix_socket_directories = '$PGHOST'
port = $PGPORT
EOF
  printf '%s\n' '# Empire World : identité garantie par le compte système.' 'local all postgres peer' "local $BASE empire peer" > "$DONNEES/pg_hba.conf"
fi
systemctl restart empire-postgresql
requete() { en_postgres "$PG/psql" -XAtq -v ON_ERROR_STOP=1 "$@"; }
[ "$(requete -d postgres -c "SELECT count(*) FROM pg_roles WHERE rolname='empire'")" = 1 ] || requete -d postgres -c 'CREATE ROLE empire LOGIN'
if [ "$(requete -d postgres -c "SELECT count(*) FROM pg_database WHERE datname='$BASE'")" = 1 ]; then
  echo "La base $BASE existe déjà : conservée telle quelle."
else
  # Restaurée sous un nom provisoire : une restauration interrompue ne peut pas passer pour la base du jeu.
  requete -d postgres -c "DROP DATABASE IF EXISTS ${BASE}_provisoire" -c "CREATE DATABASE ${BASE}_provisoire OWNER empire"
  dechiffre "$DUMP" | en_postgres "$PG/pg_restore" --no-owner --no-privileges --role=empire --single-transaction --exit-on-error -d "${BASE}_provisoire" \
    || arret "restauration en échec."
  requete -d "${BASE}_provisoire" > "$TMP/lignes" <<'SQL'
SELECT format('SELECT %L, count(*) FROM %I.%I', relname, nspname, relname)
  FROM pg_class c JOIN pg_namespace n ON n.oid = relnamespace
 WHERE relkind = 'r' AND nspname NOT IN ('pg_catalog', 'information_schema') ORDER BY 1 \gexec
SQL
  sed -n '/^== lignes par table/,$p' "$TMP/releve.txt" | grep '|' > "$TMP/attendu"
  # Le relevé précède la sauvegarde de quelques secondes, jeu en marche : un petit écart est signalé sans bloquer.
  if diff "$TMP/attendu" "$TMP/lignes"; then echo "Base restaurée : $(wc -l < "$TMP/lignes") tables, nombre de lignes identique."
  else echo "Base restaurée, avec les écarts ci-dessus (< relevé, > base)."; fi
  requete -d postgres -c "ALTER DATABASE ${BASE}_provisoire RENAME TO $BASE"
fi

etape "Client Web (quelques minutes)"
MODELE="$MAISON/.local/share/godot/export_templates/4.7.2.stable/web_nothreads_release.zip"
en_empire mkdir -p "$(dirname "$MODELE")"
[ -s "$MODELE" ] || install -m 600 -o empire -g empire "$TMP$MODELE" "$MODELE"
install -d -m 755 /usr/local/libexec "$WEB" "$WEB/jeu"
install -m 755 "$APP/server/deploy/staging/export-firefox.sh" /usr/local/libexec/empire-export-firefox
if [ ! -d "$WEB/jeu/$REVISION" ]; then
  TMPWEB="$(mktemp -d "$WEB/.export.XXXXXX")"; chmod 711 "$TMPWEB"
  install -d -m 755 -o empire -g empire "$TMPWEB/export"
  (cd / && en_empire /usr/local/libexec/empire-export-firefox "$REVISION" "$TMPWEB/export") > "$TMP/export.log" 2>&1 \
    || { tail -20 "$TMP/export.log"; arret "export du client Web en échec."; }
  mv "$TMPWEB/export" "$WEB/jeu/$REVISION"
fi
install -d -m 755 /etc/empire-world-web
sed -E "s#^(    vars game_release )/jeu/[0-9a-f]+/\$#\1/jeu/$REVISION/#" "$TMP/etc/empire-world-web/Caddyfile" > "$TMP/Caddyfile"
[ "$(grep -c "^    vars game_release /jeu/$REVISION/\$" "$TMP/Caddyfile")" = 1 ] || arret "Caddyfile inattendu."
XDG_CONFIG_HOME="$TMP" XDG_DATA_HOME="$TMP" caddy validate --config "$TMP/Caddyfile" --adapter caddyfile > "$TMP/caddy.log" 2>&1 \
  || { tail -20 "$TMP/caddy.log"; arret "Caddyfile refusé."; }
install -m 644 "$TMP/Caddyfile" /etc/empire-world-web/Caddyfile

etape "Démarrage de l'essai local"
systemctl restart empire-godot
sleep 2
systemctl restart empire-gateway
systemctl restart empire-web
SANTE=""
for _ in $(seq 60); do
  SANTE="$(curl -fsS --max-time 3 http://127.0.0.1:8080/healthz 2>/dev/null)" || SANTE=""
  [[ "$SANTE" == *'"ok":true'* && "$SANTE" == *'"godot":true'* ]] && break
  SANTE=""; sleep 1
done
if [ -z "$SANTE" ]; then
  journalctl -u empire-postgresql -u empire-godot -u empire-gateway -u empire-web -n 40 --no-pager
  arret "le jeu ne répond pas en local."
fi
echo "$SANTE"
systemctl is-active empire-postgresql empire-godot empire-gateway empire-web
# La page Web vise toujours l'adresse publique (empire/data/online.json) : elle ne permet pas de jouer sur cette copie.
echo "Page du jeu : HTTP $(curl -sSL -o /dev/null -w '%{http_code}' --max-time 10 http://127.0.0.1:8080/)"
echo "Console admin : HTTP $(curl -sS -o /dev/null -w '%{http_code}' --max-time 10 -H 'Host: admin.empworld.fun' -H 'X-Forwarded-Proto: https' http://127.0.0.1:18081/)"

echo
echo "INSTALLATION D'ESSAI TERMINÉE. Le jeu public tourne toujours sur PC IDF."
