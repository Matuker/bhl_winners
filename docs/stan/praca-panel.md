# Praca: panel, kontenery, README (gałąź `praca/panel`)

Maszyna 3. Zakres: `web/`, `docker/`, `docker-compose.yml`, README, skrypty uruchomieniowe. Wznowienie: ten plik + `git log praca/panel`.

## Stan etapów

| Etap | Stan |
|---|---|
| 1. W4 do końca | w toku (agent A, drzewo robocze) |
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

## Usterki serwera do przekazania maszynie 2

(brak na razie)

## Następny krok

Odbiór raportów agentów A i B, przegląd, scalenie do `praca/panel`.

## Pytania do właściciela

(brak na razie)
