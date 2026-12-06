# 05 — Serwer i API

## 1. Budowa serwera

Jeden proces, jeden plik wykonywalny `sz-server`.

- **Aktor stanu:** jedno zadanie tokio jest właścicielem `Node` (zaufanie, magazyn, zegar) i `World` (projekcja). Reszta rozmawia z nim przez kanał poleceń. Nie ma blokad współdzielonych między wątkami.
- **Planista** działa w `spawn_blocking` na kopii problemu; wynik wraca do aktora jako polecenie.
- **Licznik czasu:** takt co 1 s sprawdza wygasłe oferty i progi dublowania.
- **Rozgłaszanie:** po każdej zmianie aktor publikuje nowy stan do klientów WebSocket (nie częściej niż co 200 ms).
- **Start:** otwarcie SQLite → gdy dziennik pusty, załadowanie scenariusza jako zdarzeń sztabu → odtworzenie `World` z dziennika → nasłuch.

Konfiguracja (flagi albo zmienne środowiskowe):

| Flaga | Domyślnie | Znaczenie |
|---|---|---|
| `--listen` | `0.0.0.0:8080` | adres nasłuchu: API, `/data/*` i aplikacja Sztab centralny (telefony łączą się z tym portem) |
| `--listen-dispatch` (`SZ_LISTEN_DISPATCH`) | `0.0.0.0:8081` | drugi nasłuch: to samo API i `/data/*`, aplikacja Spedycja |
| `--listen-topology` (`SZ_LISTEN_TOPOLOGY`) | `0.0.0.0:8082` | trzeci nasłuch: to samo API i `/data/*`, aplikacja Topologia i strona `/wzornik` |
| `--db` | `var/sztafeta.db` | plik SQLite |
| `--data` | `data` | scenariusz, graf, kafle |
| `--web` | `web/dist` | korzeń zbudowanego panelu; serwer wybiera podkatalog `sztab`, `spedycja` albo `topologia` zależnie od portu |
| `--demo-timeouts` | `true` | krótkie czasy ofert i dublowania |
| `--auto-reoffer` | `true` | automatyczna oferta do kolejnego przewoźnika |
| `--real-drivers-only` (`SZ_REAL_DRIVERS_ONLY`) | `false` | zlecenia, oferty i propozycje tylko dla pojazdów, którym sztab nadał kierowcę z prawdziwym telefonem (klucz spoza kluczy demo, nadanie nieunieważnione); bez takiego pojazdu potrzeby zostają nieprzydzielone z powodem „Brak kierowcy z telefonem”, a ręczne „Zleć przewóz” i „Zdubluj” kończą się `409 brak_kierowcy`. `docker-compose.yml` włącza ją domyślnie; symulator (`sim`, `e2e`) jeździ kierowcami demo i wymaga serwera bez niej |
| `--planner-ms` | `1500` | limit planisty |

## 2. Endpointy dla urządzeń (protobuf)

| Metoda i ścieżka | Ciało → odpowiedź | Opis |
|---|---|---|
| `POST /v1/sync` | `SyncRequest` → `SyncResponse` | Synchronizacja i **wejście dla bram**: brama wysyła tu wszystko, co zebrała z meshu, razem z raportami przeskoków. Idempotentne. |
| `GET /v1/bootstrap` | → JSON `{hq_pubkey, graph_sha256, tiles_bytes, server_ms, proto, dict}` | Sprawdzenie zgodności danych, słownika kompresji i zegara |
| `POST /v1/enroll` | JSON `{pubkey, label}` → `{code}` | Prośba urządzenia o nadanie roli (sekcja 9). Niczego nie nadaje. |
| `GET /data/graph/warszawa.szg` | plik | graf drogowy |
| `GET /data/tiles/warszawa.pmtiles` | plik, obsługa `Range` | kafle dla panelu |
| `GET /data/map-assets/*` | pliki | czcionki i ikony map |

`POST /v1/sync` przyjmuje ciało do 1 MB. Błędy pojedynczych zdarzeń nie odrzucają całej paczki; ich liczba wraca w `rejected`.

## 3. API panelu (JSON)

