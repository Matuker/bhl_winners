# 10 — Testy

Testy powstają **po oddaniu paczki**, pisze je inny agent niż implementator, na podstawie tej listy i specyfikacji (nie na podstawie kodu). Wyjątek: wektory zgodności są częścią kontraktu.

## 1. Poziomy

| Poziom | Narzędzie | Kiedy |
|---|---|---|
| Jednostkowe Rust | `cargo test -p <crate>` | po oddaniu paczki, bramka G1 |
| Jednostkowe Dart | `flutter test` | po oddaniu paczki, bramka G1 |
| Zgodność Rust ↔ Dart | wektory w `testdata/vectors/` | G1 |
| Integracyjne serwera | `cargo test -p sz-server` (serwer w procesie testu) | G2 |
| Zgodność Dart ↔ serwer | `flutter test test/conformance` z uruchomionym serwerem | G2 |
| E2E | `sz-sim scenario demo --assert` | G2 |
| Ręczne na telefonach | lista w sekcji 6 | G3 |

Implementatorzy i testerzy uruchamiają testy natywnie. **Na bramkach te same testy przechodzą w kontenerach** (rozdz. 12): `docker compose run --rm test-rust`, `test-web`, a scenariusz E2E jako `docker compose --profile test up --abort-on-container-exit --exit-code-from e2e`. Testy Flutter w kontenerze (`test-mobile`) są w zakresie „powinno być”; do tego czasu biegną natywnie.

## 2. Testy po oddaniu — lista dla paczek

### R1 / M1 — zdarzenia, podpisy, zaufanie

- Podpisane zdarzenie weryfikuje się; zmiana dowolnego bajtu `body` albo `sig` daje `BadSignature`.
- Autor bez `KeyGrant` → `UnknownAuthor`; po przyjęciu nadania to samo zdarzenie przechodzi.
- Zdarzenie o typie niedozwolonym dla roli → `Unauthorized` (np. placówka wysyła `ObstructionObs`; placówka ustawia status cudzego `site_id`).
- `KeyRevoked{last_valid_seq: 5}`: `seq` 5 przechodzi, `seq` 6 → `Revoked`.
- Zdarzenie zakresu „serwer” z `Origin::Mesh` albo `Origin::Gateway` → `WrongScope`; zakresu „bezpośredni” z `Origin::Mesh` → `WrongScope`, z `Origin::Gateway` przechodzi.
- `StockSet` magazyniera dla cudzego magazynu → `Unauthorized`.
- Zdarzenie zakresu „bezpośredni” nigdy nie trafia do paczki mesh (`missing_for` dla sesji mesh) i nigdy do odpowiedzi serwera dla innego urządzenia; trafia do `SyncRequest` autora.
- Zdarzenie po terminie ważności → `Expired`.
- Zegar: monotoniczny przy cofnięciu czasu ściennego; zdalny znacznik z przyszłości > 5 min nie przestawia zegara.
- Klasy priorytetu zgodne z tabelą w rozdz. 03 dla każdego typu, w tym warunki `life_threat`, `lasts_min ≤ 120`, `critical`, `alarm`.
- Klucze demo: stałe wartości dla znanej frazy (wektor).

### R2 / M2 — zakresy, magazyn, sesja

