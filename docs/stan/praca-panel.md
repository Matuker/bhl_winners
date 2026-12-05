# Praca: panel, kontenery, README (gałąź `praca/panel`)

Maszyna 3. Zakres: `web/`, `docker/`, `docker-compose.yml`, README, skrypty uruchomieniowe. Wznowienie: ten plik + `git log praca/panel`.

## Jak przejąć (stan na 2026-12-05, ok. 19:50)

- Gałąź `praca/panel` (wypchnięta) zawiera całą pracę maszyny 3; drzewo czyste. Gałęzie agentów `worktree-agent-*` są w całości scalone — ich drzewa w `.claude/worktrees/` można usunąć (`git worktree remove`), nie zawierają nic ponad `praca/panel`.
- Żaden agent ani kontener nie działa. Wolumeny Dockera zostały (bez `down -v`).
- Szybka kontrola po przejęciu: `cd web; npm install --maxsockets=2 --fetch-retries=6; npm test; npm run build` (oczekiwane 152/152 i zielone budowanie).
- Środowisko tej maszyny: **brak Rusta** (`cargo`/`rustup`); Docker działa, obrazy `sztafeta-server`, `sztafeta-dev`, `sztafeta-proto` zbudowane lokalnie (sprzed zmian panelu z tej gałęzi). Sieć zrywa połączenia: `npm install` tylko z `--maxsockets=2`; Docker Hub pobierał 20–100 KB/s; `npm ci` w budowie obrazu `server` padł raz na ECONNRESET.
- Do pracy nad W4 czekamy na decyzję właściciela (pierwsze pytanie niżej). Wariant (b): `docker compose up -d server` (port 8080, sprawdzone 200), panel deweloperski `cd web; npm run dev` z adresem serwera 8080, feeder kompilowany w obrazie `sztafeta-dev`.
- Zasady z polecenia właściciela: praca przez subagentów Sonnet (effort medium), najwyżej 2 naraz w osobnych drzewach, rozłączne pliki; nie ruszać `mobile/`, `server/`, `tests/` (usterki tylko opisywać); kontraktów nie zmieniać bez zgody; plan B tylko po pytaniu; push tylko `git push origin praca/panel`; nie edytować `docs/STAN-PRAC.md`; wzornik `/wzornik` czeka na akceptację.

## Stan etapów

| Etap | Stan |
|---|---|
| 1. W4 do końca | **częściowo; reszta czeka na decyzję właściciela** — brak Rusta na maszynie (`cargo`, `rustc`, `rustup` nieobecne, sprawdzone `which`); od etapu 2 jest możliwy wariant z serwerem w kontenerze. Scalone: centrowanie mapy (`easeTo`), znacznik klikniętego miejsca (`SpotMarker`), ukrywanie kolizji etykiet, `maxBounds` = dane + 25%, etykieta lotu w topologii odsunięta od podpisu węzła, układ bez przewijania 1920×1080 i 1536×730 — wszystko tylko na `?mock=1`. Nie sprawdzone: 20 poleceń + `stock/sources`, ścieżka sztabu i spedytora, feeder, utrata połączenia |
| 2. Kontenery | **zrobione poza obrazami Fluttera.** Zbudowane: `server` (26 min, głównie pobieranie obrazów bazowych), `proto`, `dev` (`test-rust`, `data` — zbudowane, nieuruchomione). `test-mobile`/`apk` (obraz cirruslabs/flutter) nie pobierane. `sim` = `scenario demo --server http://server:8080 --pace demo --loop --data /app/data`, pętla działa. `sim` i `e2e`: `healthcheck: disable` (healthcheck obrazu serwera wieszał je w „starting”). `test-web`: `npm ci` na wolumenie nazwanym bez EBUSY, build zielony, kończy się `npm test` → teraz „Missing script: test” (etap 3). Dart z kontenera `proto` identyczny bajt w bajt z `mobile/lib/gen/` (4 pliki) |
| 3. Testy panelu (`npm test`, `test-web`) | **zrobione.** Vitest + jsdom + Testing Library; 152 testy w 7 plikach (API 33, magazyn stanu 17, sztab 41, spedytor 25, topologia 17, `App` 7, kontrast 12); mapa jako atrapa modułu. Celowe zepsucie ścieżki w `commands.ts` wywraca 4 testy |
| 4. Recenzja panelu | **zrobione (drobne poprawki).** Usunięta poświata utrudnień na mapie; kolory tras/utrudnień z tokenów; polskie nazwy zdarzeń w osi czasu topologii (test zaktualizowany); „Anuluj” w spedytorze → `Button`. Niepoprawione (wymagają nowych komponentów w `ui/`, czyli zmiany biblioteki — decyzja właściciela): WAŻNE — `Modal`, `Empty`, `Field`, `Select`, `TextInput` lokalnie w `hq/controls.tsx`; lokalny `Switch` w `dispatcher/Fleet.tsx`. DROBNE — wiek kontaktu pojazdu powielony (`Fleet.tsx`, `markers.tsx`; `AgeTag` przyjmuje tylko `Info`); własne zakładki/menu „Więcej” (`MapPanel`, `FeedDrawer`, `App`, `HqView`); `flash-change` w `styles.css` i kolory w `map/style.ts` na sztywno |
| 5. X1: README, skrypty pokazu | **zrobione z miejscami do uzupełnienia.** `README.md` wg spec 11 §5 (wstęp + 8 sekcji, Mermaid, technologie, kryteria). Skrypty `scripts/demo.{sh,ps1}` (profil demo w tle, czekanie na 200 z `/v1/bootstrap`, adresy `/`, `/spedytor`, `/topologia`, IP laptopa; `-NoBuild`) i `scripts/test.{sh,ps1}` (`test-rust`, `test-web`, opcjonalnie `test-mobile`, E2E). `.ps1` bez polskich znaków (kodowanie w PS 5.1). 6 miejsc „DO UZUPEŁNIENIA”: zrzut ekranu `docs/prezentacja/zrzut-ekranu.png`; APK (maszyna 1); pomiar transferu (maszyna 2; 105 B / 80 B opisane jako cele spec, nie pomiar); wynik E2E po naprawie serwera (teraz uczciwie 6/14); wyniki `test-rust` i `test-mobile`. Licencje bibliotek wpisane z pamięci — oznaczone do weryfikacji. `demo.ps1` z przebudową padł na `npm ci` w obrazie (ECONNRESET, sieć); `-NoBuild` na starych obrazach: 200, adresy wypisane. Obrazy nie zawierają jeszcze zmian panelu z tej gałęzi |