Aktora wskazuje nagłówek `X-Actor`: `hq` albo `carrier:<id>`. W MVP nie ma logowania: stanowisko (sztab albo konkretna firma) ustawia się raz przy otwarciu panelu i jest to uproszczenie demo. Docelowo rola operatora panelu jest nadawana tak samo jak rola urządzenia (sekcja 9) i wynika z logowania. Serwer podpisuje wynikowe zdarzenia kluczem odpowiedniej roli.

| Metoda i ścieżka | Ciało | Skutek |
|---|---|---|
| `GET /api/state` | — | pełny stan (`State`); widok sztabu: zwracany w całości niezależnie od `X-Actor` (panel w pokazie działa jako sztab); ograniczenia firmy dotyczą poleceń i `GET /api/stock/sources`, nie tego punktu |
| `GET /api/ws` (WebSocket) | — | strumień wiadomości `WsMsg` |
| `POST /api/plan/recompute` | — | wymusza przeliczenie |
| `POST /api/plan/approve` | `{keys: string[]}` albo `{all: true}` | zatwierdza pozycje podpowiedzi: `OrderSet` + `OfferIssued` |
| `POST /api/orders` | `{to_site, product, qty, deadline_min, critical, from_site?}` | „Zleć przewóz”: zlecenie ręczne; bez `from_site` magazyn wybiera planista; ze wskazanym `from_site` planista traktuje magazyn jako przypięty (`source_lock`, rozdz. 04, sekcja 2) i nie zamienia go po cichu na inny; cel będący magazynem = przesunięcie |
| `GET /api/stock/sources?product=&to_site=&qty=` | — | „Gdzie jest towar”: `StockSource[]` = `{site_id, name, available, travel_s, suggested}` — magazyny z dostępną ilością, posortowane czasem dojazdu do celu |
| `POST /api/enrollments/:code/grant` | `{role, subject_id, name}` | nadanie roli urządzeniu: `KeyGrant` |
| `POST /api/enrollments/:code/reject` | — | odrzucenie prośby |
| `POST /api/orders/:id/cancel` | — | `OrderSet` CANCELLED, w razie potrzeby `Proposal` CANCEL |
| `POST /api/orders/:id/duplicate` | — | druga propozycja dla innego pojazdu |
| `POST /api/offers/:id/answer` | `{accept: bool}` | `OfferAnswered`; wymaga `carrier:<id>` właściciela oferty |
| `POST /api/vehicles/:id/availability` | `{available: bool}` | `VehicleAvailability` |
| `POST /api/sites/:id/status` | `{avail, lacking, note, free_places?}` (0..100000, opcjonalne) | `SiteStatusSet` podpisany przez sztab |
| `POST /api/stock` | `{site_id, product, qty}` | `StockSet` |
| `POST /api/obstructions` | `{lat, lon, kind, passable}` | `ObstructionObs` sztabu (przyciągnięte do najbliższego odcinka) |
| `POST /api/keys/revoke` | `{author}` | `KeyRevoked` |
| `POST /api/announcements` | `{text, alarm}` | `Announcement` |
| `POST /api/demo/reset` | — | czyści dziennik i ładuje scenariusz od nowa; urządzenia z prawdziwym kluczem (nie sztabu i nie demo) zachowują oczekujące prośby, nadane role (sztab nadaje je od nowa) i własne zdarzenia, a numeracja sztabu i kluczy demo nie wraca do 1 (granice numeracji, rozdz. 03, sekcja 8) |
| `GET /api/demo/snapshot` | — | tylko sztab; zwraca dokument migawki (nie `{ok}`): `{format: "sztafeta-snapshot", version: 1, saved_at_ms, scenario, events: [{event_b64, via, received_ms}], seq_floors: {autor: n}, id_floors: {order, offer, proposal}, enrollments: [{code, pubkey, label, requested_at_ms}], summary: {events, orders, needs_open, real_devices}}`. `event_b64` to podpisane zdarzenie (`SignedEvent` z rozdz. 03, protobuf) w base64, w kolejności dziennika; `summary` jest tylko informacją |
| `POST /api/demo/restore` | dokument migawki | tylko sztab; sprawdza `format`, `version`, nazwę scenariusza i weryfikację każdego zdarzenia względem korzenia zaufania sztabu (błąd: `400 zla_migawka`, stan nietknięty), potem czyści dziennik jak `demo/reset`, wstawia zdarzenia dosłownie (ten sam autor, numer, czas i TTL), przywraca oczekujące prośby o rolę i podnosi granice: dla każdego autora znanego przed przywróceniem (sztab, klucze demo i urządzenia prawdziwe) granica numeracji = max(najwyższy numer w dzienniku, dotychczasowa granica, granica z migawki), a numery zleceń, ofert i propozycji = max(dotychczasowe, z migawki). Zdarzenia z okresu testów, które telefon wyśle ponownie, są po cichu ignorowane. Odpowiedź: `{ok: true, events, real_devices, pending_enrollments}`; ciało może mieć do 256 MB |
| `POST /api/demo/inject-fake` | `{variant: "bad_sig" \| "unknown_author" \| "unauthorized"}` | serwer sam poddaje fałszywkę własnej weryfikacji (do pokazu w panelu) |

