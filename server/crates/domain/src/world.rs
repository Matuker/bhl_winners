//! Surowy magazyn projekcji i `World::apply`.
//!
//! Zasada niezależności od kolejności: `apply` tylko odkłada zdarzenia w mapach
//! kluczowanych tożsamością (`(autor, seq)`) albo wyborem „ostatni wg seq autora”;
//! cały stan pochodny (role, zlecenia, magazyny…) liczy się leniwie z kompletu zdarzeń
//! w `derive::build`, więc kolejność dotarcia nie ma znaczenia.

use std::collections::{BTreeMap, BTreeSet};
use std::sync::OnceLock;

use prost::Message;
use sz_core::pb;
use sz_core::{AuthorId, Payload};
use sz_sync::{StoredEvent, Via};

use crate::derive::{self, Core};
use crate::Scenario;

pub type EvKey = (AuthorId, u64);

/// Zdarzenie z metadanymi lokalnymi (źródło, czas odbioru, rozmiar).
#[derive(Debug, Clone)]
pub struct Rec<T> {
    pub author: AuthorId,
    pub seq: u64,
    pub hlc: u64,
    pub ttl_s: u32,
    pub via: Via,
    pub received_ms: u64,
    pub bytes: u32,
    pub p: T,
}

impl<T> Rec<T> {
    pub fn key(&self) -> EvKey {
        (self.author, self.seq)
    }
    /// Część czasowa HLC (ms).
    pub fn at_ms(&self) -> u64 {
        self.hlc >> 16
    }
    /// Porządek całkowity zdarzeń: `(hlc, autor, seq)`.
    pub fn ord(&self) -> (u64, AuthorId, u64) {
        (self.hlc, self.author, self.seq)
    }
    /// Chwila wygaśnięcia; `None` = bez wygasania.
    pub fn expires_ms(&self) -> Option<u64> {
        (self.ttl_s > 0).then(|| self.at_ms() + u64::from(self.ttl_s) * 1000)
    }
    pub fn expired_at(&self, now_ms: u64) -> bool {
        self.expires_ms().is_some_and(|e| now_ms >= e)
    }
}

fn via_rank(v: Via) -> u8 {
    match v {
        Via::Local => 0,
        Via::Server => 1,
        Via::Nearby => 2,
        Via::Lan => 3,
        Via::Sim => 4,
        Via::Http => 5,
    }
}

fn meta_key<T>(r: &Rec<T>) -> (u64, u8) {
    (r.received_ms, via_rank(r.via))
}

/// Wstawia zdarzenie po tożsamości; przy powtórce zostaje wariant o mniejszych metadanych
/// (deterministycznie, niezależnie od kolejności).
fn put_exact<T>(map: &mut BTreeMap<EvKey, Rec<T>>, r: Rec<T>) {
    match map.get(&r.key()) {
        Some(o) if meta_key(o) <= meta_key(&r) => {}
        _ => {
            map.insert(r.key(), r);
        }
    }
}

/// Zostawia dla klucza `k` zdarzenie o najwyższym `seq` (ten sam autor — rozstrzyga `seq`).
fn put_latest<K: Ord, T>(map: &mut BTreeMap<K, Rec<T>>, k: K, r: Rec<T>) {
    let replace = match map.get(&k) {
        None => true,
        Some(o) => r.seq > o.seq || (r.seq == o.seq && meta_key(&r) < meta_key(o)),
    };
    if replace {
        map.insert(k, r);
    }
}

#[derive(Debug, Default)]
pub struct Raw {
    pub grants: BTreeMap<EvKey, Rec<pb::KeyGrant>>,
    /// Najmniejsze `last_valid_seq` ogłoszone dla autora.
    pub revoked: BTreeMap<AuthorId, u64>,
    pub site_upserts: BTreeMap<(u32, AuthorId), Rec<pb::SiteUpsert>>,
    pub statuses: BTreeMap<(u32, AuthorId), Rec<pb::SiteStatusSet>>,
    pub needs: BTreeMap<EvKey, Rec<pb::NeedReported>>,
    pub orders: BTreeMap<EvKey, Rec<pb::OrderSet>>,
    pub proposals: BTreeMap<EvKey, Rec<pb::Proposal>>,
    pub answers: BTreeMap<EvKey, Rec<pb::ProposalAnswer>>,
    pub progress: BTreeMap<EvKey, Rec<pb::OrderProgress>>,
    pub confirms: BTreeMap<EvKey, Rec<pb::DeliveryConfirmed>>,
    pub offers: BTreeMap<EvKey, Rec<pb::OfferIssued>>,
    pub offer_answers: BTreeMap<EvKey, Rec<pb::OfferAnswered>>,
    pub obstructions: BTreeMap<EvKey, Rec<pb::ObstructionObs>>,
    pub chats: BTreeMap<EvKey, Rec<pb::ChatMessage>>,
    pub announcements: BTreeMap<EvKey, Rec<pb::Announcement>>,
    /// Ostatni sygnał pozycji na `(pojazd, autor)`.
    pub beacons: BTreeMap<(u32, AuthorId), Rec<pb::PositionBeacon>>,
    pub stock_sets: BTreeMap<EvKey, Rec<pb::StockSet>>,
    pub vehicle_avail: BTreeMap<EvKey, Rec<pb::VehicleAvailability>>,
    /// Najpóźniejszy czas (część czasowa HLC) zdarzenia danego autora — do „ostatniego kontaktu”.
    pub last_event_ms: BTreeMap<AuthorId, u64>,
}

