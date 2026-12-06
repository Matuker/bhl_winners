//! Flaga `--real-drivers-only`: zlecenia trafiają wyłącznie do pojazdów, którym sztab nadał kierowcę
//! z prawdziwym telefonem (klucz spoza kluczy demo). Bez flagi zachowanie jest dotychczasowe.

mod common;

use common::*;
use serde_json::{json, Value};
use sz_core::pb;
use sz_core::{Keypair, Role};

const FLAGA: [&str; 2] = ["--real-drivers-only", "true"];

fn enroll(addr: &str, kp: &Keypair, label: &str) -> String {
    let body = json!({"pubkey": hex::encode(kp.public()), "label": label}).to_string();
    let (code, resp) = http(addr, "POST", "/v1/enroll", None, "application/json", body.as_bytes());
    assert_eq!(code, 200, "{}", String::from_utf8_lossy(&resp));
    serde_json::from_slice::<Value>(&resp).unwrap()["code"].as_str().unwrap().to_string()
}

/// Prawdziwy telefon kierowcy pojazdu `vehicle` z nadaną rolą, już zsynchronizowany.
fn real_driver(addr: &str, hq: [u8; 32], seed: u8, vehicle: u32) -> Dev {
    let kp = Keypair::from_seed([seed; 32]);
    let code = enroll(addr, &kp, &format!("Telefon K{vehicle}"));
    post_ok(addr, &format!("/api/enrollments/{code}/grant"), "hq", json!({"role": "driver", "subject_id": vehicle, "name": format!("K{vehicle}")}));
    let mut dev = Dev::with_key(kp, [seed; 8], hq, "Telefon kierowcy");
    dev.sync(addr);
    dev
}

/// Placówka 1 zgłasza krytyczną potrzebę wody; zwraca telefon placówki.
fn need(addr: &str, hq: [u8; 32]) -> Dev {
    let mut fac = Dev::new(Role::Facility, 1, hq, "Telefon placówki 1");
    fac.sync(addr);
    report_need(&mut fac, addr, 1, pb::Product::Water, 6, 90, true);
    fac
}

fn unassigned_reasons(st: &Value) -> Vec<String> {
    st["plan"]["unassigned"].as_array().map(|a| a.iter().filter_map(|u| u["reason"].as_str().map(str::to_string)).collect()).unwrap_or_default()
}

fn wait_unassigned(addr: &str) -> Vec<String> {
    poll("potrzeba bez przydziału w planie", 10, || {
        let st = state(addr);
        let r = unassigned_reasons(&st);
        (!r.is_empty()).then_some(r)
    })
}

#[test]
fn bez_prawdziwego_kierowcy_nikt_nie_dostaje_zlecenia() {
    let (dir, db) = tmp_db("rdo-brak");
    let srv = Srv::start_with(&db, &FLAGA);
    let a = srv.addr.clone();
    let hq = hq_pub_of(&a);
    let _fac = need(&a, hq);
    let reasons = wait_unassigned(&a);
    assert!(reasons.iter().any(|r| r.contains("kierowc")), "powód nie mówi o kierowcy: {reasons:?}");
    let st = state(&a);
    assert!(st["plan"]["items"].as_array().unwrap().is_empty(), "plan nie powinien mieć przydziałów: {}", st["plan"]["items"]);

    // Zatwierdzenie niczego nie tworzy, a ręczne „Zleć przewóz” jest odmówione z jasnym powodem.
    let (code, body) = json_req(&a, "POST", "/api/plan/approve", "hq", json!({"all": true}));
    assert!(code == 409 || body["approved"].as_array().is_none_or(|v| v.is_empty()), "{code}: {body}");
    let (code, body) = json_req(&a, "POST", "/api/orders", "hq", json!({"to_site": 1, "product": "food", "qty": 2, "deadline_min": 600, "critical": false}));
    assert_eq!(code, 409, "{body}");
    assert!(body["message"].as_str().unwrap_or("").contains("kierowc"), "{body}");
    let st = state(&a);
    assert!(arr(&st, "offers").is_empty(), "nie powinno być ofert");
    assert!(arr(&st, "orders").is_empty(), "nie powinno być zleceń");
    let _ = std::fs::remove_dir_all(&dir);
}

