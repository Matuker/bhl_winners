//! Wspólne pomocniki testów „po oddaniu” paczki R1 (sz-core).
//!
//! Testy wynikają ze specyfikacji (docs/spec/03, 05 §7, 10 §2), a nie z kodu implementacji.
//! Korzystają wyłącznie z publicznego API crate'a `sz_core` oraz z niezależnych bibliotek
//! (sha2, ed25519-dalek, prost) tam, gdzie wynik trzeba policzyć poza implementacją.
#![allow(dead_code)]

use std::path::PathBuf;
use sz_core::pb;
use sz_core::*;

/// Fraza demo ze scenariusza `data/scenario/warszawa.json` (sprawdzana w testach kluczy).
pub const PHRASE: &str = "sztafeta-bhl-2026";
/// Stały czas odniesienia testów (ms od epoki).
pub const T0: u64 = 1_780_000_000_000;
/// „Teraz” w testach: minuta po T0.
pub const NOW: u64 = T0 + 60_000;

/// Uczestnik: rola i podmiot (site_id, vehicle_id, carrier_id; sztab: 0).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Actor {
    pub role: Role,
    pub subject: u32,
}

impl Actor {
    pub const fn new(role: Role, subject: u32) -> Actor {
        Actor { role, subject }
    }
    /// Klucz demo uczestnika (spec 03 §3).
    pub fn kp(&self) -> Keypair {
        Keypair::from_seed(demo_seed(PHRASE, self.role, self.subject))
    }
    pub fn id(&self) -> AuthorId {
        self.kp().author_id()
    }
    pub fn label(&self) -> String {
        format!("{:?}/{}", self.role, self.subject)
    }
}

pub const HQ: Actor = Actor::new(Role::Hq, 0);
pub const DISP: Actor = Actor::new(Role::Dispatcher, 1);
/// Kierowca pojazdu 1.
pub const DRV: Actor = Actor::new(Role::Driver, 1);
/// Placówka punktu 1.
pub const FAC: Actor = Actor::new(Role::Facility, 1);
/// Magazynier magazynu 10 (W1 Odolany w scenariuszu).
pub const WH: Actor = Actor::new(Role::Warehouse, 10);
pub const FAC2: Actor = Actor::new(Role::Facility, 2);
pub const DRV2: Actor = Actor::new(Role::Driver, 2);
pub const WH2: Actor = Actor::new(Role::Warehouse, 11);
/// Klucz, którego sztab nigdy nie nadał.
pub const STRANGER: Actor = Actor::new(Role::Driver, 99);

/// Pięć ról z tabeli „Kto może co napisać”.
pub fn five_roles() -> [Actor; 5] {
    [HQ, DISP, DRV, FAC, WH]
}

/// Uczestnicy, którym `trust_all()` nadaje klucze.
pub fn granted() -> Vec<Actor> {
    vec![DISP, DRV, FAC, WH, FAC2, DRV2, WH2]
}

pub fn hlc_ms(ms: u64) -> Hlc {
    Hlc(ms << 16)
}

// ───────────────────────── Ładunki ─────────────────────────

pub fn p_grant(a: &Actor) -> Payload {
    Payload::KeyGrant(pb::KeyGrant {
        pubkey: a.kp().public().to_vec(),
        role: a.role as i32,
        subject_id: a.subject,
        name: a.label(),
    })
}

pub fn p_revoke(author: AuthorId, last_valid_seq: u64) -> Payload {
    Payload::KeyRevoked(pb::KeyRevoked { author: author.to_vec(), last_valid_seq })
}

pub fn p_site_upsert(site: u32) -> Payload {
    Payload::SiteUpsert(pb::SiteUpsert {
        site_id: site,
        kind: pb::SiteKind::AidPoint as i32,
        name: "Punkt testowy".into(),
        lat_e5: 5_223_000,
        lon_e5: 2_101_000,
        contact: "tel. 112".into(),
    })
}

