#!/usr/bin/env bash
# Prépare l'export destiné à Google Play : identifiant, version, AAB par Gradle, API 36, facturation Google, notifications, adresse du serveur.
# Réécrit export_presets.cfg, project.godot et online.json : réservé à la copie jetable du workflow « Google Play ».
#   PACKAGE=com.editeur.empireworld SERVER_URL=https://… tools/android-release.sh
set -euo pipefail
cd "$(dirname "$0")/.."
stop() { echo "::error::$1" >&2; exit 1; }
[ "${CI:-}" = true ] || stop "Réservé au workflow GitHub : ce script réécrit project.godot."
[[ "${PACKAGE:-}" =~ ^[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*){2,}$ ]] || stop "Variable ANDROID_PACKAGE absente ou incorrecte (exemple : com.editeur.empireworld)."
[[ "$PACKAGE" != com.example.* ]] || stop "Google Play refuse les identifiants com.example."
[[ "${SERVER_URL:-}" =~ ^https://[a-z0-9.-]+$ ]] || stop "Variable EMPIRE_SERVER_URL absente ou incorrecte (exemple : https://jeu.exemple.fr)."
[ -f addons/GodotGooglePlayBilling/plugin.cfg ] || stop "Plugin de facturation absent."
[ "$(git rev-parse --is-shallow-repository)" = false ] || stop "Historique Git incomplet : le numéro de version serait faux."
CODE="$(git rev-list --count HEAD)"
[ -f empire/data/build.json ] || stop "Lancer tools/stamp-build.sh avant : la version affichée serait « dev »."
CODE="$CODE" python3 - <<'PY'
import json, os
code = os.environ['CODE']
number = '.'.join((json.load(open('empire/data/version.json', encoding='utf-8'))['version'] + '.0').split('.')[:2])
def edit(path, changes):
    text = open(path, encoding='utf-8', newline='').read()
    head, mark, tail = text.partition('[preset.1]')
    for key, value in changes.items():
        lines = [l for l in head.split('\n') if l.startswith(key + '=')]
        assert len(lines) == 1, f'{key} : {len(lines)} ligne(s) dans {path}'
        head = head.replace(lines[0], f'{key}={value}')
    open(path, 'w', encoding='utf-8', newline='').write(head + mark + tail)
edit('export_presets.cfg', {
    'gradle_build/use_gradle_build': 'true', 'gradle_build/export_format': '1', 'gradle_build/target_sdk': '"36"',
    'version/code': code, 'version/name': f'"{number}.{code}"', 'package/unique_name': f'"{os.environ["PACKAGE"]}"'})
project = open('project.godot', encoding='utf-8', newline='').read()
assert '[editor_plugins]' not in project, 'project.godot active déjà des extensions : à relire avant de continuer'
open('project.godot', 'w', encoding='utf-8', newline='').write(project.rstrip('\n') + '\n\n[editor_plugins]\n\nenabled=PackedStringArray("res://addons/GodotGooglePlayBilling/plugin.cfg")\n')
json.dump({'server_url': os.environ['SERVER_URL']}, open('empire/data/online.json', 'w', encoding='utf-8'))
print(f'Empire World {number}.{code} · {os.environ["PACKAGE"]} · {os.environ["SERVER_URL"]}')
PY
python3 tools/android/notifications.py
