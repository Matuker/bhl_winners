# Scenariusz E2E na symulatorze (`sz-sim`)

Główny test integracyjny całego systemu i bramka G2 (spec: `docs/spec/10-testy.md`, sekcja 4;
pokaz: `docs/spec/11-demo-i-prezentacja.md`; kontenery: `docs/spec/12-kontenery.md`).
Symulowane telefony to ten sam rdzeń i protokół co aplikacja (`sz-core`, `sz-sync`, `sz-domain`,
`sz-routing`); serwer widzi je jak prawdziwe bramy (`POST /v1/sync`), a polecenia sztabu i firm idą
przez API panelu (`X-Actor`).

## Uruchomienie natywne

```sh
tests/e2e/run.sh            # z korzenia repozytorium; PORT=18080 domyślnie
SZ_SKIP_BUILD=1 tests/e2e/run.sh   # bez ponownego budowania
```

Skrypt: start `sz-server` na bazie tymczasowej -> `sz-sim scenario demo --assert` ->
`sz-sim check-state --save` -> restart serwera na tej samej bazie -> `sz-sim check-state --compare`.
Kod wyjścia 0 = zielone. To samo robi usługa `e2e` w kontenerze, z jedną różnicą: usługa wywołuje
tylko `scenario demo --assert`, więc krok 11 (restart) jest tam raportowany jako **niesprawdzony**
(patrz „Krok 11” niżej).

## Ręcznie

```sh
cd server && cargo build -p sz-server -p sz-sim && cd ..
server/target/debug/sz-server --listen 127.0.0.1:8080 --listen-dispatch 127.0.0.1:0 --listen-topology 127.0.0.1:0 --db /tmp/e2e.db --data data --web web/dist &
server/target/debug/sz-sim scenario demo --server http://127.0.0.1:8080 --assert
server/target/debug/sz-sim check-state --server http://127.0.0.1:8080 --save /tmp/state.json
# restart serwera ...
server/target/debug/sz-sim check-state --server http://127.0.0.1:8080 --compare /tmp/state.json
```

`sz-sim` czyta `data/scenario/warszawa.json` i `data/graph/warszawa.szg`; katalog podaje `--data`
(domyślnie `data`, więc uruchamiaj z korzenia repozytorium).

## Pokaz bez sprzętu

```sh
sz-sim scenario demo --server http://localhost:8080 --pace demo --loop
```

Te same 14 kroków z odstępami 2 s między krokami; po zakończeniu `demo/reset` i od nowa (to robi
usługa `sim`, profil `demo`). Bez `--assert` niepowodzenie kroku tylko ostrzega i scenariusz idzie dalej.
Z `--loop` tempo domyślnie jest `demo`.

## Kroki i co sprawdzają

Każdy krok wypisuje linię `[n/14] … OK` albo `BŁĄD: oczekiwano: …; jest: …`. Na końcu jest
podsumowanie z listą kroków częściowo sprawdzonych i niesprawdzonych (nic nie jest zielone „na niby”).

