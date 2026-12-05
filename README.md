# SZTAFETA

System, który utrzymuje przepływ informacji o pomocy (potrzeby placówek, stany magazynów, zlecenia przewozu, blokady dróg) bez internetu: podpisane komunikaty wędrują z telefonu na telefon, także w pojazdach floty, aż trafią do serwera sztabu działającego na laptopie. BEST Hacking League 2026, kategoria Software, temat „Cyfrowa Tarcza: Systemy Odporne na Kryzys”.

> **DO UZUPEŁNIENIA (zrzut ekranu):** zrzut panelu sztabu, ekranu telefonu i topologii, zapisany jako `docs/prezentacja/zrzut-ekranu.png` i wstawiony tutaj: `![SZTAFETA: panel, telefon, topologia](docs/prezentacja/zrzut-ekranu.png)`. Pliku jeszcze nie ma.

## 1. Uruchomienie

Wymagany jest tylko Docker (Docker Desktop na Windows 11).

| Cel | Komenda |
|---|---|
| Cała ścieżka bez sprzętu: serwer, panel i symulowane telefony w pętli | `docker compose --profile demo up` |
| Sam serwer z panelem | `docker compose up` |
| Natywnie, bez Dockera (potrzebny Rust) | `cd server && cargo run -p sz-server -- --data ../data --web ../web/dist` |
| Czysty start (kasuje dziennik) | `docker compose down -v` |

Skróty z oczekiwaniem na gotowość serwera i wypisaniem adresów: `scripts/demo.sh` (Linux, macOS, Git Bash) i `scripts/demo.ps1` (Windows PowerShell 5.1).

Adresy panelu (serwer słucha na porcie 8080):

| Widok | Adres |
|---|---|
| Sztab | http://localhost:8080/ |
| Spedytor | http://localhost:8080/spedytor |
| Topologia (na projektor) | http://localhost:8080/topologia |

Telefony łączą się z adresem laptopa w sieci lokalnej (`http://<IP laptopa>:8080`); zapora Windows musi przepuszczać port 8080. Skrypt demo wypisuje wykryte adresy IP.

**Aplikacja na telefon (APK, Android).** Budowanie w kontenerze: `docker compose run --rm apk` (wynik: `dist/sztafeta.apk`), instalacja: `adb install -r dist/sztafeta.apk`. Role (placówka, kierowca, magazynier) nadaje sztab; bez nadania telefon jest mieszkańcem.

> **DO UZUPEŁNIENIA (maszyna 1):** wynik budowania APK (`docker compose run --rm apk`), rozmiar pliku, instalacja na telefonach i sprawdzenie Nearby Connections w trybie samolotowym. Nie zweryfikowane w tej dokumentacji.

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
    W["Panel web<br/>sztab · spedytor · topologia"]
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

**Synchronizacja.** Dwa urządzenia wymieniają najpierw 8-bajtowy skrót stanu; gdy jest równy, kontakt kończy się po ok. 65–120 B (zależnie od długości nazw urządzeń). W przeciwnym razie idą tylko brakujące zdarzenia, najważniejsze najpierw (np. unieważnienie klucza), w paczkach kompresowanych DEFLATE ze wspólnym słownikiem. Zgłoszenie potrzeby waży ok. 105 B. Panel topologii pokazuje na żywo trzy liczniki: bajty na łączu, przed kompresją i jako JSON.

**Mesh.** W pokazie telefony pracują w trybie samolotowym i wymieniają zdarzenia przez Nearby Connections po Bluetooth (strategia P2P_CLUSTER). Ten sam protokół działa przez transport LAN (UDP + TCP), co pozwala testować bez telefonów. Telefon widzący serwer jest bramą. Kolejka kierowcy zmienia się dopiero po jego potwierdzeniu propozycji.

**Planista.** Pilność potrzeb wynika z „na ile wystarczy”. Algorytm ALNS wybiera magazyn i pojazd, a zlecenie trafia jako oferta do firmy przewozowej. Gdy firma odmówi albo milczy, przeliczany jest przyrostowo tylko ten fragment planu, który odpadł; zaakceptowane trasy nie są ruszane. Przy każdym przydziale serwer podaje jedno zdanie wyjaśnienia. Serwer prowadzi też ewidencję magazynów (stan, rezerwacje, dostępne, prognoza wyczerpania); stany idą wyłącznie z telefonu magazyniera na serwer.

**Trasy.** Graf drogowy Warszawy z OpenStreetMap (ok. 1 MB) jest w telefonie. Kierowca zgłasza utrudnienie jednym dotknięciem, wiarygodność rośnie z potwierdzeń niezależnych autorów, a telefon sam liczy objazd (A* w Dart, Dijkstra w Rust). Trasy nie są przesyłane.

