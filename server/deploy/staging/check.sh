#!/usr/bin/env bash
# Contrôle rapide d'un déploiement : bash check.sh https://staging.empworld.fun
set -u
U="${1:-https://staging.empworld.fun}"; ok=0
echo "== healthz";   curl -fsS --max-time 10 "$U/healthz" && echo || ok=1
echo "== TLS";       curl -sSI --max-time 10 "$U/healthz" | grep -i -E "^(HTTP|strict-transport)" || ok=1
echo "== v1/market"; curl -fsS --max-time 10 "$U/v1/market" | head -c 200 && echo || ok=1
[ $ok = 0 ] && echo "STAGING OK" || { echo "STAGING EN ÉCHEC"; exit 1; }