Odpowiedź na polecenie: `200 {ok: true}` albo `4xx {ok: false, error: "kod", message: "po polsku"}`. Wynik polecenia widać w następnym stanie z WebSocket.

## 4. Kształt stanu

Plik `web/src/api/types.ts` jest kopią tej sekcji; struktury Rust (`sz-domain::dto`) serializują się dokładnie do tego kształtu.

```ts
type Id = number;
type Product = 'water' | 'food' | 'meds' | 'fuel' | 'blankets' | 'generator';
type Urgency = 'critical' | 'high' | 'normal' | 'low';
type Via = 'local' | 'server' | 'nearby' | 'lan' | 'sim' | 'http';

/** Wiek i źródło — obowiązkowe przy każdej informacji pokazywanej użytkownikowi. */
type Info = { at_ms: number; author: string; author_label: string; via: Via; via_label?: string };

type State = {
  rev: number; now_ms: number; scenario: { name: string; bbox: [number, number, number, number] };
  products: { product: Product; label: string; unit_label: string }[];
  sites: Site[]; needs: Need[]; orders: Order[]; offers: Offer[];
  carriers: Carrier[]; vehicles: Vehicle[];
  stock: StockRow[]; forecasts: Forecast[]; obstructions: Obstruction[];
  plan: PlanDraft | null; feed: FeedItem[]; devices: DeviceInfo[]; stats: Stats;
  enrollments: Enrollment[];
  announcements: { text: string; alarm: boolean; info: Info }[];  // komunikaty sztabu, od najnowszego, max 20
};
type Enrollment = { code: string; label: string; author: string; requested_at_ms: number };

type Site = { id: Id; kind: 'hospital' | 'aid_point' | 'shelter' | 'water_point' | 'warehouse';
  name: string; lat: number; lon: number; contact?: string;
  status?: { avail: 'open' | 'limited' | 'full' | 'closed'; lacking: Product[]; note?: string; free_places?: number; info: Info } };

type Need = { id: string; site_id: Id; product: Product; qty: number; lasts_min: number; life_threat: boolean;
  depletes_at_ms: number; urgency: Urgency; state: 'open' | 'ordered' | 'delivered' | 'superseded';
  order_id?: Id; note?: string; info: Info; bytes: number };

type OrderState = 'unassigned' | 'offered' | 'awaiting_driver' | 'confirmed' | 'picked_up'
  | 'delivered' | 'closed' | 'cancelled';
type Order = { id: Id; version: number; kind: 'delivery' | 'transfer'; need_id?: string; product: Product; qty: number;
  from_site?: Id; to_site: Id; deadline_ms: number; urgency: Urgency; state: OrderState;
  vehicle_id?: Id; carrier_id?: Id; offer_id?: Id; why?: string; eta_ms?: number;
  waiting_since_ms?: number; can_duplicate: boolean; duplicate_pending: boolean;
  history: { at_ms: number; text: string }[] };

type Offer = { id: Id; order_id: Id; carrier_id: Id; vehicle_id: Id; from_site: Id;
  issued_at_ms: number; expires_at_ms: number; state: 'pending' | 'accepted' | 'rejected' | 'expired'; why: string };

type Carrier = { id: Id; name: string };
type Vehicle = { id: Id; carrier_id: Id; name: string; driver_name: string; capacity: number; available: boolean;
  pos?: { lat: number; lon: number; info: Info }; last_contact_ms?: number;
  queue: Id[]; pending: Id[]; route?: [number, number][] };

type StockRow = { site_id: Id; product: Product; qty: number; reserved: number; available: number; info: Info };
type Forecast = { subject: 'warehouse' | 'facility'; site_id: Id; product: Product;
  depletes_at_ms: number | null; rate_per_h: number; series: [number, number][];
  alert: 'none' | 'warn' | 'critical'; hint?: string };

type Obstruction = { edge_id: number; kind: 'blocked' | 'flooded' | 'bridge_out' | 'accident' | 'debris';
  lat: number; lon: number; line: [number, number][]; credibility: number;
  level: 'unconfirmed' | 'probable' | 'confirmed'; confirmations: number; denials: number;
  expires_at_ms: number; blocks_routing: boolean; info: Info };

type PlanDraft = { id: number; computed_at_ms: number; elapsed_ms: number; iterations: number; cost: number;
  trigger: string; items: PlanItem[]; unassigned: { key: string; reason: string }[];
  routes: { vehicle_id: Id; line: [number, number][]; stops: { key: string; kind: 'pickup' | 'dropoff'; site_id: Id; eta_ms: number }[] }[] };
type PlanItem = { key: string; order_id?: Id; need_id?: string; product: Product; qty: number;
  to_site: Id; from_site: Id; vehicle_id: Id; carrier_id: Id; eta_ms: number; late_min: number;
  why: string; change: 'new' | 'kept' | 'moved'; frozen: boolean; approved: boolean };

type FeedItem = { id: number; at_ms: number; level: 'info' | 'warn' | 'alert'; text: string; ref?: string };
type DeviceInfo = { device: string; label: string; kind: 'server' | 'phone' | 'sim'; last_seen_ms: number };
/** bytes_* = na łączu (po kompresji); raw_bytes = przed kompresją; json_equiv_bytes = gdyby to był JSON. */
type Stats = { events_total: number; bytes_in: number; bytes_out: number; raw_bytes: number; json_equiv_bytes: number;
  rejected: { malformed: number; unknown_author: number; bad_signature: number; revoked: number;
              unauthorized: number; wrong_scope: number; expired: number } };

type Hop = { from: string; to: string; from_label: string; to_label: string; transport: Via;
  bytes: number; raw_bytes: number; events: number; rejected: number; at_ms: number;
  sample: { ref: string; kind: string; bytes: number }[] };

type WsMsg = { t: 'state'; state: State } | { t: 'hop'; hop: Hop } | { t: 'rejected'; reason: string; via: Via; at_ms: number };
```

