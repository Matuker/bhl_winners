//! Odporność projekcji: zdarzenia odwołujące się do nieistniejących bytów, wartości skrajne,
//! losowy strumień zdarzeń (brak paniki + niezależność od kolejności) oraz koszt `snapshot`.

mod common;

use std::panic::{catch_unwind, AssertUnwindSafe};
use std::time::Instant;

use common::*;
use sz_core::pb::{self, Role};
use sz_core::Payload;
use sz_domain::{SnapshotExtras, TravelTimes, World};
use sz_planner::Params;

struct Tt;
impl TravelTimes for Tt {
    fn matrix(&self, p: &[(f64, f64)]) -> Vec<Vec<u32>> {
        vec![vec![60; p.len()]; p.len()]
    }
}

/// Wywołuje wszystko, co serwer woła na `World`.
fn exercise(w: &mut World, now: u64) {
    let _ = w.snapshot(now, None, &SnapshotExtras::default());
    let _ = w.tick(now);
    let _ = w.planning_problem(now, &Tt, &Params::default());
    let _ = w.warehouse_facts(now);
    let _ = w.facility_facts();
    let _ = w.cancel_proposals_due();
    let _ = w.blocked_edges(now);
    let _ = w.pickups();
    let _ = w.deliveries();
    let _ = w.announcements(now);
    let _ = w.chat(now);
    let _ = w.max_ids();
}

fn rand_payload(r: &mut Rng) -> (Role, u32, Payload) {
    let id = |r: &mut Rng, n: u64| -> u32 {
        if r.below(40) == 0 {
            [0, u32::MAX, 999][r.below(3)]
        } else {
            (r.next() % n) as u32
        }
    };
    let qty = |r: &mut Rng| -> u32 {
        if false {
            u32::MAX
        } else {
            (r.next() % 12) as u32
        }
    };
    let en = |r: &mut Rng, max: u64| -> i32 { (r.next() % (max + 2)) as i32 }; // czasem poza zakresem
    match r.below(16) {
        0 => (Role::Facility, id(r, 6).wrapping_add(1) % 6 + 0, Payload::Need(pb::NeedReported { site_id: id(r, 12), product: en(r, 6), qty: qty(r), lasts_min: id(r, 3000), life_threat: r.below(5) == 0, rate_per_h: id(r, 9), note: String::new(), supersedes_seq: r.next() % 5 })),
        1 | 2 => (Role::Hq, 0, Payload::Order(pb::OrderSet { order_id: id(r, 6).saturating_add(1), version: id(r, 4).saturating_add(1), status: en(r, 2), need_author: if r.below(2) == 0 { vec![] } else { vec![1; 8] }, need_seq: r.next() % 3, product: en(r, 6), qty: qty(r), from_site: id(r, 13), to_site: id(r, 13), deadline_s: r.next() % 3_000_000_000, critical: r.below(4) == 0 })),
        3 => (Role::Hq, 0, Payload::OfferIssued(pb::OfferIssued { offer_id: id(r, 8).saturating_add(1), order_id: id(r, 6).saturating_add(1), carrier_id: id(r, 4), vehicle_id: id(r, 7), from_site: id(r, 13), timeout_s: id(r, 200) })),
        4 => (Role::Dispatcher, id(r, 3).wrapping_add(1) % 3 + 0, Payload::OfferAnswered(pb::OfferAnswered { offer_id: id(r, 8).saturating_add(1), answer: en(r, 3) })),
        5 => (Role::Hq, 0, Payload::OfferAnswered(pb::OfferAnswered { offer_id: id(r, 8).saturating_add(1), answer: 3 })),
        6 | 7 => (Role::Hq, 0, Payload::Proposal(pb::Proposal { proposal_id: id(r, 10).saturating_add(1), kind: en(r, 2), order_id: id(r, 6).saturating_add(1), vehicle_id: id(r, 7), position: id(r, 4), why: None })),
        8 | 9 => (Role::Driver, id(r, 6).wrapping_add(1) % 6 + 0, Payload::ProposalAnswer(pb::ProposalAnswer { proposal_id: id(r, 10).saturating_add(1), accept: r.below(2) == 0 })),
        10 => (Role::Driver, id(r, 6).wrapping_add(1) % 6 + 0, Payload::OrderProgress(pb::OrderProgress { order_id: id(r, 6).saturating_add(1), stage: en(r, 3) })),
        11 => (Role::Facility, id(r, 6).wrapping_add(1) % 6 + 0, Payload::DeliveryConfirmed(pb::DeliveryConfirmed { order_id: id(r, 6).saturating_add(1), qty_received: qty(r), lasts_min: id(r, 500) })),
        12 => (Role::Driver, id(r, 6).wrapping_add(1) % 6 + 0, Payload::Obstruction(pb::ObstructionObs { edge_id: id(r, 4), kind: en(r, 5), passable: r.below(3) == 0, lat_e5: (r.next() % 10_000_000) as i32 - 5_000_000, lon_e5: i32::MAX })),
        13 => (Role::Warehouse, 10 + id(r, 3) % 3, Payload::StockSet(pb::StockSet { site_id: id(r, 13), product: en(r, 6), qty: qty(r) })),
        14 => (Role::Facility, id(r, 6).wrapping_add(1) % 6 + 0, Payload::SiteStatus(pb::SiteStatusSet { site_id: id(r, 13), avail: en(r, 4), lacking: vec![en(r, 6)], note: String::new(), free_places: None })),
        _ => (Role::Dispatcher, id(r, 3).wrapping_add(1) % 3 + 0, Payload::VehicleAvail(pb::VehicleAvailability { vehicle_id: id(r, 8), available: r.below(2) == 0 })),
    }
}

