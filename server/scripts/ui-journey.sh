#!/bin/bash
# Parcours complet à deux comptes joué par l'interface réelle (captures dans $OUT). Démarre sa propre pile locale jetable :
# PostgreSQL (npm run db:local), migrations, serveur Godot, service Node, puis deux clients graphiques (vendeur / acheteur).
# Prérequis : server/.env copié depuis .env.example (TICK_MS court conseillé : 3000), xvfb-run, GODOT_BIN.
set -u
cd "$(dirname "$0")/.."
PROJECT="${GODOT_PROJECT:-$(cd .. && pwd)}"
GODOT="${GODOT_BIN:-godot}"
OUT="${OUT:-/tmp/ew-shots}"; SZ="${SZ:-1280x720}"; RUN="${RUN:-demo}"
mkdir -p "$OUT" /tmp/ew-stack
pids=()
cleanup() { for p in "${pids[@]}"; do kill "$p" 2>/dev/null; done; pkill -x Xvfb 2>/dev/null; }
trap cleanup EXIT
if [ "${FRESH:-0}" = 1 ]; then rm -rf .data; fi   # sans FRESH=1 le monde (comptes, parcelles, annonces) est conservé : le parcours peut être joué en plusieurs fois
npm run db:local > /tmp/ew-stack/db.log 2>&1 & pids+=($!)
for i in $(seq 1 120); do grep -q "prêt" /tmp/ew-stack/db.log 2>/dev/null && break; sleep 0.5; done
npm run migrate > /tmp/ew-stack/migrate.log 2>&1 || { cat /tmp/ew-stack/migrate.log; exit 1; }
npm run godot > /tmp/ew-stack/godot.log 2>&1 & pids+=($!)
for i in $(seq 1 60); do grep -q "SERVER_READY" /tmp/ew-stack/godot.log 2>/dev/null && break; sleep 0.5; done
npm start > /tmp/ew-stack/node.log 2>&1 & pids+=($!)
for i in $(seq 1 40); do curl -sf http://127.0.0.1:${PORT:-8080}/healthz >/dev/null && break; sleep 0.5; done
URL="http://127.0.0.1:${PORT:-8080}"
echo "pile prête : $(curl -s $URL/healthz)"
client() { # role user
  timeout 170 xvfb-run -a -s "-screen 0 ${SZ}x24" "$GODOT" --path "$PROJECT" --rendering-method gl_compatibility --script res://tools/screenshot_online.gd -- \
    --role "$1" --server "$URL" --user "$2" --password "motdepasse-test" $([[ "$1" == *2 ]] || echo --register) --email "$2@example.test" --company "$2" --out-prefix "$OUT/$1" --size "$SZ" > "$OUT/$1.log" 2>&1
}
# ONLY=login | seller | buyer | seller2 (le vendeur se reconnecte et constate la vente) | buyer2 (l'acheteur perd puis retrouve sa connexion) | resume (relance sans identifiants) | after (seller2 + buyer2) | all (défaut : tout à la suite)
# Le monde est conservé entre les appels (FRESH=1 pour repartir de zéro) : arrêter la pile entre deux rôles = redémarrage du monde.
U_SELLER="vendeur_$RUN"; U_BUYER="acheteur_$RUN"
run_role() {
  case "$1" in
    login) client login "" ;;
    seller) client seller "$U_SELLER" ;;
    buyer) client buyer "$U_BUYER" ;;
    seller2) client seller2 "$U_SELLER" ;;
    buyer2) client buyer2 "$U_BUYER" ;;
    resume) client resume "" ;;   # relance sans identifiants : session mémorisée
  esac
  local rc=$?
  echo "== $1 ($rc)"; grep -a "ONLINE_SHOTS\|VENDEUR\|ACHETEUR\|ANNONCE\|ATTENTE\|Capture" "$OUT/$1.log"
  return $rc
}
rc=0
if [ "${ONLY:-all}" = all ]; then for r in seller buyer seller2 buyer2; do run_role $r || rc=1; done
elif [ "$ONLY" = persist ]; then for r in buyer2 resume; do run_role $r || rc=1; done
elif [ "$ONLY" = after ]; then for r in seller2 buyer2; do run_role $r || rc=1; done
else run_role "$ONLY" || rc=1; fi
exit $rc
