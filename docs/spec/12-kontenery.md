# 12 — Konteneryzacja

## 1. Decyzja

**Kontener jest podstawowym sposobem uruchamiania, testowania na bramkach i odtwarzalnego budowania.** Wszystko, co da się uruchomić bez telefonu, ma usługę w `docker-compose.yml`. Juror z samym Dockerem uruchamia jedną komendą serwer, panel i symulowane telefony i widzi całą ścieżkę w przeglądarce — to ważne w preeliminacjach, gdzie kod ogląda się bez nas.

**Jedyny wyjątek: wewnętrzna pętla pracy implementatorów zostaje natywna** (`cargo test -p …`, `flutter analyze`, `npm run build` bezpośrednio na maszynie).

| Powód wyjątku | Szczegół |
|---|---|
| Pamięć | Maszyna wirtualna Dockera ma ok. 8 GB RAM. Dwunastu agentów kompilujących Rust równolegle w kontenerach się w niej nie zmieści. |
| Szybkość | Podmontowany katalog z Windows jest wolny dla tysięcy małych plików; natywne narzędzia są już zainstalowane i sprawdzone. |
| Aplikacja mobilna | Agenci uruchamiają ją na Windows, żeby obejrzeć ekrany; tego w kontenerze nie ma. |

Ryzyko wyjątku („u mnie działa, w kontenerze nie”) zamykają bramki: **każda bramka G0–G2 przechodzi w kontenerach**, uruchamianych przez orkiestratora pojedynczo.

## 2. Co jest w kontenerze

| Usługa | Profil | Obraz | Co robi | Priorytet |
|---|---|---|---|---|
| `server` | domyślny | `docker/server.Dockerfile` | Serwer + zbudowany panel (trzy aplikacje) + dane map. Porty 8080 (sztab), 8081 (spedycja), 8082 (topologia). Wolumen na dziennik. `restart: unless-stopped`, kontrola zdrowia na `/v1/bootstrap`. | musi |
| `sim` | `demo` | ten sam | Symulowane telefony odtwarzające scenariusz w pętli w tempie demo. | musi |
| `e2e` | `test` | ten sam | Scenariusz z asercjami (rozdz. 10, sekcja 4); kod wyjścia = wynik. | musi |
| `test-rust` | `test` | `docker/dev.Dockerfile` | `cargo test --workspace` na podmontowanym repo. | musi |
| `test-web` | `test` | `node:22` | `npm ci`, sprawdzenie typów, budowanie, testy. | musi |
| `proto` | `tools` | `docker/proto.Dockerfile` | Generuje kod Dart z `proto/` do `mobile/lib/gen/`. Rozwiązuje brak `protoc` na Windows. | musi |
| `data` | `tools` | `docker/dev.Dockerfile` | Buduje graf z OpenStreetMap, wycina kafle, pobiera czcionki i ikony do `data/`. | musi |
| `test-mobile` | `test` | obraz z Flutterem 3.35 | `flutter analyze`, `flutter test` (w tym wektory zgodności). | powinno |
| `apk` | `tools` | obraz z Flutterem i Android SDK | Odtwarzalne budowanie APK do `dist/`. | powinno |

Obraz serwera jest wieloetapowy: etap Node buduje panel, etap Rust buduje `sz-server` i `sz-sim`, etap końcowy (`debian:bookworm-slim`) zawiera tylko pliki wykonywalne, `web/dist` i `data/`. Ten sam `Dockerfile` zbuduje się dla `linux/arm64` (Raspberry Pi) przez `buildx` — poza zakresem 4 h, wspomniane na slajdzie.

## 3. Komendy

| Cel | Komenda |
|---|---|
| Serwer i panel | `docker compose up` → sztab `http://localhost:8080`, spedycja `:8081`, topologia `:8082` (inne porty hosta: `SZ_PORT`, `SZ_PORT_DISPATCH`, `SZ_PORT_TOPOLOGY`) |
| Pełne demo bez telefonów | `docker compose --profile demo up` |
| Wszystkie testy | `scripts/test.sh` / `scripts	est.ps1`: `docker compose --profile test run --rm test-rust`, `test-web`, (`mobile`: `test-mobile`), potem E2E: serwer w osobnym projekcie `<projekt>-e2e`, `run --rm e2e` (kroki 1-10, 12-14), `check-state --save` na wolumenie `e2e-state`, `restart server`, `check-state --compare` (krok 11) |
| Kod z proto | `docker compose run --rm proto` |
| Dane map | `docker compose run --rm data` |
| APK | `docker compose run --rm apk` |
| Czysty start | `docker compose down -v` |

