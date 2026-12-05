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
| 4. Recenzja R6+R7 z testami | 4a zrobione (`106eb1b`); 4b zrobione (`a622e93`); 2 usterki czekają na decyzję D1, D2 |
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

### Etap 4a — testy recenzenta sz-server

Nowy agent (nie autor R6/R7 ani poprawek) napisał testy ze spec: `server/crates/server/tests/{common/mod.rs, oferty.rs, panel_api.rs, sync_restart.rs, ws_i_trasy.rs}` (commit `106eb1b`, scalenie `0052f32`). Kod produkcyjny bez zmian.

Sprawdzone przeze mnie: `cargo test -p sz-server --no-fail-fast` (w drzewie agenta) → **39 zielonych, 7 czerwonych, 2 pominięte** (pominięte to stare `#[ignore]` w `sciezka.rs`). Testy wygaśnięcia oferty trwają ok. 50 s (czas demo oferty krytycznej 45 s).

Czerwone (potwierdzone usterki):

| Test | Usterka | Gdzie | Kto |
|---|---|---|---|
| `zatwierdzenie_nieaktualnej_pozycji_nie_wystawia_oferty_niedostepnemu_pojazdowi` | zatwierdzenie bierze pozycję ze starego planu, nie sprawdza dostępności pojazdu | `offers.rs` 91–149 | 4b naprawione |
| `proposal_position_odpowiada_kolejnosci_z_planu_a_nie_akceptacji` | `Proposal.position` = kolejność akceptacji, nie miejsce z planu | `offers.rs:238` | 4b naprawione |
| `skrajne_wspolrzedne_utrudnienia_nie_przewracaja_serwera` | `POST /api/obstructions` z lat/lon ±1e300 → panika → 503 | `commands.rs:450` → `routing/src/lib.rs:387` | 4b naprawione |
| `stock_sources_dla_firmy_to_403_bo_stany_magazynow_sa_poufne` | brak `hq(&req)?` — firma widzi stany magazynów | `commands.rs:272` | 4b naprawione |
| `wpis_w_feed_o_zleceniu_ma_nazwe_placowki_a_nie_numer_punktu` | „do punktu 4” zamiast nazwy placówki | `commands.rs:224` | 4b naprawione |
| `zlecenie_z_from_site_ma_w_podpowiedzi_planu_wskazany_magazyn` | planista ignoruje wybrany magazyn | `domain/src/problem.rs` 128–160, `offers.rs` 136–139 | **decyzja D1** |
| `restart_zachowuje_kanal_zdarzen_feed` | `feed` tylko w pamięci, po restarcie pusty | `state.rs` (`Core.feed`) | **decyzja D2** |

Niepotwierdzone podejrzenia (testy zielone): niespójność stanu po panice polecenia (jedyna wywołana panika — skrajne współrzędne — następuje przed emisją zdarzeń; ok. 45 błędnych poleceń daje 4xx bez zmiany stanu); zatwierdzenie po wyzerowaniu magazynu jest odrzucane (409); dwie pozycje na ten sam towar rezerwują raz. Cała lista spec 10 §2 R6/R7 zielona: idempotencja `/v1/sync`, restart, wygaśnięcie oferty + wykluczenie przewoźnika, licznik oferty po restarcie, odmowa → nowa oferta ≤ 3 s, 403 dla cudzej firmy, podwójne zatwierdzenie, blokada zmienia trasy i `stock/sources`, zakres „serwer” nie wychodzi z `/v1/sync`, WebSocket ≤ 1 s, `enroll` → `grant` → `reject`.

**Uwaga:** `praca/serwer` od `0052f32` zawiera te testy, więc do zakończenia 4b `cargo test -p sz-server` ma 7 czerwonych (świadomie — wypchnięte na prośbę właściciela, by opis decyzji był w repo).

### Etap 4b — naprawy sz-server

Agent (inny niż autor testów i R6/R7), commit `a622e93`, scalony na `praca/serwer`: `vehicle_unavailable` w `approve_key` (`offers.rs:80`), `route_position` dla `Proposal.position` (`offers.rs:247`), walidacja współrzędnych w `obstruction` (`commands.rs:442`), `hq(req)?` w `stock_sources_cmd` (`commands.rs:274`), nazwa placówki w feed (`commands.rs:222`). `sz-routing` bez zmian.