#[test]
fn prawdziwy_kierowca_dostaje_zlecenie_a_inne_pojazdy_nie() {
    let (dir, db) = tmp_db("rdo-real");
    let srv = Srv::start_with(&db, &FLAGA);
    let a = srv.addr.clone();
    let hq = hq_pub_of(&a);
    let mut dev = real_driver(&a, hq, 91, 6);
    let _fac = need(&a, hq);
    let (_, item) = wait_plan_item(&a, |k| k.starts_with("need:"), 10);
    assert_eq!(item["vehicle_id"], 6, "tylko K6 ma prawdziwego kierowcę: {item}");
    let key = item["key"].as_str().unwrap().to_string();
    post_ok(&a, "/api/plan/approve", "hq", json!({"keys": [key]}));
    let offers = pending_offers(&state(&a));
    assert_eq!(offers.len(), 1);
    assert_eq!(offers[0]["vehicle_id"], 6);
    let carrier = offers[0]["carrier_id"].as_u64().unwrap();
    let oid = offers[0]["order_id"].as_u64().unwrap();
    post_ok(&a, &format!("/api/offers/{}/answer", offers[0]["id"]), &format!("carrier:{carrier}"), json!({"accept": true}));
    poll("zlecenie czeka na kierowcę", 5, || (order_json(&state(&a), oid)["state"] == "awaiting_driver").then_some(()));
    dev.sync(&a);
    let prop = dev
        .proposals()
        .into_iter()
        .find(|p| p.order_id as u64 == oid && p.kind == pb::ProposalKind::Add as i32)
        .expect("prawdziwy telefon nie dostał Proposal(ADD)");
    assert_eq!(prop.vehicle_id, 6);
    // Żaden inny pojazd nie ma propozycji ani zlecenia w kolejce.
    let st = state(&a);
    for v in arr(&st, "vehicles") {
        if v["id"] != 6 {
            assert!(v["queue"].as_array().is_none_or(|q| q.is_empty()), "pojazd {} ma kolejkę: {v}", v["id"]);
        }
    }
    assert_eq!(order_json(&st, oid)["vehicle_id"], 6);
    let _ = std::fs::remove_dir_all(&dir);
}

#[test]
fn uniewaznienie_klucza_kierowcy_odbiera_pojazdowi_uprawnienie() {
    let (dir, db) = tmp_db("rdo-revoke");
    let srv = Srv::start_with(&db, &FLAGA);
    let a = srv.addr.clone();
    let hq = hq_pub_of(&a);
    let dev = real_driver(&a, hq, 92, 6);
    let _fac = need(&a, hq);
    let (_, item) = wait_plan_item(&a, |k| k.starts_with("need:"), 10);
    assert_eq!(item["vehicle_id"], 6);
    post_ok(&a, "/api/keys/revoke", "hq", json!({"author": hex::encode(dev.kp.author_id())}));
    post_ok(&a, "/api/plan/recompute", "hq", Value::Null);
    poll("plan bez przydziału po unieważnieniu", 10, || {
        let st = state(&a);
        let empty = st["plan"]["items"].as_array().is_some_and(|i| i.is_empty());
        (empty && unassigned_reasons(&st).iter().any(|r| r.contains("kierowc"))).then_some(())
    });
    let _ = std::fs::remove_dir_all(&dir);
}

#[test]
fn bez_flagi_zachowanie_bez_zmian() {
    let (dir, db) = tmp_db("rdo-off");
    let srv = Srv::start(&db);
    let a = srv.addr.clone();
    let hq = hq_pub_of(&a);
    let (_fac, key) = critical_water_need(&a, hq);
    post_ok(&a, "/api/plan/approve", "hq", json!({"keys": [key]}));
    assert_eq!(pending_offers(&state(&a)).len(), 1, "bez flagi kierowcy demo dostają zlecenia");
    let _ = std::fs::remove_dir_all(&dir);
}

