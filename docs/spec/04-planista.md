# 04 — Planista

Planista to czysta biblioteka (`sz-planner`): dostaje problem, zwraca plan. Nie zna sieci, bazy ani zegara. Dzięki temu jest deterministyczny przy stałym ziarnie i limicie iteracji.

## 1. Pilność z zapasów

Placówka podaje `lasts_min` („na ile wystarczy”). Termin: `deadline = czas zgłoszenia + lasts_min`. Klasa pilności zależy od czasu pozostałego do terminu i jest liczona na bieżąco, więc **rośnie z upływem czasu bez żadnego transferu**.

| Klasa | Warunek | Waga `w` |
|---|---|---|
| krytyczna | `life_threat` albo zostało ≤ 120 min | 100 |
| wysoka | zostało ≤ 360 min | 30 |
| normalna | zostało ≤ 1440 min | 10 |
| niska | pozostałe | 3 |

Lista potrzeb w panelu jest sortowana po klasie, potem po czasie pozostałym. Tę samą funkcję mają serwer i aplikacja placówki.

## 2. Model

**Wejście (`Problem`):**

| Element | Pola |
|---|---|
| Pojazd | `id`, `carrier_id`, `capacity` (j.ł.), `start` (indeks lokalizacji), `ready_s`, `committed`: zamrożone przystanki w ustalonej kolejności |
| Zlecenie | `id`, `product`, `qty`, `dest`, `deadline_s`, `weight`, `frozen: Option<(vehicle, source)>`, `prev: Option<(vehicle, source)>`, `banned_vehicles`, `banned_carriers` |
| Źródło | `(site_id, loc, product, available)` — dostępne = stan − rezerwacje zleceń spoza tego przeliczenia |
| Czasy przejazdu | macierz sekund między lokalizacjami (z `sz-routing`, bez zablokowanych odcinków) |
| Parametry | `time_limit_ms` (1500), `max_iters` (0 = bez limitu), `seed`, wagi, czasy obsługi (odbiór 300 s, rozładunek 300 s) |

**Rozwiązanie (`Plan`):** dla każdego pojazdu lista przystanków `Pickup(order, source)` / `Dropoff(order)` z czasami przyjazdu; lista nieprzydzielonych z powodem; rozbicie kosztu; statystyki (iteracje, ms).

**Ograniczenia twarde:**

- ładunek pojazdu nigdy nie przekracza pojemności;
- odbiór zlecenia poprzedza jego rozładunek, oba w tym samym pojeździe;
- suma odbiorów produktu z magazynu ≤ dostępne;
- zlecenie zamrożone zostaje w swoim pojeździe i magazynie, a zamrożone przystanki zachowują względną kolejność;
- zlecenie ze wskazanym magazynem (`from_site`) ma przypięte źródło (`source_lock`): planista rozważa wyłącznie ten magazyn; gdy nie ma w nim towaru, zlecenie zostaje nieprzydzielone z powodem, bez cichej zamiany na inny magazyn;
- zlecenie nie trafia do wykluczonego pojazdu ani przewoźnika.

## 3. Funkcja celu (minimalizowana)

```
J =  Σ  w(o) · spóźnienie_min(o)              // po terminie, ważone pilnością
   + α · Σ  w(o) · czas_dostawy_min(o)        // presja na szybką dostawę, α = 0,05
   + β · łączny_czas_jazdy_min                // β = 1
   + U · Σ  w(o)   dla nieprzydzielonych       // U = 10 000
   + γ · liczba_zmian_pojazdu                 // γ = 60 za zlecenie, które zmieniło pojazd względem `prev`
   + γ₂ · liczba_zmian_przewoźnika            // γ₂ = 120 dodatkowo, gdy zmienił się przewoźnik
```

Kara za zmianę planu (`γ`, `γ₂`) dotyczy zleceń niezamrożonych, które miały wcześniejszą propozycję. Wstawienie nowego przystanku przed zamrożonym jest dozwolone, ale opóźnia zamrożoną dostawę, więc płaci pierwszym i drugim składnikiem.