Sprawdzone przeze mnie: `cargo test -p sz-server --no-fail-fast` (drzewo `etap4b`) → czerwone tylko 2 testy czekające na D1/D2. Po scaleniu `cd server && cargo test --workspace --no-fail-fast` → **448 zielonych, 2 czerwone, 12 pominiętych**. Czerwone: `zlecenie_z_from_site_ma_w_podpowiedzi_planu_wskazany_magazyn` (D1), `restart_zachowuje_kanal_zdarzen_feed` (D2). Agent zgłosił jednorazowe padnięcia `zatwierdzenie_po_wyzerowaniu_magazynu_zrodlowego_jest_odrzucone` i `podwojne_zatwierdzenie_...` („connection refused”) przy pierwszym biegu pod obciążeniem — w powtórkach i u mnie zielone; możliwy wyścig startu serwera w pomocniku testów.

## Zmiany zachowania API (dla panelu i aplikacji)

1. **Synchronizacja, `Hello.max_bytes` mniejszy niż pierwsze zdarzenie do wysłania:** serwer wysyła to jedno zdarzenie ponad limit (wcześniej: pusta odpowiedź z `more=true`, klient pytał w nieskończoność). Dotyczy klienta Dart (M2/M5): musi przyjąć paczkę większą niż własny `max_bytes`. Patrz decyzja D4.
2. **Stan zlecenia po przyjętym anulowaniu:** zostaje `Cancelled`; późne „odebrano/dostarczono” od tego kierowcy nie przestawia go na `Delivered` i nie wydaje towaru.
3. **Sumy w widokach** (rezerwacje, `open_needs_qty`, `picked_last_60min`) przy skrajnych ilościach zatrzymują się na `u32::MAX` zamiast paniki/zawinięcia.
4. **Rola przy podwójnym nadaniu tego samego klucza** = pierwsze nadanie (najniższy `seq`), spójnie z warstwą zaufania (wcześniej: ostatnie).
5. **Prognozy (`/api/state` → `forecasts`, panel):** placówka bez terminu wyczerpania ma pustą `series` (wcześniej też pustą — dawało to obejście; teraz robi to źródło); krzywa magazynu z planowanymi odbiorami z przeszłości jest wyższa (nie odejmuje ich drugi raz); tempo i alerty bez zmian. Kształt DTO bez zmian.
6. **`POST /api/plan/approve`:** pozycja z pojazdem wyłączonym po policzeniu planu trafia do `refused` („Pojazd … jest niedostępny; podpowiedź planu jest nieaktualna, przelicz plan.”); wszystkie odrzucone → 409 `nie_zatwierdzono`, częściowo → 200 z `refused`. Wcześniej: oferta do niedostępnego pojazdu.
7. **`POST /api/obstructions`:** lat/lon nieskończone albo poza [-90, 90] / [-180, 180] → 400 (wcześniej 503 po panice).
8. **`GET /api/stock/sources`** z `X-Actor` firmy → 403 `tylko_sztab` (wcześniej 200). Panel woła go tylko w widoku sztabu (`web/src/api/commands.ts:72`) — bez wpływu.
9. **`FeedItem.text`** zlecenia ręcznego: „do placówki Plac Defilad” zamiast „do punktu 4”. Kształt DTO bez zmian.
10. **`Proposal.position`** (proto, aplikacja kierowcy): miejsce dostawy w trasie z planu (od 1) zamiast kolejności akceptacji; bez planu / przy dublowaniu — koniec kolejki jak dotąd.

## Decyzje do podjęcia (właściciel)

### D1. „Zleć przewóz” z wybranym magazynem — pole `source_lock` w planiście

