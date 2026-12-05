# SZTAFETA — stan prac i przekazanie

Zapis stanu na **5.12.2026, ok. 18:35** (start budowy 17:10, czyli T+1:25 z planowanych 4 h). Dokument służy do kontynuacji w nowej sesji na innej maszynie. Specyfikacja: [`docs/spec/`](spec/README.md), plan fal: [`docs/spec/09-plan-implementacji.md`](spec/09-plan-implementacji.md), przegląd: [`docs/OVERVIEW.md`](OVERVIEW.md).

## 0. Stan aktualny — 5.12.2026, ok. 23:00 (sesja scalająca na maszynie budowy)

**Sekcje 1–9 niżej opisują stan z ok. 18:45 i są w dużej części nieaktualne.** Aktualny stan jest tutaj; szczegóły pracy trzech maszyn z popołudnia są w `docs/stan/praca-{mobile,panel,serwer}.md` (też częściowo nieaktualne — patrz niżej).

Lokalny `master` zawiera gałęzie `praca/serwer`, `praca/panel`, `praca/mobile` oraz wszystkie paczki z tej sesji. **Nic nie zostało wypchnięte** (push robi właściciel).

### Sprawdzone przez orkiestratora na scalonym `master`

| Obszar | Wynik |
|---|---|
| `cd server && cargo test --workspace --no-fail-fast` | 455 zielonych, 0 czerwonych, 12 pominiętych |
| `tests/e2e/run.sh` (natywnie) | kod 0: 13 z 14 kroków w pełni sprawdzonych, krok 11 (restart) sprawdza skrypt — stan po restarcie identyczny |
| `docker compose build server` + `docker compose --profile test run --rm e2e` | obraz zbudowany z tego `master`; scenariusz w kontenerach: 13/14, kod 0 (restartu usługa `e2e` nie sprawdza) |
| `cd web && npm test`, `npm run build` | 165 zielonych + 16 integracyjnych pomijanych bez serwera; budowanie zielone |
| Panel na prawdziwym serwerze: `SZ_SERVER=… npx vitest run src/api/live.integration.test.ts` | 13 zielonych, 3 pominięte (wymagają `SZ_FEEDER`; z feederem wcześniej 16/16) |
| `cd mobile && flutter analyze`, `flutter test` | analiza czysta; 624 zielone, 8 pominiętych (zgodność bez serwera), **1 czerwony świadomie** (aktywacja demo bez serwera — decyzja właściciela) |
| Zgodność Dart ↔ prawdziwy serwer: `SZ_SERVER=… flutter test test/conformance` | 8 z 8 |
| APK | `dist/sztafeta-debug.apk` (pełna aplikacja) i `dist/sztafeta-nearby-probe-debug.apk` budują się natywnie |
| Emulator (Pixel 3a, Android 14) + natywny serwer | ekran uprawnień → dialogi systemowe; adres serwera `http://10.0.2.2:<port>`; synchronizacja (3,0 KB na łączu / 9,5 KB JSON); mapa z punktami; prośba o rolę → nadanie przez API → rola na telefonie; zlecenie → oferta → akceptacja firmy → propozycja na telefonie → „Przyjmij” → `confirmed` na serwerze; trasa kierowcy po ustawieniu pozycji; zero wyjątków w logcat |

**Niesprawdzone:** Nearby między telefonami w trybie samolotowym (emulator tego nie umie; w emulatorze widać tylko, że po nadaniu uprawnień wykrywanie Bluetooth usługi `pl.sztafeta.mesh` startuje), LAN w prawdziwej sieci Wi-Fi, panel oglądany w przeglądarce (rozszerzenie Chrome nie było podłączone), `test-rust` / `test-web` / `test-mobile` w kontenerach, wzorniki.

### Test na telefonach (5.12.2026, ok. 23:10–23:25) — Nearby DZIAŁA

Dwa telefony właściciela: Samsung SM-G990B (Android 16) i SM-S928B (Android 17).

- **Aplikacja próbna, oba w trybie samolotowym, Bluetooth i lokalizacja włączone:** wykrycie w niecałą sekundę, połączenie po ok. 7 s (kanał szyfrowany Bluetooth), 1 KB potwierdzone po 230 ms, 16 KB po 626 ms, dane w obie strony, bez błędów.
- **Pełna aplikacja:** SM-S928B jako brama (Wi-Fi, serwer `http://<IP laptopa>:8080`, serwer uruchomiony z `--listen 0.0.0.0:8080`), SM-G990B jako placówka (rola nadana z prośby `/v1/enroll`), potem w trybie samolotowym. Stan placówki zapisany na telefonie bez sieci („brakuje: leki”, notatka) dotarł na serwer przez telefon-bramę (`sites[1].status`, autor = klucz telefonu) i był widoczny w panelu.
- Nie sprawdzono: zgłoszenie potrzeby i pełna ścieżka zlecenia na telefonach, łańcuch trzech telefonów, zasięg i zachowanie przy zrywaniu połączenia.
- Uwaga dla pokazu: oba APK mają ten sam identyfikator pakietu; aplikacja próbna i pełna nie rozmawiają ze sobą. Ekran uprawnień nie pojawia się, jeśli uprawnienia nadano wcześniej (np. w aplikacji próbnej).

