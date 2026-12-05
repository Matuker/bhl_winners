//! 10 §2: `planning_problem*` wg tabeli 04 §5 — co jest zamrożone, co wolne, `onboard`, wykluczenia,
//! `prev`, `available` źródeł, klucze `order:<id>` / `need:<autor>-<seq>`.

mod common;

use std::collections::BTreeMap;

use common::*;
use sz_core::pb::{self, Role};
use sz_core::Payload;
use sz_domain::{TravelTimes, World};
use sz_planner::{Fixed, OrderIn, Params, Problem, StopKind};

struct Tt;
impl TravelTimes for Tt {
    fn matrix(&self, p: &[(f64, f64)]) -> Vec<Vec<u32>> {
        let n = p.len();
        (0..n).map(|i| (0..n).map(|j| if i == j { 0 } else { 60 }).collect()).collect()
    }
}

#[derive(Clone, Copy, PartialEq, PartialOrd)]
enum Upto {
    Offered,
    Awaiting,
    Confirmed,
    PickedUp,
}

/// Zlecenie `id` (`from` -> `to`) doprowadzone do wskazanego stanu przez `vehicle` (przewoźnik `carrier`).
#[allow(clippy::too_many_arguments)]
fn flow(g: &mut Gen, id: u32, from: u32, to: u32, qty: u32, carrier: u32, vehicle: u32, position: u32, upto: Upto) {
    let t = u64::from(id) * 100;
    g.emit(Role::Hq, 0, T0 + 1_000 + t, order_set(id, 1, false, from, to, qty, deadline_s(100)));
    g.emit(Role::Hq, 0, T0 + 1_010 + t, offer(id, id, carrier, vehicle, from, 600));
    if upto == Upto::Offered {
        return;
    }
    g.emit(Role::Dispatcher, carrier, T0 + 2_000 + t, offer_answer(id, pb::OfferAnswer::Accept));
    g.emit(Role::Hq, 0, T0 + 2_010 + t, proposal(id, pb::ProposalKind::Add, id, vehicle, position));
    if upto == Upto::Awaiting {
        return;
    }
    g.emit(Role::Driver, vehicle, T0 + 3_000 + t, answer(id, true));
    if upto == Upto::Confirmed {
        return;
    }
    g.emit(Role::Driver, vehicle, T0 + 4_000 + t, progress(id, pb::Stage::PickedUp));
}

fn problem(w: &World) -> Problem {
    w.planning_problem(T0 + 10_000, &Tt, &Params::default())
}

fn order<'a>(p: &'a Problem, key: &str) -> &'a OrderIn {
    p.orders.iter().find(|o| o.key == key).unwrap_or_else(|| panic!("brak {key} w problemie: {:?}", p.orders.iter().map(|o| &o.key).collect::<Vec<_>>()))
}