fn fuzz_events(seed: u64, n: usize) -> Gen {
    let mut g = Gen::new();
    let mut r = Rng(seed);
    for _ in 0..n {
        let (role, subj, p) = rand_payload(&mut r);
        let ms = T0 + 1_000 + r.next() % 200_000;
        let ttl = if matches!(p, Payload::Obstruction(_)) { 600 } else { 0 };
        g.emit_ttl(role, subj, ms, ttl, p);
    }
    g
}

#[test]
fn losowy_strumien_zdarzen_nie_powoduje_paniki() {
    for seed in 1..=12u64 {
        let g = fuzz_events(seed * 7919, 400);
        let mut w = g.world();
        for now in [0, T0, T0 + 60_000, T0 + 100_000, T0 + 10_000_000_000] {
            let r = catch_unwind(AssertUnwindSafe(|| exercise(&mut w, now)));
            assert!(r.is_ok(), "panika przy ziarnie {seed}, now = {now}");
        }
    }
}

#[test]
fn losowy_strumien_zdarzen_daje_ten_sam_stan_w_kazdej_kolejnosci() {
    for seed in [3u64, 17, 101, 4242, 99991] {
        let g = fuzz_events(seed, 250);
        assert_order_independent(&g.events, T0 + 100_000);
    }
}

