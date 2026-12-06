// Własność: powłoka serwera (paczka R6). Aktor stanu: jedyny właściciel `Node` i `World`.
//
// Jedno zadanie tokio trzyma `Core` i obsługuje polecenia z kanału `Cmd`. Nic poza aktorem nie
// dotyka `Node`, `World` ani dziennika. Reszta serwera rozmawia z nim przez `AppHandle`.

// Część publicznego API jest przeznaczona dla paczki R7 i nie jest jeszcze używana.

use std::collections::{BTreeMap, BTreeSet, HashMap, HashSet, VecDeque};
use std::panic::{catch_unwind, AssertUnwindSafe};
use std::path::PathBuf;
use std::sync::Arc;
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

use prost::Message;
use serde_json::Value;
use sha2::{Digest, Sha256};
use sz_core::pb::{HopReport, SyncRequest, Transport};
use sz_core::{demo_seed, AuthorId, Keypair, Payload, Reject, Role, Trust, Verified};
use sz_domain::{dto, seed_events, Scenario, SnapshotExtras, World};
use sz_planner::Plan;
use sz_routing::Graph;
use sz_sync::{Node, SqliteStore, StoredEvent, Via as SyncVia};
use tokio::sync::{broadcast, mpsc, oneshot};

use crate::config::Config;
use crate::enroll::{AddOutcome, EnrollStore, EnrollmentRow};
use crate::error::{ApiError, ApiResult};
use crate::travel::GraphTravel;
use crate::{commands, orchestrator};

/// Wersja protokołu zgłaszana w `GET /v1/bootstrap`.
pub const PROTO_VERSION: u32 = 1;
/// Wersja wspólnego słownika kompresji (`proto/dict-v1.bin`).
pub const DICT_VERSION: u32 = 1;
/// Najmniejszy odstęp między kolejnymi wiadomościami `state` dla WebSocketu.
pub const BROADCAST_MIN_MS: u64 = 200;
/// Ile pozycji `feed` trzymamy.
pub const FEED_MAX: usize = 200;

pub fn now_ms() -> u64 {
    SystemTime::now().duration_since(UNIX_EPOCH).map(|d| d.as_millis() as u64).unwrap_or(0)
}

// ───────────────────────── Polecenia ─────────────────────────

/// Kto wydaje polecenie panelu (nagłówek `X-Actor`).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Actor {
    Hq,
    Carrier(u32),
}

/// Trasy poleceń panelu ze spec 05 §3 (R6 tylko je rejestruje, logikę robi R7 w `commands.rs`).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum PanelRoute {
    PlanRecompute,
    PlanApprove,
    OrderCreate,
    StockSources,
    EnrollGrant,
    EnrollReject,
    OrderCancel,
    OrderDuplicate,
    OfferAnswer,
    VehicleAvailability,
    SiteStatus,
    StockSet,
    Obstruction,
    KeyRevoke,
    Announcement,
    DemoReset,
    DemoSnapshot,
    DemoRestore,
    DemoInjectFake,
}

impl PanelRoute {
    pub fn name(self) -> &'static str {
        match self {
            PanelRoute::PlanRecompute => "plan/recompute",
            PanelRoute::PlanApprove => "plan/approve",
            PanelRoute::OrderCreate => "orders",
            PanelRoute::StockSources => "stock/sources",
            PanelRoute::EnrollGrant => "enrollments/grant",
            PanelRoute::EnrollReject => "enrollments/reject",
            PanelRoute::OrderCancel => "orders/cancel",
            PanelRoute::OrderDuplicate => "orders/duplicate",
            PanelRoute::OfferAnswer => "offers/answer",
            PanelRoute::VehicleAvailability => "vehicles/availability",
            PanelRoute::SiteStatus => "sites/status",
            PanelRoute::StockSet => "stock",
            PanelRoute::Obstruction => "obstructions",
            PanelRoute::KeyRevoke => "keys/revoke",
            PanelRoute::Announcement => "announcements",
            PanelRoute::DemoReset => "demo/reset",
            PanelRoute::DemoSnapshot => "demo/snapshot",
            PanelRoute::DemoRestore => "demo/restore",
            PanelRoute::DemoInjectFake => "demo/inject-fake",
        }
    }
}

/// Polecenie panelu w formie surowej: R7 parsuje `body` i `query` według trasy.
#[derive(Debug, Clone)]
pub struct PanelReq {
    pub actor: Actor,
    pub route: PanelRoute,
    /// Parametr ścieżki (`:id` albo `:code`), jeśli trasa go ma.
    pub id: Option<String>,
    pub query: HashMap<String, String>,
    /// Ciało JSON; `Value::Null`, gdy puste.
    pub body: Value,
}

pub enum Cmd {
    /// Pełny stan dla `GET /api/state` i WebSocketu.
    State { reply: oneshot::Sender<dto::State> },
    /// `POST /v1/sync`; odpowiedź to gotowy `SyncResponse` w protobuf.
    Sync { req: SyncRequest, bytes_in: usize, reply: oneshot::Sender<ApiResult<Vec<u8>>> },
    /// `POST /v1/enroll`; odpowiedź to kod.
    Enroll { pubkey: [u8; 32], label: String, reply: oneshot::Sender<ApiResult<String>> },
    /// Polecenie panelu delegowane do `commands::handle_panel` (R7).
    Panel { req: PanelReq, reply: oneshot::Sender<ApiResult<Value>> },
    /// Wiadomość wewnętrzna zadań R7 (np. wynik planisty), obsługa w `orchestrator::on_internal`.
    Internal(orchestrator::Internal),
}

/// Dane stałe po starcie, potrzebne do `GET /v1/bootstrap` bez pytania aktora.
#[derive(Debug, Clone)]
pub struct BootInfo {
    pub hq_pubkey: String,
    pub graph_sha256: Option<String>,
    pub tiles_bytes: Option<u64>,
    pub proto: u32,
    pub dict: u32,
}