- `RangeSet`: wstawianie w losowej kolejności daje te same pary; łączenie sąsiednich zakresów; dziury zachowane.
- **Idempotencja:** to samo zdarzenie wstawione 3 razy daje 1 wiersz, a `insert` zwraca `true` tylko raz.
- `missing_for`: zwraca dokładnie różnicę; kolejność według rozdz. 03, sekcja 6; pomija wygasłe i zakres „serwer”; respektuje `max_bytes`.
- **Zbieżność:** dwa węzły z rozłącznymi zbiorami zdarzeń po jednej sesji mają równe `Have` i równe zbiory.
- **Zerwanie sesji:** przerwanie po dowolnej ramce i ponowna sesja kończą się zbieżnością; nic nie jest zdublowane.
- **Krótki kontakt:** przy `max_bytes` mieszczącym 2 zdarzenia docierają dwa o najwyższym priorytecie.
- Zdarzenie z nieważnym podpisem w paczce: odrzucone, pozostałe przyjęte, **nie pojawia się w paczkach wysyłanych dalej**.
- Łańcuch trzech węzłów A–B–C (A i C się nie widzą): zdarzenie z A dociera do C przez B.
- `handle_sync`: dwa żądania wystarczają do zbieżności w obie strony; powtórzenie żądania niczego nie zmienia.
- Magazyn SQLite: po zamknięciu i otwarciu `have()` i `replay()` dają to samo.
- **Kontakt bez zmian:** dwa węzły o równych stanach kończą sesję na `Hello` + `Done`; żadna ramka `Have` ani `Batch` nie pada; łącznie ≤ 100 B przy nazwach urządzeń do 2 znaków i ≤ 120 B z nazwami opisowymi (np. „Kierowca K3”) — `Hello` niesie nazwę urządzenia do widoku topologii.
- `known_peer_hash`: przy drugim kontakcie tej samej pary strona, której stan się nie zmienił, nie wysyła `Have`.
- `have_hash` jest taki sam w Rust i Dart dla tego samego `Have` (wektor).
- **Kompresja:** paczka skompresowana każdym wariantem w jednym języku rozpakowuje się w drugim do identycznych bajtów (wektor `sync_compress.json`); nadawca wybiera najmniejszy z trzech wariantów, także dla pojedynczego zdarzenia; ramka po kompresji ≤ 16 KB.
- Nieznana wersja słownika u rozmówcy (`Hello.dict` niższe) → nadawca nie używa `DEFLATE_DICT`.

### R3 / M3 — projekcja i reguły łączenia

- **Niezależność od kolejności:** ten sam zbiór zdarzeń w 20 losowych permutacjach daje identyczny stan (test własności dla każdej reguły z rozdz. 03, sekcja 7).
- Zlecenie: wyższa `version` wygrywa niezależnie od kolejności dotarcia.
- Status punktu: wygrywa najwyższe `hlc`; ten sam autor — najwyższy `seq`.
- Potrzeba: duplikat nie tworzy drugiego wpisu; `supersedes_seq` zamyka poprzednią.
- **Kolejka kierowcy:** `Proposal` bez `ProposalAnswer` nie zmienia kolejki; `OrderSet` CANCELLED nie usuwa pozycji; usuwa ją dopiero przyjęta propozycja CANCEL.
- Dwie akceptacje po zdublowaniu: wygrywa niższe `hlc`; przegrany ma propozycję anulowania.
- Postęp: etapy nie cofają się.
- Pełna ścieżka stanów zlecenia z rozdz. 04, sekcja 7, w tym odmowa spedytora i odmowa kierowcy.
- `ProposalAnswer` od kierowcy innego pojazdu niż w propozycji nie zmienia stanu.
- Wiarygodność utrudnienia: wartości z tabeli w rozdz. 06; ten sam autor dwa razy liczy się raz; wygaśnięcie obserwacji obniża wynik.
- Zgodność kształtu: `snapshot` serializuje się do JSON zgodnego z `types.ts` (porównanie kluczy z danymi wzorcowymi).
- Wyjaśnienie z kodów: dla każdego `WhyCode` telefon składa to samo zdanie, które planista dał panelowi (wektor `domain_why.json`).
- Rola tylko z nadania: węzeł bez `KeyGrant` nie ma żadnej metody zapisu dostępnej w repozytorium; po `KeyGrant` rola się pojawia; po `KeyRevoked` znika.

### R3 — rezerwacje

- Zatwierdzenie rezerwuje; `dostępne = stan − zarezerwowane`.
- Odmowa, wygaśnięcie, odrzucenie przez kierowcę i anulowanie zwalniają rezerwację.
- Zmiana magazynu (wersja + 1) przenosi rezerwację.
- Odbiór zmniejsza stan i usuwa rezerwację; suma się zgadza w każdym kroku.
- Nie da się zarezerwować więcej niż dostępne (planista dostaje poprawne `available`).
- Przesunięcie: rezerwuje w magazynie źródłowym; po „Dostarczono” stan magazynu docelowego rośnie o `qty`, a zlecenie zamyka się bez potwierdzenia placówki.
- `StockSet` po serii odbiorów ustawia stan bezwzględny; wcześniejsze odbiory nie są odejmowane drugi raz.
- Żadne zdarzenie ewidencji magazynów nie pojawia się w odpowiedzi `/v1/sync`.

