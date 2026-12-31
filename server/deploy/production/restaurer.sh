#!/usr/bin/env bash
# Remet la base d'une sauvegarde en production. LE JEU REVIENT À L'ÉTAT DE CETTE SAUVEGARDE.
#   1. Sur l'ordinateur qui garde la clé : recupere-sauvegardes.ps1 -Monde production -Ouvrir <fichier>, puis copier base.dump ici.
#   2. sudo empire-restaurer base.dump            (--essai : restaurer à côté, comparer, ne rien changer)
# La base en place n'est pas effacée : elle est renommée empire_production_avant_<date>.
# Les comptes supprimés depuis sont supprimés de nouveau au démarrage, grâce au registre de cette machine :
#   /var/lib/empire/.config/empire-world/suppressions.jsonl. Sur une machine neuve, y remettre d'abord celui de la sauvegarde la PLUS RÉCENTE.
# Les achats faits depuis la sauvegarde n'y sont plus : les rapprocher de Stripe et de Google Play (docs/PRODUCTION.md).
set -euo pipefail
arret() { echo "ARRÊT : $1" >&2; exit 1; }
[ "$(id -u)" = 0 ] || arret "à lancer avec sudo."
ESSAI=""; [ "${1:-}" != --essai ] || { ESSAI=1; shift; }
[ $# = 1 ] && [ -f "$1" ] || arret "indiquer le fichier base.dump."
DUMP="$(realpath "$1")"; cd /
BASE=empire_production
requete() { runuser -u postgres -- psql -XAtq -v ON_ERROR_STOP=1 "$@"; }
etat() { requete -d "$1" -c "SELECT 'heure du monde ' || last_tick || ' · comptes ' || (SELECT count(*) FROM accounts) || ' · achats ' || (SELECT count(*) FROM purchases) FROM worlds" 2>/dev/null || echo "base illisible"; }
# Tout est restauré à côté, jeu en marche : une sauvegarde abîmée n'a aucun effet.
requete -d postgres -c "DROP DATABASE IF EXISTS ${BASE}_restauree" -c "CREATE DATABASE ${BASE}_restauree OWNER empire" 2>/dev/null
runuser -u postgres -- pg_restore --no-owner --no-privileges --role=empire --single-transaction --exit-on-error -d "${BASE}_restauree" < "$DUMP" || arret "sauvegarde illisible : le jeu n'a pas été touché."
echo "Sauvegarde : $(etat "${BASE}_restauree")"
echo "Jeu actuel : $(etat "$BASE")"
if [ -n "$ESSAI" ]; then requete -d postgres -c "DROP DATABASE ${BASE}_restauree"; echo "ESSAI RÉUSSI. Le jeu n'a pas été touché."; exit; fi
read -r -p "Tout ce qui a été joué et acheté depuis cette sauvegarde sera perdu. Taper RESTAURER pour continuer : " REPONSE
[ "$REPONSE" = RESTAURER ] || arret "annulé, le jeu n'a pas été touché."
[ -f /var/lib/empire/.config/empire-world/suppressions.jsonl ] || { read -r -p "Aucun registre des suppressions ici : des comptes supprimés pourraient revenir. Taper SANS REGISTRE pour continuer : " REPONSE; [ "$REPONSE" = "SANS REGISTRE" ] || arret "annulé, le jeu n'a pas été touché."; }
systemctl stop empire-sauvegarde.timer empire-gateway empire-godot
if [ "$(requete -d postgres -c "SELECT count(*) FROM pg_database WHERE datname='$BASE'")" = 1 ]; then
  requete -d postgres -c "ALTER DATABASE $BASE RENAME TO ${BASE}_avant_$(date +%Y%m%d_%H%M%S)"
fi
requete -d postgres -c "ALTER DATABASE ${BASE}_restauree RENAME TO $BASE"
systemctl start empire-godot; sleep 2; systemctl start empire-gateway
for _ in $(seq 240); do
  S="$(curl -sS --max-time 5 http://127.0.0.1:8080/v1/status 2>/dev/null)" || S=""
  if [[ "$S" == *'"problems":'* && "$S" != *'"world"'* && "$S" != *'"watch"'* ]]; then systemctl start empire-sauvegarde.timer; echo "RESTAURATION TERMINÉE."; exit; fi
  sleep 1
done
arret "la base est restaurée mais le monde n'avance pas : journalctl -u empire-gateway -n 50"
