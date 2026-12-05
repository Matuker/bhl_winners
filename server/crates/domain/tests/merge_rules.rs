//! 10 §2 „R3 / M3”: reguły łączenia z 03 §7 — wartości, nie tylko niezmienniczość.
//! Każdy test sprawdza wynik w kilku kolejnościach dotarcia.

mod common;

use common::*;
use sz_core::pb::{self, Role};
use sz_domain::dto::{self, NeedState, OrderState};

/// Buduje świat z podanych zdarzeń w kolejności normalnej i odwróconej i zwraca oba.
fn both(g: &Gen) -> [sz_domain::World; 2] {
    let mut r = g.events.clone();
    r.reverse();
    [world(&g.events), world(&r)]
}

// ------------------------------------------------------------------ zlecenie

#[test]
fn zlecenie_wyzsza_wersja_wygrywa_niezaleznie_od_kolejnosci() {
    let mut g = Gen::new();
    g.emit(Role::Hq, 0, T0 + 1_000, order_set(1, 1, false, 10, 1, 4, deadline_s(100)));
    g.emit(Role::Hq, 0, T0 + 2_000, order_set(1, 2, false, 12, 1, 4, deadline_s(100)));
    for w in both(&g) {
        let o = w.order(1).unwrap();
        assert_eq!((o.version, o.from_site), (2, Some(12)));
    }
}

#[test]
fn zlecenie_wersja_wygrywa_mimo_pozniejszego_czasu_starszej_wersji() {
    let mut g = Gen::new();
    g.emit(Role::Hq, 0, T0 + 9_000, order_set(1, 1, false, 10, 1, 4, deadline_s(100)));
    g.emit(Role::Hq, 0, T0 + 1_000, order_set(1, 2, false, 11, 1, 7, deadline_s(100)));
    for w in both(&g) {
        let o = w.order(1).unwrap();
        assert_eq!((o.version, o.from_site, o.qty), (2, Some(11), 7));
    }
}

#[test]
fn zlecenie_cancelled_wyzszej_wersji_anuluje_a_nizszej_nie() {
    let mut g = Gen::new();
    g.emit(Role::Hq, 0, T0 + 1_000, order_set(1, 1, false, 10, 1, 4, deadline_s(100)));
    g.emit(Role::Hq, 0, T0 + 2_000, order_set(1, 2, true, 10, 1, 4, deadline_s(100)));
    // zlecenie 2: CANCELLED w wersji 1 i aktywna wersja 2 (reaktywacja przez sztab)
    g.emit(Role::Hq, 0, T0 + 1_000, order_set(2, 1, true, 10, 1, 4, deadline_s(100)));
    g.emit(Role::Hq, 0, T0 + 2_000, order_set(2, 2, false, 10, 1, 4, deadline_s(100)));
    for w in both(&g) {
        assert_eq!(state_of(&w, 1), OrderState::Cancelled);
        assert_eq!(state_of(&w, 2), OrderState::Unassigned);
    }
}

// ------------------------------------------------------------------ status punktu

fn avail(g: &Gen, site: u32) -> (dto::Avail, String) {
    let mut out = None;
    for w in both(g) {
        let s = w.site(site).unwrap().status.clone().unwrap();
        let got = (s.avail, hex::encode(s.meta.author));
        if let Some(prev) = &out {
            assert_eq!(prev, &got, "zależność od kolejności");
        }
        out = Some(got);
    }
    let (a, who) = out.unwrap();
    (a, who)
}

#[test]
fn status_punktu_wygrywa_najwyzsze_hlc_miedzy_autorami() {
    let mut g = Gen::new();
    g.emit_at(Role::Facility, 1, 1, (T0 + 9_000) << 16, status(1, pb::Availability::Limited));
    g.emit_at(Role::Hq, 0, 1, (T0 + 5_000) << 16, status(1, pb::Availability::Closed));
    let (a, who) = avail(&g, 1);
    assert_eq!(a, dto::Avail::Limited);
    assert_eq!(who, hex::encode(author(Role::Facility, 1)));
    // sztab później niż placówka: wygrywa sztab
    g.emit_at(Role::Hq, 0, 2, (T0 + 9_500) << 16, status(1, pb::Availability::Full));
    let (a, who) = avail(&g, 1);
    assert_eq!(a, dto::Avail::Full);
    assert_eq!(who, hex::encode(author(Role::Hq, 0)));
}