/// Uchwyt do aktora, klonowany do handlerów HTTP.
#[derive(Clone)]
pub struct AppHandle {
    pub tx: mpsc::Sender<Cmd>,
    /// Gotowe wiadomości `WsMsg` jako tekst JSON (serializowane raz).
    pub ws: broadcast::Sender<Arc<str>>,
    pub boot: Arc<BootInfo>,
    pub cfg: Arc<Config>,
}

impl AppHandle {
    /// Wysyła polecenie i czeka na odpowiedź. Gdy aktor nie żyje albo polecenie się przewróciło: 503.
    pub async fn ask<T>(&self, make: impl FnOnce(oneshot::Sender<T>) -> Cmd) -> ApiResult<T> {
        let (tx, rx) = oneshot::channel();
        self.tx.send(make(tx)).await.map_err(|_| ApiError::unavailable())?;
        rx.await.map_err(|_| ApiError::unavailable())
    }

    pub fn subscribe(&self) -> broadcast::Receiver<Arc<str>> {
        self.ws.subscribe()
    }
}

// ───────────────────────── Rdzeń aktora ─────────────────────────

/// Całość stanu aktora. Pola są publiczne, żeby R7 mogła je czytać i zmieniać w hakach;
/// poza aktorem `Core` nie istnieje.
pub struct Core {
    pub cfg: Arc<Config>,
    pub scenario: Arc<Scenario>,
    pub node: Node,
    pub world: World,
    /// Klucz sztabu (tryb demo: z frazy scenariusza).
    pub hq: Keypair,
    pub graph: Option<Arc<Graph>>,
    /// Bieżąca podpowiedź planu (nie jest zapisywana; po restarcie liczy się na nowo).
    pub plan: Option<Plan>,
    pub plan_id: u32,
    pub plan_trigger: String,
    pub plan_computed_at_ms: u64,
    /// Klucze pozycji planu zatwierdzone przez sztab.
    pub plan_approved: Vec<String>,
    pub feed: VecDeque<dto::FeedItem>,
    feed_seq: u64,
    pub devices: BTreeMap<String, dto::DeviceInfo>,
    pub stats: dto::Stats,
    pub enrollments: EnrollStore,
    /// Numery zleceń, ofert i propozycji sprzed ostatniego `demo/reset` (order, offer, proposal).
    pub id_floor: (u32, u32, u32),
    pub rev: u64,
    dirty: bool,
    /// Stan orkiestracji (liczniki odroczeń, cache tras, pamięć podpowiedzi).
    pub orch: orchestrator::Orch,
    /// Własny nadawca do aktora (dla zadań R7, np. wynik z `spawn_blocking`).
    pub tx: mpsc::Sender<Cmd>,
    ws: broadcast::Sender<Arc<str>>,
}

/// To, co przeżywa `Core::reset_journal` (urządzenia prawdziwe i numeracja).
struct Survivors {
    /// `KeyGrant` i `KeyRevoked` dotyczące kluczy prawdziwych, w kolejności numerów sztabu.
    grants: Vec<Payload>,
    revokes: Vec<Payload>,
    /// Zdarzenia podpisane kluczami prawdziwymi (dosłownie, w kolejności `(hlc, author, seq)`).
    events: Vec<StoredEvent>,
    /// Najwyższy dotychczasowy numer każdego autora innego niż prawdziwy (sztab i klucze demo).
    floors: BTreeMap<AuthorId, u64>,
    /// Oczekujące prośby o rolę.
    pending: Vec<EnrollmentRow>,
    /// Polecenia operatora z panelu (komunikaty, utrudnienia sztabu), jeszcze nieprzeterminowane.
    /// Ani scenariusz, ani symulator ich nie wydają, więc reset demo nie powinien ich kasować.
    operator: Vec<StoredEvent>,
}

/// Nazwa przyczyny odrzucenia, taka jak pole w `Stats.rejected`.
pub fn reject_name(r: Reject) -> &'static str {
    match r {
        Reject::Malformed => "malformed",
        Reject::UnknownAuthor => "unknown_author",
        Reject::BadSignature => "bad_signature",
        Reject::Revoked => "revoked",
        Reject::Unauthorized => "unauthorized",
        Reject::WrongScope => "wrong_scope",
        Reject::Expired => "expired",
    }
}

/// Krótka nazwa rodzaju zdarzenia do próbek w raportach przeskoków.
pub fn payload_kind(p: &Payload) -> &'static str {
    match p {
        Payload::KeyGrant(_) => "key_grant",
        Payload::KeyRevoked(_) => "key_revoked",
        Payload::SiteUpsert(_) => "site_upsert",
        Payload::SiteStatus(_) => "site_status",
        Payload::Need(_) => "need",
        Payload::Order(_) => "order",
        Payload::Proposal(_) => "proposal",
        Payload::ProposalAnswer(_) => "proposal_answer",
        Payload::OrderProgress(_) => "order_progress",
        Payload::DeliveryConfirmed(_) => "delivery_confirmed",
        Payload::Obstruction(_) => "obstruction",
        Payload::Chat(_) => "chat",
        Payload::Announcement(_) => "announcement",
        Payload::Beacon(_) => "beacon",
        Payload::StockSet(_) => "stock_set",
        Payload::OfferIssued(_) => "offer_issued",
        Payload::OfferAnswered(_) => "offer_answered",
        Payload::VehicleAvail(_) => "vehicle_avail",
    }
}

fn graph_path(cfg: &Config) -> PathBuf {
    cfg.data.join("graph").join("warszawa.szg")
}

fn tiles_path(cfg: &Config) -> PathBuf {
    cfg.data.join("tiles").join("warszawa.pmtiles")
}

