#!/usr/bin/env python3
"""Installe le plugin des notifications Android dans une copie jetable du projet (workflows « APK Android » et « Google Play »).

  python3 tools/android/notifications.py        depuis la racine du projet, avec CI=true

Il réécrit project.godot et export_presets.cfg : jamais dans le dossier de travail. Le plugin demande un export par Gradle.
Plugin : https://github.com/godot-mobile-plugins/godot-notification-scheduler, version 6.0 (Godot 4.7), licence MIT. L'archive est gardée
ici parce que celles de cette version ont déjà été remplacées sur leur page. La 6.1 est faite pour Godot 4.8.
"""
import hashlib, os, pathlib, re, shutil, sys, zipfile

HERE = pathlib.Path(__file__).resolve().parent
ROOT = HERE.parent.parent
ARCHIVE = HERE / 'NotificationSchedulerPlugin-Android-v6.0.zip'
SHA256 = '3f42680f8a52442bc1ca23e955ed1eed674cab95dc0e8bbc56faa1d7254dcce6'
PLUGIN = 'res://addons/NotificationSchedulerPlugin/plugin.cfg'
# Google réserve ces deux autorisations à d'autres usages ; sans elles, le plugin emploie des réveils approximatifs, suffisants ici.
REFUSED = ('SCHEDULE_EXACT_ALARM', 'REQUEST_IGNORE_BATTERY_OPTIMIZATIONS')


def stop(text):
    sys.exit(f'::error::{text}')


def rewrite(path, change):
    with open(path, encoding='utf-8', newline='') as f:
        before = f.read()
    after = change(before)
    if after == before:
        stop(f'{path} : rien à changer, la version du plugin ou du projet a bougé.')
    with open(path, 'w', encoding='utf-8', newline='') as f:
        f.write(after)


def close(text):
    """Récepteurs fermés aux autres applications (corrigé en 6.1 par l'auteur) et autorisations retirées."""
    if text.count('android:exported="true"') != 2 or text.count('func _get_android_manifest_application_element_contents') != 1:
        stop('Le plugin des notifications a changé : à relire.')
    text = text.replace('android:exported="true"', 'android:exported="false"')
    lines = ''.join(f'<uses-permission android:name="android.permission.{name}" tools:node="remove" />' for name in REFUSED)
    return text.replace('\tfunc _get_android_manifest_application_element_contents', '\tfunc _get_android_manifest_element_contents(_platform: EditorExportPlatform, _debug: bool) -> String:\n'
                        f"\t\treturn '{lines}'\n\n\n\tfunc _get_android_manifest_application_element_contents")


def enable(text):
    if '[editor_plugins]' not in text:
        return text.rstrip('\n') + f'\n\n[editor_plugins]\n\nenabled=PackedStringArray("{PLUGIN}")\n'
    return re.sub(r'(\[editor_plugins\]\s+enabled=PackedStringArray\([^)]*)\)', rf'\1, "{PLUGIN}")', text)


if os.environ.get('CI') != 'true':
    stop('Réservé à une copie jetable : ce script réécrit project.godot.')
if hashlib.sha256(ARCHIVE.read_bytes()).hexdigest() != SHA256:
    stop('Archive du plugin des notifications altérée.')
with zipfile.ZipFile(ARCHIVE) as archive:
    for item in archive.infolist():
        name = pathlib.PurePosixPath(item.filename)
        if item.is_dir():
            continue
        if name.parts[0] != 'res' or '..' in name.parts:
            stop(f'Chemin inattendu dans l\'archive : {name}')
        target = ROOT.joinpath(*name.parts[1:])
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(archive.read(item))
shutil.copytree(HERE / 'res', ROOT / 'assets/NotificationSchedulerPlugin/android', dirs_exist_ok=True)
rewrite(ROOT / 'addons/NotificationSchedulerPlugin/NotificationSchedulerPlugin.gd', close)
rewrite(ROOT / 'project.godot', enable)
presets = (ROOT / 'export_presets.cfg').read_text(encoding='utf-8').partition('[preset.1]')[0]
if 'gradle_build/use_gradle_build=true' not in presets:
    rewrite(ROOT / 'export_presets.cfg', lambda text: text.replace('gradle_build/use_gradle_build=false', 'gradle_build/use_gradle_build=true', 1))
print('Notifications Android : plugin 6.0 installé')