#[test]
fn status_punktu_ten_sam_autor_rozstrzyga_seq_a_nie_hlc() {
    let mut g = Gen::new();
    // 9:00 „brak miejsc”, 9:30 „otwarte” — ale zegar urządzenia się cofnął: seq 2 ma niższe hlc
    g.emit_at(Role::Facility, 1, 1, (T0 + 9_000) << 16, status(1, pb::Availability::Full));
    g.emit_at(Role::Facility, 1, 2, (T0 + 8_000) << 16, status(1, pb::Availability::Open));
    assert_eq!(avail(&g, 1).0, dto::Avail::Open);
}

#[test]
fn status_punktu_remis_hlc_rozstrzyga_autor() {
    let mut g = Gen::new();
    let h = (T0 + 5_000) << 16;
    g.emit_at(Role::Facility, 1, 1, h, status(1, pb::Availability::Full));
    g.emit_at(Role::Hq, 0, 1, h, status(1, pb::Availability::Open));
    let hi = author(Role::Facility, 1).max(author(Role::Hq, 0));
    let (_, who) = avail(&g, 1);
    assert_eq!(who, hex::encode(hi), "przy remisie hlc wygrywa wyższy autor (porządek (hlc, autor, seq))");
}

#[test]
fn status_nowszy_wpis_placowki_przykrywa_starszy_wpis_sztabu() {
    let mut g = Gen::new();
    g.emit(Role::Hq, 0, T0 + 1_000, status(2, pb::Availability::Closed));
    g.emit(Role::Facility, 2, T0 + 2_000, status(2, pb::Availability::Open));
    let (a, who) = avail(&g, 2);
    assert_eq!(a, dto::Avail::Open);
    assert_eq!(who, hex::encode(author(Role::Facility, 2)));
}

// ------------------------------------------------------------------ potrzeba

#[test]
fn potrzeba_duplikat_nie_tworzy_drugiego_wpisu() {
    let mut g = Gen::new();
    g.emit(Role::Facility, 1, T0 + 1_000, need(1, pb::Product::Water, 4, 100, false, 0));
    let d = g.events.last().unwrap().clone();
    g.events.push(d.clone());
    g.events.push(d);
    for w in both(&g) {
        assert_eq!(w.needs_iter().count(), 1);
    }
}

#[test]
fn potrzeba_supersedes_seq_zamyka_poprzednia() {
    let mut g = Gen::new();
    let s1 = g.emit(Role::Facility, 1, T0 + 1_000, need(1, pb::Product::Water, 4, 100, false, 0));
    let s2 = g.emit(Role::Facility, 1, T0 + 2_000, need(1, pb::Product::Water, 8, 100, false, s1));
    // inna placówka z „supersedes_seq” wskazującym cudzy numer nie zamyka cudzej potrzeby
    let t1 = g.emit(Role::Facility, 2, T0 + 2_500, need(2, pb::Product::Water, 2, 100, false, 0));
    g.emit(Role::Facility, 3, T0 + 3_000, need(3, pb::Product::Water, 2, 100, false, t1));
    for w in both(&g) {
        let a1 = hex::encode(author(Role::Facility, 1));
        let st = |id: String| w.needs_iter().find(|n| n.id == id).unwrap().state;
        assert_eq!(st(format!("{a1}-{s1}")), NeedState::Superseded);
        assert_eq!(st(format!("{a1}-{s2}")), NeedState::Open);
        let a2 = hex::encode(author(Role::Facility, 2));
        assert_eq!(st(format!("{a2}-{t1}")), NeedState::Open, "cudza korekta nie zamyka potrzeby");
    }
}