#[test]
fn zamrozone_i_wolne_zlecenia_wg_tabeli_04_par_5() {
    let mut g = Gen::new();
    flow(&mut g, 1, 10, 1, 4, 2, 3, 0, Upto::Offered); // offered
    flow(&mut g, 2, 12, 2, 3, 2, 4, 0, Upto::Awaiting); // awaiting_driver
    flow(&mut g, 3, 10, 3, 2, 3, 5, 0, Upto::Confirmed); // confirmed
    flow(&mut g, 4, 10, 4, 1, 3, 6, 0, Upto::PickedUp); // picked_up
    // 5: odmowa spedytora -> unassigned z wykluczonym przewoźnikiem 1
    g.emit(Role::Hq, 0, T0 + 6_000, order_set(5, 1, false, 10, 5, 2, deadline_s(100)));
    g.emit(Role::Hq, 0, T0 + 6_010, offer(50, 5, 1, 1, 10, 60));
    g.emit(Role::Dispatcher, 1, T0 + 6_100, offer_answer(50, pb::OfferAnswer::Reject));
    // 6: odmowa kierowcy -> unassigned z wykluczonym pojazdem 2
    g.emit(Role::Hq, 0, T0 + 6_200, order_set(6, 1, false, 10, 6, 2, deadline_s(100)));
    g.emit(Role::Hq, 0, T0 + 6_210, offer(60, 6, 1, 2, 10, 60));
    g.emit(Role::Dispatcher, 1, T0 + 6_300, offer_answer(60, pb::OfferAnswer::Accept));
    g.emit(Role::Hq, 0, T0 + 6_310, proposal(60, pb::ProposalKind::Add, 6, 2, 0));
    g.emit(Role::Driver, 2, T0 + 6_400, answer(60, false));
    // 7: wygaśnięcie oferty -> unassigned z wykluczonym przewoźnikiem 3
    g.emit(Role::Hq, 0, T0 + 6_500, order_set(7, 1, false, 12, 7, 1, deadline_s(100)));
    g.emit(Role::Hq, 0, T0 + 6_510, offer(70, 7, 3, 5, 12, 10));
    g.emit(Role::Hq, 0, T0 + 17_000, offer_answer(70, pb::OfferAnswer::Expired));
    // 8: anulowane, 9: zamknięte -> nie wchodzą
    g.emit(Role::Hq, 0, T0 + 6_600, order_set(8, 1, true, 10, 1, 1, deadline_s(100)));
    flow(&mut g, 9, 10, 1, 1, 2, 3, 5, Upto::PickedUp);
    g.emit(Role::Driver, 3, T0 + 8_000, progress(9, pb::Stage::Delivered));
    g.emit(Role::Facility, 1, T0 + 8_100, confirm(9, 1, 100));

    let w = g.world();
    let p = problem(&w);
    let keys: Vec<&str> = p.orders.iter().map(|o| o.key.as_str()).collect();
    for k in ["order:1", "order:2", "order:3", "order:4", "order:5", "order:6", "order:7"] {
        assert!(keys.contains(&k), "{k} powinno być w problemie: {keys:?}");
    }
    for k in ["order:8", "order:9"] {
        assert!(!keys.contains(&k), "{k} (anulowane/zamknięte) nie wchodzi do problemu");
    }

    // zamrożone: ten sam pojazd i magazyn
    assert_eq!(order(&p, "order:1").frozen, Some(Fixed { vehicle_id: 3, source_site: 10 }));
    assert_eq!(order(&p, "order:2").frozen, Some(Fixed { vehicle_id: 4, source_site: 12 }));
    assert_eq!(order(&p, "order:3").frozen, Some(Fixed { vehicle_id: 5, source_site: 10 }));
    assert_eq!(order(&p, "order:4").frozen, Some(Fixed { vehicle_id: 6, source_site: 10 }));
    // wolne
    for k in ["order:5", "order:6", "order:7"] {
        assert!(order(&p, k).frozen.is_none(), "{k}");
        assert!(order(&p, k).prev.is_none(), "po odmowie/wygaśnięciu prev puste: {k}");
        assert!(!order(&p, k).onboard);
    }
    // onboard tylko dla odebranych
    for (k, want) in [("order:1", false), ("order:2", false), ("order:3", false), ("order:4", true), ("order:5", false)] {
        assert_eq!(order(&p, k).onboard, want, "{k}");
    }
    // wykluczenia
    assert_eq!(order(&p, "order:5").banned_carriers, vec![1]);
    assert_eq!(order(&p, "order:6").banned_vehicles, vec![2]);
    assert!(order(&p, "order:6").banned_carriers.is_empty());
    assert_eq!(order(&p, "order:7").banned_carriers, vec![3]);
    assert!(order(&p, "order:1").banned_carriers.is_empty() && order(&p, "order:1").banned_vehicles.is_empty());
    // waga z pilności: termin za 100 min = krytyczna
    assert_eq!(order(&p, "order:5").weight, 100.0);
}

