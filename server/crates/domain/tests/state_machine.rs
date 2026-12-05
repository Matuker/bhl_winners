//! 10 §2: pełny automat stanów zlecenia z 04 §7 — każda krawędź diagramu, wygasanie ofert (`tick`),
//! anulowanie w każdym stanie, zamknięcie po `DeliveryConfirmed` tylko od placówki docelowej.

mod common;

use common::*;
use sz_core::pb::{self, Role};
use sz_domain::dto::{OfferState, OrderState, Product};
use sz_domain::Due;

const EXPIRES: u64 = T0 + 1_100 + 60_000; // OfferIssued o T0+1_100, timeout 60 s

fn only_order() -> Gen {
    let mut g = Gen::new();
    g.emit(Role::Hq, 0, T0 + 1_000, order_set(1, 1, false, 10, 1, 4, deadline_s(100)));
    g
}

#[test]
fn krawedz_poczatek_unassigned() {
    let g = only_order();
    let w = g.world();
    assert_eq!(state_of(&w, 1), OrderState::Unassigned);
    assert_eq!(stock(&w, 10, Product::Water), (40, 0, 40), "bez zatwierdzenia nie ma rezerwacji");
}

#[test]
fn krawedz_unassigned_do_offered_rezerwuje() {
    let mut g = Gen::new();
    with_order_and_offer(&mut g);
    let w = g.world();
    assert_eq!(state_of(&w, 1), OrderState::Offered);
    assert_eq!(w.order(1).unwrap().vehicle, Some(3));
    assert_eq!(stock(&w, 10, Product::Water), (40, 4, 36));
}

#[test]
fn krawedz_offered_do_awaiting_driver_po_akceptacji_spedytora() {
    let mut g = Gen::new();
    with_awaiting(&mut g);
    let w = g.world();
    assert_eq!(state_of(&w, 1), OrderState::AwaitingDriver);
    assert_eq!(w.offer(1).unwrap().state, OfferState::Accepted);
    assert_eq!(w.order(1).unwrap().waiting_since_ms, Some(T0 + 2_100));
    assert_eq!(stock(&w, 10, Product::Water), (40, 4, 36), "rezerwacja trwa");
}

#[test]
fn krawedz_offered_do_unassigned_odmowa_spedytora_wyklucza_przewoznika() {
    let mut g = Gen::new();
    with_order_and_offer(&mut g);
    g.emit(Role::Dispatcher, 2, T0 + 2_000, offer_answer(1, pb::OfferAnswer::Reject));
    let mut w = g.world();
    assert_eq!(state_of(&w, 1), OrderState::Unassigned);
    assert_eq!(w.order(1).unwrap().banned_carriers, vec![2]);
    assert!(w.order(1).unwrap().banned_vehicles.is_empty());
    assert_eq!(w.offer(1).unwrap().state, OfferState::Rejected);
    assert_eq!(stock(&w, 10, Product::Water), (40, 0, 40));
    assert!(w.tick(EXPIRES + 1).is_empty(), "odrzucona oferta nie wygasa");
}

#[test]
fn krawedz_offered_do_unassigned_wygasniecie_wyklucza_przewoznika() {
    let mut g = Gen::new();
    with_order_and_offer(&mut g);
    g.emit(Role::Hq, 0, EXPIRES, offer_answer(1, pb::OfferAnswer::Expired));
    let w = g.world();
    assert_eq!(state_of(&w, 1), OrderState::Unassigned);
    assert_eq!(w.order(1).unwrap().banned_carriers, vec![2]);
    assert_eq!(w.offer(1).unwrap().state, OfferState::Expired);
    assert_eq!(stock(&w, 10, Product::Water), (40, 0, 40));
}

#[test]
fn tick_zwraca_offer_expired_az_do_zapisania_expired() {
    let mut g = Gen::new();
    with_order_and_offer(&mut g);
    let mut w = g.world();
    assert!(w.tick(EXPIRES - 1).is_empty());
    for i in 0..3 {
        assert_eq!(w.tick(EXPIRES + i * 1_000), vec![Due::OfferExpired { offer_id: 1 }], "tick {i}");
    }
    // serwer zapisuje EXPIRED -> tick milknie
    g.emit(Role::Hq, 0, EXPIRES + 5_000, offer_answer(1, pb::OfferAnswer::Expired));
    let mut w = g.world();
    assert!(w.tick(EXPIRES + 6_000).is_empty());
    assert!(w.tick(EXPIRES + 60_000_000).is_empty());
}

