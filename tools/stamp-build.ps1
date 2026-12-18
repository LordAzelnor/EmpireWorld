# Écrit empire/data/build.json (ignoré par git) : identifiant du commit et NOMBRE DE COMMITS, à lancer AVANT chaque export (Android, Web…).
# Le numéro dans Paramètres → Général devient « v<majeur>.<mineur>.<commits> (<commit>) » et monte tout seul ; « + » = changements non commités.
Set-Location (Join-Path $PSScriptRoot "..")
$b = (git rev-parse --short HEAD).Trim()
if (git status --porcelain -- . ":!empire/data/build.json") { $b += "+" }
$n = (git rev-list --count HEAD).Trim()
"{`n`t`"build`": `"$b`",`n`t`"count`": `"$n`"`n}" | Set-Content -Encoding utf8 empire/data/build.json
Write-Host "build $b (commits $n)"
