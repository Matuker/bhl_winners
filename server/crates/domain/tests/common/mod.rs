//! Wspólne narzędzia testów „po oddaniu” paczki R3. Zdarzenia budowane ręcznie (bez podpisów),
//! bo projekcja nie weryfikuje podpisów; test z prawdziwymi podpisami jest w `seed_i_ksztalt.rs`.
#![allow(dead_code)]

use std::collections::BTreeMap;
use std::path::Path;

use serde_json::{json, Value};
use sz_core::pb::{self, Role};
use sz_core::{AuthorId, Hlc, Payload, Scope, SignedEvent, Verified};
use sz_domain::derive::author_of_pubkey;
use sz_domain::dto::{OrderState, Product};
use sz_domain::{seed_events_with, Scenario, SnapshotExtras, World};
use sz_sync::{StoredEvent, Via};

pub const T0: u64 = 1_800_000_000_000;
pub const NOW: u64 = T0 + 100_000;

pub fn scenario() -> Scenario {
    Scenario::load(&Path::new(env!("CARGO_MANIFEST_DIR")).join("../../../data/scenario/warszawa.json")).unwrap()
}

pub fn fake_pubkey(role: Role, subject: u32) -> [u8; 32] {
    let mut k = [0u8; 32];
    k[0] = role as u8;
    k[1..5].copy_from_slice(&subject.to_be_bytes());
    k
}

/// Sztab nie ma `KeyGrant`: jego autor to klucz bez nadania.
pub fn author(role: Role, subject: u32) -> AuthorId {
    if role == Role::Hq {
        return author_of_pubkey(&[0xAA; 32]);
    }
    author_of_pubkey(&fake_pubkey(role, subject))
}

#[derive(Default, Clone)]
pub struct Gen {
    pub seqs: BTreeMap<AuthorId, u64>,
    pub events: Vec<StoredEvent>,
}

impl Gen {
    /// Zdarzenia startowe ze scenariusza (nadania, punkty, stany magazynów).
    pub fn new() -> Gen {
        let mut g = Gen::default();
        for (r, s, p) in seed_events_with(&scenario(), &fake_pubkey) {
            g.emit(r, s, T0, p);
        }
        g
    }

    /// Kolejne `seq` autora, hlc = `ms << 16`.
    pub fn emit(&mut self, role: Role, subject: u32, ms: u64, payload: Payload) -> u64 {
        self.emit_ttl(role, subject, ms, 0, payload)
    }

    pub fn emit_ttl(&mut self, role: Role, subject: u32, ms: u64, ttl_s: u32, payload: Payload) -> u64 {
        let a = author(role, subject);
        let seq = self.seqs.entry(a).and_modify(|s| *s += 1).or_insert(1);
        let seq = *seq;
        self.raw(a, seq, ms << 16, ttl_s, payload);
        seq
    }

    /// Pełna kontrola nad `seq` i `hlc` (remisy, odwrócony `seq`).
    pub fn emit_at(&mut self, role: Role, subject: u32, seq: u64, hlc: u64, payload: Payload) {
        self.raw(author(role, subject), seq, hlc, 0, payload);
    }

    fn raw(&mut self, a: AuthorId, seq: u64, hlc: u64, ttl_s: u32, payload: Payload) {
        self.events.push(StoredEvent {
            v: Verified {
                author: a,
                seq,
                hlc: Hlc(hlc),
                ttl_s,
                payload,
                class: 1,
                scope: Scope::Mesh,
                raw: SignedEvent { body: vec![0; 40], sig: vec![0; 64] },
            },
            via: Via::Sim,
            received_ms: hlc >> 16,
        });
    }

    pub fn world(&self) -> World {
        world(&self.events)
    }
}

pub fn world(events: &[StoredEvent]) -> World {
    let mut w = World::new(&scenario());
    for e in events {
        w.apply(e);
    }
    w
}

// ---------------------------------------------------------------- budowniczowie ładunków

