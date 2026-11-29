# Bielik Harness

Bielik Harness to lokalny odpowiednik DeepSeek Harness zbudowany na tym samym silniku
DSH, w którym domyślnym modelem jest **Bielik 11B v3.0 Instruct** (Q4_K_M) uruchamiany
przez Ollamę. Wszystkie narzędzia — graf kodu `graphify`, lokalny model tekstowy,
pipeline 3D `td3d` i generator obrazów — działają na tej maszynie. Do płatnego API
DeepSeek nie trafia żadne zapytanie, więc koszt tokenów wynosi **0 zł**. Interfejs to
ta sama aplikacja webowa DSH (port 5398) z dodanym paskiem statusu „Bielik — lokalnie”.

## Co powstaje

| Element | Rola |
|---|---|
| Profil DSH `bielik` | kopia szablonu `web` + warstwa: Ollama jako provider LLM, Bielik jako model domyślny |
| `mcp/imagegen-mcp.mjs` | **nowy serwer MCP** do generowania obrazów przez lokalny serwer SDXL (API zgodne z OpenAI, bez zależności npm) |
| `mcp/bielik-small-mcp.mjs` | **MCP małych Bielików**: `ask`, `classify`, `decide`, `summarize`, `rewrite`, `models` |
| `config/models.catalog.json` | katalog modeli (LLM + MCP: SDXL, TripoSR) z rozmiarami i wymaganiami VRAM |
| `scripts/models.ps1`, `scripts/check-models.ps1` | detekcja sprzętu, dopasowanie i rekomendacje modeli, pobieranie |
| `ui/bielik-ui` | bundle klienta: pasek statusu stosu w komponerze czatu + tytuł karty |
| `bundles/bielik-preset` | preset agenta `builder`: plan → kod → uruchomienie → poprawki, delegacja do modeli |
| `scripts/status-server.mjs` | lokalny endpoint `127.0.0.1:5399/status`, z którego korzysta UI |
| `install.ps1` | idempotentny instalator: sprzęt, modele, profil, MCP, bundle UI, skrót na pulpicie |
| `start-bielik.cmd` / `stop-bielik.cmd` | uruchamianie i zatrzymywanie całości |

## Wymagania

- **Node.js 20+** (testowano na 24.16) — DSH CLI i serwery MCP.
- **Ollama** w PATH (testowano 0.40.18).
- **DSH CLI** (`dsh.cmd`), np. `npm i -g @deepseek-ai/dsh` — silnik agenta.
- Ok. **8 GB wolnego dysku** na model (Q4_K_M ≈ 6.7 GB) i ~6 GB VRAM lub więcej
  (przy 6 GB model częściowo trafia do RAM — działa wolniej, ale stabilnie).
- Do grafiki: uruchomiony lokalny serwer **SDXL** (projekt `td3d`, endpoint
  `http://127.0.0.1:1338/v1`, modele `sdxl-lightning` / `sdxl-base`). Start:
  `C:\Users\wojci\td3d\td3d.cmd img start`. Bez tego działa wszystko poza generowaniem
  obrazów.

## Instalacja

```powershell
powershell -ExecutionPolicy Bypass -File .\install.ps1
```

Instalator:

1. sprawdza Node.js i Ollamę,
2. wykrywa sprzęt (GPU/VRAM/RAM/wolny dysk) i wyświetla katalog modeli
   z dopasowaniem i rekomendacją,
3. pyta, czy pobrać rekomendowane modele (albo `-Models auto` / `-SkipModel`),
4. tworzy profil `bielik` (`dsh bielik --from-default-profile web`),
5. zapisuje warstwę profilu (`config/profile.patch.yml` → `%USERPROFILE%\.dsh\profiles\bielik\cordis.patch.yml`),
   wybierając mały model do MCP (`bielik:1.5b` → `4.5b` → `11b`),
6. rejestruje bundle w profilu: `@local/bielik-ui` (pasek statusu) i
   `@local/bielik-preset` (preset `builder`), ustawia `builder` jako domyślny,
