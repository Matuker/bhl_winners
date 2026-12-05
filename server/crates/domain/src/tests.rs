//! Testy dymne R3 (pełne testy wg spec 10 pisze osobna paczka). Zdarzenia budowane ręcznie,
//! bez podpisów i bez wywołań `todo!()` z `sz-core`.

use std::collections::BTreeMap;
use std::path::Path;

use sz_core::pb::{self, Role};
use sz_core::{AuthorId, Hlc, Payload, Scope, SignedEvent, Verified};
use sz_sync::{StoredEvent, Via};

use crate::derive::author_of_pubkey;
use crate::dto::{self, OfferState, OrderState, Product};
use crate::{seed_events_with, urgency, Due, Scenario, SnapshotExtras, World};

const T0: u64 = 1_700_000_000_000;

fn scenario() -> Scenario {
    Scenario::load(&Path::new(env!("CARGO_MANIFEST_DIR")).join("../../../data/scenario/warszawa.json")).unwrap()
}

fn fake_pubkey(role: Role, subject: u32) -> [u8; 32] {
    let mut k = [0u8; 32];
    k[0] = role as u8;
    k[1..5].copy_from_slice(&subject.to_be_bytes());
    k
}

fn author(role: Role, subject: u32) -> AuthorId {
    if role == Role::Hq {
        return author_of_pubkey(&[0xAA; 32]);
    }
    author_of_pubkey(&fake_pubkey(role, subject))
}

#[derive(Default)]
struct Gen {
    seqs: BTreeMap<AuthorId, u64>,
    events: Vec<StoredEvent>,
}

impl Gen {
    fn emit(&mut self, role: Role, subject: u32, ms: u64, payload: Payload) -> u64 {
        let a = author(role, subject);
        let seq = self.seqs.entry(a).and_modify(|s| *s += 1).or_insert(1);
        let seq = *seq;
        self.events.push(StoredEvent {
            v: Verified {
                author: a,
                seq,
                hlc: Hlc(ms << 16),
                ttl_s: 0,
                payload,
                class: 1,
                scope: Scope::Mesh,
                raw: SignedEvent { body: vec![0; 40], sig: vec![0; 64] },
            },
            via: Via::Sim,
            received_ms: ms,
        });
        seq
    }
}

fn base(g: &mut Gen) {
    let s = scenario();
    for (r, subj, p) in seed_events_with(&s, &fake_pubkey) {
        g.emit(r, subj, T0, p);
    }
}

fn world(g: &Gen) -> World {
    let mut w = World::new(&scenario());
    for e in &g.events {
        w.apply(e);
    }
    w
}

fn order_state(w: &World, id: u32) -> OrderState {
    w.order(id).unwrap().state
}

/// Pełna ścieżka zlecenia: potrzeba -> oferta -> propozycja -> odbiór -> dostawa -> potwierdzenie.
fn full_path(g: &mut Gen) -> Vec<(u64, u32)> {
    base(g);
    let need_seq = g.emit(
        Role::Facility,
        1,
        T0 + 1_000,
        Payload::Need(pb::NeedReported {
            site_id: 1,
            product: pb::Product::Water as i32,
            qty: 4,
            lasts_min: 100,
            life_threat: false,
            rate_per_h: 2,
            note: String::new(),
            supersedes_seq: 0,
        }),
    );
    let fac = author(Role::Facility, 1);
    g.emit(
        Role::Hq,
        0,
        T0 + 2_000,
        Payload::Order(pb::OrderSet {
            order_id: 1,
            version: 1,
            status: pb::OrderStatus::Active as i32,
            need_author: fac.to_vec(),
            need_seq,
            product: pb::Product::Water as i32,
            qty: 4,
            from_site: 10,
            to_site: 1,
            deadline_s: (T0 / 1000) + 6_000,
            critical: false,
        }),
    );
    g.emit(
        Role::Hq,
        0,
        T0 + 2_100,
        Payload::OfferIssued(pb::OfferIssued { offer_id: 1, order_id: 1, carrier_id: 2, vehicle_id: 3, from_site: 10, timeout_s: 60 }),
    );
    vec![(need_seq, 0)]
}

#[test]
fn urgency_wg_spec_04_par_1() {
    assert_eq!(urgency(120, false), dto::Urgency::Critical);
    assert_eq!(urgency(500, true), dto::Urgency::Critical);
    assert_eq!(urgency(121, false), dto::Urgency::High);
    assert_eq!(urgency(360, false), dto::Urgency::High);
    assert_eq!(urgency(1440, false), dto::Urgency::Normal);
    assert_eq!(urgency(1441, false), dto::Urgency::Low);
}