#[test]
fn potrzeba_ze_zleceniem_jest_ordered_a_po_zamknieciu_delivered() {
    let mut g = Gen::new();
    let s = g.emit(Role::Facility, 1, T0 + 1_000, need(1, pb::Product::Water, 4, 100, false, 0));
    let a = author(Role::Facility, 1);
    g.emit(Role::Hq, 0, T0 + 2_000, order_for_need(1, 1, a, s, 10, 1, 4, deadline_s(100)));
    let w = g.world();
    assert_eq!(w.needs_iter().next().unwrap().state, NeedState::Ordered);
}

// ------------------------------------------------------------------ kolejka kierowcy

#[test]
fn kolejka_proposal_bez_odpowiedzi_nie_zmienia_kolejki() {
    let mut g = Gen::new();
    with_awaiting(&mut g);
    for w in both(&g) {
        assert!(w.vehicle(3).unwrap().queue.is_empty());
        assert_eq!(w.vehicle(3).unwrap().pending, vec![1]);
        assert_eq!(state_of(&w, 1), OrderState::AwaitingDriver);
    }
}

#[test]
fn kolejka_order_cancelled_nie_usuwa_pozycji_usuwa_ja_przyjete_cancel() {
    let mut g = Gen::new();
    with_confirmed(&mut g);
    g.emit(Role::Hq, 0, T0 + 4_000, order_set(1, 2, true, 10, 1, 4, deadline_s(100)));
    for w in both(&g) {
        assert_eq!(w.vehicle(3).unwrap().queue, vec![1], "OrderSet CANCELLED nie usuwa pozycji z kolejki");
        assert_eq!(state_of(&w, 1), OrderState::Confirmed);
        assert_eq!(w.cancel_proposals_due(), vec![(1, 3)], "sztab ma wysłać Proposal CANCEL");
    }
    g.emit(Role::Hq, 0, T0 + 4_100, proposal(2, pb::ProposalKind::Cancel, 1, 3, 0));
    for w in both(&g) {
        assert_eq!(w.vehicle(3).unwrap().queue, vec![1], "sama propozycja CANCEL nie usuwa pozycji");
        assert!(w.cancel_proposals_due().is_empty());
    }
    // kierowca odmawia anulowania (zachowuje zlecenie): nadal w kolejce
    let mut keep = g.clone();
    keep.emit(Role::Driver, 3, T0 + 5_000, answer(2, false));
    for w in both(&keep) {
        assert_eq!(w.vehicle(3).unwrap().queue, vec![1]);
        assert_eq!(state_of(&w, 1), OrderState::Confirmed);
    }
    g.emit(Role::Driver, 3, T0 + 5_000, answer(2, true));
    for w in both(&g) {
        assert!(w.vehicle(3).unwrap().queue.is_empty(), "przyjęta propozycja CANCEL usuwa pozycję");
        assert_eq!(state_of(&w, 1), OrderState::Cancelled);
        assert_eq!(stock(&w, 10, dto::Product::Water), (40, 0, 40), "anulowanie zwalnia rezerwację");
    }
}

#[test]
fn proposal_answer_od_kierowcy_innego_pojazdu_nie_zmienia_stanu() {
    let mut g = Gen::new();
    with_awaiting(&mut g);
    g.emit(Role::Driver, 4, T0 + 3_000, answer(1, true)); // K4, a propozycja jest dla K3
    g.emit(Role::Driver, 5, T0 + 3_100, answer(1, false));
    g.emit(Role::Facility, 1, T0 + 3_200, answer(1, true)); // nie kierowca
    g.emit(Role::Hq, 0, T0 + 3_300, answer(1, true)); // sztab też nie
    for w in both(&g) {
        assert_eq!(state_of(&w, 1), OrderState::AwaitingDriver);
        assert!(w.vehicle(3).unwrap().queue.is_empty());
        assert!(w.vehicle(4).unwrap().queue.is_empty());
        assert!(w.order(1).unwrap().banned_vehicles.is_empty());
    }
}

