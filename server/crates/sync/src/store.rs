//! Magazyn zdarzeń: cecha `EventStore`, `MemStore` i `SqliteStore` (spec 03 §6 i §8).

use std::cmp::Reverse;
use std::collections::{BTreeMap, HashMap, VecDeque};
use std::path::Path;

use prost::Message;
use rusqlite::{params, Connection, OptionalExtension};
use sz_core::pb::{self, HopReport, SignedEvent};
use sz_core::{AuthorId, Hlc, Payload, Scope, Verified};

use crate::ranges::Have;

/// Ile ostatnich rozmówców pamiętamy (spec 03 §5).
pub const PEER_MEMORY: usize = 16;
/// Ile ostatnich raportów przeskoków przekazujemy dalej.
pub const HOP_RING: usize = 50;

/// Droga, którą zdarzenie dotarło (wiek i źródło w interfejsie).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum Via {
    Local,
    Server,
    Nearby,
    Lan,
    Sim,
    Http,
}

impl Via {
    /// Wartość kolumny `events.via`.
    pub fn code(self) -> i64 {
        match self {
            Via::Local => 0,
            Via::Server => 1,
            Via::Nearby => 2,
            Via::Lan => 3,
            Via::Sim => 4,
            Via::Http => 5,
        }
    }

    pub fn from_code(c: i64) -> Via {
        match c {
            1 => Via::Server,
            2 => Via::Nearby,
            3 => Via::Lan,
            4 => Via::Sim,
            5 => Via::Http,
            _ => Via::Local,
        }
    }
}

#[derive(Debug, Clone)]
pub struct StoredEvent {
    pub v: Verified,
    pub via: Via,
    pub received_ms: u64,
}

pub trait EventStore: Send {
    /// `true` = zdarzenie nowe.
    fn insert(&mut self, v: &Verified, via: Via, now_ms: u64) -> anyhow::Result<bool>;
    /// Wszystko, co zapisane (każdy zakres).
    fn have(&self) -> Have;
    /// Zakres mesh, niewygasłe, wg priorytetu (spec 03 §6), do `max_bytes`
    /// (0 = bez limitu; koszt zdarzenia = jego rozmiar na przewodzie wewnątrz `EventList`).
    fn missing_for(&self, peer: &Have, now_ms: u64, max_bytes: usize) -> Vec<SignedEvent>;
    fn next_seq(&self, author: AuthorId) -> u64;
    /// Czy w magazynie jest choć jedno zdarzenie (granice numeracji nie liczą się).
    fn has_events(&self) -> bool;
    /// Dolne granice numeracji autorów po `demo/reset`: zdarzenia `1..=granica` autora zostały
    /// z dziennika wyrzucone, ale telefony mogą je jeszcze mieć. Magazyn podaje je w `have()`
    /// i `mesh_have()` jako obecne, a `next_seq` zaczyna powyżej granicy.
    fn seq_floors(&self) -> BTreeMap<AuthorId, u64> {
        BTreeMap::new()
    }
    fn seq_floor(&self, author: AuthorId) -> u64 {
        self.seq_floors().get(&author).copied().unwrap_or(0)
    }
    /// Podnosi granicę autora do `floor` (nigdy nie obniża); w SQLite zapisuje ją trwale.
    fn raise_seq_floor(&mut self, author: AuthorId, floor: u64) -> anyhow::Result<()> {
        let _ = (author, floor);
        Ok(())
    }
    /// Rosnąco wg `(hlc, author, seq)`.
    fn replay(&self, f: &mut dyn FnMut(&StoredEvent));
    fn purge_author_after(&mut self, author: AuthorId, last_valid_seq: u64) -> anyhow::Result<()>;

    // ---- dodatki R2 ----

