//! Wspólne narzędzia testów „po oddaniu” paczki R2 (spec 10 §2, R2 / M2).
//!
//! Zdarzenia są PRAWDZIWIE podpisane kluczami demo (`sz_core::demo_seed`) i weryfikowane
//! przez `sz_core::Trust`. Kolejność wysyłki i wygasanie liczymy tu niezależnie od kodu
//! `sz-sync`, wprost z rozdz. 03 §6 (oraz rozstrzygnięcia orkiestratora: wygasłe, gdy
//! `now_ms >= hlc_ms + ttl_s·1000`).

#![allow(dead_code)]

use std::cmp::Reverse;
use std::collections::{BTreeMap, VecDeque};

use prost::Message;
use sz_core::pb::{self, frame::Kind, SignedEvent};
use sz_core::{
    class_of, demo_seed, sign_event, AuthorId, Hlc, Keypair, Origin, Payload, Reject, Role, Scope, Trust,
    Verified,
};
use sz_sync::{
    handle_sync_detailed, EventStore, Frame, MemStore, Node, Session, SqliteStore, SyncClient, SyncOutcome, Via,
};

pub const DEMO: &str = "sztafeta-bhl-2026";
/// Grudzień 2026 w ms.
pub const T0: u64 = 1_796_000_000_000;

// ───────────────────────── generator pseudolosowy (splitmix64) ─────────────────────────

pub struct Rng(u64);

impl Rng {
    pub fn new(seed: u64) -> Rng {
        Rng(seed.wrapping_mul(0x2545_F491_4F6C_DD1D) ^ 0x9E37_79B9_7F4A_7C15)
    }
    pub fn next(&mut self) -> u64 {
        self.0 = self.0.wrapping_add(0x9E37_79B9_7F4A_7C15);
        let mut z = self.0;
        z = (z ^ (z >> 30)).wrapping_mul(0xBF58_476D_1CE4_E5B9);
        z = (z ^ (z >> 27)).wrapping_mul(0x94D0_49BB_1331_11EB);
        z ^ (z >> 31)
    }
    pub fn below(&mut self, n: u64) -> u64 {
        self.next() % n.max(1)
    }
    pub fn range(&mut self, lo: u64, hi_incl: u64) -> u64 {
        lo + self.below(hi_incl - lo + 1)
    }
    pub fn chance(&mut self, percent: u64) -> bool {
        self.below(100) < percent
    }
    pub fn shuffle<T>(&mut self, v: &mut [T]) {
        for i in (1..v.len()).rev() {
            let j = self.below(i as u64 + 1) as usize;
            v.swap(i, j);
        }
    }
    pub fn bytes(&mut self, n: usize) -> Vec<u8> {
        (0..n).map(|_| self.next() as u8).collect()
    }
    pub fn bytes_upto(&mut self, max: u64) -> Vec<u8> {
        let n = self.below(max) as usize;
        self.bytes(n)
    }
    pub fn bytes_one_of(&mut self, lens: &[usize]) -> Vec<u8> {
        let n = lens[self.below(lens.len() as u64) as usize];
        self.bytes(n)
    }
}

// ───────────────────────── aktorzy i nadania ─────────────────────────

pub fn keypair(role: Role, subject: u32) -> Keypair {
    Keypair::from_seed(demo_seed(DEMO, role, subject))
}

/// Autor zdarzeń: klucz demo, rola, podmiot i własny licznik `seq` (od 1, bez dziur).
pub struct Actor {
    pub kp: Keypair,
    pub role: Role,
    pub subject: u32,
    pub seq: u64,
}

impl Actor {
    pub fn new(role: Role, subject: u32) -> Actor {
        Actor { kp: keypair(role, subject), role, subject, seq: 0 }
    }
    pub fn id(&self) -> AuthorId {
        self.kp.author_id()
    }
    /// Podpisuje kolejne zdarzenie autora (`hlc` = `wall_ms << 16`).
    pub fn sign(&mut self, wall_ms: u64, ttl_s: u32, p: Payload) -> SignedEvent {
        self.seq += 1;
        sign_event(&self.kp, self.seq, Hlc(wall_ms << 16), ttl_s, p)
    }
}

pub const FACILITIES: u32 = 3; // site_id 1..=3
pub const DRIVERS: u32 = 3; // vehicle_id 1..=3
pub const WAREHOUSE_SITE: u32 = 10;

