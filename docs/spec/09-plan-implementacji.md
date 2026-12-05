# 09 — Plan implementacji równoległej (4 h)

Wykonawcy: orkiestrator (Claude) i subagenci Sonnet. Człowiek akceptuje bramki i testuje na telefonach. Plan jest ułożony tak, żeby jak najwięcej paczek mogło powstawać naraz, a integracja była nudna.

## 1. Zasady równoległości

1. **Najpierw kontrakty, potem tłum.** Fala 0 zamraża schemat, sygnatury i dane wzorcowe. Po niej żadna paczka nie czeka na inną, żeby zacząć pisać.
2. **Rozłączna własność ścieżek.** Każda paczka ma swoje katalogi i nie dotyka niczego poza nimi.
3. **Osobne drzewo robocze i gałąź na paczkę** (`wp/<id>`). Do `master` scala orkiestrator, po recenzji i testach. Rozłączne ścieżki oznaczają scalenia bez konfliktów.
4. **Potok zamiast barier.** Każda paczka przechodzi swój potok niezależnie: implementacja → recenzja → testy po oddaniu → poprawki → scalenie. Nikt nie czeka na koniec fali.
5. **Ekrany na danych wzorcowych, rdzeń na wektorach.** Interfejs powstaje na `MockRepository` i `mocks/state.json`; podłączenie do prawdziwych danych to osobna, krótka paczka.
6. **Pętla implementatora natywna, bramki w kontenerach.** Implementatorzy uruchamiają natywnie `cargo test -p <swój crate>`, `flutter analyze`, `flutter test`, `npm run build`. Pełny workspace, testy w kontenerach (`docker compose`, rozdz. 12) i APK uruchamia orkiestrator na bramkach, pojedynczo — maszyna wirtualna Dockera ma ok. 8 GB RAM.
7. **Żadnego automatycznego planu B.** Gdy plan A nie działa albo nie mieści się w limicie, agent zgłasza to orkiestratorowi, a orkiestrator pyta człowieka (sekcja 9). Reszta paczek pracuje dalej.
8. **Limit:** do 12 agentów naraz (16 wątków). Paczki z kompilacją Rust startują pierwsze; paczki interfejsu są lekkie i wypełniają wolne miejsca.

## 2. Fale

```mermaid
gantt
  dateFormat HH:mm
  axisFormat %H:%M
  title Budowa: T = start po akceptacji specyfikacji
  section Fala 0
  K0 kontrakty (orkiestrator)        :k0, 00:00, 25m
  S1–S5 szkielety, dane, kontenery   :s, after k0, 20m
  section Fala 1
  Rdzeń Rust R1–R5                   :r, 00:45, 70m
  Rdzeń Dart M1–M3, transporty M4–M5 :m, 00:45, 70m
  Ekrany M6–M9, widoki W1–W3, R6     :u, 00:50, 70m
  section Fala 2
  R7 R8 M10 M11 W4 X1 X2             :c, 01:50, 70m
  section Fala 3
  Integracja, telefony, poprawki     :i, 03:00, 45m
  Zamrożenie i próba demo            :f, 03:45, 15m
```

### Fala 0 — kontrakty i szkielety (T+0:00 – 0:45)

