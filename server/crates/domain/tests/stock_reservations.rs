//! 10 §2 „R3 — rezerwacje” oraz 04 §8: ewidencja magazynów i rezerwacje wynikające ze zleceń.

mod common;

use common::*;
use sz_core::pb::{self, Role};
use sz_domain::dto::{OrderState, Product};
use sz_domain::World;

const W: Product = Product::Water;

/// Niezmienniki ewidencji: `dostępne = stan − zarezerwowane`, a zarezerwowane = Σ qty zleceń
/// w {offered, awaiting_driver, confirmed} z tym magazynem (liczone niezależnie od kodu).
fn check_invariants(w: &World) {
    let rows = w.stock_rows();
    for r in &rows {
        assert_eq!(r.available, r.qty.saturating_sub(r.reserved), "dostępne = stan − rezerwacje ({r:?})");
        let expect: u32 = w
            .orders_iter()
            .filter(|o| matches!(o.state, OrderState::Offered | OrderState::AwaitingDriver | OrderState::Confirmed))
            .filter(|o| o.from_site == Some(r.site_id) && o.product == r.product)
            .map(|o| o.qty)
            .sum();
        assert_eq!(r.reserved, expect, "rezerwacje wynikają ze stanów zleceń ({r:?})");
    }
}

#[test]
fn zatwierdzenie_rezerwuje_dostepne_to_stan_minus_zarezerwowane() {
    let mut g = Gen::new();
    assert_eq!(stock(&g.world(), 10, W), (40, 0, 40));
    g.emit(Role::Hq, 0, T0 + 1_000, order_set(1, 1, false, 10, 1, 4, deadline_s(100)));
    assert_eq!(stock(&g.world(), 10, W), (40, 0, 40), "samo zlecenie bez zatwierdzenia nie rezerwuje");
    g.emit(Role::Hq, 0, T0 + 1_100, offer(1, 1, 2, 3, 10, 60));
    let w = g.world();
    assert_eq!(stock(&w, 10, W), (40, 4, 36));
    assert_eq!(w.available(10, W), 36);
    check_invariants(&w);
    // drugie zlecenie z tego samego magazynu: rezerwacje się sumują
    g.emit(Role::Hq, 0, T0 + 1_200, order_set(2, 1, false, 10, 2, 7, deadline_s(100)));
    g.emit(Role::Hq, 0, T0 + 1_300, offer(2, 2, 1, 1, 10, 60));
    let w = g.world();
    assert_eq!(stock(&w, 10, W), (40, 11, 29));
    check_invariants(&w);
}

#[test]
fn odmowa_wygasniecie_odrzucenie_przez_kierowce_i_anulowanie_zwalniaja_rezerwacje() {
    // odmowa spedytora
    let mut g = Gen::new();
    with_order_and_offer(&mut g);
    g.emit(Role::Dispatcher, 2, T0 + 2_000, offer_answer(1, pb::OfferAnswer::Reject));
    assert_eq!(stock(&g.world(), 10, W), (40, 0, 40));
    // wygaśnięcie
    let mut g = Gen::new();
    with_order_and_offer(&mut g);
    g.emit(Role::Hq, 0, T0 + 70_000, offer_answer(1, pb::OfferAnswer::Expired));
    assert_eq!(stock(&g.world(), 10, W), (40, 0, 40));
    // odrzucenie przez kierowcę
    let mut g = Gen::new();
    with_awaiting(&mut g);
    assert_eq!(stock(&g.world(), 10, W), (40, 4, 36));
    g.emit(Role::Driver, 3, T0 + 3_000, answer(1, false));
    assert_eq!(stock(&g.world(), 10, W), (40, 0, 40));
    // anulowanie
    let mut g = Gen::new();
    with_awaiting(&mut g);
    g.emit(Role::Hq, 0, T0 + 3_000, order_set(1, 2, true, 10, 1, 4, deadline_s(100)));
    let w = g.world();
    assert_eq!(stock(&w, 10, W), (40, 0, 40));
    check_invariants(&w);
}

