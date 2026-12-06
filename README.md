# SZTAFETA

System, który utrzymuje przepływ informacji o pomocy (potrzeby placówek, stany magazynów, zlecenia przewozu, blokady dróg) bez internetu: podpisane komunikaty wędrują z telefonu na telefon, także w pojazdach floty, aż trafią do serwera sztabu działającego na laptopie. BEST Hacking League 2026, kategoria Software, temat „Cyfrowa Tarcza: Systemy Odporne na Kryzys”.

> **DO UZUPEŁNIENIA (zrzut ekranu):** zrzut panelu sztabu, ekranu telefonu i topologii, zapisany jako `docs/prezentacja/zrzut-ekranu.png` i wstawiony tutaj: `![SZTAFETA: panel, telefon, topologia](docs/prezentacja/zrzut-ekranu.png)`. Pliku jeszcze nie ma; zrzut do wykonania przez właściciela (po uruchomieniu pokazu).

## 1. Uruchomienie

Wymagany jest tylko Docker (Docker Desktop na Windows 11).

| Cel | Komenda |
|---|---|
| Cała ścieżka bez sprzętu: serwer, panel i symulowane telefony w pętli | `docker compose --profile demo up` |
| Sam serwer z panelem | `docker compose up` |
| Natywnie, bez Dockera (potrzebny Rust) | `cd server && cargo run -p sz-server -- --data ../data --web ../web/dist` |
| Czysty start (kasuje dziennik) | `docker compose down -v` |

Skróty z oczekiwaniem na gotowość serwera i wypisaniem adresów: `scripts/demo.sh` (Linux, macOS, Git Bash) i `scripts/demo.ps1` (Windows PowerShell 5.1).

**Zlecenia tylko dla prawdziwych kierowców.** `docker compose up` startuje serwer z `--real-drivers-only` (zmienna `SZ_REAL_DRIVERS_ONLY`, domyślnie `true`): zlecenia trafiają tylko do pojazdów, którym sztab nadał kierowcę na prawdziwym telefonie. Symulator (`--profile demo`) jeździ kierowcami demo, więc uruchamiaj go z `SZ_REAL_DRIVERS_ONLY=false`.

**Stan przed testami.** Po zarejestrowaniu telefonów: `scripts/stan.sh zapisz` (Windows: `scripts\stan.ps1 zapisz`) zapisuje migawkę całego stanu serwera, a `scripts/stan.sh przywroc <plik>` po testach przywraca dokładnie ten stan, z rolami telefonów. Szczegóły i ograniczenia: `docs/spec/11-demo-i-prezentacja.md`.

**Dane wyjściowe pokazu.** Po starcie panel jest pusty: `scripts/dane.sh [--reset]` (Windows: `scriptsdane.ps1 [-Reset]`) wczytuje z `data/scenario/dane-demo.json` otwarte potrzeby, pozycje ciężarówek, utrudnienia, komunikaty i stany magazynów (część potrzeb idzie przez mesh, więc Topologia też żyje). Niczego nie zleca ani nie nadaje ról; powtórka nie dubluje danych. Seeder działa z obrazu Dockera (`docker compose --profile tools run --rm seed`), a bez Dockera z `SZ_NATIVE=1`. Format i procedura: `docs/spec/11-demo-i-prezentacja.md`.

Panel to trzy osobne aplikacje, każda na własnym porcie, podawane przez ten sam serwer (inny port hosta: `SZ_PORT`, `SZ_PORT_DISPATCH`, `SZ_PORT_TOPOLOGY`, np. `SZ_PORT=9080 docker compose up`):

| Aplikacja | Adres |
|---|---|
| Sztab centralny | http://localhost:8080/ |
| Spedycja | http://localhost:8081/ |
| Topologia (na projektor) | http://localhost:8082/ |

