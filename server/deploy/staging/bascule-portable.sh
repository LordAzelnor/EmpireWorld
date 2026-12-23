#!/usr/bin/env bash
# Bascule, étape 2, sur le portable : installe la sauvegarde finale de PC IDF puis met le jeu en ligne.
#   sudo bash bascule-portable.sh           à lancer après « PC IDF EST ARRÊTÉ ET SAUVEGARDÉ »
#   sudo bash bascule-portable.sh --arret   couper le jeu sur le portable et sauvegarder sa base (avant un retour sur PC IDF)
# Le tunnel n'est ouvert qu'après la vérification complète du jeu en local.
set -euo pipefail
umask 022
etape() { printf '\n== %s\n' "$1"; }
arret() { echo "ARRÊT : $1" >&2; exit 1; }
[ "$(id -u)" = 0 ] || arret "à lancer avec sudo."
[ -n "${SUDO_USER:-}" ] && [ "$SUDO_USER" != root ] || arret "à lancer avec sudo depuis votre compte habituel."
MAISON_SUDO="$(getent passwd "$SUDO_USER" | cut -d: -f6)"
SOURCE="$MAISON_SUDO/transfert-pc-idf"
CLE="$SOURCE/cle-privee.pem"
cd /
APP=/opt/empire-world
PG=/usr/lib/postgresql/18/bin
BASE=empire_staging
SYSTEMD=/etc/systemd/system
PUBLIC=https://staging.empworld.fun
JEU=(empire-postgresql empire-godot empire-gateway empire-web)
export PGHOST=/run/empire-postgresql PGPORT=55453
en_postgres() { runuser -u postgres -- "$@"; }
requete() { en_postgres "$PG/psql" -XAtq -v ON_ERROR_STOP=1 "$@"; }
# Un par un : systemctl abandonne toute la liste si un seul service n'existe pas.
coupe() { local u; for u in "$@"; do systemctl disable --now "$u" >/dev/null 2>&1 || true; ! systemctl is-active --quiet "$u" || arret "$u tourne encore : l'arrêter avant de continuer."; done; }
sante() { curl -fsS --max-time 5 "$1/healthz" 2>/dev/null || true; }

if [ "${1:-}" = --arret ]; then
  coupe empire-staging-update.timer cloudflared empire-web empire-gateway empire-godot
  install -d -m 700 /var/backups/empire-world
  COPIE="/var/backups/empire-world/base-portable-$(date +%Y%m%d-%H%M%S).dump"
  (umask 077; en_postgres "$PG/pg_dump" -Fc -d "$BASE" > "$COPIE")
  echo "Jeu arrêté sur le portable. Sa base est sauvegardée : $COPIE"
  echo "Si des joueurs ont joué sur le portable, PC IDF n'a pas ces données : restaurer cette base là-bas avant de le relancer."
  exit