#[test]
fn tick_czas_wygasniecia_wynika_z_hlc_a_nie_z_zegara_procesu_restart_nie_gubi() {
    let mut g = Gen::new();
    with_order_and_offer(&mut g);
    // „restart”: nowy World z tych samych zdarzeń, odebranych dużo później (received_ms inne)
    let mut late = g.events.clone();
    for e in &mut late {
        e.received_ms += 10_000_000;
    }
    let mut w = world(&late);
    assert_eq!(w.tick(EXPIRES), vec![Due::OfferExpired { offer_id: 1 }]);
    assert!(w.tick(EXPIRES - 1).is_empty());
}

#[test]
fn tick_nie_wygasza_oferty_ktora_nie_czeka_ani_cudzego_zlecenia() {
    let mut g = Gen::new();
    with_awaiting(&mut g); // zaakceptowana
    let mut w = g.world();
    assert!(!w.tick(EXPIRES + 1).contains(&Due::OfferExpired { offer_id: 1 }));
}

#[test]
fn odpowiedzi_na_oferte_od_niewlasciwych_autorow_nie_zmieniaja_stanu() {
    let mut g = Gen::new();
    with_order_and_offer(&mut g);
    g.emit(Role::Dispatcher, 1, T0 + 2_000, offer_answer(1, pb::OfferAnswer::Accept)); // inny przewoźnik
    g.emit(Role::Dispatcher, 3, T0 + 2_100, offer_answer(1, pb::OfferAnswer::Reject));
    g.emit(Role::Dispatcher, 2, T0 + 2_200, offer_answer(1, pb::OfferAnswer::Expired)); // EXPIRED zapisuje tylko sztab
    g.emit(Role::Driver, 3, T0 + 2_300, offer_answer(1, pb::OfferAnswer::Accept));
    g.emit(Role::Facility, 1, T0 + 2_400, offer_answer(1, pb::OfferAnswer::Reject));
    g.emit(Role::Hq, 0, T0 + 2_500, offer_answer(1, pb::OfferAnswer::Accept)); // sztab nie akceptuje za spedytora
    let w = g.world();
    assert_eq!(state_of(&w, 1), OrderState::Offered);
    assert_eq!(w.offer(1).unwrap().state, OfferState::Pending);
}

#[test]
fn akceptacja_przed_wygasnieciem_wygrywa_a_po_wygasnieciu_przegrywa() {
    // pierwsza ważna odpowiedź (najniższe hlc) rozstrzyga, niezależnie od kolejności dotarcia
    for (accept_ms, expired_ms, want) in [(T0 + 3_000, T0 + 4_000, OfferState::Accepted), (T0 + 5_000, T0 + 4_000, OfferState::Expired)] {
        let mut g = Gen::new();
        with_order_and_offer(&mut g);
        g.emit(Role::Dispatcher, 2, accept_ms, offer_answer(1, pb::OfferAnswer::Accept));
        g.emit(Role::Hq, 0, expired_ms, offer_answer(1, pb::OfferAnswer::Expired));
        let mut r = g.events.clone();
        r.reverse();
        assert_eq!(g.world().offer(1).unwrap().state, want);
        assert_eq!(world(&r).offer(1).unwrap().state, want);
    }
}

#[test]
fn krawedz_awaiting_do_confirmed_gdy_kierowca_przyjmuje() {
    let mut g = Gen::new();
    with_confirmed(&mut g);
    let w = g.world();
    assert_eq!(state_of(&w, 1), OrderState::Confirmed);
    assert_eq!(w.vehicle(3).unwrap().queue, vec![1]);
    assert!(w.vehicle(3).unwrap().pending.is_empty());
    assert_eq!(stock(&w, 10, Product::Water), (40, 4, 36), "rezerwacja trwa do odbioru");
}

#[test]
fn krawedz_awaiting_do_unassigned_odmowa_kierowcy_wyklucza_pojazd() {
    let mut g = Gen::new();
    with_awaiting(&mut g);
    g.emit(Role::Driver, 3, T0 + 3_000, answer(1, false));
    let w = g.world();
    assert_eq!(state_of(&w, 1), OrderState::Unassigned);
    assert_eq!(w.order(1).unwrap().banned_vehicles, vec![3]);
    assert!(w.order(1).unwrap().banned_carriers.is_empty(), "odmowa kierowcy nie wyklucza przewoźnika");
    assert_eq!(stock(&w, 10, Product::Water), (40, 0, 40));
    assert!(w.vehicle(3).unwrap().queue.is_empty() && w.vehicle(3).unwrap().pending.is_empty());
    // po odmowie planista wskazuje inny pojazd: nowa propozycja, stan wraca do awaiting_driver
    g.emit(Role::Hq, 0, T0 + 4_000, proposal(2, pb::ProposalKind::Add, 1, 4, 0));
    assert_eq!(state_of(&g.world(), 1), OrderState::AwaitingDriver);
}