### Co zrobiono w tej sesji

- **Serwer:** D1 — planista przypina wskazany magazyn (`OrderIn.source_lock`; brak towaru → zlecenie nieprzydzielone z powodem). Wyjaśnienie po wygaśnięciu oferty: „nie odpowiedział w czasie” (tylko tekst po stronie serwera; kod `AfterRefusal` w proto bez zmian, więc telefon kierowcy nadal pokaże „odmówił”). Pomocnik testów czeka na gotowość serwera i ponawia tylko błędy sprzed odpowiedzi.
- **Symulator / E2E:** krok 4 czeka na pozycje planu, krok 10 czyta magazyn tuż przed odbiorem, krok 8 blokuje odcinek z faktycznej trasy planu, `check-state` czeka na stan ustalony i pomija pola tylko-w-pamięci. Wszystkie wcześniejsze błędy kroków 4, 10 i porównania po restarcie były błędami scenariusza, nie serwera; krok 13 był usterką serwera (D1).
- **Aplikacja:** M11 (objazdy; trasa kierowcy ze źródła objazdów — nowy strumień `RerouteSource.route`, zmiana dopiero po decyzji; brak objazdu → „Brak przejazdu”); poprawki po recenzji M10 (telemetria przeskoków tylko w demo, min. 1 zdarzenie ponad `max_bytes`, obsługa błędów synchronizacji i aktywacji, natychmiastowy kolejny kontakt po limicie rund, kod urządzenia na bieżąco, kopia ustawień, filtr GPS wg trybu, ekran błędu startu); poprawki po recenzji M11/M5/M6; kadr mapy po zmianie trasy. **Znalezione dopiero na urządzeniu:** (1) `LiveRepository` rzucał „Cannot fire new event” po kontakcie z serwerem (ponowne wejście w emisję widoków) — naprawione, test `test/domain/repository_reentrancy_test.dart`; (2) pełna aplikacja nigdy nie pokazywała ekranu uprawnień (był tylko w aplikacji próbnej) — dodana bramka `PermissionGate` w `lib/app/app.dart`, bez testu automatycznego, sprawdzona w emulatorze.
- **Panel:** W4 — klient API i magazyn stanu zweryfikowane na prawdziwym serwerze; częściowe zatwierdzenie planu jako ostrzeżenie z akcją „Przelicz plan”; wznowienie po utracie serwera; dane wzorcowe z identyfikatorami w formacie serwera (16 znaków hex); potwierdzenie komunikatu sztabu.
- **Dokumentacja:** README z pomiarem (`sz-sim measure`: paczka startowa 2959 B na łączu / 4396 B przed kompresją / 9442 B JSON; pojedyncze zgłoszenie 103 B / 306 B JSON; kontakt bez zmian 118 B z nazwami „Kierowca K3”) i licencjami sprawdzonymi narzędziowo; doprecyzowania spec D1, D3, D4, D5, reguła nadania roli.

### Decyzje właściciela z tej sesji

| Temat | Decyzja |
|---|---|
| D1 `source_lock` | wdrożone (krok 13 pokazu od tego zależał) |
| D2 `feed` po restarcie | wyjątek w spec 05 §6: `feed`, `devices`, liczniki `stats` zaczynają od pustych |
| Limit kontaktu bez zmian | spec 10: ≤ 100 B przy nazwach do 2 znaków, ≤ 120 B z nazwami opisowymi; protokół bez zmian |
| Trasa kierowcy (M11) | ze źródła objazdów (`RerouteSource.route`) |
| APK | `permission_handler` 12.0.3 (linia 13.x wymaga platformy Androida 37, której AGP 8.9.1 nie rozpoznaje jako `android-37.0`); wcześniejsze próby — dowiązanie w SDK i wymuszenie platformy 36 — nie zadziałały |
| D3–D5, zmiana roli | kod zostaje, spec doprecyzowana |

### Otwarte