    /// Stan tylko z zakresu mesh: to, co telefony wymieniają między sobą (skrót w `Hello`).
    fn mesh_have(&self) -> Have;
    /// Dla klienta bramy: zakres mesh ORAZ bezpośredni (stany magazynów idą autor → serwer),
    /// nigdy zakres serwer. Reszta jak w `missing_for`.
    fn missing_for_server(&self, server_have: &Have, now_ms: u64, max_bytes: usize) -> Vec<SignedEvent>;
    /// Zapamiętuje `Have` rozmówcy (16 ostatnich, najnowszy na końcu).
    /// Tryb demo (krótsze TTL utrudnień w `Node::emit`); domyślnie wyłączony.
    fn set_demo(&mut self, demo: bool) {
        let _ = demo;
    }
    fn is_demo(&self) -> bool {
        false
    }
    fn remember_peer(&mut self, device: [u8; 8], have: Have) {
        let _ = (device, have);
    }
    fn recall_peer(&self, device: [u8; 8]) -> Option<Have> {
        let _ = device;
        None
    }
    /// Zapamiętany `Have`, którego skrót równa się `hash`.
    fn recall_by_hash(&self, hash: [u8; 8]) -> Option<Have> {
        let _ = hash;
        None
    }
    /// Ostatni rozmówca (do `known_peer_hash` w `Hello`, gdy rozmówca jest jeszcze nieznany).
    fn last_peer(&self) -> Option<([u8; 8], Have)> {
        None
    }
    /// Dopisuje raporty przeskoków (ostatnie 50). `from` = urządzenie, od którego przyszły
    /// (nie odsyłamy mu ich z powrotem). Duplikaty są pomijane.
    fn push_hops(&mut self, hops: Vec<HopReport>, from: Option<[u8; 8]>) {
        let _ = (hops, from);
    }
    /// Raporty, których `peer` jeszcze nie dostał (najwyżej 50); oznacza je jako przekazane.
    fn hops_for_peer(&mut self, peer: [u8; 8]) -> Vec<HopReport> {
        let _ = peer;
        Vec::new()
    }
}

// ───────────────────────── wspólne pomocnicze ─────────────────────────

/// Numer pola `payload` w `EventBody` (kolumna `kind`).
pub fn kind_of(p: &Payload) -> u32 {
    match p {
        Payload::KeyGrant(_) => 10,
        Payload::KeyRevoked(_) => 11,
        Payload::SiteUpsert(_) => 12,
        Payload::SiteStatus(_) => 13,
        Payload::Need(_) => 14,
        Payload::Order(_) => 15,
        Payload::Proposal(_) => 17,
        Payload::ProposalAnswer(_) => 18,
        Payload::OrderProgress(_) => 19,
        Payload::DeliveryConfirmed(_) => 20,
        Payload::Obstruction(_) => 21,
        Payload::Chat(_) => 23,
        Payload::Announcement(_) => 24,
        Payload::Beacon(_) => 25,
        Payload::StockSet(_) => 40,
        Payload::OfferIssued(_) => 41,
        Payload::OfferAnswered(_) => 42,
        Payload::VehicleAvail(_) => 43,
    }
}

/// Zakres wynikający z numeru pola (spec 03 §2).
pub fn scope_of_kind(kind: u32) -> Scope {
    match kind {
        40 => Scope::Direct,
        41..=43 => Scope::Server,
        _ => Scope::Mesh,
    }
}

/// Moment wygaśnięcia w ms (0 = nigdy): część czasowa `hlc` + `ttl_s`.
pub fn expires_ms(hlc: Hlc, ttl_s: u32) -> u64 {
    if ttl_s == 0 {
        0
    } else {
        (hlc.0 >> 16) + u64::from(ttl_s) * 1000
    }
}

/// Wygasłe = `teraz` >= moment wygaśnięcia (jak w sz-core).
pub fn is_expired(expires_ms: u64, now_ms: u64) -> bool {
    expires_ms != 0 && now_ms >= expires_ms
}

/// Koszt zdarzenia w `EventList` na przewodzie (treść + znacznik + długość).
pub fn wire_cost(ev: &SignedEvent) -> usize {
    let n = ev.encoded_len();
    n + 1 + prost::length_delimiter_len(n)
}

/// Kandydat do wysyłki z kluczem sortowania z spec 03 §6.
struct Cand {
    class: u8,
    rank: u8,
    hlc: u64,
    author: AuthorId,
    seq: u64,
    ev: SignedEvent,
}

fn rank_of(class: u8, kind: u32) -> u8 {
    if class != 0 {
        return 0;
    }
    match kind {
        11 => 0, // KeyRevoked
        10 => 1, // KeyGrant
        _ => 2,
    }
}

