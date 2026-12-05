//! sz-sync — zakresy, magazyn zdarzeń, węzeł, sesja uzgadniania, kompresja (spec 05 §7, spec 03 §5).
//!
//! Szkielet S1: sygnatury (`todo!()`) i test kompresji ze słownikiem. Logikę wypełnia paczka R2.
// Stuby: parametry są jeszcze nieużywane.
#![allow(unused_variables, dead_code)]

pub mod compress;

use std::collections::BTreeMap;

use sz_core::pb::{HopReport, SignedEvent, SyncRequest, SyncResponse};
use sz_core::{AuthorId, HlcClock, Keypair, Origin, Payload, Reject, Trust, Verified};

/// Zbiór numerów `seq` jako zakresy domknięte, rosnąco.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct RangeSet;

impl RangeSet {
    pub fn insert(&mut self, seq: u64) {
        todo!()
    }
    pub fn contains(&self, seq: u64) -> bool {
        todo!()
    }
    /// Pary `[od, do]` włącznie, rosnąco (kształt `AuthorRanges.ranges`).
    pub fn to_pairs(&self) -> Vec<(u64, u64)> {
        todo!()
    }
    pub fn from_pairs(pairs: &[(u64, u64)]) -> RangeSet {
        todo!()
    }
}

/// „Co mam”: zakresy `seq` na autora.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct Have(pub BTreeMap<AuthorId, RangeSet>);

impl Have {
    pub fn to_proto(&self) -> sz_core::pb::Have {
        todo!()
    }
    pub fn from_proto(p: &sz_core::pb::Have) -> Have {
        todo!()
    }
}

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

#[derive(Debug, Clone)]
pub struct StoredEvent {
    pub v: Verified,
    pub via: Via,
    pub received_ms: u64,
}

pub trait EventStore: Send {
    /// `true` = zdarzenie nowe.
    fn insert(&mut self, v: &Verified, via: Via, now_ms: u64) -> anyhow::Result<bool>;
    fn have(&self) -> Have;
    /// Zakres mesh, niewygasłe, wg priorytetu (spec 03 §6), do `max_bytes`.
    fn missing_for(&self, peer: &Have, now_ms: u64, max_bytes: usize) -> Vec<SignedEvent>;
    fn next_seq(&self, author: AuthorId) -> u64;
    /// Rosnąco wg `(hlc, author, seq)`.
    fn replay(&self, f: &mut dyn FnMut(&StoredEvent));
    fn purge_author_after(&mut self, author: AuthorId, last_valid_seq: u64) -> anyhow::Result<()>;
}

#[derive(Debug)]
pub struct SqliteStore;

impl SqliteStore {
    pub fn open(path: &std::path::Path) -> anyhow::Result<SqliteStore> {
        todo!()
    }
}

#[derive(Debug, Default)]
pub struct MemStore;

impl MemStore {
    pub fn new() -> MemStore {
        todo!()
    }
}

impl EventStore for SqliteStore {
    fn insert(&mut self, v: &Verified, via: Via, now_ms: u64) -> anyhow::Result<bool> {
        todo!()
    }
    fn have(&self) -> Have {
        todo!()
    }
    fn missing_for(&self, peer: &Have, now_ms: u64, max_bytes: usize) -> Vec<SignedEvent> {
        todo!()
    }
    fn next_seq(&self, author: AuthorId) -> u64 {
        todo!()
    }
    fn replay(&self, f: &mut dyn FnMut(&StoredEvent)) {
        todo!()
    }
    fn purge_author_after(&mut self, author: AuthorId, last_valid_seq: u64) -> anyhow::Result<()> {
        todo!()
    }
}

impl EventStore for MemStore {
    fn insert(&mut self, v: &Verified, via: Via, now_ms: u64) -> anyhow::Result<bool> {
        todo!()
    }
    fn have(&self) -> Have {
        todo!()
    }
    fn missing_for(&self, peer: &Have, now_ms: u64, max_bytes: usize) -> Vec<SignedEvent> {
        todo!()
    }
    fn next_seq(&self, author: AuthorId) -> u64 {
        todo!()
    }
    fn replay(&self, f: &mut dyn FnMut(&StoredEvent)) {
        todo!()
    }
    fn purge_author_after(&mut self, author: AuthorId, last_valid_seq: u64) -> anyhow::Result<()> {
        todo!()
    }
}

/// Węzeł: zaufanie, magazyn, zegar, tożsamość urządzenia.
pub struct Node {
    pub trust: Trust,
    pub store: Box<dyn EventStore>,
    pub clock: HlcClock,
    pub device: [u8; 8],
    pub label: String,
}

impl Node {
    /// Weryfikuje i zapisuje zdarzenie. `Ok(None)` = duplikat.
    pub fn ingest(
        &mut self,
        ev: SignedEvent,
        via: Via,
        origin: Origin,
        now_ms: u64,
    ) -> Result<Option<Verified>, Reject> {
        todo!()
    }
    /// Tworzy, podpisuje i zapisuje własne zdarzenie.
    pub fn emit(&mut self, kp: &Keypair, payload: Payload, now_ms: u64) -> Verified {
        todo!()
    }
}

/// Ramka sesji telefon ↔ telefon (proto `Frame`).
pub type Frame = sz_core::pb::Frame;

/// Wynik przetworzenia ramki: ramki do odesłania, nowe zdarzenia, raporty przeskoków.
#[derive(Debug, Default)]
pub struct SessionOut {
    pub frames: Vec<Frame>,
    pub accepted: Vec<Verified>,
    pub rejected: Vec<Reject>,
    pub hops: Vec<HopReport>,
    pub done: bool,
}

/// Sesja uzgadniania (spec 03 §5).
#[derive(Debug, Default)]
pub struct Session;

impl Session {
    /// Pierwsza ramka (`Hello`).
    pub fn start(node: &Node) -> Frame {
        todo!()
    }
    pub fn on_frame(&mut self, node: &mut Node, frame: Frame, via: Via, now_ms: u64) -> SessionOut {
        todo!()
    }
}

/// Obsługa `POST /v1/sync` po stronie serwera. Zwraca odpowiedź, nowe zdarzenia i raporty przeskoków.
pub fn handle_sync(
    node: &mut Node,
    req: SyncRequest,
    now_ms: u64,
) -> (SyncResponse, Vec<Verified>, Vec<HopReport>) {
    todo!()
}
