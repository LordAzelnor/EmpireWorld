#!/usr/bin/env bash
# Installe le staging Empire World sur un VPS Ubuntu 22.04/24.04 NEUF (à lancer en root). Idempotent : peut être relancé.
#   REPO_URL=https://github.com/…/empire-world.git DATABASE_URL='postgres://…-pooler…' DIRECT_URL='postgres://…' \
#   DOMAIN=staging.empworld.fun bash provision.sh
# Mode « Cloudflare Tunnel » (machine non exposée, ex. derrière Tailscale ou une box) : ajouter TUNNEL_TOKEN='…' ; Caddy et les
# ports 80/443 ne sont alors pas utilisés (TLS terminé chez Cloudflare, connexion sortante seulement).
# Les secrets ne sont jamais écrits dans le dépôt : ils vont dans /etc/empire-world/gateway.env (chmod 600).
set -euo pipefail
: "${REPO_URL:?REPO_URL manquant}"
: "${DOMAIN:=staging.empworld.fun}"
GODOT_VERSION="${GODOT_VERSION:-4.7.2-stable}"
APP=/opt/empire-world; ENVDIR=/etc/empire-world

apt-get update -y
apt-get install -y curl unzip git ca-certificates ufw
[ -n "${TUNNEL_TOKEN:-}" ] || apt-get install -y caddy
if ! command -v node >/dev/null || [ "$(node -p 'process.versions.node.split(".")[0]')" -lt 20 ]; then
  curl -fsSL https://deb.nodesource.com/setup_22.x | bash - && apt-get install -y nodejs
fi
id empire >/dev/null 2>&1 || useradd --system --create-home --shell /usr/sbin/nologin empire

if [ ! -x /opt/godot/godot ]; then
  install -d /opt/godot && cd /opt/godot
  curl -fsSLO "https://github.com/godotengine/godot/releases/download/${GODOT_VERSION}/Godot_v${GODOT_VERSION}_linux.x86_64.zip"
  unzip -oq "Godot_v${GODOT_VERSION}_linux.x86_64.zip" && mv "Godot_v${GODOT_VERSION}_linux.x86_64" godot && chmod +x godot
fi

[ -d "$APP/.git" ] || git clone "$REPO_URL" "$APP"
git -C "$APP" pull --ff-only
chown -R empire:empire "$APP"
sudo -u empire /opt/godot/godot --headless --path "$APP" --import >/dev/null 2>&1 || true   # cache d'import (premier lancement)
(cd "$APP/server" && sudo -u empire npm ci --omit=dev)

install -d -m 700 -o empire -g empire "$ENVDIR"
if [ ! -f "$ENVDIR/gateway.env" ]; then
  : "${DATABASE_URL:?DATABASE_URL manquant (base Neon staging)}"; : "${DIRECT_URL:?DIRECT_URL manquant}"
  sed -e "s|^DATABASE_URL=.*|DATABASE_URL=${DATABASE_URL}|" -e "s|^DIRECT_URL=.*|DIRECT_URL=${DIRECT_URL}|" \
    "$APP/server/deploy/staging/gateway.env.staging.example" > "$ENVDIR/gateway.env"
  chown empire:empire "$ENVDIR/gateway.env"; chmod 600 "$ENVDIR/gateway.env"
else
  echo "gateway.env existe déjà : conservé tel quel"
fi

cp "$APP"/server/deploy/empire-godot.service "$APP"/server/deploy/empire-gateway.service /etc/systemd/system/
systemctl daemon-reload && systemctl enable --now empire-godot empire-gateway
if [ -n "${TUNNEL_TOKEN:-}" ]; then
  if ! command -v cloudflared >/dev/null; then
    curl -fsSL -o /tmp/cloudflared.deb "https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-$(dpkg --print-architecture).deb"
    dpkg -i /tmp/cloudflared.deb
  fi
  systemctl is-active --quiet cloudflared || cloudflared service install "$TUNNEL_TOKEN"
  ufw allow OpenSSH >/dev/null; ufw --force enable >/dev/null
else
  install -d /var/log/caddy && chown caddy:caddy /var/log/caddy 2>/dev/null || true
  sed "s|staging.empworld.fun|${DOMAIN}|" "$APP/server/deploy/staging/Caddyfile" > /etc/caddy/Caddyfile
  systemctl enable --now caddy && systemctl reload caddy
  ufw allow OpenSSH >/dev/null; ufw allow 80/tcp >/dev/null; ufw allow 443/tcp >/dev/null; ufw --force enable >/dev/null
fi
echo "Terminé. Contrôle : bash $APP/server/deploy/staging/check.sh https://${DOMAIN}"