- **Problem:** sztab zleca przewóz ze wskazanego magazynu (`from_site`). Dopóki zlecenie nie jest zatwierdzone, planista traktuje magazyn jako dowolny i w podpowiedzi planu pokazuje inny (w teście W2=11 zamiast W1=10). Przy zatwierdzeniu `offers.rs` 136–139 podmienia źródło z powrotem na W1, więc oferta idzie z W1 — ale trasa, ETA i kolejność w planie były liczone dla W2. Spec 10 §2: „z `from_site`: magazyn jest zamrożony”.
- **Przyczyna:** wejście planisty (`sz-planner`, struktura zlecenia) nie ma sposobu, żeby przypiąć źródło; `domain/src/problem.rs` 128–160 nie przekazuje `from_site` jako blokady.
- **Naprawa:** nowe pole (np. `source_lock: Option<u32>`, domyślnie brak) w wejściu planisty; `problem.rs` ustawia je przy `from_site`; planista rozważa wtedy tylko ten magazyn. Zmienia publiczną sygnaturę crate `sz-planner` (w spec 09 K0 sygnatury `lib.rs` są kontraktem). **Nie zmienia** proto, typów panelu ani formatu API.
- **Warianty:** (a) dodać `source_lock` — rekomendacja, ok. 1 agent, 20–40 min, dotyka `sz-planner` i `sz-domain`; (b) zostawić — plan pokazuje inny magazyn niż oferta, test usunąć albo zostawić czerwony.

### D2. Kanał zdarzeń (`feed`) po restarcie serwera

- **Problem:** `feed` (a także lista urządzeń i liczniki) żyje tylko w pamięci aktora (`state.rs`, `Core.feed`); po restarcie jest pusty. Spec 05 §6: stan po restarcie identyczny, poza `now_ms` i `rev`. Test `restart_zachowuje_kanal_zdarzen_feed` jest czerwony; reszta stanu po restarcie się zgadza (test restartu po serii poleceń zielony).
- **Warianty:** (a) wyłączyć `feed` z wymogu — dopisać do spec 05 §6 „`feed`, urządzenia i liczniki zaczynają od pustych po restarcie”, test zamienić na sprawdzenie reszty stanu; rekomendacja, kilka minut; (b) trwały `feed` w SQLite i odtwarzanie przy starcie — ok. 30–60 min, większa zmiana w `state.rs`.

### D3. `GET /api/state` a widoczność dla firmy

- **Problem:** `/api/state` zwraca pełny stan niezależnie od `X-Actor`, więc firma przewozowa widzi magazyny i cudze oferty. Spec jest sprzeczna: 05 §3 mówi „pełny stan”, a 05 §8 i 02 §7 — że firma tego nie widzi. Testu nie napisano (nie wiadomo, co jest poprawne).
- **Warianty:** (a) zostawić, poprawić spec: `/api/state` jest widokiem sztabu (panel na demo działa jako sztab); rekomendacja, bez zmian w kodzie; (b) filtrować stan dla `X-Actor` firmy — zmiana kontraktu API, wymaga uzgodnienia z panelem (maszyna 3), 30–60 min + koordynacja.

### D4. `max_bytes` w synchronizacji

- **Problem i stan:** opisane w „Zmiany zachowania API” pkt 1; poprawka już jest na `praca/serwer` (etap 1). Spec 03 pkt 4 („do limitu `max_bytes` drugiej strony”) nie opisuje przypadku, gdy pojedyncze zdarzenie jest większe niż limit.
- **Warianty:** (a) akceptacja + dopisanie do spec 03 pkt 4 „każda runda wysyła co najmniej jedno zdarzenie, nawet ponad limit” — rekomendacja; maszyna 1 (aplikacja) musi przyjąć taką paczkę; (b) akceptacja bez zmiany spec; (c) inna semantyka (np. błąd / `more=false`) — gubi zdarzenia albo wymaga zmiany protokołu.

### D5 (drobna). Seria prognozy placówki bez terminu

Spec 05 mówi „12 punktów” serii, ale dla placówki bez terminu wyczerpania seria jest pusta (nie ma „godzin do wyczerpania”; same zera znaczyłyby „wyczerpane”). Zostawiam pustą (panel obsługuje `series ?? []`), chyba że zdecydujesz inaczej.

## Następny krok

Praca wstrzymana na prośbę właściciela po etapie 4b. Wznowienie: decyzje D1/D2 → poprawka (osobny agent) → `cargo test --workspace` zielony → etap 5 (E2E, bramka G2: `web/dist` lokalnie, `tests/e2e/run.sh`, pomiar `sz-sim measure`).