/// Sortuje wg spec 03 §6 i obcina do `max_bytes` (0 = bez limitu).
/// Obcięcie jest ścisłe: pierwsze zdarzenie, które się nie mieści, kończy listę
/// (niższy priorytet nie wyprzedza wyższego).
fn pick(mut cands: Vec<Cand>, max_bytes: usize) -> Vec<SignedEvent> {
    cands.sort_by_key(|c| (c.class, c.rank, Reverse(c.hlc), c.author, c.seq));
    let mut out = Vec::new();
    let mut used = 0usize;
    for c in cands {
        let cost = wire_cost(&c.ev);
        if max_bytes != 0 && used + cost > max_bytes {
            break;
        }
        used += cost;
        out.push(c.ev);
    }
    out
}

/// Dolicza do `Have` granice numeracji: autor ma „obecne” `1..=granica`.
fn add_floors(h: &mut Have, floors: &BTreeMap<AuthorId, u64>) {
    for (a, f) in floors {
        h.0.entry(*a).or_default().insert_range(1, *f);
    }
}

/// Pamięć rozmówców i raportów przeskoków (wspólna dla obu magazynów).
#[derive(Debug, Default)]
struct Book {
    peers: Vec<([u8; 8], Have)>,
    hops: VecDeque<(u64, Option<[u8; 8]>, HopReport)>,
    next_hop: u64,
    cursors: HashMap<[u8; 8], u64>,
    demo: bool,
}

impl Book {
    fn remember(&mut self, device: [u8; 8], have: Have) {
        self.peers.retain(|(d, _)| *d != device);
        self.peers.push((device, have));
        if self.peers.len() > PEER_MEMORY {
            let extra = self.peers.len() - PEER_MEMORY;
            self.peers.drain(..extra);
        }
    }

    fn recall(&self, device: [u8; 8]) -> Option<Have> {
        self.peers.iter().find(|(d, _)| *d == device).map(|(_, h)| h.clone())
    }

    fn by_hash(&self, hash: [u8; 8]) -> Option<Have> {
        self.peers.iter().rev().find(|(_, h)| h.hash() == hash).map(|(_, h)| h.clone())
    }

    fn last(&self) -> Option<([u8; 8], Have)> {
        self.peers.last().cloned()
    }

    fn push_hops(&mut self, hops: Vec<HopReport>, from: Option<[u8; 8]>) {
        for h in hops {
            let dup = self.hops.iter().any(|(_, _, o)| {
                o.from_device == h.from_device
                    && o.to_device == h.to_device
                    && o.at_ms == h.at_ms
                    && o.bytes == h.bytes
                    && o.events == h.events
            });
            if dup {
                continue;
            }
            self.hops.push_back((self.next_hop, from, h));
            self.next_hop += 1;
            while self.hops.len() > HOP_RING {
                self.hops.pop_front();
            }
        }
    }

    fn hops_for(&mut self, peer: [u8; 8]) -> Vec<HopReport> {
        let cursor = self.cursors.get(&peer).copied();
        let out: Vec<HopReport> = self
            .hops
            .iter()
            .filter(|(i, from, h)| {
                cursor.is_none_or(|c| *i > c)
                    && *from != Some(peer)
                    && h.from_device != peer.as_slice()
                    && h.to_device != peer.as_slice()
            })
            .map(|(_, _, h)| h.clone())
            .collect();
        if self.next_hop > 0 {
            self.cursors.insert(peer, self.next_hop - 1);
        }
        out
    }
}

// ───────────────────────── MemStore ─────────────────────────

/// Magazyn w pamięci (testy, symulator).
#[derive(Debug, Default)]
pub struct MemStore {
    rows: BTreeMap<(AuthorId, u64), StoredEvent>,
    floors: BTreeMap<AuthorId, u64>,
    book: Book,
}

impl MemStore {
    pub fn new() -> MemStore {
        MemStore::default()
    }

    fn missing(&self, peer: &Have, now_ms: u64, max_bytes: usize, direct: bool) -> Vec<SignedEvent> {
        let mut cands = Vec::new();
        for ((author, seq), row) in &self.rows {
            let v = &row.v;
            let ok_scope = match v.scope {
                Scope::Mesh => true,
                Scope::Direct => direct,
                Scope::Server => false,
            };
            if !ok_scope || peer.contains(author, *seq) || is_expired(expires_ms(v.hlc, v.ttl_s), now_ms) {
                continue;
            }
            cands.push(Cand {
                class: v.class,
                rank: rank_of(v.class, kind_of(&v.payload)),
                hlc: v.hlc.0,
                author: *author,
                seq: *seq,
                ev: v.raw.clone(),
            });
        }
        pick(cands, max_bytes)
    }
}

