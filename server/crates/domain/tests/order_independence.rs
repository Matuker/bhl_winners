//! 10 §2 „R3 / M3”: niezależność od kolejności dotarcia — test własności dla każdej reguły z 03 §7
//! (20 losowych permutacji + duplikaty) oraz jeden duży scenariusz.

mod common;

use common::*;
use sz_core::pb::{self, Role};
use sz_core::Payload;
use sz_domain::dto::{OrderState, Product};

#[test]
fn regula_zlecenia_wyzsza_wersja_wygrywa_w_kazdej_kolejnosci() {
    let mut g = Gen::new();
    g.emit(Role::Hq, 0, T0 + 1_000, order_set(1, 1, false, 10, 1, 4, deadline_s(100)));
    g.emit(Role::Hq, 0, T0 + 1_500, order_set(1, 3, false, 11, 1, 6, deadline_s(100)));
    // wersja 2 ma późniejszy czas niż 3 — i tak przegrywa
    g.emit(Role::Hq, 0, T0 + 9_000, order_set(1, 2, false, 12, 1, 5, deadline_s(100)));
    g.emit(Role::Hq, 0, T0 + 1_200, order_set(2, 1, false, 10, 2, 1, deadline_s(100)));
    g.emit(Role::Hq, 0, T0 + 1_300, order_set(2, 2, true, 10, 2, 1, deadline_s(100)));
    let e = assert_order_independent(&g.events, NOW);
    let o = &e["snapshot"]["orders"];
    assert_eq!(o[0]["version"], 3);
    assert_eq!(o[0]["from_site"], 11);
    assert_eq!(o[0]["qty"], 6);
    assert_eq!(o[1]["state"], "cancelled");
}

#[test]
fn regula_kolejki_kierowcy_propozycje_odpowiedzi_i_anulowanie() {
    let mut g = Gen::new();
    with_confirmed(&mut g);
    g.emit(Role::Hq, 0, T0 + 4_000, order_set(1, 2, true, 10, 1, 4, deadline_s(100)));
    g.emit(Role::Hq, 0, T0 + 4_100, proposal(2, pb::ProposalKind::Cancel, 1, 3, 0));
    // odpowiedź kierowcy innego pojazdu — bez skutku
    g.emit(Role::Driver, 4, T0 + 4_200, answer(2, true));
    g.emit(Role::Driver, 3, T0 + 5_000, answer(2, true));
    let e = assert_order_independent(&g.events, NOW);
    assert_eq!(e["snapshot"]["orders"][0]["state"], "cancelled");
    assert_eq!(e["snapshot"]["vehicles"][2]["queue"], serde_json::json!([]));
}

#[test]
fn regula_dwoch_akceptacji_po_zdublowaniu() {
    let mut g = Gen::new();
    with_awaiting(&mut g);
    g.emit(Role::Hq, 0, T0 + 2_200, proposal(2, pb::ProposalKind::Add, 1, 4, 0));
    g.emit(Role::Driver, 3, T0 + 7_000, answer(1, true));
    g.emit(Role::Driver, 4, T0 + 6_000, answer(2, true));
    let e = assert_order_independent(&g.events, NOW);
    assert_eq!(e["snapshot"]["orders"][0]["vehicle_id"], 4);
    assert_eq!(e["cancel_due"], serde_json::json!([[1, 3]]));
}

#[test]
fn regula_zapotrzebowan_duplikaty_i_korekta() {
    let mut g = Gen::new();
    let s1 = g.emit(Role::Facility, 1, T0 + 1_000, need(1, pb::Product::Water, 4, 600, false, 0));
    g.emit(Role::Facility, 1, T0 + 2_000, need(1, pb::Product::Water, 6, 500, false, s1));
    g.emit(Role::Facility, 2, T0 + 1_500, need(2, pb::Product::Meds, 2, 90, true, 0));
    // to samo zdarzenie dotarło dwiema drogami
    let dup = g.events.last().unwrap().clone();
    g.events.push(dup);
    let e = assert_order_independent(&g.events, NOW);
    let needs = e["snapshot"]["needs"].as_array().unwrap();
    assert_eq!(needs.len(), 3, "duplikat nie tworzy drugiego wpisu");
    assert_eq!(needs.iter().filter(|n| n["state"] == "superseded").count(), 1);
}

#[test]
fn regula_dostepnosci_punktu_najwyzsze_hlc_a_dla_autora_seq() {
    let mut g = Gen::new();
    // placówka 1: seq 2 ma NIŻSZE hlc niż seq 1 — ten sam autor, więc wygrywa seq
    g.emit_at(Role::Facility, 1, 1, (T0 + 9_000) << 16, status(1, pb::Availability::Closed));
    g.emit_at(Role::Facility, 1, 2, (T0 + 5_000) << 16, status(1, pb::Availability::Open));
    // sztab (inny autor) o hlc pomiędzy
    g.emit_at(Role::Hq, 0, 1, (T0 + 7_000) << 16, status(2, pb::Availability::Full));
    g.emit_at(Role::Facility, 2, 1, (T0 + 8_000) << 16, status(2, pb::Availability::Limited));
    let e = assert_order_independent(&g.events, NOW);
    let sites = e["snapshot"]["sites"].as_array().unwrap();
    let st = |id: u64| sites.iter().find(|s| s["id"] == id).unwrap()["status"]["avail"].clone();
    assert_eq!(st(1), "open");
    assert_eq!(st(2), "limited");
}

