# Écrit empire/data/build.json (ignoré par git) avec l'identifiant du commit : à lancer AVANT chaque export (Android, Web…).
# Le numéro en bas à droite du jeu devient « v<version> (<commit>) » ; « + » = changements non commités.
Set-Location (Join-Path $PSScriptRoot "..")
$b = (git rev-parse --short HEAD).Trim()
if (git status --porcelain -- . ":!empire/data/build.json") { $b += "+" }
"{`n`t`"build`": `"$b`"`n}" | Set-Content -Encoding utf8 empire/data/build.json
Write-Host "build $b"