#[test]
fn zmiana_magazynu_wersja_plus_1_przenosi_rezerwacje() {
    let mut g = Gen::new();
    with_order_and_offer(&mut g);
    assert_eq!(stock(&g.world(), 10, W), (40, 4, 36));
    g.emit(Role::Dispatcher, 2, T0 + 2_000, offer_answer(1, pb::OfferAnswer::Reject));
    g.emit(Role::Hq, 0, T0 + 3_000, order_set(1, 2, false, 12, 1, 4, deadline_s(100)));
    g.emit(Role::Hq, 0, T0 + 3_100, offer(2, 1, 3, 5, 12, 60));
    let w = g.world();
    assert_eq!(stock(&w, 10, W), (40, 0, 40), "zwolnienie w starym");
    assert_eq!(stock(&w, 12, W), (14, 4, 10), "rezerwacja w nowym");
    check_invariants(&w);
}

#[test]
fn odbior_zmniejsza_stan_i_usuwa_rezerwacje_suma_zgadza_sie_w_kazdym_kroku() {
    let mut g = Gen::new();
    with_order_and_offer(&mut g);
    let check = |g: &Gen, qty: u32, reserved: u32, what: &str| {
        let w = g.world();
        assert_eq!((stock(&w, 10, W).0, stock(&w, 10, W).1), (qty, reserved), "{what}");
        // „wolne + zarezerwowane + wydane = 40” — nic nie ginie ani się nie dubluje
        check_invariants(&w);
    };
    g.emit(Role::Dispatcher, 2, T0 + 2_000, offer_answer(1, pb::OfferAnswer::Accept));
    check(&g, 40, 4, "po akceptacji spedytora");
    g.emit(Role::Hq, 0, T0 + 2_100, proposal(1, pb::ProposalKind::Add, 1, 3, 0));
    check(&g, 40, 4, "po propozycji");
    g.emit(Role::Driver, 3, T0 + 3_000, answer(1, true));
    check(&g, 40, 4, "po przyjęciu przez kierowcę");
    g.emit(Role::Driver, 3, T0 + 4_000, progress(1, pb::Stage::PickedUp));
    check(&g, 36, 0, "po odbiorze: stan maleje o qty, rezerwacja znika");
    g.emit(Role::Driver, 3, T0 + 5_000, progress(1, pb::Stage::Delivered));
    check(&g, 36, 0, "po dostarczeniu");
    g.emit(Role::Driver, 3, T0 + 5_500, progress(1, pb::Stage::PickedUp));
    check(&g, 36, 0, "spóźnione „odebrano” nie odejmuje drugi raz");
    g.emit(Role::Facility, 1, T0 + 6_000, confirm(1, 4, 100));
    check(&g, 36, 0, "po potwierdzeniu placówki");
}

#[test]
fn stockset_po_serii_odbiorow_ustawia_stan_bezwzgledny_bez_podwojnego_odejmowania() {
    let mut g = Gen::new();
    for (id, qty, ms) in [(1u32, 4u32, 1_000u64), (2, 3, 1_100), (3, 2, 1_200)] {
        let off = id;
        g.emit(Role::Hq, 0, T0 + ms, order_set(id, 1, false, 10, 1, qty, deadline_s(100)));
        g.emit(Role::Hq, 0, T0 + ms + 10, offer(off, id, 2, 3, 10, 600));
        g.emit(Role::Dispatcher, 2, T0 + ms + 20, offer_answer(off, pb::OfferAnswer::Accept));
        g.emit(Role::Hq, 0, T0 + ms + 30, proposal(id, pb::ProposalKind::Add, id, 3, id));
        g.emit(Role::Driver, 3, T0 + ms + 40, answer(id, true));
    }
    g.emit(Role::Driver, 3, T0 + 10_000, progress(1, pb::Stage::PickedUp));
    g.emit(Role::Driver, 3, T0 + 11_000, progress(2, pb::Stage::PickedUp));
    assert_eq!(stock(&g.world(), 10, W), (33, 2, 31), "dwa odbiory (4 + 3), trzecie zlecenie zarezerwowane");
    // inwentaryzacja po dwóch odbiorach, przed trzecim: stan 30 (zastępuje, nie odejmuje drugi raz)
    g.emit(Role::Warehouse, 10, T0 + 12_000, stock_set(10, pb::Product::Water, 30));
    let w = g.world();
    assert_eq!(stock(&w, 10, W), (30, 2, 28), "StockSet = stan bezwzględny");
    // trzeci odbiór jest PO inwentaryzacji: odejmuje raz
    g.emit(Role::Driver, 3, T0 + 13_000, progress(3, pb::Stage::PickedUp));
    let w = g.world();
    assert_eq!(stock(&w, 10, W), (28, 0, 28));
    check_invariants(&w);
    // kolejna inwentaryzacja po wszystkich odbiorach: dokładnie ta wartość
    g.emit(Role::Warehouse, 10, T0 + 14_000, stock_set(10, pb::Product::Water, 25));
    assert_eq!(stock(&g.world(), 10, W), (25, 0, 25));
    // to samo w odwróconej kolejności dotarcia
    let mut r = g.events.clone();
    r.reverse();
    assert_eq!(stock(&world(&r), 10, W), (25, 0, 25));
}

