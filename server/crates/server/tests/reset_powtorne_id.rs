//! Reprodukcja podejrzeń po `POST /api/demo/reset` (testy zapisane tak, by padały, jeśli defekt istnieje):
//! H1: identyfikatory propozycji/zleceń startują od nowa, a zdarzenia prawdziwego telefonu wracają dosłownie,
//!     więc stara odpowiedź/postęp mogą dotyczyć nowego zlecenia;
//! H2: utrudnienie sztabu wystawione ponownie po resecie dostaje TTL spoza trybu demo (7200 s zamiast 600 s);
//! H3: komunikat sztabu wystawiony ponownie po resecie trafia do telefonu, który ma już stary, jako drugie zdarzenie.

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

fn real_driver(a: &str) -> Dev {
    let hq = hq_pub_of(a);
    let kp = Keypair::from_seed([78u8; 32]);
    let code = enroll(a, &kp, "Telefon K6 (prawdziwy)");
    post_ok(a, &format!("/api/enrollments/{code}/grant"), "hq", json!({"role": "driver", "subject_id": 6, "name": "K6"}));
    let mut dev = Dev::with_key(kp, [78; 8], hq, "Telefon K6");
    dev.sync(a);
    dev.emit(Payload::Beacon(pb::PositionBeacon { vehicle_id: 6, lat_e5: 5_222_000, lon_e5: 2_101_000, battery_pct: 70 }));
    dev.sync(a);
    dev
}

/// Tylko K6 (firma 3) dostępny; zlecenie ręczne na placówkę 1, zatwierdzone, firma 3 akceptuje. Zwraca id zlecenia.
fn order_to_awaiting(a: &str) -> u64 {
    for (v, c) in [(1, 1), (2, 1), (3, 2), (4, 2), (5, 3)] {
        post_ok(a, &format!("/api/vehicles/{v}/availability"), &format!("carrier:{c}"), json!({"available": false}));
    }
    let r = post_ok(a, "/api/orders", "hq", json!({"to_site": 1, "product": "food", "qty": 2, "deadline_min": 600, "critical": false}));
    let oid = r["order_id"].as_u64().unwrap();
    let key = format!("order:{oid}");
    let (_, item) = wait_plan_item(a, |k| k == key, 8);
    assert_eq!(item["vehicle_id"], 6, "tylko K6 jest dostępny: {item}");
    post_ok(a, "/api/plan/approve", "hq", json!({"keys": [key]}));
    let offers = pending_offers(&state(a));
    assert_eq!(offers.len(), 1, "oferty: {:?}", offers);
    assert_eq!(offers[0]["vehicle_id"], 6);
    post_ok(a, &format!("/api/offers/{}/answer", offers[0]["id"]), "carrier:3", json!({"accept": true}));
    oid
}

#[test]
fn h1_po_resecie_nowe_zlecenie_nie_dziedziczy_odpowiedzi_ani_postepu_starego() {
    let (dir, db) = tmp_db("powtorne-id");
    let srv = Srv::start(&db);
    let a = srv.addr.clone();
    let mut dev = real_driver(&a);

    let oid1 = order_to_awaiting(&a);
    poll("zlecenie 1 awaiting_driver", 5, || (order_json(&state(&a), oid1)["state"] == "awaiting_driver").then_some(()));
    dev.sync(&a);
    let p1 = dev.proposals().into_iter().find(|p| p.order_id as u64 == oid1 && p.kind == pb::ProposalKind::Add as i32).expect("brak Proposal(ADD) przed resetem");
    dev.emit(Payload::ProposalAnswer(pb::ProposalAnswer { proposal_id: p1.proposal_id, accept: true }));
    dev.sync(&a);
    poll("zlecenie 1 confirmed", 5, || (order_json(&state(&a), oid1)["state"] == "confirmed").then_some(()));
    dev.emit(Payload::OrderProgress(pb::OrderProgress { order_id: oid1 as u32, stage: pb::Stage::PickedUp as i32 }));
    dev.sync(&a);
    dev.emit(Payload::OrderProgress(pb::OrderProgress { order_id: oid1 as u32, stage: pb::Stage::Delivered as i32 }));
    dev.emit(Payload::DeliveryConfirmed(pb::DeliveryConfirmed { order_id: oid1 as u32, qty_received: 2, lasts_min: 60 }));
    dev.sync(&a);
    println!("PRZED RESETEM: order {oid1}, proposal {}; stan = {}", p1.proposal_id, order_json(&state(&a), oid1)["state"]);

    post_ok(&a, "/api/demo/reset", "hq", Value::Null);
    dev.sync(&a);

    let oid2 = order_to_awaiting(&a);
    // Dajemy serwerowi czas na ewentualne (błędne) przetworzenie odziedziczonych zdarzeń telefonu.
    std::thread::sleep(std::time::Duration::from_secs(2));
    dev.sync(&a);
    let st = state(&a);
    let o2 = order_json(&st, oid2);
    let props: Vec<_> = dev.proposals().into_iter().map(|p| (p.proposal_id, p.order_id, p.kind)).collect();
    println!("PO RESECIE: nowe zlecenie {oid2} (stare {oid1}), stan = {}, propozycje telefonu (id, order, kind) = {props:?}", o2["state"]);
    println!("kolejka K6: {}", vehicle_json(&st, 6)["queue"]);
    let p2 = dev.proposals().into_iter().find(|p| p.order_id as u64 == oid2 && p.kind == pb::ProposalKind::Add as i32);
    println!("nowa propozycja: {:?}", p2.as_ref().map(|p| p.proposal_id));
    assert_eq!(o2["state"], "awaiting_driver", "nowe zlecenie przeskoczyło bez udziału kierowcy: {o2}");
    let p2 = p2.expect("telefon nie dostał Proposal(ADD) dla nowego zlecenia");
    assert!(
        p2.proposal_id != p1.proposal_id,
        "nowa propozycja ma to samo id ({}) co odpowiedziana przed resetem: odpowiedź jest niejednoznaczna",
        p2.proposal_id
    );
    let _ = std::fs::remove_dir_all(&dir);
}

