#!/usr/bin/env bash
# À lancer UNE FOIS sur PC IDF, en root : crée l'utilisateur « deploy » (clé SSH uniquement, une seule commande autorisée via sudo).
#   sudo bash setup-remote-deploy.sh 'ssh-ed25519 AAAA… benoi@PC-SELM'      (clé PUBLIQUE de PC SELM)
set -euo pipefail
KEY="${1:?clé publique SSH manquante (contenu du fichier .pub)}"
case "$KEY" in ssh-ed25519\ *|ssh-rsa\ *|ecdsa-sha2-*) ;; *) echo "Ce n'est pas une clé publique SSH."; exit 1;; esac
HERE="$(cd "$(dirname "$0")" && pwd)"
id deploy >/dev/null 2>&1 || useradd --create-home --shell /bin/bash deploy
install -d -m 700 -o deploy -g deploy /home/deploy/.ssh
grep -qxF "$KEY" /home/deploy/.ssh/authorized_keys 2>/dev/null || echo "$KEY" >> /home/deploy/.ssh/authorized_keys
chown deploy:deploy /home/deploy/.ssh/authorized_keys && chmod 600 /home/deploy/.ssh/authorized_keys
install -m 755 -o root -g root "$HERE/empire-deploy" /usr/local/sbin/empire-deploy
echo 'deploy ALL=(root) NOPASSWD: /usr/local/sbin/empire-deploy' > /etc/sudoers.d/empire-deploy
chmod 440 /etc/sudoers.d/empire-deploy && visudo -cf /etc/sudoers.d/empire-deploy
echo "Prêt. Depuis PC SELM : ssh deploy@<nom-tailscale-de-PC-IDF> \"sudo /usr/local/sbin/empire-deploy\""
