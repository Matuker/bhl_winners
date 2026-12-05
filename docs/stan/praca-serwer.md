# Praca — serwer (maszyna 2: `server/`, `tests/e2e/`)

Gałąź: `praca/serwer` (z `origin/master` @ `1d2c5c0`). Wznowienie po przerwie: ten plik + `git log --oneline praca/serwer`.

## Stan wyjściowy (2026-12-05)

`cd server && cargo test --workspace --no-fail-fast` → **399 zielonych, 8 czerwonych, 12 pominiętych** (Rust 1.96.1, Windows). Czerwone: 4 w sz-sync (`brama.rs`, `magazyn.rs`), 4 w sz-domain (`autor_i_stan.rs`, `robustness.rs`) — dokładnie te z `STAN-PRAC.md` §5.

## Etapy

| Etap | Stan |
|---|---|
| 1. R2 sz-sync | **zrobione** (`0b80f05`, scalenie na `praca/serwer`) |
| 2. R3 sz-domain | **zrobione** (`48d87be`, scalenie `f4d5757`) |
| 3. R5 forecast.rs | w toku |
| 4. Recenzja R6+R7 z testami | czeka |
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

### Po etapach 1–2

`cd server && cargo test --workspace --no-fail-fast` na `praca/serwer` → **407 zielonych, 0 czerwonych, 12 pominiętych**.

## Zmiany zachowania API (dla panelu i aplikacji)

1. **Synchronizacja, `Hello.max_bytes` mniejszy niż pierwsze zdarzenie do wysłania:** serwer wysyła to jedno zdarzenie ponad limit (wcześniej: pusta odpowiedź z `more=true`, klient pytał w nieskończoność). Dotyczy klienta Dart (M2/M5): musi przyjąć paczkę większą niż własny `max_bytes`. Spec 03 pkt 4 nie opisuje tego przypadku — patrz pytania.
2. **Stan zlecenia po przyjętym anulowaniu:** zostaje `Cancelled`; późne „odebrano/dostarczono” od tego kierowcy nie przestawia go na `Delivered` i nie wydaje towaru.
3. **Sumy w widokach** (rezerwacje, `open_needs_qty`, `picked_last_60min`) przy skrajnych ilościach zatrzymują się na `u32::MAX` zamiast paniki/zawinięcia.
4. **Rola przy podwójnym nadaniu tego samego klucza** = pierwsze nadanie (najniższy `seq`), spójnie z warstwą zaufania (wcześniej: ostatnie).

## Czerwone / otwarte

Brak czerwonych testów po etapach 1–2.

## Następny krok

Etap 3 (forecast.rs) — agent w toku; potem etap 4 (recenzja R6+R7 z testami).

## Pytania do właściciela

1. Semantyka `max_bytes` (zmiana API nr 1): akceptujesz „zawsze co najmniej jedno zdarzenie, nawet ponad limit”? Jeśli tak — warto dopisać to zdanie do spec 03 pkt 4 (kontrakt — Twoja decyzja). Alternatywa: odrzucenie żądania / `more=false` (gubi zdarzenia).