impl EventStore for MemStore {
    fn insert(&mut self, v: &Verified, via: Via, now_ms: u64) -> anyhow::Result<bool> {
        let key = (v.author, v.seq);
        if self.rows.contains_key(&key) {
            return Ok(false);
        }
        self.rows.insert(key, StoredEvent { v: v.clone(), via, received_ms: now_ms });
        Ok(true)
    }

    fn have(&self) -> Have {
        let mut h = Have::default();
        for (a, s) in self.rows.keys() {
            h.insert(*a, *s);
        }
        add_floors(&mut h, &self.floors);
        h
    }

    fn mesh_have(&self) -> Have {
        let mut h = Have::default();
        for ((a, s), r) in &self.rows {
            if r.v.scope == Scope::Mesh {
                h.insert(*a, *s);
            }
        }
        add_floors(&mut h, &self.floors);
        h
    }

    fn has_events(&self) -> bool {
        !self.rows.is_empty()
    }

    fn seq_floors(&self) -> BTreeMap<AuthorId, u64> {
        self.floors.clone()
    }

    fn seq_floor(&self, author: AuthorId) -> u64 {
        self.floors.get(&author).copied().unwrap_or(0)
    }

    fn raise_seq_floor(&mut self, author: AuthorId, floor: u64) -> anyhow::Result<()> {
        let f = self.floors.entry(author).or_insert(0);
        *f = (*f).max(floor);
        Ok(())
    }

    fn missing_for(&self, peer: &Have, now_ms: u64, max_bytes: usize) -> Vec<SignedEvent> {
        self.missing(peer, now_ms, max_bytes, false)
    }

    fn missing_for_server(&self, server_have: &Have, now_ms: u64, max_bytes: usize) -> Vec<SignedEvent> {
        self.missing(server_have, now_ms, max_bytes, true)
    }

    fn next_seq(&self, author: AuthorId) -> u64 {
        let last = self.rows.range((author, 0)..=(author, u64::MAX)).next_back().map_or(0, |((_, s), _)| *s);
        last.max(self.floors.get(&author).copied().unwrap_or(0)) + 1
    }

    fn replay(&self, f: &mut dyn FnMut(&StoredEvent)) {
        let mut all: Vec<&StoredEvent> = self.rows.values().collect();
        all.sort_by_key(|e| (e.v.hlc, e.v.author, e.v.seq));
        for e in all {
            f(e);
        }
    }

    fn purge_author_after(&mut self, author: AuthorId, last_valid_seq: u64) -> anyhow::Result<()> {
        self.rows.retain(|(a, s), _| !(*a == author && *s > last_valid_seq));
        Ok(())
    }

    fn set_demo(&mut self, demo: bool) {
        self.book.demo = demo;
    }
    fn is_demo(&self) -> bool {
        self.book.demo
    }
    fn remember_peer(&mut self, device: [u8; 8], have: Have) {
        self.book.remember(device, have);
    }
    fn recall_peer(&self, device: [u8; 8]) -> Option<Have> {
        self.book.recall(device)
    }
    fn recall_by_hash(&self, hash: [u8; 8]) -> Option<Have> {
        self.book.by_hash(hash)
    }
    fn last_peer(&self) -> Option<([u8; 8], Have)> {
        self.book.last()
    }
    fn push_hops(&mut self, hops: Vec<HopReport>, from: Option<[u8; 8]>) {
        self.book.push_hops(hops, from);
    }
    fn hops_for_peer(&mut self, peer: [u8; 8]) -> Vec<HopReport> {
        self.book.hops_for(peer)
    }
}

// ───────────────────────── SqliteStore ─────────────────────────

#[derive(Clone, PartialEq, prost::Message)]
struct PeerMemP {
    #[prost(bytes = "vec", tag = "1")]
    device: Vec<u8>,
    #[prost(message, optional, tag = "2")]
    have: Option<pb::Have>,
}

