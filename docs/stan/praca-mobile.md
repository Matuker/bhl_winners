# Praca nad `mobile/` — stan maszyny 1 (gałąź `praca/mobile`)

Plik przekazania orkiestratora tej maszyny. Po przerwie: przeczytać ten plik i `git log --oneline -15`.
Zakres maszyny: wyłącznie `mobile/`. Kontraktów (proto, `mobile/lib/contracts/`, typy panelu) nie zmieniamy bez zgody właściciela.

## Stan wyjściowy (2026-12-05, gałąź z `origin/master` @ 1d2c5c0)

Sprawdzone przez orkiestratora:

| Komenda (w `mobile/`) | Wynik |
|---|---|
| `flutter analyze` | No issues found |
| `flutter test` | 263 zielone, 2 czerwone (`test/core/m2_real_test.dart`) |
| `flutter test test/core/m2_compress_test.dart` | 4 warianty `DEFLATE_DICT` z wektora Rust **nie są pominięte** i przechodzą (wektor ma `dict_format: zlib`) |

Czerwone na starcie:
1. „kontakt bez zmian: Hello + Done, łącznie ≤ 100 B” — jest 106 B.
2. „podpisy weryfikuje Trust sync_order.json” — oczekiwane `Reject.expired`, jest `Reject.unknownAuthor`.

Uwagi środowiskowe:
- `flutter pub get` za każdym razem zmienia `mobile/windows/flutter/generated_*` — cofać, nie commitować.
- Pełny `flutter test` nadpisuje PNG w `mobile/test/map/goldens/` — cofać, nie commitować.
- Izolacja `worktree` narzędzia Agent odmawia działania na tej maszynie (różnica wielkości liter `c:` / `C:` w ścieżce). Drzewa robocze zakładam ręcznie w `C:/Users/Master/DEV/sztafeta-wt/<paczka>` na gałęziach `wp/<paczka>`.

## Etapy

| Etap | Stan | Sprawdzenie orkiestratora |
|---|---|---|
| 1. M2: 2 czerwone testy | **gotowe** po recenzji (32 testy ze spec w `test/core/m2_spec_test.dart`, poprawki `HopReport`, atrapa serwera jak `gateway.rs`); **niezacommitowane** w `sztafeta-wt/m2` | w drzewie `m2`: `flutter analyze` czyste, `flutter test` 297 zielonych, 0 czerwonych |
| 2. Próbne APK (błąd Kotlin DSL) | **wstrzymane — pytanie do właściciela** | — |
| 3. M3 `LiveRepository` | **gotowe** po recenzji (65 testów ze spec w `test/domain/m3_spec_test.dart`, 11 poprawek); **niezacommitowane** w `sztafeta-wt/m3` | w drzewie `m3`: `flutter test test/domain/` 129/129; **M2+M3 razem** w `sztafeta-wt/int`: `flutter analyze` czyste, `flutter test` 426 zielonych, 0 czerwonych |
| 4. M10 silnik i start aplikacji | w toku (agent, `sztafeta-wt/int` — na bazie M2+M3) | — |
| 5. M11 objazdy | czeka | — |
| 6. X2 klient Dart ↔ serwer | jeśli starczy czasu | — |

### M2 — przyczyny (raport implementatora, diff przejrzany)
1. 106 B: Dart zapisywał pola o wartości domyślnej (Hello `max_bytes=0`, pusty `known_peer_hash`; Done `sent=0`; Batch `codec RAW`, `dict=0`), prost w Rust ich nie zapisuje. Poprawka: `buildHello` w `session.dart`, pomijanie zer w `Done` i `Batch` (`compress.dart`, `sync_client.dart`).
2. `unknownAuthor`: test budował `Trust` tylko z kluczem sztabu. Po dodaniu nadań demo wektor `sync_order.json` zawiera 2 zdarzenia niezgodne z tabelą ról (kind 40 StockSet magazyniera dla punktu 10, kind 43 VehicleAvail od sztabu) — wektor służy kolejności, nie autoryzacji. Test dopuszcza dokładnie te 2 `unauthorized` + 1 `expired`.

