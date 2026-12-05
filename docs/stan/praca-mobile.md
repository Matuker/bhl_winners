# Praca nad `mobile/` — stan maszyny 1 (gałąź `praca/mobile`)

Plik przekazania orkiestratora. **Nowy agent zaczyna tutaj**, potem `git log --oneline -15`.
Zakres: wyłącznie `mobile/`. Kontraktów (proto, `mobile/lib/contracts/`, typy panelu) nie zmieniamy bez zgody właściciela. Zasady pracy: `docs/STAN-PRAC.md` §2 i polecenie właściciela (orkiestrator koordynuje, implementują subagenci Sonnet; paczki krytyczne M2, M3, M10 — recenzja + testy ze spec przez innego agenta; plan B tylko po pytaniu; push tylko `git push origin praca/mobile`).

## Stan na zamknięcie sesji (2026-12-05)

Sprawdzone przez orkiestratora na `praca/mobile` @ `90b8cbf`, w `mobile/`:
- `flutter analyze` → No issues found
- `flutter test` → **447 zielonych, 0 czerwonych**

| Etap | Stan | Commity |
|---|---|---|
| 1. M2: 2 czerwone testy | **gotowe, zrecenzowane, scalone**. 32 testy ze spec (`test/core/m2_spec_test.dart`) | `3a519ba`, scalenie `8d9fdd0` |
| 2. Próbne APK | **częściowo**: błąd Kotlin DSL naprawiony; budowanie pada na braku `platforms;android-37` — czeka na decyzję (pytanie 1) | `90b8cbf` |
| 3. M3 `LiveRepository` | **gotowe, zrecenzowane, scalone**. 65 testów ze spec (`test/domain/m3_spec_test.dart`) | `737daad`, scalenie `805e562` |
| 4. M10 silnik i start | **scalone, NIEZRECENZOWANE**. 21 testów w `test/app/` | `5dcf46c`, scalenie `d6cc4a0` |
| 5. M11 objazdy | nie rozpoczęte | — |
| 6. X2 klient Dart ↔ serwer | nie rozpoczęte | — |

## Następne kroki (kolejność)

1. **Recenzja M10** (paczka krytyczna): osobny agent Sonnet, testy ze spec 10 „M4 / M5 / M10” + recenzja `mobile/lib/app/`. Może iść równolegle z M11.
2. **M11** objazdy na urządzeniu: `mobile/lib/features/driver/reroute/`, `mobile/lib/domain/reroute.dart`; zaimplementować `RerouteSource` z `mobile/lib/domain/ports.dart` i podpiąć `repo.reroute = …` (setter działa także po subskrypcji ekranu). `DriverMapSurface` / `ResidentMapSurface` zastąpić `SztafetaMap`.
3. APK po decyzji o SDK 37: `cd mobile && flutter build apk --debug -t lib/main_nearby_probe.dart`; także kompilacja Kotlin z M4 (`MainActivity.kt`, kanał `pl.sztafeta/radio`) — nigdy nie skompilowana.
4. X2, jeśli starczy czasu.

## Co jest w kodzie — skrót dla następcy

**M2** (`lib/core/`): Hello/Done/Batch/HopReport bez pól o wartości domyślnej (jak prost); kontakt bez zmian ≤ 100 B. Wektor `sync_order.json` ma 2 zdarzenia niezgodne z tabelą ról (kind 40, 43) — test dopuszcza je jawnie.

**M3** (`lib/domain/`): świat jako czysta funkcja zbioru zdarzeń (`world.dart`, lustro Rust `derive`); strumienie emitują tylko przy zmianie; debounce adaptacyjny. Interfejsy w `ports.dart`: `SyncControl`, `PositionSource`, `DeviceKeySource`, `RerouteSource`, `ObstructionUnavailable`. `ObservableNode` z `NodeChange{local, cls, kind, author, seq}`.
Wydajność: pełne przeliczenie ok. 167 ms / 10 tys. zdarzeń (JIT, desktop; telefon wolniej); bez zmian stanu 1 ms. Niezrobione: przyrostowy replay (1–2 dni, wymaga API w core) albo izolat (ok. 1 dzień).

