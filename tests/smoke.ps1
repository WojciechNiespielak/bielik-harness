#requires -Version 5.1
<#
.SYNOPSIS
  Test dymny Bielik Harness.

.DESCRIPTION
  Sprawdza kolejno:
    1. model bielik:11b w Ollamie,
    2. serwer statusu (127.0.0.1:5399/status),
    3. składanie profilu DSH (dsh bielik --dump-config),
    4. endpoint obrazów Atomic Chat (opcjonalnie, -SkipImage pomija).

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\tests\smoke.ps1
#>
param(
  [switch]$SkipImage
)

$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent $PSScriptRoot
$script:results = @()

function Add-Result([string]$Name, [bool]$Ok, [string]$Detail) {
  $script:results += [pscustomobject]@{ Name = $Name; Ok = $Ok; Detail = $Detail }
  $color = if ($Ok) { 'Green' } else { 'Red' }
  $mark = if ($Ok) { 'PASS' } else { 'FAIL' }
  Write-Host ("[{0}] {1} — {2}" -f $mark, $Name, $Detail) -ForegroundColor $color
}

# 1. Model
Write-Host '== Model ==' -ForegroundColor Cyan
try {
  $models = (& ollama list) -join "`n"
  Add-Result 'model bielik:11b' ($models -match 'bielik:11b') 'obecny w Ollamie'
} catch {
  Add-Result 'model bielik:11b' $false $_.Exception.Message
}

# 2. Serwer statusu
Write-Host '== Status ==' -ForegroundColor Cyan
$statusUrl = 'http://127.0.0.1:5399/status'
$startedHere = $null
try {
  $probe = Invoke-WebRequest -Uri $statusUrl -UseBasicParsing -TimeoutSec 3
  $json = $probe.Content | ConvertFrom-Json
  Add-Result 'serwer statusu' ($probe.StatusCode -eq 200) ("HTTP {0}, mcp: {1}" -f $probe.StatusCode, (($json.mcp | ForEach-Object { $_.id }) -join ','))
} catch {
  $startedHere = Start-Process -FilePath 'node' -ArgumentList @((Join-Path $Root 'scripts\status-server.mjs')) -PassThru -WindowStyle Hidden
  Start-Sleep -Seconds 2
  try {
    $probe = Invoke-WebRequest -Uri $statusUrl -UseBasicParsing -TimeoutSec 5
    $json = $probe.Content | ConvertFrom-Json
    Add-Result 'serwer statusu' ($probe.StatusCode -eq 200) ("HTTP {0} (uruchomiony na czas testu)" -f $probe.StatusCode)
  } catch {
    Add-Result 'serwer statusu' $false $_.Exception.Message
  } finally {
    if ($startedHere -and -not $startedHere.HasExited) { Stop-Process -Id $startedHere.Id -Force -ErrorAction SilentlyContinue }
  }
}

# 3. Profil DSH
Write-Host '== Profil DSH ==' -ForegroundColor Cyan
try {
  $dsh = Join-Path $env:APPDATA 'npm\dsh.cmd'
  if (-not (Test-Path $dsh)) { throw 'brak dsh.cmd' }
  $dump = & cmd /c "`"$dsh`" bielik --dump-config 2>&1"
  $dumpText = $dump -join "`n"
  $hasProvider = $dumpText -match 'provider: ollama'
  $hasModel = $dumpText -match 'model: bielik:11b'
  $hasMcp = $dumpText -match 'id: mcp-imagegen'
  $hasBuilder = $dumpText -match 'default: builder' -and $dumpText -match 'id: preset-builder'
  $hasSmallMcp = $dumpText -match 'id: mcp-bielik-small' -and $dumpText -match 'BIELIK_SMALL_MODEL'
  Add-Result 'profil bielik' ($hasProvider -and $hasModel -and $hasMcp -and $hasBuilder -and $hasSmallMcp) ("ollama={0}, model={1}, imagegen={2}, builder={3}, small-mcp={4}" -f $hasProvider, $hasModel, $hasMcp, $hasBuilder, $hasSmallMcp)
} catch {
  Add-Result 'profil bielik' $false $_.Exception.Message
}

# 4. Obrazy
if (-not $SkipImage) {
  Write-Host '== Grafika ==' -ForegroundColor Cyan
  try {
    $r = Invoke-WebRequest -Uri 'http://127.0.0.1:1338/v1/models' -UseBasicParsing -TimeoutSec 4
    Add-Result 'SDXL (obrazy)' ($r.StatusCode -eq 200) ("HTTP {0}" -f $r.StatusCode)
  } catch {
    Add-Result 'SDXL (obrazy)' $false 'endpoint 1338 nie odpowiada — uruchom: td3d.cmd img start'
  }
}

$failed = @($script:results | Where-Object { -not $_.Ok }).Count
Write-Host ''
Write-Host ("Wynik: {0}/{1} PASS" -f ($script:results.Count - $failed), $script:results.Count) -ForegroundColor ($(if ($failed -eq 0) { 'Green' } else { 'Yellow' }))
exit $(if ($failed -eq 0) { 0 } else { 1 })
