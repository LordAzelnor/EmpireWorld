#!/usr/bin/env bash
# Met le staging à jour (root) : dépôt, dépendances, redémarrage. Les migrations passent au démarrage (AUTO_MIGRATE=1).
set -euo pipefail
APP=/opt/empire-world
git -C "$APP" pull --ff-only && chown -R empire:empire "$APP"
(cd "$APP/server" && sudo -u empire npm ci --omit=dev)
systemctl restart empire-godot && sleep 2 && systemctl restart empire-gateway
sleep 3 && bash "$APP/server/deploy/staging/check.sh" "${1:-https://staging.empworld.fun}"