pub fn need(site: u32, product: pb::Product, qty: u32, lasts_min: u32, life: bool, supersedes: u64) -> Payload {
    Payload::Need(pb::NeedReported {
        site_id: site,
        product: product as i32,
        qty,
        lasts_min,
        life_threat: life,
        rate_per_h: 2,
        note: String::new(),
        supersedes_seq: supersedes,
    })
}

pub fn order_set(id: u32, version: u32, cancelled: bool, from: u32, to: u32, qty: u32, deadline_s: u64) -> Payload {
    Payload::Order(pb::OrderSet {
        order_id: id,
        version,
        status: if cancelled { pb::OrderStatus::Cancelled } else { pb::OrderStatus::Active } as i32,
        need_author: vec![],
        need_seq: 0,
        product: pb::Product::Water as i32,
        qty,
        from_site: from,
        to_site: to,
        deadline_s,
        critical: false,
    })
}

#[allow(clippy::too_many_arguments)]
pub fn order_for_need(id: u32, version: u32, need_author: AuthorId, need_seq: u64, from: u32, to: u32, qty: u32, deadline_s: u64) -> Payload {
    Payload::Order(pb::OrderSet {
        order_id: id,
        version,
        status: pb::OrderStatus::Active as i32,
        need_author: need_author.to_vec(),
        need_seq,
        product: pb::Product::Water as i32,
        qty,
        from_site: from,
        to_site: to,
        deadline_s,
        critical: false,
    })
}

pub fn offer(id: u32, order: u32, carrier: u32, vehicle: u32, from: u32, timeout_s: u32) -> Payload {
    Payload::OfferIssued(pb::OfferIssued { offer_id: id, order_id: order, carrier_id: carrier, vehicle_id: vehicle, from_site: from, timeout_s })
}

pub fn offer_answer(id: u32, a: pb::OfferAnswer) -> Payload {
    Payload::OfferAnswered(pb::OfferAnswered { offer_id: id, answer: a as i32 })
}

pub fn proposal(id: u32, kind: pb::ProposalKind, order: u32, vehicle: u32, position: u32) -> Payload {
    Payload::Proposal(pb::Proposal { proposal_id: id, kind: kind as i32, order_id: order, vehicle_id: vehicle, position, why: None })
}

pub fn answer(proposal_id: u32, accept: bool) -> Payload {
    Payload::ProposalAnswer(pb::ProposalAnswer { proposal_id, accept })
}

pub fn progress(order: u32, stage: pb::Stage) -> Payload {
    Payload::OrderProgress(pb::OrderProgress { order_id: order, stage: stage as i32 })
}

pub fn confirm(order: u32, qty: u32, lasts_min: u32) -> Payload {
    Payload::DeliveryConfirmed(pb::DeliveryConfirmed { order_id: order, qty_received: qty, lasts_min })
}

pub fn obs(edge: u32, passable: bool) -> Payload {
    Payload::Obstruction(pb::ObstructionObs { edge_id: edge, kind: 1, passable, lat_e5: 5_225_000, lon_e5: 2_103_000 })
}

pub fn stock_set(site: u32, product: pb::Product, qty: u32) -> Payload {
    Payload::StockSet(pb::StockSet { site_id: site, product: product as i32, qty })
}

pub fn status(site: u32, avail: pb::Availability) -> Payload {
    Payload::SiteStatus(pb::SiteStatusSet { site_id: site, avail: avail as i32, lacking: vec![], note: String::new(), free_places: None })
}

/// Termin bezwzględny `min` minut po `T0` (sekundy unixowe, jak `OrderSet.deadline_s`).
pub fn deadline_s(after_min: u64) -> u64 {
    T0 / 1000 + after_min * 60
}

// ---------------------------------------------------------------- scenariusze zlecenia

/// Zlecenie 1: W1(10) -> szpital 1, 4 j.ł. wody, termin za 100 min. Oferta 1 dla SpedPol (K3), ważna 60 s.
pub fn with_order_and_offer(g: &mut Gen) {
    g.emit(Role::Hq, 0, T0 + 1_000, order_set(1, 1, false, 10, 1, 4, deadline_s(100)));
    g.emit(Role::Hq, 0, T0 + 1_100, offer(1, 1, 2, 3, 10, 60));
}

