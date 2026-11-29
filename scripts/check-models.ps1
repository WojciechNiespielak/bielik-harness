#requires -Version 5.1
<#
.SYNOPSIS
  CLI katalogu modeli Bielik Harness (sprzęt + dostępność + rekomendacje + pobieranie).

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\scripts\check-models.ps1 -Action recommend
  powershell -ExecutionPolicy Bypass -File .\scripts\check-models.ps1 -Action install -Ids bielik-1.5b,bielik-4.5b
#>
param(
  [ValidateSet('recommend', 'list', 'install', 'json')]
  [string]$Action = 'recommend',
  [string[]]$Ids = @()
)

$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent $PSScriptRoot
. (Join-Path $PSScriptRoot 'models.ps1')

$hardware = Get-BielikHardware
$catalog = Get-BielikCatalog
$installed = Get-BielikInstalled
$rows = Get-BielikRecommendations -Hardware $hardware -Catalog $catalog -Installed $installed

switch ($Action) {
  'json' {
    [pscustomobject]@{ hardware = $hardware; models = $rows } | ConvertTo-Json -Depth 6
  }
  'list' {
    Show-BielikModelTable -Hardware $hardware -Rows $rows
  }
  'recommend' {
    Show-BielikModelTable -Hardware $hardware -Rows $rows
    $toGet = @($rows | Where-Object { $_.recommended -and -not $_.installed } | ForEach-Object { $_.id })
    Write-Host ''
    if ($toGet.Count -gt 0) {
      Write-Host ("Rekomendowane do pobrania: {0}" -f ($toGet -join ', ')) -ForegroundColor Yellow
      Write-Host ("Pobierz: powershell -File scripts\check-models.ps1 -Action install -Ids {0}" -f ($toGet -join ','))
    } else {
      Write-Host 'Wszystkie rekomendowane modele są już dostępne.' -ForegroundColor Green
    }
  }
  'install' {
    if (-not $Ids -or $Ids.Count -eq 0) {
      $Ids = @($rows | Where-Object { $_.recommended -and -not $_.installed } | ForEach-Object { $_.id })
    }
    Write-Host ("Pobieram: {0}" -f ($Ids -join ', ')) -ForegroundColor Cyan
    Install-BielikModels -ModelIds $Ids -Catalog $catalog
    Write-Host 'Gotowe.' -ForegroundColor Green
  }
}
