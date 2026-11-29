#!/usr/bin/env bash
# Met le staging à jour (root) : dépôt, dépendances, redémarrage. Les migrations passent au démarrage (AUTO_MIGRATE=1).
set -euo pipefail
APP=/opt/empire-world
if [[ -x /usr/local/libexec/empire-staging-update ]]; then
    systemctl start empire-staging-update.service
    exec sudo -u empire bash "$APP/server/deploy/staging/check.sh" "${1:-https://staging.empworld.fun}"
fi
git -C "$APP" pull --ff-only && chown -R empire:empire "$APP"
(cd "$APP/server" && sudo -u empire npm ci --omit=dev)
systemctl restart empire-godot && sleep 2 && systemctl restart empire-gateway
sleep 3 && bash "$APP/server/deploy/staging/check.sh" "${1:-https://staging.empworld.fun}"