/// `awaiting_driver`: SpedPol akceptuje, jest `Proposal ADD` (id 1) dla K3.
pub fn with_awaiting(g: &mut Gen) {
    with_order_and_offer(g);
    g.emit(Role::Dispatcher, 2, T0 + 2_000, offer_answer(1, pb::OfferAnswer::Accept));
    g.emit(Role::Hq, 0, T0 + 2_100, proposal(1, pb::ProposalKind::Add, 1, 3, 0));
}

/// `confirmed`: kierowca K3 przyjmuje.
pub fn with_confirmed(g: &mut Gen) {
    with_awaiting(g);
    g.emit(Role::Driver, 3, T0 + 3_000, answer(1, true));
}

pub fn state_of(w: &World, id: u32) -> OrderState {
    w.order(id).unwrap().state
}

pub fn stock(w: &World, site: u32, p: Product) -> (u32, u32, u32) {
    w.stock_available(site, p)
}

// ---------------------------------------------------------------- niezależność od kolejności

pub fn snap(w: &World, now_ms: u64) -> Value {
    serde_json::to_value(w.snapshot(now_ms, None, &SnapshotExtras::default())).unwrap()
}

/// Wszystko, co projekcja udostępnia, w jednym JSON-ie (migawka + odczyty spoza migawki).
pub fn observe(w: &World, now_ms: u64) -> Value {
    let mut blocked: Vec<u32> = w.blocked_edges(now_ms).into_iter().collect();
    blocked.sort_unstable();
    let chat: Vec<Value> = w.chat(now_ms).into_iter().map(|(t, a, to, x)| json!([t, hex::encode(a), hex::encode(to), x])).collect();
    json!({
        "snapshot": snap(w, now_ms),
        "cancel_due": w.cancel_proposals_due(),
        "blocked": blocked,
        "chat": chat,
        "announcements": w.announcements(now_ms),
        "max_ids": format!("{:?}", w.max_ids()),
        "pickups": format!("{:?}", w.pickups()),
        "deliveries": format!("{:?}", w.deliveries()),
    })
}

pub struct Rng(pub u64);
impl Rng {
    pub fn next(&mut self) -> u64 {
        self.0 ^= self.0 << 13;
        self.0 ^= self.0 >> 7;
        self.0 ^= self.0 << 17;
        self.0
    }
    pub fn below(&mut self, n: usize) -> usize {
        (self.next() % n as u64) as usize
    }
}

pub fn permute(events: &[StoredEvent], rng: &mut Rng, with_dups: bool) -> Vec<StoredEvent> {
    let mut ev = events.to_vec();
    for i in (1..ev.len()).rev() {
        let j = rng.below(i + 1);
        ev.swap(i, j);
    }
    if with_dups {
        for _ in 0..(events.len() / 3).max(1) {
            let d = events[rng.below(events.len())].clone();
            let at = rng.below(ev.len() + 1);
            ev.insert(at, d);
        }
    }
    ev
}

/// Ten sam zbiór zdarzeń w odwrotnej kolejności i w 20 losowych permutacjach (co druga z duplikatami)
/// daje identyczny stan. Zwraca stan wzorcowy (z kolejności wejściowej).
pub fn assert_order_independent(events: &[StoredEvent], now_ms: u64) -> Value {
    let expected = observe(&world(events), now_ms);
    let mut rev = events.to_vec();
    rev.reverse();
    assert_eq!(observe(&world(&rev), now_ms), expected, "odwrócona kolejność");
    let mut rng = Rng(0x9E37_79B9_7F4A_7C15);
    for round in 0..20 {
        let ev = permute(events, &mut rng, round % 2 == 1);
        assert_eq!(observe(&world(&ev), now_ms), expected, "permutacja {round} (duplikaty: {})", round % 2 == 1);
    }
    expected
}

pub fn beacon(vehicle: u32, lat_e5: i32) -> Payload {
    Payload::Beacon(pb::PositionBeacon { vehicle_id: vehicle, lat_e5, lon_e5: 2_100_000, battery_pct: 80 })
}