Telefony łączą się z adresem laptopa w sieci lokalnej (`http://<IP laptopa>:8080`); zapora Windows musi przepuszczać port 8080 (porty 8081 i 8082 tylko przy otwieraniu Spedycji i Topologii z innego komputera). Podział na porty rozdziela systemy dla ich użytkowników; nie jest kontrolą dostępu (każdy port udostępnia to samo API, brak uwierzytelniania). Skrypt demo wypisuje wykryte adresy IP.

**Aplikacja na telefon (APK, Android).** Docelowe budowanie pełnego APK w kontenerze (`docker compose run --rm apk`, wynik `dist/sztafeta.apk`) jest zdefiniowane, ale w tej dokumentacji niesprawdzone. Role (placówka, kierowca, magazynier) nadaje sztab; bez nadania telefon jest mieszkańcem.

> **Stan APK (sprawdzony natywnie).** Próbne APK Nearby buduje się poleceniem `cd mobile && flutter build apk --debug -t lib/main_nearby_probe.dart` (wymagało zejścia z `permission_handler` na 12.0.3, bo linia 13.x potrzebuje platformy Androida 37, której AGP 8.9.1 nie rozpoznaje). **Test Nearby Connections na telefonach w trybie samolotowym nie został jeszcze wykonany.** Budowanie pełnego APK jest w toku; link do pliku nie jest podany.

## 2. Architektura

```mermaid
flowchart LR
  subgraph Teren["Teren — bez infrastruktury"]
    P["Placówka<br/>(Flutter)"]
    M["Mieszkaniec<br/>(Flutter, tylko odczyt)"]
    K["Kierowca<br/>(Flutter)"]
  end
  subgraph Sztab["Sztab — laptop albo Raspberry Pi, sieć lokalna"]
    S["sz-server<br/>(Rust, jeden plik)"]
    DB[("SQLite WAL<br/>dziennik zdarzeń")]
    PL["Planista ALNS"]
    RT["Routing<br/>graf OSM"]
    W["Panel web: trzy aplikacje<br/>sztab · spedycja · topologia"]
  end
  P <-- "mesh" --> M
  M <-- "mesh" --> K
  P <-. "mesh" .-> K
  K <-- "POST /v1/sync<br/>(brama)" --> S
  S --- DB
  S --- PL
  S --- RT
  W <-- "JSON + WebSocket" --> S
```

Brama to nie osobny komponent: każdy telefon, który w danej chwili widzi adres serwera, wykonuje `POST /v1/sync` i przy okazji przenosi wszystko, co zebrał z meshu. Pełny opis: [docs/spec/02-architektura.md](docs/spec/02-architektura.md), przegląd w 10 minut: [docs/OVERVIEW.md](docs/OVERVIEW.md).

## 3. Jak to działa

**Dziennik zdarzeń.** Każda zmiana (zgłoszenie potrzeby, status punktu, potwierdzenie kierowcy) to małe zdarzenie w formacie Protocol Buffers, podpisane kluczem Ed25519 autora i dopisane do jego dziennika. Stan (mapa, kolejka, lista potrzeb) jest wynikiem złożenia zdarzeń. Duplikat z innej drogi rozpoznaje się po `(autor, numer)`. Przekaźnik nie musi być zaufany, bo odbiorca sprawdza podpis. Mieszkaniec nie ma klucza, więc nie może nic napisać. Serwer po restarcie odtwarza stan z dziennika SQLite.

**Synchronizacja.** Dwa urządzenia wymieniają najpierw 8-bajtowy skrót stanu; gdy jest równy, kontakt kończy się po kilkudziesięciu do ok. 120 B (zależnie od długości nazw urządzeń; w scenariuszu E2E zmierzono 118 B). W przeciwnym razie idą tylko brakujące zdarzenia, najważniejsze najpierw (np. unieważnienie klucza), w paczkach kompresowanych DEFLATE ze wspólnym słownikiem. Pojedyncze zgłoszenie potrzeby kosztuje na łączu 103 B (w JSON: 306 B). Panel topologii pokazuje na żywo trzy liczniki: bajty na łączu, przed kompresją i jako JSON.