| Paczka | Kto | Własność | Wynik |
|---|---|---|---|
| **K0** Kontrakty | orkiestrator | `proto/`, sygnatury w `server/crates/*/src/lib.rs`, `mobile/lib/contracts/`, `web/src/api/types.ts`, `data/scenario/warszawa.json`, `web/src/mocks/`, `mobile/lib/mock/` (dane), `.gitignore`, `.gitattributes` (`eol=lf`) | Schemat z rozdz. 03; sygnatury z rozdz. 05 jako `todo!()`; kontrakty Dart z rozdz. 07; typy TS; scenariusz; dane wzorcowe |
| **S1** Szkielet Rust | agent | `server/Cargo.toml`, `server/crates/*/Cargo.toml`, `server/crates/*/build.rs` | Workspace się kompiluje; `prost-build` z wbudowanym `protoc`; zależności dobrane |
| **S2** Szkielet Flutter + zestaw UI | agent | `mobile/` poza `contracts/` i paczkami fali 1: `pubspec.yaml`, `lib/gen/`, `lib/ui/`, `lib/app/shell.dart`, `lib/mock/mock_repository.dart`, `android/` | `flutter analyze` czyste; kod proto dla Dart w `lib/gen/` (generuje go usługa `proto` z S5, uruchamia orkiestrator); motyw, `AgeTag`, `CredibilityBar`, `UrgencyTag`, `BigActionButton`, pasek łączności; ekran aktywacji urządzenia na atrapie `IdentityService` (bez wyboru roli); aplikacja startuje na Windows na danych wzorcowych |
| **M4a** Próba Nearby | agent, start zaraz po `flutter create` w K0 | `mobile/lib/transport/nearby/`, `mobile/android/app/src/main/AndroidManifest.xml`, `lib/features/permissions/` | APK próbny na T+0:50: uprawnienia jednym przyciskiem, dwa telefony w trybie samolotowym wymieniają bajty po Bluetooth, ekran pokazuje stan radia. Ten sam agent kontynuuje jako M4 |
| **S3** Szkielet web + zestaw UI | agent | `web/` poza `views/`: konfiguracja, `src/ui/`, `src/store/`, `src/map/`, `src/api/commands.ts` | `npm run build` czyste; tokeny; komponenty; magazyn stanu z trybem `?mock=1`; `MapView` z PMTiles offline; trzy puste trasy widoków |
| **S4** Dane | agent | `server/crates/tools/`, `data/graph/`, `data/tiles/`, `data/map-assets/`, `scripts/build-data.*` | `warszawa.szg` (spójny, mosty oznaczone); `warszawa.pmtiles`; czcionki i ikony; współrzędne w scenariuszu sprawdzone względem grafu |
| **S5** Kontenery | agent | `docker/`, `docker-compose.yml`, `.dockerignore` | Rozdz. 12. Kolejność: usługa `proto` (pierwsze 5–10 min, odblokowuje kod Dart), potem `server`, `test-rust`, `test-web`, `data`; szkielety `sim` i `e2e` |

**Bramka G0:** natywnie `cargo check --workspace`, `flutter analyze`, `npm run build` zielone; w kontenerach `docker compose build` i `docker compose up server` odpowiada na `/v1/bootstrap`; pliki danych w repozytorium. Scalenie do `master`.

### Fala 1 — moduły liściowe (start T+0:45)

