#!/usr/bin/env bash
# Exécuté par le compte empire, depuis un commit vérifié de main.
set -euo pipefail
revision=${1:?commit}
output=${2:?dossier de sortie}
project=$(mktemp -d)
trap 'rm -rf -- "$project"' EXIT
git -C /opt/empire-world archive "$revision" | tar -x -C "$project"
short=$(git -C /opt/empire-world rev-parse --short "$revision")
count=$(git -C /opt/empire-world rev-list --count "$revision")
printf '{"build":"%s","count":"%s"}\n' "$short" "$count" > "$project/empire/data/build.json"
godot=/opt/godot/godot
"$godot" --headless --path "$project" --import
"$godot" --headless --path "$project" --export-release Firefox "$output/index.html"
for ext in html js pck wasm; do
    test -s "$output/index.$ext"
done
gzip -k -- "$output"/*.js "$output"/index.{html,pck,wasm}