#[test]
fn seed_daje_nadania_punkty_i_stany() {
    let s = scenario();
    let ev = seed_events_with(&s, &fake_pubkey);
    assert_eq!(ev.len(), 18 + 11 + 16);
    assert!(ev.iter().all(|(r, id, _)| *r == Role::Hq && *id == 0));
    let mut g = Gen::default();
    base(&mut g);
    let w = world(&g);
    assert_eq!(w.sites().len(), 11);
    assert_eq!(w.stock_available(10, Product::Water), (40, 0, 40));
}

#[test]
fn pelna_sciezka_stanow_zlecenia() {
    let mut g = Gen::default();
    full_path(&mut g);
    let mut w = world(&g);
    assert_eq!(order_state(&w, 1), OrderState::Offered);
    assert_eq!(w.stock_available(10, Product::Water), (40, 4, 36), "zatwierdzenie rezerwuje");
    assert_eq!(w.needs(T0 + 3_000)[0].state, dto::NeedState::Ordered);

    // brak odpowiedzi spedytora -> tick po czasie oferty
    assert!(w.tick(T0 + 10_000).is_empty());
    assert_eq!(w.tick(T0 + 2_100 + 60_000), vec![Due::OfferExpired { offer_id: 1 }]);

    g.emit(Role::Dispatcher, 2, T0 + 5_000, Payload::OfferAnswered(pb::OfferAnswered { offer_id: 1, answer: pb::OfferAnswer::Accept as i32 }));
    g.emit(
        Role::Hq,
        0,
        T0 + 5_100,
        Payload::Proposal(pb::Proposal {
            proposal_id: 1,
            kind: pb::ProposalKind::Add as i32,
            order_id: 1,
            vehicle_id: 3,
            position: 0,
            why: Some(pb::Why { code: pb::WhyCode::OnlyCapacity as i32, free_units: 10, ..Default::default() }),
        }),
    );
    w = world(&g);
    assert_eq!(order_state(&w, 1), OrderState::AwaitingDriver);
    assert_eq!(w.vehicle(3).unwrap().pending, vec![1]);
    assert!(w.vehicle(3).unwrap().queue.is_empty(), "sama propozycja nie zmienia kolejki");

    // odpowiedź kierowcy innego pojazdu nie zmienia stanu
    g.emit(Role::Driver, 4, T0 + 6_000, Payload::ProposalAnswer(pb::ProposalAnswer { proposal_id: 1, accept: true }));
    w = world(&g);
    assert_eq!(order_state(&w, 1), OrderState::AwaitingDriver);

    // brak kontaktu: zlecenie krytyczne (termin za 100 min): próg demo 60 s
    assert!(w.tick(T0 + 5_100 + 30_000).is_empty());
    assert_eq!(w.tick(T0 + 5_100 + 61_000), vec![Due::DriverSilent { order_id: 1 }]);
    assert!(w.tick(T0 + 5_100 + 62_000).is_empty(), "DriverSilent raz na zlecenie");
    let o = w.orders(T0 + 5_100 + 61_000).into_iter().next().unwrap();
    assert!(o.can_duplicate);
    assert_eq!(o.waiting_since_ms, Some(T0 + 5_100));
    assert_eq!(o.why.as_deref(), Some("K3: jedyny pojazd z wolną pojemnością 10 j.ł."));

    g.emit(Role::Driver, 3, T0 + 7_000, Payload::ProposalAnswer(pb::ProposalAnswer { proposal_id: 1, accept: true }));
    w = world(&g);
    assert_eq!(order_state(&w, 1), OrderState::Confirmed);
    assert_eq!(w.vehicle(3).unwrap().queue, vec![1]);

    g.emit(Role::Driver, 3, T0 + 8_000, Payload::OrderProgress(pb::OrderProgress { order_id: 1, stage: pb::Stage::PickedUp as i32 }));
    w = world(&g);
    assert_eq!(order_state(&w, 1), OrderState::PickedUp);
    assert_eq!(w.stock_available(10, Product::Water), (36, 0, 36), "wydanie przy odbiorze, rezerwacja znika");

    g.emit(Role::Driver, 3, T0 + 9_000, Payload::OrderProgress(pb::OrderProgress { order_id: 1, stage: pb::Stage::Delivered as i32 }));
    // spóźnione „odebrano” niczego nie cofa
    g.emit(Role::Driver, 3, T0 + 9_500, Payload::OrderProgress(pb::OrderProgress { order_id: 1, stage: pb::Stage::PickedUp as i32 }));
    w = world(&g);
    assert_eq!(order_state(&w, 1), OrderState::Delivered);

    g.emit(Role::Facility, 1, T0 + 10_000, Payload::DeliveryConfirmed(pb::DeliveryConfirmed { order_id: 1, qty_received: 4, lasts_min: 240 }));
    w = world(&g);
    assert_eq!(order_state(&w, 1), OrderState::Closed);
    assert_eq!(w.needs(T0 + 11_000)[0].state, dto::NeedState::Delivered);
    assert!(w.vehicle(3).unwrap().queue.is_empty(), "zamknięte zlecenie znika z kolejki");
    let hist = &w.orders(T0 + 11_000)[0].history;
    assert!(hist.iter().any(|h| h.text.contains("Dostarczono")));
    assert!(hist.first().unwrap().text.starts_with("Utworzono zlecenie"));
}

