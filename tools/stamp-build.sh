#!/usr/bin/env bash
# Écrit res://empire/data/build.json (ignoré par git) avec l'identifiant du commit : à lancer AVANT chaque export (Android, Web…).
# Le numéro affiché en bas à droite du jeu devient « v<version> (<commit>) » ; « + » = changements non commités.
set -euo pipefail
cd "$(dirname "$0")/.."
B="$(git rev-parse --short HEAD)"; [ -n "$(git status --porcelain -- . ':!empire/data/build.json')" ] && B="$B+"
printf '{\n\t"build": "%s"\n}\n' "$B" > empire/data/build.json
echo "build $B"