Uwagi:

- Współrzędne w polach `line`, `route` i podobnych mają kolejność **[lat, lon]**. `Obstruction.credibility` jest w skali 0..1.
- `Forecast.series`: 12 punktów `[czas_ms, wartość]` co godzinę od teraz; dla magazynu wartość to dostępna ilość, dla placówki godziny do wyczerpania. Gdy nie ma terminu wyczerpania (`depletes_at_ms = null`), `series` jest **pusta** (same zera znaczyłyby „wyczerpane”); w pozostałych przypadkach ma dokładnie 12 punktów.
- Serwer zawsze wysyła **pełny stan**. Przy skali demo to kilkadziesiąt KB w sieci lokalnej, a klient nie musi składać zmian.
- `PlanItem.frozen = true` to przydziały już zatwierdzone, pokazane w planie dla kontekstu; `approved = false` to pozycje czekające na kliknięcie sztabu.
- Raporty przeskoków serwer rozsyła w kolejności `at_ms`, także gdy przyszły hurtem z jednej synchronizacji.

## 5. Orkiestracja

| Wyzwalacz | Reakcja |
|---|---|
| Nowa potrzeba, zmiana stanu zlecenia, zmiana stanów magazynu, nowe albo wygasłe utrudnienie blokujące, zmiana dostępności pojazdu | po 300 ms ciszy: macierz czasów → `Problem` → planista → `PlanDraft` |
| `plan/approve` | dla każdej pozycji: `OrderSet` (nowe zlecenie albo wersja + 1), `OfferIssued` z `timeout_s` według pilności |
| `OfferAnswered{ACCEPT}` | `Proposal{ADD}` dla pojazdu z ofertą; `why` jako kody z planu (`WhySpec`) |
| `OfferAnswered{REJECT}` albo wygaśnięcie | wykluczenie przewoźnika dla zlecenia → przeliczenie; przy `auto_reoffer` nowa oferta bez kliknięcia; wpis w `feed` |
| `ProposalAnswer{accept: false}` | wykluczenie pojazdu → przeliczenie jak wyżej |
| Próg braku kontaktu z kierowcą | `Order.can_duplicate = true`; dla krytycznych wpis `alert` w `feed` |
| Druga akceptacja po zdublowaniu | `Proposal{CANCEL}` dla przegranego |
| `OrderProgress{PICKED_UP}` | zmniejszenie stanu magazynu w projekcji |
| `DeliveryConfirmed` | zlecenie `closed`, potrzeba `delivered`, aktualizacja prognozy |

