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
| `--listen` | `0.0.0.0:8080` | adres nasłuchu |
| `--db` | `var/sztafeta.db` | plik SQLite |
| `--data` | `data` | scenariusz, graf, kafle |
| `--web` | `web/dist` | zbudowany panel |
| `--demo-timeouts` | `true` | krótkie czasy ofert i dublowania |
| `--auto-reoffer` | `true` | automatyczna oferta do kolejnego przewoźnika |
| `--planner-ms` | `1500` | limit planisty |

## 2. Endpointy dla urządzeń (protobuf)

| Metoda i ścieżka | Ciało → odpowiedź | Opis |
|---|---|---|
| `POST /v1/sync` | `SyncRequest` → `SyncResponse` | Synchronizacja i **wejście dla bram**: brama wysyła tu wszystko, co zebrała z meshu, razem z raportami przeskoków. Idempotentne. |
| `GET /v1/bootstrap` | → JSON `{hq_pubkey, graph_sha256, tiles_bytes, server_ms, proto}` | Sprawdzenie zgodności danych i zegara |
| `GET /data/graph/warszawa.szg` | plik | graf drogowy |
| `GET /data/tiles/warszawa.pmtiles` | plik, obsługa `Range` | kafle dla panelu |
| `GET /data/map-assets/*` | pliki | czcionki i ikony map |

`POST /v1/sync` przyjmuje ciało do 1 MB. Błędy pojedynczych zdarzeń nie odrzucają całej paczki; ich liczba wraca w `rejected`.

## 3. API panelu (JSON)

Aktora wskazuje nagłówek `X-Actor`: `hq` albo `carrier:<id>`. W MVP nie ma logowania; rolę wybiera się w panelu. Serwer podpisuje wynikowe zdarzenia kluczem odpowiedniej roli.

| Metoda i ścieżka | Ciało | Skutek |
|---|---|---|
| `GET /api/state` | — | pełny stan (`State`) |
| `GET /api/ws` (WebSocket) | — | strumień wiadomości `WsMsg` |
| `POST /api/plan/recompute` | — | wymusza przeliczenie |
| `POST /api/plan/approve` | `{keys: string[]}` albo `{all: true}` | zatwierdza pozycje podpowiedzi: `OrderSet` + `OfferIssued` |
| `POST /api/orders` | `{to_site, product, qty, deadline_min, critical}` | zlecenie ręczne |
| `POST /api/orders/:id/cancel` | — | `OrderSet` CANCELLED, w razie potrzeby `Proposal` CANCEL |
| `POST /api/orders/:id/duplicate` | — | druga propozycja dla innego pojazdu |
| `POST /api/offers/:id/answer` | `{accept: bool}` | `OfferAnswered`; wymaga `carrier:<id>` właściciela oferty |
| `POST /api/vehicles/:id/availability` | `{available: bool}` | `VehicleAvailability` |
| `POST /api/sites/:id/status` | `{avail, lacking, note}` | `SiteStatusSet` podpisany przez sztab |
| `POST /api/stock` | `{site_id, product, qty}` | `StockSet` |
| `POST /api/obstructions` | `{lat, lon, kind, passable}` | `ObstructionObs` sztabu (przyciągnięte do najbliższego odcinka) |
| `POST /api/keys/revoke` | `{author}` | `KeyRevoked` |
| `POST /api/announcements` | `{text, alarm}` | `Announcement` |
| `POST /api/demo/reset` | — | czyści dziennik i ładuje scenariusz od nowa |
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
};

type Site = { id: Id; kind: 'hospital' | 'aid_point' | 'shelter' | 'water_point' | 'warehouse';
  name: string; lat: number; lon: number; contact?: string;
  status?: { avail: 'open' | 'limited' | 'full' | 'closed'; lacking: Product[]; note?: string; info: Info } };

type Need = { id: string; site_id: Id; product: Product; qty: number; lasts_min: number; life_threat: boolean;
  depletes_at_ms: number; urgency: Urgency; state: 'open' | 'ordered' | 'delivered' | 'superseded';
  order_id?: Id; note?: string; info: Info; bytes: number };

type OrderState = 'unassigned' | 'offered' | 'awaiting_driver' | 'confirmed' | 'picked_up'
  | 'delivered' | 'closed' | 'cancelled';
type Order = { id: Id; version: number; need_id?: string; product: Product; qty: number;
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
type Stats = { events_total: number; bytes_in: number; bytes_out: number; json_equiv_bytes: number;
  rejected: { malformed: number; unknown_author: number; bad_signature: number; revoked: number;
              unauthorized: number; wrong_scope: number; expired: number } };

type Hop = { from: string; to: string; from_label: string; to_label: string; transport: Via;
  bytes: number; events: number; rejected: number; at_ms: number;
  sample: { ref: string; kind: string; bytes: number }[] };

type WsMsg = { t: 'state'; state: State } | { t: 'hop'; hop: Hop } | { t: 'rejected'; reason: string; via: Via; at_ms: number };
```

Uwagi:

- Serwer zawsze wysyła **pełny stan**. Przy skali demo to kilkadziesiąt KB w sieci lokalnej, a klient nie musi składać zmian.
- `PlanItem.frozen = true` to przydziały już zatwierdzone, pokazane w planie dla kontekstu; `approved = false` to pozycje czekające na kliknięcie sztabu.
- Raporty przeskoków serwer rozsyła w kolejności `at_ms`, także gdy przyszły hurtem z jednej synchronizacji.

## 5. Orkiestracja

| Wyzwalacz | Reakcja |
|---|---|
| Nowa potrzeba, zmiana stanu zlecenia, zmiana stanów magazynu, nowe albo wygasłe utrudnienie blokujące, zmiana dostępności pojazdu | po 300 ms ciszy: macierz czasów → `Problem` → planista → `PlanDraft` |
| `plan/approve` | dla każdej pozycji: `OrderSet` (nowe zlecenie albo wersja + 1), `OfferIssued` z `timeout_s` według pilności |
| `OfferAnswered{ACCEPT}` | `Proposal{ADD}` dla pojazdu z ofertą; `why` z planu |
| `OfferAnswered{REJECT}` albo wygaśnięcie | wykluczenie przewoźnika dla zlecenia → przeliczenie; przy `auto_reoffer` nowa oferta bez kliknięcia; wpis w `feed` |
| `ProposalAnswer{accept: false}` | wykluczenie pojazdu → przeliczenie jak wyżej |
| Próg braku kontaktu z kierowcą | `Order.can_duplicate = true`; dla krytycznych wpis `alert` w `feed` |
| Druga akceptacja po zdublowaniu | `Proposal{CANCEL}` dla przegranego |
| `OrderProgress{PICKED_UP}` | zmniejszenie stanu magazynu w projekcji |
| `DeliveryConfirmed` | zlecenie `closed`, potrzeba `delivered`, aktualizacja prognozy |

Planista nigdy nie emituje zdarzeń sam. Zdarzenia powstają po decyzji człowieka (zatwierdzenie) albo z jawnie włączonej reguły (`auto_reoffer`).

## 6. Odporność

- **Restart:** stan po odtworzeniu z dziennika jest identyczny ze stanem sprzed zatrzymania (porównanie `GET /api/state` bez `now_ms` i `rev`). Podpowiedź planu nie jest zapisywana; liczy się na nowo.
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
pub enum Scope { Mesh, Server }
pub enum Origin { Local, Peer }           // Peer: mesh albo brama — zakres Server jest wtedy odrzucany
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