## 4. Technologie i źródła danych

| Technologia | Do czego | Dlaczego |
|---|---|---|
| Rust (axum, tokio) | serwer, planista, symulator | jeden plik wykonywalny bez zależności (laptop, Raspberry Pi); typy chronią kontrakty między modułami; szybki, deterministyczny ALNS |
| SQLite w trybie WAL (rusqlite) | dziennik zdarzeń serwera | zero usług zewnętrznych; stan odtwarzany z dziennika |
| Protocol Buffers (proto3) | format zdarzeń i paczek | ok. 105 B zamiast ok. 400 B w JSON; podpis nad surowymi bajtami |
| Ed25519 (`ed25519-dalek`, `cryptography`) | podpisy zdarzeń | podpis 64 B, weryfikacja offline |
| Flutter (Android) | jedna aplikacja, cztery role | wspólny rdzeń dla ról; widok zależy od nadania sztabu |
| Nearby Connections (Bluetooth) | mesh telefon–telefon w trybie samolotowym | obowiązkowy element pokazu; protokół niezależny od transportu |
| Graf OSM na urządzeniu | objazdy offline | trasa reaguje na nowe blokady bez serwera |
| PMTiles (Protomaps) | mapa wektorowa Warszawy | jeden plik, zero serwera kafli |
| React + TypeScript + Vite, Tailwind v4, MapLibre GL JS | panel sztabu, spedytora i topologii | cienki klient: stan przez WebSocket; podawany przez ten sam serwer |
| Docker Compose | uruchamianie, testy, budowanie | odtwarzalność dla jury, jedna komenda |

**Biblioteki.** Licencje podane według metadanych pakietów w rejestrach (crates.io, npm, pub.dev); przed publikacją warto je zweryfikować narzędziem (`cargo license`, `license-checker`).

| Obszar | Biblioteki (wersja z manifestu) | Licencje |
|---|---|---|
| Serwer (`server/Cargo.toml`) | tokio 1, axum 0.8, tower-http 0.6, rusqlite 0.37 (SQLite wbudowany), ed25519-dalek 2, sha2 0.10, prost 0.14, flate2 1 (zlib-rs), serde 1, serde_json 1, anyhow 1, thiserror 2, rand 0.9, rand_chacha 0.9, clap 4, tracing 0.1, tracing-subscriber 0.3, hex 0.4 | MIT lub Apache-2.0 (większość); prost: Apache-2.0; flate2/zlib-rs: MIT/Apache-2.0 lub Zlib; SQLite: domena publiczna |
| Panel (`web/package.json`) | react, react-dom 19, react-router-dom 7, zustand 5, maplibre-gl 6, pmtiles 4, @protomaps/basemaps 5, lucide-react, @fontsource-variable/inter, Tailwind 4, Vite 8, Vitest 5, Testing Library, jsdom, TypeScript | MIT (większość); maplibre-gl: BSD-3-Clause; pmtiles i @protomaps/basemaps: BSD-3-Clause; lucide-react: ISC; Inter: OFL-1.1; TypeScript: Apache-2.0 |
| Aplikacja (`mobile/pubspec.yaml`) | flutter_riverpod 3, sqlite3 2, sqlite3_flutter_libs, path_provider, path, cryptography 2, protobuf 3, fixnum, nearby_connections 4, permission_handler 13, http 1, flutter_map 8, latlong2, geolocator 14, battery_plus 7, vector_map_tiles, vector_map_tiles_pmtiles | BSD-3-Clause (flutter_map, protobuf, http, path_provider, battery_plus); MIT (flutter_riverpod, sqlite3, nearby_connections, permission_handler, geolocator); Apache-2.0 (cryptography, latlong2); pozostałe wg pub.dev |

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

> **DO UZUPEŁNIENIA (maszyna 2):** pomiar transferu: rozmiar paczek synchronizacji (na łączu / przed kompresją / jako JSON) z uruchomionego scenariusza, oraz rozmiar kontaktu bez zmian. Wartości ok. 105 B (zgłoszenie potrzeby) i ok. 80 B (kontakt bez zmian) to cele ze specyfikacji, nie pomiar.

## 6. Testy

