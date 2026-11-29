#requires -Version 5.1
<#
.SYNOPSIS
  Test katalogu modeli: poprawność JSON, dopasowanie do sprzętu i rekomendacje.

.DESCRIPTION
  Nie pobiera modeli i nie wymaga Ollamy — sprawdza logikę na syntetycznym sprzęcie.
#>
$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent $PSScriptRoot
. (Join-Path $Root 'scripts\models.ps1')

$failures = 0
function Check([string]$Name, [bool]$Ok, [string]$Detail) {
  $mark = if ($Ok) { 'PASS' } else { 'FAIL' }
  $color = if ($Ok) { 'Green' } else { 'Red' }
  Write-Host ("[{0}] {1} — {2}" -f $mark, $Name, $Detail) -ForegroundColor $color
  if (-not $Ok) { $script:failures++ }
}

Write-Host '== Katalog ==' -ForegroundColor Cyan
$catalog = Get-BielikCatalog
Check 'katalog JSON' ($catalog.models.Count -ge 5) ("modeli: {0}" -f $catalog.models.Count)
$required = @('id', 'label', 'kind', 'sizeGB')
$bad = @($catalog.models | Where-Object { $m = $_; @($required | Where-Object { -not $m.$_ }).Count -gt 0 })
Check 'pola obowiązkowe' ($bad.Count -eq 0) ("braki w: {0}" -f (($bad | ForEach-Object { $_.id }) -join ', '))

$ids = @($catalog.models | ForEach-Object { $_.id })
Check 'małe Bieliki w katalogu' (($ids -contains 'bielik-1.5b') -and ($ids -contains 'bielik-4.5b')) ($ids -join ', ')

Write-Host '== Dopasowanie do sprzętu ==' -ForegroundColor Cyan
$small = [pscustomobject]@{ gpu = 'Test 4GB'; vramGB = 4; ramGB = 8; freeDiskGB = 20 }
$rowsSmall = Get-BielikRecommendations -Hardware $small -Catalog $catalog -Installed @()
$r15 = $rowsSmall | Where-Object { $_.id -eq 'bielik-1.5b' }
$r11 = $rowsSmall | Where-Object { $_.id -eq 'bielik-11b' }
Check '1.5B rekomendowany na 4GB' ($r15.recommended -and $r15.status -eq 'GPU') ("status: {0}" -f $r15.status)
Check '11B nie na 4GB' (-not $r11.recommended) ("status: {0}" -f $r11.status)

$big = [pscustomobject]@{ gpu = 'Test 12GB'; vramGB = 12; ramGB = 32; freeDiskGB = 60 }
$rowsBig = Get-BielikRecommendations -Hardware $big -Catalog $catalog -Installed @()
$r11b = $rowsBig | Where-Object { $_.id -eq 'bielik-11b' }
Check '11B na 12GB' ($r11b.recommended -and $r11b.status -eq 'GPU') ("status: {0}" -f $r11b.status)

$tight = [pscustomobject]@{ gpu = 'Test 8GB'; vramGB = 8; ramGB = 16; freeDiskGB = 3 }
$rowsTight = Get-BielikRecommendations -Hardware $tight -Catalog $catalog -Installed @()
$blocked = @($rowsTight | Where-Object { $_.status -eq 'brak miejsca' })
Check 'brak miejsca wykryty' ($blocked.Count -gt 0) ("zablokowane: {0}" -f (($blocked | ForEach-Object { $_.id }) -join ', '))

Write-Host '== Installed / status ==' -ForegroundColor Cyan
$rowsInstalled = Get-BielikRecommendations -Hardware $big -Catalog $catalog -Installed @('bielik:11b')
$inst = $rowsInstalled | Where-Object { $_.id -eq 'bielik-11b' }
Check 'wykrywanie zainstalowanego' ($inst.installed -and $inst.status -eq 'zainstalowany') $inst.status

Write-Host ''
if ($failures -eq 0) {
  Write-Host 'WYNIK: PASS — katalog i rekomendacje działają.' -ForegroundColor Green
  exit 0
}
Write-Host ("WYNIK: FAIL — błędów: {0}" -f $failures) -ForegroundColor Red
exit 1
