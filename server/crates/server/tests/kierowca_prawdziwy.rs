//! Prawdziwy telefon kierowcy: klucz spoza kluczy demo, zarejestrowany przez `POST /v1/enroll` i z rolą
//! nadaną przez sztab (`POST /api/enrollments/{kod}/grant`), czyli dokładnie to, co robią aplikacja i panel.
//! Pozostałe testy używają kluczy demo, które zaufanie dostają ze scenariusza; ta ścieżka musi działać osobno:
//! propozycje, komunikaty i utrudnienia dochodzą do telefonu, także po resecie demo.

mod common;

use common::*;
use serde_json::{json, Value};
use sz_core::pb;
use sz_core::{Keypair, Payload};

fn enroll(addr: &str, kp: &Keypair, label: &str) -> String {
    let body = json!({"pubkey": hex::encode(kp.public()), "label": label}).to_string();
    let (code, resp) = http(addr, "POST", "/v1/enroll", None, "application/json", body.as_bytes());
    assert_eq!(code, 200, "{}", String::from_utf8_lossy(&resp));
    serde_json::from_slice::<Value>(&resp).unwrap()["code"].as_str().unwrap().to_string()
}

fn rejected_total(st: &Value) -> u64 {
    st["stats"]["rejected"].as_object().map(|m| m.values().filter_map(Value::as_u64).sum()).unwrap_or(0)
}

/// Teksty komunikatów, które telefon ma w swoim magazynie (po filtrze zaufania `Node`).
fn stored_announcements(dev: &Dev) -> Vec<String> {
    let mut out = vec![];
    dev.node.store.replay(&mut |e| {
        if let Payload::Announcement(a) = &e.v.payload {
            out.push(a.text.clone());
        }
    });
    out
}

fn stored_obstructions(dev: &Dev) -> usize {
    let mut n = 0;
    dev.node.store.replay(&mut |e| {
        if matches!(&e.v.payload, Payload::Obstruction(_)) {
            n += 1;
        }
    });
    n
}

fn raw_announcements(dev: &Dev) -> Vec<String> {
    dev.received.iter().filter_map(|p| if let Payload::Announcement(a) = p { Some(a.text.clone()) } else { None }).collect()
}

fn raw_obstructions(dev: &Dev) -> usize {
    dev.received.iter().filter(|p| matches!(p, Payload::Obstruction(_))).count()
}

fn beacon(n: i32) -> Payload {
    Payload::Beacon(pb::PositionBeacon { vehicle_id: 6, lat_e5: 5_222_000 + n, lon_e5: 2_101_000, battery_pct: 70 })
}