#[test]
fn stockset_wyzszy_hlc_wygrywa_miedzy_autorami_a_dla_autora_seq() {
    let mut g = Gen::new();
    g.emit_at(Role::Warehouse, 10, 1, (T0 + 9_000) << 16, stock_set(10, pb::Product::Water, 11));
    g.emit_at(Role::Warehouse, 10, 2, (T0 + 8_000) << 16, stock_set(10, pb::Product::Water, 22)); // seq 2 wygrywa u autora
    for w in [g.world(), {
        let mut r = g.events.clone();
        r.reverse();
        world(&r)
    }] {
        assert_eq!(stock(&w, 10, W).0, 22);
    }
    g.emit_at(Role::Hq, 0, 99, (T0 + 9_500) << 16, stock_set(10, pb::Product::Water, 33)); // sztab późniejszy
    assert_eq!(stock(&g.world(), 10, W).0, 33);
}

#[test]
fn stockset_ma_wiek_i_autora_informacji() {
    let mut g = Gen::new();
    g.emit(Role::Warehouse, 10, T0 + 5_000, stock_set(10, pb::Product::Water, 12));
    let w = g.world();
    let row = w.stock_rows().into_iter().find(|r| r.site_id == 10 && r.product == W).unwrap();
    assert_eq!(row.info.at_ms, T0 + 5_000);
    assert_eq!(row.info.author, hex::encode(author(Role::Warehouse, 10)));
}

#[test]
fn przesuniecie_rezerwuje_zrodlo_zwieksza_cel_po_dostarczono_i_zamyka_bez_potwierdzenia() {
    let mut g = Gen::new();
    g.emit(Role::Hq, 0, T0 + 1_000, order_set(5, 1, false, 10, 11, 5, deadline_s(300)));
    g.emit(Role::Hq, 0, T0 + 1_100, offer(1, 5, 1, 1, 10, 60));
    let w = g.world();
    assert_eq!(w.order(5).unwrap().kind, sz_domain::dto::OrderKind::Transfer);
    assert_eq!(stock(&w, 10, W), (40, 5, 35), "rezerwacja w źródle");
    assert_eq!(stock(&w, 11, W), (0, 0, 0), "cel bez zmian");
    g.emit(Role::Dispatcher, 1, T0 + 2_000, offer_answer(1, pb::OfferAnswer::Accept));
    g.emit(Role::Hq, 0, T0 + 2_100, proposal(1, pb::ProposalKind::Add, 5, 1, 0));
    g.emit(Role::Driver, 1, T0 + 3_000, answer(1, true));
    g.emit(Role::Driver, 1, T0 + 4_000, progress(5, pb::Stage::PickedUp));
    let w = g.world();
    assert_eq!(stock(&w, 10, W), (35, 0, 35));
    assert_eq!(stock(&w, 11, W).0, 0, "w drodze: cel jeszcze nie rośnie");
    g.emit(Role::Driver, 1, T0 + 5_000, progress(5, pb::Stage::Delivered));
    let w = g.world();
    assert_eq!(state_of(&w, 5), OrderState::Closed, "zamknięte bez potwierdzenia placówki");
    assert_eq!(stock(&w, 10, W).0 + stock(&w, 11, W).0, 40, "suma w systemie się zgadza");
    assert_eq!(stock(&w, 11, W), (5, 0, 5));
    assert!(w.deliveries().is_empty(), "przesunięcie nie wchodzi do potwierdzeń placówek");
    check_invariants(&w);
    // spóźnione „dostarczono” z drugiego urządzenia / duplikat nie dodaje drugi raz
    g.emit(Role::Driver, 1, T0 + 5_500, progress(5, pb::Stage::Delivered));
    assert_eq!(stock(&g.world(), 11, W).0, 5);
}