impl Core {
    /// Otwiera dziennik, ładuje scenariusz i graf, odtwarza `World`.
    /// Zero połączeń wychodzących: wszystko z lokalnych plików.
    pub fn open(
        cfg: Arc<Config>,
        tx: mpsc::Sender<Cmd>,
        ws: broadcast::Sender<Arc<str>>,
    ) -> anyhow::Result<(Core, BootInfo)> {
        let sc_path = cfg.data.join("scenario").join(&cfg.scenario);
        let scenario = Scenario::load(&sc_path)
            .map_err(|e| anyhow::anyhow!("nie można wczytać scenariusza {}: {e}", sc_path.display()))?;
        tracing::info!("scenariusz „{}”: {} punktów, {} pojazdów", scenario.name, scenario.sites.len(), scenario.vehicles.len());

        let hq = Keypair::from_seed(demo_seed(&scenario.demo_seed, Role::Hq, 0));

        if let Some(dir) = cfg.db.parent() {
            if !dir.as_os_str().is_empty() {
                std::fs::create_dir_all(dir)
                    .map_err(|e| anyhow::anyhow!("nie można utworzyć katalogu dziennika {}: {e}", dir.display()))?;
            }
        }
        let store = SqliteStore::open(&cfg.db)
            .map_err(|e| anyhow::anyhow!("nie można otworzyć dziennika {}: {e}", cfg.db.display()))?;
        let enrollments = EnrollStore::open(&cfg.db)?;
        let id_floor = enrollments.id_floors()?;

        let device = {
            let h = Sha256::digest([hq.public().as_slice(), b"sztafeta-server"].concat());
            let mut d = [0u8; 8];
            d.copy_from_slice(&h[..8]);
            d
        };
        let node = Node {
            trust: Trust::new(hq.public()),
            store: Box::new(store),
            clock: Default::default(),
            device,
            label: "Serwer sztabu".to_string(),
            seq_base: 0,
            own_authors: Default::default(),
            foreign_own: 0,
        };

        let (graph, graph_sha256) = match std::fs::read(graph_path(&cfg)) {
            Ok(bytes) => {
                let sha = hex::encode(Sha256::digest(&bytes));
                let g = Graph::load(&bytes).map_err(|e| anyhow::anyhow!("graf drogowy jest uszkodzony: {e}"))?;
                tracing::info!("graf drogowy wczytany ({} B)", bytes.len());
                (Some(Arc::new(g)), Some(sha))
            }
            Err(e) => {
                tracing::warn!("brak grafu drogowego {} ({e}); planowanie tras będzie niedostępne", graph_path(&cfg).display());
                (None, None)
            }
        };
        let tiles_bytes = std::fs::metadata(tiles_path(&cfg)).ok().map(|m| m.len());
        if tiles_bytes.is_none() {
            tracing::warn!("brak kafli {}; mapa w panelu nie zadziała", tiles_path(&cfg).display());
        }

        let mut world = World::new(&scenario);
        world.set_demo_timeouts(cfg.demo_timeouts);
        let boot = BootInfo {
            hq_pubkey: hex::encode(hq.public()),
            graph_sha256,
            tiles_bytes,
            proto: PROTO_VERSION,
            dict: DICT_VERSION,
        };

        let mut core = Core {
            cfg,
            scenario: Arc::new(scenario),
            node,
            world,
            hq,
            graph,
            plan: None,
            plan_id: 0,
            plan_trigger: String::new(),
            plan_computed_at_ms: 0,
            plan_approved: Vec::new(),
            feed: VecDeque::new(),
            feed_seq: 0,
            devices: BTreeMap::new(),
            stats: dto::Stats::default(),
            enrollments,
            id_floor,
            rev: 0,
            dirty: true,
            orch: orchestrator::Orch::default(),
            tx,
            ws,
        };
        // Klucz sztabu ma tylko serwer: zdarzenie sztabu spoza naszego dziennika jest obce (patrz `Node::own_authors`).
        core.node.own_authors.insert(core.hq.author_id());
        core.see_device(core.node.device, "Serwer sztabu", dto::DeviceKind::Server, now_ms());
        core.load_journal()?;
        Ok((core, boot))
    }

    /// Zdarzenia startowe ze scenariusza (podpisane kluczem sztabu). Numery zdarzeń sztabu
    /// zaczynają się powyżej granicy numeracji po `demo/reset`, więc telefony je przyjmą.
    fn emit_seeds(&mut self) {
        let seeds = seed_events(&self.scenario);
        let now = now_ms();
        let n = seeds.len();
        for (role, subject, payload) in seeds {
            let kp = self.keypair_for(role, subject);
            self.node.emit(&kp, payload, now);
        }
        tracing::info!("dziennik pusty: załadowano {n} zdarzeń startowych ze scenariusza");
    }

    /// Gdy dziennik pusty: zdarzenia startowe ze scenariusza.
    /// Potem odtwarza zaufanie i `World` z dziennika.
    pub(crate) fn load_journal(&mut self) -> anyhow::Result<()> {
        if !self.node.store.has_events() {
            self.emit_seeds();
        }
        let started = Instant::now();
        let n = self.rebuild_world();
        // Liczniki zdarzeń wynikają z dziennika, więc przeżywają restart.
        self.stats.events_total = n as u64;
        let mut json_total = 0u64;
        self.node.store.replay(&mut |e| json_total += sz_core::json_equiv_len(&e.v) as u64);
        self.stats.json_equiv_bytes = json_total;
        tracing::info!("odtworzono stan z {} zdarzeń dziennika w {} ms", n, started.elapsed().as_millis());
        Ok(())
    }