## 4. ALNS

1. **Rozwiązanie początkowe:** trasy zamrożone, potem zachłanne wstawianie zleceń w kolejności wagi malejąco i terminu rosnąco.
2. **Pętla:** usuń `q` zleceń niezamrożonych (10–40% z nich, co najmniej 1), wstaw z powrotem, oceń.
3. **Operatory usuwania:** losowy; „najgorszy” (największy udział w koszcie, z losowością `p = 3`).
4. **Operatory wstawiania:** zachłanny (najtańsza pozycja); regret-2 (najpierw zlecenie, które najwięcej traci, gdy nie dostanie najlepszej pozycji). Każde wstawienie wybiera też magazyn źródłowy.
5. **Akceptacja:** symulowane wyżarzanie. Temperatura początkowa tak, by rozwiązanie o 5% gorsze przyjąć z prawdopodobieństwem 0,5; chłodzenie liniowe względem zużytego limitu.
6. **Adaptacja wag operatorów:** co 50 iteracji; nagrody 33 (nowe najlepsze), 13 (lepsze od bieżącego), 9 (przyjęte gorsze); współczynnik reakcji 0,1.
7. **Stop:** `time_limit_ms` albo `max_iters`. Zawsze zwracamy najlepsze znalezione rozwiązanie dopuszczalne; rozwiązanie początkowe jest gwarantowanym minimum.

Skala demo (6 pojazdów, do 30 zleceń) daje tysiące iteracji na sekundę.

## 5. Przeliczanie przyrostowe

| Stan zlecenia na serwerze | Jak wchodzi do problemu |
|---|---|
| `offered` (oferta czeka na spedytora) | zamrożone |
| `awaiting_driver`, `confirmed` | zamrożone |
| `picked_up` | zamrożone; w `committed` zostaje tylko rozładunek, ładunek zajmuje pojemność |
| `unassigned` po odmowie albo wygaśnięciu | wolne; `banned_carriers` (odmowa spedytora) albo `banned_vehicles` (odmowa kierowcy); `prev` puste |
| potrzeba bez zlecenia | wolne; `prev` = poprzednia podpowiedź, jeśli była |

Gwarancja testowana automatycznie: **każde zamrożone zlecenie ma w wyniku ten sam pojazd, magazyn i względną kolejność przystanków co na wejściu.**

## 6. Wyjaśnienia

Po rozwiązaniu, dla każdego przydziału planista liczy koszt wstawienia tego zlecenia do każdego innego dopuszczalnego pojazdu (reszta planu bez zmian) i buduje jedno zdanie z szablonów:

| Sytuacja | Zdanie |
|---|---|
| Najszybszy z kilku | „K3 (SpedPol): dostawa o 12 min szybciej niż K5, wolne 4 j.ł., zlecenie krytyczne” |
| Jedyny z pojemnością | „K3: jedyny pojazd z wolną pojemnością 6 j.ł.” |
| Po odmowie | „K3 (SpedPol): TransMaz odmówił; zaakceptowane trasy bez zmian” |
| Utrzymany przydział | „K3: bez zmian względem poprzedniego planu” |
| Wybór magazynu | dopisek „towar z W2”, gdy najbliższy magazyn nie miał towaru (bez ilości: zdanie trafia też na telefon kierowcy, a stany magazynów nie opuszczają serwera) |
| Nieprzydzielone | „Brak towaru w magazynach” / „Brak wolnej pojemności przed terminem” / „Wszyscy przewoźnicy odmówili” |

Planista zwraca wyjaśnienie w dwóch postaciach: **kody** (`WhySpec`: rodzaj powodu, pojazd porównawczy, różnica minut, wolna pojemność, przewoźnik, który odmówił, magazyn) i gotowe zdanie do 120 znaków dla panelu. Do kierowcy idą wyłącznie kody (`Proposal.why`, kilka bajtów); telefon składa z nich to samo zdanie z lokalnych szablonów i nazw znanych z nadań kluczy.