#[test]
fn zdarzenia_odwolujace_sie_do_nieistniejacych_bytow_nie_panikuja() {
    let mut g = Gen::new();
    g.emit(Role::Hq, 0, T0 + 1, order_set(1, 1, false, 999, 998, 3, deadline_s(10))); // nieznane punkty
    g.emit(Role::Hq, 0, T0 + 2, offer(1, 1, 77, 88, 999, 10)); // nieznany przewoźnik i pojazd
    g.emit(Role::Hq, 0, T0 + 3, offer(2, 4040, 1, 1, 10, 10)); // nieznane zlecenie
    g.emit(Role::Hq, 0, T0 + 4, proposal(1, pb::ProposalKind::Add, 1, 88, 0));
    g.emit(Role::Hq, 0, T0 + 5, proposal(2, pb::ProposalKind::Cancel, 5000, 1, 0));
    g.emit(Role::Driver, 1, T0 + 6, answer(2, true));
    g.emit(Role::Driver, 1, T0 + 7, progress(5000, pb::Stage::Delivered));
    g.emit(Role::Facility, 1, T0 + 8, confirm(5000, 1, 1));
    g.emit(Role::Warehouse, 10, T0 + 9, stock_set(999, pb::Product::Water, 5));
    g.emit(Role::Facility, 1, T0 + 10, need(999, pb::Product::Water, 5, 10, false, 0));
    g.emit(Role::Facility, 1, T0 + 11, status(999, pb::Availability::Open));
    g.emit(Role::Driver, 1, T0 + 12, Payload::Beacon(pb::PositionBeacon { vehicle_id: 99, lat_e5: 0, lon_e5: 0, battery_pct: 0 }));
    g.emit(Role::Dispatcher, 1, T0 + 13, Payload::VehicleAvail(pb::VehicleAvailability { vehicle_id: 99, available: false }));
    let mut w = g.world();
    exercise(&mut w, T0 + 100_000);
    assert!(w.available(999, sz_domain::dto::Product::Water) <= 5);
}

#[test]
fn skrajne_ilosci_w_rezerwacjach_nie_przepelniaja_sumy() {
    // dwa zatwierdzone zlecenia z qty = u32::MAX z jednego magazynu (sztab się pomylił / dane uszkodzone)
    let mut g = Gen::new();
    g.emit(Role::Hq, 0, T0 + 1, order_set(1, 1, false, 10, 1, u32::MAX, deadline_s(100)));
    g.emit(Role::Hq, 0, T0 + 2, offer(1, 1, 1, 1, 10, 60));
    g.emit(Role::Hq, 0, T0 + 3, order_set(2, 1, false, 10, 2, u32::MAX, deadline_s(100)));
    g.emit(Role::Hq, 0, T0 + 4, offer(2, 2, 1, 1, 10, 60));
    let mut w = g.world();
    let r = catch_unwind(AssertUnwindSafe(|| exercise(&mut w, T0 + 100_000)));
    assert!(r.is_ok(), "przepełnienie u32 przy sumowaniu rezerwacji (derive.rs)");
}

#[test]
fn skrajne_ilosci_w_potrzebach_placowek_nie_przepelniaja_sumy() {
    // dwie placówki zgłaszają qty = u32::MAX: prognoza magazynu sumuje otwarte potrzeby
    let mut g = Gen::new();
    g.emit(Role::Facility, 1, T0 + 5, need(1, pb::Product::Water, u32::MAX, 100, false, 0));
    g.emit(Role::Facility, 2, T0 + 6, need(2, pb::Product::Water, u32::MAX, 100, false, 0));
    let w = g.world();
    let r = catch_unwind(AssertUnwindSafe(|| w.warehouse_facts(T0 + 100_000)));
    assert!(r.is_ok(), "przepełnienie u32 przy sumowaniu otwartych potrzeb (access.rs)");
}

// ------------------------------------------------------------------ koszt snapshot