| Paczka | Własność | Zależy od | Kryteria oddania |
|---|---|---|---|
| **R1** `sz-core` | `server/crates/core/`, `testdata/vectors/core_*.json` | K0 | Podpis i weryfikacja; wszystkie przyczyny odrzuceń; zegar; klasy i zakresy; klucze demo; generator wektorów |
| **R2** `sz-sync` | `server/crates/sync/`, `testdata/vectors/sync_*.json` | K0 (sygnatury R1) | Zakresy; magazyn SQLite i w pamięci; `missing_for` w kolejności priorytetów; sesja; `handle_sync`; skrót stanu `have_hash`; kompresja `RAW` / `DEFLATE` / `DEFLATE_DICT`; plik `proto/dict-v1.bin` i wektor zgodności kompresji w pierwszych 15 min |
| **R3** `sz-domain` | `server/crates/domain/` bez `forecast.rs` | K0 | Projekcja wszystkich typów zdarzeń; stany zlecenia; rezerwacje; wiarygodność; `seed_events`; `snapshot` w kształcie z rozdz. 05; `planning_problem` |
| **R4** `sz-planner` | `server/crates/planner/` | K0 | Rozdz. 04 w całości; deterministyczny przy `max_iters` i `seed` |
| **R5** `sz-routing` + prognoza | `server/crates/routing/`, `server/crates/domain/src/forecast.rs` | K0, S4 | Graf, trasa, macierz, blokady; prognoza z rozdz. 04, sekcja 9 |
| **R6** powłoka serwera | `server/crates/server/src/` bez `orchestrator.rs`, `offers.rs`, `commands.rs` | K0 | Aktor stanu; `/v1/sync`; `/v1/bootstrap`; `/api/state`; WebSocket; pliki statyczne z `Range`; start i odtwarzanie; konfiguracja; `/v1/enroll` i tabela próśb o rolę |
| **M1** rdzeń Dart: zdarzenia | `mobile/lib/core/{crypto,hlc,codec,trust,priority,keys}.dart` | K0, S2 | Lustro R1 |
| **M2** rdzeń Dart: magazyn i sesja | `mobile/lib/core/{ranges,store,session,node}.dart` | K0, S2 | Lustro R2 (bez `handle_sync`; z klientem `SyncRequest`); skrót stanu i kompresja jak w R2, rozpakowanie wektora R2 w pierwszych 15 min |
| **M3** projekcja Dart | `mobile/lib/domain/` | K0, S2 | `LiveRepository` implementuje `AppRepository` nad `Node`; widoki czterech ról (w tym stan własnego magazynu z wpisów i wydań); kolejka wyłącznie z odpowiedzi kierowcy |
| **M4** Nearby + uprawnienia | `mobile/lib/transport/nearby/`, `mobile/android/app/src/main/AndroidManifest.xml`, `lib/features/permissions/` | K0, S2 | `MeshTransport` nad Nearby; ekran uprawnień |
| **M5** LAN + klient serwera + harmonogram | `mobile/lib/transport/{lan,server,scheduler}/` | K0, S2 | `MeshTransport` nad UDP/TCP; `POST /v1/sync`; tryby energii |
| **M6** routing i mapa | `mobile/lib/routing/`, `mobile/lib/map/` | K0, S2, S4 | Graf, A*, najbliższy odcinek; podkład B, potem A w limicie 30 min; warstwy tras, punktów, utrudnień |
| **M7** ekrany kierowcy | `mobile/lib/features/driver/` | S2 | Rozdz. 07, sekcja 6 — na `MockRepository` |
| **M8** ekrany placówki | `mobile/lib/features/facility/` | S2 | jw. |
| **M9** mieszkaniec + łączność | `mobile/lib/features/{resident,connectivity}/` | S2 | jw. |
| **M12** ekrany magazyniera | `mobile/lib/features/warehouse/` | S2 | Rozdz. 07, sekcja 6 (Magazynier) — na `MockRepository` |
| **W1** widok sztabu | `web/src/views/hq/` | S3 | Rozdz. 08, sekcja 3 — na `?mock=1`; widok Magazyny („gdzie jest towar”, „Zleć przewóz”, „Zleć przesunięcie”); lista urządzeń czekających na rolę |
| **W2** widok spedytora | `web/src/views/dispatcher/` | S3 | Rozdz. 08, sekcja 4 |
| **W3** widok topologii | `web/src/views/topology/` | S3 | Rozdz. 08, sekcja 5 |

Kolejność startu przy limicie 12: R1, R2, R3, R4, R5, M1, M2, M3, M4, M5 (ścieżka krytyczna), potem M6–M9, W1–W3, R6 w miarę zwalniania miejsc. M7–M9 i W1–W3 czekają tylko na S2 i S3.

**Bramka G1 (ok. T+2:00):** testy jednostkowe paczek R1–R5 i M1–M3 zielone; wektory zgodności Rust → Dart zielone; `docker compose run --rm test-rust` i `test-web` zielone; widoki i ekrany działają na danych wzorcowych (zrzuty obejrzane przez orkiestratora).

### Fala 2 — składanie (start, gdy zależności są scalone, ok. T+1:50)