#[test]
fn regula_utrudnien_ostatnia_obserwacja_kazdego_autora() {
    let mut g = Gen::new();
    g.emit(Role::Driver, 1, T0 + 1_000, obs(7, false));
    g.emit(Role::Driver, 1, T0 + 2_000, obs(7, false));
    g.emit(Role::Driver, 2, T0 + 1_500, obs(7, false));
    g.emit(Role::Driver, 3, T0 + 3_000, obs(7, true));
    g.emit(Role::Driver, 3, T0 + 3_500, obs(7, false)); // zmienia zdanie
    g.emit(Role::Driver, 4, T0 + 1_200, obs(8, false));
    let e = assert_order_independent(&g.events, NOW);
    let ob = e["snapshot"]["obstructions"].as_array().unwrap();
    assert_eq!(ob.len(), 2);
    assert!((ob[0]["credibility"].as_f64().unwrap() - 0.875).abs() < 1e-9);
}

#[test]
fn regula_postepu_etapy_tylko_rosna() {
    let mut g = Gen::new();
    with_confirmed(&mut g);
    g.emit(Role::Driver, 3, T0 + 4_000, progress(1, pb::Stage::PickedUp));
    g.emit(Role::Driver, 3, T0 + 5_000, progress(1, pb::Stage::Delivered));
    g.emit(Role::Driver, 3, T0 + 6_000, progress(1, pb::Stage::PickedUp)); // spóźnione
    let e = assert_order_independent(&g.events, NOW);
    assert_eq!(e["snapshot"]["orders"][0]["state"], "delivered");
}

#[test]
fn regula_pozycji_ostatnia_wg_seq_autora() {
    let mut g = Gen::new();
    g.emit_at(Role::Driver, 1, 1, (T0 + 9_000) << 16, beacon(1, 5_220_000));
    g.emit_at(Role::Driver, 1, 2, (T0 + 3_000) << 16, beacon(1, 5_230_000));
    let ex = assert_order_independent(&g.events, NOW);
    let pos = &ex["snapshot"]["vehicles"][0]["pos"];
    assert_eq!(pos["lat"], 52.30);
}

#[test]
fn regula_czatu_dopisywanie_i_porzadek_wg_hlc() {
    let mut g = Gen::new();
    let chat = |t: &str| Payload::Chat(pb::ChatMessage { to: vec![], text: t.into() });
    g.emit_ttl(Role::Driver, 1, T0 + 3_000, 86_400, chat("trzecia"));
    g.emit_ttl(Role::Driver, 2, T0 + 1_000, 86_400, chat("pierwsza"));
    g.emit_ttl(Role::Facility, 1, T0 + 2_000, 86_400, chat("druga"));
    g.emit_ttl(Role::Hq, 0, T0 + 2_500, 86_400, Payload::Announcement(pb::Announcement { text: "komunikat".into(), alarm: true }));
    let e = assert_order_independent(&g.events, NOW);
    let texts: Vec<&str> = e["chat"].as_array().unwrap().iter().map(|c| c[3].as_str().unwrap()).collect();
    assert_eq!(texts, ["pierwsza", "druga", "trzecia"]);
}

#[test]
fn regula_ofert_i_ewidencji_magazynowej() {
    let mut g = Gen::new();
    with_order_and_offer(&mut g);
    g.emit(Role::Dispatcher, 2, T0 + 5_000, offer_answer(1, pb::OfferAnswer::Reject));
    g.emit(Role::Hq, 0, T0 + 5_500, offer_answer(1, pb::OfferAnswer::Expired)); // przegrywa z wcześniejszą odmową
    g.emit(Role::Warehouse, 10, T0 + 6_000, stock_set(10, pb::Product::Water, 33));
    g.emit(Role::Hq, 0, T0 + 6_500, stock_set(10, pb::Product::Water, 31));
    g.emit(Role::Dispatcher, 1, T0 + 7_000, Payload::VehicleAvail(pb::VehicleAvailability { vehicle_id: 1, available: false }));
    let e = assert_order_independent(&g.events, NOW);
    assert_eq!(e["snapshot"]["offers"][0]["state"], "rejected");
    let w = g.world();
    assert_eq!(stock(&w, 10, Product::Water), (31, 0, 31));
}

#[test]
fn duzy_scenariusz_w_20_permutacjach_daje_identyczny_stan() {
    let g = duzy_scenariusz();
    let e = assert_order_independent(&g.events, T0 + 60_000);
    let w = g.world();
    // sanity: scenariusz rzeczywiście dochodzi do zróżnicowanych stanów
    assert_eq!(state_of(&w, 1), OrderState::Closed);
    assert_eq!(state_of(&w, 2), OrderState::Unassigned);
    assert_eq!(state_of(&w, 3), OrderState::PickedUp);
    assert_eq!(state_of(&w, 4), OrderState::Cancelled);
    assert_eq!(state_of(&w, 5), OrderState::Closed);
    assert!(e["snapshot"]["needs"].as_array().unwrap().len() == 5);
}