#[derive(Clone, PartialEq, prost::Message)]
struct PeerMemListP {
    #[prost(message, repeated, tag = "1")]
    peers: Vec<PeerMemP>,
}

const SCHEMA: &str = "
CREATE TABLE IF NOT EXISTS events (
  author      BLOB    NOT NULL,
  seq         INTEGER NOT NULL,
  hlc         INTEGER NOT NULL,
  kind        INTEGER NOT NULL,
  class       INTEGER NOT NULL,
  expires_ms  INTEGER NOT NULL,
  via         INTEGER NOT NULL,
  received_ms INTEGER NOT NULL,
  body        BLOB    NOT NULL,
  sig         BLOB    NOT NULL,
  PRIMARY KEY (author, seq)
);
CREATE TABLE IF NOT EXISTS meta (key TEXT PRIMARY KEY, value BLOB);
CREATE TABLE IF NOT EXISTS seq_floors (author BLOB PRIMARY KEY, floor INTEGER NOT NULL);
";

/// Magazyn SQLite (WAL, `synchronous = NORMAL`). Stany `Have` trzyma też w pamięci.
#[derive(Debug)]
pub struct SqliteStore {
    conn: Connection,
    have: Have,
    mesh: Have,
    floors: BTreeMap<AuthorId, u64>,
    book: Book,
}

impl SqliteStore {
    pub fn open(path: &Path) -> anyhow::Result<SqliteStore> {
        let conn = Connection::open(path)?;
        // Zajęta baza (np. równoległy odczyt/checkpoint) ma czekać, a nie kończyć się błędem SQLITE_BUSY.
        conn.busy_timeout(std::time::Duration::from_millis(5000))?;
        conn.pragma_update(None, "journal_mode", "WAL")?;
        conn.pragma_update(None, "synchronous", "NORMAL")?;
        Self::init(conn)
    }

    /// Baza w pamięci (testy).
    pub fn open_in_memory() -> anyhow::Result<SqliteStore> {
        Self::init(Connection::open_in_memory()?)
    }

    fn init(conn: Connection) -> anyhow::Result<SqliteStore> {
        conn.execute_batch(SCHEMA)?;
        let mut s = SqliteStore {
            conn,
            have: Have::default(),
            mesh: Have::default(),
            floors: BTreeMap::new(),
            book: Book::default(),
        };
        {
            let mut st = s.conn.prepare("SELECT author, floor FROM seq_floors")?;
            let rows = st.query_map([], |r| Ok((r.get::<_, Vec<u8>>(0)?, r.get::<_, i64>(1)?)))?;
            for row in rows {
                let (a, f) = row?;
                if let Ok(a) = AuthorId::try_from(a.as_slice()) {
                    s.floors.insert(a, f as u64);
                }
            }
        }
        s.reload_have()?;
        if let Some(blob) = s
            .conn
            .query_row("SELECT value FROM meta WHERE key = 'peers'", [], |r| r.get::<_, Vec<u8>>(0))
            .optional()?
        {
            if let Ok(list) = PeerMemListP::decode(blob.as_slice()) {
                for p in list.peers {
                    if let (Ok(dev), Some(h)) = (<[u8; 8]>::try_from(p.device.as_slice()), p.have) {
                        s.book.peers.push((dev, Have::from_proto(&h)));
                    }
                }
            }
        }
        Ok(s)
    }

    fn reload_have(&mut self) -> anyhow::Result<()> {
        let mut have = Have::default();
        let mut mesh = Have::default();
        let mut st = self.conn.prepare("SELECT author, seq, kind FROM events")?;
        let rows = st.query_map([], |r| {
            Ok((r.get::<_, Vec<u8>>(0)?, r.get::<_, i64>(1)?, r.get::<_, i64>(2)?))
        })?;
        for row in rows {
            let (a, s, k) = row?;
            let Ok(a) = AuthorId::try_from(a.as_slice()) else { continue };
            have.insert(a, s as u64);
            if scope_of_kind(k as u32) == Scope::Mesh {
                mesh.insert(a, s as u64);
            }
        }
        drop(st);
        add_floors(&mut have, &self.floors);
        add_floors(&mut mesh, &self.floors);
        self.have = have;
        self.mesh = mesh;
        Ok(())
    }

