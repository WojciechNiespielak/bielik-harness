@echo off
setlocal
powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-NetTCPConnection -LocalPort 5398,5399 -State Listen -ErrorAction SilentlyContinue | Select-Object -ExpandProperty OwningProcess -Unique | ForEach-Object { Stop-Process -Id $_ -Force -ErrorAction SilentlyContinue }"
echo [bielik] Zatrzymano procesy na portach 5398 i 5399.
timeout /t 2 /nobreak >nul