| # | Krok | Główne asercje |
|---|---|---|
| 1 | reset i start; bramy K1–K3 synchronizują się; placówka i mieszkaniec dostają stan przez mesh | punkty, pojazdy, przewoźnicy, stany magazynów w stanie; każdy telefon ma wszystkie zdarzenia zakresu mesh i ten sam skrót stanu |
| 2 | placówka (offline) zgłasza potrzebę krytyczną; placówka → mieszkaniec → K3 → serwer | potrzeba w stanie z `via: http`; trzy raporty przeskoków w kolejności (WebSocket `/api/ws`) |
| 3 | planista | podpowiedź w <= 3 s od synchronizacji, z wyjaśnieniem |
| 4 | sztab dodaje dwa zlecenia ręczne i „Zatwierdź wszystko” | trzy zlecenia `offered`, oferty `pending`, rezerwacje w magazynach |
| 5 | odmowa, akceptacja, milczenie | obca firma dostaje 403; po odmowie w <= 3 s nowa oferta dla innej firmy; zlecenie `awaiting_driver`; milcząca oferta wygasa i idzie dalej; zaakceptowane bez zmian |
| 6 | kierowca offline | `awaiting_driver`, kolejka pusta (serwer i telefon) |
| 7 | kierowca łączy się i przyjmuje | `confirmed`, kolejka z 1 pozycją (serwer i telefon) |
| 8 | dwóch kierowców zgłasza most z faktycznej trasy planu pojazdu wiozącego zlecenie A (po kroku 5 to K4 z W3, nie z W1) | wiarygodność 0,50 → 0,75, blokuje; nowy plan ma dla tego pojazdu inną trasę bez zablokowanego odcinka; objazd liczony `sz-routing` |
| 9 | fałszywki (zły podpis, nieznany autor, brak uprawnień) w sesji mesh | 3 odrzucenia; sąsiedzi i serwer ich nie dostali; `events_total` i liczniki odrzuceń serwera bez zmian; brak wpisu w stanie |
| 10 | odebrano, dostarczono, placówka potwierdza | `closed`, potrzeba `delivered`, stan magazynu zmniejszony, rezerwacja 0; zlecenia pomocnicze anulowane |
| 11 | restart serwera | patrz niżej |
| 12 | ta sama paczka przez trzy bramy | `events_total` bez zmian |
| 13 | przesunięcie z alertu prognozy magazynu | oferta, dostawa, stan magazynu docelowego większy o `qty`, zlecenie `closed` |
| 14 | ponowny kontakt bez zmian | 0 zdarzeń, <= 120 B łącznie w obie strony (nazwy opisowe urządzeń) |

### Krok 11 (restart)

Restart serwera wykonuje skrypt zewnętrzny, więc w trybie `--assert` bez dodatkowych opcji krok jest
raportowany jako **NIESPRAWDZONY**. Sprawdza go `run.sh` przez `check-state --save` / `--compare`.
Można też podać `--restart-cmd "<polecenie>"` (np. `docker compose restart server`) — wtedy scenariusz
sam zapisze stan, wykona polecenie, poczeka na serwer i porówna.

`check-state --compare` porównuje stan bez `rev` i `now_ms` (spec 05 §6) oraz — jawnie wypisane —
bez `plan` (spec: nie jest zapisywany, liczy się na nowo), `forecasts[].series` i `forecasts[].depletes_at_ms`
(liczone „od teraz”) oraz bez `feed`, `devices` i liczników `stats.bytes_*`, `stats.rejected` (spec 05 §6: żyją tylko
w pamięci). Zapis i porównanie czekają na ustalony stan (brak zmian przez ok. 2 s), bo pola pochodne planu
(`orders[].eta_ms`, `vehicles[].route`) zmieniają się do 1,5 s po ostatnim zdarzeniu.
`--strict` przywraca dosłowną regułę (tylko `rev`, `now_ms`); `--ignore ścieżka` dodaje własne wyjątki.

## Pomiar transferu

```sh
sz-sim measure --out measure.json            # serwer w pamięci (bez sieci)
sz-sim measure --server http://localhost:8080  # paczka startowa przez HTTP z prawdziwym serwerem
```

Trzy paczki wzorcowe (startowa, nadrabianie po godzinie offline — 60 zdarzeń różnych typów,
pojedyncze zgłoszenie): na łączu / przed kompresją / odpowiednik JSON i procent oszczędności.
Progi regresji są w `server/crates/sim/tests/bez_serwera.rs`.

## Testy bez serwera

`cd server && cargo test -p sz-sim` — łańcuch placówka → mieszkaniec → kierowca, fałszywki,
kontakt bez zmian <= 120 B, `StockSet` poza meshem, ponowna wysyłka przez trzy bramy, synchronizacja
przez prawdziwe HTTP z serwerem w pamięci (`sz_sync::handle_sync`), pomiar i progi.