7. tworzy skrót **Bielik Harness** na pulpicie.

Kolejne uruchomienia są bezpieczne: istniejący profil nie jest nadpisywany,
poprzednia warstwa trafia do `cordis.patch.yml.bielik-bak`, a wybór modeli do
`config/models.selected.json`.

Opcje: `-SkipModel` (nie pobieraj modeli), `-Models auto|ask|skip`, `-Yes`
(bez pytania), `-NoShortcut` (bez skrótu).

## Paczka przenośna

Paczka **nie zawiera modeli** — waży ~0,1 MB i można ją rozpakować w dowolnym
katalogu. Instalator wykrywa GPU/VRAM/RAM/wolny dysk, sprawdza, które modele Bielik
są aktualnie dostępne do pobrania (Ollama lub Hugging Face), liczy dopasowanie do
sprzętu i rekomenduje zestaw. Wybrane modele pobiera do Ollamy i taguje jako
`bielik:1.5b`, `bielik:4.5b`, `bielik:11b`. Katalog obejmuje też modele potrzebne
serwerom MCP (SDXL, TripoSR) oraz zapasowy `qwen2.5-agent:3b`. Ścieżki są liczone
względem katalogu instalacji, więc przeniesienie folderu wymaga tylko ponownego
uruchomienia `install.ps1`.

## Katalog modeli i rekomendacje

```powershell
.\scripts\check-models.ps1 -Action recommend   # tabela + co pobrać
.\scripts\check-models.ps1 -Action install     # pobierz rekomendowane
.\scripts\check-models.ps1 -Action json        # dla skryptów/UI
```

Przykład dla tej maszyny (RTX 3050 6 GB, 24 GB RAM):

| ID | Model | GB | VRAM | Status | Rekomendacja |
|---|---|---|---|---|---|
| bielik-1.5b | Bielik 1.5B v3.0 Q8_0 | 1.7 | 2.5 | zainstalowany | TAK |
| bielik-4.5b | Bielik 4.5B v3.0 Q8_0 | 5.1 | 6 | GPU | TAK |
| bielik-11b | Bielik 11B v3.0 Q4_K_M | 6.7 | 8 | zainstalowany | TAK |
| sdxl-base | SDXL Base 1.0 (MCP obrazów) | 6.46 | 6 | zainstalowany | — |
| triposr | TripoSR (MCP 3D) | 1.56 | 4 | zainstalowany | — |

Zasady rekomendacji: model trafia na GPU, gdy `VRAM ≥ wymaganie`; w przeciwnym
razie działa z offloadem (CPU/GPU), ale nie jest rekomendowany, gdy rozmiar
przekracza 1,6 × VRAM. Brak miejsca na dysku (`rozmiar + 2 GB`) blokuje pobranie.

## Uruchamianie

```powershell
.\start-bielik.cmd
```

Skrypt ustawia `OLLAMA_API_KEY=ollama` (Ollama nie wymaga klucza, ale adapter pi-ai
wymaga niepustej referencji), startuje serwer statusu i uruchamia:

```
dsh bielik --port 5398
```

Interfejs: <http://127.0.0.1:5398> · status: <http://127.0.0.1:5399/status>.
Zatrzymanie: `.\stop-bielik.cmd` (albo Ctrl+C w oknie).

## Co jest w interfejsie

![Interfejs Bielik Harness](docs/screenshot.png)

- **Pasek „● Bielik · lokalnie”** w prawym górnym rogu nagłówka sesji — zielony, gdy
  model i narzędzia odpowiadają; po kliknięciu panel ze stanem każdego elementu stosu.
- **Tytuł karty** „Bielik Harness (lokalnie)”.
- **Wybór modelu** w menu sesji: `bielik:11b` (domyślny), `bielik:11b-q8`,
  `qwen2.5-agent:3b` (szybki zapas).
- **Narzędzia MCP** widoczne dla agenta jako `mcp__<serwer>__<narzędzie>`.

## Możliwości agentyczne (budowanie aplikacji)