1. Telefony: pełna ścieżka zlecenia (potrzeba → oferta → kierowca) i łańcuch trzech telefonów w trybie samolotowym — podstawowa łączność Nearby jest już potwierdzona (sekcja wyżej).
2. **Decyzja:** czy aktywacja demo ma nadawać rolę telefonowi bez serwera i sąsiadów (czerwony test `m10_spec_identity_test.dart`, „aktywacja demo zastępuje rejestrację”).
3. Panel: obejrzeć w prawdziwej przeglądarce 1920×1080 na prawdziwym serwerze; akceptacja wzorników panelu i aplikacji; wybór podkładu mapy w aplikacji.
4. Telefon kierowcy po wygaśnięciu oferty pokaże „odmówił” — pełna naprawa wymaga nowego kodu w proto (np. `AFTER_EXPIRY`) i szablonów.
5. Kontenery: `test-rust`, `test-web`, `test-mobile`, `apk` nieuruchomione po zmianach; usługa `e2e` nie sprawdza restartu.
6. Drobne, nienaprawione: nazwy mostów w propozycji objazdu („zablokowany most” zamiast nazwy — brak nazw w grafie); `ObstructionMarker` bez segmentów wiarygodności; nowe komponenty biblioteki `web/src/ui/` (Modal, Field, Select…) i typy `ApproveResult` do przeniesienia do `types.ts`; `settingsProblem` bez miejsca w interfejsie; automatyczny tryb oszczędny przy baterii < 20 %; `POST /api/announcements` nie zostawia śladu w stanie; zrzut ekranu i skład zespołu w README.
7. X1: `scripts/demo.*` nieuruchomione po zmianach; próby pokazu i bramka G3.

### Uwagi środowiskowe

- W SDK Androida została doinstalowana platforma `platforms;android-37.0` (nieużywana po przejściu na `permission_handler` 12.0.3).
- Drzewa robocze agentów w `.claude/worktrees/` i gałęzie `worktree-agent-*` są w całości scalone — można je usunąć (`git worktree remove`, `git branch -d`).
- Nieaktualne w `docs/stan/`: przycisk „włącz Bluetooth” JEST zaimplementowany (`radioSettingsOpenerProvider` → kanał `pl.sztafeta/radio`); Rust `derive` przy kilku nadaniach klucza bierze już najniższy `seq`; pytania o SDK 37, D1–D5 i Rust na maszynie 3 są rozstrzygnięte.
- Emulator: adres serwera w aplikacji to `http://10.0.2.2:<port>` (serwer nasłuchuje na `127.0.0.1`); pozycję ustawia `adb emu geo fix <lon> <lat>`.

## 1. Jak wznowić

1. `git pull` na nowej maszynie. Cała praca jest na gałęzi `master`; gałęzie agentów (`worktree-agent-*`) były lokalne i są w całości scalone — nie trzeba ich przenosić.
2. Przeczytać ten plik, potem rozdział 09 specyfikacji (potok paczki, reguły implementatora, punkty decyzyjne).
3. Sprawdzić narzędzia (sekcja 8) i uruchomić trzy zestawy kontrolne (sekcja 3).
4. Kontynuować od listy „Co dalej” (sekcja 6), zaczynając od pozycji 1–4.

Rzeczy, które **nie** przenoszą się z repozytorium: lokalne uprawnienia (`.claude/settings.local.json`), pamięć asystenta, dziennik postępu (`.superpowers/`), katalog `dist/` z APK, obrazy Dockera. Ich istotna treść jest w tym pliku.

## 2. Zasady pracy ustalone z właścicielem projektu

| Zasada | Szczegół |
|---|---|
| Plan B tylko po pytaniu | Gdy plan A nie działa albo nie mieści się w czasie: wstrzymać tę jedną ścieżkę, przedstawić stan i warianty z kosztem, decyzję podejmuje człowiek. Dotyczy też subagentów („bez cichych zamienników”). Nie dotyczy zachowania produktu (np. automatyczny wybór kanału łączności). |
| Wygląd | Atrakcyjny, ale minimalistyczny i profesjonalny: jedna czcionka (Inter), paleta neutralna z jednym akcentem, płaskie powierzchnie, ruch tylko gdy niesie informację. Bez gradientów, szkła, poświat, emoji, cieni, ozdobników. Wzornik do akceptacji przed powielaniem stylu. Szczegóły: spec 07 §5. |
| Git | Commity samodzielnie; `push`, `pull`, `reset`, `rebase`, operacje z `force` — tylko po zgodzie. W chwili zapisu obowiązuje: **nie pushować i nie pullować** do odwołania (stan wypycha właściciel). Nie używać `git add -A` w korzeniu (łapie drzewa robocze agentów) — dodawać jawne ścieżki. |
| Docker | Pełny dostęp w kontenerach tego repozytorium; nie ruszać cudzych zasobów Dockera. |
| Wykonanie | Implementatorzy: subagenci Sonnet, każdy w osobnym drzewie roboczym, rozłączne ścieżki. Po oddaniu: jeden agent (inny niż implementator) pisze testy ze specyfikacji i recenzuje; paczki krytyczne recenzuje mocniejszy model. Kontrakty zmienia tylko orkiestrator. |
| Pokaz | Tryb samolotowy na telefonach jest obowiązkowy; do demo są co najmniej 3 telefony z Androidem. |
| Język | Dokumentacja, commity i interfejs po polsku. |

## 3. Stan `master` — co jest sprawdzone, a co tylko zgłoszone

Sprawdzone przez orkiestratora (uruchomione na `master`):