**Mesh.** W pokazie telefony pracują w trybie samolotowym i wymieniają zdarzenia przez Nearby Connections po Bluetooth (strategia P2P_CLUSTER). Ten sam protokół działa przez transport LAN (UDP + TCP), co pozwala testować bez telefonów. Telefon widzący serwer jest bramą. Kolejka kierowcy zmienia się dopiero po jego potwierdzeniu propozycji.

**Planista.** Pilność potrzeb wynika z „na ile wystarczy”. Algorytm ALNS wybiera magazyn i pojazd, a zlecenie trafia jako oferta do firmy przewozowej. Gdy firma odmówi albo milczy, przeliczany jest przyrostowo tylko ten fragment planu, który odpadł; zaakceptowane trasy nie są ruszane. Przy każdym przydziale serwer podaje jedno zdanie wyjaśnienia. Serwer prowadzi też ewidencję magazynów (stan, rezerwacje, dostępne, prognoza wyczerpania); stany idą wyłącznie z telefonu magazyniera na serwer.

**Trasy.** Graf drogowy Warszawy z OpenStreetMap (ok. 1 MB) jest w telefonie. Kierowca zgłasza utrudnienie jednym dotknięciem, wiarygodność rośnie z potwierdzeń niezależnych autorów, a telefon sam liczy objazd (A* w Dart, Dijkstra w Rust). Trasy nie są przesyłane.

## 4. Technologie i źródła danych

| Technologia | Do czego | Dlaczego |
|---|---|---|
| Rust (axum, tokio) | serwer, planista, symulator | jeden plik wykonywalny bez zależności (laptop, Raspberry Pi); typy chronią kontrakty między modułami; szybki, deterministyczny ALNS |
| SQLite w trybie WAL (rusqlite) | dziennik zdarzeń serwera | zero usług zewnętrznych; stan odtwarzany z dziennika |
| Protocol Buffers (proto3) | format zdarzeń i paczek | 103 B zamiast 306 B w JSON (pojedyncze zgłoszenie, pomiar `sz-sim measure`); podpis nad surowymi bajtami |
| Ed25519 (`ed25519-dalek`, `cryptography`) | podpisy zdarzeń | podpis 64 B, weryfikacja offline |
| Flutter (Android) | jedna aplikacja, cztery role | wspólny rdzeń dla ról; widok zależy od nadania sztabu |
| Nearby Connections (Bluetooth) | mesh telefon–telefon w trybie samolotowym | obowiązkowy element pokazu; protokół niezależny od transportu |
| Graf OSM na urządzeniu | objazdy offline | trasa reaguje na nowe blokady bez serwera |
| PMTiles (Protomaps) | mapa wektorowa Warszawy | jeden plik, zero serwera kafli |
| React + TypeScript + Vite, Tailwind v4, MapLibre GL JS | trzy osobne aplikacje: sztab centralny, spedycja, topologia (osobne budowania Vite, wspólny kod) | cienki klient: stan przez WebSocket; podawany przez ten sam serwer |
| Docker Compose | uruchamianie, testy, budowanie | odtwarzalność dla jury, jedna komenda |

**Biblioteki.** Licencje sprawdzone narzędziowo dla bezpośrednich zależności: Rust z `cargo metadata` (pole `license`), panel z `package.json` zainstalowanych pakietów w `node_modules`, aplikacja z plików `LICENSE` pakietów w pamięci podręcznej pub (wersje z `pubspec.yaml`). Zależności pośrednie nie były sprawdzane.