| Co | Komenda | Pokrycie |
|---|---|---|
| Wszystko w kontenerach | `scripts/test.sh` lub `scripts/test.ps1` (opcja `mobile` / `-Mobile`: dodatkowo Flutter) | poniższe cztery |
| Rust | `docker compose --profile test run --rm test-rust` | `cargo test --workspace`: rdzeń, synchronizacja, domena, trasy, planista, serwer, symulator |
| Panel | `docker compose --profile test run --rm test-web` | `npm ci`, sprawdzenie typów, budowanie, Vitest |
| Aplikacja | `docker compose --profile test run --rm test-mobile` | `flutter analyze`, `flutter test`, wektory zgodności z `testdata/vectors/` |
| Scenariusz E2E | `docker compose --profile test up --build --abort-on-container-exit --exit-code-from e2e e2e server` | `sz-sim scenario demo --assert` na serwerze z obrazu; kod wyjścia = wynik |

Natywnie: `cd server && cargo test --workspace`, `cd web && npm test`, `tests/e2e/run.sh` (ten ostatni obejmuje też restart serwera na tej samej bazie).

Stan znany w chwili pisania (wg `docs/stan/praca-panel.md`):

- Panel: Vitest, 152 testy w 7 plikach, wszystkie zielone w kontenerze `test-web` (kod wyjścia 0); budowanie zielone.
- Scenariusz E2E na serwerze z obrazu: **6 z 14 kroków zaliczonych**, 7 błędów, 1 niesprawdzony (kod wyjścia 1). Pada krok 4 (oferty dla trzech zleceń nie pojawiają się w 8 s), kaskadowo 5, 6, 7, 10; krok 13 (brak alertu prognozy) i krok 14 (ponowny kontakt 118 B przy limicie 100 B). Przyczyna niezbadana. W kontenerze `e2e` krok 11 (restart serwera) jest zawsze niesprawdzony.

> **DO UZUPEŁNIENIA (maszyna 2):** wynik scenariusza E2E po naprawie serwera (kroki zaliczone z 14, kod wyjścia). Do tego czasu scenariusz NIE jest zaliczony.

> **DO UZUPEŁNIENIA (maszyna 2):** wyniki `test-rust` (liczba testów, w tym 2 czerwone zgłoszone w stanie roboczym scalenia M2) oraz `test-mobile`. Nie uruchamiane na maszynie panelu.

## 7. Co jest atrapą i co dalej

Atrapy i ograniczenia:

- SMS i LoRa: tylko w interfejsie („kanał niedostępny w demo”) i na slajdzie.
- Klucze demo są wyprowadzane ze wspólnej frazy; aktywacja demo nadaje role z góry.
- Szyfrowanie dla adresatów jest zaprojektowane, nie zaimplementowane: zlecenia i propozycje idą meshem jawnie.
- Mesh na Bluetooth wymaga prawdziwych telefonów; testowany jest głównie transportem LAN i symulatorem (patrz DO UZUPEŁNIENIA o APK).
- Kontrast kolorów stanu w panelu to 5,2–6,7:1 przy teście 4,5:1; spec zakłada 7:1 (decyzja otwarta).
- Panel: kilka komponentów (`Modal`, `Select`, `Switch` i in.) jest zdefiniowanych lokalnie zamiast w bibliotece `ui/`.
- Panel i serwer nie były jeszcze sprawdzone w pełnej ścieżce sztabu i spedytora na prawdziwym serwerze (wyłącznie dane `?mock=1` i testy jednostkowe).

Dalej: moduł w mObywatelu (gotowa sieć użytkowników), LoRa w pojazdach, szyfrowanie dla adresatów, podpis głowy łańcucha, wiele regionów, wysoka dostępność serwera.

## 8. Zespół i sposób pracy

Repozytorium prowadzą: Mateusz Giermek, Natan, Przemysław Borczak (autorzy commitów).

Implementację prowadziliśmy z agentami AI (Claude Code). Najpierw powstała pełna specyfikacja w [docs/spec/](docs/spec/README.md), z kontraktami między modułami (proto, API, wektory zgodności), potem agenci realizowali paczki w osobnych drzewach roboczych git, z jawnym podziałem plików na paczkę. Orkiestrator scalał wyniki i uruchamiał bramki w kontenerach; decyzje o zmianie planu i o tym, co pokazać na żywo, a co z symulatora, należały do człowieka. Stan prac: [docs/STAN-PRAC.md](docs/STAN-PRAC.md) i [docs/stan/](docs/stan/praca-panel.md).

Dokumentacja projektowa: [docs/OVERVIEW.md](docs/OVERVIEW.md), [docs/spec/](docs/spec/README.md), scenariusz demo i konspekt prezentacji w [docs/spec/11-demo-i-prezentacja.md](docs/spec/11-demo-i-prezentacja.md).