    /// Odtwarza zaufanie i `World` z dziennika (start, po unieważnieniu klucza). Zwraca liczbę zdarzeń.
    pub fn rebuild_world(&mut self) -> usize {
        let mut events: Vec<StoredEvent> = Vec::new();
        self.node.store.replay(&mut |e| events.push(e.clone()));
        self.node.trust = Trust::new(self.hq.public());
        self.world = World::new(&self.scenario);
        self.world.set_demo_timeouts(self.cfg.demo_timeouts);
        for e in &events {
            self.node.trust.apply(&e.v);
            self.world.apply(e);
        }
        self.touch();
        events.len()
    }

    /// Klucz demo dla roli i podmiotu ze scenariusza (spec 03 §3).
    pub fn keypair_for(&self, role: Role, subject_id: u32) -> Keypair {
        Keypair::from_seed(demo_seed(&self.scenario.demo_seed, role, subject_id))
    }

    /// Autorzy demo: sztab i klucze wyprowadzone z `keypair_for` dla podmiotów scenariusza
    /// (tożsamości ze zdarzeń startowych oraz firmy, pojazdy i punkty). Reszta to urządzenia prawdziwe.
    pub(crate) fn demo_authors(&self) -> HashSet<AuthorId> {
        let sc = &self.scenario;
        let mut set = HashSet::from([self.hq.author_id()]);
        for (_, _, p) in seed_events(sc) {
            if let Payload::KeyGrant(g) = p {
                set.insert(sz_core::author_of(&g.pubkey));
            }
        }
        for c in &sc.carriers {
            set.insert(self.keypair_for(Role::Dispatcher, c.id).author_id());
        }
        for v in &sc.vehicles {
            set.insert(self.keypair_for(Role::Driver, v.id).author_id());
        }
        for s in &sc.sites {
            set.insert(self.keypair_for(Role::Facility, s.id).author_id());
            set.insert(self.keypair_for(Role::Warehouse, s.id).author_id());
        }
        set
    }

    /// Pojazdy, którym wolno przydzielać zlecenia. Bez `--real-drivers-only`: wszystkie pojazdy scenariusza.
    /// Z flagą: tylko te, dla których istnieje ważne (nadane, nieunieważnione) `KeyGrant` roli kierowcy
    /// z kluczem spoza kluczy demo, czyli prawdziwy telefon, któremu sztab nadał kierowcę.
    pub fn eligible_vehicle_ids(&self) -> BTreeSet<u32> {
        let all = self.scenario.vehicles.iter().map(|v| v.id);
        if !self.cfg.real_drivers_only {
            return all.collect();
        }
        let demo = self.demo_authors();
        let hq = self.hq.author_id();
        // Przy kilku nadaniach tego samego klucza obowiązuje najniższy numer sztabu (jak w `Trust`).
        let mut grants: HashMap<AuthorId, (u64, Role, u32)> = HashMap::new();
        let mut revoked: HashSet<AuthorId> = HashSet::new();
        self.node.store.replay(&mut |e| {
            if e.v.author != hq {
                return;
            }
            match &e.v.payload {
                Payload::KeyGrant(g) => {
                    let Ok(role) = Role::try_from(g.role) else { return };
                    let a = sz_core::author_of(&g.pubkey);
                    if grants.get(&a).is_none_or(|old| e.v.seq < old.0) {
                        grants.insert(a, (e.v.seq, role, g.subject_id));
                    }
                }
                Payload::KeyRevoked(r) => {
                    if let Ok(a) = AuthorId::try_from(r.author.as_slice()) {
                        revoked.insert(a);
                    }
                }
                _ => {}
            }
        });
        let real: BTreeSet<u32> = grants
            .iter()
            .filter(|(a, (_, role, _))| *role == Role::Driver && !demo.contains(*a) && !revoked.contains(*a))
            .map(|(_, (_, _, subject))| *subject)
            .collect();
        all.filter(|id| real.contains(id)).collect()
    }

    /// Pojazdy wykluczone z planowania, ofert i propozycji (puste, gdy flagi nie ma).
    pub fn ineligible_vehicle_ids(&self) -> Vec<u32> {
        if !self.cfg.real_drivers_only {
            return Vec::new();
        }
        let ok = self.eligible_vehicle_ids();
        self.scenario.vehicles.iter().map(|v| v.id).filter(|id| !ok.contains(id)).collect()
    }

    /// Zbiera to, co musi przeżyć `demo/reset` (patrz `Survivors`).
    fn collect_survivors(&self) -> anyhow::Result<Survivors> {
        let demo = self.demo_authors();
        let mut real: HashSet<AuthorId> = HashSet::new();
        let mut grants: Vec<(u64, Payload)> = Vec::new();
        self.node.store.replay(&mut |e| {
            if let Payload::KeyGrant(g) = &e.v.payload {
                let a = sz_core::author_of(&g.pubkey);
                if !demo.contains(&a) {
                    real.insert(a);
                    grants.push((e.v.seq, e.v.payload.clone()));
                }
            }
        });
        let mut revokes: Vec<(u64, Payload)> = Vec::new();
        let mut events: Vec<StoredEvent> = Vec::new();
        let hq_author = self.hq.author_id();
        let now = now_ms();
        let mut operator: Vec<StoredEvent> = Vec::new();
        self.node.store.replay(&mut |e| {
            let live = e.v.ttl_s == 0 || e.received_ms + u64::from(e.v.ttl_s) * 1000 > now;
            if e.v.author == hq_author && live && matches!(e.v.payload, Payload::Announcement(_) | Payload::Obstruction(_)) {
                operator.push(e.clone());
            }
        });
        self.node.store.replay(&mut |e| match &e.v.payload {
            Payload::KeyRevoked(r) => {
                if AuthorId::try_from(r.author.as_slice()).is_ok_and(|a| real.contains(&a)) {
                    revokes.push((e.v.seq, e.v.payload.clone()));
                }
            }
            Payload::KeyGrant(_) => {}
            _ if real.contains(&e.v.author) => events.push(e.clone()),
            _ => {}
        });
        grants.sort_by_key(|g| g.0);
        revokes.sort_by_key(|g| g.0);
        operator.sort_by_key(|e| e.v.seq);
        // `have()` zawiera też dotychczasowe granice, więc granice tylko rosną.
        let floors = self
            .node
            .store
            .have()
            .0
            .iter()
            .filter(|(a, _)| !real.contains(*a))
            .filter_map(|(a, r)| r.max().map(|m| (*a, m)))
            .collect();
        Ok(Survivors {
            grants: grants.into_iter().map(|g| g.1).collect(),
            revokes: revokes.into_iter().map(|g| g.1).collect(),
            events,
            floors,
            pending: self.enrollments.list()?,
            operator,
        })
    }

