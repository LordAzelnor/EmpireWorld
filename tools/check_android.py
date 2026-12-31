#!/usr/bin/env python3
"""Contrôle l'application produite, pas les réglages d'export.

  check_android.py <manifeste.xml> <liste des fichiers> --package <identifiant> --code <numéro>

Le manifeste vient du fichier produit : `bundletool dump manifest` pour un AAB, `apkanalyzer manifest print` pour un APK.
"""
import argparse, sys
import xml.etree.ElementTree as ET

A = '{http://schemas.android.com/apk/res/android}'
TARGET = 36
# Internet pour jouer, la facturation de Google, et les notifications : les afficher, les reposer après un redémarrage. Tout ajout se décide.
ALLOWED = {'android.permission.INTERNET', 'android.permission.ACCESS_NETWORK_STATE', 'com.android.vending.BILLING',
           'android.permission.POST_NOTIFICATIONS', 'android.permission.RECEIVE_BOOT_COMPLETED', 'android.permission.WAKE_LOCK'}
# Fichiers interdits sous Android : le paiement par le web, les outils et les essais.
BANNED = ('web_checkout', 'assets/empire/tests/', 'assets/captures/', 'assets/tools/', 'assets/server/')

p = argparse.ArgumentParser()
p.add_argument('manifest'); p.add_argument('files')
p.add_argument('--package', required=True); p.add_argument('--code', required=True); p.add_argument('--no-billing', action='store_true')
o = p.parse_args()
root = ET.parse(o.manifest).getroot()
app, sdk = root.find('application'), root.find('uses-sdk')
wanted = {e.get(A + 'name') for e in root if e.tag.startswith('uses-permission')}
extra = {w for w in wanted - ALLOWED if w != f'{o.package}.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION'}
files = open(o.files, encoding='utf-8', errors='replace').read().replace('\\', '/').splitlines()
bad = [f for f in files if any(b in f for b in BANNED)]
opened = [r.get(A + 'name') for r in app.iter('receiver') if r.get(A + 'exported') == 'true' and not r.get(A + 'permission')]
notices = any(m.get(A + 'name') == 'org.godotengine.plugin.v2.NotificationSchedulerPlugin' for m in app.iter('meta-data'))
checks = [
    ('version cible', sdk.get(A + 'targetSdkVersion') == str(TARGET), sdk.get(A + 'targetSdkVersion')),
    ('identifiant', root.get('package') == o.package, root.get('package')),
    ('numéro de version', root.get(A + 'versionCode') == o.code, root.get(A + 'versionCode')),
    ('nom de version', bool(root.get(A + 'versionName')), root.get(A + 'versionName')),
    ('débogage coupé', app.get(A + 'debuggable') in (None, 'false'), app.get(A + 'debuggable')),
    ('permissions', not extra and 'android.permission.INTERNET' in wanted, sorted(wanted)),
    ('notifications', notices and 'android.permission.POST_NOTIFICATIONS' in wanted, notices),
    ('aucun récepteur ouvert aux autres applications', not opened, opened),
    ('facturation Google', o.no_billing or 'com.android.vending.BILLING' in wanted, 'BILLING' in str(wanted)),
    ('code Google Play présent', any('net/payments/play_billing' in f for f in files), ''),
    ('aucun fichier interdit', bool(files) and not bad, bad[:5]),
]
for name, ok, seen in checks:
    print(f'{"OK    " if ok else "ÉCHEC "} {name} : {seen}')
sys.exit(0 if all(ok for _, ok, _ in checks) else 1)