Agent działa w pętli: plan → wywołanie narzędzi → wynik → korekta, więc może
iteracyjnie budować i testować aplikacje. Ma do dyspozycji zapis, odczyt i edycję
plików, `glob`/`grep`, PowerShell, `todo_write`, zadania w tle, subagenty,
workflow oraz `web_fetch`. Domyślny preset **builder** zawęża narzędzia
(bez plan-mode, office i web-search) i wymusza kolejność: plan w `todo_write`,
najmniejszy działający kod, uruchomienie, poprawki — dzięki temu prompt jest
krótszy, a kroki szybsze.

**Zweryfikowany przebieg** (`tests/agent-build.ps1`): Bielik sam zapisał `app.js`
(logika licznika), zapisał `index.html` (widok z przyciskiem), uruchomił
`node --check app.js` i zakończył z wynikiem — 3 wywołania narzędzi, ~5 min.
Test sprawdza powstanie plików, liczbę wywołań narzędzi i składnię JS.

Praktyczne zasady, które działają z 11B (są w `config/AGENTS.md` i w personie
presetu): wykonuj kroki bez pytania o zgodę, zapisuj **jeden plik na krok**,
pliki krótkie (do ~40 linii), a `write` wywołuj z `file_path` i `content`
(bez `offset`/`limit`, które należą do `read`). Przy dłuższych plikach model
bywa obcinany — wtedy warto zwiększyć limit tokenów lub dopisać plik kolejnym
krokiem.

## Workspace, sesje i delegacja

- **Workspace** wybiera się przy nowej sesji (prawy górny róg czatu); DSH pamięta
  katalog roboczy dla każdej sesji i pokazuje drzewo plików w panelu bocznym.
- **Sesje** można tworzyć wiele równolegle, wracać do nich i przeglądać historię;
  każda ma własny katalog roboczy i własny zestaw narzędzi (MCP są wspólne).
- **Delegacja do innych instancji/modeli:** preset `builder` ma `subagent`
  (`modelSelection: true`, `modelDiscovery: true`) oraz `subagent_fork` — agent
  może oddelegować podzadanie i wskazać model (np. `qwen2.5-agent:3b` do szybkich
  narzędzi, `bielik:11b` do trudnego fragmentu). Do orkiestracji wielu zadań służy
  preset **Standard** (workflow, agent teams, plan mode).
- **MCP w delegacji:** narzędzia MCP są rejestrowane w Hoście, więc podagenci
  widzą je tak samo jak agent główny.

## Serwery MCP

| Serwer | Narzędzia | Do czego |
|---|---|---|
| `graphify` | `query_graph`, `get_node`, `get_neighbors`, `shortest_path`, `god_nodes`, `graph_stats`, `get_section`, `get_community` | graf kodu projektu remoteAgent (3 197 węzłów, 8 784 krawędzi): gdzie co jest, zależności, wpływ zmiany |
| `local` | `llm` | tani lokalny model tekstowy (qwen2.5:3b) do streszczeń, tłumaczeń, klasyfikacji |
| `bielik-small` | `ask`, `classify`, `decide`, `summarize`, `rewrite`, `models` | mały Bielik (domyślnie 1.5B, zapas 4.5B/11B) do decyzji i pracy z tekstem |
| `td3d-tools` | `submit_bake`, `bake_character`, `cleanup_glb`, `job_status` | pipeline 3D: pieczenie postaci do atlasu chodu, remesh/decimate, kolejka zadań |
| `td3d-image` | `image_generate`, `image_status` | lokalny SDXL z projektu td3d: generowanie obrazów 2D i stan serwera (model, LoRA, kolejka, VRAM) |
| `imagegen` | `generate_image`, `list_image_models`, `image_health`, `list_generated` | przenośny wrapper MCP na dowolne lokalne API obrazów zgodne z OpenAI; zapis PNG w `graphics/` |

Przykłady poleceń do agenta:

- „Znajdź w grafie, gdzie jest implementowany router hybrydowy i co od niego zależy.”
- „Streszcz ten plik w 5 punktach.” (agent użyje `mcp__local__llm`)
- „Wygeneruj ikonę 1024×1024: biały orzeł na granatowym tle.” (`mcp__td3d-image__image_generate`)
- „Upiecz tę postać GLB do atlasu 8 kierunków.” (`mcp__td3d-tools__bake_character`)

## Zero płatnych tokenów

- Model domyślny to lokalny `bielik:11b`; każda sesja i podagent dziedziczą trasę
  `ollama`, dopóki użytkownik ręcznie nie wybierze innego modelu.
- W warstwie profilu wyłączone są providerzy wyszukiwania DeepSeek
  (`web-search-deepseek`, `web-deepseek-api`); `web_fetch` działa przez HTTP.
- Grafika idzie do lokalnego SDXL (port 1338), 3D do lokalnego `td3d`.
- Silnik DSH nie wysyła danych sesji bez jawnego działania użytkownika.

Jedyne połączenia sieciowe to instalacja (HF/Ollama) oraz `web_fetch`, gdy agent
zostanie o to poproszony.

## Model: dlaczego Bielik 11B v3.0

- **Oficjalny model Ollama** `speakleash/bielik-11b-v3.0-instruct` z szablonem
  obsługującym **tool calling** — warunek pracy w agencie z narzędziami.
- Trening **wielojęzyczny (32 języki europejskie), zoptymalizowany pod polski**;
  licencja Apache 2.0.
- 11B parametrów to najlepszy kompromis jakości i VRAM na tej maszynie; Q4_K_M
  (~6.7 GB) mieści się w 6–8 GB, a przy 6 GB część warstw trafia do RAM.
- Alternatywy w profilu: `bielik:11b-q8` (lepsza jakość, ~12 GB, wolniej) oraz
  `qwen2.5-agent:3b` (awaryjnie, szybki, do narzędzi).

## Wydajność i jakość (zmierzone na tej maszynie)

| Operacja | Czas |
|---|---|
| Pierwsze ładowanie modelu do pamięci | 60–80 s |
| Prompt agenta (~6,1 tys. tokenów, narzędzia + system) | ~35–45 s |
| Generowanie | ~3,5 tokena/s (59% CPU / 41% GPU, 6 GB VRAM) |
| Prosta odpowiedź bez narzędzi | ~2 min |
| Tur z wywołaniem narzędzia (`glob` → odpowiedź) | ~70 s |
| Zapis pliku + odczyt + odpowiedź (`write` → `read`) | ~3 min |
| Budowa 2 plików + `node --check` (3 narzędzia) | ~5 min |
| Dłuższe rozumowanie w UI | 3–5 min |

Model potrafi „myśleć na głos” i wplatać angielskie rozumowanie w treść odpowiedzi.
Aby to ograniczyć, połóż w katalogu roboczym sesji plik `AGENTS.md` z instrukcją
(np. „Odpowiadaj po polsku, bez ujawniania rozumowania; maksymalnie 3 zdania”).
Wzór: `config/AGENTS.md`.

## Konfiguracja

| Zmienna | Domyślnie | Znaczenie |
|---|---|---|
| `OLLAMA_API_KEY` | `ollama` | placeholder wymagany przez pi-ai |
| `OLLAMA_URL` | `http://127.0.0.1:11434` | Ollama (status) |
| `IMAGEGEN_ENDPOINT` | `http://127.0.0.1:1338/v1` | serwer SDXL (obrazy) |
| `IMAGEGEN_OUT_DIR` | `<harness>/graphics` | katalog zapisu PNG |
| `BIELIK_STATUS_PORT` | `5399` | port serwera statusu |
| `TD3D_QUEUE` | `C:/Users/wojci/td3d/queue` | kolejka zadań 3D |
| `GRAPH_JSON` | `…/remoteAgent/data/graphify/graph.json` | graf kodu |

Ścieżki MCP są wpisane w `config/profile.patch.yml`; przy przenoszeniu projektu na
inną maszynę zmień je i uruchom instalator ponownie.

## Testy