### R4 — planista

- **Zamrożenie:** zlecenia zamrożone mają w wyniku ten sam pojazd, magazyn i względną kolejność przystanków (dla 50 losowych instancji).
- **Przeliczenie po odmowie:** odrzucone zlecenie trafia do innego przewoźnika; żadne zamrożone się nie zmienia; liczba zmian zleceń wolnych nie większa niż w rozwiązaniu bez kary za zmianę.
- **Kara za zmianę:** gdy dwa pojazdy są prawie równoważne, zostaje pojazd z `prev`.
- Ograniczenia twarde w każdym wyniku: pojemność, kolejność odbiór–rozładunek, dostępność w magazynie, wykluczenia.
- Zlecenie krytyczne jest obsłużone przed normalnym, gdy pojemność starcza na jedno.
- Brak towaru → pozycja w `unassigned` z powodem; brak pojemności → inny powód.
- Wybór dalszego magazynu, gdy bliższy nie ma towaru; dopisek w wyjaśnieniu.
- Determinizm: ten sam `seed` i `max_iters` → identyczny plan.
- Limit czasu: `solve` wraca w ≤ 1,7 s dla 10 pojazdów i 40 zleceń.
- Wyjaśnienie niepuste, ≤ 120 znaków, zawiera nazwę pojazdu.
- ALNS nie gorszy od rozwiązania początkowego na każdej instancji.

### R5 / M6 — routing i prognoza

- Trasa na małym grafie testowym zgodna z ręcznie policzoną.
- Zablokowanie odcinka na jedynej najkrótszej trasie daje objazd; zablokowanie wszystkich mostów → brak trasy (nie wyjątek).
- Jednokierunkowość respektowana.
- Rust i Dart dają ten sam czas przejazdu dla 20 par punktów na `warszawa.szg` (wektor `routing_pairs.json`).
- Najbliższy odcinek: punkt na środku odcinka zwraca ten odcinek.
- Prognoza placówki: `lasts_min` → termin; dostawa z tempem wydłuża; `DeliveryConfirmed.lasts_min` nadpisuje.
- Prognoza magazynu: stałe tempo → liniowy czas do zera; planowane odbiory widoczne w krzywej; progi alertów; podpowiedź wskazuje najbliższy magazyn z towarem.

### R6 / R7 — serwer

- `POST /v1/sync` z tą samą paczką dwa razy: stan bez zmian, `events_total` bez zmian.
- **Restart:** seria poleceń → stan A → zatrzymanie → start → stan równy A (bez `rev`, `now_ms`).
- Oferta bez odpowiedzi wygasa po `timeout_s`; powstaje `OfferAnswered{EXPIRED}`; zlecenie wraca do planu z wykluczeniem przewoźnika.
- Licznik oferty przeżywa restart (wygasa o tym samym czasie).
- Odmowa → w ≤ 3 s nowa oferta do innego przewoźnika; zaakceptowane oferty bez zmian; wpis w `feed`.
- `offers/:id/answer` z `X-Actor` innej firmy → 403.
- Zatwierdzenie tej samej pozycji planu dwa razy tworzy jedno zlecenie.
- Zgłoszenie blokady przez `/api/obstructions` zmienia trasy w następnym planie.
- Zdarzenie zakresu „serwer” nie pojawia się w żadnej odpowiedzi `/v1/sync`.
- WebSocket: po poleceniu klient dostaje nowy `state` w ≤ 1 s.
- `stock/sources`: zwraca tylko magazyny z dostępną ilością ≥ `qty`, posortowane czasem dojazdu; blokada mostu zmienia kolejność.
- „Zleć przewóz” bez `from_site`: planista wybiera magazyn; z `from_site`: magazyn jest zamrożony.
- Rejestracja: `POST /v1/enroll` tworzy prośbę widoczną w stanie; zdarzenia tego klucza są odrzucane do chwili `grant`; po `grant` przechodzą; `reject` usuwa prośbę.

### M4 / M5 / M10 — transporty i silnik