/// Obsada: sztab, placówki, kierowcy, spedytor, magazynier; nadania podpisane przez sztab.
pub struct Cast {
    pub hq: Actor,
    pub facilities: Vec<Actor>,
    pub drivers: Vec<Actor>,
    pub dispatcher: Actor,
    pub warehouse: Actor,
    /// `KeyGrant` sztabu dla każdego aktora (seq sztabu 1..=n).
    pub grants: Vec<Verified>,
    /// Zaufanie znające wszystkie nadania (weryfikacja przy budowie danych).
    pub master: Trust,
}

impl Cast {
    pub fn new() -> Cast {
        let mut hq = Actor::new(Role::Hq, 0);
        let facilities: Vec<Actor> = (1..=FACILITIES).map(|s| Actor::new(Role::Facility, s)).collect();
        let drivers: Vec<Actor> = (1..=DRIVERS).map(|v| Actor::new(Role::Driver, v)).collect();
        let dispatcher = Actor::new(Role::Dispatcher, 1);
        let warehouse = Actor::new(Role::Warehouse, WAREHOUSE_SITE);
        let mut master = Trust::new(hq.kp.public());
        let mut grants = Vec::new();
        let who: Vec<(Vec<u8>, Role, u32, String)> = facilities
            .iter()
            .chain(drivers.iter())
            .chain([&dispatcher, &warehouse])
            .map(|a| (a.kp.public().to_vec(), a.role, a.subject, format!("{:?} {}", a.role, a.subject)))
            .collect();
        for (i, (pubkey, role, subject, name)) in who.into_iter().enumerate() {
            let raw = hq.sign(
                T0 - 3_600_000 + i as u64,
                0,
                Payload::KeyGrant(pb::KeyGrant { pubkey, role: role as i32, subject_id: subject, name }),
            );
            let v = master.verify(&raw, T0, Origin::Local).expect("nadanie od sztabu musi przejść weryfikację");
            master.apply(&v);
            grants.push(v);
        }
        Cast { hq, facilities, drivers, dispatcher, warehouse, grants, master }
    }

    /// Zaufanie „po aktywacji demo”: sztab + wszystkie nadania.
    pub fn trust(&self) -> Trust {
        self.master.clone()
    }

    /// Zaufanie świeżego telefonu: tylko klucz sztabu.
    pub fn bare_trust(&self) -> Trust {
        Trust::new(self.hq.kp.public())
    }

    pub fn verify(&self, raw: &SignedEvent, now_ms: u64) -> Verified {
        self.master.verify(raw, now_ms, Origin::Local).expect("zdarzenie testowe musi przejść weryfikację")
    }

