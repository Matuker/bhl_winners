# SZTAFETA — stan prac i przekazanie

Zapis stanu na **6.12.2026, ok. 00:30**. Zastępuje wcześniejsze wersje tego pliku (stan z 5.12 18:45 i 23:00 jest w historii gita, np. `git show a3a27a2:docs/STAN-PRAC.md`). Specyfikacja: [`docs/spec/`](spec/README.md), plan fal: [`docs/spec/09-plan-implementacji.md`](spec/09-plan-implementacji.md), przegląd: [`docs/OVERVIEW.md`](OVERVIEW.md).

Pliki `docs/stan/praca-{mobile,panel,serwer}.md` to notatki trzech maszyn z popołudnia 5.12 — **nieaktualne**, zostawione jako historia. Nie kierować się nimi.

## 1. Jak wznowić

1. `git pull` (zespół dopisuje pliki do `master` — patrz §7).
2. Przeczytać §2 (zasady), §4 (odkrycia) i §5 (co dalej).
3. Zatrzymać ewentualny działający `sz-server` (blokuje przebudowę binarki): znaleźć PID przez `netstat -ano | grep ':8080 '` i ubić **po PID**.
4. Trzy zestawy kontrolne z §3, potem praca wg §5.

## 2. Zasady pracy ustalone z właścicielem

| Zasada | Szczegół |
|---|---|
| Równoległość | Maksymalnie dzielić pracę między subagentów (do 12 naraz); implementacja przez Sonnet; orkiestrator koordynuje, scala i weryfikuje. Właścicielowi zależy na czasie. |
| Testy | Testy po oddaniu i recenzja dopiero po dowiezionej funkcji, przez innego agenta niż implementator. Czerwony test zgodny ze spec zostaje czerwony do naprawy kodu. |
| Plan B tylko po pytaniu | Gdy plan A nie działa: wstrzymać tę ścieżkę, pokazać warianty z kosztem, decyduje właściciel. Dotyczy też subagentów. |
| Wygląd | Minimalistyczny i profesjonalny: jedna czcionka, paleta neutralna z jednym akcentem, płasko; bez gradientów, cieni, poświat, emoji. Wzorniki czekają na akceptację. |
| Git | Commity samodzielnie. Push, reset, rebase, force — tylko na polecenie. Scalanie do `master` i push właściciel zlecał w tej sesji wprost. Nie używać `git add -A`. |
| Kontrakty | `proto/`, `mobile/lib/contracts/`, `ports.dart`, `web/src/api/types.ts`, sygnatury publiczne zmienia tylko orkiestrator po decyzji właściciela. |
| Komunikacja | Zwięźle, w punktach; instrukcje dla właściciela krok po kroku. |
| Język | Dokumentacja, commity, interfejs po polsku. |

Instrukcja dla każdego subagenta (sprawdzona w praktyce): zacząć od `git merge --ff-only master` (izolowane drzewo startuje ze starego commita), pisać tylko w swoich ścieżkach, `git add <jawne ścieżki>`, nie commitować `mobile/windows/flutter/generated_*` ani PNG z `mobile/test/map/goldens/`, własne procesy ubijać po PID, dostać własny port.

## 3. Stan `master` (= `origin/master`)

### Sprawdzone przez orkiestratora

