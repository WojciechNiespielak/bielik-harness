#requires -Version 5.1
<#
.SYNOPSIS
  Instalator Bielik Harness — lokalnego odpowiednika DeepSeek Harness opartego o Bielika.

.DESCRIPTION
  Przygotowuje wszystko, czego potrzebuje Bielik Harness na tej maszynie:
    1. sprawdza Node.js i Ollamę,
    2. pobiera i taguje model Bielik 11B v3.0 Instruct (Q4_K_M) jako bielik:11b,
    3. tworzy profil DSH `bielik` (kopia szablonu web) i wpisuje do niego warstwę
       z lokalnym providerem Ollama oraz serwerami MCP (graphify, local, td3d, imagegen),
    4. rejestruje bundle UI @local/bielik-ui (pasek statusu w interfejsie),
    5. tworzy skrót "Bielik Harness" na pulpicie.

  Skrypt jest idempotentny: można go uruchamiać wielokrotnie.

.PARAMETER SkipModel
  Pomija pobieranie modelu (przydatne, gdy model jest już w Ollamie).

.PARAMETER NoShortcut
  Nie tworzy skrótu na pulpicie.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File install.ps1
  powershell -ExecutionPolicy Bypass -File install.ps1 -SkipModel
#>
param(
  [switch]$SkipModel,
  [ValidateSet('ask', 'auto', 'skip')]
  [string]$Models = 'ask',
  [switch]$Yes,
  [switch]$NoShortcut
)

if ($SkipModel) { $Models = 'skip' }

$ErrorActionPreference = 'Stop'
$Invariant = [System.Globalization.CultureInfo]::InvariantCulture

$Root = $PSScriptRoot
if (-not (Test-Path (Join-Path $Root 'config\profile.patch.yml'))) {
  throw "Nie znaleziono config\profile.patch.yml — uruchom install.ps1 z katalogu bielik-harness."
}

$DshCmd = Join-Path $env:APPDATA 'npm\dsh.cmd'
if (-not (Test-Path $DshCmd)) {
  $dshCommand = Get-Command dsh.cmd -ErrorAction SilentlyContinue
  if ($dshCommand) { $DshCmd = $dshCommand.Source }
}
if (-not (Test-Path $DshCmd)) {
  throw "Nie znaleziono dsh.cmd. Zainstaluj DeepSeek Harness CLI (npm i -g @deepseek-ai/dsh) i spróbuj ponownie."
}

$ProfileDir = Join-Path $env:USERPROFILE '.dsh\profiles\bielik'
$ModelSource = 'speakleash/bielik-11b-v3.0-instruct:Q4_K_M'
$ModelTag = 'bielik:11b'
$UiSource = Join-Path $Root 'ui\bielik-ui'
$UiTarget = Join-Path $ProfileDir 'node_modules\@local\bielik-ui'

