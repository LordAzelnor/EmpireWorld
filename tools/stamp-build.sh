#!/usr/bin/env bash
# Écrit res://empire/data/build.json (ignoré par git) : identifiant du commit et NOMBRE DE COMMITS, à lancer AVANT chaque export (Android, Web…).
# Le numéro dans Paramètres → Général devient « v<majeur>.<mineur>.<commits> (<commit>) » et monte tout seul ; « + » = changements non commités.
set -euo pipefail
cd "$(dirname "$0")/.."
B="$(git rev-parse --short HEAD)"; [ -n "$(git status --porcelain -- . ':!empire/data/build.json')" ] && B="$B+"
N="$(git rev-list --count HEAD)"
printf '{\n\t"build": "%s",\n\t"count": "%s"\n}\n' "$B" "$N" > empire/data/build.json
echo "build $B (commits $N)"
