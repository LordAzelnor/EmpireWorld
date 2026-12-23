#!/usr/bin/env bash
# Active la sauvegarde automatique d'Empire World sur le portable : toutes les heures, chiffrée.
#   sudo bash install-sauvegarde.sh
# - Chaque fichier contient la base et la configuration (secrets compris). Seul le certificat public est ici :
#   la clé qui permet de lire les sauvegardes est sur le PC Windows, dans .empire-world-sauvegardes.
# - Conservation : tout pendant 48 heures, puis une sauvegarde par jour pendant 30 jours.
# - Le jeu n'est ni arrêté ni ralenti. Le PC Windows vient chercher les fichiers avec recupere-sauvegardes.ps1.
set -euo pipefail
arret() { echo "ARRÊT : $1" >&2; exit 1; }
[ "$(id -u)" = 0 ] || arret "à lancer avec sudo."
[ -n "${SUDO_USER:-}" ] && [ "$SUDO_USER" != root ] || arret "à lancer avec sudo depuis votre compte habituel."
systemctl is-active --quiet empire-postgresql || arret "la base du jeu ne tourne pas."
GROUPE="$(id -gn "$SUDO_USER")"
install -d -m 755 /usr/local/libexec /etc/empire-world-sauvegarde
install -d -m 711 /var/backups/empire-world
install -d -m 750 -g "$GROUPE" /var/backups/empire-world/auto

cat > /etc/empire-world-sauvegarde/certificat.pem <<'CERTIFICAT'
-----BEGIN CERTIFICATE-----
MIIFJzCCAw+gAwIBAgIUJjZOxF8wEVFS2iyEzc81Mlx4tnwwDQYJKoZIhvcNAQEL
BQAwIzEhMB8GA1UEAwwYc2F1dmVnYXJkZXMtZW1waXJlLXdvcmxkMB4XDTI2MTIy
MzIwNTI0MloXDTQ2MTIxODIwNTI0MlowIzEhMB8GA1UEAwwYc2F1dmVnYXJkZXMt
ZW1waXJlLXdvcmxkMIICIjANBgkqhkiG9w0BAQEFAAOCAg8AMIICCgKCAgEA2iiX
+ck4EHOtL1S1m+CIvPBx8qX33dH+Qi9nMywADgQl7fqByMQhDW5aDZyg1PSh9XNK
7t37Pu/QBhGV0m6sX5i3WNgzKQaXaBGfcJiIXJ0hIbqC13EcNNeF5VdYREE9wNU7
Sj7f03F7iT/X1YVYv0+H6AqH5AsvJGuCuZoqoSjHl+wtKNah1bM3Ipqmv3GR/3tS
wrb8LT3cOlSuJbLvzCfJaPI7eSJ1TQ2HxAZy+arIPNqcOGHEBlEH7nrdrTgsGQBb
TY11KL/slV9/83DtSa9u116jix75ZNj2/0BN/SSALngmL5ZwtqecpL8EaIk8DxzO
KncTcHdV31/g6yz3TVBlppEfQfheRzsk8lvSAmwXvEnMa+EcOk1E213Ndm/yIfzm
Md9mFOSB2v/P6WOSHPAjsGTYWzFdz11SzdlgAJQPAR7NfMElRVfSKl5/xa9iQ1Jf
xFLgZdWe0Zl9cAkfuiu0rrq12ky5BYQQ/fqC5O3DLPioN0sEXYryMTb2XqLvvCZ+
PFq09O3V6F7W2TYShSgf06LKLzGCRpMfqVpaP6e7xZ0k8iTL01TYhdhBA3sAJ+tN
IcAvoNrbvrC2ybrm1FH7+trfWU3tnPyinhGe8GFUKfYaNewg2ICnxp4oFqAzJ+FF
zMbywKajnwU1xkgY9qnWLeT4GwzC2GYEYkhNMAkCAwEAAaNTMFEwHQYDVR0OBBYE
FPC6A/tEN+d9PURoy2cMePf3afHvMB8GA1UdIwQYMBaAFPC6A/tEN+d9PURoy2cM
ePf3afHvMA8GA1UdEwEB/wQFMAMBAf8wDQYJKoZIhvcNAQELBQADggIBAMFq6bv3
bSHErxuXWG7i6N8G6BdCn1sBnkEHIQ99JXBhpIIp8B/WKi3hNrDBtMrgJvHLPySF
KyRpIrXgZJjVUCburQC130A94e9DuA25iS14upGVVKWswK5M+kjnGD8ZGTk0PpD4
wiyoBrVUvR1rNgAsJPvzCHICXzbybl7T6bmOWfjKgRJwJMzDsf8HzZOlp9FEwq40
BwRN3zagKflRDRKNYfSfKsAll1KLR6/Ah1nmVnisqU7LSOrq6ZYO0bQIxQ71rCkC
T15ug8qkhx2Wv0uYVUu4OH1l3cmwMliOrwLVMbnPwXr3X3HtZtiduhJSMvIubHvz
tL+y/e3pMz3z9CE4BWTjQGHNWoRS1PoqyQkDEww+9/rqFaS1e84DZmq9yxvW1iut
0q3d2DN2J0mc9J1sNWb5Py9YTm0i5VQ8WSfHWH3bpMF5HIBGRtB/c+2pqyjVpRY3
kHEmePDMGR592ofd+E2KOJKff2yAx/0a+AzYWxNpDj1l14GQ/6gRXybLCqlfmOAE
0zfIpP3H+wOuSUfiuitzQ5NQgCQUt5Bajgg0QAQ7CIfIUF1lMk97rhvpV7B0bzb7
9AgivlyRfgjLvxa5RyeIJdfyL2mo7qKWLJ+rntD3Huhc4yVuU6A+Ei/4/6NQwVxT
vSxXsUf77hV5k5IugCccLwK4vDO9fDL9h2hm
-----END CERTIFICATE-----
CERTIFICAT
chmod 644 /etc/empire-world-sauvegarde/certificat.pem

