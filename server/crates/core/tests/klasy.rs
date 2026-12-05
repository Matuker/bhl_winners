//! R1 — klasy priorytetu, zakresy i domyślne TTL (spec 03 §2 tabela, §6, §8; 10 §2 „Klasy”).

mod common;

use common::*;
use sz_core::pb;
use sz_core::*;

/// Klasa z tabeli 03 §2/§6. Zakres „serwer” nie ma klasy w tabeli („—”); 03 §8 zapisuje go jako 9.
#[test]
fn klasa_kazdego_typu_wg_tabeli() {
    use pb::OfferAnswer as A;
    let rows: Vec<(&str, Payload, u8)> = vec![
        ("KeyGrant", p_grant(&DRV), 0),
        ("KeyRevoked", p_revoke(DRV.id(), 1), 0),
        ("SiteUpsert", p_site_upsert(1), 3),
        ("SiteStatusSet", p_status(1), 3),
        ("OrderSet zwykłe", p_order(false), 1),
        ("OrderSet krytyczne", p_order(true), 0),
        ("Proposal", p_proposal(1), 1),
        ("ProposalAnswer", p_answer(), 1),
        ("OrderProgress", p_progress(), 1),
        ("DeliveryConfirmed", p_delivery(), 1),
        ("ObstructionObs", p_obstruction(), 2),
        ("Announcement zwykły", p_announcement(false), 3),
        ("Announcement alarm", p_announcement(true), 0),
        ("ChatMessage", p_chat(), 4),
        ("PositionBeacon", p_beacon(1), 5),
        ("StockSet", p_stock(10), 1),
        ("OfferIssued", p_offer(), 9),
        ("OfferAnswered", p_offer_answered(A::Accept), 9),
        ("VehicleAvailability", p_vehicle_avail(1), 9),
    ];
    let mut bledy = vec![];
    for (name, p, want) in rows {
        if class_of(&p) != want {
            bledy.push(format!("{name}: klasa {} zamiast {want}", class_of(&p)));
        }
    }
    assert!(bledy.is_empty(), "{}", bledy.join("\n"));
}

#[test]
fn klasa_potrzeby_life_threat_i_lasts_min_granica_120() {
    // (life_threat, lasts_min) → klasa: 0 jeśli life_threat lub lasts_min ≤ 120, inaczej 1.
    let cases = [
        (true, 600, 0),
        (true, 121, 0),
        (true, 0, 0),
        (false, 120, 0),
        (false, 121, 1),
        (false, 119, 0),
        (false, 1, 0),
        (false, 0, 0), // 0 ≤ 120: zapas wyczerpany
        (false, 100_000, 1),
        (false, u32::MAX, 1),
    ];
    for (life, lasts, want) in cases {
        assert_eq!(class_of(&p_need(1, life, lasts)), want, "life_threat={life}, lasts_min={lasts}");
    }
}

#[test]
fn klasa_zlecenia_zalezy_tylko_od_critical() {
    for status in [pb::OrderStatus::Active, pb::OrderStatus::Cancelled] {
        for critical in [false, true] {
            let mut p = p_order(critical);
            if let Payload::Order(o) = &mut p {
                o.status = status as i32;
                o.deadline_s = 1; // termin nie wpływa na klasę
            }
            assert_eq!(class_of(&p), if critical { 0 } else { 1 }, "{status:?}, critical={critical}");
        }
    }
}

#[test]
fn zakres_kazdego_typu() {
    for (name, _, p) in samples() {
        let want = match name {
            "stock_set" => Scope::Direct,
            "offer_issued" | "offer_answered" | "vehicle_avail" => Scope::Server,
            _ => Scope::Mesh,
        };
        assert_eq!(scope_of(&p), want, "{name}");
    }
}

#[test]
fn klasa_i_zakres_w_verified_zgodne_z_tabela() {
    let t = trust_all();
    let cases: Vec<(Actor, Payload, u8)> = vec![
        (FAC, p_need(1, true, 600), 0),
        (FAC, p_need(1, false, 120), 0),
        (FAC, p_need(1, false, 121), 1),
        (HQ, p_order(true), 0),
        (HQ, p_order(false), 1),
        (HQ, p_announcement(true), 0),
        (HQ, p_announcement(false), 3),
        (WH, p_stock(10), 1),
        (HQ, p_offer(), 9),
    ];
    for (i, (a, p, want)) in cases.into_iter().enumerate() {
        let v = t.verify(&ev(a, 20 + i as u64, 0, p.clone()), NOW, Origin::Local).unwrap();
        assert_eq!(v.class, want, "{p:?}");
        assert_eq!(v.scope, scope_of(&p));
    }
}

/// Domyślne TTL z tabeli 03 §2: ObstructionObs 7200 s (demo 600 s), Announcement i Chat 86400 s,
/// PositionBeacon 600 s, pozostałe „—” (0 = bez wygasania).
#[test]
fn domyslne_ttl_wg_tabeli() {
    for (name, _, p) in samples() {
        for demo in [false, true] {
            let want = match name {
                "obstruction" => {
                    if demo {
                        600
                    } else {
                        7200
                    }
                }
                "announcement" | "chat" => 86_400,
                "beacon" => 600,
                _ => 0,
            };
            assert_eq!(default_ttl_s(&p, demo), want, "{name}, demo={demo}");
        }
    }
    assert_eq!(default_ttl_s(&p_announcement(true), false), 86_400, "alarm też ma TTL komunikatu");
}
