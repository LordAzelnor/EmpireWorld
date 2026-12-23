#!/usr/bin/env bash
# Copie la configuration et la base d'Empire World présentes sur PC IDF dans deux fichiers chiffrés, pour les déplacer sur la nouvelle machine.
#   sudo bash export-pc-idf.sh
# - Lecture seule : n'arrête, ne redémarre et ne modifie aucun service. Le jeu continue pendant l'export.
# - N'envoie rien sur Internet : crée deux fichiers dans le dossier personnel du compte qui lance le script.
# - Ils contiennent des secrets (base, e-mail, clé MFA, tunnel). Seule la nouvelle machine peut la déchiffrer :
#   le certificat ci-dessous est public et ne sert qu'à chiffrer.
set -euo pipefail
umask 077
RACINE="${RACINE:-}"        # réservé aux tests : lit une fausse installation au lieu du système
arret() { echo "ARRÊT : $1" >&2; exit 1; }
[ "$(id -u)" = 0 ] || [ -n "$RACINE" ] || arret "à lancer avec sudo."
command -v openssl >/dev/null || arret "openssl est absent."
[ -f "$RACINE/etc/empire-world/gateway.env" ] || arret "/etc/empire-world/gateway.env est introuvable : est-ce bien la machine du jeu ?"

TMP="$(mktemp -d)"; trap 'rm -rf -- "$TMP"' EXIT
cat > "$TMP/certificat.pem" <<'CERTIFICAT'
-----BEGIN CERTIFICATE-----
MIIEIzCCAougAwIBAgIUCEVRSNsHBcut7d+MDOzplOamS7MwDQYJKoZIhvcNAQEL
BQAwITEfMB0GA1UEAwwWdHJhbnNmZXJ0LWVtcGlyZS13b3JsZDAeFw0yNjEyMjMx
OTAwMDZaFw0yNzAzMjMxOTAwMDZaMCExHzAdBgNVBAMMFnRyYW5zZmVydC1lbXBp
cmUtd29ybGQwggGiMA0GCSqGSIb3DQEBAQUAA4IBjwAwggGKAoIBgQCIqVoNDaQ3
WV0QnCPY5eRfK1TyWjDF4u/40m5La+v8oFAdQWNvGsiw2kQ++REDBlSuCyF/7XS6
8h5Oq+R2rcjNKFU+TXIWpXCCXbFmjy3DWbI4k7vcysmqd3TZJBxFRfzWr+G/wtPg
8/DoUe6NFTdqRyR28ipaLBBUDz2k1ibT2MDtpSTA+nxpyN+mZwy/nBizy4oIZURD
gKtB76RlyqL2wuAIDvPfo/mzDg9MixNP/ipCqLaXBtl0LFlmPzqmzNbUvQSlDKet
nzTeL5JSVPbHOSkDL+urrBQR6B0zq02+u/kUIx9avM9OGirKtvhZC9DBHBVRbLXK
andcstbGm+kCdmFsS8J0qRg323QtnF+3hgLC5Ru2M62r/S1c6acoQPZX1R3BT+Vs
FpiBuXQeqU/TAdhye/RCSO/KpNc8T4Qn6XzVacfNNacMOASVHlERqiebtG0Za4lX
efS5Io6QaeEZYhzdLlZg85WlGU4p6CCWKOx3RSU95FG0OUO6gmxUl68CAwEAAaNT
MFEwHQYDVR0OBBYEFO/SXnMx6t+6tllQwhoCxYhM+jRWMB8GA1UdIwQYMBaAFO/S
XnMx6t+6tllQwhoCxYhM+jRWMA8GA1UdEwEB/wQFMAMBAf8wDQYJKoZIhvcNAQEL
BQADggGBAHyR9fnIDnbpM4cd+iaF73RPr3wsD6UEw24sm0VuWfahxSDkxYFDx8Mx
G8bZxSv/YhQR7mtyYm/z5Ca2ld3FbPHte3is3kzSf4aPu2SWEt1x8F13a5ic4fcj
j+2FKVfThxVxkm/ufZTusGYb70QUeU6wVimlsyncIXWNx27+jYhFPrSwpHF3g6vO
FZnTJkF4o4wvpu7kvytHL67j5bW1oUl+ykK6rfBomvTP4mPfXCUXmnAQvFqYczmv
FuJDqvL7IhUxlv4aCc5ewlt0TTumkrP0kmIlimN/40P90Bb5Gox6ZRr84YxPw30O
YxxsU5wNVoZdQpL8uiP2LICBYQS5UobEh9mEyNvPcCv/lm7kaMlZkLMJ+BYBAx3s
aplfD28+saTPA50JHAVBdHgXEL9+VtmIn7y5OARWEt9zOqI7c9O3mHj8KqonAL9U
GfSOs/71q2FFG2J7knlGA7tEo9EhTX9uYOlclJU2dL/7L5iIRqUr2wmmWFzvEZYx
MqKQwPWaKw==
-----END CERTIFICATE-----
CERTIFICAT