    /// Usuwa plik dziennika (z `-wal` i `-shm`) i otwiera pusty. Wcześniej zwalnia uchwyty (Windows nie pozwala
    /// usunąć otwartego pliku); tabela próśb o rolę jest po tym pusta w pamięci i trzeba ją otworzyć od nowa.
    pub(crate) fn wipe_storage(&mut self) -> anyhow::Result<()> {
        self.node.store = Box::new(sz_sync::MemStore::new());
        self.enrollments = EnrollStore::open_in_memory()?;
        for suffix in ["", "-wal", "-shm"] {
            let mut p = self.cfg.db.clone().into_os_string();
            p.push(suffix);
            let p = PathBuf::from(p);
            if p.exists() {
                std::fs::remove_file(&p).map_err(|e| anyhow::anyhow!("nie można usunąć {}: {e}", p.display()))?;
            }
        }
        self.node.store = Box::new(SqliteStore::open(&self.cfg.db)?);
        Ok(())
    }

    /// Dla `POST /api/demo/reset`: czyści dziennik i prośby o rolę, ładuje scenariusz od nowa.
    /// Podpowiedź planu, feed i liczniki są zerowane; lista urządzeń zostaje.
    ///
    /// Urządzenia prawdziwe (klucz inny niż sztabu i kluczy demo) przeżywają reset: ich oczekujące
    /// prośby, nadane role (sztab nadaje je od nowa) i własne zdarzenia. Numeracja sztabu i autorów
    /// demo nie wraca do 1: zapamiętane granice (`seq_floors`) podnoszą numery nowych zdarzeń nad
    /// wszystko, co telefony mogły już dostać, a stare zdarzenia z numerami w granicy są ignorowane.
    pub fn reset_journal(&mut self) -> anyhow::Result<()> {
        let keep = self.collect_survivors()?;
        let ids = self.max_ids();
        self.wipe_storage()?;
        // Granice przed jakimkolwiek zapisem, żeby żadne nowe zdarzenie nie dostało starego numeru.
        for (author, floor) in &keep.floors {
            self.node.store.raise_seq_floor(*author, *floor)?;
        }
        self.node.clock = Default::default();
        self.enrollments = EnrollStore::open(&self.cfg.db)?;
        self.enrollments.clear()?;
        // Numery zleceń, ofert i propozycji rosną dalej: stare odpowiedzi kierowców nie mogą trafić w nowe zlecenia.
        self.id_floor = (ids.order, ids.offer, ids.proposal);
        self.enrollments.set_id_floors(ids.order, ids.offer, ids.proposal)?;
        for row in &keep.pending {
            self.enrollments.restore(row)?;
        }
        self.plan = None;
        self.plan_approved.clear();
        self.feed.clear();
        self.stats = dto::Stats::default();
        self.orch = orchestrator::Orch::default();

        self.emit_seeds();
        let now = now_ms();
        let hq = self.hq.clone();
        // Nadania od nowa (nowe zdarzenia sztabu), potem zdarzenia urządzeń, na końcu unieważnienia.
        for p in keep.grants {
            self.node.emit(&hq, p, now);
        }
        for e in &keep.events {
            self.node.store.insert(&e.v, e.via, e.received_ms)?;
        }
        for p in keep.revokes {
            self.node.emit(&hq, p, now);
        }
        // Komunikaty i utrudnienia sztabu wracają dosłownie (ten sam numer, czas i TTL): telefon,
        // który ma je sprzed resetu, nie dostaje ich drugi raz, a czas życia się nie odnawia.
        for e in &keep.operator {
            self.node.store.insert(&e.v, e.via, e.received_ms)?;
        }
        tracing::info!(
            "reset dziennika: zachowano {} zdarzeń urządzeń prawdziwych i {} oczekujących próśb",
            keep.events.len(),
            keep.pending.len()
        );
        self.load_journal()
    }

    // ── pomocnicze dla R7 ──

    /// Najwyższe wydane numery zleceń, ofert i propozycji: z dziennika albo sprzed resetu.
    pub fn max_ids(&self) -> sz_domain::MaxIds {
        let m = self.world.max_ids();
        sz_domain::MaxIds {
            order: m.order.max(self.id_floor.0),
            offer: m.offer.max(self.id_floor.1),
            proposal: m.proposal.max(self.id_floor.2),
        }
    }

    pub fn now(&self) -> u64 {
        now_ms()
    }

    /// Oznacza stan jako zmieniony: podbija `rev` i zaplanuje rozgłoszenie (najwyżej co 200 ms).
    pub fn touch(&mut self) {
        self.rev += 1;
        self.dirty = true;
    }

    /// Dopisuje wpis do `feed` (najnowszy na końcu, najwyżej `FEED_MAX`).
    pub fn push_feed(&mut self, level: dto::FeedLevel, text: impl Into<String>, ref_: Option<String>) {
        self.feed_seq += 1;
        self.feed.push_back(dto::FeedItem { id: self.feed_seq, at_ms: now_ms(), level, text: text.into(), ref_ });
        while self.feed.len() > FEED_MAX {
            self.feed.pop_front();
        }
        self.touch();
    }

