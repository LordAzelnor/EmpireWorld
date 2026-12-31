#!/usr/bin/env bash
# Met en ligne une version choisie, en production. Jamais automatique : aucune minuterie ne lance ce script.
#   sudo empire-deployer v0.1.190             une étiquette de main, nommée comme la version affichée dans le jeu
#   sudo empire-deployer --retour             revenir à la version précédente, base comprise dans son état actuel
# Le jeu continue pendant la préparation. Une sauvegarde vérifiée précède le changement. En cas d'échec, l'ancienne version reprend.
set -euo pipefail
R="${RACINE:-}"        # réservé aux essais : une fausse machine au lieu du système
arret() { echo "ARRÊT : $1" >&2; exit 1; }
etape() { printf '\n== %s\n' "$1"; }
[ "$(id -u)" = 0 ] || [ -n "$R" ] || arret "à lancer avec sudo."
VERSIONS="$R/opt/empire-versions"; LIEN="$R/opt/empire-world"; WEB="$R/srv/empire-world-web"; DEPOT_LOCAL="$VERSIONS/depot.git"
. "$R/etc/empire-production/machine.env"
en_empire() { runuser -u empire -- env HOME=/var/lib/empire GIT_TERMINAL_PROMPT=0 "$@"; }
pointe() { ln -sfn "$2" "$1.nouveau"; mv -T "$1.nouveau" "$1"; }   # change le lien d'un seul coup
exec 9>"$VERSIONS/.verrou"; flock -n 9 || arret "une mise en ligne est déjà en cours."

sante() {   # attend le bon commit et un monde qui avance
  local s e
  for _ in $(seq "${ATTENTE:-240}"); do
    s="$(curl -fsS --max-time 3 http://127.0.0.1:8080/healthz 2>/dev/null)" || s=""
    if [[ "$s" == *'"godot":true'* && "$s" == *"\"build\":\"$1\""* ]]; then
      e="$(curl -sS --max-time 3 http://127.0.0.1:8080/v1/status 2>/dev/null)" || e=""
      [[ "$e" == *'"problems":'* && "$e" != *'"world"'* && "$e" != *'"watch"'* ]] && { echo "$s"; return 0; }
    fi
    sleep 1
  done
  return 1
}
bascule() {   # bascule <version> : jeu puis client web
  pointe "$LIEN" "$VERSIONS/$1"
  systemctl restart empire-godot; sleep "${PAUSE:-2}"; systemctl restart empire-gateway
  sante "$(sed -n 's/^BUILD_ID=//p' "$VERSIONS/$1/version.env")" || return 1
  pointe "$WEB/actuelle" "$VERSIONS/$1/client-web"
}
ACTUELLE=""; [ ! -L "$LIEN" ] || ACTUELLE="$(basename "$(readlink "$LIEN")")"

if [ "${1:-}" = --retour ]; then
  PRECEDENTE="$(cat "$VERSIONS/precedente" 2>/dev/null || true)"
  [ -n "$PRECEDENTE" ] && [ -f "$VERSIONS/$PRECEDENTE/version.env" ] || arret "aucune version précédente sur cette machine."
  etape "Retour de $ACTUELLE à $PRECEDENTE"
  bascule "$PRECEDENTE" || arret "$PRECEDENTE ne répond pas : journalctl -u empire-gateway -n 50"
  echo "$ACTUELLE" > "$VERSIONS/precedente"
  echo "EN LIGNE : $PRECEDENTE"; exit