| Obszar | Wynik | Kiedy |
|---|---|---|
| Serwer na żywo | Startuje ze scenariusza (45 zdarzeń, 11 punktów, 6 pojazdów, 16 pozycji stanów, 16 prognoz); „Zleć przewóz” daje podpowiedź planu po 1,3 s z wyjaśnieniem; kafle podawane z `Range` (206) | po scaleniu R7 |
| `cargo test --workspace` | zero niepowodzeń | po scaleniu R7, **przed** scaleniem testów recenzentów R2 i R3 oraz symulatora |
| `sz-core` | 60 testów zielonych (w tym 5 po poprawkach bezpieczeństwa) | po poprawkach R1 |
| `sz-planner` | 36 testów + 3 testy czasu w trybie wydajnym, zielone | po poprawkach R4 |
| `sz-routing` | 36 testów zielonych na silnie spójnym grafie | po poprawce grafu |
| `sz-sync` | **4 czerwone** (testy recenzenta, lista w sekcji 5), reszta zielona | po zmianie formatu słownika |
| Aplikacja mobilna | analiza czysta, 162 testy zielone | **przed** scaleniem M2; po nim `flutter analyze` zgłasza 10 błędów (sekcja 4) |
| Rozmiary zdarzeń | potrzeba 101–118 B, odpowiedź kierowcy 96 B, propozycja 114 B, utrudnienie 110 B, zlecenie 123–125 B (z wektorów) | — |

Zgłoszone przez agentów, **niepowtórzone** przez orkiestratora: wyniki `sz-domain` z testami recenzenta (103 zielone, 4 czerwone), `sz-sim` (14 zielonych), `sz-server` (7 zielonych + 2 wolne), budowanie panelu po scaleniu wszystkich widoków, testy paczek M5, M6.

Komendy kontrolne:

```
cd server && cargo test --workspace --no-fail-fast
cd mobile && flutter pub get && flutter analyze && flutter test
cd web && npm install && npm run build
cd server && cargo run -p sz-server -- --db ../var/sztafeta.db --data ../data --web ../web/dist
```

## 4. Stan paczek

Oznaczenia paczek jak w spec 09. „Recenzja” = testy po oddaniu + recenzja przez innego agenta.

| Paczka | Stan | Recenzja | Uwagi |
|---|---|---|---|
| K0 kontrakty | gotowe | — | proto, kontrakty Dart, typy panelu, scenariusz; uzupełniane w trakcie (sekcja 7) |
| S1 szkielet Rust | gotowe | — | |
| S2 szkielet Flutter + wzornik | gotowe | brak | wzornik: `--dart-define=GALLERY=true`; **nieobejrzany na ekranie** |
| S3 szkielet panelu + wzornik | gotowe | brak | wzornik `/wzornik`; **czeka na akceptację właściciela** |
| S4 dane map | gotowe, po poprawce | zatwierdzone | graf silnie spójny: 48 164 węzły, 50 446 odcinków; most pokazowy `edge_id` 41521–41526 |
| S5 kontenery | pliki napisane, **niezweryfikowane** | brak | patrz sekcja 5 „Kontenery” |
| R1 `sz-core` | gotowe, po poprawkach | **zakończona** | 3 luki bezpieczeństwa naprawione |
| R2 `sz-sync` | gotowe, **do poprawy** | wykonana | 4 czerwone testy + lista usterek (sekcja 5) |
| R3 `sz-domain` | gotowe, **do poprawy** | wykonana | 4 czerwone testy + lista usterek |
| R4 `sz-planner` | gotowe, po poprawkach | **zakończona** | ok. 8700 iteracji/s dla 6×24 (liczba agenta) |
| R5 `sz-routing` + prognoza | gotowe | zatwierdzone z uwagami | drobne uwagi do `forecast.rs` otwarte |
| R6 powłoka serwera | gotowe | **przerwana** | recenzja tylko z lektury kodu, bez testów |
| R7 orkiestracja serwera | gotowe | **przerwana** | wszystkie polecenia zrobione; lista podejrzeń w sekcji 5 |
| R8 `sz-sim` | napisane | brak | **scenariusz 14 kroków ani razu nie uruchomiony przeciw serwerowi** |
| M1 rdzeń Dart: zdarzenia | gotowe, po poprawkach | brak (wektory zgodne bajt w bajt) | |
| M2 rdzeń Dart: magazyn i sesja | **niezintegrowane** | brak | patrz niżej |
| M3 projekcja Dart (`LiveRepository`) | **nie rozpoczęte** | — | ścieżka krytyczna aplikacji |
| M4a/M4 Nearby + uprawnienia | kod gotowy | brak | **APK próbne nie zbudowane, nic nie sprawdzone na telefonach** |
| M5 LAN, klient serwera, harmonogram | gotowe | brak | rozgłoszenie UDP działa lokalnie (wg agenta) |
| M6 routing i mapa w aplikacji | gotowe | brak | routing zgodny z Rust (20/20 par); **kafle wektorowe niezweryfikowane wizualnie** — punkt decyzyjny |
| M7 ekrany kierowcy | gotowe na danych wzorcowych | brak | mapa rysowana tymczasowo schematycznie (`DriverMapSurface`) |
| M8 + M12 placówka i magazynier | gotowe na danych wzorcowych | brak | |
| M9 mieszkaniec, łączność, aktywacja | gotowe na danych wzorcowych | brak | mapa tymczasowa (`ResidentMapSurface`) |
| M10 silnik synchronizacji i start aplikacji | **nie rozpoczęte** | — | spina M1–M6 i podmienia dane wzorcowe |
| M11 objazdy na urządzeniu | **nie rozpoczęte** | — | |
| W1, W2, W3 widoki panelu | gotowe na danych wzorcowych | brak | oglądane tylko w oknie ok. 1536 px |
| W4 panel na prawdziwym serwerze | **stan roboczy** | — | patrz niżej |
| X1 E2E, uruchamianie, README | **nie rozpoczęte** | — | `tests/e2e/run.sh` napisany przez R8, nieuruchomiony |
| X2 zgodność Dart ↔ serwer | **nie rozpoczęte** | — | |

