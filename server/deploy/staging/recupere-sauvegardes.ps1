# Copie sur ce PC les sauvegardes chiffrées du serveur Empire World et vérifie qu'elles sont lisibles.
#   recupere-sauvegardes.ps1                     récupérer les nouvelles sauvegardes (tâche planifiée)
#   recupere-sauvegardes.ps1 -Ouvrir <fichier>   déchiffrer une sauvegarde dans un dossier à côté de la clé
#   … -Monde production                          la production : sa propre clé et son propre dossier (.empire-world-sauvegardes-production)
# Réglages locaux, dans .empire-world-sauvegardes : cle-privee.pem et serveur.txt (une ligne : compte@adresse).
param([string]$Ouvrir, [ValidatePattern('^[a-z0-9]*$')][string]$Monde = '')
$ErrorActionPreference = 'Stop'
$suffixe = if ($Monde) { "-$Monde" } else { '' }
$prive   = Join-Path $env:USERPROFILE ".empire-world-sauvegardes$suffixe"
$cle     = Join-Path $prive 'cle-privee.pem'
$dossier = Join-Path $env:USERPROFILE "OneDrive\Sauvegardes Empire World$suffixe"
$serveur = (Get-Content -LiteralPath (Join-Path $prive 'serveur.txt') -TotalCount 1).Trim()   # compte@adresse, jamais dans le dépôt
$distant = '/var/backups/empire-world/auto'
$motif   = '^empire-(\d{8}-\d{6})\.tar\.cms$'
$ssh     = "$env:SystemRoot\System32\OpenSSH\ssh.exe"
$scp     = "$env:SystemRoot\System32\OpenSSH\scp.exe"
$options = '-o', 'BatchMode=yes', '-o', 'ConnectTimeout=10', '-o', 'StrictHostKeyChecking=yes'
$openssl = 'C:\Program Files\Git\mingw64\bin\openssl.exe', 'C:\Program Files\Git\usr\bin\openssl.exe', 'C:\Program Files\Git\ucrt64\bin\openssl.exe' | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $openssl) { throw 'openssl est introuvable (installer Git pour Windows).' }

function Write-Journal([string]$texte) {
    $ligne = "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') $texte"
    Add-Content -LiteralPath (Join-Path $prive 'journal.txt') -Value $ligne -Encoding UTF8
    $ligne
}
function Get-DateSauvegarde([string]$nom) { [datetime]::ParseExact(($nom -replace $motif, '$1'), 'yyyyMMdd-HHmmss', $null) }
function Expand-Sauvegarde([string]$fichier, [string]$sortie) {
    $avant = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    & $openssl cms -decrypt -binary -inform DER -in $fichier -inkey $cle -out $sortie 2>$null
    $code = $LASTEXITCODE; $ErrorActionPreference = $avant
    return $code -eq 0
}
function Show-Alerte([string]$texte) {
    Add-Type -AssemblyName System.Windows.Forms, System.Drawing
    $icone = New-Object System.Windows.Forms.NotifyIcon
    $icone.Icon = [System.Drawing.SystemIcons]::Warning; $icone.Visible = $true
    $icone.ShowBalloonTip(15000, 'Sauvegardes Empire World', $texte, 'Warning')
    Start-Sleep -Seconds 12; $icone.Dispose()
}

if ($Ouvrir) {
    $f = (Resolve-Path $Ouvrir).Path
    $cible = Join-Path $prive ('ouvert-' + [IO.Path]::GetFileName($f).Replace('.tar.cms', ''))
    New-Item -ItemType Directory -Force $cible | Out-Null
    if (-not (Expand-Sauvegarde $f "$cible\tout.tar")) { throw 'Sauvegarde illisible.' }
    & "$env:SystemRoot\System32\tar.exe" -xf "$cible\tout.tar" -C $cible
    if ($LASTEXITCODE) { throw 'Archive illisible.' }
    "Contenu en clair (secrets et comptes des joueurs) : $cible"
    'Supprimer ce dossier une fois terminé.'
    exit
}

New-Item -ItemType Directory -Force $dossier | Out-Null
$probleme = $null
$ErrorActionPreference = 'Continue'
$noms = @(& $ssh @options $serveur "ls $distant" 2>$null | Where-Object { $_ -match $motif })
$joint = $LASTEXITCODE -eq 0
$ErrorActionPreference = 'Stop'
$nouveaux = 0
foreach ($n in $noms) {
    $final = Join-Path $dossier $n
    if (Test-Path $final) { continue }
    # Téléchargé et vérifié à côté de la clé, puis rangé : OneDrive ne voit que des fichiers complets.
    $essai = Join-Path $prive 'en-cours.cms'; $clair = Join-Path $prive 'en-cours.tar'
    $ErrorActionPreference = 'Continue'
    & $scp -q @options "${serveur}:$distant/$n" $essai 2>$null
    $recu = $LASTEXITCODE -eq 0
    $ErrorActionPreference = 'Stop'
    if (-not $recu) { $probleme = "Copie impossible : $n"; continue }
    $lisible = (Expand-Sauvegarde $essai $clair) -and ((& "$env:SystemRoot\System32\tar.exe" -tf $clair) -contains 'base.dump')
    if (Test-Path $clair) { Remove-Item -LiteralPath $clair }
    if (-not $lisible) { $probleme = "Sauvegarde illisible : $n"; continue }
    Move-Item -LiteralPath $essai -Destination $final; $nouveaux++
}

# Ménage : les 48 plus récentes sont toujours gardées, puis une par jour pendant 30 jours.
$locales = @(Get-ChildItem -LiteralPath $dossier -File | Where-Object { $_.Name -match $motif } | Sort-Object Name -Descending)
$jour = ''
for ($i = 0; $i -lt $locales.Count; $i++) {
    $d = Get-DateSauvegarde $locales[$i].Name; $age = (Get-Date) - $d; $j = $d.ToString('yyyyMMdd')
    if ($i -ge 48 -and ($age.TotalDays -gt 30 -or ($age.TotalHours -gt 48 -and $j -eq $jour))) { Remove-Item -LiteralPath $locales[$i].FullName }
    $jour = $j
}
$age = if ($locales.Count) { ((Get-Date) - (Get-DateSauvegarde $locales[0].Name)).TotalHours } else { [double]::PositiveInfinity }
if (-not $probleme) {
    if ($joint -and $age -gt 4) { $probleme = 'Le serveur ne produit plus de sauvegarde depuis plus de 4 heures.' }
    elseif (-not $joint -and $age -gt 24) { $probleme = 'Serveur injoignable : aucune nouvelle sauvegarde depuis plus de 24 heures.' }
}
Write-Journal ("nouvelles : $nouveaux · conservées : $($locales.Count) · serveur joint : $joint" + $(if ($probleme) { " · PROBLÈME : $probleme" }))
if ($probleme) { Show-Alerte $probleme; exit 1 }