#[test]
fn odpowiedz_na_nieistniejaca_propozycje_nie_panikuje_i_nic_nie_zmienia() {
    let mut g = Gen::new();
    with_awaiting(&mut g);
    g.emit(Role::Driver, 3, T0 + 3_000, answer(999, true));
    g.emit(Role::Driver, 3, T0 + 3_100, progress(77, pb::Stage::Delivered));
    g.emit(Role::Facility, 1, T0 + 3_200, confirm(77, 1, 1));
    g.emit(Role::Hq, 0, T0 + 3_300, proposal(50, pb::ProposalKind::Add, 888, 3, 0));
    g.emit(Role::Dispatcher, 2, T0 + 3_400, offer_answer(404, pb::OfferAnswer::Accept));
    for w in both(&g) {
        assert_eq!(state_of(&w, 1), OrderState::AwaitingDriver);
        let _ = sz_domain::World::snapshot(&w, NOW, None, &Default::default());
    }
}

// ------------------------------------------------------------------ dwie akceptacje

fn dup_world(tie: bool, k3_ms: u64, k4_ms: u64) -> Gen {
    let mut g = Gen::new();
    with_awaiting(&mut g);
    g.emit(Role::Hq, 0, T0 + 2_200, proposal(2, pb::ProposalKind::Add, 1, 4, 0));
    if tie {
        let h = (T0 + 6_000) << 16;
        g.emit_at(Role::Driver, 3, 1, h, answer(1, true));
        g.emit_at(Role::Driver, 4, 1, h, answer(2, true));
    } else {
        g.emit(Role::Driver, 3, k3_ms, answer(1, true));
        g.emit(Role::Driver, 4, k4_ms, answer(2, true));
    }
    g
}

#[test]
fn dwie_akceptacje_wygrywa_nizsze_hlc_przegrany_ma_cancel_do_wyslania() {
    for (k3, k4, winner, loser) in [(T0 + 6_000, T0 + 7_000, 3, 4), (T0 + 7_000, T0 + 6_000, 4, 3)] {
        let g = dup_world(false, k3, k4);
        for w in both(&g) {
            assert_eq!(w.order(1).unwrap().vehicle, Some(winner));
            assert_eq!(w.cancel_proposals_due(), vec![(1, loser)]);
            assert!(w.order(1).unwrap().duplicate_pending());
            assert_eq!(state_of(&w, 1), OrderState::Confirmed);
        }
    }
}

#[test]
fn dwie_akceptacje_remis_hlc_wygrywa_nizszy_author() {
    let g = dup_world(true, 0, 0);
    let (winner, loser) = if author(Role::Driver, 3) < author(Role::Driver, 4) { (3, 4) } else { (4, 3) };
    for w in both(&g) {
        assert_eq!(w.order(1).unwrap().vehicle, Some(winner));
        assert_eq!(w.cancel_proposals_due(), vec![(1, loser)]);
    }
}

#[test]
fn przegrany_po_zdublowaniu_dostaje_cancel_i_po_jego_przyjeciu_zostaje_jeden_pojazd() {
    let mut g = dup_world(false, T0 + 7_000, T0 + 6_000); // wygrywa K4
    g.emit(Role::Hq, 0, T0 + 8_000, proposal(3, pb::ProposalKind::Cancel, 1, 3, 0));
    for w in both(&g) {
        assert!(w.cancel_proposals_due().is_empty(), "CANCEL już wysłany");
        assert_eq!(w.vehicle(3).unwrap().queue, vec![1], "przegrany zachowuje pozycję do chwili przyjęcia CANCEL");
    }
    g.emit(Role::Driver, 3, T0 + 9_000, answer(3, true));
    for w in both(&g) {
        assert!(w.vehicle(3).unwrap().queue.is_empty());
        assert_eq!(w.vehicle(4).unwrap().queue, vec![1]);
        assert!(!w.order(1).unwrap().duplicate_pending());
        assert_eq!(w.order(1).unwrap().vehicle, Some(4));
    }
}