#[test]
fn krawedz_confirmed_picked_up_delivered_closed() {
    let mut g = Gen::new();
    with_confirmed(&mut g);
    g.emit(Role::Driver, 3, T0 + 4_000, progress(1, pb::Stage::PickedUp));
    let w = g.world();
    assert_eq!(state_of(&w, 1), OrderState::PickedUp);
    assert_eq!(stock(&w, 10, Product::Water), (36, 0, 36), "odbiór: stan maleje o qty, rezerwacja znika");
    g.emit(Role::Driver, 3, T0 + 5_000, progress(1, pb::Stage::Delivered));
    let w = g.world();
    assert_eq!(state_of(&w, 1), OrderState::Delivered);
    assert!(w.vehicle(3).unwrap().queue.is_empty(), "dostarczone znika z kolejki");
    assert_eq!(stock(&w, 10, Product::Water), (36, 0, 36));
    g.emit(Role::Facility, 1, T0 + 6_000, confirm(1, 4, 120));
    let w = g.world();
    assert_eq!(state_of(&w, 1), OrderState::Closed);
    assert_eq!(w.deliveries().len(), 1);
    assert_eq!(w.deliveries()[0].qty_received, 4);
}

#[test]
fn dostarczono_bez_odebrano_tez_odejmuje_stan_raz() {
    // „odebrano” zgubione po drodze: sama dostawa przesuwa stan do delivered i odejmuje towar
    let mut g = Gen::new();
    with_confirmed(&mut g);
    g.emit(Role::Driver, 3, T0 + 5_000, progress(1, pb::Stage::Delivered));
    let w = g.world();
    assert_eq!(state_of(&w, 1), OrderState::Delivered);
    assert_eq!(stock(&w, 10, Product::Water), (36, 0, 36));
}

// ------------------------------------------------------------------ anulowanie

#[test]
fn anulowanie_w_unassigned() {
    let mut g = only_order();
    g.emit(Role::Hq, 0, T0 + 2_000, order_set(1, 2, true, 10, 1, 4, deadline_s(100)));
    assert_eq!(state_of(&g.world(), 1), OrderState::Cancelled);
}

#[test]
fn anulowanie_w_offered_zwalnia_rezerwacje() {
    let mut g = Gen::new();
    with_order_and_offer(&mut g);
    g.emit(Role::Hq, 0, T0 + 2_000, order_set(1, 2, true, 10, 1, 4, deadline_s(100)));
    let mut w = g.world();
    assert_eq!(state_of(&w, 1), OrderState::Cancelled);
    assert_eq!(stock(&w, 10, Product::Water), (40, 0, 40));
    assert!(w.tick(EXPIRES + 1).is_empty(), "anulowane zlecenie nie generuje wygaśnięcia oferty");
}

#[test]
fn anulowanie_w_awaiting_driver() {
    let mut g = Gen::new();
    with_awaiting(&mut g);
    g.emit(Role::Hq, 0, T0 + 3_000, order_set(1, 2, true, 10, 1, 4, deadline_s(100)));
    let w = g.world();
    assert_eq!(state_of(&w, 1), OrderState::Cancelled);
    assert_eq!(stock(&w, 10, Product::Water), (40, 0, 40));
    assert!(w.vehicle(3).unwrap().queue.is_empty());
}

#[test]
fn anulowanie_w_confirmed_dopiero_po_przyjeciu_cancel_przez_kierowce() {
    let mut g = Gen::new();
    with_confirmed(&mut g);
    g.emit(Role::Hq, 0, T0 + 4_000, order_set(1, 2, true, 10, 1, 4, deadline_s(100)));
    assert_eq!(state_of(&g.world(), 1), OrderState::Confirmed);
    g.emit(Role::Hq, 0, T0 + 4_100, proposal(2, pb::ProposalKind::Cancel, 1, 3, 0));
    assert_eq!(state_of(&g.world(), 1), OrderState::Confirmed);
    g.emit(Role::Driver, 3, T0 + 5_000, answer(2, true));
    let w = g.world();
    assert_eq!(state_of(&w, 1), OrderState::Cancelled);
    assert_eq!(stock(&w, 10, Product::Water), (40, 0, 40));
}

#[test]
fn anulowanie_po_odbiorze_nie_cofa_towaru() {
    // towar jest już w aucie: stan zlecenia zostaje picked_up
    let mut g = Gen::new();
    with_confirmed(&mut g);
    g.emit(Role::Driver, 3, T0 + 4_000, progress(1, pb::Stage::PickedUp));
    g.emit(Role::Hq, 0, T0 + 4_500, order_set(1, 2, true, 10, 1, 4, deadline_s(100)));
    let w = g.world();
    assert_eq!(state_of(&w, 1), OrderState::PickedUp);
    assert_eq!(stock(&w, 10, Product::Water), (36, 0, 36));
}

