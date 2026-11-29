#requires -Version 5.1
<#
.SYNOPSIS
  Katalog modeli, detekcja sprzętu i rekomendacje dla Bielik Harness.

.DESCRIPTION
  Funkcje (dot-source w instalatorze):
    Get-BielikHardware        - GPU/VRAM/RAM/dysk
    Get-BielikCatalog         - katalog modeli (config/models.catalog.json)
    Get-BielikInstalled       - modele obecne w Ollamie
    Get-BielikAvailability    - czy model da się pobrać (Ollama/HF)
    Get-BielikRecommendations - dopasowanie do sprzętu + rekomendacja
    Install-BielikModels      - pobranie i otagowanie wybranych modeli

  Uruchomienie samodzielne:
    powershell -File scripts\models.ps1 -Action recommend
    powershell -File scripts\models.ps1 -Action list
    powershell -File scripts\models.ps1 -Action install -Ids bielik-1.5b
#>
$ErrorActionPreference = 'Stop'
$ScriptRoot = Split-Path -Parent $PSScriptRoot
$CatalogPath = Join-Path $ScriptRoot 'config\models.catalog.json'

function Get-BielikHardware {
  $gpuName = $null
  $vramGB = 0
  $nvidia = Get-Command nvidia-smi -ErrorAction SilentlyContinue
  if ($nvidia) {
    try {
      $line = (& nvidia-smi --query-gpu=name,memory.total --format=csv,noheader 2>$null | Select-Object -First 1)
      if ($line) {
        $parts = $line -split ',\s*'
        $gpuName = $parts[0]
        $vramGB = [math]::Round(([double]($parts[1] -replace '[^\d\.]', '')) / 1024, 1)
      }
    } catch { }
  }
  if (-not $vramGB -or $vramGB -le 0) {
    $vc = Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue | Sort-Object AdapterRAM -Descending | Select-Object -First 1
    if ($vc) {
      $gpuName = $vc.Name
      $vramGB = [math]::Round($vc.AdapterRAM / 1GB, 1)
      if ($vramGB -gt 16) { $vramGB = 8 } # WMI potrafi raportować 4 GB dla większych kart
    }
  }
  $os = Get-CimInstance Win32_OperatingSystem
  $ramGB = [math]::Round($os.TotalVisibleMemorySize / 1MB, 1)
  $drive = Get-PSDrive C
  $freeGB = [math]::Round($drive.Free / 1GB, 1)
  [pscustomobject]@{
    gpu       = $gpuName
    vramGB    = $vramGB
    ramGB     = $ramGB
    freeDiskGB= $freeGB
    cpu       = (Get-CimInstance Win32_Processor | Select-Object -First 1).Name
  }
}

function Get-BielikCatalog {
  if (-not (Test-Path $CatalogPath)) { throw "Brak katalogu modeli: $CatalogPath" }
  (Get-Content $CatalogPath -Raw -Encoding UTF8) | ConvertFrom-Json
}

function Get-BielikInstalled {
  $names = @()
  try { $names = (& ollama list) | Select-Object -Skip 1 | ForEach-Object { ($_ -split '\s+')[0] } } catch { }
  $names
}

function Test-BielikDownloadable {
  param($Model)
  if (-not $Model.repo) { return $false }
  $url = if ($Model.repo -match '/') { "https://ollama.com/$($Model.repo)" } else { "https://ollama.com/library/$($Model.repo)" }
  try {
    $r = Invoke-WebRequest -Uri $url -UseBasicParsing -Method Head -TimeoutSec 8
    return ($r.StatusCode -eq 200)
  } catch { return $false }
}