**M2 — co dokładnie jest nie tak.** Paczka powstała równolegle z M1 i założyła inny rozkład typów po plikach: `mobile/lib/core/store.dart` importuje `Scope` z `trust.dart`, gdzie go nie ma (10 błędów analizy). Agent dostał polecenie: dopasować importy do prawdziwego M1, przepisać testy sesji na prawdziwe klucze, uzupełnić `EventStore.replay`, a potem włączyć wariant kompresji zlib ze słownikiem (`dictSupported = true`) i odblokować 4 testy na wektorze z Rust. W chwili zapisu nie było od niego żadnego commita ponad `master` — całość trzeba zrobić od nowa.

**W4 — co jest, czego nie ma.** Jest: pomocnik `web/scripts/feeder/` (Rust; podpisuje zdarzenia kluczami demo i wysyła przez `/v1/sync`; kompiluje się, nieuruchomiony na serwerze) i przygotowanie magazynu stanu pod testy. Sprawdzone na prawdziwym serwerze: panel się ładuje, WebSocket łączy, stan startowy się wyświetla. Nie zrobione: kontrola wszystkich poleceń, przejście głównej ścieżki sztabu i spedytora, poprawki mapy, układ 1920×1080, testy (`npm test` nie istnieje, a kontener `test-web` go woła). Uwaga agenta: okno 1920×1080 na tej maszynie dawało widok 1536×730 (skalowanie 125%).

## 5. Otwarte usterki i ustalenia z recenzji

### `sz-sync` (R2) — do poprawy

| Waga | Usterka | Gdzie |
|---|---|---|
| ważna | `emit(KeyRevoked)` nie czyści magazynu; serwer unieważnia przez `emit`, więc unieważnione zdarzenia zostają i krążą | `node.rs` ok. 61–79 |
| ważna | Parsowanie `Have` jest kwadratowe: żądanie 0,88 MB blokuje aktor serwera na 7 s | `ranges.rs` ok. 21–35, 123–135 |
| ważna | Gdy `max_bytes` < pierwsze zdarzenie, serwer odpowiada `more=true` bez paczki i klient pyta w nieskończoność | `gateway.rs` ok. 153–156 |
| drobna | `seq ≥ 2^63` nie są usuwane po unieważnieniu (zapis jako i64) | `store.rs` ok. 625 |
| drobna | Zdarzenia odrzucone przez serwer nie są ponawiane do końca życia `SyncClient`; jedna paczka ≤ 16 KB na kierunek HTTP (duże zbiory: > 2 rund); `Session::start()` zna tylko ostatniego rozmówcę; brak `busy_timeout` w SQLite; `Have` serwera zdradza numery zdarzeń zakresu serwer; pojedyncze zdarzenie > 16 KB daje paczkę ponad limit; brak licznika `equivocation` | `gateway.rs`, `session.rs`, `store.rs`, `compress.rs` |

Czerwone testy na `master`: `maly_max_bytes_klienta_nie_daje_nieskonczonej_petli_rund`, `have_z_ogromna_liczba_par_w_zadaniu_nie_blokuje_serwera`, `uniewaznienie_wystawione_przez_emit_tez_czysci_magazyn`, `uniewaznienie_usuwa_takze_seq_powyzej_2_do_63`.

### `sz-domain` (R3) — do poprawy