fi
V="${1:-}"
[ $# = 1 ] && [[ "$V" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || arret "indiquer une étiquette, par exemple v0.1.190."
[ "$V" != "$ACTUELLE" ] || arret "$V est déjà en ligne."

etape "Contrôle de l'étiquette $V"
[ -d "$DEPOT_LOCAL" ] || { install -d -o empire -g empire "$DEPOT_LOCAL"; en_empire git clone --quiet --bare "$DEPOT" "$DEPOT_LOCAL"; }
depot() { en_empire git -C "$DEPOT_LOCAL" "$@"; }
depot fetch --quiet --tags origin '+refs/heads/main:refs/heads/main'
COMMIT="$(depot rev-parse --verify --quiet "refs/tags/$V^{commit}")" || arret "étiquette $V introuvable."
depot merge-base --is-ancestor "$COMMIT" refs/heads/main || arret "$V n'est pas dans main."
NOMBRE="$(depot rev-list --count "$COMMIT")"
BASE_VERSION="$(depot show "$COMMIT:empire/data/version.json" | sed -nE 's/.*"version": *"([0-9]+\.[0-9]+).*/\1/p')"
[ "$V" = "v$BASE_VERSION.$NOMBRE" ] || arret "ce commit porte la version v$BASE_VERSION.$NOMBRE, pas $V."
[ -z "$ACTUELLE" ] || [ "$NOMBRE" -gt "${ACTUELLE##*.}" ] || arret "$V est plus ancienne que $ACTUELLE. Pour revenir en arrière : --retour"

etape "Préparation (le jeu continue)"
DOSSIER="$VERSIONS/$V"
rm -rf -- "${DOSSIER:?}"; install -d -o empire -g empire "$DOSSIER"
depot archive "$COMMIT" | en_empire tar -x -C "$DOSSIER"
COURT="${COMMIT:0:7}"
printf '{"build":"%s","count":"%s"}\n' "$COURT" "$NOMBRE" | en_empire tee "$DOSSIER/empire/data/build.json" >/dev/null
printf '{"server_url":"https://%s"}\n' "$DOMAINE" | en_empire tee "$DOSSIER/empire/data/online.json" >/dev/null
printf 'BUILD_ID=%s\nBUILD_COUNT=%s\n' "$COURT" "$NOMBRE" > "$DOSSIER/version.env"
en_empire npm ci --prefix "$DOSSIER/server" --omit=dev --no-audit --no-fund
en_empire /opt/godot/godot --headless --path "$DOSSIER" --import >"$DOSSIER/import.log" 2>&1 || arret "import Godot en échec : $DOSSIER/import.log"
en_empire mkdir -p "$DOSSIER/client-web"
en_empire /opt/godot/godot --headless --path "$DOSSIER" --export-release Firefox "$DOSSIER/client-web/index.html" >"$DOSSIER/export.log" 2>&1 || arret "export web en échec : $DOSSIER/export.log"
for ext in html js pck wasm; do test -s "$DOSSIER/client-web/index.$ext" || arret "export web incomplet : index.$ext"; done
en_empire gzip -k -- "$DOSSIER"/client-web/index.{html,js,pck,wasm}

if [ -n "$ACTUELLE" ]; then etape "Sauvegarde"; systemctl start empire-sauvegarde.service || arret "sauvegarde en échec : rien n'a changé."; fi

etape "Mise en ligne"
if ! bascule "$V"; then
  journalctl -u empire-godot -u empire-gateway -n 40 --no-pager || true
  # Les migrations ajoutent seulement : l'ancienne version tourne sur la base déjà migrée.
  if [ -z "$ACTUELLE" ]; then systemctl stop empire-gateway empire-godot; rm -f -- "$LIEN"
  elif bascule "$ACTUELLE"; then echo "L'ancienne version $ACTUELLE a repris." >&2
  else echo "L'ANCIENNE VERSION NE RÉPOND PAS NON PLUS." >&2; fi
  arret "$V ne répond pas."
fi
systemctl enable empire-godot empire-gateway empire-sauvegarde.timer >/dev/null 2>&1; systemctl start empire-sauvegarde.timer
[ -z "$ACTUELLE" ] || echo "$ACTUELLE" > "$VERSIONS/precedente"
# Deux versions gardées : celle en ligne et la précédente.
find "$VERSIONS" -mindepth 1 -maxdepth 1 -type d -name 'v*' ! -name "$V" ! -name "${ACTUELLE:-$V}" -exec rm -rf -- {} +
echo
echo "EN LIGNE : $V ($COURT) · https://$DOMAINE/"