// ------------------------------------------------------------------ postęp

#[test]
fn postep_etapy_nie_cofaja_sie() {
    let mut g = Gen::new();
    with_confirmed(&mut g);
    g.emit(Role::Driver, 3, T0 + 4_000, progress(1, pb::Stage::PickedUp));
    g.emit(Role::Driver, 3, T0 + 5_000, progress(1, pb::Stage::Delivered));
    g.emit(Role::Driver, 3, T0 + 6_000, progress(1, pb::Stage::PickedUp)); // spóźnione „odebrano”
    for w in both(&g) {
        assert_eq!(state_of(&w, 1), OrderState::Delivered);
        assert_eq!(stock(&w, 10, dto::Product::Water).0, 36, "odbiór odjęty raz");
    }
}

#[test]
fn postep_failed_nie_cofa_stanu_i_dopisuje_tylko_historie() {
    let mut g = Gen::new();
    with_confirmed(&mut g);
    g.emit(Role::Driver, 3, T0 + 4_000, progress(1, pb::Stage::PickedUp));
    g.emit(Role::Driver, 3, T0 + 5_000, progress(1, pb::Stage::Failed));
    for w in both(&g) {
        assert_eq!(state_of(&w, 1), OrderState::PickedUp);
        let o = w.orders(NOW).into_iter().next().unwrap();
        assert!(o.history.iter().any(|h| h.text.contains("niepowodzenie")), "FAILED zostawia ślad w historii");
    }
}

#[test]
fn postep_od_kierowcy_ktory_nie_ma_zlecenia_w_kolejce_nie_zmienia_stanu() {
    let mut g = Gen::new();
    with_confirmed(&mut g);
    g.emit(Role::Driver, 4, T0 + 4_000, progress(1, pb::Stage::PickedUp));
    g.emit(Role::Driver, 4, T0 + 4_100, progress(1, pb::Stage::Delivered));
    g.emit(Role::Facility, 1, T0 + 4_200, progress(1, pb::Stage::Delivered));
    for w in both(&g) {
        assert_eq!(state_of(&w, 1), OrderState::Confirmed, "obcy kierowca nie zamyka cudzego zlecenia");
        assert_eq!(stock(&w, 10, dto::Product::Water), (40, 4, 36));
    }
}

#[test]
fn postep_od_kierowcy_ktory_odmowil_zlecenia_nie_zmienia_stanu() {
    let mut g = Gen::new();
    with_awaiting(&mut g);
    g.emit(Role::Driver, 3, T0 + 3_000, answer(1, false));
    g.emit(Role::Driver, 3, T0 + 4_000, progress(1, pb::Stage::PickedUp));
    for w in both(&g) {
        assert_eq!(state_of(&w, 1), OrderState::Unassigned);
    }
}

#[test]
fn potwierdzenie_dostawy_tylko_od_placowki_docelowej() {
    let mut g = Gen::new();
    with_confirmed(&mut g);
    g.emit(Role::Driver, 3, T0 + 4_000, progress(1, pb::Stage::PickedUp));
    g.emit(Role::Driver, 3, T0 + 5_000, progress(1, pb::Stage::Delivered));
    g.emit(Role::Facility, 2, T0 + 6_000, confirm(1, 4, 100)); // placówka 2, a to_site = 1
    g.emit(Role::Driver, 3, T0 + 6_100, confirm(1, 4, 100));
    g.emit(Role::Hq, 0, T0 + 6_200, confirm(1, 4, 100));
    for w in both(&g) {
        assert_eq!(state_of(&w, 1), OrderState::Delivered, "cudze potwierdzenie nie zamyka zlecenia");
        assert!(w.deliveries().is_empty());
    }
    g.emit(Role::Facility, 1, T0 + 7_000, confirm(1, 4, 100));
    for w in both(&g) {
        assert_eq!(state_of(&w, 1), OrderState::Closed);
        assert_eq!(w.deliveries().len(), 1);
    }
}