    /// Podpisuje zdarzenie podanym kluczem, zapisuje w dzienniku, nanosi na zaufanie i `World`.
    /// Zdarzenie istotne dla planu uruchamia odroczone przeliczenie (300 ms ciszy).
    pub fn emit(&mut self, kp: &Keypair, payload: Payload) -> Verified {
        let now = now_ms();
        let ttl = sz_core::default_ttl_s(&payload, self.cfg.demo_timeouts);
        let v = self.node.emit_with_ttl(kp, payload, ttl, now);
        self.node.trust.apply(&v);
        self.world.apply(&StoredEvent { v: v.clone(), via: SyncVia::Local, received_ms: now });
        self.stats.events_total += 1;
        self.stats.json_equiv_bytes += sz_core::json_equiv_len(&v) as u64;
        orchestrator::note_payload(self, &v.payload);
        self.touch();
        v
    }

    /// To samo co `emit`, kluczem sztabu.
    pub fn emit_hq(&mut self, payload: Payload) -> Verified {
        let hq = self.hq.clone();
        self.emit(&hq, payload)
    }

    /// Zlicza odrzucenie i rozgłasza `WsMsg::rejected` (spec 05 §3, §4).
    pub fn note_reject(&mut self, reason: Reject, via: dto::Via) {
        let r = &mut self.stats.rejected;
        match reason {
            Reject::Malformed => r.malformed += 1,
            Reject::UnknownAuthor => r.unknown_author += 1,
            Reject::BadSignature => r.bad_signature += 1,
            Reject::Revoked => r.revoked += 1,
            Reject::Unauthorized => r.unauthorized += 1,
            Reject::WrongScope => r.wrong_scope += 1,
            Reject::Expired => r.expired += 1,
        }
        self.publish(&dto::WsMsg::Rejected { reason: reject_name(reason).to_string(), via, at_ms: now_ms() });
        self.touch();
    }

    /// Zapamiętuje urządzenie (widok topologii).
    pub fn see_device(&mut self, device: [u8; 8], label: &str, kind: dto::DeviceKind, at_ms: u64) {
        let key = hex::encode(device);
        let e = self.devices.entry(key.clone()).or_insert_with(|| dto::DeviceInfo {
            device: key,
            label: label.to_string(),
            kind,
            last_seen_ms: 0,
        });
        if !label.is_empty() {
            e.label = label.to_string();
        }
        e.kind = kind;
        e.last_seen_ms = e.last_seen_ms.max(at_ms);
        self.dirty = true;
    }

    /// Zbiór zablokowanych odcinków do routingu (wiarygodność ≥ 0,5).
    pub fn blocked_edges(&self) -> HashSet<u32> {
        self.world.blocked_edges(now_ms())
    }

    /// Czasy przejazdu dla `World::planning_problem`; `None`, gdy nie ma grafu.
    pub fn travel_times(&self) -> Option<GraphTravel> {
        self.graph.as_ref().map(|g| GraphTravel::new(g.clone(), self.blocked_edges()))
    }

    pub fn snapshot(&self) -> dto::State {
        self.snapshot_at(now_ms())
    }

    fn snapshot_at(&self, now: u64) -> dto::State {
        let mut devices: Vec<dto::DeviceInfo> = self.devices.values().cloned().collect();
        // Serwer jest zawsze „widziany teraz”.
        for d in devices.iter_mut().filter(|d| d.kind == dto::DeviceKind::Server) {
            d.last_seen_ms = now;
        }
        let enrollments = match self.enrollments.list() {
            Ok(rows) => rows.iter().map(EnrollmentRow::to_dto).collect(),
            Err(e) => {
                tracing::error!("nie można odczytać próśb o rolę: {e}");
                Vec::new()
            }
        };
        let extras = SnapshotExtras {
            rev: self.rev,
            devices,
            stats: self.stats.clone(),
            enrollments,
            feed: self.feed.iter().cloned().collect(),
            plan_id: self.plan_id,
            plan_trigger: self.plan_trigger.clone(),
            plan_computed_at_ms: self.plan_computed_at_ms,
            plan_approved: self.plan_approved.clone(),
            route_lines: self.orch.route_lines.clone(),
            edge_lines: self.edge_lines(now),
        };
        let mut st = self.world.snapshot(now, self.plan.as_ref(), &extras);
        st.forecasts = self.forecasts(now);
        st
    }

    /// Geometria odcinków z utrudnieniami (`[lat, lon]`), z grafu.
    fn edge_lines(&self, now: u64) -> std::collections::BTreeMap<u32, Vec<(f64, f64)>> {
        let Some(g) = &self.graph else { return Default::default() };
        let none = std::collections::BTreeMap::new();
        self.world
            .obstructions(now, &none)
            .into_iter()
            .filter(|o| (o.edge_id as usize) < g.edge_count())
            .map(|o| (o.edge_id, g.edge_line(o.edge_id).to_vec()))
            .collect()
    }

    /// Prognozy; czasy przejazdu między magazynami z grafu (z blokadami), bez grafu: oszacowanie.
    fn forecasts(&self, now: u64) -> Vec<dto::Forecast> {
        let Some(g) = &self.graph else {
            return sz_domain::forecast::forecast(&self.world, self.plan.as_ref(), now);
        };
        let ids: Vec<u32> = self.scenario.sites.iter().filter(|s| s.kind == dto::SiteKind::Warehouse).map(|s| s.id).collect();
        let nodes: Vec<u32> = ids
            .iter()
            .map(|id| match self.world.site(*id) {
                Some(s) => g.nearest_node(s.lat, s.lon),
                None => 0,
            })
            .collect();
        let m = g.matrix(&nodes, &self.world.blocked_edges(now));
        let travel = |a: u32, b: u32| -> u32 {
            match (ids.iter().position(|x| *x == a), ids.iter().position(|x| *x == b)) {
                (Some(i), Some(j)) => m[i][j],
                _ => u32::MAX,
            }
        };
        sz_domain::forecast::forecast_with_travel(&self.world, self.plan.as_ref(), now, &travel)
    }