// ------------------------------------------------------------------ zamykanie

#[test]
fn zamkniecie_tylko_od_placowki_bedacej_to_site() {
    let mut g = Gen::new();
    with_confirmed(&mut g);
    g.emit(Role::Driver, 3, T0 + 4_000, progress(1, pb::Stage::PickedUp));
    g.emit(Role::Driver, 3, T0 + 5_000, progress(1, pb::Stage::Delivered));
    g.emit(Role::Facility, 2, T0 + 6_000, confirm(1, 4, 100));
    assert_eq!(state_of(&g.world(), 1), OrderState::Delivered);
    g.emit(Role::Facility, 1, T0 + 6_500, confirm(1, 4, 100));
    assert_eq!(state_of(&g.world(), 1), OrderState::Closed);
}

#[test]
fn potrzeba_przechodzi_open_ordered_delivered() {
    let mut g = Gen::new();
    let s = g.emit(Role::Facility, 1, T0 + 500, need(1, pb::Product::Water, 4, 100, false, 0));
    let id = format!("{}-{s}", hex::encode(author(Role::Facility, 1)));
    let st = |g: &Gen| g.world().needs_iter().find(|n| n.id == id).unwrap().state;
    assert_eq!(st(&g), sz_domain::dto::NeedState::Open);
    g.emit(Role::Hq, 0, T0 + 1_000, order_for_need(1, 1, author(Role::Facility, 1), s, 10, 1, 4, deadline_s(100)));
    assert_eq!(st(&g), sz_domain::dto::NeedState::Ordered);
    g.emit(Role::Hq, 0, T0 + 1_100, offer(1, 1, 2, 3, 10, 60));
    g.emit(Role::Dispatcher, 2, T0 + 2_000, offer_answer(1, pb::OfferAnswer::Accept));
    g.emit(Role::Hq, 0, T0 + 2_100, proposal(1, pb::ProposalKind::Add, 1, 3, 0));
    g.emit(Role::Driver, 3, T0 + 3_000, answer(1, true));
    g.emit(Role::Driver, 3, T0 + 4_000, progress(1, pb::Stage::PickedUp));
    g.emit(Role::Driver, 3, T0 + 5_000, progress(1, pb::Stage::Delivered));
    assert_eq!(st(&g), sz_domain::dto::NeedState::Ordered);
    g.emit(Role::Facility, 1, T0 + 6_000, confirm(1, 4, 100));
    assert_eq!(st(&g), sz_domain::dto::NeedState::Delivered);
}

// ------------------------------------------------------------------ brak kontaktu z kierowcą

#[test]
fn driver_silent_po_progu_raz_i_po_restarcie_znow_raz() {
    let mut g = Gen::new();
    with_awaiting(&mut g); // krytyczne (100 min do terminu): próg demo 60 s od Proposal (T0+2_100)
    let mut w = g.world();
    assert!(w.tick(T0 + 2_100 + 59_000).iter().all(|d| !matches!(d, Due::DriverSilent { .. })));
    let due = w.tick(T0 + 2_100 + 60_000);
    assert!(due.contains(&Due::DriverSilent { order_id: 1 }));
    assert!(!w.tick(T0 + 2_100 + 70_000).contains(&Due::DriverSilent { order_id: 1 }), "raz na zlecenie");
    // restart procesu: stan liczników jest tracony, ale próg wynika z hlc, więc sygnał wraca (raz)
    let mut w2 = g.world();
    assert!(w2.tick(T0 + 2_100 + 70_000).contains(&Due::DriverSilent { order_id: 1 }));
    // wyłączone czasy demo: 10 min dla krytycznych
    let mut w3 = g.world();
    w3.set_demo_timeouts(false);
    assert!(!w3.tick(T0 + 2_100 + 599_000).contains(&Due::DriverSilent { order_id: 1 }));
    assert!(w3.tick(T0 + 2_100 + 600_000).contains(&Due::DriverSilent { order_id: 1 }));
}

#[test]
fn driver_silent_milknie_gdy_kierowca_odpowie() {
    let mut g = Gen::new();
    with_awaiting(&mut g);
    g.emit(Role::Driver, 3, T0 + 10_000, answer(1, true));
    let mut w = g.world();
    assert!(w.tick(T0 + 200_000).iter().all(|d| !matches!(d, Due::DriverSilent { .. })));
}
