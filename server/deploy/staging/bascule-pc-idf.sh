#!/usr/bin/env bash
# Bascule, étape 1, sur PC IDF : arrête Empire World puis fait la sauvegarde finale. Rien n'est supprimé.
#   sudo bash bascule-pc-idf.sh            arrêter et sauvegarder (le jeu devient inaccessible)
#   sudo bash bascule-pc-idf.sh --retour   annuler : remettre le jeu en service sur PC IDF
# Si la sauvegarde échoue, le jeu est relancé automatiquement.
# Seuls les services du jeu sont concernés : les autres tunnels et bases de la machine ne sont pas touchés.
set -euo pipefail
arret() { echo "ARRÊT : $1" >&2; exit 1; }
[ "$(id -u)" = 0 ] || arret "à lancer avec sudo."
ICI="$(cd "$(dirname "$0")" && pwd)"
VERROU=/etc/empire-world-bascule
SYSTEMD=/etc/systemd/system
JEU=(empire-postgresql.service empire-godot.service empire-gateway.service empire-web.service cloudflared.service)
MINUTEUR=empire-staging-update.timer
# Tant que le verrou existe, le jeu ne peut pas redémarrer ici (machine relancée, mise à jour, compte deploy).
# Les réglages 00-bascule.conf restent en place après un retour : sans verrou, ils n'ont aucun effet.
VERROUILLES=(empire-godot.service empire-gateway.service empire-web.service cloudflared.service empire-staging-update.service)

retour() {
  rm -f /etc/empire-world-bascule
  systemctl enable "${JEU[@]}" "$MINUTEUR" >/dev/null 2>&1
  systemctl start "${JEU[@]}"
  for _ in $(seq 90); do
    if curl -fsS --max-time 3 http://127.0.0.1:8080/healthz 2>/dev/null | grep '"godot":true' >/dev/null; then
      systemctl start "$MINUTEUR"
      echo "Le jeu est de nouveau en service sur PC IDF."
      return 0
    fi
    sleep 1
  done
  echo "ATTENTION : le jeu ne répond pas encore. Voir : journalctl -u empire-gateway -n 50" >&2
  return 1
}

if [ "${1:-}" = --retour ]; then
  if curl -fsS --max-time 10 https://staging.empworld.fun/healthz >/dev/null 2>&1 && ! systemctl is-active --quiet cloudflared.service; then
    arret "le jeu répond déjà en ligne depuis une autre machine. L'arrêter d'abord (sudo bash bascule-portable.sh --arret)."
  fi
  retour; exit
fi
[ $# = 0 ] || arret "option inconnue : $1"

# --- Contrôles : rien n'est arrêté avant la fin de cette partie.
[ -f "$ICI/export-pc-idf.sh" ] || arret "export-pc-idf.sh doit être dans le même dossier."
[ ! -e "$VERROU" ] || arret "la bascule a déjà été faite sur cette machine. Pour l'annuler : --retour"
for u in "${JEU[@]}"; do systemctl is-active --quiet "$u" || arret "$u n'est pas actif : état inattendu."; done
grep -q empire-world-tunnel "$SYSTEMD/cloudflared.service" || arret "cloudflared.service ne semble pas être le tunnel du jeu."
[ "$(df -B1 --output=avail /home | tail -1)" -gt 2147483648 ] || arret "moins de 2 Go libres : faire de la place d'abord."

FINI=0
annule() {
  [ "$FINI" = 0 ] || return 0
  trap - EXIT
  echo "La sauvegarde n'a pas abouti : remise en service du jeu sur PC IDF…" >&2
  retour || true
  exit 1
}
trap annule EXIT
trap 'exit 1' HUP INT TERM

echo "== Arrêt du jeu"
systemctl disable --now "$MINUTEUR" >/dev/null 2>&1
for _ in $(seq 120); do   # laisser finir une mise à jour en cours
  case "$(systemctl show empire-staging-update.service -p ActiveState --value)" in activating|active|deactivating) sleep 2;; *) break;; esac
done
touch "$VERROU"
for u in "${VERROUILLES[@]}"; do
  install -d "$SYSTEMD/$u.d"
  printf '[Unit]\nConditionPathExists=!%s\n' "$VERROU" > "$SYSTEMD/$u.d/00-bascule.conf"
done
systemctl daemon-reload
systemctl stop cloudflared.service        # les joueurs sont coupés en premier
systemctl stop empire-web.service empire-gateway.service empire-godot.service
for u in cloudflared empire-web empire-gateway empire-godot; do
  ! systemctl is-active --quiet "$u.service" || { echo "$u tourne encore." >&2; exit 1; }
done
echo "Jeu arrêté à $(date +%T)."

echo "== Sauvegarde finale"
bash "$ICI/export-pc-idf.sh"

systemctl disable "${JEU[@]}" >/dev/null 2>&1
systemctl stop empire-postgresql.service
FINI=1
echo
echo "PC IDF EST ARRÊTÉ ET SAUVEGARDÉ. Étape suivante, sur le portable : sudo bash bascule-portable.sh"
echo "Pour annuler et relancer le jeu ici : sudo bash bascule-pc-idf.sh --retour"