Planista nigdy nie emituje zdarzeń sam. Zdarzenia powstają po decyzji człowieka (zatwierdzenie) albo z jawnie włączonej reguły (`auto_reoffer`).

## 6. Odporność

- **Restart:** stan po odtworzeniu z dziennika jest identyczny ze stanem sprzed zatrzymania (porównanie `GET /api/state` bez `now_ms` i `rev`). Podpowiedź planu nie jest zapisywana; liczy się na nowo. Wyjątek: kanał zdarzeń (`feed`), lista urządzeń (`devices`) i liczniki (`stats`) żyją tylko w pamięci i po restarcie zaczynają od pustych — nie wchodzą do porównania.
- **Idempotencja:** to samo zdarzenie przysłane dowolną liczbę razy, dowolnymi drogami, daje jeden wiersz i jeden skutek.
- **Trwałość:** zapis zdarzenia w SQLite (WAL, `synchronous = NORMAL`) następuje przed potwierdzeniem żądania.
- **Brak sieci zewnętrznej:** serwer nie wykonuje żadnych połączeń wychodzących.

## 7. Kontrakty crate'ów

```rust
// sz-core
pub type AuthorId = [u8; 8];
pub struct Keypair;                       // from_seed([u8;32]), public() -> [u8;32], author_id() -> AuthorId
pub fn demo_seed(demo_seed: &str, role: Role, subject_id: u32) -> [u8; 32];
pub struct Hlc(pub u64);                  // wall_ms(), counter()
pub struct HlcClock;                      // now(wall_ms) -> Hlc, observe(remote, wall_ms)
pub enum Scope { Mesh, Direct, Server }   // Direct: tylko autor → serwer (stany magazynów)
pub enum Origin { Local, Mesh, Gateway }  // Mesh: odrzuca Direct i Server; Gateway (HTTP od telefonu): odrzuca Server
pub enum Reject { Malformed, UnknownAuthor, BadSignature, Revoked, Unauthorized, WrongScope, Expired }
pub struct Verified { pub author: AuthorId, pub seq: u64, pub hlc: Hlc, pub ttl_s: u32,
                      pub payload: Payload, pub class: u8, pub scope: Scope, pub raw: SignedEvent }
pub fn sign_event(kp: &Keypair, seq: u64, hlc: Hlc, ttl_s: u32, payload: Payload) -> SignedEvent;
pub struct Trust;                         // new(hq_pubkey), verify(&SignedEvent, now_ms, Origin) -> Result<Verified, Reject>,
                                          // apply(&Verified)  — przyjmuje KeyGrant i KeyRevoked
pub fn class_of(p: &Payload) -> u8;
pub fn scope_of(p: &Payload) -> Scope;
pub fn default_ttl_s(p: &Payload, demo: bool) -> u32;

// sz-sync
pub struct RangeSet;                      // insert(seq), contains(seq), to_pairs(), from_pairs()
pub struct Have;                          // BTreeMap<AuthorId, RangeSet>; to_proto(), from_proto()
pub enum Via { Local, Server, Nearby, Lan, Sim, Http }
pub struct StoredEvent { pub v: Verified, pub via: Via, pub received_ms: u64 }
pub trait EventStore: Send {
    fn insert(&mut self, v: &Verified, via: Via, now_ms: u64) -> anyhow::Result<bool>;   // true = nowe
    fn have(&self) -> Have;
    fn missing_for(&self, peer: &Have, now_ms: u64, max_bytes: usize) -> Vec<SignedEvent>; // zakres mesh, wg priorytetu
    fn next_seq(&self, author: AuthorId) -> u64;
    fn replay(&self, f: &mut dyn FnMut(&StoredEvent));                                     // rosnąco wg (hlc, author, seq)
    fn purge_author_after(&mut self, author: AuthorId, last_valid_seq: u64) -> anyhow::Result<()>;
}
pub struct SqliteStore;  pub struct MemStore;
pub struct Node { pub trust: Trust, pub store: Box<dyn EventStore>, pub clock: HlcClock, pub device: [u8; 8], pub label: String }
impl Node {
    pub fn ingest(&mut self, ev: SignedEvent, via: Via, origin: Origin, now_ms: u64) -> Result<Option<Verified>, Reject>;
    pub fn emit(&mut self, kp: &Keypair, payload: Payload, now_ms: u64) -> Verified;
}
pub struct Session;                       // start(&Node) -> Frame; on_frame(&mut Node, Frame, Via, now_ms) -> SessionOut
pub fn handle_sync(node: &mut Node, req: SyncRequest, now_ms: u64) -> (SyncResponse, Vec<Verified>, Vec<HopReport>);

// sz-domain  (zależy od: sz-core, sz-sync, typów sz-planner; nie zależy od sz-routing)
pub trait TravelTimes { fn matrix(&self, points: &[(f64, f64)]) -> Vec<Vec<u32>>; }   // implementuje serwer nad Graph
pub enum Due { OfferExpired { offer_id: u32 }, DriverSilent { order_id: u32 } }
pub struct Scenario;                      // wczytany data/scenario/warszawa.json
pub fn seed_events(s: &Scenario) -> Vec<(Role, u32, Payload)>;
pub struct World;                         // new(&Scenario), apply(&StoredEvent), tick(now_ms) -> Vec<Due>,
                                          // snapshot(now_ms, plan, ...) -> dto::State,
                                          // planning_problem(now_ms, &dyn TravelTimes, &Params) -> Problem
pub mod forecast { pub fn forecast(w: &World, plan: Option<&Plan>, now_ms: u64) -> Vec<dto::Forecast>; }
pub fn urgency(left_min: i64, life_threat: bool) -> Urgency;

// sz-routing
pub struct Graph;                         // load(&[u8]), nearest_node(lat, lon), nearest_edge(lat, lon),
                                          // route(from, to, &blocked) -> Option<Route>, matrix(&nodes, &blocked) -> Vec<Vec<u32>>
pub struct Route { pub secs: u32, pub meters: u32, pub edges: Vec<u32>, pub line: Vec<(f64, f64)> }
```