MAISON="$(getent passwd empire | cut -d: -f6 || true)"; MAISON="${MAISON:-/var/lib/empire}"

# --- Fichiers à emporter (chemins sans « / » initial). Un élément absent est signalé, sans bloquer.
LISTE=()
ajoute() {   # ajoute <description> <motif de chemin…>
  local nom="$1" trouve=0 f; shift
  for f in "$@"; do
    if [ -e "$RACINE/$f" ]; then LISTE+=("$f"); trouve=1; fi
  done
  if [ $trouve = 1 ]; then echo "  [ok]     $nom"; else echo "  [ABSENT] $nom"; fi
}
cd "${RACINE:-/}"
shopt -s nullglob
echo "Éléments trouvés :"
{
  ajoute "configuration de la passerelle"  etc/empire-world
  ajoute "réglage de la base locale"       etc/empire-world-postgresql.env
  ajoute "clé MFA de l'administration"     "${MAISON#/}/.config/empire-world"
  ajoute "configuration du client Firefox" etc/empire-world-web
  ajoute "services systemd du jeu"         etc/systemd/system/empire-*
  ajoute "tunnel Cloudflare"               etc/systemd/system/cloudflared* etc/cloudflared etc/empire-world-tunnel
  ajoute "scripts de mise à jour"          usr/local/libexec/empire-* usr/local/sbin/empire-*
  ajoute "modèle d'export Web Godot"       "${MAISON#/}"/.local/share/godot/export_templates/*/web_nothreads_release.zip
} > "$TMP/elements.txt"
cat "$TMP/elements.txt"

# --- Base locale : accès par son socket Unix, en lecture seule.
DEST="$PWD"; [ -z "${SUDO_USER:-}" ] || DEST="$(getent passwd "$SUDO_USER" | cut -d: -f6)"
[ -z "$RACINE" ] || DEST="$RACINE"
HORODATE="$(date +%Y%m%d-%H%M%S)"
COMPTE_PG=postgres
pg() { if [ -n "$RACINE" ]; then "$@"; else runuser -u "$COMPTE_PG" -- "$@"; fi; }
export PGHOST="$RACINE/run/empire-postgresql" PGUSER=postgres PGCONNECT_TIMEOUT=10 PGOPTIONS='-c default_transaction_read_only=on'
PGPORT=""
for f in "$PGHOST"/.s.PGSQL.*; do [[ "$f" == *.lock ]] || PGPORT="${f##*.}"; done
[ -n "$PGPORT" ] || arret "la base locale ne répond pas : aucun socket dans $PGHOST."
export PGPORT
if BASES="$(pg psql -XAtq -d postgres -c 'SELECT datname FROM pg_database WHERE datallowconn AND NOT datistemplate' 2>/dev/null)"; then :
else
  # Pas d'accès par le compte postgres : reprendre les identifiants du jeu, sans jamais les afficher.
  REGLAGES="$(python3 - "$RACINE/etc/empire-world-postgresql.env" <<'PYTHON'
import re, shlex, sys
from urllib.parse import parse_qs, unquote, urlsplit
v = {}
for ligne in open(sys.argv[1], encoding="utf-8"):
    m = re.match(r"\s*([A-Z_]+)=(.*)", ligne)
    if m: v[m[1]] = m[2].strip().strip("'\"")
u = urlsplit(v.get("DIRECT_URL") or v["DATABASE_URL"])
q = parse_qs(u.query)
hote = q.get("host", [unquote(u.hostname or "")])[0]
out = {"PGUSER": q.get("user", [unquote(u.username or "")])[0], "PGPASSWORD": unquote(u.password or ""), "PGDATABASE": unquote(u.path.lstrip("/"))}
if hote: out["PGHOST"] = hote
if u.port or "port" in q: out["PGPORT"] = str(u.port or q["port"][0])
print("\n".join(f"export {k}={shlex.quote(x)}" for k, x in out.items() if x))
PYTHON
)" || arret "connexion à la base impossible : réglage illisible."
  eval "$REGLAGES"; COMPTE_PG=empire; BASES="${PGDATABASE:-}"
fi
BASE=""
while IFS= read -r b; do
  [ -n "$b" ] || continue
  [ "$(pg psql -XAtq -d "$b" -c "SELECT to_regclass('public.worlds') IS NOT NULL" </dev/null 2>/dev/null)" = t ] || continue
  [ -z "$BASE" ] || arret "plusieurs bases contiennent un monde ($BASE, $b) : préciser laquelle avant de continuer."
  BASE="$b"
done <<<"$BASES"
[ -n "$BASE" ] || arret "aucune base contenant le monde du jeu n'a été trouvée."
TAILLE="$(pg psql -XAtq -d "$BASE" -c 'SELECT pg_database_size(current_database())')"
LIBRE="$(df -B1 --output=avail "$DEST" | tail -1 | tr -d ' ')"
echo "Base du jeu : $BASE ($((TAILLE / 1048576)) Mo) · place libre : $((LIBRE / 1048576)) Mo"
[ "$LIBRE" -gt $((TAILLE + 1073741824)) ] || arret "place insuffisante : garder au moins 1 Go libre après la sauvegarde."

# --- Relevé technique : noms de variables seulement, jamais leurs valeurs.
releve() { printf '\n== %s\n' "$1"; shift; "$@" 2>&1 || true; }
UNITES=(empire-gateway empire-godot empire-postgresql empire-web cloudflared tailscaled empire-staging-update.timer)
{
  cat "$TMP/elements.txt"
  releve "machine" uname -a
  releve "système" cat /etc/os-release
  releve "horloge" timedatectl
  releve "disque" df -h /
  releve "compte empire" id empire
  releve "services actifs" systemctl is-active "${UNITES[@]}"
  releve "services au démarrage" systemctl is-enabled "${UNITES[@]}"
  releve "minuteurs" systemctl list-timers --all --no-pager
  releve "ports en écoute" ss -tlnp
  releve "node" node --version
  releve "godot" /opt/godot/godot --version
  releve "caddy" caddy version
  releve "cloudflared" cloudflared --version
  releve "version du jeu" runuser -u empire -- git -C /opt/empire-world log -1 --format='%H %cd'
  releve "modifications locales" runuser -u empire -- git -C /opt/empire-world status --short --branch
  releve "origine du dépôt" bash -c "runuser -u empire -- git -C /opt/empire-world remote get-url origin | sed -E 's#//[^/@]*@#//***@#'"
  releve "client web" ls -la /srv/empire-world-web /srv/empire-world-web/jeu
  releve "variables de gateway.env" sed -nE 's/^[[:space:]]*(export[[:space:]]+)?([A-Za-z_][A-Za-z0-9_]*)=.*/\2/p' "$RACINE/etc/empire-world/gateway.env"
  releve "variables du réglage de la base" sed -nE 's/^[[:space:]]*(export[[:space:]]+)?([A-Za-z_][A-Za-z0-9_]*)=.*/\2/p' "$RACINE/etc/empire-world-postgresql.env"
  releve "santé" curl -sS --max-time 5 http://127.0.0.1:8080/healthz
  releve "mondes" pg psql -XAq -d "$BASE" -c 'SELECT id, code, epoch_ms, tick_ms, last_tick FROM worlds'
  releve "version et encodage" pg psql -XAq -d "$BASE" -c 'SELECT version(), pg_encoding_to_char(encoding), datcollate FROM pg_database WHERE datname=current_database()'
  releve "extensions" pg psql -XAtq -d "$BASE" -c 'SELECT extname FROM pg_extension'
  releve "lignes par table (indicatif, jeu en marche)" pg psql -XAtq -d "$BASE" <<'SQL'
SELECT format('SELECT %L, count(*) FROM %I.%I', relname, nspname, relname)
  FROM pg_class c JOIN pg_namespace n ON n.oid = relnamespace
 WHERE relkind = 'r' AND nspname NOT IN ('pg_catalog', 'information_schema') ORDER BY 1 \gexec
SQL
} > "$TMP/releve.txt"