    /// Rozgłasza wiadomość wszystkim klientom WebSocket (nie blokuje; brak odbiorców to nie błąd).
    pub fn publish(&self, msg: &dto::WsMsg) {
        match serde_json::to_string(msg) {
            Ok(s) => {
                let _ = self.ws.send(Arc::from(s));
            }
            Err(e) => tracing::error!("nie można zserializować wiadomości WebSocket: {e}"),
        }
    }

    // ── obsługa poleceń ──

    fn handle(&mut self, cmd: Cmd) {
        match cmd {
            Cmd::State { reply } => {
                let _ = reply.send(self.snapshot());
            }
            Cmd::Sync { req, bytes_in, reply } => {
                let _ = reply.send(self.handle_sync(req, bytes_in));
            }
            Cmd::Enroll { pubkey, label, reply } => {
                let _ = reply.send(self.handle_enroll(pubkey, label));
            }
            Cmd::Panel { req, reply } => {
                let res = commands::handle_panel(self, req);
                if res.is_ok() {
                    self.touch();
                }
                let _ = reply.send(res);
            }
            Cmd::Internal(msg) => {
                orchestrator::on_internal(self, msg);
                self.touch();
            }
        }
    }

    fn handle_enroll(&mut self, pubkey: [u8; 32], label: String) -> ApiResult<String> {
        match self.enrollments.add(pubkey, &label, now_ms()) {
            Ok(AddOutcome::Ok(row)) => {
                self.push_feed(dto::FeedLevel::Info, format!("Urządzenie czeka na rolę: {} ({})", row.code, row.label), None);
                Ok(row.code)
            }
            Ok(AddOutcome::CodeTaken) => Err(ApiError::conflict(
                "kod_zajety",
                "Kod prośby koliduje z inną prośbą. Wygeneruj nowy klucz urządzenia i spróbuj ponownie.",
            )),
            Err(e) => {
                tracing::error!("zapis prośby o rolę nie powiódł się: {e}");
                Err(ApiError::internal("Nie udało się zapisać prośby o rolę."))
            }
        }
    }

    fn handle_sync(&mut self, req: SyncRequest, bytes_in: usize) -> ApiResult<Vec<u8>> {
        let now = now_ms();
        self.stats.bytes_in += bytes_in as u64;
        if let Some(h) = &req.hello {
            if let Ok(dev) = <[u8; 8]>::try_from(h.device.as_slice()) {
                self.see_device(dev, &h.label, dto::DeviceKind::Phone, now);
            }
        }
        // Telefon z historią innego serwera (ten sam klucz sztabu demo) albo sprzed wyczyszczenia dziennika
        // deklaruje numery sztabu, których u nas nie ma. Podnosimy numerację ponad nie, żeby nowe nadania
        // i zlecenia do niego dotarły; jego starych zdarzeń sztabu nie przyjmujemy (`Node::ingest`).
        let foreign_before = self.node.foreign_own;
        let mut foreign_claim = false;
        if let Some(h) = &req.have {
            let claimed = sz_sync::Have::from_proto(h);
            let ours = self.node.store.have();
            for a in self.node.own_authors.clone() {
                if let Some(m) = claimed.0.get(&a).and_then(|r| r.max()) {
                    if !ours.contains(&a, m) {
                        self.node.store.raise_seq_floor(a, m).map_err(|e| ApiError::internal(e.to_string()))?;
                        foreign_claim = true;
                    }
                }
            }
        }
        let label = req.hello.as_ref().map(|h| h.label.clone()).unwrap_or_default();
        let outcome = sz_sync::handle_sync_detailed(&mut self.node, req, now);
        let sz_sync::SyncOutcome { response: resp, accepted, hops, rejects, .. } = outcome;
        if foreign_claim || self.node.foreign_own != foreign_before {
            self.on_foreign_history(&label);
        }

        // Zaufanie (nadania i unieważnienia) przed projekcją; `apply` ignoruje inne ładunki.
        for v in &accepted {
            self.node.trust.apply(v);
            self.world.apply(&StoredEvent { v: v.clone(), via: SyncVia::Http, received_ms: now });
        }
        self.stats.events_total += accepted.len() as u64;
        self.stats.json_equiv_bytes += accepted.iter().map(|v| sz_core::json_equiv_len(v) as u64).sum::<u64>();
        for r in rejects {
            self.note_reject(r, dto::Via::Http);
        }
        if !accepted.is_empty() {
            orchestrator::on_events(self, &accepted);
            self.touch();
        }
        self.publish_hops(hops, &accepted);

        let out = resp.encode_to_vec();
        self.stats.bytes_out += out.len() as u64;
        self.dirty = true;
        Ok(out)
    }

    /// Telefon przyniósł zdarzenia sztabu, których ten serwer nie wystawił. Numeracja została już
    /// podniesiona; wystawiamy od nowa ważne nadania ról urządzeń prawdziwych (nowe numery), bo
    /// wcześniejsze mogły mieć numery, które ten telefon uważa za już posiadane, i nigdy by nie dotarły.
    fn on_foreign_history(&mut self, label: &str) {
        let demo = self.demo_authors();
        let hq_author = self.hq.author_id();
        let mut grants: BTreeMap<AuthorId, (u64, Payload)> = BTreeMap::new();
        let mut revoked: HashSet<AuthorId> = HashSet::new();
        self.node.store.replay(&mut |e| {
            if e.v.author != hq_author {
                return;
            }
            match &e.v.payload {
                Payload::KeyGrant(g) => {
                    let a = sz_core::author_of(&g.pubkey);
                    if !demo.contains(&a) && grants.get(&a).map_or(true, |(s, _)| e.v.seq > *s) {
                        grants.insert(a, (e.v.seq, e.v.payload.clone()));
                    }
                }
                Payload::KeyRevoked(r) => {
                    if let Ok(a) = AuthorId::try_from(r.author.as_slice()) {
                        revoked.insert(a);
                    }
                }
                _ => {}
            }
        });
        let mut n = 0;
        for (a, (_, p)) in grants {
            if !revoked.contains(&a) {
                self.emit_hq(p);
                n += 1;
            }
        }
        let who = if label.is_empty() { "Telefon" } else { label };
        let text = format!("{who} ma dane z innego serwera albo sprzed wyczyszczenia. Pominięto je; nadania ról wysłano ponownie ({n}). Wyczyść dane aplikacji na tym telefonie.");
        if self.feed.back().map_or(true, |f| f.text != text) {
            self.push_feed(dto::FeedLevel::Warn, text, None);
        }
    }