## 7. Cykl ofert

```mermaid
stateDiagram-v2
  [*] --> unassigned: potrzeba albo zlecenie ręczne
  unassigned --> offered: sztab zatwierdza podpowiedź (OrderSet + OfferIssued)
  offered --> awaiting_driver: spedytor akceptuje (Proposal ADD)
  offered --> unassigned: odmowa albo brak odpowiedzi (wykluczenie przewoźnika)
  awaiting_driver --> confirmed: kierowca przyjmuje
  awaiting_driver --> unassigned: kierowca odrzuca (wykluczenie pojazdu)
  confirmed --> picked_up: odebrano
  picked_up --> delivered: dostarczono
  delivered --> closed: placówka potwierdza
  unassigned --> cancelled: sztab anuluje
  offered --> cancelled
  awaiting_driver --> cancelled
  confirmed --> cancelled: po przyjęciu propozycji anulowania przez kierowcę
```

- **Trzy stany oferty:** zaakceptowana, odrzucona, brak odpowiedzi. Brak odpowiedzi po czasie zależnym od pilności (rozdz. 01, pytanie 3) serwer zapisuje jako `OfferAnswered{EXPIRED}` i traktuje jak odmowę.
- **Po odmowie:** przeliczenie przyrostowe startuje automatycznie. Jeśli zlecenie było już raz zatwierdzone przez sztab, nowa oferta idzie do kolejnego przewoźnika bez dodatkowego kliknięcia, a sztab widzi wpis: „TransMaz odmówił Z-12 → oferta dla SpedPol (K3): …”. Zachowanie przełącza flaga `auto_reoffer`.
- **Brak kontaktu z kierowcą:** zlecenie zostaje w `awaiting_driver` z licznikiem „oczekuje na potwierdzenie N min”. Po progu sztab może je **zdublować**: planista szuka drugiego pojazdu (pierwszy wykluczony), powstaje druga propozycja. Rozstrzygnięcie dwóch akceptacji: rozdz. 03, sekcja 7.
- **Liczniki przeżywają restart:** czas wygaśnięcia wynika z `hlc` zdarzenia `OfferIssued` i `timeout_s`.

## 8. Ewidencja i rezerwacje magazynowe

Serwer jest systemem ewidencji magazynów: wie, gdzie jest towar, ile go jest wolne i na ile wystarczy. Opis całości, w tym ręczne zlecanie przewozu firmom: rozdz. 05, sekcja 8. Planista dostaje z ewidencji listę źródeł z wartością „dostępne”.

```
dostępne(magazyn, produkt) = stan − Σ qty zleceń w stanach {offered, awaiting_driver, confirmed} z tym magazynem
```

| Zdarzenie | Skutek |
|---|---|
| Zatwierdzenie podpowiedzi (`OrderSet` z `from_site`) | rezerwacja |
| Odmowa, wygaśnięcie, odrzucenie przez kierowcę, anulowanie | rezerwacja zwolniona |
| Ponowny przydział z innego magazynu (`OrderSet` wersja + 1) | zwolnienie w starym, rezerwacja w nowym |
| `OrderProgress{PICKED_UP}` | stan maleje o `qty`, rezerwacja znika |
| `OrderProgress{DELIVERED}` dla przesunięcia (cel jest magazynem) | stan magazynu docelowego rośnie o `qty`; zlecenie zamknięte bez potwierdzenia placówki |
| `StockSet` | nowy stan bezwzględny z wiekiem informacji (inwentaryzacja, korekta, przyjęcie z zewnątrz) |

Rezerwacje nie są osobnymi zdarzeniami: wynikają z projekcji, więc nie mogą się rozjechać ze stanem zleceń.

## 9. Prognoza wyczerpania

Moduł `sz-domain::forecast`, czysta funkcja stanu, planu i czasu.

