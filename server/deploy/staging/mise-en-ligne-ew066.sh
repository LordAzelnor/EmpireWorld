#!/usr/bin/env bash
# Met EW-066 en ligne sur le portable : conversion de l'horloge du monde, sous maintenance.
#   sudo bash mise-en-ligne-ew066.sh --suspendre   1. AVANT de fusionner EW-066 : coupe les mises à jour automatiques
#   sudo bash mise-en-ligne-ew066.sh               2. APRÈS la fusion dans main : prépare, coupe le jeu, convertit, contrôle, rouvre
#   sudo bash mise-en-ligne-ew066.sh --retour      revenir à l'ancienne version et à la base de la coupure
# Préparation et conversion d'essai se font jeu en marche. Tout échec avant la réouverture remet l'ancienne version.
# Procédure détaillée : docs/HORLOGE_EW066.md et docs/EW066.md.
set -euo pipefail
umask 022
etape() { printf '\n== %s · %s\n' "$(date +%T)" "$1"; }
arret() { echo "ARRÊT : $1" >&2; exit 1; }
[ "$(id -u)" = 0 ] || arret "à lancer avec sudo."
[ -z "${2:-}" ] || arret "une seule option à la fois."
cd /
APP=/opt/empire-world
NEUF=/opt/empire-world-ew066
ANCIEN=/opt/empire-world-avant-ew066
ENVJEU=/etc/empire-world/gateway.env
CADDY=/etc/empire-world-web/Caddyfile
APPLIQUEE=/var/lib/empire-staging-update/server-revision
DOSSIER=/var/backups/empire-world/ew066
WEB=/srv/empire-world-web/jeu
PG=/usr/lib/postgresql/18/bin
BASE=empire_staging
SECOURS=${BASE}_avant_ew066
LOCAL=http://127.0.0.1:8080
PASSERELLE=http://127.0.0.1:18081
PUBLIC=https://staging.empworld.fun
MAJ=empire-staging-update.timer
HEURE=3600000
export PGHOST=/run/empire-postgresql PGPORT=55453
en_empire() { runuser -u empire -- env HOME=/var/lib/empire GIT_TERMINAL_PROMPT=0 "$@"; }
en_postgres() { runuser -u postgres -- "$@"; }
requete() { en_postgres "$PG/psql" -XAtq -v ON_ERROR_STOP=1 "$@"; }
base_existe() { [ "$(requete -d postgres -c "SELECT count(*) FROM pg_database WHERE datname='$1'")" = 1 ]; }
sante() { curl -fsS --max-time 5 "$1/healthz" 2>/dev/null || true; }
attend_sante() {   # <adresse> <révision courte> <secondes>
  local s
  for _ in $(seq "$3"); do
    s="$(sante "$1")"
    if [[ "$s" == *'"ok":true'* && "$s" == *'"godot":true'* && "$s" == *"\"build\":\"$2"* ]]; then echo "$s"; return 0; fi
    sleep 1
  done
  return 1
}
revision() { en_empire git -C "$1" rev-parse HEAD; }
outil() {   # <base> <script> [arguments…] : outils EW-066, sur la base indiquée
  local url="postgresql://empire@localhost/$1?host=$PGHOST&port=$PGPORT" compte=en_empire
  # PostgreSQL n'ouvre au compte du jeu que la vraie base. Sur la copie d'essai : administrateur, avec les droits du jeu.
  if [ "$1" != "$BASE" ]; then url="postgresql://postgres@localhost/$1?host=$PGHOST&port=$PGPORT&options=-c%20role%3Dempire"; compte=en_postgres; fi
  shift
  (cd "$NEUF_OUTILS/server" && "$compte" env DATABASE_URL="$url" DIRECT_URL="$url" WORLD_ID="$MONDE_ID" WORLD_CODE="$MONDE_CODE" /usr/bin/node "$@")
}
suspend_maj() {
  systemctl disable --now "$MAJ" >/dev/null 2>&1 || true
  for _ in $(seq 300); do
    case "$(systemctl show empire-staging-update.service -p ActiveState --value)" in activating|active|deactivating) sleep 2;; *) break;; esac
  done
  ! systemctl is-active --quiet "$MAJ" || arret "les mises à jour automatiques sont encore actives."
}
stop_jeu() { local u; for u in cloudflared empire-gateway empire-godot; do systemctl stop "$u"; ! systemctl is-active --quiet "$u" || return 1; done; }