#[test]
fn kolejnosc_zdarzen_nie_ma_znaczenia() {
    let mut g = Gen::default();
    full_path(&mut g);
    g.emit(Role::Dispatcher, 2, T0 + 5_000, Payload::OfferAnswered(pb::OfferAnswered { offer_id: 1, answer: pb::OfferAnswer::Accept as i32 }));
    g.emit(
        Role::Hq,
        0,
        T0 + 5_100,
        Payload::Proposal(pb::Proposal { proposal_id: 1, kind: pb::ProposalKind::Add as i32, order_id: 1, vehicle_id: 3, position: 0, why: None }),
    );
    g.emit(Role::Driver, 3, T0 + 7_000, Payload::ProposalAnswer(pb::ProposalAnswer { proposal_id: 1, accept: true }));
    g.emit(Role::Driver, 3, T0 + 8_000, Payload::OrderProgress(pb::OrderProgress { order_id: 1, stage: pb::Stage::PickedUp as i32 }));
    g.emit(Role::Driver, 1, T0 + 8_100, Payload::Obstruction(pb::ObstructionObs { edge_id: 7, kind: 3, passable: false, lat_e5: 5_225_000, lon_e5: 2_103_000 }));
    g.emit(Role::Driver, 2, T0 + 8_200, Payload::Obstruction(pb::ObstructionObs { edge_id: 7, kind: 3, passable: false, lat_e5: 5_225_000, lon_e5: 2_103_000 }));

    let snap = |w: &World| serde_json::to_value(w.snapshot(T0 + 20_000, None, &SnapshotExtras::default())).unwrap();
    let expected = snap(&world(&g));
    let mut rev = g.events.clone();
    rev.reverse();
    let mut seed = 12345u64;
    for round in 0..21 {
        let mut ev = if round == 0 { rev.clone() } else { g.events.clone() };
        if round > 0 {
            for i in (1..ev.len()).rev() {
                seed = seed.wrapping_mul(6364136223846793005).wrapping_add(1442695040888963407);
                ev.swap(i, (seed >> 33) as usize % (i + 1));
            }
        }
        let mut w = World::new(&scenario());
        for e in &ev {
            w.apply(e);
        }
        // idempotencja: drugi raz to samo
        for e in ev.iter().take(10) {
            w.apply(e);
        }
        assert_eq!(snap(&w), expected, "permutacja {round}");
    }
    assert_eq!(expected["orders"][0]["state"], "picked_up");
    assert_eq!(expected["obstructions"][0]["credibility"], 0.75);
    assert_eq!(expected["obstructions"][0]["level"], "probable");
    assert_eq!(expected["forecasts"], serde_json::json!([]));
    assert!(expected["needs"][0]["bytes"].as_u64().unwrap() > 0);
    assert!(expected["plan"].is_null());
}