#[test]
fn h2_utrudnienie_wystawione_ponownie_po_resecie_ma_ttl_demo() {
    let (dir, db) = tmp_db("powtorne-ttl");
    let srv = Srv::start(&db);
    let a = srv.addr.clone();
    let mut dev = real_driver(&a);
    post_ok(&a, "/api/obstructions", "hq", json!({"lat": 52.2297, "lon": 21.0122, "kind": "debris", "passable": false}));
    dev.sync(&a);
    let ttls = |dev: &Dev| {
        let mut v = vec![];
        dev.node.store.replay(&mut |e| {
            if matches!(&e.v.payload, Payload::Obstruction(_)) {
                v.push((e.v.author, e.v.seq, e.v.ttl_s));
            }
        });
        v
    };
    let before = ttls(&dev);
    println!("utrudnienia przed resetem (author, seq, ttl_s): {before:?}");
    post_ok(&a, "/api/demo/reset", "hq", Value::Null);
    // Świeży telefon (bez historii) widzi to, co serwer faktycznie trzyma po resecie.
    let mut fresh = Dev::with_key(Keypair::from_seed([79u8; 32]), [79; 8], hq_pub_of(&a), "Świeży");
    fresh.sync(&a);
    dev.sync(&a);
    let after_fresh = ttls(&fresh);
    let after = ttls(&dev);
    println!("utrudnienia po resecie, świeży telefon: {after_fresh:?}; telefon ze starym logiem: {after:?}");
    assert!(!after_fresh.is_empty(), "po resecie nie ma utrudnienia sztabu w ogóle");
    for (_, _, ttl) in after_fresh {
        assert_eq!(ttl, 600, "ponownie wystawione utrudnienie ma TTL {ttl} s zamiast demo 600 s");
    }
    let _ = std::fs::remove_dir_all(&dir);
}

#[test]
fn h3_komunikat_wystawiony_ponownie_po_resecie_nie_dubluje_sie_na_telefonie() {
    let (dir, db) = tmp_db("powtorne-komunikat");
    let srv = Srv::start(&db);
    let a = srv.addr.clone();
    let mut dev = real_driver(&a);
    post_ok(&a, "/api/announcements", "hq", json!({"text": "Komunikat dubel", "alarm": false}));
    dev.sync(&a);
    let count = |dev: &Dev| {
        let mut v = vec![];
        dev.node.store.replay(&mut |e| {
            if let Payload::Announcement(an) = &e.v.payload {
                if an.text == "Komunikat dubel" {
                    v.push((e.v.author, e.v.seq));
                }
            }
        });
        v
    };
    let raw = |dev: &Dev| dev.received.iter().filter(|p| matches!(p, Payload::Announcement(an) if an.text == "Komunikat dubel")).count();
    println!("przed resetem: magazyn {:?}, surowo {}", count(&dev), raw(&dev));
    assert_eq!(raw(&dev), 1);
    post_ok(&a, "/api/demo/reset", "hq", Value::Null);
    dev.sync(&a);
    println!("po resecie: magazyn {:?}, surowo {}", count(&dev), raw(&dev));
    assert_eq!(raw(&dev), 1, "serwer wysłał telefonowi drugie zdarzenie z tym samym komunikatem (surowo {})", raw(&dev));
    assert_eq!(count(&dev).len(), 1, "telefon trzyma komunikat podwójnie: {:?}", count(&dev));
    let _ = std::fs::remove_dir_all(&dir);
}
