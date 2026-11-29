#requires -Version 5.1
<#
.SYNOPSIS
  Test zdolności agentycznych: Bielik buduje małą aplikację w scratchu.

.DESCRIPTION
  Uruchamia `dsh headless` z modelem Bielik i zadaniem zbudowania aplikacji
  (index.html, style.css, app.js), a następnie sprawdza:
    - czy pliki powstały,
    - czy `node --check app.js` przechodzi,
    - czy w logu widać wywołania narzędzi (write/pwsh/read).

  Test trwa kilka minut (lokalny 11B). Domyślny limit: 20 minut.

.PARAMETER TimeoutMinutes
  Limit czasu na cały przebieg agenta.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\tests\agent-build.ps1
#>
param(
  [int]$TimeoutMinutes = 20
)

$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent $PSScriptRoot
$Scratch = Join-Path $Root '.build\agent-build'
$Log = Join-Path $Root '.build\agent-build.log'
$Patch = Join-Path $Root '.build\agent-build.patch.yml'

if (Test-Path $Scratch) { Remove-Item $Scratch -Recurse -Force }
New-Item -ItemType Directory -Force -Path $Scratch | Out-Null
New-Item -ItemType Directory -Force -Path (Split-Path $Log) | Out-Null

$patchText = @'
- id: llm-pi-ai
  name: '@deepseek-ai/dsh-llm-pi-ai'
  config:
    providers:
      ollama:
        displayName: Ollama Bielik
        api: openai-completions
        baseURL: http://127.0.0.1:11434/v1
        apiKeyEnv: OLLAMA_API_KEY
        defaultContextWindow: 16384
        defaultMaxTokens: 3072
        models:
          - id: 'bielik:11b'
            name: Bielik 11B v3.0
            contextWindow: 16384
            maxTokens: 3072
- id: agent-default-model
  name: '@deepseek-ai/dsh-agent-default-model'
  config:
    provider: ollama
    model: 'bielik:11b'
- id: llm-retry
  disabled: true
'@
[System.IO.File]::WriteAllText($Patch, $patchText, (New-Object System.Text.UTF8Encoding($false)))

$task = 'Zbuduj aplikację bez pytania o zgodę i bez przerywania: zapisz app.js (logika licznika kliknięć) i index.html (widok z przyciskiem reset). Użyj write z polami file_path i content. Potem uruchom node --check app.js i podaj wynik. Wykonaj wszystkie kroki po kolei aż do końca.'
$taskFile = Join-Path $Root '.build\agent-build-task.txt'
[System.IO.File]::WriteAllText($taskFile, $task, (New-Object System.Text.UTF8Encoding($false)))

$dshBin = Join-Path $env:APPDATA 'npm\node_modules\@deepseek-ai\dsh\lib\bin.js'
if (-not (Test-Path $dshBin)) { throw 'Brak DSH CLI (bin.js) — zainstaluj DSH.' }

$env:OLLAMA_API_KEY = 'ollama'
Write-Host 'Uruchamiam agenta Bielik (budowa aplikacji)...' -ForegroundColor Cyan
$quotedTask = '"' + $task + '"'
$proc = Start-Process -FilePath 'node' -ArgumentList @($dshBin, 'headless', '--patch', $Patch, '--approval-policy', 'never', '--permission-mode', 'danger-full-access', '--json', $quotedTask) `
  -WorkingDirectory $Scratch -RedirectStandardOutput $Log -RedirectStandardError "$Log.err" -PassThru -NoNewWindow
$deadline = (Get-Date).AddMinutes($TimeoutMinutes)
while (-not $proc.HasExited -and (Get-Date) -lt $deadline) { Start-Sleep -Seconds 5 }
if (-not $proc.HasExited) {
  try { $proc.Kill() } catch { }
  throw "Agent przekroczył limit $TimeoutMinutes minut — szczegóły: $Log"
}

$logText = Get-Content $Log -Raw -ErrorAction SilentlyContinue
$toolCalls = ([regex]::Matches($logText, '"type":"tool_call"')).Count
$files = @('index.html', 'app.js') | ForEach-Object { Test-Path (Join-Path $Scratch $_) }

Write-Host ''
Write-Host ("Pliki: index.html={0}, app.js={1}" -f $files[0], $files[1])
Write-Host ("Wywołania narzędzi w logu: {0}" -f $toolCalls)

$ok = ($files -notcontains $false) -and $toolCalls -ge 3
if ($files[1]) {
  Push-Location $Scratch
  try {
    node --check app.js 2>&1 | Out-Null
    $syntaxOk = ($LASTEXITCODE -eq 0)
  } finally { Pop-Location }
  Write-Host ("node --check app.js: {0}" -f $(if ($syntaxOk) { 'OK' } else { 'BŁĄD' }))
  $ok = $ok -and $syntaxOk
}

if ($ok) { Write-Host 'WYNIK: PASS — agent zbudował działający szkielet aplikacji.' -ForegroundColor Green; exit 0 }
Write-Host "WYNIK: FAIL — sprawdź $Log" -ForegroundColor Red
exit 1