/// Projekcja zdarzeń: punkty, potrzeby, zlecenia, oferty, pojazdy, magazyny, utrudnienia.
#[derive(Debug)]
pub struct World {
    pub(crate) scenario: Scenario,
    pub(crate) demo_timeouts: bool,
    pub(crate) raw: Raw,
    pub(crate) silent_notified: BTreeSet<u32>,
    core: OnceLock<Core>,
    applied: usize,
}

impl World {
    pub fn new(s: &Scenario) -> World {
        World {
            scenario: s.clone(),
            demo_timeouts: true,
            raw: Raw::default(),
            silent_notified: BTreeSet::new(),
            core: OnceLock::new(),
            applied: 0,
        }
    }

    /// Krótkie czasy progów braku kontaktu z kierowcą (demo: 60 s / 3 min zamiast 10 / 30 min).
    /// Domyślnie włączone, jak `--demo-timeouts`.
    pub fn set_demo_timeouts(&mut self, demo: bool) {
        self.demo_timeouts = demo;
    }

    pub fn scenario(&self) -> &Scenario {
        &self.scenario
    }

    /// Liczba wywołań `apply` (diagnostyka).
    pub fn applied(&self) -> usize {
        self.applied
    }

    pub(crate) fn core(&self) -> &Core {
        self.core.get_or_init(|| derive::build(&self.raw, &self.scenario))
    }

    /// Projekcja jednego zdarzenia. Idempotentna i niezależna od kolejności.
    pub fn apply(&mut self, ev: &StoredEvent) {
        let v = &ev.v;
        let r = &mut self.raw;
        let wall = v.hlc.0 >> 16;
        let last = r.last_event_ms.entry(v.author).or_insert(0);
        *last = (*last).max(wall);
        self.core = OnceLock::new();
        self.applied += 1;
        match &v.payload {
            Payload::KeyGrant(p) => put_exact(&mut r.grants, mk(ev, p.clone())),
            Payload::KeyRevoked(p) => {
                if let Ok(a) = <AuthorId>::try_from(p.author.as_slice()) {
                    let e = r.revoked.entry(a).or_insert(p.last_valid_seq);
                    *e = (*e).min(p.last_valid_seq);
                }
            }
            Payload::SiteUpsert(p) => put_latest(&mut r.site_upserts, (p.site_id, v.author), mk(ev, p.clone())),
            Payload::SiteStatus(p) => put_latest(&mut r.statuses, (p.site_id, v.author), mk(ev, p.clone())),
            Payload::Need(p) => put_exact(&mut r.needs, mk(ev, p.clone())),
            Payload::Order(p) => put_exact(&mut r.orders, mk(ev, p.clone())),
            Payload::Proposal(p) => put_exact(&mut r.proposals, mk(ev, p.clone())),
            Payload::ProposalAnswer(p) => put_exact(&mut r.answers, mk(ev, p.clone())),
            Payload::OrderProgress(p) => put_exact(&mut r.progress, mk(ev, p.clone())),
            Payload::DeliveryConfirmed(p) => put_exact(&mut r.confirms, mk(ev, p.clone())),
            Payload::Obstruction(p) => put_exact(&mut r.obstructions, mk(ev, p.clone())),
            Payload::Chat(p) => put_exact(&mut r.chats, mk(ev, p.clone())),
            Payload::Announcement(p) => put_exact(&mut r.announcements, mk(ev, p.clone())),
            Payload::Beacon(p) => put_latest(&mut r.beacons, (p.vehicle_id, v.author), mk(ev, p.clone())),
            Payload::StockSet(p) => put_exact(&mut r.stock_sets, mk(ev, p.clone())),
            Payload::OfferIssued(p) => put_exact(&mut r.offers, mk(ev, p.clone())),
            Payload::OfferAnswered(p) => put_exact(&mut r.offer_answers, mk(ev, p.clone())),
            Payload::VehicleAvail(p) => put_exact(&mut r.vehicle_avail, mk(ev, p.clone())),
        }
    }
}

fn mk<T>(ev: &StoredEvent, p: T) -> Rec<T> {
    let v = &ev.v;
    Rec {
        author: v.author,
        seq: v.seq,
        hlc: v.hlc.0,
        ttl_s: v.ttl_s,
        via: ev.via,
        received_ms: ev.received_ms,
        bytes: u32::try_from(v.raw.encoded_len()).unwrap_or(u32::MAX),
        p,
    }
}
