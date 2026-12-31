#!/usr/bin/env bash
# Sauvegarde chiffrée de la production, chaque heure et avant chaque mise en ligne (empire-sauvegarde.service).
# La copie est VRAIMENT restaurée dans une base à part et comparée avant d'être retenue. Seulement alors, sa date est notée.
# Conservation ici : 48 heures, puis une par jour pendant 30 jours. La copie hors du serveur se fait depuis l'extérieur (docs/PRODUCTION.md).
set -euo pipefail
umask 077
echoue() { echo "SAUVEGARDE EN ÉCHEC : $1" >&2; exit 1; }
DEST=/var/backups/empire-world/auto; TMP="${RUNTIME_DIRECTORY:?à lancer par systemctl start empire-sauvegarde}"   # en mémoire, effacé par systemd
BASE=empire_production; ESSAI=empire_essai_sauvegarde
cd /
pg() { runuser -u postgres -- "$@"; }
requete() { pg psql -XAtq -v ON_ERROR_STOP=1 "$@"; }
[ "$(df -B1 --output=avail "$DEST" | tail -1)" -gt 1073741824 ] || echoue "moins de 1 Go libre."
# Quatre compteurs qui ne font que monter : heure du monde, journal, dernier compte, achats.
mesure() { requete -d "$1" -c "SELECT (SELECT coalesce(sum(last_tick),0) FROM worlds), (SELECT coalesce(sum(event_seq),0) FROM worlds), (SELECT coalesce(max(id),0) FROM accounts), (SELECT count(*) FROM purchases), (SELECT count(*) FROM worlds)"; }

AVANT="$(mesure "$BASE")" || echoue "base du jeu illisible."
pg pg_dump -Fc -d "$BASE" > "$TMP/base.dump" || echoue "lecture de la base."
APRES="$(mesure "$BASE")"
requete -d postgres -c "DROP DATABASE IF EXISTS $ESSAI" -c "CREATE DATABASE $ESSAI OWNER empire" 2>/dev/null
trap 'requete -d postgres -c "DROP DATABASE IF EXISTS $ESSAI" 2>/dev/null || true' EXIT
pg pg_restore --no-owner --no-privileges --role=empire --single-transaction --exit-on-error -d "$ESSAI" < "$TMP/base.dump" || echoue "la copie ne se restaure pas."
COPIE="$(mesure "$ESSAI")" || echoue "copie restaurée illisible."
# Le jeu avance pendant la copie : chaque compteur doit tomber entre sa valeur d'avant et celle d'après.
IFS='|' read -ra A <<< "$AVANT"; IFS='|' read -ra B <<< "$APRES"; IFS='|' read -ra C <<< "$COPIE"
[ "${#C[@]}" = 5 ] && [ "${C[4]}" -ge 1 ] || echoue "aucun monde dans la copie."
for i in 0 1 2 3 4; do [ "${C[i]}" -ge "${A[i]}" ] && [ "${C[i]}" -le "${B[i]}" ] || echoue "copie différente de la base : $COPIE au lieu de $AVANT à $APRES."; done
{ date --iso-8601=seconds; basename "$(readlink /opt/empire-world)"; echo "$COPIE"; } > "$TMP/releve.txt"

PRIVE=(); [ ! -d /var/lib/empire/.config/empire-world ] || PRIVE=(var/lib/empire/.config/empire-world)   # registre des suppressions de compte
tar -cf "$TMP/tout.tar" -C / etc/empire-world etc/empire-production "${PRIVE[@]}" -C "$TMP" base.dump releve.txt
NOM="empire-$(date +%Y%m%d-%H%M%S).tar.cms"
openssl cms -encrypt -binary -stream -aes-256-gcm -outform DER -in "$TMP/tout.tar" -out "$DEST/.en-cours" /etc/empire-production/sauvegarde.pem || echoue "chiffrement."
chgrp --reference="$DEST" "$DEST/.en-cours"; chmod 640 "$DEST/.en-cours"; sync "$DEST/.en-cours"
mv "$DEST/.en-cours" "$DEST/$NOM"
install -m 644 /dev/null /var/lib/empire-sauvegarde/verifiee
echo "$NOM ($(stat -c %s "$DEST/$NOM") octets) · restaurée et comparée"

MAINTENANT="$(date +%s)"; JOUR=""
while IFS= read -r n; do
  d="${n#empire-}"; age=$(( MAINTENANT - $(date -d "${d:0:8} ${d:9:2}:${d:11:2}:${d:13:2}" +%s) ))
  if [ "$n" != "$NOM" ] && { [ $age -gt 2592000 ] || { [ $age -gt 172800 ] && [ "${d:0:8}" = "$JOUR" ]; }; }; then rm -f -- "${DEST:?}/$n"; fi
  JOUR="${d:0:8}"
done < <(find "$DEST" -maxdepth 1 -type f -regextype posix-extended -regex '.*/empire-[0-9]{8}-[0-9]{6}\.tar\.cms' -printf '%f\n' | sort -r)
