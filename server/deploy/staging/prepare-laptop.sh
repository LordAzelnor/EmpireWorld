#!/usr/bin/env bash
# Prépare un portable Ubuntu à servir de machine Empire World : pas de veille, SSH par clé, pare-feu, outils, Tailscale.
# N'installe ni le jeu, ni Node, ni le tunnel, et ne contient aucun secret. Peut être relancé sans danger.
#   sudo bash prepare-laptop.sh
# À lancer depuis le compte qui se connecte en SSH : sa clé doit déjà fonctionner, le mot de passe SSH est désactivé.
#
# Retour arrière :
#   veille : rm /etc/systemd/logind.conf.d/empire-world.conf
#            systemctl unmask sleep.target suspend.target hibernate.target hybrid-sleep.target suspend-then-hibernate.target
#            puis redémarrer
#   SSH    : rm /etc/ssh/sshd_config.d/00-empire-world.conf && systemctl reload ssh
#   pare-feu : ufw disable
set -euo pipefail

etape() { printf '\n== %s\n' "$1"; }
arret() { echo "ARRÊT : $1" >&2; exit 1; }

# --- Contrôles préalables : rien n'est modifié avant la fin de cette partie.
[ "$(id -u)" = 0 ] || arret "à lancer avec sudo."
COMPTE="${SUDO_USER:-}"
[ -n "$COMPTE" ] && [ "$COMPTE" != root ] || arret "à lancer avec sudo depuis votre compte habituel, pas depuis root."
. /etc/os-release
[ "$ID" = ubuntu ] || arret "ce script est prévu pour Ubuntu."
CLES="$(getent passwd "$COMPTE" | cut -d: -f6)/.ssh/authorized_keys"
ssh-keygen -l -f "$CLES" >/dev/null 2>&1 || arret "aucune clé SSH valide dans $CLES : le mot de passe SSH ne peut pas être désactivé."
INTERFACE="$(ip -4 route show default | awk '{print $5; exit}')"
[ -n "$INTERFACE" ] || arret "aucun réseau IPv4 actif."
RESEAU="$(ip -4 route show dev "$INTERFACE" proto kernel scope link | awk '{print $1; exit}')"
[[ "$RESEAU" =~ ^[0-9.]+/[0-9]+$ ]] || arret "réseau local introuvable sur $INTERFACE."
echo "Compte : $COMPTE · réseau local autorisé en SSH : $RESEAU"

etape "Outils de base"
export DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=l
APT=(apt-get -o DPkg::Lock::Timeout=600)      # patiente si une mise à jour automatique est en cours
"${APT[@]}" update
"${APT[@]}" install -y ca-certificates curl git unzip ufw smartmontools unattended-upgrades

etape "Tailscale (dépôt officiel)"
DEPOT="https://pkgs.tailscale.com/stable/ubuntu/${VERSION_CODENAME}"
TMP="$(mktemp -d)"; trap 'rm -rf -- "$TMP"' EXIT
curl -fsSL "$DEPOT.noarmor.gpg" -o "$TMP/cle"
curl -fsSL "$DEPOT.tailscale-keyring.list" -o "$TMP/liste"
install -m 644 "$TMP/cle" /usr/share/keyrings/tailscale-archive-keyring.gpg
install -m 644 "$TMP/liste" /etc/apt/sources.list.d/tailscale.list
"${APT[@]}" update
"${APT[@]}" install -y tailscale
systemctl enable --now tailscaled

etape "Veille désactivée, capot ouvert ou fermé"
install -d /etc/systemd/logind.conf.d
cat > /etc/systemd/logind.conf.d/empire-world.conf <<'EOF'
[Login]
HandleLidSwitch=ignore
HandleLidSwitchExternalPower=ignore
HandleLidSwitchDocked=ignore
EOF
systemctl mask sleep.target suspend.target hibernate.target hybrid-sleep.target suspend-then-hibernate.target
# Recharge sans redémarrer logind, ce qui fermerait la session graphique.
systemctl reload systemd-logind || echo "Réglage du capot pris en compte au prochain redémarrage."
timedatectl set-ntp true

etape "Pare-feu : SSH depuis le réseau local et Tailscale seulement"
ufw default deny incoming
ufw default allow outgoing
ufw allow from "$RESEAU" to any port 22 proto tcp comment 'SSH reseau local'
ufw allow in on tailscale0 to any port 22 proto tcp comment 'SSH Tailscale'
# Les nouvelles règles sont en place : retirer celles qui ouvrent SSH à tout le monde, IPv6 compris.
for regle in OpenSSH 22 22/tcp ssh; do ufw --force delete allow "$regle" >/dev/null 2>&1 || true; done
ufw --force enable

etape "SSH : clé obligatoire"
REGLAGE=/etc/ssh/sshd_config.d/00-empire-world.conf   # 00 : la première valeur lue l'emporte
cat > "$REGLAGE" <<'EOF'
PasswordAuthentication no
KbdInteractiveAuthentication no
PermitRootLogin no
EOF
chmod 644 "$REGLAGE"
EFFECTIF="$(sshd -T)" || EFFECTIF=""
if ! grep -qx 'passwordauthentication no' <<<"$EFFECTIF" || ! grep -qx 'pubkeyauthentication yes' <<<"$EFFECTIF"; then
  rm -f "$REGLAGE"
  arret "configuration SSH refusée, réglage retiré : la connexion reste comme avant."
fi
systemctl reload ssh

etape "État du disque"
DISQUE="$(lsblk -no PKNAME "$(findmnt -no SOURCE /)" | head -1)"
smartctl -H -A "/dev/$DISQUE" | grep -E 'overall-health|Reallocated_Sector|Wear_Leveling|Uncorrectable|CRC_Error|Power_On_Hours|Total_LBAs' \
  || echo "État SMART non disponible pour /dev/$DISQUE."

etape "Bilan"
ufw status verbose
echo "Veille : $(systemctl is-enabled suspend.target || true) · horloge synchronisée : $(timedatectl show -p NTPSynchronized --value)"
echo
echo "PRÉPARATION TERMINÉE. Gardez cette fenêtre ouverte et testez une nouvelle connexion SSH depuis l'autre PC."
echo "Ensuite, pour rattacher la machine à votre compte Tailscale : sudo tailscale up"