| Obszar | Komenda | Wynik |
|---|---|---|
| Serwer | `cd server && cargo test --workspace --no-fail-fast` | 455 zielonych, 0 czerwonych, 12 pominiętych |
| E2E natywnie | `tests/e2e/run.sh` | kod 0: 13/14 kroków w pełni, krok 11 (restart) sprawdza skrypt — stan identyczny |
| E2E w Dockerze | `docker compose build server` + `docker compose --profile test run --rm e2e` | 13/14, kod 0 (usługa nie sprawdza restartu) |
| Panel | `cd web && npm test && npm run build` | 165 zielonych + 16 integracyjnych pomijanych bez serwera; budowanie zielone |
| Panel ↔ serwer | `SZ_SERVER=http://127.0.0.1:<port> npx vitest run src/api/live.integration.test.ts` | 13 zielonych, 3 pominięte (wymagają `SZ_FEEDER`; z feederem 16/16) |
| Aplikacja | `cd mobile && flutter analyze && flutter test` | analiza czysta; 624 zielone, 8 pominiętych, **1 czerwony świadomie** (§6 pkt 1). Po zmianie ponawiania Nearby uruchomione tylko `test/transport` (59 zielonych) — pełnego przebiegu nie powtórzono |
| Dart ↔ serwer | `SZ_SERVER=… flutter test test/conformance` | 8 z 8 |
| APK | `cd mobile && flutter build apk --debug` (pełna) / `-t lib/main_nearby_probe.dart` (próbna) | budują się; kopie w `dist/` (katalog poza gitem) |

### Sprawdzone na urządzeniach

- **Emulator (Pixel 3a, Android 14):** ekran uprawnień, synchronizacja z serwerem, mapa, prośba o rolę → nadanie → rola na telefonie, zlecenie → oferta → akceptacja firmy → propozycja → „Przyjmij” → `confirmed`, trasa kierowcy po ustawieniu pozycji. Zero wyjątków.
- **Telefony właściciela:** Samsung SM-G990B (Android 16), SM-S928B (Android 17), Xiaomi 2201123G (Android 12).
  - Aplikacja próbna, dwa Samsungi w trybie samolotowym: wykrycie < 1 s, połączenie ok. 7 s, 1 KB potwierdzone po 230 ms, 16 KB po 626 ms.
  - Pełna aplikacja, łańcuch dwóch: placówka w trybie samolotowym → telefon-brama (Wi-Fi) → serwer → panel. Stan placówki i potrzeba „żywność ×4” dotarły.
  - Łańcuch trzech (placówka → Xiaomi jako ogniwo → brama): **powiódł się** wg właściciela, ale nawiązywanie połączeń trwało długo i wymagało zbliżenia telefonów. Raz zestawione łącze trzymało ok. 30 m.
- **Na telefonach jest wersja SPRZED zmiany ponawiania.** Nowe APK (`dist/sztafeta-debug.apk`, commit `b257004`) nie zostało wgrane ani sprawdzone na urządzeniu.

### Niesprawdzone

Zmiana ponawiania Nearby na telefonach; pełna ścieżka zlecenia (kierowca) na telefonach; widok magazyniera na urządzeniu; LAN w prawdziwej sieci Wi-Fi; panel oglądany w przeglądarce (układ, 1920×1080) — odczytano tylko treść widoku Sztab; widoki Spedytor i Topologia na prawdziwym serwerze; `test-rust`, `test-web`, `test-mobile`, `apk` w kontenerach; `scripts/demo.*` po zmianach.

## 4. Odkrycia z tej sesji

### Kod

