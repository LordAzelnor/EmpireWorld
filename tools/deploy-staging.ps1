# Déploie le staging depuis PC SELM : pousse le dépôt, puis fait mettre à jour PC IDF par SSH (via Tailscale).
#   .\tools\deploy-staging.ps1 [-Hote pc-idf] [-Utilisateur deploy]
# Prérequis (une fois) : clé SSH de PC SELM installée sur PC IDF avec server/deploy/staging/setup-remote-deploy.sh (voir docs/STAGING.md).
param([string]$Hote = "pc-idf", [string]$Utilisateur = "deploy")
$ErrorActionPreference = "Stop"
Set-Location (Join-Path $PSScriptRoot "..")
if (git status --porcelain) { Write-Host "Des changements ne sont pas commités : commit et push d'abord."; exit 1 }
git fetch origin | Out-Null
if ((git rev-list --count origin/main..HEAD) -ne "0") { Write-Host "Des commits ne sont pas poussés : git push origin main d'abord."; exit 1 }
Write-Host "Mise à jour de $Hote ..."
ssh "$Utilisateur@$Hote" "sudo /usr/local/sbin/empire-deploy"
if ($LASTEXITCODE -ne 0) { Write-Host "ÉCHEC du déploiement"; exit 1 }
Write-Host "Staging à jour. Contrôle : https://staging.empworld.fun/healthz"
