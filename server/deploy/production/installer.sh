#!/usr/bin/env bash
# Prépare un serveur de PRODUCTION neuf : Ubuntu 64 bits, 2 cœurs, 4 Go de mémoire. À lancer une fois ; peut être relancé.
#   sudo DOMAINE=jeu.exemple.fr DOMAINE_ADMIN=admin.exemple.fr CERTIFICAT=sauvegarde.pem bash installer.sh
# - Base, monde, adresses et secrets propres à la production : rien n'est partagé avec le staging.
# - Installe la machine sans mettre le jeu en ligne. La mise en ligne se fait avec deployer.sh et une étiquette.
# - CERTIFICAT : certificat PUBLIC qui chiffre les sauvegardes. Sa clé privée ne vient jamais ici (docs/PRODUCTION.md).
set -euo pipefail
arret() { echo "ARRÊT : $1" >&2; exit 1; }
etape() { printf '\n== %s\n' "$1"; }
[ "$(id -u)" = 0 ] || arret "à lancer avec sudo."
. /etc/os-release
[ "$ID" = ubuntu ] && [ "$(dpkg --print-architecture)" = amd64 ] || arret "ce script est prévu pour Ubuntu 64 bits (amd64)."
ICI="$(cd "$(dirname "$0")" && pwd)"
DEPOT="${DEPOT:-https://github.com/LordAzelnor/EmpireWorld.git}"
nom_valide() { [[ "$1" =~ ^([a-z0-9]([a-z0-9-]*[a-z0-9])?\.)+[a-z]{2,}$ ]]; }
nom_valide "${DOMAINE:-}" && nom_valide "${DOMAINE_ADMIN:-}" || arret "indiquer DOMAINE et DOMAINE_ADMIN."
[ "$DOMAINE" != "$DOMAINE_ADMIN" ] || arret "le jeu et l'administration ont chacun leur nom."
for d in "$DOMAINE" "$DOMAINE_ADMIN"; do case "$d" in staging.*|admin.empworld.fun) arret "$d sert déjà au staging.";; esac; done
[ ! -d /opt/empire-world/.git ] || arret "cette machine porte déjà une installation de staging."
openssl x509 -in "${CERTIFICAT:-}" -noout 2>/dev/null || arret "indiquer CERTIFICAT, le certificat public des sauvegardes."
! grep -q PRIVATE "$CERTIFICAT" || arret "ce fichier contient une clé privée : ne donner que le certificat."
CERTIFICAT="$(realpath "$CERTIFICAT")"

TMP="$(mktemp -d)"; trap 'rm -rf -- "${TMP:?}"' EXIT

etape "Paquets, dans les mêmes versions que le staging (Node 24, PostgreSQL 18, Caddy)"
export DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=l
APT=(apt-get -o DPkg::Lock::Timeout=600); CLES=/usr/share/keyrings
"${APT[@]}" update -q
"${APT[@]}" install -yq curl unzip git ca-certificates openssl ufw unattended-upgrades postgresql-common
curl -fsSL https://deb.nodesource.com/gpgkey/nodesource.gpg.key -o "$TMP/node.asc"
curl -fsSL https://dl.cloudsmith.io/public/caddy/stable/gpg.key -o "$TMP/caddy.asc"
install -m 644 "$TMP/node.asc" "$CLES/nodesource.asc"
install -m 644 "$TMP/caddy.asc" "$CLES/caddy-stable.asc"
echo "deb [signed-by=$CLES/nodesource.asc] https://deb.nodesource.com/node_24.x nodistro main" > /etc/apt/sources.list.d/nodesource.list
echo "deb [signed-by=$CLES/caddy-stable.asc] https://dl.cloudsmith.io/public/caddy/stable/deb/debian any-version main" > /etc/apt/sources.list.d/caddy-stable.list
/usr/share/postgresql-common/pgdg/apt.postgresql.org.sh -y   # dépôt officiel de PostgreSQL
"${APT[@]}" update -q
"${APT[@]}" install -yq postgresql-18 nodejs caddy
[ "$(/usr/bin/node -p 'process.versions.node.split(".")[0]')" -ge 24 ] || arret "Node 24 attendu."
timedatectl set-ntp true
id empire >/dev/null 2>&1 || useradd --system --create-home --home-dir /var/lib/empire --shell /usr/sbin/nologin empire
en_empire() { runuser -u empire -- env HOME=/var/lib/empire "$@"; }