| Waga | Usterka | Gdzie |
|---|---|---|
| ważna | Po przyjętym anulowaniu późne „odebrano/dostarczono” od tego kierowcy zmienia stan na dostarczone i wydaje towar | `derive.rs` ok. 564 |
| ważna | Sumy ilości na `u32` bez nasycenia: panika w trybie debug, ciche zawinięcie w wydajnym (rezerwacje, problem planisty, otwarte potrzeby) | `derive.rs` ok. 886, `problem.rs` ok. 200, `access.rs` ok. 94 |
| drobna | Przy ponownym nadaniu klucza projekcja bierze ostatnie nadanie, a warstwa zaufania — nadanie o najniższym numerze: mogą się rozjechać | `derive.rs` ok. 306–309 |
| drobna | Anulowanie zlecenia potwierdzonego trzyma rezerwację do przyjęcia anulowania przez kierowcę; `expires_at_ms = u64::MAX` traci precyzję w przeglądarce; pętla potrzeby × zlecenia | `derive.rs`, `views.rs` |

Czerwone testy (wg recenzenta): `kierowca_po_przyjeciu_cancel_nie_wskrzesza_zlecenia_odebraniem`, `ponowne_nadanie_tego_samego_klucza_nie_zmienia_roli`, `skrajne_ilosci_w_rezerwacjach_nie_przepelniaja_sumy`, `skrajne_ilosci_w_potrzebach_placowek_nie_przepelniaja_sumy`. Czas migawki stanu dla 2000 zdarzeń: 1,6 ms (tryb wydajny) — bez zastrzeżeń.

### `sz-server` (R6 + R7) — recenzja przerwana, podejrzenia z samej lektury kodu

Żadne nie jest potwierdzone testem. Trzeba powtórzyć recenzję z testami (lista testów: prompt recenzji = spec 10 §2 „R6 / R7” + restart, cykl ofert, uprawnienia API, ewidencja, zakresy, role, WebSocket, odporność).

- ważne (prawdopodobne): „Zleć przewóz” z wybranym magazynem — planista może wybrać inny magazyn, a oferta idzie z wybranym (`problem.rs`, `offers.rs` ok. 136–139); autor R7 prosił o pole blokujące źródło w planiście (`source_lock`);
- ważne: zatwierdzenie bierze nieaktualny plan i nie sprawdza dostępności pojazdu (`offers.rs` ok. 91–117);
- ważne: `Proposal.position` to zawsze koniec kolejki, nie pozycja z planu (`offers.rs` ok. 238);
- ważne: po panice polecenia stan aktora może zostać niespójny (`state.rs` ok. 746–755);
- drobne: dublowanie liczy planistę w aktorze i tylko w tej samej firmie; macierz czasów liczona przy każdej migawce; `stock/sources` nie sprawdza aktora (firma widzi stany); po `demo/reset` stary plan może wrócić; kanał zdarzeń, urządzenia i liczniki żyją tylko w pamięci; `KeyRevoked` i czyszczenie dziennika nie są w jednej transakcji.

Drobiazgi z próby na żywo: wpis kanału zdarzeń „do punktu 1” zamiast nazwy placówki; planista zużywa pełny limit czasu nawet dla jednego zlecenia.

### Prognoza (R5) — drobne

Seria placówki bez terminu to same zera; planowane odbiory z czasem w przeszłości odejmowane drugi raz; `forecast_warehouse` odejmuje planowane odbiory od „dostępne” (rezerwacje liczone podwójnie). R7 obeszła to po swojej stronie w kleju; źródło w `forecast.rs` nienaprawione.

### Panel i aplikacja

- Panel: brak centrowania mapy na wybranym punkcie i znacznika klikniętego miejsca; etykiety punktów nachodzą na siebie w centrum; brak ograniczenia przesuwania mapy; etykieta „bez zmian” w topologii nachodzi na etykietę serwera; `Hop` nie niesie przyczyny odrzucenia ani rozmiaru JSON; kilka kontrolek zdublowanych lokalnie w widokach.
- Aplikacja: ekrany mają lokalne duplikaty widżetów (przyciski krokowe, baner decyzji, komunikat stanu, klawiatura numeryczna) do przeniesienia do `lib/ui/`; dane wzorcowe dublują zgłoszenie utrudnienia przy doprecyzowaniu rodzaju; `radioSettingsOpenerProvider` jest pusty (przycisk „włącz Bluetooth” nic nie otwiera); pola „adres serwera” i „sąsiad LAN” nieaktywne do czasu M10; brak flagi buildu demo.

### Kontenery

Pliki są w `docker/` i `docker-compose.yml`. Na maszynie, na której powstawały, program antywirusowy (Avast Web Shield) przechwytywał HTTPS w kontenerach i w Gradle; właściciel wyłączył go ok. 18:27 i wtedy ruszyło budowanie kontenerów oraz APK — **wynik obu jest w sekcji 9**. Do uzgodnienia w `docker-compose.yml`: usługa `sim` (flagi `--pace demo`, `--loop`), usługa `e2e` nie sprawdza restartu serwera (robi to `tests/e2e/run.sh`), `test-web` woła `npm test`, którego jeszcze nie ma; `npm ci` na wolumenie może dać błąd zajętości.