#[test]
fn odmowa_spedytora_zwalnia_rezerwacje_i_wyklucza_przewoznika() {
    let mut g = Gen::default();
    full_path(&mut g);
    g.emit(Role::Dispatcher, 2, T0 + 5_000, Payload::OfferAnswered(pb::OfferAnswered { offer_id: 1, answer: pb::OfferAnswer::Reject as i32 }));
    let w = world(&g);
    assert_eq!(order_state(&w, 1), OrderState::Unassigned);
    assert_eq!(w.stock_available(10, Product::Water), (40, 0, 40));
    assert_eq!(w.order(1).unwrap().banned_carriers, vec![2]);
    assert_eq!(w.offer(1).unwrap().state, OfferState::Rejected);

    // zmiana magazynu (wersja + 1) przenosi rezerwację
    g.emit(
        Role::Hq,
        0,
        T0 + 6_000,
        Payload::Order(pb::OrderSet {
            order_id: 1,
            version: 2,
            status: pb::OrderStatus::Active as i32,
            product: pb::Product::Water as i32,
            qty: 4,
            from_site: 12,
            to_site: 1,
            deadline_s: (T0 / 1000) + 6_000,
            ..Default::default()
        }),
    );
    g.emit(
        Role::Hq,
        0,
        T0 + 6_100,
        Payload::OfferIssued(pb::OfferIssued { offer_id: 2, order_id: 1, carrier_id: 1, vehicle_id: 1, from_site: 12, timeout_s: 60 }),
    );
    let w = world(&g);
    assert_eq!(order_state(&w, 1), OrderState::Offered);
    assert_eq!(w.order(1).unwrap().version, 2);
    let (_, r10, _) = w.stock_available(10, Product::Water);
    let (_, r12, _) = w.stock_available(12, Product::Water);
    assert_eq!((r10, r12), (0, 4));
}

#[test]
fn odrzucenie_przez_kierowce_wyklucza_pojazd() {
    let mut g = Gen::default();
    full_path(&mut g);
    g.emit(Role::Dispatcher, 2, T0 + 5_000, Payload::OfferAnswered(pb::OfferAnswered { offer_id: 1, answer: pb::OfferAnswer::Accept as i32 }));
    g.emit(
        Role::Hq,
        0,
        T0 + 5_100,
        Payload::Proposal(pb::Proposal { proposal_id: 1, kind: pb::ProposalKind::Add as i32, order_id: 1, vehicle_id: 3, position: 0, why: None }),
    );
    g.emit(Role::Driver, 3, T0 + 6_000, Payload::ProposalAnswer(pb::ProposalAnswer { proposal_id: 1, accept: false }));
    let w = world(&g);
    assert_eq!(order_state(&w, 1), OrderState::Unassigned);
    assert_eq!(w.order(1).unwrap().banned_vehicles, vec![3]);
    assert_eq!(w.stock_available(10, Product::Water).1, 0);
}

#[test]
fn przesuniecie_zamyka_sie_bez_potwierdzenia_i_zwieksza_stan_celu() {
    let mut g = Gen::default();
    base(&mut g);
    g.emit(
        Role::Hq,
        0,
        T0 + 1_000,
        Payload::Order(pb::OrderSet {
            order_id: 5,
            version: 1,
            status: pb::OrderStatus::Active as i32,
            product: pb::Product::Water as i32,
            qty: 5,
            from_site: 10,
            to_site: 11,
            deadline_s: T0 / 1000 + 100_000,
            ..Default::default()
        }),
    );
    g.emit(Role::Hq, 0, T0 + 1_100, Payload::OfferIssued(pb::OfferIssued { offer_id: 1, order_id: 5, carrier_id: 1, vehicle_id: 1, from_site: 10, timeout_s: 60 }));
    g.emit(Role::Dispatcher, 1, T0 + 1_200, Payload::OfferAnswered(pb::OfferAnswered { offer_id: 1, answer: pb::OfferAnswer::Accept as i32 }));
    g.emit(Role::Hq, 0, T0 + 1_300, Payload::Proposal(pb::Proposal { proposal_id: 1, kind: 1, order_id: 5, vehicle_id: 1, position: 0, why: None }));
    g.emit(Role::Driver, 1, T0 + 1_400, Payload::ProposalAnswer(pb::ProposalAnswer { proposal_id: 1, accept: true }));
    g.emit(Role::Driver, 1, T0 + 2_000, Payload::OrderProgress(pb::OrderProgress { order_id: 5, stage: pb::Stage::PickedUp as i32 }));
    let w = world(&g);
    assert_eq!(w.order(5).unwrap().kind, dto::OrderKind::Transfer);
    assert_eq!(w.stock_available(10, Product::Water).0, 35);
    g.emit(Role::Driver, 1, T0 + 3_000, Payload::OrderProgress(pb::OrderProgress { order_id: 5, stage: pb::Stage::Delivered as i32 }));
    let w = world(&g);
    assert_eq!(order_state(&w, 5), OrderState::Closed);
    assert_eq!(w.stock_available(11, Product::Water).0, 5);

    // StockSet po serii odbiorów ustawia stan bezwzględny; wcześniejsze odbiory nie liczą się drugi raz
    g.emit(Role::Warehouse, 10, T0 + 4_000, Payload::StockSet(pb::StockSet { site_id: 10, product: pb::Product::Water as i32, qty: 30 }));
    let w = world(&g);
    assert_eq!(w.stock_available(10, Product::Water).0, 30);
}