| Paczka | Własność | Zależy od | Kryteria oddania |
|---|---|---|---|
| **R7** orkiestracja serwera | `server/crates/server/src/{orchestrator,offers,commands}.rs` | R2–R6 | Rozdz. 05, sekcje 3 i 5: wszystkie polecenia, cykl ofert, liczniki, ponowna oferta, dublowanie; ewidencja magazynów: „Zleć przewóz”, `stock/sources`, przesunięcia; nadawanie ról z próśb |
| **R8** `sz-sim` | `server/crates/sim/` | R1, R2, R6 | Symulowane telefony (te same `Node` i sesja); scenariusz demo krok po kroku; fałszywki; tryb „odtwarzaj w pętli” |
| **M10** `SyncEngine` i start aplikacji | `mobile/lib/app/` (bez `shell.dart`), `mobile/lib/main.dart` | M1–M5 | Sesje na wszystkich łączach; brama; telemetria; `IdentityService` (aktywacja demo, prośba o rolę, reakcja na nadanie i unieważnienie); przełączenie z `MockRepository` na `LiveRepository` |
| **M11** objazdy na urządzeniu | `mobile/lib/features/driver/reroute/`, `mobile/lib/domain/reroute.dart` | M3, M6, M7 | Rozdz. 06, sekcja 5; symulacja jazdy |
| **W4** panel na prawdziwym serwerze | `web/src/store/`, `web/src/api/` | R6, R7, W1–W3 | Polecenia podłączone; obsługa błędów i utraty serwera; przejście całej ścieżki w przeglądarce |
| **X1** E2E, uruchamianie, README | `tests/e2e/`, `scripts/`, `README.md`; po S5 także `docker-compose.yml` (usługi `sim`, `e2e`) | R7, R8, S5 | Scenariusz z rozdz. 10 przechodzi w kontenerach; `docker compose --profile demo up` pokazuje całą ścieżkę; `scripts/demo.*`; README według rozdz. 11 |
| **X2** zgodność Dart ↔ serwer | `mobile/test/conformance/` | M1–M3, R6 | Test Dart synchronizujący się z uruchomionym `sz-server` |

**Bramka G2 (ok. T+3:00):** scenariusz E2E na symulatorze zielony **w kontenerach** (`docker compose --profile test`); restart serwera w połowie scenariusza nie zmienia stanu; panel przechodzi ścieżkę na prawdziwym serwerze; APK zbudowane i zainstalowane.

### Fala 3 — integracja (T+3:00 – 4:00)

- Orkiestrator: pełny przebieg demo na telefonach i panelu, lista usterek, agenci naprawczy na konkretne usterki.
- **T+3:15 zamrożenie funkcji.** Po tej chwili tylko poprawki błędów.
- **Bramka G3 (T+3:45):** scenariusz demo z rozdz. 11 przechodzi dwa razy z rzędu, z telefonami w trybie samolotowym.

## 3. Potok jednej paczki

| Krok | Kto | Co |
|---|---|---|
| 1. Implementacja | Sonnet | Kod w swoich ścieżkach; samokontrola (budowanie, analiza, szybki test dymny); commit na `wp/<id>` |
| 2. Notatka oddania | implementator | Co zrobione, czego nie, odstępstwa od specyfikacji, jak uruchomić, prośby o zmianę kontraktu |
| 3. Recenzja | inny agent | Zgodność ze specyfikacją i kontraktem, błędy logiczne, trzymanie się swoich ścieżek. Paczki interfejsu dodatkowo: zgodność z kierunkiem wizualnym i listą zakazów (rozdz. 07, sekcja 5), na zrzutach ekranu. Wynik: lista usterek z wagą (blokująca, ważna, drobna) |
| 4. **Testy po oddaniu** | inny agent niż implementator | Testy z listy w rozdz. 10 dla tej paczki, pisane z perspektywy specyfikacji, nie kodu. Uruchomienie i raport |
| 5. Poprawki | implementator (ten sam kontekst) | Usterki blokujące i ważne oraz czerwone testy |
| 6. Scalenie | orkiestrator | Po zielonych testach; pełne budowanie na `master` |

Kroki 3 i 4 biegną równolegle. Paczki interfejsu mają lżejsze testy (dymne testy widżetów, zrzut ekranu obejrzany przez orkiestratora).

Recenzja paczek krytycznych (R1, R2, R4, R7, M1, M2): rekomendowany mocniejszy model albo orkiestrator. Błąd w tych paczkach kosztuje najwięcej przy integracji.