- Transport pętli zwrotnej w pamięci: trzy węzły Dart w łańcuchu dochodzą do zbieżności (test automatyczny).
- LAN: dwie instancje na Windows wykrywają się i synchronizują (test ręczny orkiestratora + automatyczny na `localhost` z adresem podanym ręcznie).
- Harmonogram: lokalne zdarzenie klasy 0 otwiera okno natychmiast w trybie oszczędnym.
- „Odetnij serwer”: klient nie wysyła żądań HTTP; mesh działa dalej.
- Nearby: wyłącznie ręcznie (sekcja 6).

### Interfejs (M7–M9, W1–W3)

- Dymne testy widżetów: każdy ekran renderuje się na danych wzorcowych bez przepełnień przy szerokości 360 dp i przy powiększonej czcionce (1,3×).
- Rola mieszkańca: brak wywołań metod zapisu `AppRepository` (test na repozytorium rejestrującym wywołania).
- Każdy element listy z informacją zawiera `AgeTag`.
- Panel: `npm run build` bez błędów typów; widoki renderują się z `?mock=1`; orkiestrator ogląda zrzuty 1920 × 1080.
- Kontrast: kolory tokenów sprawdzone automatycznie (≥ 7:1 dla tekstu podstawowego).

## 3. Wektory zgodności

Katalog `testdata/vectors/`, generowane przez testy Rust (`cargo test -p sz-core -- --ignored gen_vectors`), czytane przez testy Dart.

| Plik | Zawartość |
|---|---|
| `core_keys.json` | fraza demo → ziarna, klucze publiczne, `AuthorId` |
| `core_events.json` | dla każdego typu: pola wejściowe, bajty `body` i `sig` (hex), klasa, zakres |
| `core_rejects.json` | zdarzenia zepsute na różne sposoby → oczekiwana przyczyna odrzucenia |
| `sync_ranges.json` | sekwencje wstawień → pary zakresów; pary `Have` → różnica |
| `sync_order.json` | zbiór zdarzeń → oczekiwana kolejność wysyłki |
| `sync_compress.json` | paczki skompresowane przez Rust każdym wariantem + oczekiwane bajty po rozpakowaniu; `Have` → `have_hash` |
| `domain_why.json` | `Why` + nazwy → oczekiwane zdanie |
| `domain_merge.json` | zbiory zdarzeń → oczekiwany wycinek stanu (status punktu, kolejka kierowcy, wiarygodność, stan zlecenia) |
| `routing_pairs.json` | pary punktów i blokady → czas przejazdu |

Dart musi: zweryfikować podpisy z wektorów, wytworzyć **identyczne bajty** dla tych samych pól wejściowych (podpis Ed25519 jest deterministyczny), dać te same odrzucenia, zakresy, kolejność i wycinki stanu.

## 4. Scenariusz E2E na symulatorze

`sz-sim scenario demo --server http://127.0.0.1:8080 --assert` uruchamia symulowane urządzenia i sprawdza stan serwera po każdym kroku.

| # | Krok | Asercja |
|---|---|---|
| 1 | Start serwera ze scenariuszem; bramy się synchronizują | punkty, pojazdy i magazyny w stanie; telefony mają wszystkie zdarzenia zakresu mesh |
| 2 | Placówka (bez serwera) zgłasza potrzebę krytyczną; sesja placówka → mieszkaniec → kierowca-brama → serwer | potrzeba w stanie z `via: http`; 3 raporty przeskoków w kolejności |
| 3 | Planista | podpowiedź w ≤ 3 s, z wyjaśnieniem |
| 4 | Sztab zatwierdza wszystko | zlecenia `offered`; rezerwacje w magazynach |
| 5 | Jedna firma odrzuca, druga akceptuje, trzecia milczy | po odmowie i po wygaśnięciu nowe oferty; zaakceptowane bez zmian |
| 6 | Kierowca offline: propozycja czeka | zlecenie `awaiting_driver`; kolejka kierowcy pusta |
| 7 | Kierowca łączy się, przyjmuje | `confirmed`; kolejka ma 1 pozycję |
| 8 | Dwóch kierowców zgłasza ten sam most | utrudnienie 0,75, blokuje; plan ma nowe trasy; symulowany kierowca dostaje propozycję objazdu |
| 9 | Fałszywki: zły podpis, nieznany autor, brak uprawnień | 3 odrzucenia w licznikach; żadna nie ma wpisu w stanie; sąsiedzi ich nie przekazali |
| 10 | Odebrano, dostarczono, placówka potwierdza | zlecenie `closed`; potrzeba `delivered`; stan magazynu zmniejszony; rezerwacja 0 |
| 11 | Restart serwera | stan identyczny jak przed restartem |
| 12 | Ta sama paczka zdarzeń wysłana ponownie przez trzy bramy | `events_total` bez zmian |