| Obszar | Biblioteki (wersja z manifestu) | Licencje |
|---|---|---|
| Serwer (`server/Cargo.toml`) | tokio 1, axum 0.8, tower-http 0.6, rusqlite 0.37 (SQLite wbudowany), ed25519-dalek 2, sha2 0.10, prost 0.14, flate2 1 (zlib-rs), serde 1, serde_json 1, anyhow 1, thiserror 2, rand 0.9, rand_chacha 0.9, clap 4, tracing 0.1, tracing-subscriber 0.3, hex 0.4; do budowania: prost-build, protoc-bin-vendored | MIT: tokio, axum, tower-http, rusqlite, tracing, tracing-subscriber, protoc-bin-vendored; MIT lub Apache-2.0: sha2, flate2, serde, serde_json, anyhow, thiserror, rand, rand_chacha, clap, hex; BSD-3-Clause: ed25519-dalek; Apache-2.0: prost, prost-build; zlib-rs (wewnątrz flate2): Zlib; SQLite (wbudowany w rusqlite): domena publiczna wg dokumentacji SQLite, nie sprawdzano narzędziowo |
| Panel (`web/package.json`) | react, react-dom 19, react-router-dom 7, zustand 5, maplibre-gl 6, pmtiles 4, @protomaps/basemaps 5, lucide-react 1, @fontsource-variable/inter 5; narzędzia: Tailwind 4 (@tailwindcss/vite), Vite 8, Vitest 5, Testing Library, jsdom, @types/*, TypeScript 7 | MIT: react, react-dom, react-router-dom, zustand, Tailwind, Vite, Vitest, Testing Library, jsdom, @types/*; BSD-3-Clause: maplibre-gl, pmtiles, @protomaps/basemaps; ISC: lucide-react; OFL-1.1: @fontsource-variable/inter (czcionka Inter); Apache-2.0: TypeScript |
| Aplikacja (`mobile/pubspec.yaml`) | flutter_riverpod 3, sqlite3 2, sqlite3_flutter_libs, path_provider, path, cryptography 2, protobuf 3, fixnum, nearby_connections 4, permission_handler 12.0.3, http 1, flutter_map 8, latlong2, geolocator 14, battery_plus 7, vector_map_tiles, vector_map_tiles_pmtiles, cupertino_icons | MIT: flutter_riverpod, sqlite3, sqlite3_flutter_libs, permission_handler, geolocator, vector_map_tiles_pmtiles, cupertino_icons; BSD-3-Clause: flutter_map, protobuf, http, path_provider, path, fixnum, battery_plus, vector_map_tiles; BSD-2-Clause: nearby_connections; Apache-2.0: cryptography, latlong2. Natywna SQLite w `sqlite3_flutter_libs` nie była sprawdzana |

**Dane.**

| Źródło | Użycie | Licencja |
|---|---|---|
| OpenStreetMap | graf drogowy `data/graph/warszawa.szg` (baza pochodna) i podkład mapy; mapa pokazuje „© OpenStreetMap” | ODbL 1.0 |
| Protomaps (zestaw podstawowy z OSM i Natural Earth) | kafle `data/tiles/warszawa.pmtiles` | ODbL (OSM), Natural Earth: domena publiczna |
| Noto Sans (glify PBF) | czcionki map offline | SIL OFL 1.1 (`data/map-assets/fonts/OFL.txt`) |
| tangrams/icons (sprite z protomaps/basemaps-assets) | ikony map | MIT |

Szczegóły i polecenia budowania danych: [docs/dane.md](docs/dane.md).

## 5. Jak spełniamy kryteria

| Kryterium | Waga | Co pokazujemy |
|---|---|---|
| Innowacyjność | 30% | Przeliczanie przyrostowe ALNS z zamrożeniem i karą za zmianę planu; jedno zdanie wyjaśnienia przy każdym przydziale; wiarygodność utrudnień z niezależnych, podpisanych potwierdzeń; objazd liczony na telefonie offline; prognoza wyczerpania zapasów; flota jako nośnik danych |
| Odporność | 20% | Brak chmury: serwer to jeden plik w sieci lokalnej; aplikacje działają w pełni offline; mesh telefon–telefon; pokaz w trybie samolotowym; skrót stanu 8 B przy kontakcie bez zmian i wymiana tylko braków; format binarny i kompresja paczek ze wspólnym słownikiem, z licznikiem bajtów na żywo; priorytety transmisji; odtwarzanie po restarcie |
| Praktyczność | 20% | Pełna ścieżka od zgłoszenia do potwierdzonej dostawy na sześciu rolach; pilność z „na ile wystarczy”; ewidencja magazynów z rezerwacjami i zlecaniem przewozu firmom; role nadawane przez sztab; publiczna mapa pomocy tylko do odczytu |
| Design | 20% | Minimalistyczny interfejs operacyjny: jedna czcionka, jeden akcent, ruch tylko tam, gdzie niesie informację; ciemny motyw; główna akcja w 1 dotknięciu (zgłoszenie potrzeby w 3); wiek i źródło przy każdej informacji; kolor nigdy jedynym nośnikiem |
| Kompletność | 10% | Idempotentne łączenie zdarzeń pokryte testami niezależności od kolejności; wektory zgodności Rust ↔ Dart; scenariusz E2E; uruchomienie jedną komendą; uczciwa lista atrap |

Powyższa tabela opisuje założenia projektu. Co z tego jest sprawdzone, pokazuje sekcja „Testy”.

**Pomiar transferu** (`sz-sim measure --server http://127.0.0.1:18120 --data data`, serwer natywny z danymi scenariusza demo; liczby w bajtach):

| Paczka | Zdarzeń | Na łączu | Przed kompresją | Jako JSON | Oszczędność vs JSON | Oszczędność vs surowe |
|---|---|---|---|---|---|---|
| Startowa (pierwsza synchronizacja pustego telefonu, przez HTTP z prawdziwym serwerem) | 29 | 2959 | 4396 | 9442 | 68,7% | 32,7% |
| Nadrabianie (telefon po godzinie offline, 60 zdarzeń różnych typów; serwer w pamięci) | 60 | 5202 | 6820 | 17236 | 69,8% | 23,7% |
| Pojedyncze zgłoszenie (potrzeba krytyczna, placówka → mieszkaniec; mesh w pamięci) | 1 | 103 | 103 | 306 | 66,3% | 0,0% |

Kontakt bez zmian (sam `Hello` + `Done`): **118 B** łącznie w obie strony w kroku 14 scenariusza E2E (nazwy urządzeń „Kierowca K3”/„Kierowca K2”; limit sprawdzany w teście: 120 B). Rozmiar paczki startowej zależy od losowych kluczy, dlatego powtórny pomiar może różnić się o kilkadziesiąt bajtów (bez serwera HTTP wyszło 2990 B).

## 6. Testy

| Co | Komenda | Pokrycie |
|---|---|---|
| Wszystko w kontenerach | `scripts/test.sh` lub `scripts/test.ps1` (opcja `mobile` / `-Mobile`: dodatkowo Flutter; `e2e` / `-OnlyE2E`: tylko E2E) | poniższe cztery |
| Rust | `docker compose --profile test run --rm test-rust` | `cargo test --workspace`: rdzeń, synchronizacja, domena, trasy, planista, serwer, symulator |
| Panel | `docker compose --profile test run --rm test-web` | `npm ci`, sprawdzenie typów, budowanie, Vitest |
| Aplikacja | `docker compose --profile test run --rm test-mobile` | `flutter analyze`, `flutter test`, wektory zgodności z `testdata/vectors/` |
| Scenariusz E2E | `scripts/test.sh e2e` lub `scripts	est.ps1 -OnlyE2E` | `sz-sim scenario demo --assert` na serwerze z obrazu (kroki 1-10, 12-14), potem restart kontenera serwera i `check-state --compare` (krok 11); kod wyjścia = wynik, 14/14 |

Natywnie: `cd server && cargo test --workspace`, `cd web && npm test`, `tests/e2e/run.sh` (ten ostatni obejmuje też restart serwera na tej samej bazie).

Wyniki sprawdzone na gałęzi `master` (natywnie, nie w kontenerach):

- **Rust** (`cd server && cargo test --workspace`): 455 testów zielonych, 0 czerwonych, 12 pominiętych.
- **Panel** (`cd web && npm test`): 161 testów zielonych; dodatkowo 16 testów integracyjnych, które bez serwera są pomijane, a na prawdziwym serwerze przechodzą 16 z 16.
- **Aplikacja** (`flutter test`): przed poprawkami po recenzji paczki M10 było 480 testów zielonych; poprawki są w toku, więc liczby końcowej nie podajemy.
- **Scenariusz E2E, natywnie** (`tests/e2e/run.sh`, kod wyjścia 0): 12 z 14 kroków w pełni sprawdzonych, 0 błędów. Krok 8 (blokada mostu) sprawdzony częściowo: żadna trasa planu nie przechodziła przez most przed blokadą, więc „nowe trasy” sprawdzono tylko jako przeliczenie planu i brak tras przez blokadę. Krok 11 (restart serwera) sprawdza sam skrypt: stan po restarcie jest identyczny.
- **W kontenerach** (`docker compose --profile test ...`) po ostatnich poprawkach testy ani E2E nie były jeszcze powtórzone; w szczególności `test-mobile` nie został uruchomiony.

## 7. Co jest atrapą i co dalej

Atrapy i ograniczenia:

- SMS i LoRa: tylko w interfejsie („kanał niedostępny w demo”) i na slajdzie.
- Klucze demo są wyprowadzane ze wspólnej frazy; aktywacja demo nadaje role z góry.
- Szyfrowanie dla adresatów jest zaprojektowane, nie zaimplementowane: zlecenia i propozycje idą meshem jawnie.
- Mesh na Bluetooth wymaga prawdziwych telefonów; testowany jest głównie transportem LAN i symulatorem (test Nearby na telefonach w trybie samolotowym jeszcze nie wykonany, patrz sekcja 1).
- Kontrast kolorów stanu w panelu to 5,2–6,7:1 przy teście 4,5:1; spec zakłada 7:1 (decyzja otwarta).
- Panel: kilka komponentów (`Modal`, `Select`, `Switch` i in.) jest zdefiniowanych lokalnie zamiast w bibliotece `ui/`.
- `GET /api/state` jest widokiem sztabu i zwraca pełny stan niezależnie od `X-Actor`; panel w pokazie działa jako sztab, a ograniczenia firmy dotyczą poleceń i listy źródeł magazynowych.

Dalej: moduł w mObywatelu (gotowa sieć użytkowników), LoRa w pojazdach, szyfrowanie dla adresatów, podpis głowy łańcucha, wiele regionów, wysoka dostępność serwera.

## 8. Zespół i sposób pracy

> **DO UZUPEŁNIENIA (właściciel):** skład zespołu i podział ról; w historii repozytorium występują autorzy commitów Mateusz Giermek, Natan, Przemysław Borczak, ale nie potwierdzono, że to pełny skład.

Implementację prowadziliśmy z agentami AI (Claude Code). Najpierw powstała pełna specyfikacja w [docs/spec/](docs/spec/README.md), z kontraktami między modułami (proto, API, wektory zgodności), potem agenci realizowali paczki w osobnych drzewach roboczych git, z jawnym podziałem plików na paczkę. Orkiestrator scalał wyniki i uruchamiał bramki w kontenerach; decyzje o zmianie planu i o tym, co pokazać na żywo, a co z symulatora, należały do człowieka. Stan prac: [docs/STAN-PRAC.md](docs/STAN-PRAC.md) i [docs/stan/](docs/stan/praca-panel.md).

Dokumentacja projektowa: [docs/OVERVIEW.md](docs/OVERVIEW.md), [docs/spec/](docs/spec/README.md), scenariusz demo i konspekt prezentacji w [docs/spec/11-demo-i-prezentacja.md](docs/spec/11-demo-i-prezentacja.md).
