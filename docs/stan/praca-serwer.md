# Praca — serwer (maszyna 2: `server/`, `tests/e2e/`)

Gałąź: `praca/serwer` (z `origin/master` @ `1d2c5c0`). Wznowienie po przerwie: ten plik + `git log --oneline praca/serwer`.

## Stan wyjściowy (2026-12-05)

`cd server && cargo test --workspace --no-fail-fast` → **399 zielonych, 8 czerwonych, 12 pominiętych** (Rust 1.96.1, Windows). Czerwone: 4 w sz-sync (`brama.rs`, `magazyn.rs`), 4 w sz-domain (`autor_i_stan.rs`, `robustness.rs`) — dokładnie te z `STAN-PRAC.md` §5.

## Etapy

| Etap | Stan |
|---|---|
| 1. R2 sz-sync | **zrobione** (`0b80f05`, scalenie na `praca/serwer`) |
| 2. R3 sz-domain | **zrobione** (`48d87be`, scalenie `f4d5757`) |
| 3. R5 forecast.rs | **zrobione** (`981052a`, `deff7e1`) |
| 4. Recenzja R6+R7 z testami | w toku (4a: pisanie testów) |
| 5. E2E (G2) | czeka |

### Etap 1 — R2 sz-sync (naprawione)

- `emit` / `emit_with_ttl` z `KeyRevoked` czyszczą magazyn jak `ingest` (`node.rs`, wspólne `purge_if_revoked`).
- `Have::from_proto` i `union`: jedno sortowanie + scalenie, O(n log n) zamiast kwadratu (`ranges.rs`).
- `take_by_bytes` zwraca ≥ 1 zdarzenie, gdy jest co wysłać — koniec `more=true` bez paczki (`gateway.rs`).
- `purge_author_after` w SQLite poprawnie usuwa `seq ≥ 2^63` (zapis i odczyt bez zmian — stare bazy zgodne) (`store.rs`).
- `busy_timeout` 5000 ms przy `SqliteStore::open`.

Sprawdzone przeze mnie: `cargo test -p sz-sync` (w drzewie agenta) → wszystkie grupy `ok`, 0 failed (34+14+7+17+16+6 zielonych, 4 pominięte wcześniej).

### Etap 2 — R3 sz-domain (naprawione)

- Po przyjętym CANCEL późny postęp kierowcy (odebrano/dostarczono) jest ignorowany dla stanu i ewidencji; ponowne przyjęte ADD przywraca ważność (`derive.rs`).
- Sumy ilości nasycające (`saturating_add`) w rezerwacjach (`derive.rs`), problemie planisty (`problem.rs`), `picked_last_60min` i `open_needs_qty` (`access.rs`). Typy publiczne bez zmian.
- Ponowne nadanie klucza: projekcja bierze nadanie o najniższym `seq`, jak `sz_core::Trust::apply`.

Sprawdzone przeze mnie: `cargo test -p sz-domain` (w drzewie agenta) → 12 grup `ok`, 0 failed, bez ostrzeżeń.

### Etap 3 — R5 prognoza (naprawione)

- Seria placówki bez terminu wyczerpania jest pusta (wcześniej 12 zer = „wyczerpane”). Test `placowka_bez_terminu_nie_ma_serii_zer`.
- Planowane odbiory z ETA w przeszłości pomijane w krzywej, tempie i `last_eta`. Test `magazyn_odbiory_z_przeszlosci_nie_obnizaja_krzywej_ani_tempa`.
- Rezerwacje nie liczone dwa razy: `WarehouseInput` (typ wewnętrzny domeny, nie kontrakt) ma nowe pole `reserved_pickups` (pozycje planu `frozen`); krzywa obniżają tylko przyszłe niezarezerwowane odbiory, tempo liczy oba rodzaje w najbliższej godzinie (spec 04 §9). Testy `magazyn_rezerwacja_z_planu_nie_jest_odejmowana_drugi_raz`, `magazyn_rezerwacja_spoznionego_zlecenia_nie_chowa_przyszlej_potrzeby`.
- Obejście R7 siedziało w `forecast_with_travel` (`forecast.rs`), nie w `server/crates/server/` — zastąpione poprawką w źródle; `state.rs` bez zmian.
- Pierwsza wersja agenta zgadywała podział rezerwacji (regres wobec kleju) — odesłana i poprawiona na dokładną. Agent raz zawiesił się (watchdog), wznowiony bez utraty pracy.

Sprawdzone przeze mnie: `cargo test -p sz-domain -p sz-server --no-fail-fast` na `praca/serwer` → wszystkie grupy `ok`, 0 failed (forecast_spec 24/24).

### Po etapach 1–2

`cd server && cargo test --workspace --no-fail-fast` na `praca/serwer` → **407 zielonych, 0 czerwonych, 12 pominiętych**.

### Po etapie 3

`cd server && cargo test --workspace --no-fail-fast` → **411 zielonych, 0 czerwonych, 12 pominiętych**.

## Zmiany zachowania API (dla panelu i aplikacji)

1. **Synchronizacja, `Hello.max_bytes` mniejszy niż pierwsze zdarzenie do wysłania:** serwer wysyła to jedno zdarzenie ponad limit (wcześniej: pusta odpowiedź z `more=true`, klient pytał w nieskończoność). Dotyczy klienta Dart (M2/M5): musi przyjąć paczkę większą niż własny `max_bytes`. Spec 03 pkt 4 nie opisuje tego przypadku — patrz pytania.
2. **Stan zlecenia po przyjętym anulowaniu:** zostaje `Cancelled`; późne „odebrano/dostarczono” od tego kierowcy nie przestawia go na `Delivered` i nie wydaje towaru.
3. **Sumy w widokach** (rezerwacje, `open_needs_qty`, `picked_last_60min`) przy skrajnych ilościach zatrzymują się na `u32::MAX` zamiast paniki/zawinięcia.
5. **Prognozy (`/api/state` → `forecasts`, panel):** placówka bez terminu wyczerpania ma pustą `series` (wcześniej też pustą — dawało to obejście; teraz robi to źródło); krzywa magazynu z planowanymi odbiorami z przeszłości jest wyższa (nie odejmuje ich drugi raz); tempo i alerty bez zmian. Kształt DTO bez zmian.
4. **Rola przy podwójnym nadaniu tego samego klucza** = pierwsze nadanie (najniższy `seq`), spójnie z warstwą zaufania (wcześniej: ostatnie).

## Czerwone / otwarte

Brak czerwonych testów po etapach 1–2.

## Następny krok

Etap 4a: agent pisze testy serwera (sekcja 5 + spec 10 §2), potem 4b: inny agent naprawia potwierdzone + nazwa placówki w `feed`.

## Pytania do właściciela

0. Prognoza: spec 05 mówi „12 punktów” serii, ale dla placówki bez terminu wyczerpania seria jest pusta (brak „godzin do wyczerpania”). Zostawiam pustą (panel obsługuje `series ?? []`), chyba że wolisz inaczej.

1. Semantyka `max_bytes` (zmiana API nr 1): akceptujesz „zawsze co najmniej jedno zdarzenie, nawet ponad limit”? Jeśli tak — warto dopisać to zdanie do spec 03 pkt 4 (kontrakt — Twoja decyzja). Alternatywa: odrzucenie żądania / `more=false` (gubi zdarzenia).