etape "Godot 4.7.2 et son modèle Web"
RELEASE=https://github.com/godotengine/godot-builds/releases/download/4.7.2-stable
MODELES=/var/lib/empire/.local/share/godot/export_templates/4.7.2.stable
if [ ! -x /opt/godot/godot ]; then
  curl --retry 3 -fsSL "$RELEASE/Godot_v4.7.2-stable_linux.x86_64.zip" -o "$TMP/godot.zip"
  echo "cadd3204e728a35d3f13adb7fd0d7902636b79f6b95c40c265eb73b6c35329e4  $TMP/godot.zip" | sha256sum --check --quiet
  unzip -q "$TMP/godot.zip" -d "$TMP"
  install -D -m 755 "$TMP/Godot_v4.7.2-stable_linux.x86_64" /opt/godot/godot
fi
if [ ! -s "$MODELES/web_nothreads_release.zip" ]; then
  curl --retry 3 -fsSL "$RELEASE/Godot_v4.7.2-stable_export_templates.tpz" -o "$TMP/modeles.tpz"
  echo "f298490b8d44d934be425a5a65a51bf15f422428b229a06a6e11d9ffea248011  $TMP/modeles.tpz" | sha256sum --check --quiet
  en_empire mkdir -p "$MODELES"
  unzip -jq "$TMP/modeles.tpz" templates/web_nothreads_release.zip templates/version.txt -d "$TMP/m"
  install -m 644 -o empire -g empire "$TMP/m/"* "$MODELES/"
fi

etape "Base PostgreSQL, sur cette machine seulement"
systemctl enable --now postgresql
en_postgres() { runuser -u postgres -- "$@"; }
cd /
en_postgres psql -XAtqc "SELECT 1 FROM pg_roles WHERE rolname='empire'" | grep -q 1 || en_postgres createuser empire
en_postgres psql -XAtqc "SELECT 1 FROM pg_database WHERE datname='empire_production'" | grep -q 1 || en_postgres createdb -O empire empire_production

etape "Réglages"
install -d -m 755 /etc/empire-production /opt/empire-versions /srv/empire-world-web
install -d -m 700 -o empire -g empire /etc/empire-world
printf 'DOMAINE=%s\nDOMAINE_ADMIN=%s\nDEPOT=%s\n' "$DOMAINE" "$DOMAINE_ADMIN" "$DEPOT" > /etc/empire-production/machine.env
install -m 644 "$CERTIFICAT" /etc/empire-production/sauvegarde.pem
if [ ! -f /etc/empire-world/gateway.env ]; then
  (umask 077; sed -e "s|@DOMAINE@|$DOMAINE|g" -e "s|@DOMAINE_ADMIN@|$DOMAINE_ADMIN|g" -e "s|@CLE_MFA@|$(openssl rand -base64 32)|" "$ICI/gateway.env" > /etc/empire-world/gateway.env)
  chown empire:empire /etc/empire-world/gateway.env
fi
for s in deployer sauvegarder restaurer; do install -m 755 "$ICI/$s.sh" "/usr/local/sbin/empire-$s"; done
install -m 644 "$ICI/../empire-godot.service" "$ICI/../empire-gateway.service" "$ICI"/empire-sauvegarde.{service,timer} /etc/systemd/system/
install -d /etc/systemd/system/empire-gateway.service.d
printf '[Unit]\nAfter=postgresql.service\nWants=postgresql.service\n\n[Service]\nEnvironmentFile=/opt/empire-world/version.env\n' > /etc/systemd/system/empire-gateway.service.d/production.conf
systemctl daemon-reload
install -d -m 750 -o root -g empire /var/lib/empire-sauvegarde
install -d -m 711 /var/backups/empire-world
install -d -m 750 -g "$(id -gn "${SUDO_USER:-root}")" /var/backups/empire-world/auto   # le compte SSH vient y chercher les copies

etape "Adresses et pare-feu"
sed -e "s|@DOMAINE@|$DOMAINE|g" -e "s|@DOMAINE_ADMIN@|$DOMAINE_ADMIN|g" "$ICI/Caddyfile" > "$TMP/Caddyfile"
caddy validate --config "$TMP/Caddyfile" --adapter caddyfile >/dev/null 2>&1 || arret "Caddyfile refusé."
install -m 644 "$TMP/Caddyfile" /etc/caddy/Caddyfile
systemctl enable --now caddy; systemctl reload caddy
ufw allow OpenSSH >/dev/null; ufw allow 80/tcp >/dev/null; ufw allow 443/tcp >/dev/null; ufw --force enable >/dev/null

echo
echo "MACHINE PRÊTE. Le jeu n'est pas en ligne."
echo "1. Compléter les secrets : sudo nano /etc/empire-world/gateway.env"
echo "2. Mettre en ligne une version : sudo empire-deployer v<numéro>"
