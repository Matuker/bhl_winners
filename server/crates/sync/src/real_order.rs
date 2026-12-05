//! Zestaw zdarzeń (prawdziwe podpisy, deterministyczne czasy) do wektora `sync_order.json`.

use sz_core::pb;
use sz_core::{Payload, Role, Verified};

use crate::real_tests::{kp, node, T0};
use crate::*;

/// Indeksy używane przez generator: [2],[3] = nadanie i unieważnienie, [6] = postęp zlecenia.
pub fn signed_order_set() -> Vec<Verified> {
    let hq = kp(Role::Hq, 0);
    let fac = kp(Role::Facility, 1);
    let drv = kp(Role::Driver, 1);
    let wh = kp(Role::Warehouse, 1);
    let mut n = node("gen", 1, false);
    let prog = |id| Payload::OrderProgress(pb::OrderProgress { order_id: id, stage: 1 });
    vec![
        n.emit(&fac, Payload::SiteStatus(pb::SiteStatusSet { site_id: 1, avail: 1, lacking: vec![], note: String::new(), free_places: None }), T0 + 100), // 0 klasa 3
        n.emit(&drv, Payload::Beacon(pb::PositionBeacon { vehicle_id: 1, lat_e5: 5_223_180, lon_e5: 2_100_670, battery_pct: 50 }), T0 + 200), // 1 klasa 5
        n.emit(&hq, Payload::KeyGrant(pb::KeyGrant { pubkey: drv.public().to_vec(), role: Role::Driver as i32, subject_id: 1, name: "K1".into() }), T0 + 300), // 2 klasa 0
        n.emit(&hq, Payload::KeyRevoked(pb::KeyRevoked { author: kp(Role::Driver, 99).author_id().to_vec(), last_valid_seq: 4 }), T0 + 310), // 3 klasa 0, pierwszy
        n.emit(&hq, Payload::Announcement(pb::Announcement { text: "Alarm".into(), alarm: true }), T0 + 320), // 4 klasa 0
        n.emit(&drv, prog(1), T0 + 330), // 5 klasa 1
        n.emit(&drv, prog(2), T0 + 340), // 6 klasa 1
        n.emit(&drv, Payload::Obstruction(pb::ObstructionObs { edge_id: 1, kind: 1, passable: false, lat_e5: 0, lon_e5: 0 }), T0 + 350), // 7 klasa 2
        n.emit_with_ttl(&drv, Payload::Beacon(pb::PositionBeacon { vehicle_id: 1, lat_e5: 1, lon_e5: 2, battery_pct: 40 }), 1, T0 + 355), // 8 wygasa po 1 s
        n.emit(&wh, Payload::StockSet(pb::StockSet { site_id: 10, product: 1, qty: 3 }), T0 + 360), // 9 bezpośredni
        n.emit(&hq, Payload::VehicleAvail(pb::VehicleAvailability { vehicle_id: 1, available: true }), T0 + 370), // 10 serwer
    ]
}

#[test]
fn zestaw_kolejnosci_ma_oczekiwane_wyniki() {
    let set = signed_order_set();
    let mut s = MemStore::new();
    for e in &set {
        s.insert(e, Via::Sim, 1).unwrap();
    }
    let got: Vec<_> = s.missing_for(&Have::default(), T0 + 5_000, 0).iter().map(|e| event_key(e).unwrap()).collect();
    let k = |i: usize| (set[i].author, set[i].seq);
    assert_eq!(got[0], k(3)); // KeyRevoked pierwszy
    assert_eq!(got[1], k(2)); // potem KeyGrant
    assert!(!got.contains(&k(8)), "wygasłe pominięte");
    assert!(!got.contains(&k(9)), "bezpośredni pominięty");
    assert!(!got.contains(&k(10)), "serwerowy pominięty");
}