    /// Losowe, poprawne (z punktu widzenia ról) zdarzenie zakresu mesh.
    pub fn random_mesh(&mut self, rng: &mut Rng, wall_ms: u64) -> Verified {
        let f = rng.below(FACILITIES as u64) as usize;
        let d = rng.below(DRIVERS as u64) as usize;
        let (raw, _) = match rng.below(12) {
            0 => {
                let site = 20 + rng.below(40) as u32;
                (self.hq.sign(wall_ms, 0, Payload::SiteUpsert(pb::SiteUpsert {
                    site_id: site,
                    kind: 1 + rng.below(5) as i32,
                    name: format!("Punkt pomocy {site}"),
                    lat_e5: 5_220_000 + rng.below(10_000) as i32,
                    lon_e5: 2_100_000 + rng.below(10_000) as i32,
                    contact: String::new(),
                })), 0)
            }
            1 => (self.hq.sign(wall_ms, 0, Payload::Order(pb::OrderSet {
                order_id: 1 + rng.below(50) as u32,
                version: 1 + rng.below(3) as u32,
                status: pb::OrderStatus::Active as i32,
                need_author: self.facilities[f].id().to_vec(),
                need_seq: 1 + rng.below(9),
                product: 1 + rng.below(6) as i32,
                qty: 1 + rng.below(8) as u32,
                from_site: WAREHOUSE_SITE,
                to_site: f as u32 + 1,
                deadline_s: T0 / 1000 + 3600,
                critical: rng.chance(30),
            })), 0),
            2 => (self.hq.sign(wall_ms, 86_400, Payload::Announcement(pb::Announcement {
                text: "Uwaga: komunikat sztabu".into(),
                alarm: rng.chance(30),
            })), 0),
            3 | 4 => {
                let site = self.facilities[f].subject;
                (self.facilities[f].sign(wall_ms, 0, Payload::Need(pb::NeedReported {
                    site_id: site,
                    product: 1 + rng.below(6) as i32,
                    qty: 1 + rng.below(9) as u32,
                    lasts_min: 30 + rng.below(570) as u32,
                    life_threat: rng.chance(20),
                    rate_per_h: rng.below(4) as u32,
                    note: if rng.chance(30) { "Brak wody pitnej".into() } else { String::new() },
                    supersedes_seq: 0,
                })), 0)
            }
            5 => {
                let site = self.facilities[f].subject;
                (self.facilities[f].sign(wall_ms, 0, Payload::SiteStatus(pb::SiteStatusSet {
                    site_id: site,
                    avail: 1 + rng.below(4) as i32,
                    lacking: vec![1, 3],
                    note: "Brak miejsc".into(),
                    free_places: None,
                })), 0)
            }
            6 => (self.drivers[d].sign(wall_ms, 7_200, Payload::Obstruction(pb::ObstructionObs {
                edge_id: 1_000 + rng.below(500) as u32,
                kind: 1 + rng.below(5) as i32,
                passable: rng.chance(20),
                lat_e5: 5_222_600 + rng.below(1000) as i32,
                lon_e5: 2_100_300 + rng.below(1000) as i32,
            })), 0),
            7 => (self.drivers[d].sign(wall_ms, 0, Payload::ProposalAnswer(pb::ProposalAnswer {
                proposal_id: 1 + rng.below(30) as u32,
                accept: rng.chance(70),
            })), 0),
            8 => {
                let v = self.drivers[d].subject;
                (self.drivers[d].sign(wall_ms, 600, Payload::Beacon(pb::PositionBeacon {
                    vehicle_id: v,
                    lat_e5: 5_223_180 + rng.below(500) as i32,
                    lon_e5: 2_100_670 + rng.below(500) as i32,
                    battery_pct: rng.below(100) as u32,
                })), 0)
            }
            9 => (self.facilities[f].sign(wall_ms, 86_400, Payload::Chat(pb::ChatMessage {
                to: vec![],
                text: "Dojazd za 20 minut".into(),
            })), 0),
            10 => (self.drivers[d].sign(wall_ms, 0, Payload::OrderProgress(pb::OrderProgress {
                order_id: 1 + rng.below(50) as u32,
                stage: 1 + rng.below(2) as i32,
            })), 0),
            _ => (self.hq.sign(wall_ms, 0, Payload::Proposal(pb::Proposal {
                proposal_id: 1 + rng.below(30) as u32,
                kind: pb::ProposalKind::Add as i32,
                order_id: 1 + rng.below(50) as u32,
                vehicle_id: d as u32 + 1,
                position: 1,
                why: Some(pb::Why { code: pb::WhyCode::Fastest as i32, delta_min: 7, ..Default::default() }),
            })), 0),
        };
        self.verify(&raw, wall_ms)
    }

    /// `n` losowych zdarzeń mesh o czasach z `[T0, T0 + 300 s)`, rosnąco.
    pub fn random_mesh_set(&mut self, rng: &mut Rng, n: usize) -> Vec<Verified> {
        (0..n).map(|i| self.random_mesh(rng, T0 + (i as u64) * 300_000 / n.max(1) as u64)).collect()
    }
}

/// Chwila, w której żadne zdarzenie z `random_mesh_set` nie wygasło (najkrótszy TTL: 600 s).
pub const NOW: u64 = T0 + 300_000;

// ───────────────────────── reguły ze specyfikacji (niezależnie od kodu) ─────────────────────────

/// Wygasłe (rozdz. 03 §6 + rozstrzygnięcie orkiestratora, zgodnie z `sz-core`).
pub fn spec_expired(v: &Verified, now_ms: u64) -> bool {
    v.ttl_s > 0 && now_ms >= v.hlc.wall_ms() + u64::from(v.ttl_s) * 1000
}

/// Klucz kolejności wysyłki z rozdz. 03 §6.
pub fn spec_order_key(v: &Verified) -> (u8, u8, Reverse<u64>, AuthorId, u64) {
    let class = class_of(&v.payload);
    let rank = if class == 0 {
        match v.payload {
            Payload::KeyRevoked(_) => 0,
            Payload::KeyGrant(_) => 1,
            _ => 2,
        }
    } else {
        0
    };
    (class, rank, Reverse(v.hlc.0), v.author, v.seq)
}