function Get-BielikRecommendations {
  param($Hardware, $Catalog, $Installed, [switch]$CheckAvailability)

  $installedSet = @{}
  foreach ($n in $Installed) { $installedSet[$n.ToLower()] = $true }

  $rows = @()
  foreach ($m in $Catalog.models) {
    $localTag = $m.localTag
    $isInstalled = $false
    if ($localTag) {
      $isInstalled = $installedSet.ContainsKey($localTag.ToLower())
      if (-not $isInstalled -and $m.repo) {
        $isInstalled = $installedSet.ContainsKey(("$($m.repo):$($m.tag)").ToLower())
      }
    }
    if (-not $localTag -and $m.pathHint) {
      $isInstalled = Test-Path $m.pathHint
    }

    $vram = [double]$m.vramGB
    $size = [double]$m.sizeGB
    $fitsGpu = ($Hardware.vramGB -ge ($vram))
    $fitsPartial = ($Hardware.vramGB + $Hardware.ramGB * 0.6) -ge ($size * 1.15)
    $heavyOffload = ($size -gt ($Hardware.vramGB * 1.6))
    $fitsDisk = $Hardware.freeDiskGB -ge ($size + 2)

    $status = if ($isInstalled) { 'zainstalowany' }
      elseif (-not $fitsDisk) { 'brak miejsca' }
      elseif ($fitsGpu) { 'GPU' }
      elseif ($fitsPartial) { 'CPU/GPU' }
      else { 'za duży' }

    $recommended = $false
    $blockedByOffload = $heavyOffload -and -not $fitsGpu
    if ($m.roles -contains 'agent' -and -not $blockedByOffload -and $status -ne 'za duży' -and $status -ne 'brak miejsca') { $recommended = $true }
    if ($m.roles -contains 'mcp' -and -not $blockedByOffload -and $status -ne 'za duży' -and $status -ne 'brak miejsca') { $recommended = $true }
    if ($m.roles -contains 'mcp-image' -and $status -eq 'brak miejsca') { $recommended = $false }

    $rows += [pscustomobject]@{
      id          = $m.id
      label       = $m.label
      kind        = $m.kind
      sizeGB      = $size
      vramGB      = $vram
      status      = $status
      installed   = $isInstalled
      recommended = $recommended
      localTag    = $localTag
      repo        = $m.repo
      tag         = $m.tag
      roles       = ($m.roles -join ',')
      freeDiskGB  = $Hardware.freeDiskGB
    }
  }
  $rows
}

function Show-BielikModelTable {
  param($Hardware, $Rows)
  Write-Host ''
  Write-Host ("Sprzęt: {0} | VRAM {1} GB | RAM {2} GB | wolne {3} GB" -f $Hardware.gpu, $Hardware.vramGB, $Hardware.ramGB, $Hardware.freeDiskGB) -ForegroundColor Cyan
  Write-Host ''
  $fmt = "{0,-18} {1,-34} {2,7} {3,7} {4,-14} {5}"
  Write-Host ($fmt -f 'ID', 'Model', 'GB', 'VRAM', 'Status', 'Rekomendacja')
  Write-Host ('-' * 96)
  foreach ($r in $Rows) {
    $rec = if ($r.recommended) { 'TAK' } else { '' }
    $color = if ($r.installed) { 'Green' } elseif ($r.status -in @('za duży', 'brak miejsca')) { 'DarkGray' } else { 'White' }
    Write-Host ($fmt -f $r.id, $r.label, $r.sizeGB, $r.vramGB, $r.status, $rec) -ForegroundColor $color
  }
}

function Install-BielikModels {
  param([string[]]$ModelIds, $Catalog, [switch]$TagOnly)
  foreach ($id in $ModelIds) {
    $m = $Catalog.models | Where-Object { $_.id -eq $id }
    if (-not $m) { Write-Warning "Nieznany model: $id"; continue }
    if (-not $m.repo) { Write-Host "Pomijam $id (brak źródła Ollama — model plikowy/MCP)"; continue }
    $source = if ($m.repo -match '/') { "$($m.repo):$($m.tag)" } else { "$($m.repo):$($m.tag)" }
    Write-Host "Pobieram $source ..." -ForegroundColor Cyan
    & ollama pull $source
    if ($LASTEXITCODE -ne 0) { Write-Warning "Nie udało się pobrać $source"; continue }
    if ($m.localTag -and $m.localTag -ne $source) {
      & ollama cp $source $m.localTag
      if ($LASTEXITCODE -ne 0) { Write-Warning "Nie udało się otagować $source jako $($m.localTag)" }
    }
  }
}