**Placówka:** `wyczerpanie = czas zgłoszenia + lasts_min`. Po dostawie `qty` przy znanym tempie `rate_per_h`: `wyczerpanie = max(teraz, poprzednie) + qty / rate_per_h`. Bez tempa potrzeba po prostu się zamyka. `DeliveryConfirmed.lasts_min` nadpisuje prognozę wartością podaną przez placówkę.

**Magazyn:**

- tempo = odbiory z ostatnich 60 minut + rezerwacje z planowanym odbiorem w ciągu 60 minut, w j.ł. na godzinę;
- `czas do zera = dostępne / tempo`;
- krzywa: stan teraz, potem spadki w planowanych czasach odbioru z bieżącego planu, dalej linia według tempa; 12 punktów co godzinę;
- alert `warn`, gdy do zera < 12 h, `critical`, gdy < 3 h albo gdy bieżące potrzeby przekraczają dostępne;
- podpowiedź: najbliższy czasem przejazdu magazyn z tym produktem: „W2: woda skończy się za ok. 9 h przy obecnym tempie. Najbliższy zapas: W5 (14 min)”.

## 10. Limity czasu

| Operacja | Limit |
|---|---|
| Przeliczenie ALNS | 1,5 s (twardy), wynik zachłanny dostępny od razu |
| Macierz czasów przejazdu (do 40 lokalizacji) | 300 ms |
| Od zdarzenia do nowej podpowiedzi w panelu | 3 s |
| Opóźnienie uruchomienia planisty po zmianie stanu (zbieranie zmian) | 300 ms |

## 11. Kontrakt kodu

```rust
// crate sz-planner — bez zależności od pozostałych crate'ów
pub struct Problem { pub now_s: i64, pub vehicles: Vec<VehicleIn>, pub orders: Vec<OrderIn>,
                     pub sources: Vec<SourceIn>, pub travel_s: Vec<Vec<u32>>, pub params: Params }
pub struct VehicleIn { pub id: u32, pub carrier_id: u32, pub name: String, pub carrier_name: String,
                       pub capacity: u32, pub start: usize, pub ready_s: i64, pub committed: Vec<Stop> }
pub struct OrderIn  { pub key: String, pub product: u8, pub qty: u32, pub dest: usize, pub deadline_s: i64,
                      pub weight: f64, pub frozen: Option<Fixed>, pub prev: Option<Fixed>,
                      pub banned_vehicles: Vec<u32>, pub banned_carriers: Vec<u32>, pub onboard: bool }
pub struct Fixed    { pub vehicle_id: u32, pub source_site: u32 }
pub struct SourceIn { pub site_id: u32, pub name: String, pub loc: usize, pub product: u8, pub available: u32 }
pub enum  StopKind  { Pickup { source_site: u32 }, Dropoff }
pub struct Stop     { pub order_key: String, pub kind: StopKind, pub loc: usize, pub eta_s: i64 }
pub struct Plan     { pub routes: Vec<RouteOut>, pub items: Vec<ItemOut>, pub unassigned: Vec<UnassignedOut>,
                      pub cost: f64, pub iterations: u32, pub elapsed_ms: u32 }
pub struct ItemOut  { pub order_key: String, pub vehicle_id: u32, pub carrier_id: u32, pub source_site: u32,
                      pub eta_pickup_s: i64, pub eta_delivery_s: i64, pub late_min: f64,
                      pub why: String, pub why_spec: WhySpec, pub change: Change, pub frozen: bool }
pub struct WhySpec  { pub code: WhyKind, pub alt_vehicle_id: u32, pub delta_min: u32, pub free_units: u32,
                      pub refused_carrier_id: u32, pub source_site: u32, pub far_source: bool, pub critical: bool }
pub enum  WhyKind   { Fastest, OnlyCapacity, AfterRefusal, Unchanged, OnlyAvailable, AfterExpiry }
pub enum  Change    { New, Kept, Moved }
pub fn solve(p: &Problem) -> Plan;
```

`order_key` to `order:<id>` dla zlecenia albo `need:<autor>-<seq>` dla potrzeby bez zlecenia. `travel_s[i][j] == u32::MAX` oznacza brak przejazdu.