## 4. Instrukcja dla każdego implementatora

Każdy agent dostaje: identyfikator paczki, listę swoich ścieżek, rozdziały specyfikacji do przeczytania, kryteria oddania i poniższe reguły.

- Pisz wyłącznie w swoich ścieżkach. Kontraktów (`proto/`, `contracts/`, `api/types.ts`, sygnatury publiczne) nie zmieniasz.
- Brakuje czegoś w kontrakcie? Opisz potrzebę w notatce oddania albo zgłoś orkiestratorowi od razu. Nie obchodź kontraktu lokalnym rzutowaniem ani kopią typu.
- Nie kopiuj kodu ze starego projektu. Całość powstaje teraz.
- Bez atrap w miejscu logiki: jeśli czegoś nie zdążysz, napisz to w notatce zamiast zwracać stałą wartość.
- **Bez cichych zamienników.** Jeśli rozwiązanie ze specyfikacji nie działa (biblioteka, uprawnienie, limit czasu), nie wybierasz sam wariantu zapasowego. Zatrzymujesz ten fragment, opisujesz, co próbowałeś, jakie widzisz opcje i ile każda kosztuje, i pracujesz dalej nad resztą paczki.
- Samokontrola przed oddaniem: budowanie i analiza bez ostrzeżeń w twoich plikach.
- Commity małe, z opisem po polsku, na gałęzi paczki.

## 5. Zmiana kontraktu

1. Implementator zgłasza: co, dlaczego, które paczki dotyka.
2. Orkiestrator decyduje. Jeśli tak: zmienia kontrakt na `master`, aktualizuje specyfikację i powiadamia dotknięte paczki.
3. Zmiana schematu `proto` po fali 0 wymaga ponownego wygenerowania kodu Dart; robi to orkiestrator.

Dopuszczalne bez pytania: dodanie prywatnych typów i funkcji, dodatkowe pola w modelach widoków **z wartością domyślną**.

## 6. Ścieżka krytyczna i punkty kontrolne

| Czas | Punkt kontrolny | Jeśli nie — **pytanie do Ciebie**, z opcjami |
|---|---|---|
| T+0:45 | G0: szkielety zielone, kontenery się budują, dane w repozytorium; **wzornik komponentów (telefon i panel) do Twojej akceptacji, 2 min** | Poprawki wzornika przed startem paczek ekranów. Orkiestrator kończy brakujący szkielet sam (to nie zmiana planu); o braku danych map pyta |
| **T+0:50** | **Próba Nearby w trybie samolotowym na Twoich telefonach (15 min):** APK próbny, dwa telefony wymieniają bajty po Bluetooth | Naprawiać dalej (ile czasu?) / inna konfiguracja radia / dopuścić LAN jako transport pokazu |
| T+1:45 | Dwa węzły Rust wymieniają podpisane zdarzenia w teście; Dart przechodzi wektory R1; kompresja ze słownikiem zgodna w obu językach | Wzmocnić recenzję R1/M1; przy słowniku: naprawiać / kompresja bez słownika |
| T+2:00 | G1 | Które paczki bez zielonych testów wchodzą do fali 2 mimo to, a co wypada z zakresu |
| T+2:30 | Pełna aplikacja na telefonach: łańcuch trzech telefonów w trybie samolotowym | Opcje dla meshu z aktualnym stanem i kosztem każdej |
| T+3:00 | G2: E2E zielone w kontenerach | Przesunąć zamrożenie / ograniczyć poprawki do ścieżki demo |
| T+3:15 | Zamrożenie funkcji | — |
| T+3:45 | G3: demo dwa razy z rzędu, z trybem samolotowym | Co pokazujemy na żywo, a co z nagrania albo symulatora |

Ścieżka krytyczna: K0 → R1/R2 → R6 → R7 → X1 (serwer) oraz K0 → M1/M2 → M10 (telefon). Paczki interfejsu mają zapas.

## 7. Co wypada pierwsze, gdy brakuje czasu