    /// Raporty przeskoków idą na WebSocket w kolejności `at_ms`, także gdy przyszły hurtem.
    fn publish_hops(&mut self, mut hops: Vec<HopReport>, accepted: &[Verified]) {
        hops.sort_by_key(|h| h.at_ms);
        for h in hops {
            let transport = match Transport::try_from(h.transport) {
                Ok(Transport::Http) => dto::Via::Http,
                Ok(Transport::Nearby) => dto::Via::Nearby,
                Ok(Transport::Lan) => dto::Via::Lan,
                Ok(Transport::Sim) => dto::Via::Sim,
                _ => {
                    tracing::warn!("raport przeskoku bez znanego transportu ({}) pominięty", h.transport);
                    continue;
                }
            };
            let kind = if transport == dto::Via::Sim { dto::DeviceKind::Sim } else { dto::DeviceKind::Phone };
            for (dev, label) in [(&h.from_device, &h.from_label), (&h.to_device, &h.to_label)] {
                if let Ok(d) = <[u8; 8]>::try_from(dev.as_slice()) {
                    if d != self.node.device {
                        self.see_device(d, label, kind, h.at_ms);
                    }
                }
            }
            self.stats.raw_bytes += h.raw_bytes as u64;
            let sample = h
                .sample
                .iter()
                .map(|k| {
                    let found = accepted
                        .iter()
                        .find(|v| v.author.as_slice() == k.author.as_slice() && v.seq == k.seq);
                    dto::HopSample {
                        ref_: format!("{}-{}", hex::encode(&k.author), k.seq),
                        kind: found.map(|v| payload_kind(&v.payload)).unwrap_or("nieznany").to_string(),
                        bytes: found.map(|v| v.raw.encoded_len() as u32).unwrap_or(0),
                    }
                })
                .collect();
            let hop = dto::Hop {
                from: hex::encode(&h.from_device),
                to: hex::encode(&h.to_device),
                from_label: h.from_label,
                to_label: h.to_label,
                transport,
                bytes: h.bytes,
                raw_bytes: h.raw_bytes,
                events: h.events,
                rejected: h.rejected,
                at_ms: h.at_ms,
                sample,
            };
            self.publish(&dto::WsMsg::Hop { hop });
        }
    }

    fn tick(&mut self) {
        let now = now_ms();
        orchestrator::on_tick(self, now);
    }

    /// Rozgłasza pełny stan, gdy coś się zmieniło od ostatniego razu.
    fn flush(&mut self) {
        if self.dirty {
            self.dirty = false;
            let st = self.snapshot();
            self.publish(&dto::WsMsg::State { state: Box::new(st) });
        }
    }
}

// ───────────────────────── Start i pętla aktora ─────────────────────────

/// Otwiera rdzeń i uruchamia aktora. Zwraca uchwyt i zadanie aktora.
pub fn start(cfg: Config) -> anyhow::Result<(AppHandle, tokio::task::JoinHandle<()>)> {
    let cfg = Arc::new(cfg);
    let (tx, rx) = mpsc::channel::<Cmd>(256);
    let (ws, _) = broadcast::channel::<Arc<str>>(64);
    let (core, boot) = Core::open(cfg.clone(), tx.clone(), ws.clone())?;
    let handle = AppHandle { tx, ws, boot: Arc::new(boot), cfg };
    let task = tokio::spawn(run(core, rx));
    Ok((handle, task))
}

/// Pętla aktora: polecenia, takt 1 s, rozgłaszanie co ≥200 ms.
/// Panika w obsłudze jednego polecenia jest logowana i nie zabija aktora;
/// wołający dostaje 503 (nadawca odpowiedzi zostaje porzucony).
async fn run(mut core: Core, mut rx: mpsc::Receiver<Cmd>) {
    let mut tick = tokio::time::interval(Duration::from_secs(1));
    let mut flush = tokio::time::interval(Duration::from_millis(BROADCAST_MIN_MS));
    tick.set_missed_tick_behavior(tokio::time::MissedTickBehavior::Delay);
    flush.set_missed_tick_behavior(tokio::time::MissedTickBehavior::Delay);
    guarded("start", || orchestrator::on_start(&mut core));
    loop {
        tokio::select! {
            cmd = rx.recv() => match cmd {
                Some(cmd) => guarded("polecenie", || core.handle(cmd)),
                None => break,
            },
            _ = tick.tick() => guarded("takt", || core.tick()),
            _ = flush.tick() => guarded("rozgłoszenie", || core.flush()),
        }
    }
    tracing::info!("aktor stanu kończy pracę");
}

fn guarded(what: &str, f: impl FnOnce()) {
    if let Err(p) = catch_unwind(AssertUnwindSafe(f)) {
        let msg = p
            .downcast_ref::<&str>()
            .map(|s| s.to_string())
            .or_else(|| p.downcast_ref::<String>().cloned())
            .unwrap_or_else(|| "nieznana panika".into());
        tracing::error!("aktor stanu: panika przy obsłudze ({what}): {msg}");
    }
}