fi
[ $# = 0 ] || arret "option inconnue : $1"

etape "Contrôles"
[ -f "$APP/server/src/index.js" ] && [ -f "$SYSTEMD/empire-postgresql.service" ] || arret "installation d'essai absente : lancer install-laptop.sh d'abord."
! systemctl is-active --quiet cloudflared || arret "le tunnel est déjà ouvert sur le portable."
[ -z "$(sante "$PUBLIC")" ] || arret "le jeu répond encore en ligne : PC IDF n'est pas arrêté."
[ "$(timedatectl show -p NTPSynchronized --value)" = yes ] || arret "l'horloge n'est pas synchronisée."

etape "Récupération de la sauvegarde finale"
SSH=(-i "$MAISON_SUDO/.ssh/empire_world" -o IdentitiesOnly=yes -o BatchMode=yes -o ConnectTimeout=10 -o StrictHostKeyChecking=yes -o HostKeyAlgorithms=ssh-ed25519)
[ -n "${PCIDF:-}" ] || arret "indiquer l'ancienne machine : sudo PCIDF=compte@adresse bash bascule-portable.sh"
en_perso() { runuser -u "$SUDO_USER" -- env HOME="$MAISON_SUDO" "$@"; }
NOM="$(en_perso ssh -n "${SSH[@]}" "$PCIDF" 'ls empire-world-base-*.dump.cms' | sort | tail -1)" || arret "PC IDF est injoignable."
HORODATE="${NOM#empire-world-base-}"; HORODATE="${HORODATE%.dump.cms}"
[[ "$HORODATE" =~ ^[0-9]{8}-[0-9]{6}$ ]] || arret "nom de sauvegarde inattendu."
CONFIG="empire-world-config-$HORODATE.tar.gz.cms"; DUMP="empire-world-base-$HORODATE.dump.cms"
en_perso scp -q "${SSH[@]}" "$PCIDF:$CONFIG" "$PCIDF:$DUMP" "$SOURCE/" || arret "copie des fichiers impossible."
TMP="$(mktemp -d /run/empire-bascule.XXXXXX)"
trap 'rm -rf -- "${TMP:?}"' EXIT
dechiffre() { (umask 077; openssl cms -decrypt -binary -inform DER -in "$SOURCE/$1" -inkey "$CLE" -out "$2") || arret "$1 est abîmé ou indéchiffrable."; }
dechiffre "$CONFIG" "$TMP/config.tar.gz"
dechiffre "$DUMP" "$TMP/base.dump"
install -d -m 700 "$TMP/c"; tar -xzf "$TMP/config.tar.gz" -C "$TMP/c" --no-same-owner
RELEVE="$TMP/c/releve.txt"
# Dans l'ordre du relevé : passerelle, Godot, base, Web, tunnel. Seule la base devait tourner pendant la sauvegarde finale.
ETATS="$(sed -n '/^== services actifs/,/^$/p' "$RELEVE" | sed -n '2,6p' | tr '\n' ' ')"
[ "$ETATS" = "inactive inactive active inactive inactive " ] || arret "cette sauvegarde ($HORODATE) a été faite jeu en marche : ce n'est pas la sauvegarde finale."
AGE=$(( $(date +%s) - $(date -d "${HORODATE:0:8} ${HORODATE:9:2}:${HORODATE:11:2}:${HORODATE:13:2}" +%s) ))
[ "$AGE" -lt 21600 ] || arret "la sauvegarde finale date de plus de 6 heures."
VERSION="$(sed -n '/^== version du jeu/{n;p}' "$RELEVE" | cut -d' ' -f1)"
INSTALLEE="$(runuser -u empire -- git -C "$APP" rev-parse HEAD)"
[ "$VERSION" = "$INSTALLEE" ] || arret "versions différentes (PC IDF ${VERSION:0:7}, portable ${INSTALLEE:0:7}) : relancer install-laptop.sh, puis ce script."
cmp -s "$TMP/c/var/lib/empire/.config/empire-world/admin-mfa.key" /var/lib/empire/.config/empire-world/admin-mfa.key || arret "la clé MFA diffère de celle de PC IDF."
echo "Sauvegarde finale $HORODATE, version ${VERSION:0:7}."

etape "Base de données"
systemctl stop empire-web empire-gateway empire-godot
systemctl start empire-postgresql
requete -d postgres -c "DROP DATABASE IF EXISTS ${BASE}_finale" -c "CREATE DATABASE ${BASE}_finale OWNER empire" 2>/dev/null
en_postgres "$PG/pg_restore" --no-owner --no-privileges --role=empire --single-transaction --exit-on-error -d "${BASE}_finale" < "$TMP/base.dump" || arret "restauration en échec."
requete -d "${BASE}_finale" > "$TMP/lignes" <<'SQL'
SELECT format('SELECT %L, count(*) FROM %I.%I', relname, nspname, relname)
  FROM pg_class c JOIN pg_namespace n ON n.oid = relnamespace
 WHERE relkind = 'r' AND nspname NOT IN ('pg_catalog', 'information_schema') ORDER BY 1 \gexec
SQL
sed -n '/^== lignes par table/,$p' "$RELEVE" | grep '|' > "$TMP/attendu"
diff "$TMP/attendu" "$TMP/lignes" || arret "la base restaurée diffère de celle de PC IDF."
MONDE="$(requete -d "${BASE}_finale" -c 'SELECT id, code, epoch_ms, tick_ms, last_tick FROM worlds')"
[ "$MONDE" = "$(sed -n '/^== mondes/,/^(/p' "$RELEVE" | sed -n '3p')" ] || arret "le monde restauré diffère de celui de PC IDF."
echo "$(wc -l < "$TMP/lignes") tables identiques · monde $MONDE"
# La copie d'essai est mise de côté, pas effacée.
if [ "$(requete -d postgres -c "SELECT count(*) FROM pg_database WHERE datname='$BASE'")" = 1 ]; then
  requete -d postgres -c "ALTER DATABASE $BASE RENAME TO ${BASE}_avant_$(date +%Y%m%d_%H%M%S)"
fi
requete -d postgres -c "ALTER DATABASE ${BASE}_finale RENAME TO $BASE"

etape "Passage en service : e-mails et tunnel"
rm -f /etc/systemd/system/empire-gateway.service.d/99-essai.conf /etc/empire-world/essai.env
install -d -m 700 /etc/empire-world-tunnel
install -m 600 "$TMP/c/etc/empire-world-tunnel/token" /etc/empire-world-tunnel/token
install -m 644 "$TMP/c/etc/systemd/system/cloudflared.service" "$SYSTEMD/cloudflared.service"
install -d "$SYSTEMD/cloudflared.service.d"
install -m 644 "$TMP/c/etc/systemd/system/cloudflared.service.d/50-empire-web.conf" "$SYSTEMD/cloudflared.service.d/"
systemctl daemon-reload

abandon() {
  coupe cloudflared empire-web empire-gateway empire-godot
  echo "Le jeu est arrêté sur le portable. Pour le relancer sur PC IDF : sudo bash bascule-pc-idf.sh --retour" >&2
  arret "$1"
}
systemctl start empire-godot; sleep 2; systemctl start empire-gateway empire-web
OK=""
for _ in $(seq 120); do
  S="$(sante http://127.0.0.1:8080)"
  [[ "$S" == *'"ok":true'* && "$S" == *'"godot":true'* && "$S" == *"\"build\":\"${VERSION:0:7}"* ]] && { OK=1; break; }
  sleep 1
done
[ -n "$OK" ] || { journalctl -u empire-godot -u empire-gateway -u empire-web -n 40 --no-pager; abandon "le jeu ne répond pas en local."; }
echo "En local : $S"
[ "$(curl -s -o /dev/null -w '%{http_code}' --max-time 10 -H 'Host: admin.empworld.fun' -H 'X-Forwarded-Proto: https' http://127.0.0.1:18081/)" = 200 ] || abandon "la console admin ne répond pas."

etape "Ouverture au public"
systemctl enable "${JEU[@]}" >/dev/null 2>&1
systemctl enable --now cloudflared >/dev/null 2>&1 || abandon "le tunnel ne démarre pas."
OK=""
for _ in $(seq 60); do
  S="$(sante "$PUBLIC")"
  [[ "$S" == *'"ok":true'* && "$S" == *'"godot":true'* ]] && { OK=1; break; }
  sleep 2
done
[ -n "$OK" ] || abandon "le jeu ne répond pas à l'adresse publique."
echo "En ligne : $S"

etape "Mises à jour automatiques"
bash "$APP/server/deploy/staging/setup-auto-update.sh" >/dev/null 2>&1 || echo "ATTENTION : mise à jour automatique à vérifier (journalctl -u empire-staging-update). Le jeu, lui, est en ligne."
for u in "${JEU[@]}" cloudflared empire-staging-update.timer; do echo "$u : $(systemctl is-active "$u") · au démarrage : $(systemctl is-enabled "$u")"; done
echo
echo "BASCULE TERMINÉE. Le jeu est en ligne depuis le portable. Ne pas relancer PC IDF."