#[test]
fn utrudnienia_wiarygodnosc_i_wygasanie() {
    let mut g = Gen::default();
    base(&mut g);
    let obs = |passable| Payload::Obstruction(pb::ObstructionObs { edge_id: 9, kind: 1, passable, lat_e5: 5_225_000, lon_e5: 2_103_000 });
    g.emit(Role::Driver, 1, T0 + 1_000, obs(false));
    g.emit(Role::Driver, 1, T0 + 1_100, obs(false)); // ten sam autor: jeden głos
    let w = world(&g);
    assert_eq!(w.obstructions(T0 + 2_000, &BTreeMap::new())[0].credibility, 0.5);
    assert!(w.blocked_edges(T0 + 2_000).contains(&9));
    g.emit(Role::Driver, 2, T0 + 1_200, obs(false));
    g.emit(Role::Driver, 3, T0 + 1_300, obs(true));
    let w = world(&g);
    let o = &w.obstructions(T0 + 2_000, &BTreeMap::new())[0];
    assert_eq!((o.credibility, o.blocks_routing, o.denials), (0.375, false, 1));
    assert!(w.blocked_edges(T0 + 2_000).is_empty());
    // wygaśnięcie: ttl 10 s
    for e in &mut g.events {
        if matches!(e.v.payload, Payload::Obstruction(_)) {
            e.v.ttl_s = 10;
        }
    }
    let w = world(&g);
    assert!(w.obstructions(T0 + 60_000, &BTreeMap::new()).is_empty());
}

#[test]
fn dwie_akceptacje_wygrywa_nizsze_hlc() {
    let mut g = Gen::default();
    full_path(&mut g);
    g.emit(Role::Dispatcher, 2, T0 + 5_000, Payload::OfferAnswered(pb::OfferAnswered { offer_id: 1, answer: pb::OfferAnswer::Accept as i32 }));
    for (id, veh) in [(1u32, 3u32), (2, 4)] {
        g.emit(Role::Hq, 0, T0 + 5_100 + u64::from(id), Payload::Proposal(pb::Proposal { proposal_id: id, kind: 1, order_id: 1, vehicle_id: veh, position: 0, why: None }));
    }
    g.emit(Role::Driver, 4, T0 + 6_000, Payload::ProposalAnswer(pb::ProposalAnswer { proposal_id: 2, accept: true }));
    g.emit(Role::Driver, 3, T0 + 7_000, Payload::ProposalAnswer(pb::ProposalAnswer { proposal_id: 1, accept: true }));
    let w = world(&g);
    assert_eq!(w.order(1).unwrap().vehicle, Some(4));
    assert!(w.order(1).unwrap().duplicate_pending());
    assert_eq!(w.cancel_proposals_due(), vec![(1, 3)]);
}

#[test]
fn problem_dla_planisty_zamraza_oferty_i_wolne_potrzeby() {
    struct Tt;
    impl crate::TravelTimes for Tt {
        fn matrix(&self, p: &[(f64, f64)]) -> Vec<Vec<u32>> {
            vec![vec![60; p.len()]; p.len()]
        }
    }
    let mut g = Gen::default();
    full_path(&mut g);
    // druga potrzeba bez zlecenia
    g.emit(
        Role::Facility,
        2,
        T0 + 3_000,
        Payload::Need(pb::NeedReported { site_id: 2, product: pb::Product::Meds as i32, qty: 2, lasts_min: 60, life_threat: true, ..Default::default() }),
    );
    let w = world(&g);
    let p = w.planning_problem(T0 + 4_000, &Tt, &sz_planner::Params::default());
    assert_eq!(p.vehicles.len(), 6);
    assert_eq!(p.orders.len(), 2);
    let o1 = p.orders.iter().find(|o| o.key == "order:1").unwrap();
    assert_eq!(o1.frozen.map(|f| (f.vehicle_id, f.source_site)), Some((3, 10)));
    let need = p.orders.iter().find(|o| o.key.starts_with("need:")).unwrap();
    assert!(need.frozen.is_none());
    assert_eq!(need.weight, 100.0);
    let v3 = p.vehicles.iter().find(|v| v.id == 3).unwrap();
    assert_eq!(v3.committed.len(), 2);
    assert!(p.sources.iter().any(|s| s.site_id == 10 && s.product == 1 && s.available == 40));
    assert_eq!(p.travel_s.len(), p.travel_s[0].len());
}
