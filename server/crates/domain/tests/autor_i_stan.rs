//! Stan, który nie powinien dać się zmienić zdarzeniem od niewłaściwego autora albo w niewłaściwej chwili
//! (03 §2 „Warunki zależne od stanu sprawdza projekcja”; 03 §3 klucze i zaufanie).

mod common;

use common::*;
use sz_core::pb::{self, Role};
use sz_core::Payload;
use sz_domain::dto::{OrderState, Product};

fn grant(role: Role, subject: u32, pubkey: [u8; 32], name: &str) -> Payload {
    Payload::KeyGrant(pb::KeyGrant { pubkey: pubkey.to_vec(), role: role as i32, subject_id: subject, name: name.into() })
}

#[test]
fn kierowca_po_przyjeciu_cancel_nie_wskrzesza_zlecenia_odebraniem() {
    // „zlecenie w kolejce autora” (03 §2): po przyjęciu CANCEL pozycji nie ma w kolejce kierowcy,
    // więc późniejsze OrderProgress od niego nie może zmienić stanu ani ewidencji.
    let mut g = Gen::new();
    with_confirmed(&mut g);
    g.emit(Role::Hq, 0, T0 + 4_000, order_set(1, 2, true, 10, 1, 4, deadline_s(100)));
    g.emit(Role::Hq, 0, T0 + 4_100, proposal(2, pb::ProposalKind::Cancel, 1, 3, 0));
    g.emit(Role::Driver, 3, T0 + 5_000, answer(2, true));
    assert_eq!(state_of(&g.world(), 1), OrderState::Cancelled);
    g.emit(Role::Driver, 3, T0 + 6_000, progress(1, pb::Stage::PickedUp));
    g.emit(Role::Driver, 3, T0 + 7_000, progress(1, pb::Stage::Delivered));
    let w = g.world();
    assert_eq!(state_of(&w, 1), OrderState::Cancelled, "anulowane zlecenie wskrzeszone późnym postępem");
    assert_eq!(stock(&w, 10, Product::Water), (40, 0, 40), "towar nie został wydany z magazynu");
}

#[test]
fn kierowca_po_odrzuceniu_cancel_w_kolejce_moze_dalej_jechac() {
    // przeciwwaga: odmowa anulowania zostawia zlecenie w kolejce, więc postęp jest ważny
    let mut g = Gen::new();
    with_confirmed(&mut g);
    g.emit(Role::Hq, 0, T0 + 4_000, order_set(1, 2, true, 10, 1, 4, deadline_s(100)));
    g.emit(Role::Hq, 0, T0 + 4_100, proposal(2, pb::ProposalKind::Cancel, 1, 3, 0));
    g.emit(Role::Driver, 3, T0 + 5_000, answer(2, false));
    g.emit(Role::Driver, 3, T0 + 6_000, progress(1, pb::Stage::PickedUp));
    assert_eq!(state_of(&g.world(), 1), OrderState::PickedUp);
}

#[test]
fn ponowne_nadanie_tego_samego_klucza_nie_zmienia_roli() {
    // 03 §3: „jeden klucz, jedna rola, jeden podmiot”; sz_core::Trust::apply: pierwsze nadanie obowiązuje.
    // Projekcja ma pokazywać tę samą rolę co warstwa zaufania.
    let pk = fake_pubkey(Role::Driver, 3);
    let mut g = Gen::new(); // seed ma już nadanie Driver/3 dla tego klucza
    g.emit(Role::Hq, 0, T0 + 1_000, grant(Role::Facility, 1, pk, "podszywka"));
    let w = g.world();
    let (role, subject, _) = w.identity(&author(Role::Driver, 3)).unwrap();
    assert_eq!((role, subject), (Role::Driver, 3), "późniejsze nadanie nie nadpisuje pierwszego");
}

#[test]
fn uniewazniony_klucz_traci_zdarzenia_po_last_valid_seq_niezaleznie_od_kolejnosci() {
    let mut g = Gen::new();
    with_confirmed(&mut g); // K3: seq 1 = odpowiedź (ważna)
    g.emit(Role::Driver, 3, T0 + 4_000, progress(1, pb::Stage::PickedUp)); // K3: seq 2 — po unieważnieniu
    g.emit(
        Role::Hq,
        0,
        T0 + 4_500,
        Payload::KeyRevoked(pb::KeyRevoked { author: author(Role::Driver, 3).to_vec(), last_valid_seq: 1 }),
    );
    for order in [false, true] {
        let mut ev = g.events.clone();
        if order {
            ev.reverse();
        }
        let w = world(&ev);
        assert_eq!(state_of(&w, 1), OrderState::Confirmed, "zdarzenie seq 2 unieważnionego klucza jest ignorowane");
        assert_eq!(w.vehicle(3).unwrap().queue, vec![1], "zdarzenie sprzed unieważnienia (seq 1) zostaje");
        assert!(w.is_revoked(&author(Role::Driver, 3), 2));
        assert!(!w.is_revoked(&author(Role::Driver, 3), 1));
        assert_eq!(stock(&w, 10, Product::Water), (40, 4, 36));
    }
}

#[test]
fn autor_bez_nadania_jest_sztabem_decyzja_orkiestratora() {
    // zapis rozstrzygnięcia: autor bez KeyGrant nie ma roli (identity = None), a jego potrzeba/odpowiedź
    // kierowcy nie zmienia stanu, bo rola „sztab” nie jest kierowcą ani placówką
    let mut g = Gen::new();
    with_awaiting(&mut g);
    let mut stray = Gen::default();
    stray.emit(Role::Driver, 77, T0 + 3_000, answer(1, true)); // klucz bez nadania
    g.events.extend(stray.events);
    let w = g.world();
    assert!(w.identity(&author(Role::Driver, 77)).is_none());
    assert_eq!(state_of(&w, 1), OrderState::AwaitingDriver);
}