1. **Błędy E2E były w scenariuszu, nie w serwerze** (krok 4: zatwierdzenie przed przeliczeniem planu; krok 10: magazyn zapamiętany sprzed ponownej oferty; porównanie po restarcie robione w trakcie przeliczania planu). Wyjątek: krok 13 — prawdziwa usterka serwera D1 (planista ignorował wskazany magazyn), naprawiona polem `OrderIn.source_lock`.
2. **Dwa błędy wyszły dopiero na urządzeniu**, mimo zielonych testów: `LiveRepository` rzucał „Cannot fire new event” po kontakcie z serwerem (ponowne wejście w emisję; naprawione, test `test/domain/repository_reentrancy_test.dart`) oraz pełna aplikacja nigdy nie prosiła o uprawnienia (ekran był tylko w aplikacji próbnej; dodana bramka `PermissionGate` w `mobile/lib/app/app.dart`, bez testu automatycznego). Wniosek: każdą większą zmianę aplikacji sprawdzać w emulatorze.
3. **Nearby:** wykrywanie idzie przez rozgłoszenia BLE (mała moc, krótki zasięg, bywa chwilowe), dane przez klasyczny Bluetooth (trzyma dużo dalej). Zestawienie połączenia po samym Bluetooth: ok. 6,5 s. Po połączeniu synchronizacja jest natychmiastowa (stan placówki był na serwerze po ok. 3 s przez dwa przeskoki). Wolne jest tylko nawiązywanie łącza.
4. **Aplikacja nie ma usługi pierwszoplanowej ani blokady wygaszania.** Przy zgaszonym ekranie Android dławi skanowanie, Xiaomi usypia aplikację — prawdopodobna główna przyczyna wolnego łączenia przy noszeniu telefonu. Niepotwierdzone dziennikiem.
5. **Zmiana ponawiania (b257004):** limit próby 12 s / 10 s zamiast 30 s, przerwy 2–4–8 s zamiast do 30 s (`nearbyRetryBackoff`, `kNearbyRequestTimeout`, `kNearbyAcceptTimeout` w `nearby_transport.dart`). Opóźnienie strony niekanonicznej (6–9 s) celowo bez zmian: krótsze groziłoby równoczesnymi prośbami z obu stron.
6. **„Odmówił” po wygaśnięciu oferty** poprawione tylko po stronie serwera podmianą tekstu (`offers::fix_expired_why`) — to łatka; telefon kierowcy nadal renderuje kod `AfterRefusal` jako „odmówił”.
7. **`have_hash` serwera obejmuje cały dziennik**, także zdarzenia zakresu „bezpośredni”, których telefon nie dostaje — skrót telefonu i serwera różnią się z natury (ustalenie z testu zgodności; spec 03 tego nie precyzuje).
8. **Mieszkaniec nie widzi potrzeb placówek** — tylko punkty ze stanem i komunikaty. To zamierzone; właściciel o to pytał.
9. Telefon bez kontaktu z serwerem przenosi dane (klucz sztabu wyprowadzany z frazy demo w `app_stack.dart`) — potwierdzone łańcuchem trzech.

### Budowanie i urządzenia

1. **APK:** `permission_handler` przypięty do 12.0.3. Linia 13.x wymaga `permission_handler_android` 14.x, która kompiluje się tylko z platformą Androida 37, a AGP 8.9.1 nie rozpoznaje jej (SDK publikuje ją jako `android-37.0`). Nie zadziałały: instalacja platformy, dowiązanie `android-37`, wymuszenie `compileSdk 36` (wtyczka używa symboli z 37). Platforma `android-37.0` została w SDK, nieużywana.
2. **Aplikacja próbna i pełna mają ten sam identyfikator pakietu** (jedna zastępuje drugą) i nie rozmawiają ze sobą. Ekran uprawnień nie pojawia się, jeśli uprawnienia nadano wcześniej.
3. **Xiaomi (MIUI):** samo debugowanie USB nie wystarcza do `adb install` — trzeba „Instaluj przez USB” albo wgrać plik: `MSYS_NO_PATHCONV=1 adb -s <id> push dist/sztafeta-debug.apk /sdcard/Download/` i zainstalować dotknięciem.
4. **Telefony w Wi-Fi:** serwer musi nasłuchiwać na `0.0.0.0` (`--listen 0.0.0.0:8080`), adres w aplikacji `http://<IP laptopa>:8080` (ostatnio `192.168.20.81`). Emulator: `http://10.0.2.2:<port>`, pozycja `adb emu geo fix <lon> <lat>`.
5. **Role nadawane były przez API** (`POST /api/enrollments/<kod>/grant` z `X-Actor: hq`, ciało `{"role","subject_id","name"}`); w panelu służy do tego „Urządzenia czekające na rolę” — nieużyte w tej sesji.