| 13 | Sztab zleca przesunięcie z alertu prognozy | oferta do firmy; po dostawie stan magazynu docelowego większy o `qty` |
| 14 | Dwa węzły bez nowych zdarzeń spotykają się ponownie | łącznie ≤ 120 B w obie strony (nazwy opisowe urządzeń), 0 zdarzeń |

Ten sam scenariusz bez `--assert` i z opóźnieniami (`--pace demo`) służy do pokazu na symulatorze.

### Pomiar transferu

`sz-sim measure` wypisuje dla trzech paczek wzorcowych rozmiar na łączu, przed kompresją i jako JSON:

| Paczka | Co mierzy |
|---|---|
| Startowa | pierwsza synchronizacja pustego telefonu ze scenariuszem |
| Nadrabianie | telefon po godzinie offline, 60 zdarzeń różnych typów |
| Pojedyncze zgłoszenie | jedna potrzeba krytyczna |

Wyniki trafiają do README. Po pierwszym pomiarze test dostaje progi (np. „startowa nie większa niż X B”), które pilnują regresji. Przed pomiarem nie deklarujemy liczb poza szacunkiem z rozdz. 03, sekcja 9.

## 5. Kryteria bramek

| Bramka | Warunek |
|---|---|
| G0 | trzy szkielety budują się natywnie; `docker compose build` przechodzi, kontener serwera odpowiada; dane w repozytorium |
| G1 | testy z sekcji 2 dla R1–R5, M1–M3 zielone; wektory zielone w obu językach; `test-rust` i `test-web` zielone w kontenerach |
| G2 | scenariusz z sekcji 4 zielony w kontenerach; testy serwera zielone; zgodność Dart ↔ serwer zielona |
| G3 | lista ręczna z sekcji 6 przechodzi dwa razy z rzędu |

## 6. Lista ręczna na telefonach

1. Instalacja, uprawnienia jednym przyciskiem, aktywacja demo — na każdym telefonie. Nagłówek pokazuje nadaną rolę; w aplikacji nie ma przełącznika ról.
2. **Tryb samolotowy:** na każdym telefonie włączyć tryb samolotowy, potem Bluetooth (lokalizacja włączona). Pasek łączności pokazuje „Tryb samolotowy · Bluetooth włączony”. Dwa telefony wymieniają zdarzenie przez Nearby w ≤ 15 s.
2a. Wyłączenie Bluetooth w trybie samolotowym pokazuje baner z przyciskiem; po włączeniu synchronizacja wraca sama.
2b. Pełna synchronizacja scenariusza na świeżo aktywowany telefon po samym Bluetooth w ≤ 10 s.
3. Łańcuch placówka → mieszkaniec → kierowca-brama → serwer; widok topologii pokazuje trzy przeskoki z bajtami.
4. Kierowca offline nie dostaje zmian w kolejce; po połączeniu widzi propozycję; po „Przyjmij” panel pokazuje „potwierdzone”.
5. Zgłoszenie utrudnienia jednym dotknięciem; drugi telefon potwierdza; trasa kierowcy dostaje propozycję objazdu.
6. Fałszywka z ekranu diagnostyki: sąsiedzi pokazują „Odrzucono”, panel nie pokazuje wpisu.
7. Zabicie i ponowne uruchomienie aplikacji: stan zachowany.
8. Zabicie i ponowne uruchomienie serwera w trakcie: panel wraca, stan zachowany.
9. Transport LAN z przełącznikiem „odetnij serwer” — sprawdzany jako działająca funkcja; w pokazie używany tylko po Twojej decyzji (rozdz. 09, sekcja 9).
10. (jeśli rejestracja jest w zakresie) Świeży telefon prosi o rolę, sztab nadaje ją w panelu, aplikacja przechodzi w rolę bez restartu.

## 7. Czego nie testujemy automatycznie

Nearby Connections, uprawnienia Androida, zużycie baterii, wygląd na konkretnych telefonach. Te punkty są na liście ręcznej albo jawnie poza zakresem.