function Write-Step([string]$Text) { Write-Host ""; Write-Host "==> $Text" -ForegroundColor Cyan }
function Write-Ok([string]$Text) { Write-Host "    OK  $Text" -ForegroundColor Green }
function Write-Warn([string]$Text) { Write-Host "    !   $Text" -ForegroundColor Yellow }
function Write-Utf8([string]$Path, [string]$Text) {
  $dir = Split-Path -Parent $Path
  if ($dir -and -not (Test-Path $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
  [System.IO.File]::WriteAllText($Path, $Text, (New-Object System.Text.UTF8Encoding($false)))
}

# --- 1. Node.js -----------------------------------------------------------------
Write-Step 'Sprawdzam Node.js'
$nodeCommand = Get-Command node -ErrorAction SilentlyContinue
if (-not $nodeCommand) { throw 'Brak Node.js w PATH. Zainstaluj Node.js 20+ i uruchom instalator ponownie.' }
$nodeVersion = (& node --version).Trim()
Write-Ok "Node.js $nodeVersion ($($nodeCommand.Source))"
if ([int]($nodeVersion.TrimStart('v').Split('.')[0]) -lt 20) {
  Write-Warn 'Zalecany Node.js 20+ (fetch i nowoczesne API).'
}

# --- 2. Ollama, sprzęt i katalog modeli ----------------------------------------
Write-Step 'Sprawdzam Ollamę, sprzęt i dostępne modele'
$ollamaCommand = Get-Command ollama -ErrorAction SilentlyContinue
if (-not $ollamaCommand) { throw 'Brak Ollamy w PATH. Zainstaluj Ollamę (https://ollama.com) i uruchom ponownie.' }
Write-Ok 'Ollama odpowiada'

. (Join-Path $Root 'scripts\models.ps1')
$hardware = Get-BielikHardware
$catalog = Get-BielikCatalog
$installed = Get-BielikInstalled
$rows = Get-BielikRecommendations -Hardware $hardware -Catalog $catalog -Installed $installed
Show-BielikModelTable -Hardware $hardware -Rows $rows

$recommended = @($rows | Where-Object { $_.recommended -and -not $_.installed } | ForEach-Object { $_.id })
if ($recommended.Count -gt 0) {
  Write-Host ''
  Write-Host ("Rekomendowane do pobrania: {0}" -f ($recommended -join ', ')) -ForegroundColor Yellow
}

$doInstall = $false
if ($Models -eq 'skip') {
  Write-Warn 'Pomijam pobieranie modeli (-SkipModel / -Models skip)'
} elseif ($recommended.Count -eq 0) {
  Write-Ok 'Wszystkie rekomendowane modele są już dostępne'
} elseif ($Models -eq 'auto' -or $Yes) {
  $doInstall = $true
} else {
  $answer = Read-Host "Pobrać rekomendowane modele teraz? [T/n]"
  $doInstall = ($answer -eq '' -or $answer -match '^[tTyY]')
}

if ($doInstall) {
  Install-BielikModels -ModelIds $recommended -Catalog $catalog
  $installed = Get-BielikInstalled
  $rows = Get-BielikRecommendations -Hardware $hardware -Catalog $catalog -Installed $installed
}

# Mały model do MCP: 1.5B -> 4.5B -> 11B (pierwszy dostępny)
$smallCandidates = @('bielik-1.5b', 'bielik-4.5b', 'bielik-11b')
$smallModel = 'bielik:1.5b'
foreach ($candidate in $smallCandidates) {
  $row = $rows | Where-Object { $_.id -eq $candidate -and $_.installed } | Select-Object -First 1
  if ($row) { $smallModel = $row.localTag; break }
}
Write-Ok "Mały model MCP: $smallModel"

$selectedPath = Join-Path $Root 'config\models.selected.json'
$selected = [pscustomobject]@{
  installedAt = (Get-Date).ToString('s')
  hardware    = $hardware
  smallModel  = $smallModel
  models      = @($rows | Where-Object { $_.installed } | Select-Object id, label, localTag, sizeGB)
}
Write-Utf8 $selectedPath ($selected | ConvertTo-Json -Depth 6)

# --- 3. Profil DSH --------------------------------------------------------------
Write-Step "Przygotowuję profil DSH 'bielik'"
if (-not (Test-Path (Join-Path $ProfileDir 'package.json'))) {
  & $DshCmd bielik --from-default-profile web --dump-config | Out-Null
  if ($LASTEXITCODE -ne 0 -or -not (Test-Path (Join-Path $ProfileDir 'package.json'))) {
    throw 'Nie udało się utworzyć profilu bielik (dsh bielik --from-default-profile web).'
  }
  Write-Ok "Utworzono $ProfileDir"
} else {
  Write-Ok "Profil już istnieje: $ProfileDir"
}

# --- 4. Warstwa profilu (provider + MCP) ----------------------------------------
Write-Step 'Wpisuję warstwę profilu (Ollama + MCP)'
$patchPath = Join-Path $ProfileDir 'cordis.patch.yml'
if (Test-Path $patchPath) {
  Copy-Item $patchPath "$patchPath.bielik-bak" -Force
}
$template = Get-Content (Join-Path $Root 'config\profile.patch.yml') -Raw
$rendered = $template.Replace('{{ROOT}}', ($Root -replace '\\', '/')).Replace('{{BIELIK_SMALL_MODEL}}', $smallModel)
Write-Utf8 $patchPath $rendered
Write-Ok "Zapisano $patchPath"

# --- 5. Bundle w profilu (UI + preset buildera) ----------------------------------
Write-Step 'Rejestruję bundle w profilu (@local/bielik-ui, @local/bielik-preset)'
$profilePackagePath = Join-Path $ProfileDir 'package.json'
$profilePackage = Get-Content $profilePackagePath -Raw | ConvertFrom-Json
if (-not ($profilePackage.PSObject.Properties.Name -contains 'dependencies')) {
  $profilePackage | Add-Member -NotePropertyName dependencies -NotePropertyValue (New-Object psobject) -Force
}
$bundles = @($profilePackage.dsh.profile.bundles)
$localScope = Join-Path $ProfileDir 'node_modules\@local'
New-Item -ItemType Directory -Force -Path $localScope | Out-Null

$bundleSpecs = @(
  @{ Name = '@local/bielik-ui'; Source = (Join-Path $Root 'ui\bielik-ui') },
  @{ Name = '@local/bielik-preset'; Source = (Join-Path $Root 'bundles\bielik-preset') }
)
foreach ($spec in $bundleSpecs) {
  $linkValue = 'link:' + ($spec.Source -replace '\\', '/')
  if ($profilePackage.dependencies.PSObject.Properties.Name -contains $spec.Name) {
    $profilePackage.dependencies.($spec.Name) = $linkValue
  } else {
    $profilePackage.dependencies | Add-Member -NotePropertyName $spec.Name -NotePropertyValue $linkValue -Force
  }
  if ($bundles -notcontains $spec.Name) { $bundles += $spec.Name }
  $target = Join-Path $localScope ($spec.Name -replace '^@local/', '')
  if (Test-Path $target) { Remove-Item $target -Recurse -Force }
  Copy-Item -Path $spec.Source -Destination $target -Recurse -Force
  Write-Ok "Skopiowano $($spec.Name) do $target"
}
$profilePackage.dsh.profile.bundles = $bundles
Write-Utf8 $profilePackagePath ($profilePackage | ConvertTo-Json -Depth 20)
Write-Ok 'package.json profilu zaktualizowany'

# --- 6. Skrót -------------------------------------------------------------------
if (-not $NoShortcut) {
  Write-Step 'Tworzę skrót na pulpicie'
  $desktop = [Environment]::GetFolderPath('Desktop')
  $shortcutPath = Join-Path $desktop 'Bielik Harness.lnk'
  $shell = New-Object -ComObject WScript.Shell
  $shortcut = $shell.CreateShortcut($shortcutPath)
  $shortcut.TargetPath = Join-Path $Root 'start-bielik.cmd'
  $shortcut.WorkingDirectory = $Root
  $shortcut.Description = 'Bielik Harness — lokalny agent AI (Bielik 11B, zero tokenów)'
  $shortcut.IconLocation = "$env:SystemRoot\System32\shell32.dll,13"
  $shortcut.Save()
  Write-Ok "Skrót: $shortcutPath"
}

Write-Host ""
Write-Host 'Gotowe.' -ForegroundColor Green
Write-Host "Uruchom:  $Root\start-bielik.cmd" -ForegroundColor Green
Write-Host 'Interfejs: http://127.0.0.1:5398  (status: http://127.0.0.1:5399/status)' -ForegroundColor DarkGray