### Środowisko i narzędzia

- Na maszynie nie ma Pythona — skrypty pomocnicze w Node.
- W Git Bash ścieżki typu `/sdcard/...` dla `adb` wymagają `MSYS_NO_PATHCONV=1`.
- Procesy ubijać wyłącznie po PID (`taskkill //PID <pid> //F`); ubijanie po nazwie obrazu i `rm -rf` są blokowane przez uprawnienia.
- Agenci dzielą katalog tymczasowy — pliki dzienników nazywać unikalnie (jeden dziennik został nadpisany przez agenta).
- Zrzut ekranu panelu przez rozszerzenie Chrome wisi (mapa WebGL); treść strony da się odczytać skryptem.
- Windows: działający `sz-server.exe` blokuje przebudowę; `flutter pub get` zmienia `mobile/windows/flutter/generated_*`, pełny `flutter test` nadpisuje PNG w `mobile/test/map/goldens/` — cofać.

## 5. Co dalej (kolejność proponowana)

1. **Telefony:** wgrać nowe APK na trzy telefony i powtórzyć łańcuch trzech — czy szybsze ponawianie pomaga. Przed zmianami w kodzie odczytać dziennik (`adb logcat -s flutter:V`, linie `[nearby]`) z telefonu-ogniwa: czasy wykrycia, nieudane próby.
2. **Praca przy wygaszonym ekranie:** najpierw blokada wygaszania na czas działania aplikacji (mała zmiana), ewentualnie usługa pierwszoplanowa (większa). Najbardziej prawdopodobna poprawa dla meshu w ruchu.
3. **Pełna ścieżka na telefonach:** potrzeba → podpowiedź → zatwierdzenie w panelu → oferta → spedytor → propozycja u kierowcy → odbiór → dostawa → potwierdzenie placówki; z rolami nadawanymi z panelu. To jest właściwa próba pokazu (bramka G3, spec 11).
4. **„Nie odpowiedział” na telefonie kierowcy:** nowy kod w proto (np. `AFTER_EXPIRY`), planista/domena, szablony aplikacji i panelu, regeneracja kodu Dart i wektorów; usunąć łatkę `fix_expired_why`. Zmiana kontraktu — wymaga zgody.
5. **Panel:** obejrzeć trzy widoki w przeglądarce 1920×1080 na prawdziwym serwerze; akceptacja wzorników; komponenty biblioteki `web/src/ui/` (Modal, Field, Select, TextInput, Switch); typy `ApproveResult` do `types.ts`; ślad po `POST /api/announcements` w stanie.
6. **Pokaz:** `scripts/demo.*`, próby, nagranie, zrzut ekranu i skład zespołu w README; uzgodnić README i prezentację z materiałami zespołu (§7).
7. **Kontenery:** `test-rust`, `test-web`, `test-mobile`, `apk`; restart w usłudze `e2e`.
8. **Drobne:** nazwy mostów w propozycji objazdu (brak nazw w grafie); segmenty wiarygodności na znaczniku utrudnienia; `settingsProblem` w interfejsie; automatyczny tryb oszczędny przy baterii < 20 %; `_bootstrap` rzuca `TypeError` przy złym typie `server_ms`; `resetDevice` nie zeruje potwierdzeń w silniku; test automatyczny dla `PermissionGate`.

## 6. Decyzje

### Czekają na właściciela

1. **Aktywacja demo bez serwera:** czy ma nadawać rolę telefonowi, który nie widzi serwera ani sąsiadów (lokalny `KeyGrant` kluczem sztabu z frazy), czy zostaje jak jest (rola dopiero z nadania przez sync) i zmieniamy spec/test. Czerwony test: `mobile/test/app/m10_spec_identity_test.dart`, „aktywacja demo zastępuje rejestrację”.
2. Akceptacja wzornika panelu (`/wzornik`) i aplikacji (`--dart-define=GALLERY=true`); wybór podkładu mapy w aplikacji.
3. Czy usunąć zdalne gałęzie `praca/mobile`, `praca/panel`, `praca/serwer` (w całości scalone).
4. Czy skrócić opóźnienie strony niekanonicznej w Nearby (ryzyko kolizji próśb).