Sygnatury są wiążące co do nazw i sensu. Drobne korekty typów zgłasza się orkiestratorowi (rozdz. 09, sekcja 5).

## 8. Ewidencja magazynów

Serwer jest **systemem, który zna stan magazynów**: jedynym miejscem, gdzie wiadomo, gdzie jest towar. Z tej wiedzy korzysta planista, prognoza i zlecanie przewozu firmom.

| Pytanie | Skąd odpowiedź |
|---|---|
| Ile jest w magazynie? | Ostatni `StockSet` (stan bezwzględny, z wiekiem i autorem), pomniejszony o odbiory i powiększony o przyjęte przesunięcia od tego czasu |
| Ile jest wolne? | stan − rezerwacje zleceń w toku (rozdz. 04, sekcja 8) |
| Gdzie jest najbliżej celu? | magazyny z dostępnym towarem posortowane czasem dojazdu po grafie, z pominięciem blokad |
| Na ile wystarczy? | prognoza wyczerpania (rozdz. 04, sekcja 9) |

**Skąd biorą się zmiany stanu:**

| Źródło | Mechanizm |
|---|---|
| Stan początkowy | scenariusz, jako zdarzenia `StockSet` sztabu |
| Inwentaryzacja, korekta, przyjęcie towaru z zewnątrz | **magazynier w aplikacji mobilnej** → `StockSet` (własny klucz, tylko własny magazyn); sztab może skorygować z panelu |
| Wydanie | automatycznie, gdy kierowca zgłosi „Odebrano” |
| Przyjęcie z innego magazynu | automatycznie, gdy przesunięcie zostanie dostarczone |