/// Rozmiar `EventList` z tych zdarzeń (bajty przed kompresją).
pub fn list_len(events: &[SignedEvent]) -> usize {
    pb::EventList { events: events.to_vec() }.encoded_len()
}

pub fn key_of(ev: &SignedEvent) -> (AuthorId, u64) {
    let b = pb::EventBody::decode(ev.body.as_slice()).expect("ciało zdarzenia");
    (AuthorId::try_from(b.author.as_slice()).unwrap(), b.seq)
}

pub fn keys(events: &[SignedEvent]) -> Vec<(AuthorId, u64)> {
    events.iter().map(key_of).collect()
}

pub fn kind_num(ev: &SignedEvent) -> u32 {
    let b = pb::EventBody::decode(ev.body.as_slice()).expect("ciało zdarzenia");
    sz_sync::kind_of(&b.payload.expect("ładunek"))
}

pub fn scope_of_raw(ev: &SignedEvent) -> Scope {
    sz_sync::scope_of_kind(kind_num(ev))
}

// ───────────────────────── węzły ─────────────────────────

pub fn mem_node(label: &str, dev: u8, trust: Trust) -> Node {
    Node::new(trust, Box::new(MemStore::new()), [dev; 8], label)
}

pub fn sqlite_mem_node(label: &str, dev: u8, trust: Trust) -> Node {
    Node::new(trust, Box::new(SqliteStore::open_in_memory().unwrap()), [dev; 8], label)
}

/// Zapis gotowego zdarzenia (jak lokalne): przez pełną weryfikację węzła.
pub fn put(node: &mut Node, v: &Verified) {
    let now = v.hlc.wall_ms();
    node.ingest(v.raw.clone(), Via::Local, Origin::Local, now)
        .unwrap_or_else(|r| panic!("zdarzenie testowe odrzucone: {r:?}"));
}

/// Zawartość magazynu: `(autor, seq)` → (body, sig).
pub fn content(store: &dyn EventStore) -> BTreeMap<(AuthorId, u64), (Vec<u8>, Vec<u8>)> {
    let mut m = BTreeMap::new();
    store.replay(&mut |e| {
        let prev = m.insert((e.v.author, e.v.seq), (e.v.raw.body.clone(), e.v.raw.sig.clone()));
        assert!(prev.is_none(), "replay zwrócił duplikat {:?}", (e.v.author, e.v.seq));
    });
    m
}

pub fn rows(store: &dyn EventStore) -> usize {
    let mut n = 0;
    store.replay(&mut |_| n += 1);
    n
}

// ───────────────────────── sesja telefon ↔ telefon ─────────────────────────

pub fn frame_kind(f: &Frame) -> &'static str {
    match &f.kind {
        Some(Kind::Hello(_)) => "Hello",
        Some(Kind::Have(_)) => "Have",
        Some(Kind::Batch(_)) => "Batch",
        Some(Kind::Done(_)) => "Done",
        None => "pusta",
    }
}

#[derive(Debug, Clone)]
pub struct Sent {
    /// 0 = od A do B, 1 = od B do A.
    pub from: usize,
    pub kind: &'static str,
    pub bytes: usize,
    pub frame: Frame,
}

#[derive(Debug, Default)]
pub struct Run {
    /// Dostarczone ramki w kolejności dostarczenia.
    pub log: Vec<Sent>,
    /// Przyjęte zdarzenia: [0] przez A, [1] przez B.
    pub accepted: [Vec<(AuthorId, u64)>; 2],
    pub rejected: [Vec<Reject>; 2],
    pub hops: [Vec<pb::HopReport>; 2],
    pub done: [bool; 2],
    /// Ramki, które nie doszły (zerwanie).
    pub lost: usize,
}

impl Run {
    pub fn bytes(&self) -> usize {
        self.log.iter().map(|s| s.bytes).sum()
    }
    pub fn kinds_from(&self, side: usize) -> Vec<&'static str> {
        self.log.iter().filter(|s| s.from == side).map(|s| s.kind).collect()
    }
}

/// Pełna sesja z `Session::start` po obu stronach.
pub fn session(a: &mut Node, b: &mut Node, via: Via, now_ms: u64) -> Run {
    let ha = Session::start(a);
    let hb = Session::start(b);
    session_with(a, b, ha, hb, via, now_ms, None)
}