#[test]
fn zamrozone_przystanki_zachowuja_kolejnosc_kierowcy_a_odebrane_sa_pierwsze() {
    let mut g = Gen::new();
    flow(&mut g, 1, 10, 1, 2, 2, 3, 1, Upto::Confirmed); // pozycja 1
    flow(&mut g, 2, 10, 2, 2, 2, 3, 0, Upto::Confirmed); // pozycja 0 — przed zleceniem 1
    flow(&mut g, 3, 10, 4, 2, 2, 3, 7, Upto::PickedUp); // odebrane, mimo pozycji 7 jedzie pierwsze
    let p = problem(&g.world());
    let v3 = p.vehicles.iter().find(|v| v.id == 3).unwrap();
    let seq: Vec<(String, &str)> = v3
        .committed
        .iter()
        .map(|s| (s.order_key.clone(), if matches!(s.kind, StopKind::Pickup { .. }) { "P" } else { "D" }))
        .collect();
    let want = [("order:3", "D"), ("order:2", "P"), ("order:2", "D"), ("order:1", "P"), ("order:1", "D")];
    assert_eq!(seq.iter().map(|(k, t)| (k.as_str(), *t)).collect::<Vec<_>>(), want);
    // przystanek odbioru wskazuje magazyn źródłowy
    assert!(matches!(v3.committed[1].kind, StopKind::Pickup { source_site: 10 }));
}

#[test]
fn potrzeba_bez_zlecenia_jest_wolna_z_kluczem_need_i_prev() {
    let mut g = Gen::new();
    let s = g.emit(Role::Facility, 3, T0 + 500, need(3, pb::Product::Meds, 2, 60, true, 0));
    let s2 = g.emit(Role::Facility, 4, T0 + 600, need(4, pb::Product::Water, 1, 3000, false, 0));
    // potrzeba z zleceniem nie wchodzi drugi raz jako need:
    let s3 = g.emit(Role::Facility, 5, T0 + 700, need(5, pb::Product::Water, 2, 500, false, 0));
    g.emit(Role::Hq, 0, T0 + 1_000, order_for_need(1, 1, author(Role::Facility, 5), s3, 10, 5, 2, deadline_s(500)));
    // potrzeba zastąpiona nie wchodzi
    let s4 = g.emit(Role::Facility, 6, T0 + 800, need(6, pb::Product::Food, 1, 500, false, 0));
    g.emit(Role::Facility, 6, T0 + 900, need(6, pb::Product::Food, 2, 500, false, s4));
    let w = g.world();
    let key = |a: Role, id: u32, s: u64| format!("need:{}-{s}", hex::encode(author(a, id)));
    let mut prev = BTreeMap::new();
    prev.insert(key(Role::Facility, 3, s), Fixed { vehicle_id: 4, source_site: 12 });
    let p = w.planning_problem_with_prev(T0 + 10_000, &Tt, &Params::default(), &prev);
    let n1 = order(&p, &key(Role::Facility, 3, s));
    assert!(n1.frozen.is_none());
    assert_eq!(n1.prev, Some(Fixed { vehicle_id: 4, source_site: 12 }), "prev = poprzednia podpowiedź");
    assert_eq!(n1.weight, 100.0, "life_threat = krytyczna");
    assert_eq!(n1.qty, 2);
    let n2 = order(&p, &key(Role::Facility, 4, s2));
    assert!(n2.prev.is_none());
    assert_eq!(n2.weight, 3.0, "50 h do wyczerpania = niska");
    assert!(p.orders.iter().all(|o| o.key != key(Role::Facility, 5, s3)), "potrzeba ze zleceniem tylko jako order:");
    assert!(p.orders.iter().any(|o| o.key == "order:1"));
    // zastąpiona potrzeba: tylko nowa
    assert!(p.orders.iter().all(|o| o.key != key(Role::Facility, 6, s4)));
    assert_eq!(p.orders.iter().filter(|o| o.key.starts_with("need:")).count(), 3);
    // `planning_problem` bez prev
    let p0 = w.planning_problem(T0 + 10_000, &Tt, &Params::default());
    assert!(order(&p0, &key(Role::Facility, 3, s)).prev.is_none());
}

#[test]
fn waga_i_termin_potrzeby_rosna_z_uplywem_czasu() {
    let mut g = Gen::new();
    let s = g.emit(Role::Facility, 3, T0, need(3, pb::Product::Meds, 1, 400, false, 0)); // termin: T0 + 400 min
    let w = g.world();
    let k = format!("need:{}-{s}", hex::encode(author(Role::Facility, 3)));
    let at = |min: u64| w.planning_problem(T0 + min * 60_000, &Tt, &Params::default());
    assert_eq!(order(&at(0), &k).weight, 10.0, "400 min = normalna");
    assert_eq!(order(&at(50), &k).weight, 30.0, "350 min = wysoka");
    assert_eq!(order(&at(290), &k).weight, 100.0, "110 min = krytyczna");
    assert_eq!(order(&at(0), &k).deadline_s, (T0 / 1000 + 400 * 60) as i64);
}