## 6. Co dalej (kolejność)

1. **Próbne APK i test Nearby na dwóch telefonach w trybie samolotowym** — największe ryzyko projektu, wciąż nietknięte. `cd mobile && flutter build apk --debug -t lib/main_nearby_probe.dart`, instalacja, tryb samolotowy + Bluetooth + lokalizacja, „Wyślij 1 KB”. Przy niepowodzeniu: pytanie do właściciela (punkt decyzyjny „Mesh w pokazie”).
2. **M2: integracja z M1 + kompresja zlib ze słownikiem** (opis w sekcji 4). Bez tego aplikacja nie przechodzi analizy.
3. **M3 `LiveRepository`**, potem **M10** (silnik synchronizacji, tożsamość, podmiana danych wzorcowych) i **M11** (objazdy; podmiana tymczasowych powierzchni map na `SztafetaMap`).
4. **Poprawki po recenzjach:** R2 (3 ważne), R3 (2 ważne), potem powtórzona recenzja serwera z testami i jej poprawki.
5. **Scenariusz E2E:** uruchomić `tests/e2e/run.sh` na działającym serwerze, poprawić kroki, które rozjadą się z prawdziwym kontraktem (bramka G2).
6. **W4 do końca** + testy panelu; obejrzeć widoki w prawdziwym 1920×1080.
7. **Kontenery:** `docker compose build`, `up`, profile `test` i `demo`; porównać kod Dart z kontenera `proto` z wersją w repozytorium.
8. **Recenzje brakujące:** M1+M2 (mocniejszy model), M5, M6, ekrany mobilne, widoki panelu, symulator.
9. **X1:** README wg spec 11 §5, skrypty, pomiar transferu (`sz-sim measure`) do dokumentacji. **X2:** test Dart ↔ prawdziwy serwer.
10. Bramki G1–G3 (spec 10 §5), zamrożenie funkcji, próby pokazu, nagranie.

Decyzje czekające na właściciela: akceptacja wzornika panelu; akceptacja wzornika aplikacji (po pierwszym uruchomieniu na telefonie albo emulatorze); podkład mapy w aplikacji (kafle wektorowe czy schemat — po obejrzeniu obu); serwer na scenie (kontener czy plik natywny — po bramce G2).

## 7. Decyzje i rozstrzygnięcia podjęte w trakcie budowy

| Temat | Decyzja | Kto |
|---|---|---|
| Kod Dart ze schematu | Wygenerowany natywnie (protoc 36.2, wtyczka 21.1.2, pakiet `protobuf` 3.1.0); kontener `proto` zostaje do porównania | właściciel |
| HTTPS w kontenerach | Wyłączenie Avast Web Shield na czas budowy | właściciel |
| Kompresja ze słownikiem | `DEFLATE_DICT` = format zlib (RFC 1950) ze słownikiem, bo `dart:io` ignoruje słownik przy surowym formacie; +10 B na paczkę. Rust i wektory zmienione; Dart do zrobienia (M2) | właściciel |
| Stan magazynów | Osobna rola magazyniera; `StockSet` ma zakres „bezpośredni” (telefon autora → serwer, nigdy mesh) | właściciel |
| Role | Jedna aplikacja, rola wyłącznie z nadania sztabu | właściciel |
| Pakiety Flutter | `protobuf` ^3.1.0 i `latlong2` ^0.9.1 (wymaga ich biblioteka kafli PMTiles) | orkiestrator |
| Nazwy w proto | `SiteKind.WAREHOUSE_SITE` (kolizja z `Role.WAREHOUSE`) | orkiestrator |
| Most w pokazie | Śląsko-Dąbrowski (tak prowadzi najkrótsza trasa W1 → Szpital Praski, 10,5 min) | orkiestrator |
| Czas odcinka | `ceil(len_m·36 / (speed_kmh·10))` w arytmetyce całkowitej, tak samo w Rust i Dart | orkiestrator |
| Wygasanie | zdarzenie wygasłe, gdy `teraz_ms ≥ hlc_ms + ttl_s·1000` | orkiestrator |
| Wybór wariantu kompresji | zawsze literalnie najmniejszy, także dla jednego zdarzenia | orkiestrator |
| Nadania kluczy | przyjmowane tylko od klucza sztabu; przy kilku nadaniach tego samego klucza obowiązuje to o najniższym numerze sztabu; `seq ≥ 1` | orkiestrator (po recenzji) |
| Wyjaśnienie wyboru magazynu | „towar z W2” bez ilości (zdanie trafia na telefon kierowcy, a stany nie opuszczają serwera) | orkiestrator |
| Zamrożona trasa odcięta blokadą | stałe 24 h spóźnienia + „Brak przejazdu na zamrożonej trasie”; pojazd nie przyjmuje nowych zleceń | agent planisty |
| Rodzaj utrudnienia „zator” | `DEBRIS` pokazywane jako „Zator”; doprecyzowanie rodzaju = nowa obserwacja tego samego autora na tym samym odcinku | orkiestrator |
| Współrzędne w API panelu | kolejność `[lat, lon]`; `credibility` w skali 0..1; `series` prognozy = 12 punktów `[czas_ms, wartość]` | orkiestrator |
| Potok | recenzja i testy po oddaniu robi jeden agent zamiast dwóch; paczki z zieloną samokontrolą są scalane przed recenzją | orkiestrator |