/// Sesja z podanymi `Hello`; `cut_after = Some(k)`: łącze zrywa się po dostarczeniu `k` ramek.
/// Ramki płyną w kolejności FIFO (jedno łącze, obie strony nadają na zmianę).
pub fn session_with(
    a: &mut Node,
    b: &mut Node,
    hello_a: Frame,
    hello_b: Frame,
    via: Via,
    now_ms: u64,
    cut_after: Option<usize>,
) -> Run {
    let mut sa = Session::default();
    let mut sb = Session::default();
    let mut q: VecDeque<(usize, Frame)> = VecDeque::new();
    q.push_back((0, hello_a));
    q.push_back((1, hello_b));
    let mut run = Run::default();
    while let Some((from, f)) = q.pop_front() {
        if cut_after == Some(run.log.len()) {
            run.lost = q.len() + 1;
            break;
        }
        assert!(run.log.len() < 10_000, "sesja nie kończy się (pętla ramek)");
        run.log.push(Sent { from, kind: frame_kind(&f), bytes: f.encoded_len(), frame: f.clone() });
        let to = 1 - from;
        let out = if to == 1 { sb.on_frame(b, f, via, now_ms) } else { sa.on_frame(a, f, via, now_ms) };
        run.accepted[to].extend(out.accepted.iter().map(|v| (v.author, v.seq)));
        run.rejected[to].extend(out.rejected.iter().copied());
        run.hops[to].extend(out.hops.iter().cloned());
        for nf in out.frames {
            q.push_back((to, nf));
        }
    }
    run.done = [sa.is_done(), sb.is_done()];
    run
}

// ───────────────────────── telefon ↔ serwer ─────────────────────────

pub struct SyncRun {
    pub rounds: usize,
    pub requests: Vec<pb::SyncRequest>,
    pub outcomes: Vec<SyncOutcome>,
    /// `apply_response` ostatniej rundy zwróciło `false`.
    pub finished: bool,
}

/// Pętla klienta: `build_request` → `handle_sync_detailed` → `apply_response`, najwyżej `max_rounds`.
pub fn gateway_sync(phone: &mut Node, client: &mut SyncClient, server: &mut Node, now_ms: u64, max_rounds: usize) -> SyncRun {
    let mut run = SyncRun { rounds: 0, requests: Vec::new(), outcomes: Vec::new(), finished: false };
    while run.rounds < max_rounds {
        let req = client.build_request(phone, now_ms);
        run.requests.push(req.clone());
        let out = handle_sync_detailed(server, req, now_ms);
        let again = client.apply_response(phone, out.response.clone(), now_ms);
        run.outcomes.push(out);
        run.rounds += 1;
        if !again {
            run.finished = true;
            break;
        }
    }
    run
}

/// Unikalny katalog tymczasowy dla testu SQLite.
pub fn temp_dir(name: &str) -> std::path::PathBuf {
    let d = std::env::temp_dir().join(format!("sz-sync-po-oddaniu-{}-{}", name, std::process::id()));
    let _ = std::fs::remove_dir_all(&d);
    std::fs::create_dir_all(&d).unwrap();
    d
}

// ───────────────────────── bomba dekompresyjna ─────────────────────────

/// Surowy DEFLATE, który rozpakowuje się do `megabytes` MB zer, a waży ok. 1 KB na MB.
/// Budowa: pierwszy MB z `Sync`, potem powtórzony blok drugiego MB (odwołuje się tylko do okna
/// zer, więc jest samodzielny), na końcu blok końcowy.
pub fn deflate_bomb(megabytes: usize) -> Vec<u8> {
    use flate2::{Compress, Compression, FlushCompress};
    assert!(megabytes >= 2);
    let zeros = vec![0u8; 1 << 20];
    let mut c = Compress::new(Compression::best(), false);
    let mut first = Vec::with_capacity(1 << 16);
    c.compress_vec(&zeros, &mut first, FlushCompress::Sync).unwrap();
    assert_eq!(c.total_in(), 1 << 20);
    let mut block = Vec::with_capacity(1 << 16);
    c.compress_vec(&zeros, &mut block, FlushCompress::Sync).unwrap();
    assert_eq!(c.total_in(), 2 << 20);
    let mut end = Vec::with_capacity(256);
    c.compress_vec(&[], &mut end, FlushCompress::Finish).unwrap();
    let mut out = first;
    for _ in 1..megabytes {
        out.extend_from_slice(&block);
    }
    out.extend_from_slice(&end);
    out
}