/// 2000 zdarzeń o realistycznym składzie: potrzeby, pełne ścieżki zleceń, utrudnienia, statusy.
fn big(n_events: usize) -> Gen {
    let mut g = Gen::new();
    let mut t = T0 + 1_000;
    let mut oid = 0u32;
    let mut pid = 0u32;
    let mut k = 0usize;
    while g.events.len() < n_events + 63 {
        k += 1;
        t += 50;
        let fac = 1 + (k % 6) as u32;
        let veh = 1 + (k % 6) as u32;
        let carrier = if veh <= 2 { 1 } else if veh <= 4 { 2 } else { 3 };
        match k % 5 {
            0 | 1 => {
                g.emit(Role::Facility, fac, t, need(fac, pb::Product::Water, 2, 600 + (k % 900) as u32, k % 17 == 0, 0));
            }
            2 => {
                g.emit(Role::Driver, 1 + (k % 6) as u32, t, obs(k as u32 % 40, k % 3 == 0));
                g.emit(Role::Facility, fac, t + 1, status(fac, pb::Availability::Open));
            }
            _ => {
                oid += 1;
                pid += 1;
                let from = 10 + (k % 3) as u32;
                g.emit(Role::Hq, 0, t, order_set(oid, 1, false, from, fac, 1, deadline_s(300)));
                g.emit(Role::Hq, 0, t + 1, offer(oid, oid, carrier, veh, from, 600));
                g.emit(Role::Dispatcher, carrier, t + 2, offer_answer(oid, pb::OfferAnswer::Accept));
                g.emit(Role::Hq, 0, t + 3, proposal(pid, pb::ProposalKind::Add, oid, veh, 0));
                g.emit(Role::Driver, veh, t + 4, answer(pid, true));
                g.emit(Role::Driver, veh, t + 5, progress(oid, pb::Stage::PickedUp));
                g.emit(Role::Driver, veh, t + 6, progress(oid, pb::Stage::Delivered));
                g.emit(Role::Facility, fac, t + 7, confirm(oid, 1, 100));
            }
        }
    }
    g.events.truncate(n_events + 63);
    g
}

fn time_snapshot(g: &Gen) -> (f64, f64) {
    // najlepszy z 3 pomiarów (odporność na obciążenie maszyny)
    let runs: Vec<(f64, f64)> = (0..3).map(|_| time_snapshot_once(g)).collect();
    (runs.iter().map(|r| r.0).fold(f64::MAX, f64::min), runs.iter().map(|r| r.1).fold(f64::MAX, f64::min))
}

fn time_snapshot_once(g: &Gen) -> (f64, f64) {
    let w = g.world();
    let t = Instant::now();
    let s = w.snapshot(T0 + 10_000_000, None, &SnapshotExtras::default());
    let cold = t.elapsed().as_secs_f64() * 1000.0;
    std::hint::black_box(&s);
    let t = Instant::now();
    let s2 = w.snapshot(T0 + 10_000_000, None, &SnapshotExtras::default());
    let warm = t.elapsed().as_secs_f64() * 1000.0;
    std::hint::black_box(&s2);
    (cold, warm)
}

#[test]
fn koszt_snapshot_dla_2000_zdarzen() {
    let g = big(2000);
    let (cold, warm) = time_snapshot(&g);
    // wzorzec serwera: nowe zdarzenie -> apply -> snapshot (rozlewa się na cały strumień)
    let mut w = world(&g.events[..g.events.len() - 100]);
    let t = Instant::now();
    for e in &g.events[g.events.len() - 100..] {
        w.apply(e);
        std::hint::black_box(w.snapshot(T0 + 10_000_000, None, &SnapshotExtras::default()));
    }
    let per_event = t.elapsed().as_secs_f64() * 1000.0 / 100.0;
    eprintln!("POMIAR snapshot 2000 zdarzeń: zimny {cold:.1} ms, ciepły {warm:.1} ms, apply+snapshot na zdarzenie {per_event:.1} ms");
    assert!(cold < 5_000.0, "zimny snapshot dla 2000 zdarzeń trwa {cold:.0} ms");
}

#[test]
fn koszt_snapshot_nie_rosnie_kwadratowo() {
    let (c1, _) = time_snapshot(&big(2000));
    let (c4, _) = time_snapshot(&big(8000));
    let ratio = c4 / c1.max(0.001);
    eprintln!("POMIAR skalowanie: 2000 zdarzeń {c1:.1} ms, 8000 zdarzeń {c4:.1} ms, stosunek {ratio:.1} (liniowo = 4, kwadratowo = 16)");
    assert!(ratio < 11.0, "koszt rośnie zbyt szybko: x{ratio:.1} przy 4-krotnym wzroście zdarzeń");
}