Kolejność, którą **zaproponuję**; każde cięcie zatwierdzasz Ty: czat → komunikaty sztabu → rejestracja urządzeń w panelu (zostaje aktywacja demo) → unieważnianie kluczy → tryb niskiej baterii → kontenery dla Fluttera i APK → dublowanie zleceń → przesunięcia między magazynami → prognoza magazynów jako wykres (zostaje liczba).

Nie proponuję cięcia nigdy: podpisy i odrzucanie fałszywek, synchronizacja przez skrót stanu, kompresja paczek, przeliczanie przyrostowe z wyjaśnieniem, ewidencja magazynów z rezerwacjami, potwierdzenie kierowcy przed zmianą kolejki, wiek i źródło informacji, Nearby w trybie samolotowym.

## 8. Reszta hackathonu po budowie

Czasy orientacyjne przy starcie budowy ok. 17:15.

| Kiedy | Co |
|---|---|
| 21:15 – 23:30 | Telefony w realnych warunkach (tryb samolotowy + Bluetooth), dopracowanie interfejsu, usterki z prób |
| 23:30 – 00:30 | Pierwsze nagranie całego demo (zapas na wypadek nocnych regresji) |
| noc | Bufor. Nowe funkcje tylko z listy „powinno być”, każda przez pełny potok |
| **8:00** | **Zamrożenie kodu.** Dalej tylko błędy krytyczne dla demo |
| 8:00 – 10:00 | README, dokumentacja technologii, slajdy |
| 10:00 – 11:00 | Finalne nagranie demo, próba 5 minut ze stoperem |
| 11:30 | Wysyłka prezentacji (termin 11:45) |
| 11:45 – 12:00 | Ostatni commit i push, sprawdzenie repozytorium z czystego klonu |

## 9. Punkty decyzyjne: pytam, nie przełączam

Żadne przejście na wariant zapasowy nie dzieje się automatycznie — ani u implementatora, ani u orkiestratora.

**Jak to wygląda:**

1. Agent albo bramka zgłasza, że plan A nie działa lub nie mieści się w limicie.
2. Orkiestrator wstrzymuje **tylko tę ścieżkę** i zbiera fakty: co działa, co nie, co już próbowano.
3. Zadaje Ci jedno pytanie z opcjami. Każda opcja ma podany koszt czasu i skutek dla pokazu. Pierwsza opcja to rekomendacja.
4. Pozostałe paczki pracują w tym czasie bez przerwy.
5. Decyzja trafia do specyfikacji i do dotkniętych paczek.

**Znane punkty decyzyjne:**

| Temat | Plan A | Warianty, o które mogę zapytać |
|---|---|---|
| Mesh w pokazie | Nearby po Bluetooth w trybie samolotowym | więcej czasu na Nearby; inna konfiguracja radia; LAN na sieci bez internetu (telefony nadal w trybie samolotowym, z Wi-Fi) |
| Kompresja ze słownikiem | DEFLATE ze wspólnym słownikiem w Rust i Dart | naprawa zaplecza zlib; kompresja bez słownika |
| Podkład mapy w aplikacji | kafle wektorowe PMTiles | mapa schematyczna z grafu jako podkład domyślny |
| Serwer na scenie | kontener | natywny plik wykonywalny |
| Rejestracja urządzeń | prośba o rolę i nadanie w panelu | sama aktywacja demo |
| Zakres przy braku czasu | pełna lista „musi być” i „powinno być” | cięcia w kolejności z sekcji 7 |
| Pokaz na żywo | telefony + panel | fragmenty z nagrania albo symulatora |

**Czego to nie dotyczy:** zachowania samego produktu. Aplikacja nadal sama wybiera najlepszy dostępny kanał łączności, a planista sam zwraca najlepsze znalezione rozwiązanie w limicie czasu — to zaprojektowane działanie systemu, nie zmiana planu projektu.

Podkład mapy: mapa schematyczna powstaje jako pierwsza, bo jest też trybem oszczędnym, a kafle PMTiles jako druga, w limicie 30 minut. O tym, który podkład jest domyślny w pokazie, decydujesz Ty po obejrzeniu obu.
