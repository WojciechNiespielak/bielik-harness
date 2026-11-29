#requires -Version 5.1
# Pakuje Bielik Harness do dist\BielikHarness-<wersja>.zip (bez .build, dist, graphics).
param(
  [string]$Version = '1.0.0'
)

$ErrorActionPreference = 'Stop'
$Root = $PSScriptRoot
$StageRoot = Join-Path $Root '.build\stage'
$Stage = Join-Path $StageRoot 'bielik-harness'
$Dist = Join-Path $Root 'dist'

if (Test-Path $StageRoot) { Remove-Item $StageRoot -Recurse -Force }
New-Item -ItemType Directory -Force -Path $Stage | Out-Null

$excludeDirs = @('.build', 'dist', 'graphics', '.git', 'node_modules')
$excludeFiles = @('*.log', 'models.selected.json')
robocopy $Root $Stage /E /XD $excludeDirs /XF $excludeFiles /NFL /NDL /NJH /NJS /NP | Out-Null
if ($LASTEXITCODE -ge 8) { throw "robocopy failed with $LASTEXITCODE" }

New-Item -ItemType Directory -Force -Path $Dist | Out-Null
$zip = Join-Path $Dist ("BielikHarness-{0}.zip" -f $Version)
if (Test-Path $zip) { Remove-Item $zip -Force }
Compress-Archive -Path (Join-Path $StageRoot 'bielik-harness') -DestinationPath $zip -CompressionLevel Optimal
$info = Get-Item $zip
Write-Host ("Zapisano {0} ({1:N1} MB)" -f $zip, ($info.Length / 1MB)) -ForegroundColor Green