#[test]
fn przesuniecie_ze_stockset_celu_po_dostawie_nie_liczy_dostawy_drugi_raz() {
    let mut g = Gen::new();
    g.emit(Role::Hq, 0, T0 + 1_000, order_set(5, 1, false, 10, 11, 5, deadline_s(300)));
    g.emit(Role::Hq, 0, T0 + 1_100, offer(1, 5, 1, 1, 10, 60));
    g.emit(Role::Dispatcher, 1, T0 + 2_000, offer_answer(1, pb::OfferAnswer::Accept));
    g.emit(Role::Hq, 0, T0 + 2_100, proposal(1, pb::ProposalKind::Add, 5, 1, 0));
    g.emit(Role::Driver, 1, T0 + 3_000, answer(1, true));
    g.emit(Role::Driver, 1, T0 + 4_000, progress(5, pb::Stage::PickedUp));
    g.emit(Role::Driver, 1, T0 + 5_000, progress(5, pb::Stage::Delivered));
    g.emit(Role::Warehouse, 11, T0 + 6_000, stock_set(11, pb::Product::Water, 9));
    assert_eq!(stock(&g.world(), 11, W).0, 9);
}

#[test]
fn rezerwacje_przy_wielu_zleceniach_zgadzaja_sie_w_kazdym_kroku() {
    // krok po kroku: po każdym dodanym zdarzeniu niezmienniki muszą zachodzić
    let mut g = Gen::new();
    let evs: Vec<(Role, u32, u64, sz_core::Payload)> = vec![
        (Role::Hq, 0, 1_000, order_set(1, 1, false, 10, 1, 4, deadline_s(100))),
        (Role::Hq, 0, 1_100, offer(1, 1, 2, 3, 10, 60)),
        (Role::Hq, 0, 1_200, order_set(2, 1, false, 10, 2, 6, deadline_s(100))),
        (Role::Hq, 0, 1_300, offer(2, 2, 1, 1, 10, 60)),
        (Role::Dispatcher, 2, 2_000, offer_answer(1, pb::OfferAnswer::Reject)),
        (Role::Dispatcher, 1, 2_100, offer_answer(2, pb::OfferAnswer::Accept)),
        (Role::Hq, 0, 2_200, proposal(1, pb::ProposalKind::Add, 2, 1, 0)),
        (Role::Driver, 1, 3_000, answer(1, true)),
        (Role::Hq, 0, 3_100, order_set(1, 2, false, 12, 1, 4, deadline_s(100))),
        (Role::Hq, 0, 3_200, offer(3, 1, 3, 5, 12, 60)),
        (Role::Driver, 1, 4_000, progress(2, pb::Stage::PickedUp)),
        (Role::Hq, 0, 4_100, order_set(1, 3, true, 12, 1, 4, deadline_s(100))),
        (Role::Driver, 1, 5_000, progress(2, pb::Stage::Delivered)),
    ];
    for (role, subj, ms, p) in evs {
        g.emit(role, subj, T0 + ms, p);
        check_invariants(&g.world());
    }
    let w = g.world();
    assert_eq!(stock(&w, 10, W), (34, 0, 34));
    assert_eq!(stock(&w, 12, W), (14, 0, 14));
}