# Remet chaque élément qui a été changé, et seulement ceux-là. Peut être relancé après une coupure de courant.
retour() {
  trap - EXIT; trap '' INT TERM HUP
  set +e
  echo "Retour à l'ancienne version…" >&2
  local h; h="$(date +%Y%m%d_%H%M%S)"
  bloque() { echo "ATTENTION : $1 Le jeu reste fermé. Ne rien corriger à la main : relancer --retour ou demander de l'aide." >&2; return 1; }
  stop_jeu || { bloque "un service du jeu refuse de s'arrêter."; return 1; }
  systemctl start empire-postgresql
  if [ -d "$ANCIEN" ]; then
    { [ ! -d "$APP" ] || mv "$APP" "/opt/empire-world-ew066-echec-$h"; } && mv "$ANCIEN" "$APP" || { bloque "l'ancienne version n'a pas pu être remise."; return 1; }
  fi
  if base_existe "$SECOURS"; then
    requete -d postgres -c "SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE datname IN ('$BASE','$SECOURS')" >/dev/null
    { ! base_existe "$BASE" || requete -d postgres -c "ALTER DATABASE $BASE RENAME TO ${BASE}_echec_ew066_$h"; } &&
      requete -d postgres -c "ALTER DATABASE $SECOURS RENAME TO $BASE" || { bloque "l'ancienne base n'a pas pu être remise."; return 1; }
  fi
  [ ! -f "$ENVJEU.avant-ew066" ] || mv "$ENVJEU.avant-ew066" "$ENVJEU"
  [ ! -f "$DOSSIER/server-revision" ] || mv "$DOSSIER/server-revision" "$APPLIQUEE"
  if [ -f "$DOSSIER/Caddyfile" ]; then cp "$DOSSIER/Caddyfile" "$CADDY"; rm -f /var/backups/empire-world/ew066/Caddyfile; systemctl restart empire-web; fi
  rm -f /var/backups/empire-world/ew066/rouvert
  # Code, réglage et base doivent concorder avant toute réouverture.
  local p; p="$(requete -d "$BASE" -c 'SELECT tick_ms FROM worlds')"
  [ -n "$p" ] && [ "$p" != "$HEURE" ] && grep -qx "TICK_MS=$p" "$ENVJEU" && [ ! -e "$APP/server/scripts/ew066-clock.js" ] || { bloque "version, réglage et base ne concordent pas."; return 1; }
  systemctl start empire-godot; sleep 2; systemctl start empire-gateway empire-web
  systemctl start empire-sauvegarde.timer
  local r; r="$(revision "$APP")"
  if attend_sante "$LOCAL" "${r:0:7}" 180; then
    systemctl start cloudflared
    echo "L'ANCIENNE VERSION EST DE NOUVEAU EN LIGNE. Les mises à jour automatiques restent coupées : ne pas les réactiver tant que main contient EW-066."
    return 0
  fi
  echo "ATTENTION : l'ancienne version ne répond pas. Le tunnel reste fermé. Voir : journalctl -u empire-gateway -n 50" >&2
  return 1
}

case "${1:-}" in
  --suspendre)
    suspend_maj
    echo "MISES À JOUR AUTOMATIQUES COUPÉES. EW-066 peut être fusionnée dans main : le jeu en ligne ne bougera pas."
    exit;;
  --retour)
    [ -d "$ANCIEN" ] || base_existe "$SECOURS" || arret "aucune version précédente à remettre."
    if [ -f "$DOSSIER/rouvert" ]; then
      echo "Le jeu a rouvert avec EW-066 le $(cat "$DOSSIER/rouvert")."
      read -r -p "Tout ce qui a été joué depuis sera perdu. Taper RETOUR pour continuer : " REPONSE
      [ "$REPONSE" = RETOUR ] || arret "annulé, rien n'a changé."
    fi
    suspend_maj; retour; exit;;
  '') ;;
  *) arret "option inconnue : $1";;
esac