cat > /usr/local/libexec/empire-sauvegarde <<'SAUVEGARDE'
#!/usr/bin/env bash
# Installé par install-sauvegarde.sh, lancé par empire-sauvegarde.timer.
set -euo pipefail
umask 077
DEST=/var/backups/empire-world/auto
TMP=/run/empire-sauvegarde      # en mémoire, créé puis effacé par systemd : rien n'est écrit en clair sur le disque
PG=/usr/lib/postgresql/18/bin
export PGHOST=/run/empire-postgresql PGPORT=55453
echoue() { echo "SAUVEGARDE EN ÉCHEC : $1" >&2; exit 1; }
cd /
[ "$(df -B1 --output=avail "$DEST" | tail -1)" -gt 1073741824 ] || echoue "moins de 1 Go libre."
runuser -u postgres -- "$PG/pg_dump" -Fc -d empire_staging > "$TMP/base.dump" || echoue "lecture de la base."
# Relecture complète, et présence des tables essentielles.
"$PG/pg_restore" -f /dev/null "$TMP/base.dump" || echoue "copie de la base illisible."
"$PG/pg_restore" -l "$TMP/base.dump" > "$TMP/contenu.txt"
for t in accounts worlds holdings; do grep "TABLE DATA public $t " "$TMP/contenu.txt" >/dev/null || echoue "table $t absente."; done
{ date --iso-8601=seconds; hostname; cat /opt/empire-world/.git/refs/heads/main 2>/dev/null || true
  runuser -u postgres -- "$PG/psql" -XAtq -d empire_staging -c 'SELECT id, code, epoch_ms, tick_ms, last_tick FROM worlds'; } > "$TMP/releve.txt"
CONFIG=()
for f in etc/empire-world etc/empire-world-postgresql.env etc/empire-world-web etc/empire-world-tunnel var/lib/empire/.config/empire-world; do [ ! -e "/$f" ] || CONFIG+=("$f"); done
tar -cf "$TMP/tout.tar" -C / "${CONFIG[@]}" -C "$TMP" base.dump releve.txt
NOM="empire-$(date +%Y%m%d-%H%M%S).tar.cms"
openssl cms -encrypt -binary -stream -aes-256-gcm -outform DER -in "$TMP/tout.tar" -out "$DEST/.en-cours" /etc/empire-world-sauvegarde/certificat.pem || echoue "chiffrement."
chgrp --reference="$DEST" "$DEST/.en-cours"; chmod 640 "$DEST/.en-cours"; sync "$DEST/.en-cours"
mv "$DEST/.en-cours" "$DEST/$NOM"
echo "$NOM ($(stat -c %s "$DEST/$NOM") octets)"
# Ménage : la plus récente est toujours gardée.
MAINTENANT="$(date +%s)"; JOUR=""
while IFS= read -r n; do
  d="${n#empire-}"; a=$(( MAINTENANT - $(date -d "${d:0:8} ${d:9:2}:${d:11:2}:${d:13:2}" +%s) ))
  if [ "$n" != "$NOM" ] && { [ $a -gt 2592000 ] || { [ $a -gt 172800 ] && [ "${d:0:8}" = "$JOUR" ]; }; }; then rm -f "${DEST:?}/$n"; fi
  JOUR="${d:0:8}"
done < <(find "$DEST" -maxdepth 1 -type f -regextype posix-extended -regex '.*/empire-[0-9]{8}-[0-9]{6}\.tar\.cms' -printf '%f\n' | sort -r)
SAUVEGARDE
chmod 755 /usr/local/libexec/empire-sauvegarde

cat > /etc/systemd/system/empire-sauvegarde.service <<'SERVICE'
[Unit]
Description=Empire World - sauvegarde chiffrée de la base et de la configuration
After=empire-postgresql.service

[Service]
Type=oneshot
ExecStart=/usr/local/libexec/empire-sauvegarde
RuntimeDirectory=empire-sauvegarde
RuntimeDirectoryMode=0700
Nice=10
IOSchedulingClass=idle
TimeoutStartSec=10min
SERVICE
cat > /etc/systemd/system/empire-sauvegarde.timer <<'MINUTEUR'
[Unit]
Description=Empire World - sauvegarde toutes les heures

[Timer]
OnCalendar=hourly
RandomizedDelaySec=60
Persistent=true

[Install]
WantedBy=timers.target
MINUTEUR
systemctl daemon-reload
echo "Première sauvegarde…"
systemctl start empire-sauvegarde.service || { journalctl -u empire-sauvegarde -n 15 --no-pager; arret "la première sauvegarde a échoué, rien n'est programmé."; }
systemctl enable --now empire-sauvegarde.timer >/dev/null 2>&1
ls -la /var/backups/empire-world/auto | tail -1
echo "SAUVEGARDES ACTIVÉES : une par heure, sur le portable."