    fn persist_peers(&self) {
        let list = PeerMemListP {
            peers: self
                .book
                .peers
                .iter()
                .map(|(d, h)| PeerMemP { device: d.to_vec(), have: Some(h.to_proto()) })
                .collect(),
        };
        // Pamięć rozmówców to tylko optymalizacja transferu; błąd zapisu nie psuje danych.
        let _ = self.conn.execute(
            "INSERT OR REPLACE INTO meta (key, value) VALUES ('peers', ?1)",
            params![list.encode_to_vec()],
        );
    }

    fn missing(&self, peer: &Have, now_ms: u64, max_bytes: usize, direct: bool) -> Vec<SignedEvent> {
        let run = || -> anyhow::Result<Vec<SignedEvent>> {
            let mut st = self.conn.prepare_cached(
                "SELECT author, seq, class, kind, hlc, body, sig FROM events \
                 WHERE class < 9 AND (expires_ms = 0 OR expires_ms > ?1)",
            )?;
            let mut rows = st.query(params![now_ms as i64])?;
            let mut cands = Vec::new();
            while let Some(r) = rows.next()? {
                let author_ref = r.get_ref(0)?.as_blob()?;
                let Ok(author) = AuthorId::try_from(author_ref) else { continue };
                let seq = r.get::<_, i64>(1)? as u64;
                let kind = r.get::<_, i64>(3)? as u32;
                if peer.contains(&author, seq) || (scope_of_kind(kind) == Scope::Direct && !direct) {
                    continue;
                }
                let class = r.get::<_, i64>(2)? as u8;
                cands.push(Cand {
                    class,
                    rank: rank_of(class, kind),
                    hlc: r.get::<_, i64>(4)? as u64,
                    author,
                    seq,
                    ev: SignedEvent { body: r.get(5)?, sig: r.get(6)? },
                });
            }
            Ok(pick(cands, max_bytes))
        };
        run().expect("błąd odczytu magazynu SQLite")
    }

    fn stored_from_row(r: &rusqlite::Row<'_>) -> rusqlite::Result<Option<StoredEvent>> {
        let body: Vec<u8> = r.get(5)?;
        let sig: Vec<u8> = r.get(6)?;
        let class = r.get::<_, i64>(2)? as u8;
        let kind = r.get::<_, i64>(3)? as u32;
        let Ok(eb) = pb::EventBody::decode(body.as_slice()) else { return Ok(None) };
        let (Some(payload), Ok(author)) = (eb.payload, AuthorId::try_from(r.get_ref(0)?.as_blob()?)) else {
            return Ok(None);
        };
        Ok(Some(StoredEvent {
            v: Verified {
                author,
                seq: r.get::<_, i64>(1)? as u64,
                hlc: Hlc(r.get::<_, i64>(4)? as u64),
                ttl_s: eb.ttl_s,
                payload,
                class,
                scope: scope_of_kind(kind),
                raw: SignedEvent { body, sig },
            },
            via: Via::from_code(r.get(7)?),
            received_ms: r.get::<_, i64>(8)? as u64,
        }))
    }
}

impl EventStore for SqliteStore {
    fn insert(&mut self, v: &Verified, via: Via, now_ms: u64) -> anyhow::Result<bool> {
        let kind = kind_of(&v.payload);
        let class = if v.scope == Scope::Server { 9 } else { i64::from(v.class) };
        let n = self.conn.execute(
            "INSERT OR IGNORE INTO events \
             (author, seq, hlc, kind, class, expires_ms, via, received_ms, body, sig) \
             VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10)",
            params![
                v.author.as_slice(),
                v.seq as i64,
                v.hlc.0 as i64,
                i64::from(kind),
                class,
                expires_ms(v.hlc, v.ttl_s) as i64,
                via.code(),
                now_ms as i64,
                v.raw.body,
                v.raw.sig,
            ],
        )?;
        if n == 0 {
            return Ok(false);
        }
        self.have.insert(v.author, v.seq);
        if scope_of_kind(kind) == Scope::Mesh {
            self.mesh.insert(v.author, v.seq);
        }
        Ok(true)
    }

    fn have(&self) -> Have {
        self.have.clone()
    }

    fn mesh_have(&self) -> Have {
        self.mesh.clone()
    }

    fn missing_for(&self, peer: &Have, now_ms: u64, max_bytes: usize) -> Vec<SignedEvent> {
        self.missing(peer, now_ms, max_bytes, false)
    }