`scripts/demo.*` i `scripts/test.*` to cienkie skróty do tych komend. Dodatkowe opcje skryptów testowych: `e2e` / `-OnlyE2E` (tylko E2E), `SZ_COMPOSE_PROJECT` / `-Project` (nazwa projektu compose, by użyć istniejących wolumenów cache), `SZ_E2E_PORT` / `-E2EPort` (port hosta serwera E2E, domyślnie 18080).

## 4. Czego nie da się skonteneryzować

| Element | Dlaczego | Jak to obsługujemy |
|---|---|---|
| Aplikacja na telefonach, Nearby, uprawnienia | wymaga sprzętu | lista ręczna (rozdz. 10, sekcja 6) |
| Instalacja APK przez `adb` | urządzenia USB na Windows | natywnie, `scripts/install-apk.*` |
| Instancja aplikacji na Windows | okno systemowe | natywnie, tylko do weryfikacji ekranów |
| Przeglądarka z panelem | — | panel podaje kontener, przeglądarka jest na laptopie |

## 5. Szczegóły, które psują kontenery na Windows

- **Końce linii.** Repozytorium ma `core.autocrlf = true`. Plik `.gitattributes` wymusza `eol=lf` dla `*.sh`, `Dockerfile*`, `*.proto`, `*.yml`, `*.toml`, `*.rs`, `*.dart`, `*.ts`, `*.json`. Bez tego skrypty powłoki w kontenerze nie startują.
- **Katalogi budowania na wolumenach nazwanych**, nie na podmontowanym repo: `target/` Rusta, rejestr Cargo, `node_modules`, pamięć podręczna pub. Podmontowane jest tylko źródło.
- **`.dockerignore`** wyklucza `target/`, `node_modules/`, `build/`, `.dart_tool/`, `var/`, `.git/`.
- **Dane map w obrazie**, nie pobierane przy starcie: kontener serwera nie wykonuje żadnych połączeń wychodzących.
- **Dziennik na wolumenie** `sztafeta-db`: `docker compose restart server` pokazuje odtworzenie stanu; `down -v` czyści.
- **Sieć w demo:** porty 8080, 8081 i 8082 opublikowane na wszystkich interfejsach laptopa; telefony łączą się z portem 8080 pod adresem laptopa w sieci lokalnej. Zapora Windows musi przepuszczać port 8080; pozostałe dwa tylko przy otwieraniu Spedycji i Topologii z innego komputera. Podział na porty nie jest kontrolą dostępu: każdy port udostępnia to samo API bez uwierzytelniania.

## 6. Serwer na scenie: kontener czy plik

Oba warianty są wspierane i dają to samo. Planem A jest kontener. Po bramce G2 orkiestrator przedstawia wynik próby z telefonami i pyta; nie przełącza wariantu sam (rozdz. 09, sekcja 9):

| Wariant | Kiedy |
|---|---|
| `docker compose up` | domyślnie; `restart: unless-stopped` daje dodatkowy efekt w demo (zabity serwer wstaje sam) |
| natywny `sz-server` | gdy telefony nie widzą portu przez sieć Dockera albo Docker Desktop zachowuje się niestabilnie |

## 7. Własność i miejsce w planie

Paczka **S5 Kontenery** w fali 0 (rozdz. 09): `docker/`, `docker-compose.yml`, `.dockerignore`. Kolejność w paczce: najpierw usługa `proto` (odblokowuje kod Dart), potem `server`, `test-rust`, `test-web`, `data`, na końcu `sim` i `e2e` (uzupełniane w fali 2, gdy istnieje symulator). `.gitattributes` należy do kontraktów (K0).
