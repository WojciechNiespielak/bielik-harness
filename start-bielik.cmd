@echo off
setlocal EnableExtensions
set "ROOT=%~dp0"
set "OLLAMA_API_KEY=ollama"
set "BIELIK_STATUS_PORT=5399"
set "IMAGEGEN_ENDPOINT=http://127.0.0.1:1338/v1"
set "IMAGEGEN_OUT_DIR=%ROOT%graphics"

where node >nul 2>nul || (echo [blad] Brak Node.js w PATH. & pause & exit /b 1)
where ollama >nul 2>nul || (echo [blad] Brak Ollamy w PATH. & pause & exit /b 1)

rem Serwer statusu dla panelu w interfejsie (127.0.0.1:5399).
start "Bielik Status" /min cmd /c "node \"%ROOT%scripts\status-server.mjs\""
timeout /t 2 /nobreak >nul

rem DSH w profilu bielik: model Bielik 11B, wszystkie narzędzia lokalne.
call dsh bielik --port 5398
set "CODE=%ERRORLEVEL%"

echo.
echo [bielik] Interfejs zakonczyl prace (kod %CODE%).
pause
exit /b %CODE%
