//! Fałszywki do kroku 9 scenariusza: zdarzenia, które odbiorca musi odrzucić.
//!
//! Budowane publicznym API rdzenia (`sign_event`) i wstrzykiwane do magazynu „złośliwego telefonu”
//! z pominięciem weryfikacji; weryfikuje je dopiero odbiorca (`Trust::verify`).

use sz_core::pb;
use sz_core::{class_of, scope_of, sign_event, Hlc, Payload, Reject, Role, Verified};
use sz_domain::Scenario;

use crate::device::{demo_keypair, now_ms};

/// Ilości i identyfikatory, po których sprawdzamy, że fałszywka nie trafiła do stanu serwera.
pub const FAKE_QTY_BAD_SIG: u32 = 998;
pub const FAKE_QTY_UNKNOWN: u32 = 999;
pub const FAKE_ORDER_ID: u32 = 9999;

fn wrap(kp_author: sz_core::AuthorId, seq: u64, payload: Payload, raw: pb::SignedEvent, hlc: Hlc) -> Verified {
    Verified { author: kp_author, seq, hlc, ttl_s: 0, class: class_of(&payload), scope: scope_of(&payload), payload, raw }
}

fn need(site: u32, qty: u32) -> Payload {
    Payload::Need(pb::NeedReported {
        site_id: site,
        product: pb::Product::Water as i32,
        qty,
        lasts_min: 30,
        life_threat: true,
        rate_per_h: 0,
        note: "fałszywka".into(),
        supersedes_seq: 0,
    })
}

/// Trzy fałszywki wraz z oczekiwaną przyczyną odrzucenia:
/// 1. zły podpis (prawdziwy autor, zmieniony podpis) → `BadSignature`,
/// 2. nieznany autor (klucz bez nadania) → `UnknownAuthor`,
/// 3. brak uprawnień (placówka podpisuje zlecenie, które może wystawić tylko sztab) → `Unauthorized`.
///
/// `base_seq` musi być większe niż jakikolwiek prawdziwy numer tych autorów.
pub fn forged_events(sc: &Scenario, facility_site: u32, base_seq: u64) -> Vec<(Reject, Verified)> {
    let hlc = Hlc(now_ms() << 16);
    let fac = demo_keypair(sc, Role::Facility, facility_site);

    let p1 = need(facility_site, FAKE_QTY_BAD_SIG);
    let mut raw1 = sign_event(&fac, base_seq, hlc, 0, p1.clone());
    raw1.sig[0] ^= 0xFF;
    let v1 = wrap(fac.author_id(), base_seq, p1, raw1, hlc);

    let stranger = demo_keypair(sc, Role::Facility, 9_999);
    let p2 = need(facility_site, FAKE_QTY_UNKNOWN);
    let raw2 = sign_event(&stranger, 1, hlc, 0, p2.clone());
    let v2 = wrap(stranger.author_id(), 1, p2, raw2, hlc);

    let p3 = Payload::Order(pb::OrderSet {
        order_id: FAKE_ORDER_ID,
        version: 1,
        status: pb::OrderStatus::Active as i32,
        need_author: vec![],
        need_seq: 0,
        product: pb::Product::Water as i32,
        qty: 997,
        from_site: 10,
        to_site: facility_site,
        deadline_s: 0,
        critical: true,
    });
    let raw3 = sign_event(&fac, base_seq + 1, hlc, 0, p3.clone());
    let v3 = wrap(fac.author_id(), base_seq + 1, p3, raw3, hlc);

    vec![(Reject::BadSignature, v1), (Reject::UnknownAuthor, v2), (Reject::Unauthorized, v3)]
}