Zmierzona kompresja (prawdziwie podpisane zdarzenia; bez kompresji / DEFLATE / ze słownikiem w formacie zlib): 1 zdarzenie 298 / 298 / 265 B; 30 zdarzeń 3451 / 2727 / 2639 B; 120 zdarzeń 13 507 / 9908 / 9812 B — ok. 24–27% mniej. Pomiar symulatora względem JSON: paczka startowa 2985 B na łączu wobec 9442 B w JSON (68% mniej).

## 8. Środowisko

| Narzędzie | Wersja na maszynie budowy | Uwagi |
|---|---|---|
| Flutter / Dart | 3.35.6 / 3.9.2 | nie aktualizować w trakcie; `flutter pub get` zmienia pliki w `mobile/windows/flutter/` — cofać, nie commitować |
| Rust | 1.99 | `flate2` z zapleczem `zlib-rs` (wymagane dla słownika) |
| Node | 22.16 | |
| Docker | 29.9 (maszyna wirtualna: 16 CPU, ok. 8 GB RAM) | za mało na równoległe kompilacje agentów w kontenerach |
| Android SDK | 35, NDK 27 | wtyczki Androida pobierają własne wersje narzędzi Gradle (m.in. AGP 9.0.1, 7.4.2) — potrzebny działający HTTPS dla Javy |
| Kod Dart z proto | `dart pub global activate protoc_plugin 21.1.2` + `protoc` | albo `docker compose run --rm proto` |
| Podgląd aplikacji na Windows | nie działa (Flutter nie wykrywa Visual Studio) | ekrany oglądać na telefonie albo emulatorze |

Limit równoległości na maszynie budowy: do 12 agentów naraz (16 wątków).

## 9. Stan na koniec sesji (uzupełnienie, ok. 18:45)

- **M2 po zatrzymaniu:** agent zdążył scommitować integrację z prawdziwym M1 i wariant kompresji zlib ze słownikiem — to jest na `master`. Opis M2 w sekcji 4 („niezintegrowane”, „od nowa”) jest przez to NIEAKTUALNY. Sprawdzone na `master`: `flutter analyze` czyste; `flutter test`: 263 zielone, **2 czerwone** w `mobile/test/core/m2_real_test.dart` (kontakt bez zmian ≤ 100 B na prawdziwych kluczach; weryfikacja `sync_order.json` przez `Trust`) — przyczyny niezbadane. Cztery testy wariantów słownikowych z wektora Rust są pominięte: wektor na `master` ma już format zlib, więc trzeba je odblokować i uruchomić.
- **Próbne APK: budowanie NIE POWIODŁO SIĘ** także po wyłączeniu antywirusa. Końcówka wyjścia: `..): Any defined in org.gradle.kotlin.dsl                public fun PluginDependenciesSpec.kotlin(module: String): PluginDependencySpec defined in org.gradle.kotlin.dsl   Line 69:     compilerOptions {                ^ Unresolved reference: compilerOptions   Line 70:         jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17                    ^ Unresolved reference: jvmTarget 3 errors * Try: > Run with --stacktrace option to get the stack trace. > Run with --info or --debug option to get more log output. > Run with --scan to get full insights. > Get more help at https://help.gradle.`. Przyczyna niezbadana — to pierwszy krok w nowej sesji (`cd mobile && flutter build apk --debug -t lib/main_nearby_probe.dart`).
- **Kontenery:** budowanie obrazu `proto` trwało ponad 15 minut bez wyniku i zostało przerwane przy zamykaniu sesji; żaden kontener nie jest zweryfikowany. Ostatnie wyjście: `21.12 total 168 -rwxrwxrwx 1 root root 122864 Dec  5 17:29 sztafeta.pb.dart -rwxrwxrwx 1 root root  10677 Dec  5 17:29 sztafeta.pbenum.dart -rwxrwxrwx 1 root root  35745 Dec  5 17:29 sztafeta.pbjson.dart -rwxrwxrwx 1 root root    458 Dec  5 17:29 szt`.
- Testy z plikami wzorcowymi map (`mobile/test/map/goldens/`) nadpisują PNG przy uruchomieniu — zmiany cofnięte, nie commitować.
- W katalogu głównym może leżeć `scratch_build.log` i `mobile/android/build/` — pliki robocze, nie commitować.
- Sesja została przerwana przez limit użycia; sekcje 3–6 opisują stan sprzed scalenia M2 i W4 (stan roboczy obu jest na `master`).