### APK — stan
Przyczyna: `permission_handler_android` 14.1.1 jest pisany pod AGP 9 (blok `kotlin { compilerOptions }` bez wtyczki Kotlin). Poprawka w `sztafeta-wt/apk` (niezacommitowana): `mobile/android/build.gradle.kts` stosuje wtyczkę `org.jetbrains.kotlin.android` dla tego modułu. Następny błąd: brak `platforms;android-37` w Android SDK (są 30, 34, 35, 36); instalacja przez `sdkmanager` odrzucona przez uprawnienia.
Git śledzi plik generowany `mobile/android/build/reports/problems/problems-report.html` — do usunięcia z indeksu i dopisania do `.gitignore`.

### M3 — interfejsy dla M10/M11 (`mobile/lib/domain/ports.dart`)
- `SyncControl` (M10): `Stream<SyncStatus> status` (broadcast), `setSyncMode`, `setServerCut`, `injectFake`, `setDriveSimulation`, `setServerAddress`, `addManualLanPeer`, `DateTime? serverAckAt(author, seq)`.
- `RerouteSource` (M11): `Stream<RerouteVM?> proposal`, `answer(bool)`; pole ustawiane `repo.reroute = …`.
- `PositionSource`, `DeviceKeySource`; routing M6 przez `RoadGraph` (parametr `graph`).
- `Node` nie powiadamia o zmianach: M3 dodało `ObservableNode` (podklasa) albo odpytuje skrót `Have` co 1 s. Czystsze: strumień `Node.changes` w `lib/core/` (mała zmiana) — do rozważenia przy M10.
- Rozbieżność do przekazania: przy kilku `KeyGrant` dla jednego klucza Dart `Trust` bierze najniższy `seq`, Rust derive ostatni.

## Następny krok

Po decyzji o commitach: zacommitować M2 (pliki z `sztafeta-wt/m2`) i M3 (`mobile/lib/domain/`, `mobile/test/domain/` z `sztafeta-wt/m3`) osobnymi commitami, scalić do `praca/mobile`, wypchnąć. M10 w `sztafeta-wt/int` — jego pliki: `mobile/lib/app/`, `mobile/lib/main.dart`, `connectivity_screen.dart`, `android/app/src/main/kotlin/`, `mobile/test/app/`. Wydajność M3: pełne przeliczenie ok. 167 ms / 10 tys. zdarzeń (JIT); przyrostowy replay 1–2 dni, izolat ok. 1 dzień — nie robione.

## Pytania do właściciela

1. Hook `C:\Users\Master\.claude\hooks\git-commit-guard.js` blokuje `git commit` poza `dev/mini/logs-analyzer/agent-kb`. Odblokować `BEST_hack` i `sztafeta-wt`, czy pracować bez commitów?
2. APK: (A) doinstalować `platforms;android-37` (~5 min) — rekomendacja; (B) obniżyć `permission_handler` do 12.x (zmiana pubspec, utrata poprawek Bluetooth Android 12+); (C) AGP 9 (niewspierane przez Flutter 3.35.6).
3. Recenzja M2 — niejednoznaczności spec (kod = Rust, nic nie zmieniam bez decyzji): (a) limit 16 KB dotyczy `Batch.data` (obecnie, jak Rust) czy całej zserializowanej ramki? (b) `max_bytes` liczony jako rozmiar zdarzeń przed kompresją, obcięcie ścisłe (jak Rust) — potwierdzić.
4. M3 — zmiana roli: przy kilku `KeyGrant` dla jednego klucza obowiązuje pierwsze (najniższy `seq`, jak Dart `Trust`); spec 07 §6 mówi „zmiana roli to nowe nadanie”. (A) zostaje — zmiana roli tylko przez nowy klucz lub unieważnienie; (B) najwyższy `seq` — zmiana `Trust` w core i zgodność z serwerem.
5. M3 — zlecenie bez terminu (`deadline_s = 0`) ma w widoku `DateTime.utc(9999)`; UI odliczy ~7970 lat. Rekomendacja recenzenta: `deadline` nullable w kontrakcie `models.dart` (zmiana kontraktu — wymaga zgody).
6. Dla maszyny 2: Rust `derive.rs:564` — po przyjętym CANCEL późny postęp kierowcy wskrzesza zlecenie i wydaje towar (Dart poprawiany zgodnie ze spec).
7. Dla maszyny 2: wektor `testdata/vectors/sync_order.json` zawiera zdarzenia niezgodne z tabelą ról (kind 40, 43) — informacyjnie.