# --- Fichiers chiffrés à la volée : aucune copie en clair des secrets ni de la base n'est écrite sur le disque.
chiffre() { openssl cms -encrypt -binary -stream -aes-256-gcm -outform DER -out "$1" "$TMP/certificat.pem"; }
CONFIG="$DEST/empire-world-config-$HORODATE.tar.gz.cms"
SAUVEGARDE="$DEST/empire-world-base-$HORODATE.dump.cms"
abandon() { rm -f -- "$CONFIG" "$SAUVEGARDE"; arret "$1"; }
tar -czf - -C "${RACINE:-/}" "${LISTE[@]}" -C "$TMP" releve.txt | chiffre "$CONFIG" || abandon "l'archive de configuration n'a pas pu être créée."
echo "Sauvegarde de la base en cours…"
pg pg_dump -Fc -d "$BASE" | chiffre "$SAUVEGARDE" || abandon "la sauvegarde de la base a échoué."
[ -z "${SUDO_USER:-}" ] || chown "$SUDO_USER:" "$CONFIG" "$SAUVEGARDE"

echo
echo "EXPORT TERMINÉ. Rien n'a été modifié ni arrêté sur cette machine."
du -h "$CONFIG" "$SAUVEGARDE"
sha256sum "$CONFIG" "$SAUVEGARDE"