**M10** (`lib/app/`): `sync_engine.dart` (SyncControl, brama, okno natychmiastowe dla klasy 0/1, telemetria), `device_identity.dart` (aktywacja demo, `/v1/enroll`, KeyGrant/KeyRevoked, reset), `boot.dart` (`MOCK=true` → MockRepository), `position.dart` (symulacja ×20 + GPS z `geolocator`, bez prośby o uprawnienia, nietestowany), `beacon_emitter.dart`, `settings_store.dart`, `demo_scenario.dart` (stała tabela pojazd→przewoźnik). Ekran łączności: aktywne pola adresu serwera i sąsiada LAN.
Luki zgłoszone przez implementatora M10 (do recenzji / decyzji):
- telemetria (HopReport) zawsze dołączana — wyłączenie poza demo wymaga flagi w `core`;
- `SyncClient.serverHave` niepubliczne — silnik odtwarza je z odpowiedzi (po restarcie potwierdzenia liczone od pierwszego kontaktu);
- `Identity` nie ma przyczyny unieważnienia — „mówi dlaczego” po KeyRevoked wymaga zmiany kontraktu;
- `ActivationScreen` nie łapie wyjątków `requestEnrollment` (brak adresu / serwer niedostępny) — plik w `features/activation/`;
- rola po aktywacji demo pojawia się dopiero po dotarciu KeyGrant z serwera/meshu;
- w trybach normalny/oszczędny okno mesh łączy tylko z sąsiadem, który też ma otwarte okno;
- niezrobione: automatyczny tryb oszczędny przy baterii < 20 %, filtry GPS zależne od trybu; `relayedCount` liczy wszystkie wysłane zdarzenia.

**APK**: `permission_handler_android` 14.1.x zakłada AGP 9 (blok `kotlin { compilerOptions }` bez wtyczki Kotlin) — `mobile/android/build.gradle.kts` dokłada wtyczkę `org.jetbrains.kotlin.android` dla tego modułu. Wersje bez zmian: AGP 8.9.1, Kotlin 2.1.0, Gradle 8.12. Kolejny błąd: wtyczka kompiluje się z `compileSdk 37`, w SDK są tylko 30, 34, 35, 36; `sdkmanager` odrzucony przez uprawnienia.

## Środowisko tej maszyny (uwagi)

- `flutter pub get` zmienia `mobile/windows/flutter/generated_*`, a pełny `flutter test` nadpisuje PNG w `mobile/test/map/goldens/` — cofać (`git checkout -- …`), nie commitować.
- Git śledzi plik generowany `mobile/android/build/reports/problems/problems-report.html` — do usunięcia z indeksu i dopisania do `.gitignore`.
- Izolacja `worktree` narzędzia Agent nie działała na tej maszynie (różnica wielkości liter `c:` / `C:`); drzewa robocze zakładane ręcznie w `C:/Users/Master/DEV/sztafeta-wt/` (gałęzie `wp/m2`, `wp/m3`, `wp/apk`, `wp/m10` — wszystkie scalone; drzewa lokalne, do usunięcia).
- Hook `C:\Users\Master\.claude\hooks\git-commit-guard.js` dopuszcza commit/push w `BEST_hack` i `sztafeta-wt` (zgoda właściciela). Wpis do `autoMode.allow` w `settings.json` odrzucony przez klasyfikator — niewprowadzony.

## Pytania do właściciela (otwarte)

1. **APK**: (A) doinstalować `platforms;android-37` (~5 min, ~100 MB; ewentualnie `android.suppressUnsupportedCompileSdk=37`) — rekomendacja; (B) obniżyć `permission_handler` do 12.x (zmiana pubspec, utrata poprawek uprawnień Bluetooth Android 12+); (C) AGP 9 (niewspierane przez Flutter 3.35.6).
2. **Zmiana roli**: przy kilku `KeyGrant` dla jednego klucza obowiązuje pierwsze (najniższy `seq`, jak Dart `Trust`); spec 07 §6: „zmiana roli to nowe nadanie”. (A) zostaje; (B) najwyższy `seq` — zmiana `Trust` w core i uzgodnienie z serwerem.
3. **Zlecenie bez terminu** (`deadline_s = 0`) → `DateTime.utc(9999)` w widoku; rekomendacja: `deadline` nullable w kontrakcie `models.dart` (zmiana kontraktu).
4. **Spec synchronizacji** (kod = Rust): limit 16 KB dotyczy `Batch.data` czy całej ramki? `max_bytes` liczony przed kompresją, obcięcie ścisłe — potwierdzić.
5. Dla maszyny 2 (informacyjnie): Rust `derive.rs:564` — po przyjętym CANCEL późny postęp kierowcy wskrzesza zlecenie i wydaje towar (Dart poprawiony zgodnie ze spec); Rust derive przy kilku KeyGrant bierze ostatni, Dart Trust pierwszy; wektor `sync_order.json` zawiera zdarzenia niezgodne z tabelą ról (kind 40, 43).