    fn missing_for_server(&self, server_have: &Have, now_ms: u64, max_bytes: usize) -> Vec<SignedEvent> {
        self.missing(server_have, now_ms, max_bytes, true)
    }

    // `have` zawiera już granice numeracji, więc `next_seq` leży zawsze powyżej nich.
    fn next_seq(&self, author: AuthorId) -> u64 {
        self.have.0.get(&author).and_then(|r| r.max()).map_or(1, |m| m + 1)
    }

    fn has_events(&self) -> bool {
        self.conn
            .query_row("SELECT EXISTS(SELECT 1 FROM events)", [], |r| r.get::<_, i64>(0))
            .map(|n| n != 0)
            .expect("błąd odczytu magazynu SQLite")
    }

    fn seq_floors(&self) -> BTreeMap<AuthorId, u64> {
        self.floors.clone()
    }

    fn seq_floor(&self, author: AuthorId) -> u64 {
        self.floors.get(&author).copied().unwrap_or(0)
    }

    fn raise_seq_floor(&mut self, author: AuthorId, floor: u64) -> anyhow::Result<()> {
        let f = self.floors.get(&author).copied().unwrap_or(0).max(floor);
        self.conn.execute(
            "INSERT OR REPLACE INTO seq_floors (author, floor) VALUES (?1, ?2)",
            params![author.as_slice(), f as i64],
        )?;
        self.floors.insert(author, f);
        self.have.0.entry(author).or_default().insert_range(1, f);
        self.mesh.0.entry(author).or_default().insert_range(1, f);
        Ok(())
    }

    fn replay(&self, f: &mut dyn FnMut(&StoredEvent)) {
        let mut run = || -> anyhow::Result<()> {
            let mut st = self.conn.prepare(
                "SELECT author, seq, class, kind, hlc, body, sig, via, received_ms FROM events \
                 ORDER BY hlc, author, seq",
            )?;
            let mut rows = st.query([])?;
            while let Some(r) = rows.next()? {
                if let Some(e) = Self::stored_from_row(r)? {
                    f(&e);
                }
            }
            Ok(())
        };
        run().expect("błąd odczytu magazynu SQLite");
    }

    fn purge_author_after(&mut self, author: AuthorId, last_valid_seq: u64) -> anyhow::Result<()> {
        // `seq` jest zapisany jako i64 przez rzutowanie `as` (seq ≥ 2^63 → liczba ujemna), więc
        // porównanie `seq > ?` w SQL nie oddaje porównania u64. Rozbijamy je na dwa przedziały.
        let last = last_valid_seq as i64;
        if last_valid_seq < (1u64 << 63) {
            // Usuwamy: (last, i64::MAX] oraz wszystkie zapisane jako ujemne (seq ≥ 2^63).
            self.conn.execute(
                "DELETE FROM events WHERE author = ?1 AND (seq > ?2 OR seq < 0)",
                params![author.as_slice(), last],
            )?;
        } else {
            // `last` ≥ 2^63 jest zapisane jako ujemne: usuwamy tylko ujemne większe od niego.
            self.conn.execute(
                "DELETE FROM events WHERE author = ?1 AND seq < 0 AND seq > ?2",
                params![author.as_slice(), last],
            )?;
        }
        self.reload_have()
    }

    fn set_demo(&mut self, demo: bool) {
        self.book.demo = demo;
    }
    fn is_demo(&self) -> bool {
        self.book.demo
    }
    fn remember_peer(&mut self, device: [u8; 8], have: Have) {
        self.book.remember(device, have);
        self.persist_peers();
    }
    fn recall_peer(&self, device: [u8; 8]) -> Option<Have> {
        self.book.recall(device)
    }
    fn recall_by_hash(&self, hash: [u8; 8]) -> Option<Have> {
        self.book.by_hash(hash)
    }
    fn last_peer(&self) -> Option<([u8; 8], Have)> {
        self.book.last()
    }
    fn push_hops(&mut self, hops: Vec<HopReport>, from: Option<[u8; 8]>) {
        self.book.push_hops(hops, from);
    }
    fn hops_for_peer(&mut self, peer: [u8; 8]) -> Vec<HopReport> {
        self.book.hops_for(peer)
    }
}