#[test]
fn prawdziwy_telefon_kierowcy_dostaje_propozycje_komunikaty_i_utrudnienia_takze_po_resecie() {
    let (dir, db) = tmp_db("prawdziwy");
    let srv = Srv::start(&db);
    let a = srv.addr.clone();
    let hq = hq_pub_of(&a);

    // 1. Rejestracja i nadanie roli kierowcy K6 (firma 3): telefon dostaje `KeyGrant`, a jego sygnał jest przyjęty.
    let kp = Keypair::from_seed([77u8; 32]);
    let demo_key = sz_core::Keypair::from_seed(sz_core::demo_seed(SEED, sz_core::Role::Driver, 6));
    assert_ne!(kp.public(), demo_key.public(), "klucz testowy nie może być kluczem demo");
    let code = enroll(&a, &kp, "Telefon K6 (prawdziwy)");
    post_ok(&a, &format!("/api/enrollments/{code}/grant"), "hq", json!({"role": "driver", "subject_id": 6, "name": "K6"}));
    let mut dev = Dev::with_key(kp, [77; 8], hq, "Telefon K6");
    dev.sync(&a);
    assert!(dev.received.iter().any(|p| matches!(p, Payload::KeyGrant(g) if g.pubkey == dev.kp.public().to_vec())), "brak KeyGrant dla telefonu");
    dev.emit(beacon(0));
    dev.sync(&a);
    let st = state(&a);
    assert_eq!(rejected_total(&st), 0, "sygnał prawdziwego telefonu odrzucony: {}", st["stats"]);
    assert!(!vehicle_json(&st, 6)["last_contact_ms"].is_null(), "brak kontaktu z K6: {}", vehicle_json(&st, 6));
    assert!(!vehicle_json(&st, 6)["pos"].is_null());

    // 2. Tylko K6 jest dostępny; zlecenie ręczne, plan, zatwierdzenie, firma 3 akceptuje ofertę.
    for (v, c) in [(1, 1), (2, 1), (3, 2), (4, 2), (5, 3)] {
        post_ok(&a, &format!("/api/vehicles/{v}/availability"), &format!("carrier:{c}"), json!({"available": false}));
    }
    let r = post_ok(&a, "/api/orders", "hq", json!({"to_site": 1, "product": "food", "qty": 2, "deadline_min": 600, "critical": false}));
    let oid = r["order_id"].as_u64().unwrap();
    let key = format!("order:{oid}");
    let (_, item) = wait_plan_item(&a, |k| k == key, 8);
    assert_eq!(item["vehicle_id"], 6, "tylko K6 jest dostępny: {item}");
    post_ok(&a, "/api/plan/approve", "hq", json!({"keys": [key]}));
    let offers = pending_offers(&state(&a));
    assert_eq!(offers.len(), 1);
    assert_eq!(offers[0]["vehicle_id"], 6);
    assert_eq!(offers[0]["carrier_id"], 3);
    post_ok(&a, &format!("/api/offers/{}/answer", offers[0]["id"]), "carrier:3", json!({"accept": true}));
    poll("zlecenie awaiting_driver", 5, || (order_json(&state(&a), oid)["state"] == "awaiting_driver").then_some(()));

    dev.sync(&a);
    let prop = dev
        .proposals()
        .into_iter()
        .find(|p| p.order_id as u64 == oid && p.kind == pb::ProposalKind::Add as i32)
        .unwrap_or_else(|| panic!("prawdziwy telefon nie dostał Proposal(ADD); odebrane: {} ładunków", dev.received.len()));
    assert_eq!(prop.vehicle_id, 6);
    dev.emit(Payload::ProposalAnswer(pb::ProposalAnswer { proposal_id: prop.proposal_id, accept: true }));
    dev.sync(&a);
    poll("confirmed po akceptacji z prawdziwego telefonu", 5, || (order_json(&state(&a), oid)["state"] == "confirmed").then_some(()));
    assert_eq!(vehicle_json(&state(&a), 6)["queue"], json!([oid]));

    // 3. Komunikat i utrudnienie sztabu docierają do telefonu.
    post_ok(&a, "/api/announcements", "hq", json!({"text": "Komunikat 1", "alarm": false}));
    post_ok(&a, "/api/obstructions", "hq", json!({"lat": 52.2297, "lon": 21.0122, "kind": "debris", "passable": false}));
    dev.sync(&a);
    assert!(raw_announcements(&dev).iter().any(|t| t == "Komunikat 1"), "komunikat nie dotarł (surowo): {:?}", raw_announcements(&dev));
    assert!(raw_obstructions(&dev) >= 1, "utrudnienie nie dotarło (surowo)");
    assert!(stored_announcements(&dev).iter().any(|t| t == "Komunikat 1"), "komunikat odrzucony przez telefon (magazyn)");
    assert!(stored_obstructions(&dev) >= 1, "utrudnienie odrzucone przez telefon (magazyn)");

    // 4. Reset demo (symulator robi to co ~90 s), potem nowy komunikat: telefon dostaje go i nadal jest zaufany.
    post_ok(&a, "/api/demo/reset", "hq", Value::Null);
    post_ok(&a, "/api/announcements", "hq", json!({"text": "Komunikat po resecie", "alarm": false}));
    dev.sync(&a);
    assert!(raw_announcements(&dev).iter().any(|t| t == "Komunikat po resecie"), "komunikat po resecie nie dotarł (surowo): {:?}", raw_announcements(&dev));
    assert!(stored_announcements(&dev).iter().any(|t| t == "Komunikat po resecie"), "komunikat po resecie odrzucony przez telefon: {:?}", stored_announcements(&dev));
    dev.emit(beacon(500));
    dev.sync(&a);
    let st = state(&a);
    assert_eq!(rejected_total(&st), 0, "po resecie sygnał telefonu odrzucony: {}", st["stats"]);
    assert_eq!(vehicle_json(&st, 6)["pos"]["lat"].as_f64().map(|l| (l * 1000.0).round()), Some(52_225.0), "nowa pozycja po resecie: {}", vehicle_json(&st, 6));
    assert!(!vehicle_json(&st, 6)["last_contact_ms"].is_null());
    let _ = std::fs::remove_dir_all(&dir);
}
