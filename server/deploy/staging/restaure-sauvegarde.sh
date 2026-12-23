#!/usr/bin/env bash
# Remet la base d'une sauvegarde sur le portable. LE JEU REVIENT À L'ÉTAT DE CETTE SAUVEGARDE.
#   1. Sur le PC Windows : recupere-sauvegardes.ps1 -Ouvrir <fichier>, puis copier base.dump sur le portable.
#   2. Sur le portable : sudo bash restaure-sauvegarde.sh base.dump
# La base en place n'est pas effacée : elle est renommée empire_staging_avant_<date>.
set -euo pipefail
arret() { echo "ARRÊT : $1" >&2; exit 1; }
[ "$(id -u)" = 0 ] || arret "à lancer avec sudo."
[ $# = 1 ] && [ -f "$1" ] || arret "indiquer le fichier base.dump."
DUMP="$(realpath "$1")"; cd /
PG=/usr/lib/postgresql/18/bin; BASE=empire_staging
export PGHOST=/run/empire-postgresql PGPORT=55453
requete() { runuser -u postgres -- "$PG/psql" -XAtq -v ON_ERROR_STOP=1 "$@"; }
sante() { curl -fsS --max-time 5 http://127.0.0.1:8080/healthz 2>/dev/null || true; }
systemctl start empire-postgresql
# Tout est restauré à côté, jeu en marche : une sauvegarde abîmée n'a aucun effet.
requete -d postgres -c "DROP DATABASE IF EXISTS ${BASE}_restauree" -c "CREATE DATABASE ${BASE}_restauree OWNER empire" 2>/dev/null
runuser -u postgres -- "$PG/pg_restore" --no-owner --no-privileges --role=empire --single-transaction --exit-on-error -d "${BASE}_restauree" < "$DUMP" || arret "sauvegarde illisible : le jeu n'a pas été touché."
echo "État de la sauvegarde (monde, tick) : $(requete -d "${BASE}_restauree" -c 'SELECT code, last_tick FROM worlds')"
echo "État actuel du jeu    (monde, tick) : $(requete -d "$BASE" -c 'SELECT code, last_tick FROM worlds' 2>/dev/null || echo 'base illisible')"
read -r -p "Tout ce qui a été joué depuis cette sauvegarde sera perdu. Taper RESTAURER pour continuer : " REPONSE
[ "$REPONSE" = RESTAURER ] || arret "annulé, le jeu n'a pas été touché."
systemctl stop empire-staging-update.timer empire-gateway empire-godot
if [ "$(requete -d postgres -c "SELECT count(*) FROM pg_database WHERE datname='$BASE'")" = 1 ]; then
  requete -d postgres -c "ALTER DATABASE $BASE RENAME TO ${BASE}_avant_$(date +%Y%m%d_%H%M%S)"
fi
requete -d postgres -c "ALTER DATABASE ${BASE}_restauree RENAME TO $BASE"
systemctl start empire-godot; sleep 2; systemctl start empire-gateway empire-web
for _ in $(seq 180); do
  S="$(sante)"
  if [[ "$S" == *'"ok":true'* && "$S" == *'"godot":true'* ]]; then systemctl start empire-staging-update.timer; echo "$S"; echo "RESTAURATION TERMINÉE."; exit 0; fi
  sleep 1
done
arret "la base est restaurée mais le jeu ne répond pas : journalctl -u empire-gateway -n 50"