# ---------------------------------------------------------------- Préparation, jeu en marche
etape "Contrôles"
! systemctl is-active --quiet "$MAJ" && ! systemctl is-enabled --quiet "$MAJ" 2>/dev/null || arret "lancer d'abord : sudo bash mise-en-ligne-ew066.sh --suspendre"
for u in empire-postgresql empire-godot empire-gateway empire-web cloudflared; do systemctl is-active --quiet "$u" || arret "$u n'est pas actif."; done
[ ! -d "$ANCIEN" ] && ! base_existe "$SECOURS" || arret "une mise en ligne précédente a laissé des éléments. Si elle a échoué : --retour"
[ "$(timedatectl show -p NTPSynchronized --value)" = yes ] || arret "l'horloge du portable n'est pas synchronisée."
[ "$(df -B1 --output=avail /opt | tail -1)" -gt 5368709120 ] || arret "moins de 5 Go libres."
IFS='|' read -r MONDE_ID MONDE_CODE EPOQUE ANCIENNE TICK < <(requete -d "$BASE" -c 'SELECT id, code, epoch_ms, tick_ms, last_tick FROM worlds')
[ "$(requete -d "$BASE" -c 'SELECT count(*) FROM worlds')" = 1 ] || arret "un seul monde attendu."
[ "$ANCIENNE" != "$HEURE" ] || arret "l'horloge est déjà convertie."
[ "$(grep -c '^TICK_MS=' "$ENVJEU")" = 1 ] && grep -qx "TICK_MS=$ANCIENNE" "$ENVJEU" || arret "TICK_MS inattendu dans gateway.env."
en_empire git -C "$APP" fetch --quiet --no-tags origin main
VERSION="$(en_empire git -C "$APP" rev-parse 'FETCH_HEAD^{commit}')"; AVANT="$(revision "$APP")"
en_empire git -C "$APP" merge-base --is-ancestor "$AVANT" "$VERSION" || arret "main ne prolonge pas la version installée."
en_empire git -C "$APP" show "$VERSION:server/scripts/ew066-clock.js" 2>/dev/null | grep unlimited >/dev/null || arret "main ne contient pas encore EW-066 avec sa correction."
echo "Monde $MONDE_CODE n° $MONDE_ID, tick $TICK · version ${AVANT:0:7} -> ${VERSION:0:7}"

etape "Installation de la nouvelle version à côté (quelques minutes, jeu en marche)"
[ ! -d "$NEUF" ] || [ "$(revision "$NEUF" 2>/dev/null)" = "$VERSION" ] || mv "$NEUF" "$NEUF-ancien-$(date +%s)"
if [ ! -d "$NEUF" ]; then
  install -d -o empire -g empire "$NEUF"
  en_empire git clone --quiet --no-tags --branch main "$(en_empire git -C "$APP" remote get-url origin)" "$NEUF"
fi
[ "$(revision "$NEUF")" = "$VERSION" ] || arret "main a changé pendant la préparation : relancer."
NEUF_OUTILS="$NEUF"
(cd "$NEUF/server" && en_empire nice npm ci --omit=dev --no-audit --no-fund >/dev/null)
en_empire nice /opt/godot/godot --headless --path "$NEUF" --import >/dev/null 2>&1 || arret "import Godot en échec."
if [ ! -d "$WEB/$VERSION" ]; then
  EXPORT="$(mktemp -d /srv/empire-world-web/.export.XXXXXX)"; chmod 711 "$EXPORT"
  install -d -m 755 -o empire -g empire "$EXPORT/export"
  en_empire nice /usr/local/libexec/empire-export-firefox "$VERSION" "$EXPORT/export" >/dev/null 2>&1 || arret "export du client Web en échec."
  mv "$EXPORT/export" "$WEB/$VERSION"; rmdir "$EXPORT"
fi