## Sprawdzone przez orkiestratora

| Komenda | Wynik |
|---|---|
| `git checkout -b praca/panel origin/master` | gałąź z `1d2c5c0` |
| `cd web && npm install` | ECONNRESET przy pobieraniu paczek (2×); `npm install --maxsockets=2 --fetch-retries=6` przeszło |
| `cd web && npm run build` | zielone; ostrzeżenie: paczka JS 1,55 MB (> 1500 kB) |
| scalenie W4 (część) + `npm run build` | zielone |
| `docker compose up -d server`; `curl localhost:8080/v1/bootstrap`; `curl localhost:8080/` | 200; 200 |
| scalenie etapu 3; `cd web && npm test`; `npm run build` | 152/152 zielone (14 s); zielone |
| `docker compose --profile test run --rm test-web` | kod 0; 152/152 zielone (9 s) |
| scalenie X1; `bash -n scripts/{demo,test}.sh`; `Parser::ParseFile` dla `.ps1` | bez błędów; 0 błędów |
| scalenie etapu 4; `npm test`; `npm run build` | 151/152 (test oczekiwał `NeedReported`) → po poprawce testu 152/152; zielone |

## Zgłoszenia kontraktu

- `web/src/api/types.ts` nie ma typu `StockSource` (`{site_id, name, available, travel_s, suggested}`, spec 05 §3); `stockSources` w `commands.ts` zwraca `unknown`. Wymaga zgody właściciela.

## Usterki serwera do przekazania maszynie 2

- **Scenariusz demo pada na serwerze z obrazu** (`docker compose --profile test run --rm e2e` → kod 1 po 10,9 s; `sim --loop` to samo): kroki 1–3 OK; krok 4 „przekroczono czas oczekiwania (8.0 s) na: trzy zlecenia w stanie offered z ofertami”, kaskadowo 5, 6, 7, 10 („brak zlecenia A”); krok 13 — brak alertu prognozy (`forecasts` bez alertów); krok 14 — ponowny kontakt 118 B przy limicie 100 B. Razem 6/14 OK, 7 błędów, 1 niesprawdzony. Serwer z domyślnymi `--demo-timeouts` i auto-ofertą; przyczyna niezbadana.
- Usługa `e2e` nie przekazuje `--restart-cmd`, więc krok 11 (restart serwera) `sz-sim` raportuje jako niesprawdzony; sprawdza go tylko `tests/e2e/run.sh`.

## Następny krok

1. Po decyzji właściciela: dokończyć W4 na prawdziwym serwerze (20 poleceń + `stock/sources`, ścieżka sztabu i spedytora, feeder, utrata połączenia, układ na prawdziwych danych).
2. Przebudować obraz `server` z tej gałęzi (`scripts/demo.ps1` bez `-NoBuild`) przy działającej sieci.
3. Zweryfikować licencje w README narzędziowo; uzupełnić miejsca „DO UZUPEŁNIENIA” po wynikach maszyn 1 i 2.

## Pytania do właściciela

- Jak uruchomić serwer i feeder dla W4 bez Rusta na maszynie? (a) instalacja rustup (ok. 20 min); (b) serwer z kontenera `server` (działa, 0 min) + feeder w obrazie `sztafeta-dev` (pierwsza kompilacja kilka minut); (c) wskazanie istniejącego Rusta.
- Czy dodać `StockSource` do `types.ts`?
- Kontrast: `critical` 5,2–5,7:1, akcent 6,1–6,7:1 na powierzchniach; test sprawdza 4,5:1. Czy 7:1 ze spec 08 §2 dotyczy kolorów stanu (zmiana tokenów albo spec)?
- Skład zespołu w README wzięty z autorów commitów (Mateusz Giermek, Natan, Przemysław Borczak) — do potwierdzenia.
- Nowe komponenty w `ui/` (`Modal`, `Empty`, `Field`, `Select`, `TextInput`, `Switch`, ew. `Tabs`, `Menu`) — zmiana biblioteki, czy robić?
- Format `author` w `POST /api/keys/revoke`: dane wzorcowe mają `dev-wh-11` (prośby o rolę) i `wh-10` (`info.author`). Który jest właściwy?