/// Duży scenariusz: kilka potrzeb, zleceń, ofert, odmów, propozycji, odpowiedzi, postępów,
/// utrudnień i stanów magazynów.
pub fn duzy_scenariusz() -> Gen {
    let mut g = Gen::new();
    let fac1 = author(Role::Facility, 1);
    let n1 = g.emit(Role::Facility, 1, T0 + 500, need(1, pb::Product::Water, 4, 100, false, 0));
    let n1b = g.emit(Role::Facility, 1, T0 + 600, need(1, pb::Product::Water, 5, 100, false, n1));
    let n2 = g.emit(Role::Facility, 2, T0 + 700, need(2, pb::Product::Water, 3, 90, true, 0));
    g.emit(Role::Facility, 3, T0 + 800, need(3, pb::Product::Meds, 2, 5_000, false, 0));
    g.emit(Role::Facility, 4, T0 + 900, need(4, pb::Product::Water, 1, 700, false, 0));

    // zlecenie 1: pełna ścieżka do zamknięcia
    g.emit(Role::Hq, 0, T0 + 1_000, order_for_need(1, 1, fac1, n1b, 10, 1, 5, deadline_s(100)));
    g.emit(Role::Hq, 0, T0 + 1_100, offer(1, 1, 2, 3, 10, 60));
    g.emit(Role::Dispatcher, 2, T0 + 2_000, offer_answer(1, pb::OfferAnswer::Accept));
    g.emit(Role::Hq, 0, T0 + 2_100, proposal(1, pb::ProposalKind::Add, 1, 3, 0));
    g.emit(Role::Driver, 3, T0 + 3_000, answer(1, true));
    g.emit(Role::Driver, 3, T0 + 4_000, progress(1, pb::Stage::PickedUp));
    g.emit(Role::Driver, 3, T0 + 5_000, progress(1, pb::Stage::Delivered));
    g.emit(Role::Facility, 1, T0 + 6_000, confirm(1, 5, 240));

    // zlecenie 2: odmowa spedytora, zmiana magazynu (wersja 2), oferta wygasa, kolejna oferta, odmowa kierowcy
    let fac2 = author(Role::Facility, 2);
    g.emit(Role::Hq, 0, T0 + 1_200, order_for_need(2, 1, fac2, n2, 10, 2, 3, deadline_s(60)));
    g.emit(Role::Hq, 0, T0 + 1_300, offer(2, 2, 1, 1, 10, 60));
    g.emit(Role::Dispatcher, 1, T0 + 2_200, offer_answer(2, pb::OfferAnswer::Reject));
    g.emit(Role::Hq, 0, T0 + 2_300, order_for_need(2, 2, fac2, n2, 12, 2, 3, deadline_s(60)));
    g.emit(Role::Hq, 0, T0 + 2_400, offer(3, 2, 3, 4, 12, 30));
    g.emit(Role::Hq, 0, T0 + 40_000, offer_answer(3, pb::OfferAnswer::Expired));
    g.emit(Role::Hq, 0, T0 + 41_000, offer(4, 2, 2, 3, 12, 60));
    g.emit(Role::Dispatcher, 2, T0 + 42_000, offer_answer(4, pb::OfferAnswer::Accept));
    g.emit(Role::Hq, 0, T0 + 42_100, proposal(2, pb::ProposalKind::Add, 2, 3, 1));
    g.emit(Role::Driver, 3, T0 + 43_000, answer(2, false));

    // zlecenie 3: zdublowanie (K5 i K6), wygrywa K6, przegrany dostaje CANCEL
    g.emit(Role::Hq, 0, T0 + 1_400, order_set(3, 1, false, 11, 3, 2, deadline_s(500)));
    g.emit(Role::Hq, 0, T0 + 1_500, offer(5, 3, 3, 5, 11, 60));
    g.emit(Role::Dispatcher, 3, T0 + 2_500, offer_answer(5, pb::OfferAnswer::Accept));
    g.emit(Role::Hq, 0, T0 + 2_600, proposal(3, pb::ProposalKind::Add, 3, 5, 0));
    g.emit(Role::Hq, 0, T0 + 9_000, proposal(4, pb::ProposalKind::Add, 3, 6, 0));
    g.emit(Role::Driver, 5, T0 + 10_000, answer(3, true));
    g.emit(Role::Driver, 6, T0 + 9_500, answer(4, true));
    g.emit(Role::Driver, 5, T0 + 11_000, progress(3, pb::Stage::PickedUp));

    // zlecenie 4: anulowane po przyjęciu przez kierowcę
    g.emit(Role::Hq, 0, T0 + 1_600, order_set(4, 1, false, 12, 4, 1, deadline_s(300)));
    g.emit(Role::Hq, 0, T0 + 1_700, offer(6, 4, 2, 4, 12, 60));
    g.emit(Role::Dispatcher, 2, T0 + 2_700, offer_answer(6, pb::OfferAnswer::Accept));
    g.emit(Role::Hq, 0, T0 + 2_800, proposal(5, pb::ProposalKind::Add, 4, 4, 0));
    g.emit(Role::Driver, 4, T0 + 3_100, answer(5, true));
    g.emit(Role::Hq, 0, T0 + 12_000, order_set(4, 2, true, 12, 4, 1, deadline_s(300)));
    g.emit(Role::Hq, 0, T0 + 12_100, proposal(6, pb::ProposalKind::Cancel, 4, 4, 0));
    g.emit(Role::Driver, 4, T0 + 13_000, answer(6, true));

    // zlecenie 5: przesunięcie W1 -> W2
    g.emit(Role::Hq, 0, T0 + 1_800, order_set(5, 1, false, 10, 11, 6, deadline_s(300)));
    g.emit(Role::Hq, 0, T0 + 1_900, offer(7, 5, 1, 1, 10, 60));
    g.emit(Role::Dispatcher, 1, T0 + 2_900, offer_answer(7, pb::OfferAnswer::Accept));
    g.emit(Role::Hq, 0, T0 + 3_000, proposal(7, pb::ProposalKind::Add, 5, 1, 0));
    g.emit(Role::Driver, 1, T0 + 3_200, answer(7, true));
    g.emit(Role::Driver, 1, T0 + 14_000, progress(5, pb::Stage::PickedUp));
    g.emit(Role::Driver, 1, T0 + 15_000, progress(5, pb::Stage::Delivered));

    // utrudnienia, statusy, stany, pozycje, czat, komunikaty
    g.emit(Role::Driver, 1, T0 + 16_000, obs(7, false));
    g.emit(Role::Driver, 2, T0 + 16_100, obs(7, false));
    g.emit(Role::Dispatcher, 1, T0 + 16_200, obs(7, true));
    g.emit(Role::Driver, 6, T0 + 16_300, obs(9, false));
    g.emit(Role::Facility, 1, T0 + 17_000, status(1, pb::Availability::Limited));
    g.emit(Role::Facility, 1, T0 + 17_500, status(1, pb::Availability::Open));
    g.emit(Role::Warehouse, 11, T0 + 18_000, stock_set(11, pb::Product::Food, 25));
    g.emit(Role::Warehouse, 10, T0 + 19_000, stock_set(10, pb::Product::Water, 30));
    g.emit(Role::Driver, 3, T0 + 20_000, beacon(3, 5_222_000));
    g.emit(Role::Driver, 3, T0 + 20_500, beacon(3, 5_223_000));
    g.emit_ttl(Role::Driver, 3, T0 + 21_000, 86_400, Payload::Chat(pb::ChatMessage { to: vec![], text: "jadę".into() }));
    g.emit_ttl(Role::Hq, 0, T0 + 22_000, 86_400, Payload::Announcement(pb::Announcement { text: "alarm".into(), alarm: true }));
    g.emit(Role::Dispatcher, 3, T0 + 23_000, Payload::VehicleAvail(pb::VehicleAvailability { vehicle_id: 6, available: false }));
    g
}