#[test]
fn zrodla_to_magazyny_z_dostepnymi_ilosciami_wg_spec() {
    let mut g = Gen::new();
    flow(&mut g, 1, 10, 1, 4, 2, 3, 0, Upto::Confirmed); // zamrożone W1: 4 j.ł. wody
    let w = g.world();
    let p = problem(&w);
    let src = |site: u32, prod: u8| p.sources.iter().find(|s| s.site_id == site && s.product == prod).map(|s| s.available);
    // 04 §5: dostępne = stan − rezerwacje zleceń SPOZA przeliczenia; zamrożone zlecenie jest w problemie
    // (jego odbiór widnieje jako zamrożony przystanek), więc nie pomniejsza źródła drugi raz.
    assert_eq!(src(10, 1), Some(40));
    assert_eq!(src(12, 1), Some(14));
    assert_eq!(src(11, 1), Some(0));
    assert_eq!(src(10, 3), Some(12));
    assert!(p.sources.iter().all(|s| matches!(s.site_id, 10 | 11 | 12)), "źródłami są tylko magazyny");
    assert_eq!(p.sources.len(), 16);
}

#[test]
fn niedostepny_pojazd_z_zamrozona_praca_zostaje_w_problemie() {
    let mut g = Gen::new();
    flow(&mut g, 1, 10, 1, 4, 2, 3, 0, Upto::Confirmed);
    g.emit(Role::Dispatcher, 2, T0 + 9_000, Payload::VehicleAvail(pb::VehicleAvailability { vehicle_id: 3, available: false }));
    let p = problem(&g.world());
    // pojazd niedostępny z zamrożoną pracą zostaje w problemie (nie gubimy zobowiązania)
    assert!(p.vehicles.iter().any(|v| v.id == 3));
    assert!(p.orders.iter().any(|o| o.key == "order:1" && o.frozen.is_some()));
    assert_eq!(p.sources.iter().find(|s| s.site_id == 10 && s.product == 1).unwrap().available, 40);
}

#[test]
fn niedostepny_pojazd_bez_pracy_wypada_a_wolne_zlecenia_go_wykluczaja() {
    let mut g = Gen::new();
    g.emit(Role::Dispatcher, 1, T0 + 500, Payload::VehicleAvail(pb::VehicleAvailability { vehicle_id: 2, available: false }));
    g.emit(Role::Hq, 0, T0 + 1_000, order_set(1, 1, false, 10, 1, 2, deadline_s(100)));
    let s = g.emit(Role::Facility, 2, T0 + 1_100, need(2, pb::Product::Meds, 1, 60, false, 0));
    let p = problem(&g.world());
    assert_eq!(p.vehicles.len(), 5);
    assert!(p.vehicles.iter().all(|v| v.id != 2));
    assert!(order(&p, "order:1").banned_vehicles.contains(&2));
    let k = format!("need:{}-{s}", hex::encode(author(Role::Facility, 2)));
    assert!(order(&p, &k).banned_vehicles.contains(&2));
}

#[test]
fn macierz_czasow_ma_rozmiar_zgodny_z_punktami_i_indeksy_sa_poprawne() {
    let mut g = Gen::new();
    flow(&mut g, 1, 10, 1, 4, 2, 3, 0, Upto::Confirmed);
    g.emit(Role::Driver, 3, T0 + 8_000, Payload::Beacon(pb::PositionBeacon { vehicle_id: 3, lat_e5: 5_222_000, lon_e5: 2_100_000, battery_pct: 50 }));
    let p = problem(&g.world());
    let n = p.travel_s.len();
    assert!(p.travel_s.iter().all(|r| r.len() == n));
    for v in &p.vehicles {
        assert!(v.start < n);
        assert!(v.committed.iter().all(|s| s.loc < n));
    }
    for o in &p.orders {
        assert!(o.dest < n);
    }
    for s in &p.sources {
        assert!(s.loc < n);
    }
    assert_eq!(p.now_s, ((T0 + 10_000) / 1000) as i64);
}