Stan prowadzi **magazynier** — osobna rola z własnym kluczem, nadawana przez sztab jak pozostałe. Jego zdarzenia `StockSet` mają zakres „bezpośredni”: idą z jego telefonu prosto na serwer i nigdy przez cudze telefony. Docelowo to samo zdarzenie może wystawiać integracja z systemem magazynowym.

**Zlecanie przewozu firmom — trzy drogi do tej samej oferty:**

1. **Z potrzeby placówki:** planista sam wybiera magazyn i pojazd; sztab zatwierdza.
2. **Ręcznie („Zleć przewóz”):** sztab podaje produkt, ilość i cel. System pokazuje, gdzie jest towar (`GET /api/stock/sources`), proponuje magazyn i przewoźnika; sztab zatwierdza.
3. **Przesunięcie między magazynami:** z alertu prognozy („W2: woda za ok. 9 h. Najbliższy zapas: W5”) jednym kliknięciem powstaje zlecenie z W5 do W2.

W każdej drodze firma dostaje ofertę z punktem odbioru, produktem, ilością, celem i terminem.

**Poufność:** stany magazynów nie opuszczają serwera (zakres „serwer”). Firma widzi wyłącznie punkt odbioru i ładunek własnych ofert. Mieszkaniec nie widzi magazynów w ogóle. To ograniczenie dotyczy poleceń i `GET /api/stock/sources` (dla aktora `carrier:<id>`); `GET /api/state` jest widokiem sztabu i zwraca pełny stan niezależnie od `X-Actor` (sekcja 3).

## 9. Nadawanie ról

Rola nie jest wybierana przez użytkownika. Nadaje ją sztab, a jej jedynym nośnikiem jest `KeyGrant`.

```mermaid
sequenceDiagram
  participant U as Urządzenie
  participant S as Serwer
  participant H as Sztab (panel)
  U->>U: generuje parę kluczy (klucz prywatny nie opuszcza urządzenia)
  U->>S: POST /v1/enroll {pubkey, label} → kod, np. 7F3A-91C2
  S-->>H: „Urządzenie czeka na rolę: 7F3A-91C2”
  H->>S: Nadaj: kierowca, pojazd K3 (po sprawdzeniu kodu z ekranu urządzenia)
  S->>S: KeyGrant podpisany przez sztab
  S-->>U: przy synchronizacji; aplikacja przechodzi w rolę kierowcy
```

- Rejestracja odbywa się **przed kryzysem i przy łączności z serwerem**. Prośba nie jest zdarzeniem i nie podróżuje meshem (nieznany autor byłby odrzucony); czeka w tabeli pomocniczej serwera.
- Do chwili nadania urządzenie jest mieszkańcem.
- Jeden klucz to jedna rola i jeden podmiot. Osoba pełniąca dwie funkcje ma dwa urządzenia albo dwa nadania; ról nie łączy się w jednym kluczu.
- Odebranie roli: `KeyRevoked`.

**Uproszczenie demo:** telefony są przygotowane przed pokazem przez „aktywację demo” (rozdz. 07, sekcja 6): klucze wyprowadzone z frazy scenariusza, nadania załadowane ze scenariuszem. Na ekranie widać to jako „Rola nadana przez sztab: Kierowca K3”. Prawdziwa rejestracja z diagramu jest w zakresie „powinno być”.

**Rozdzielenie ról docelowo:** dwie dystrybucje z jednego kodu — aplikacja publiczna (mieszkaniec i placówka, docelowo moduł mObywatela) i aplikacja floty (kierowca). W MVP jest jedna aplikacja, a o widoku decyduje wyłącznie nadanie.