copie_base() {   # <base neuve> : sauvegarde complète du jeu, restaurée et comparée
  local f="$DOSSIER/$1.dump"
  (umask 077; en_postgres "$PG/pg_dump" -Fc -d "$BASE" > "$f") || return 1
  requete -d postgres -c "DROP DATABASE IF EXISTS $1" -c "CREATE DATABASE $1 OWNER empire" 2>/dev/null || return 1
  en_postgres "$PG/pg_restore" --no-owner --no-privileges --role=empire --single-transaction --exit-on-error -d "$1" < "$f"
}
lignes() {
  requete -d "$1" <<'SQL'
SELECT format('SELECT %L, count(*) FROM %I.%I', relname, nspname, relname)
  FROM pg_class c JOIN pg_namespace n ON n.oid = relnamespace
 WHERE relkind = 'r' AND nspname NOT IN ('pg_catalog', 'information_schema') ORDER BY 1 \gexec
SQL
}
releve() {   # ce que la conversion ne doit pas changer
  requete -d "$1" <<'SQL'
SELECT 'argent', sum(cash_cents) FROM holdings;
SELECT 'sociétés', md5(string_agg(concat_ws(':', id, extra->>'xp', extra->>'level', extra#>>'{society,name}', jsonb_array_length(coalesce(extra->'employees','[]')), jsonb_array_length(coalesce(extra->'buildings','[]'))), ',' ORDER BY id)) FROM holdings;
SELECT 'stocks', md5(string_agg(t::text, ',' ORDER BY t::text)) FROM stocks t;
SELECT 'parcelles', md5(string_agg(t::text, ',' ORDER BY t::text)) FROM parcel_owners t;
SELECT 'comptes', count(*) FROM accounts;
SELECT 'annonces', count(*) FROM listings;
SQL
}
convertit() {   # <base> <coupure UTC> : schéma, réservations, horloge. Tout blocage interrompt.
  local rendu
  outil "$1" src/migrate.js || return 1
  rendu="$(outil "$1" scripts/ew066-resales.js --apply)" || return 1; echo "$rendu"
  RESTITUE="$(sed -nE 's/.*refundCents: ([0-9]+).*/\1/p' <<<"$(tr '\n' ' ' <<<"$rendu")")"
  [ -n "$RESTITUE" ] || return 1
  outil "$1" scripts/ew066-clock.js "$2" --dry-run > "$DOSSIER/horloge-$1.json" || { cat "$DOSSIER/horloge-$1.json"; return 1; }
  outil "$1" scripts/ew066-clock.js "$2" --apply-after-backup > "$DOSSIER/horloge-$1.json" || return 1
  outil "$1" scripts/ew066-clock.js "$2" --dry-run | grep '"alreadyReal": true' >/dev/null || return 1
  [ "$(requete -d "$1" -c 'SELECT tick_ms FROM worlds')" = "$HEURE" ]
}
compare() {   # <base convertie> <relevé d'avant> : identique, aux restitutions d'enchères près
  releve "$1" > "$2.apres" || return 1
  local a b; a="$(sed -n 's/^argent|//p' "$2")"; b="$(sed -n 's/^argent|//p' "$2.apres")"
  [ "$b" = $((a + RESTITUE)) ] || { echo "Argent : $a avant, $b après, $RESTITUE restitué." >&2; return 1; }
  diff <(grep -v '^argent' "$2") <(grep -v '^argent' "$2.apres")
}
utc() { date -u -d "@${1:0:-3}.${1: -3}" +%Y-%m-%dT%H:%M:%S.%3NZ; }

etape "Conversion d'essai sur une copie (jeu en marche)"
install -d -m 711 /var/backups/empire-world; install -d -m 700 "$DOSSIER"
ESSAI=${BASE}_essai_ew066
copie_base "$ESSAI" || arret "copie d'essai impossible. Le jeu n'a pas été coupé."
releve "$ESSAI" > "$DOSSIER/essai"
T="$(requete -d "$ESSAI" -c 'SELECT last_tick FROM worlds')"
convertit "$ESSAI" "$(utc $((EPOQUE + T * ANCIENNE + 1)))" || arret "la conversion d'essai est refusée (détail ci-dessus). Le jeu n'a pas été coupé."
compare "$ESSAI" "$DOSSIER/essai" || arret "la conversion d'essai change des données. Le jeu n'a pas été coupé."
requete -d postgres -c "DROP DATABASE $ESSAI"
echo "Conversion d'essai réussie, données identiques."

# ---------------------------------------------------------------- Coupure
# Attendre un moment calme : heure de jeu déjà traitée, et assez loin de la suivante.
ms() { date +%s%3N; }
for _ in $(seq 200); do
  M="$(ms)"; T="$(requete -d "$BASE" -c 'SELECT last_tick FROM worlds')"
  RESTE=$(( (M - EPOQUE) % ANCIENNE ))
  if [ "$T" = $(( (M - EPOQUE) / ANCIENNE )) ] && [ $RESTE -gt $((ANCIENNE / 30)) ] && [ $RESTE -lt $((ANCIENNE / 2)) ]; then break; fi
  RESTE=""; sleep 1
done
[ -n "$RESTE" ] || arret "le monde n'est pas à jour. Le jeu n'a pas été coupé."
annule() { trap - EXIT; echo "La mise en ligne n'a pas abouti." >&2; retour || true; exit 1; }
trap annule EXIT
trap 'exit 1' INT TERM
trap '' HUP   # une connexion SSH perdue n'interrompt pas l'opération
echec() { echo "ÉCHEC : $1" >&2; exit 1; }

etape "COUPURE DU JEU"
systemctl stop empire-sauvegarde.timer
stop_jeu || echec "un service refuse de s'arrêter."
C="$(ms)"; COUPURE="$(utc "$C")"; echo "$COUPURE" > "$DOSSIER/coupure"
T="$(requete -d "$BASE" -c 'SELECT last_tick FROM worlds')"
[ "$T" = $(( (C - EPOQUE) / ANCIENNE )) ] || echec "une heure de jeu manque avant la coupure."
echo "Coupure $COUPURE, tick $T"

etape "Sauvegarde de coupure, restaurée et comparée"
copie_base "${BASE}_verif_ew066" || echec "sauvegarde de coupure."
diff <(lignes "$BASE") <(lignes "${BASE}_verif_ew066") || echec "la sauvegarde diffère de la base."
releve "$BASE" > "$DOSSIER/avant"
diff "$DOSSIER/avant" <(releve "${BASE}_verif_ew066") || echec "la sauvegarde diffère de la base."
requete -d postgres -c "ALTER DATABASE ${BASE}_verif_ew066 RENAME TO $SECOURS"

etape "Nouvelle version et conversion"
# Le code d'abord : EW-066 refuse de démarrer sur une horloge non convertie, même si la machine redémarrait ici.
cp "$CADDY" "$DOSSIER/Caddyfile"
[ ! -f "$APPLIQUEE" ] || cp "$APPLIQUEE" "$DOSSIER/server-revision"
mv "$APP" "$ANCIEN" && mv "$NEUF" "$APP"
NEUF_OUTILS="$APP"
cp -p "$ENVJEU" "$ENVJEU.avant-ew066"
sed -i "s/^TICK_MS=.*/TICK_MS=$HEURE/" "$ENVJEU"
convertit "$BASE" "$COUPURE" || echec "conversion refusée."
compare "$BASE" "$DOSSIER/avant" || echec "la conversion a changé des données."
echo "Conversion réussie, données identiques."

etape "Démarrage et contrôles, tunnel fermé"
demarre() { systemctl restart empire-godot; sleep 2; systemctl restart empire-gateway; systemctl start empire-web; attend_sante "$LOCAL" "${VERSION:0:7}" 90; }
demarre || { journalctl -u empire-gateway -u empire-godot -n 30 --no-pager; echec "EW-066 ne répond pas."; }
echo "Second démarrage"
demarre || echec "le second démarrage échoue."
[ "$(requete -d "$BASE" -c "SELECT last_tick = floor((extract(epoch FROM now())*1000 - clock_epoch_ms) / tick_ms) FROM worlds")" = t ] || echec "le temps du monde n'est pas à jour."
[ "$(curl -s -o /dev/null -w '%{http_code}' --max-time 10 -H 'Host: admin.empworld.fun' -H 'X-Forwarded-Proto: https' "$PASSERELLE/")" = 200 ] || echec "la console admin ne répond pas."
# L'outil de mise à jour habituel publie le client Web et mémorise la version.
systemctl start empire-staging-update.service || { journalctl -u empire-staging-update -n 20 --no-pager; echec "publication du client Web."; }
[ "$(revision "$APP")" = "$VERSION" ] || echec "main a changé pendant l'opération."
[ "$(curl -s -o /dev/null -w '%{redirect_url}' --max-time 10 "$LOCAL/")" = "$LOCAL/jeu/$VERSION/" ] || echec "le client Web en service n'est pas le bon."

etape "RÉOUVERTURE"
date '+%d/%m/%Y à %H:%M:%S' > "$DOSSIER/rouvert"
trap - EXIT; trap '' INT TERM   # à partir d'ici, des joueurs peuvent jouer : plus de retour automatique
systemctl start cloudflared || true
if attend_sante "$PUBLIC" "${VERSION:0:7}" 90; then
  systemctl enable --now "$MAJ" >/dev/null 2>&1
  systemctl start empire-sauvegarde.timer empire-sauvegarde.service || echo "ATTENTION : sauvegarde à vérifier."
  echo; echo "EW-066 EST EN LIGNE. Une heure de jeu dure maintenant une heure réelle."
  echo "Gardés pour un retour : $ANCIEN, la base $SECOURS et $DOSSIER (données de joueurs en clair, à supprimer une fois la version éprouvée)."
else
  systemctl start empire-sauvegarde.timer || true
  arret "EW-066 fonctionne en local mais pas à l'adresse publique : vérifier le tunnel (journalctl -u cloudflared -n 30). Aucun retour automatique."
fi
