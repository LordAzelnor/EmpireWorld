#!/usr/bin/env bash
# Essaie deployer.sh sur une fausse machine : vrai dépôt Git, vrais fichiers et liens, faux systemd, npm, Godot et réponses du jeu.
#   bash server/deploy/production/essai.sh
set -euo pipefail
ICI="$(cd "$(dirname "$0")" && pwd)"; T="$(mktemp -d)"; trap 'rm -rf -- "${T:?}"' EXIT
export MSYS=winsymlinks:nativestrict RACINE="$T/r" ATTENTE=3 PAUSE=0 GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
mkdir -p "$T/bin" "$T/r/etc/empire-production" "$T/r/opt/empire-versions" "$T/r/opt/godot" "$T/r/srv/empire-world-web" "$T/depot/empire/data" "$T/depot/server"
printf 'DOMAINE=jeu.exemple.fr\nDOMAINE_ADMIN=admin.exemple.fr\nDEPOT=%s\n' "$T/depot" > "$T/r/etc/empire-production/machine.env"
faux() { printf '#!/usr/bin/env bash\n%s\n' "$2" > "$T/bin/$1"; chmod +x "$T/bin/$1"; }
faux runuser 'shift 3; [ "$1" != env ] || shift 3; [ "$1" != /opt/godot/godot ] || { shift; set -- faux-godot "$@"; }; exec "$@"'
faux faux-godot 'd="${!#}"; case "$*" in *--export-release*) for e in html js pck wasm; do echo x > "${d%.html}.$e"; done;; esac'
faux npm 'exit 0'; faux flock 'exit 0'; faux journalctl 'exit 0'; faux sleep 'exit 0'
faux systemctl 'echo "$*" >> "$RACINE/journal"; [ "$*" != "start empire-sauvegarde.service" ] || [ ! -e "$RACINE/sauvegarde-ko" ]'
faux curl '. "$RACINE/opt/empire-world/version.env"; [ "$BUILD_COUNT" != "$(cat "$RACINE/en-panne" 2>/dev/null)" ] || M="\"world\""
case "$*" in *healthz) echo "{\"ok\":true,\"build\":\"$BUILD_ID\",\"godot\":true}";; *) echo "{\"ok\":true,\"problems\":[${M:-}]}";; esac'
faux install 'a=(); while [ $# -gt 0 ]; do case "$1" in -o|-g) shift 2;; *) a+=("$1"); shift;; esac; done; exec /usr/bin/install "${a[@]}"'
export PATH="$T/bin:$PATH"
g() { git -C "$T/depot" -c user.name=essai -c user.email=essai@exemple.fr "$@"; }
g init -q -b main
printf '{"version": "0.1"}\n' > "$T/depot/empire/data/version.json"; echo '{}' > "$T/depot/server/package.json"
printf '{"server_url":"https://staging.exemple.fr"}\n' > "$T/depot/empire/data/online.json"
g add -A; for i in 1 2 3; do g commit -q --allow-empty -m "c$i"; g tag "v0.1.$i"; done
g tag v0.1.9; g checkout -q -b travail; g commit -q --allow-empty -m "hors de main"; g tag v0.1.4; g checkout -q main
N=0; KO=0
ok() { N=$((N+1)); if eval "$2"; then echo "ok   $1"; else KO=$((KO+1)); echo "ÉCHEC : $1"; cat "$T/sortie"; fi; }
lance() { bash "$ICI/deployer.sh" "$@" > "$T/sortie" 2>&1; }
en_ligne() { basename "$(readlink "$T/r/opt/empire-world")"; }
web() { basename "$(dirname "$(readlink "$T/r/srv/empire-world-web/actuelle")")"; }

ok "branche refusée"                   '! lance main && [ ! -e "$T/r/opt/empire-world" ]'
ok "étiquette hors de main refusée"    '! lance v0.1.4 && grep -q "pas dans main" "$T/sortie"'
ok "étiquette mal numérotée refusée"   '! lance v0.1.9 && grep -q "v0.1.3, pas" "$T/sortie"'
echo 1 > "$T/r/en-panne"
ok "première version en panne : rien en ligne" '! lance v0.1.1 && [ ! -L "$T/r/opt/empire-world" ]'
rm "$T/r/en-panne"
ok "première mise en ligne"            'lance v0.1.1 && [ "$(en_ligne) $(web)" = "v0.1.1 v0.1.1" ]'
ok "le jeu publié vise la production"  'grep -q "https://jeu.exemple.fr" "$T/r/opt/empire-world/empire/data/online.json"'
ok "client web compressé"              '[ -s "$T/r/srv/empire-world-web/actuelle/index.pck.gz" ]'
touch "$T/r/sauvegarde-ko"
ok "sans sauvegarde, rien ne change"   '! lance v0.1.2 && [ "$(en_ligne)" = v0.1.1 ]'
rm "$T/r/sauvegarde-ko"; echo 2 > "$T/r/en-panne"
ok "monde arrêté : retour automatique" '! lance v0.1.2 && grep -q "v0.1.1 a repris" "$T/sortie" && [ "$(en_ligne) $(web)" = "v0.1.1 v0.1.1" ]'
rm "$T/r/en-panne"
ok "deuxième version"                  'lance v0.1.2 && [ "$(en_ligne) $(web)" = "v0.1.2 v0.1.2" ]'
ok "version plus ancienne refusée"     '! lance v0.1.1 && grep -q "plus ancienne" "$T/sortie"'
ok "retour demandé"                    'lance --retour && [ "$(en_ligne) $(web)" = "v0.1.1 v0.1.1" ]'
ok "troisième version, ménage"         'lance v0.1.3 && [ "$(en_ligne)" = v0.1.3 ] && [ -d "$T/r/opt/empire-versions/v0.1.1" ] && [ ! -d "$T/r/opt/empire-versions/v0.1.2" ]'
echo "DONE mise en ligne : $N contrôles, $KO échec(s)"; [ $KO = 0 ]