pub fn p_status(site: u32) -> Payload {
    Payload::SiteStatus(pb::SiteStatusSet {
        site_id: site,
        avail: pb::Availability::Full as i32,
        lacking: vec![pb::Product::Water as i32],
        note: "brak miejsc".into(),
        free_places: None,
    })
}

pub fn p_need(site: u32, life_threat: bool, lasts_min: u32) -> Payload {
    Payload::Need(pb::NeedReported {
        site_id: site,
        product: pb::Product::Meds as i32,
        qty: 4,
        lasts_min,
        life_threat,
        rate_per_h: 1,
        note: String::new(),
        supersedes_seq: 0,
    })
}

pub fn p_order(critical: bool) -> Payload {
    Payload::Order(pb::OrderSet {
        order_id: 3,
        version: 1,
        status: pb::OrderStatus::Active as i32,
        need_author: FAC.id().to_vec(),
        need_seq: 1,
        product: pb::Product::Water as i32,
        qty: 2,
        from_site: 10,
        to_site: 1,
        deadline_s: T0 / 1000 + 3600,
        critical,
    })
}

pub fn p_proposal(vehicle: u32) -> Payload {
    Payload::Proposal(pb::Proposal {
        proposal_id: 8,
        kind: pb::ProposalKind::Add as i32,
        order_id: 3,
        vehicle_id: vehicle,
        position: 1,
        why: Some(pb::Why { code: pb::WhyCode::Fastest as i32, delta_min: 4, ..Default::default() }),
    })
}

pub fn p_answer() -> Payload {
    Payload::ProposalAnswer(pb::ProposalAnswer { proposal_id: 8, accept: true })
}

pub fn p_progress() -> Payload {
    Payload::OrderProgress(pb::OrderProgress { order_id: 3, stage: pb::Stage::Delivered as i32 })
}

pub fn p_delivery() -> Payload {
    Payload::DeliveryConfirmed(pb::DeliveryConfirmed { order_id: 3, qty_received: 2, lasts_min: 300 })
}

pub fn p_obstruction() -> Payload {
    Payload::Obstruction(pb::ObstructionObs {
        edge_id: 77,
        kind: pb::ObstructionKind::BridgeOut as i32,
        passable: false,
        lat_e5: 5_224_000,
        lon_e5: 2_103_000,
    })
}

pub fn p_chat() -> Payload {
    Payload::Chat(pb::ChatMessage { to: HQ.id().to_vec(), text: "Jesteśmy na miejscu".into() })
}

pub fn p_announcement(alarm: bool) -> Payload {
    Payload::Announcement(pb::Announcement { text: "Komunikat sztabu".into(), alarm })
}

pub fn p_beacon(vehicle: u32) -> Payload {
    Payload::Beacon(pb::PositionBeacon { vehicle_id: vehicle, lat_e5: 5_222_000, lon_e5: -100, battery_pct: 50 })
}

pub fn p_stock(site: u32) -> Payload {
    Payload::StockSet(pb::StockSet { site_id: site, product: pb::Product::Food as i32, qty: 17 })
}

pub fn p_offer() -> Payload {
    Payload::OfferIssued(pb::OfferIssued { offer_id: 2, order_id: 3, carrier_id: 1, vehicle_id: 1, from_site: 10, timeout_s: 120 })
}

pub fn p_offer_answered(a: pb::OfferAnswer) -> Payload {
    Payload::OfferAnswered(pb::OfferAnswered { offer_id: 2, answer: a as i32 })
}

pub fn p_vehicle_avail(vehicle: u32) -> Payload {
    Payload::VehicleAvail(pb::VehicleAvailability { vehicle_id: vehicle, available: false })
}