### Podjęte w tej sesji

| Temat | Decyzja |
|---|---|
| D1 | `source_lock` w planiście; brak towaru we wskazanym magazynie → zlecenie nieprzydzielone z powodem |
| D2 | `feed`, `devices`, liczniki `stats` żyją tylko w pamięci (spec 05 §6) |
| D3–D5, zmiana roli | kod zostaje, spec doprecyzowana (stan = widok sztabu; min. 1 zdarzenie ponad `max_bytes`; seria prognozy 12 punktów albo pusta; obowiązuje pierwsze nadanie klucza) |
| Limit kontaktu bez zmian | ≤ 100 B przy nazwach do 2 znaków, ≤ 120 B z nazwami opisowymi; protokół bez zmian |
| Trasa kierowcy | ze źródła objazdów (`RerouteSource.route`), zmiana dopiero po decyzji kierowcy |
| APK | `permission_handler` 12.0.3 |
| Nearby | tylko szybsze ponawianie; mechanizm Nearby bez zmian |

## 7. Repozytorium i otoczenie

- `master` = `origin/master`. Lokalnych gałęzi i drzew roboczych agentów już nie ma.
- **Zespół wypycha do `master`** (w tej sesji dwa razy: `our input (IMPORTANT)/opis_projektu.md` — koncepcja systemu; `zenujace_fakty/` — materiały i zdjęcia do prezentacji). Przed pushem: `git fetch`, scalić (bez rebase), dopiero potem push. Materiałów zespołu nie czytano pod kątem zgodności z README i spec 11.
- Do ręcznego usunięcia: `.claude/worktrees/agent-a79d779bbb7e7b94f` (resztki skasowanego drzewa), ewentualnie `.claude/worktrees/vec_bak` i `dev.log` (starsze, nie z tej sesji).
- W chwili zapisu działał `sz-server` dla telefonów na `0.0.0.0:8080` z bazą w katalogu tymczasowym sesji (zniknie po sprzątaniu systemu). Baza zawiera role: SM-G990B = placówka Szpital Praski, pozostałe dwa telefony bez roli. Po utracie bazy telefony trzeba zresetować („Łączność” → „Reset urządzenia”) i nadać role od nowa.
- W systemie mogły zostać dwa procesy `emulator.exe` niewiadomego pochodzenia.

## 8. Uruchamianie

```
# serwer + panel (lokalnie)
cd server && cargo run -p sz-server -- --listen 127.0.0.1:8080 --db ../var/sztafeta.db --data ../data --web ../web/dist
# serwer dla telefonów w Wi-Fi: --listen 0.0.0.0:8080
# panel: http://localhost:8080/  (/spedytor, /topologia, /wzornik; ?mock=1 = dane wzorcowe)

# symulator: scenariusz pokazu w pętli / pomiar transferu
server/target/debug/sz-sim scenario demo --server http://localhost:8080 --pace demo --loop
server/target/debug/sz-sim measure --server http://localhost:8080 --data data

# APK i emulator
cd mobile && flutter build apk --debug
adb -s <id> install -r build/app/outputs/flutter-apk/app-debug.apk
emulator -avd Pixel_3a_API_34_extension_level_7_x86_64
```

Środowisko maszyny budowy: Flutter 3.35.6 / Dart 3.9.2, Rust 1.99, Node 22.16, Docker 29.9, Android SDK 34–36 (+37.0 nieużywana), AGP 8.9.1, Kotlin 2.1.0, Gradle 8.12, Java z Android Studio (`JAVA_HOME` = `…/Android Studio/jbr`, potrzebne dla `sdkmanager`).
