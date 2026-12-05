# Praca: panel, kontenery, README (gałąź `praca/panel`)

Maszyna 3. Zakres: `web/`, `docker/`, `docker-compose.yml`, README, skrypty uruchomieniowe. Wznowienie: ten plik + `git log praca/panel`.

## Stan etapów

| Etap | Stan |
|---|---|
| 1. W4 do końca | **zablokowane: brak Rusta na maszynie** (`cargo`, `rustc`, `rustup` nieobecne, sprawdzone `which`). Scalone: centrowanie mapy (`easeTo`), znacznik klikniętego miejsca (`SpotMarker`), ukrywanie kolizji etykiet, `maxBounds` = dane + 25%, etykieta lotu w topologii odsunięta od podpisu węzła, układ bez przewijania 1920×1080 i 1536×730 — wszystko tylko na `?mock=1`. Nie sprawdzone: 20 poleceń + `stock/sources`, ścieżka sztabu i spedytora, feeder, utrata połączenia |
| 2. Kontenery | w toku (agent B, drzewo robocze) |
| 3. Testy panelu (`npm test`, `test-web`) | czeka |
| 4. Recenzja panelu | czeka |
| 5. X1: README, skrypty pokazu | czeka |

## Sprawdzone przez orkiestratora

| Komenda | Wynik |
|---|---|
| `git checkout -b praca/panel origin/master` | gałąź z `1d2c5c0` |
| `cd web && npm install` | ECONNRESET przy pobieraniu paczek (2×); `npm install --maxsockets=2 --fetch-retries=6` przeszło |
| `cd web && npm run build` | zielone; ostrzeżenie: paczka JS 1,55 MB (> 1500 kB) |
| scalenie W4 (część) + `npm run build` | zielone |

## Zgłoszenia kontraktu

- `web/src/api/types.ts` nie ma typu `StockSource` (`{site_id, name, available, travel_s, suggested}`, spec 05 §3); `stockSources` w `commands.ts` zwraca `unknown`. Wymaga zgody właściciela.

## Usterki serwera do przekazania maszynie 2

(brak na razie)

## Następny krok

Odbiór raportów agentów A i B, przegląd, scalenie do `praca/panel`.

## Pytania do właściciela

- Jak uruchomić serwer i feeder dla W4 bez Rusta na maszynie? (a) instalacja rustup; (b) serwer i feeder w kontenerach (`server`, `dev`); (c) wskazanie istniejącego Rusta.
- Czy dodać `StockSource` do `types.ts`?
