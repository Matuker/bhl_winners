# SZTAFETA — stan prac i przekazanie

Zapis stanu na **6.12.2026, ok. 01:20** (koniec drugiej sesji nocnej). Zastępuje wcześniejsze wersje tego pliku (poprzedni zapis z 00:30: `git show 6bb9c7e:docs/STAN-PRAC.md`). Specyfikacja: [`docs/spec/`](spec/README.md), plan fal: [`docs/spec/09-plan-implementacji.md`](spec/09-plan-implementacji.md), przegląd: [`docs/OVERVIEW.md`](OVERVIEW.md).

Pliki `docs/stan/praca-{mobile,panel,serwer}.md` to notatki trzech maszyn z popołudnia 5.12 — **nieaktualne**, zostawione jako historia. Nie kierować się nimi.

## 1. Jak wznowić

1. **Sprawdzić miejsce na dysku: `df -h /c`.** W tej sesji dysk C: zapełnił się do zera i zatrzymał wszystkich agentów (§4 „Dysk"). Przy mniej niż ok. 10 GB nie puszczać wielu agentów budujących.
2. `git fetch` i porównać z `origin` — lokalny `master` jest **30 commitów przed `origin/master`, niewypchnięty** (§7). Zespół pracuje też na gałęziach (`origin/ios-nearby` jest już scalona lokalnie).
3. Przeczytać §2 (zasady), §4 (odkrycia) i §5 (co dalej).
4. Działający `sz-server` (PID z `netstat -ano | grep ':8080 '`) blokuje przebudowę binarki serwera: ubić **po PID** przed `cargo test --workspace` albo pominąć paczkę `sz-server`.
5. Zestawy kontrolne z §3, potem praca wg §5.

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

## 3. Stan `master` (lokalny, `c6c9fbe` + commit tego dokumentu; niewypchnięty)

### Co doszło w tej sesji (wszystko scalone do `master`)

| Obszar | Zmiana |
|---|---|
| iOS (zespół) | gałąź `origin/ios-nearby` scalona: projekt iOS, Nearby przez bibliotekę Google, wspólny `NearbyTransport`; iOS nie był budowany na tej maszynie; współpraca iPhone ↔ Android niesprawdzona |
| Praca w tle | natywna usługa pierwszoplanowa `RelayService` (typ `connectedDevice`, częściowy wake lock, powiadomienie), start po bramce uprawnień; kończy się po zamknięciu aplikacji z listy ostatnich |
| Tryb oszczędny | `BatteryGovernor`: < 20 % bez ładowania → `saver`, powrót przy ≥ 25 % albo ładowaniu; tylko z trybu `normal` (demo nietykane) |
| Drobne w aplikacji | zły typ `server_ms` = nieudany kontakt; reset urządzenia czyści potwierdzenia; `settingsProblem` w „Łączności"; segmenty wiarygodności na znaczniku utrudnienia |
| Panel | biblioteka `web/src/ui/`: Modal, Field, TextInput, Select, Switch (+ wzornik); `State.announcements` i lista „Wysłane" w oknie komunikatu |
| Kontenery | E2E 14/14 ze sprawdzeniem restartu (skrypt `scripts/test.*`, osobny projekt compose, port 18080); port serwera przez `SZ_PORT` |
| **Kontrakt** | `SiteStatusSet.free_places` (`optional uint32`), `WhyCode.AFTER_EXPIRY`; w modelach: `SiteVM.freePlaces`, `NeedVM.eta`/`etaAsOf`, `setMyStatus(..., {freePlaces})`, `Site.status.free_places` w `types.ts`. Wektory i słownik kompresji **nie były regenerowane** (pole opcjonalne, nieobecne w wektorach; w JSON-ie ładunku pomijane, gdy nieustawione — Rust i Dart) |
| Luka: wolne miejsca | serwer (`POST /api/sites/{id}/status` z `free_places`, `State`), panel (pole w „Status punktu", etykieta znacznika), aplikacja (kontrolka −/+ u placówki dla schronienia i szpitala, liczba u mieszkańca) |
| Luka: „nie odpowiedział" | planista rozróżnia odmowę od wygaśnięcia oferty (`expired_carriers` → `WhyKind::AfterExpiry`); łatka `offers::fix_expired_why` usunięta; szablon w Rust i Dart identyczny |
| Luka: godzina dostawy | `mobile/lib/domain/eta.dart`: telefon placówki liczy ją z grafu (pozycja pojazdu → magazyn → placówka, 300 s na odbiór/rozładunek jak planista), z pamięcią podręczną; ekran „Moje potrzeby": „Dostawa ok. HH:mm" |
| Luka: szacowana pozycja | panel (`web/src/map/estimate.ts`): przy kontakcie starszym niż 5 min znacznik „szacunek" na trasie, okrąg niepewności, zdanie we flocie spedytora; bez zmian w serwerze |
| Luka: animacja strefy | strona `/strefa` — **pierwsza, uproszczona wersja**; druga wersja zlecona i przerwana przed napisaniem kodu (§5 pkt 1) |

### Sprawdzone przez orkiestratora na scalonym `master`

| Obszar | Komenda | Wynik |
|---|---|---|
| Aplikacja | `cd mobile && flutter analyze && flutter test` | analiza czysta; 637 zielonych, 8 pominiętych, **1 czerwony świadomie** (§6 pkt 1) |
| Panel | `cd web && npm test && npm run build` | 168 zielonych + 16 integracyjnych pomijanych; budowanie i `check-mocks` zielone |
| Serwer | `cd server && cargo test --workspace --exclude sz-server --no-fail-fast` | 408 zielonych, 0 czerwonych, 10 pominiętych |
| Serwer, paczka `sz-server` | — | **nie powtórzono na scalonym `master`** (działający serwer blokuje binarkę); agent miał całość zieloną w swoim drzewie przed scaleniem i przed poprawką `json.rs` |
| Kontenery (agent) | `test-rust`, `test-web`, E2E | 455 / 165+16 / 14 z 14 — sprzed zmiany kontraktu i luk |
| APK | `flutter build apk --debug` | zbudowane **przed** zmianą kontraktu i lukami (`dist/sztafeta-debug.apk`, stan z gałęzi integracyjnej + iOS); po lukach nie przebudowano |
| Emulator (Android 14) | APK jw. | usługa w tle startuje, jest pierwszoplanowa (typ `connectedDevice`), trzyma wake lock; przy zgaszonym ekranie proces pozostaje aktywny i niezamrożony; brak wyjątków |

### Niesprawdzone

- **Na urządzeniach nic z tej sesji:** nowe APK nie było wgrywane na telefony; usługa w tle na Androidzie 16/17 i MIUI; zamknięcie aplikacji z listy ostatnich; okno zgody na powiadomienia; tryb oszczędny przy niskiej baterii.
- **Nowe ekrany nieoglądane:** kontrolka „Wolne miejsca", „Dostawa ok. HH:mm", lista „Wysłane", pole w „Status punktu", nowe komponenty we wzorniku, szacowana pozycja na mapie sztabu (zrzut mapy WebGL przez rozszerzenie wisi). Oglądana była tylko pierwsza wersja `/strefa`.
- **Na żywo na serwerze:** ustawienie `free_places` przez API i wygaśnięcie oferty z tekstem „nie odpowiedział w terminie" (pokryte testami, bez próby ręcznej).
- **Wydajność:** agent zmierzył `refresh()` 85 ms przy 10 000 zdarzeń (wartość wyjściowa ok. 65 ms) — jeden przebieg na obciążonej maszynie, bez porównania z czystym `master`.
- **Kontenery:** `test-mobile`, `apk`, profil `demo`, `scripts/demo.*` (poprawione, nieuruchomione), `scripts/test.ps1` (nieuruchomiony); wszystko po zmianie kontraktu.
- Z poprzedniej sesji nadal: zmiana ponawiania Nearby na telefonach, pełna ścieżka zlecenia na telefonach, widok magazyniera, LAN w prawdziwej sieci, widoki panelu na prawdziwym serwerze w 1920×1080.

## 4. Odkrycia

### Z pierwszej sesji nocnej (5.12 wieczór – 6.12 00:30): kod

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

### Z drugiej sesji nocnej (6.12, 00:30–01:20)

**Zgodność z wizją zespołu** (`our input (IMPORTANT)/opis_projektu.md`): główna ścieżka spełniona; pięć luk właściciel kazał zamknąć (§3). Świadomie bez zmian: brak celowania geograficznego (komunikaty ok. 100 B trafiają do wszystkich, najważniejsze najpierw — temat na slajd „skalowanie") oraz rola firm (firma akceptuje ofertę, pojazd wskazuje planista — spec 01 §3). Demo to centrum Warszawy, a wizja mówi o utracie zasięgu na trasie — do pokrycia narracją.

**Materiały zespołu** (`zenujace_fakty/`): w wizji jest błąd — zapora pękła w **Stroniu Śląskim** (15.09.2024), nie w „Ząbkach Zdroju". Slajd otwarcia w spec 11 nie ma pokrycia w materiałach („w kilka sekund znika prąd", „zalane mosty"); mocniejsze fakty ze źródłami: informacja o zaporze nie dotarła do RCB ani mieszkańców (NIK, tylko z relacji mediów), Portoryko 2017: 95,2 % stacji bazowych nie działało i ≥ 10 000 kontenerów stało w porcie, Hiszpania 2025: ratownictwo bez planu na blackout. Bez źródła: „13,5 mln użytkowników mObywatela". Niespójne liczby w naszej dokumentacji: kontakt bez zmian 118 B (README) / ok. 80 B (OVERVIEW) / 65–120 B (spec 11); zgłoszenie 103 B albo 105 B. README twierdzi, że próby Nearby nie było (była) i nie ma zrzutu ekranu, składu zespołu ani linku do APK.

**Dysk.** C: (402 GB) zapełnił się do 0 MB przy sześciu równoległych agentach: stanęli na ENOSPC, Docker Desktop przestał wstawać (błąd 500), nie dało się nawet odczytać wyników komend. Pomiar: dysk wirtualny Dockera `docker_data.vhdx` **87 GB**, `~/.gradle` 8 GB, `server/target` 6 GB, emulator 5,6 GB; drzewo agenta budującego serwer 2,6–4,3 GB, budującego APK ok. 2,3 GB. Dobił go obraz Fluttera pobierany do Dockera. Wnioski: sprawdzać `df` przed rozdaniem pracy; scalone drzewa usuwać od razu; Rust budować z `CARGO_PROFILE_DEV_DEBUG=0`; agentom panelu wystarcza dowiązanie do głównego `web/node_modules`; bezpośrednie kasowanie katalogów (`rm -rf`, `rmdir /s`) jest blokowane — działają `git worktree remove --force`, `cargo clean`, `flutter clean` (git nie usuwa drzew ze zbyt długimi ścieżkami w `mobile/build` — najpierw `flutter clean`).

**Kod i proces.**
1. Zmiana kontraktu wymaga pełnego `flutter test`, nie tylko analizy: pomocnik wektorów (`mobile/test/core/m1_vectors.dart`) i `messageToMap` (`mobile/lib/core/codec.dart`) zakładały, że każde pole jest w wektorze — po dodaniu pola opcjonalnego dwa testy wektorów były czerwone do poprawki.
2. Agent wznowiony po awarii może nie mieć w kontekście pierwotnego zlecenia (animacja strefy powstała tylko z §7 wizji) — przy wznawianiu powtarzać pełne wymagania.
3. Gałąź agenta bez commitów wygląda dla `git branch --merged` jak scalona, choć drzewo ma niezacommitowaną pracę — przed usunięciem drzewa sprawdzać `git status` w nim.
4. Emulator zachowuje stan między sesjami (ma rolę „Kierowca K3 (emulator)" nadaną w poprzedniej sesji).

## 5. Co dalej (kolejność proponowana)

1. **Animacja `/strefa`, druga wersja.** Obecna (pętla 32 s, przechodzień + samochód) jest za prosta. Do zrobienia w `web/src/views/zone/` (stan sceny jako czysta funkcja czasu — `scene.ts`, skrypt `web/scripts/check-scene.mjs`): kierunek wg wizji §5 (sztab → wytyczne do kierowcy → odpowiedź wraca), drogi, znacznik „ostatni kontakt 14:02" i wyszarzony „szacunek" z rosnącym okręgiem, 4–5 uczestników w ciągłym ruchu, pakiet przypięty do niosącego i przekazywany tylko przy faktycznym minięciu, podpis zsynchronizowany ze zdarzeniami, wskaźnik 6 etapów, sterowanie (pauza, od początku, poprzedni/następny etap, spacja i strzałki), `prefers-reduced-motion`, kadr 16:9 czytelny z kilku metrów.
2. **Testy po oddaniu** (inny agent niż implementator) dla funkcji z tej sesji: `eta.dart`, kontrolka wolnych miejsc (moment wysłania), `BatteryGovernor`, `estimate.ts`, `free_places` w poleceniu serwera i `State`, `AfterExpiry` w planiście, nowe komponenty UI, lista „Wysłane". Dodać wektor `site_status` z `free_places` (regeneracja wektorów po stronie Rust + zgodność Dart).
3. **Pełna weryfikacja serwera** na scalonym `master`: ubić serwer na 8080 po PID, `cargo test --workspace --no-fail-fast`, `tests/e2e/run.sh`; próba na żywo `free_places` i wygaśnięcia oferty.
4. **Nowe APK i telefony:** przebudować (`flutter build apk --debug`), wgrać na trzy telefony; łańcuch trzech z telefonem w kieszeni przy zgaszonym ekranie (czy usługa w tle pomaga; na Xiaomi może być potrzebne wyłączenie oszczędzania baterii dla aplikacji); pełna ścieżka zlecenia z rolami z panelu (bramka G3). Przed zmianami w kodzie odczytać `adb logcat -s flutter:V`, linie `[nearby]`.
5. **Obejrzeć nowe ekrany** w emulatorze i przeglądarce (lista w §3 „Niesprawdzone"); zmierzyć `[PERF]` na czystej maszynie.
6. **Dokumentacja i prezentacja:** ujednolicić liczby bajtów (README / OVERVIEW / spec 11) na podstawie pomiaru, odświeżyć README (testy, próba Nearby, adres `/strefa`, zrzut ekranu, skład zespołu, link do APK); nowy slajd otwarcia wg materiałów zespołu — po akceptacji właściciela.
7. **Kontenery:** po zwolnieniu miejsca w Dockerze — `test-mobile`, `apk`, profil `demo` (`SZ_PORT=18081`), `scripts/test.ps1`.
8. **Drobne (z poprzedniej listy, nadal otwarte):** nazwy mostów w propozycji objazdu; test automatyczny wyboru bramki w `main.dart`; auto-`saver` zapisuje się w ustawieniach (po ubiciu aplikacji przy niskiej baterii zostaje do ręcznej zmiany); kontrolka wolnych miejsc nie pozwala wrócić do „nie podano"; w `AnnounceDialog` treść pojawia się chwilowo dwa razy (potwierdzenie + lista); szacunek pozycji nie modeluje postojów; `eta.dart` upraszcza kolejność przystanków przy kilku zleceniach w kolejce.

## 6. Decyzje

### Czekają na właściciela

1. **Aktywacja demo bez serwera:** czy ma nadawać rolę telefonowi, który nie widzi serwera ani sąsiadów (lokalny `KeyGrant` kluczem sztabu z frazy), czy zostaje jak jest i zmieniamy spec/test. Czerwony test: `mobile/test/app/m10_spec_identity_test.dart`, „aktywacja demo zastępuje rejestrację".
2. Akceptacja wzornika panelu (`/wzornik`, z nowymi polami formularza) i aplikacji (`--dart-define=GALLERY=true`); wybór podkładu mapy w aplikacji.
3. **Wypchnięcie `master` na `origin`** (30 commitów) — w tej sesji właściciel zlecił tylko scalenie do `master`.
4. **Docker:** zwolnienie miejsca (dysk wirtualny 87 GB zawiera też zasoby spoza repo; po usunięciu obrazów trzeba go skompaktować w Docker Desktop) i ponowne uruchomienie Docker Desktop.
5. Nowy tekst slajdu otwarcia i skład zespołu do README.
6. Usunięcie scalonych drzew roboczych z tej sesji (§7) oraz zdalnych gałęzi `praca/mobile`, `praca/panel`, `praca/serwer`.
7. Czy skrócić opóźnienie strony niekanonicznej w Nearby (ryzyko kolizji próśb).

### Podjęte

| Temat | Decyzja |
|---|---|
| Luki względem wizji (6.12) | robimy pięć: godzina dostawy u placówki, szacowana pozycja kierowcy, animacja strefy, liczba wolnych miejsc, „nie odpowiedział"; zgoda na jedną zmianę protokołu |
| Scalanie (6.12) | całość do `master` na polecenie właściciela; push osobno |
| Godzina dostawy | liczona na telefonie z grafu, nie przesyłana |
| Szacowana pozycja | liczona w panelu z trasy i planu; prędkość z planu obcięta do 10–80 km/h, bez planu 30 km/h; brak szacunku > 1 km od trasy |
| D1 | `source_lock` w planiście; brak towaru we wskazanym magazynie → zlecenie nieprzydzielone z powodem |
| D2 | `feed`, `devices`, liczniki `stats` żyją tylko w pamięci (spec 05 §6) |
| D3–D5, zmiana roli | kod zostaje, spec doprecyzowana |
| Limit kontaktu bez zmian | ≤ 100 B przy nazwach do 2 znaków, ≤ 120 B z nazwami opisowymi |
| Trasa kierowcy | ze źródła objazdów (`RerouteSource.route`), zmiana dopiero po decyzji kierowcy |
| APK | `permission_handler` 12.0.3; bez nowych wtyczek (usługa w tle i bateria natywnie przez kanał `pl.sztafeta/radio`) |
| Nearby | tylko szybsze ponawianie; mechanizm bez zmian |

## 7. Repozytorium i otoczenie

- **`master` lokalny jest 30 commitów przed `origin/master` i nie został wypchnięty.** Przed pushem: `git fetch`, scalić (bez rebase), dopiero potem push — na polecenie właściciela.
- Gałąź `integracja/2026-12-06` jest w całości w `master` (do usunięcia).
- **Drzewa robocze agentów w `.claude/worktrees/` — wszystkie scalone, bez niezacommitowanej pracy** (sprawdzone 6.12 01:15; poza plikami generowanymi): `agent-aec2270d4e4d5ee44` (serwer + panel, z katalogiem budowania), `agent-a5ec934591ba92d75`, `agent-a83149088e0ec12b2`, `agent-a84cea750bd7c8bee`, `agent-a603b60a3ad146286` (animacja; ma dowiązanie `web/node_modules` → główny katalog — usunąć przez `rmdir web\node_modules`, nie ruszając celu), `agent-aaf68c628aaa39f51`. Razem ok. 2,5 GB. Usunięcie wymaga zgody właściciela (zgodę z 6.12 dostało konkretne pięć drzew z pierwszej tury).
- Resztki do ręcznego usunięcia: `.claude/worktrees/agent-abf9ec6ac4ede62b2` (29 MB źródeł; git już go nie zna), `agent-a79d779bbb7e7b94f`, `vec_bak`, `dev.log`, `tmp_ins.txt` (pochodzenie nieustalone).
- **Dysk C:** 8,4 GB wolnego w chwili zapisu.
- **Docker Desktop nie działa** (błąd 500 po zapełnieniu dysku); nie próbowano go uruchamiać.
- Natywny `sz-server` dla telefonów nadal działa na `0.0.0.0:8080` (PID 30756 w chwili zapisu) — **stara binarka sprzed tej sesji**: nie zna `announcements` ani `free_places`, więc nowy panel z `web/dist` może się z nią rozjechać (okno komunikatu). Baza w katalogu tymczasowym poprzedniej sesji; role: SM-G990B = placówka Szpital Praski. Po przebudowie serwera uruchomić go na nowo.
- `dist/sztafeta-debug.apk` — sprzed luk (z usługą w tle i iOS-owymi zmianami wspólnego kodu); `dist/sztafeta-nearby-probe-debug.apk` — aplikacja próbna.
- Emulator zamknięty; serwer podglądu panelu (port 5190) zatrzymany.
- Zespół wypycha do `master` i na gałęzie (`our input (IMPORTANT)/`, `zenujace_fakty/`, `ios-nearby`).

## 8. Uruchamianie

```
# serwer + panel (lokalnie)
cd server && cargo run -p sz-server -- --listen 127.0.0.1:8080 --db ../var/sztafeta.db --data ../data --web ../web/dist
# serwer dla telefonów w Wi-Fi: --listen 0.0.0.0:8080
# panel: http://localhost:8080/  (/spedytor, /topologia, /strefa, /wzornik; ?mock=1 = dane wzorcowe)

# symulator: scenariusz pokazu w pętli / pomiar transferu
server/target/debug/sz-sim scenario demo --server http://localhost:8080 --pace demo --loop
server/target/debug/sz-sim measure --server http://localhost:8080 --data data

# APK i emulator
cd mobile && flutter build apk --debug
adb -s <id> install -r build/app/outputs/flutter-apk/app-debug.apk
emulator -avd Pixel_3a_API_34_extension_level_7_x86_64
```

Środowisko maszyny budowy: Flutter 3.35.6 / Dart 3.9.2, Rust 1.99, Node 22.16, Docker 29.9, Android SDK 34–36 (+37.0 nieużywana), AGP 8.9.1, Kotlin 2.1.0, Gradle 8.12, Java z Android Studio (`JAVA_HOME` = `…/Android Studio/jbr`, potrzebne dla `sdkmanager`).