/// Po jednym zdarzeniu każdego typu (18 typów z 03 §1) z autorem, któremu tabela 03 §2 na nie pozwala.
pub fn samples() -> Vec<(&'static str, Actor, Payload)> {
    vec![
        ("key_grant", HQ, p_grant(&STRANGER)),
        ("key_revoked", HQ, p_revoke(STRANGER.id(), 3)),
        ("site_upsert", HQ, p_site_upsert(1)),
        ("site_status", FAC, p_status(1)),
        ("need", FAC, p_need(1, false, 500)),
        ("order", HQ, p_order(false)),
        ("proposal", HQ, p_proposal(1)),
        ("proposal_answer", DRV, p_answer()),
        ("order_progress", DRV, p_progress()),
        ("delivery_confirmed", FAC, p_delivery()),
        ("obstruction", DRV, p_obstruction()),
        ("chat", WH, p_chat()),
        ("announcement", HQ, p_announcement(false)),
        ("beacon", DRV, p_beacon(1)),
        ("stock_set", WH, p_stock(10)),
        ("offer_issued", HQ, p_offer()),
        ("offer_answered", DISP, p_offer_answered(pb::OfferAnswer::Accept)),
        ("vehicle_avail", DISP, p_vehicle_avail(1)),
    ]
}

// ───────────────────────── Zdarzenia i zaufanie ─────────────────────────

/// Zdarzenie uczestnika: `hlc` = T0 + seq ms, więc wszystko jest „świeże” względem NOW.
pub fn ev(a: Actor, seq: u64, ttl_s: u32, p: Payload) -> SignedEvent {
    sign_event(&a.kp(), seq, hlc_ms(T0 + seq), ttl_s, p)
}

/// `KeyGrant` sztabu dla uczestnika `a` z numerem sztabu `hq_seq`.
pub fn grant_event(a: &Actor, hq_seq: u64) -> SignedEvent {
    sign_event(&HQ.kp(), hq_seq, hlc_ms(T0 - 10_000 + hq_seq), 0, p_grant(a))
}

pub fn trust_empty() -> Trust {
    Trust::new(HQ.kp().public())
}

/// Przyjęcie zdarzenia zaufania tak, jak robi to odbiorca: weryfikacja z meshu, potem `apply`.
pub fn accept(t: &mut Trust, e: &SignedEvent) {
    let v = t.verify(e, NOW, Origin::Mesh).expect("zdarzenie zaufania musi przejść weryfikację");
    t.apply(&v);
}

/// Zaufanie z nadaniami dla wszystkich z `granted()` (numery sztabu 1..=7).
pub fn trust_all() -> Trust {
    let mut t = trust_empty();
    for (i, a) in granted().iter().enumerate() {
        accept(&mut t, &grant_event(a, i as u64 + 1));
    }
    t
}

// ───────────────────────── Pliki ─────────────────────────

pub fn repo_file(rel: &str) -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../..").join(rel)
}

pub fn json_file(rel: &str) -> serde_json::Value {
    let p = repo_file(rel);
    let s = std::fs::read_to_string(&p).unwrap_or_else(|e| panic!("nie da się przeczytać {}: {e}", p.display()));
    serde_json::from_str(&s).unwrap_or_else(|e| panic!("{} nie jest poprawnym JSON: {e}", p.display()))
}

pub fn role_from_name(name: &str) -> Role {
    match name {
        "hq" => Role::Hq,
        "dispatcher" => Role::Dispatcher,
        "driver" => Role::Driver,
        "facility" => Role::Facility,
        "warehouse" => Role::Warehouse,
        other => panic!("nieznana rola w danych: {other}"),
    }
}

/// Deterministyczny generator pseudolosowy (xorshift64*), bez zależności od `rand`.
pub struct Rng(pub u64);

impl Rng {
    pub fn next(&mut self) -> u64 {
        let mut x = self.0;
        x ^= x >> 12;
        x ^= x << 25;
        x ^= x >> 27;
        self.0 = x;
        x.wrapping_mul(0x2545_F491_4F6C_DD1D)
    }
    pub fn bytes(&mut self, n: usize) -> Vec<u8> {
        (0..n).map(|_| self.next() as u8).collect()
    }
}
