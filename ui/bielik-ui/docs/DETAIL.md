# @local/bielik-ui

Pasek statusu lokalnego stosu **Bielik Harness** w interfejsie webowym DSH.

## Co robi

- Dodaje w komponerze czatu dyskretny przycisk **● Bielik · lokalnie**, którego kolor
  odzwierciedla stan lokalnego stosu.
- Po kliknięciu otwiera panel ze stanem: model Bielik (nazwa, rozmiar, czy jest
  w pamięci), serwery MCP (`graphify`, `local`, `td3d-tools`, `imagegen`) oraz adres
  serwera statusu.
- Odświeża dane co 15 s z `http://127.0.0.1:5399/status` (serwer
  `scripts/status-server.mjs` z pakietu Bielik Harness).
- Ustawia tytuł karty na „Bielik Harness (lokalnie)”.

## Zależności

Tylko React z tabeli modułów przeglądarki. Zero pakietów npm, zero zewnętrznych
requestów poza lokalnym serwerem statusu.

## Wygląd

Wykorzystuje zmienne motywu DSH (`--dsw-*`) z bezpiecznymi fallbackami, więc działa
w trybie jasnym i ciemnym.