```powershell
powershell -ExecutionPolicy Bypass -File .\tests\smoke.ps1        # model, status, profil, SDXL
powershell -ExecutionPolicy Bypass -File .\tests\models.ps1       # katalog modeli i rekomendacje (offline)
powershell -ExecutionPolicy Bypass -File .\tests\agent-build.ps1  # agent buduje aplikację (kilka minut)
```

`smoke.ps1` sprawdza: model w Ollamie, serwer statusu, składanie profilu
(`dsh bielik --dump-config`, w tym preset `builder` i MCP `bielik-small`),
dostępność endpointu obrazów. `models.ps1` weryfikuje JSON katalogu i logikę
rekomendacji na syntetycznym sprzęcie (4/12/8 GB). `agent-build.ps1` uruchamia
`dsh headless` z Bielikiem, zleca zbudowanie aplikacji (`index.html`, `app.js`),
a potem sprawdza pliki, liczbę wywołań narzędzi i `node --check app.js`.

## Struktura

```
bielik-harness/
  install.ps1              instalator (sprzęt, modele, profil, MCP, skrót)
  start-bielik.cmd         start: status + dsh bielik
  stop-bielik.cmd          stop portów 5398/5399
  config/profile.patch.yml warstwa profilu (Ollama + MCP + preset builder)
  config/models.catalog.json  katalog modeli (LLM + MCP: SDXL, TripoSR)
  config/models.selected.json wybór modeli z ostatniej instalacji
  bundles/bielik-preset/   preset agenta „builder” (plan → kod → test → poprawki, delegacja)
  mcp/imagegen-mcp.mjs     MCP: generator obrazów (bez zależności)
  mcp/bielik-small-mcp.mjs MCP: małe Bieliki do decyzji i tekstu
  scripts/models.ps1       detekcja sprzętu + rekomendacje modeli
  scripts/check-models.ps1 CLI katalogu modeli
  scripts/status-server.mjs  lokalny /status dla UI
  ui/bielik-ui/            bundle klienta (pasek statusu)
  tests/smoke.ps1          test dymny
  tests/models.ps1         test katalogu i rekomendacji
  tests/agent-build.ps1    test agentyczny: budowa aplikacji
  README.md
```

## Licencja

- **Kod Bielik Harness:** GNU GPL v3 (plik `LICENSE` w repozytorium).
- **Model Bielik 11B v3.0 Instruct:** Apache 2.0 (SpeakLeash).
- **Silnik DeepSeek Harness:** licencja projektu DSH; ten projekt tylko go konfiguruje
  i dostarcza własne pluginy, nie modyfikuje plików instalacji.

## Ograniczenia

- Bielik 11B na 6 GB VRAM działa z częściowym offloadem — pierwsza odpowiedź może
  trwać kilkadziesiąt sekund, kolejne są szybsze (KV cache).
- Jakość tool callingu 11B jest niższa niż dużych modeli chmurowych; przy
  skomplikowanych łańcuchach narzędzi warto przełączyć się na `qwen2.5-agent:3b`
  albo zmniejszyć liczbę kroków.
- Bielik bywa „rozmowny”: bez wyraźnej instrukcji autonomii potrafi zapytać
  „czy kontynuować?” zamiast wykonać krok. Preset `builder` i `config/AGENTS.md`
  zawierają odpowiednie polecenia.
- W trybie `headless` agent może próbować eskalacji sandboxa i wpaść w pętlę
  błędów; test `agent-build.ps1` uruchamia się z `--permission-mode
  danger-full-access` w katalogu tymczasowym.
- `imagegen` i `td3d-image` wymagają uruchomionego serwera SDXL (`td3d img start`);
  bez niego narzędzia zwracają błąd połączenia.
- `td3d` i `graphify` zależą od istniejących instalacji w `C:\Users\wojci\...`;
  na innej maszynie trzeba wskazać własne ścieżki.
- Interfejs jest współdzielonym UI DSH — branding ogranicza się do tytułu karty
  i paska statusu, bez forka aplikacji.
