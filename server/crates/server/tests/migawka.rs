//! Migawka i przywracanie całego stanu serwera (`GET /api/demo/snapshot`, `POST /api/demo/restore`):
//! po testach serwer wraca do dokładnie tego stanu, który miał przy zapisie, a telefony zachowują role.
//! „Ten sam stan” znaczy to samo co w `sz-sim check-state`: `/api/state` bez pól zmiennych z założenia.

mod common;

use common::*;
use prost::Message;
use serde_json::{json, Value};
use sz_core::pb;
use sz_core::{Keypair, Payload, Role};
use sz_sync::Have;

const FLAGA: [&str; 2] = ["--real-drivers-only", "true"];

fn enroll(addr: &str, kp: &Keypair, label: &str) -> String {
    let body = json!({"pubkey": hex::encode(kp.public()), "label": label}).to_string();
    let (code, resp) = http(addr, "POST", "/v1/enroll", None, "application/json", body.as_bytes());
    assert_eq!(code, 200, "{}", String::from_utf8_lossy(&resp));
    serde_json::from_slice::<Value>(&resp).unwrap()["code"].as_str().unwrap().to_string()
}

fn beacon(n: i32) -> Payload {
    Payload::Beacon(pb::PositionBeacon { vehicle_id: 6, lat_e5: 5_222_000 + n, lon_e5: 2_101_000, battery_pct: 70 })
}

/// Usuwa ze stanu to samo, co `sz_sim::checkstate::ignore_list(false, [])` (rev, now_ms, plan, feed, devices,
/// prognozy: serie i czas wyczerpania, liczniki bajtów i odrzuceń) oraz pola zależne od podpowiedzi planu.
fn sim_norm(mut st: Value) -> Value {
    let o = st.as_object_mut().unwrap();
    for k in ["rev", "now_ms", "plan", "feed", "devices"] {
        o.remove(k);
    }
    if let Some(f) = o.get_mut("forecasts").and_then(Value::as_array_mut) {
        for x in f {
            let m = x.as_object_mut().unwrap();
            m.remove("series");
            m.remove("depletes_at_ms");
        }
    }
    if let Some(s) = o.get_mut("stats").and_then(Value::as_object_mut) {
        for k in ["bytes_in", "bytes_out", "raw_bytes", "rejected"] {
            s.remove(k);
        }
    }
    // Podpowiedź planu (`why`, `eta_ms`, trasa) nie jest zapisywana w dzienniku (spec 05 §6).
    for ord in o["orders"].as_array_mut().unwrap() {
        let m = ord.as_object_mut().unwrap();
        m.remove("eta_ms");
        m.remove("why");
    }
    for of in o["offers"].as_array_mut().unwrap() {
        of.as_object_mut().unwrap().remove("why");
    }
    for v in o["vehicles"].as_array_mut().unwrap() {
        v.as_object_mut().unwrap().remove("route");
    }
    st
}

/// Stan po ustaniu przeliczeń: kilka kolejnych identycznych odczytów.
fn settled(addr: &str) -> Value {
    let mut last = sim_norm(state(addr));
    let mut same = 0;
    for _ in 0..60 {
        std::thread::sleep(std::time::Duration::from_millis(300));
        let now = sim_norm(state(addr));
        if now == last {
            same += 1;
            if same >= 3 {
                return now;
            }
        } else {
            same = 0;
            last = now;
        }
    }
    panic!("stan serwera nie ustalił się");
}

fn snapshot(addr: &str) -> Value {
    let (st, doc) = json_req(addr, "GET", "/api/demo/snapshot", "hq", Value::Null);
    assert_eq!(st, 200, "{doc}");
    doc
}

fn restore(addr: &str, doc: &Value) -> (u16, Value) {
    json_req(addr, "POST", "/api/demo/restore", "hq", doc.clone())
}

fn server_have(addr: &str) -> Have {
    let req = pb::SyncRequest {
        hello: Some(pb::Hello { proto: 1, device: vec![0xAB; 8], label: "sonda".into(), dict: sz_sync::DICT_VERSION, ..Default::default() }),
        ..Default::default()
    };
    let (code, body) = http(addr, "POST", "/v1/sync", None, "application/x-protobuf", &req.encode_to_vec());
    assert_eq!(code, 200);
    let resp = pb::SyncResponse::decode(body.as_slice()).unwrap();
    Have::from_proto(&resp.have.expect("serwer powinien dołączyć swoje have"))
}

fn max_seq(h: &Have, author: &[u8; 8]) -> u64 {
    h.0.get(author).and_then(|r| r.max()).unwrap_or(0)
}

fn announcements(dev: &Dev) -> Vec<String> {
    dev.received.iter().filter_map(|p| if let Payload::Announcement(a) = p { Some(a.text.clone()) } else { None }).collect()
}

fn rejected_total(st: &Value) -> u64 {
    st["stats"]["rejected"].as_object().map(|m| m.values().filter_map(Value::as_u64).sum()).unwrap_or(0)
}

/// Telefon kierowcy K6 (prawdziwy klucz) z nadaną rolą i jedna oczekująca prośba innego telefonu.
struct Zestaw {
    drv: Dev,
    pending_code: String,
}

fn przygotuj(addr: &str, hq: [u8; 32]) -> Zestaw {
    let kp = Keypair::from_seed([93u8; 32]);
    let code = enroll(addr, &kp, "Telefon K6");
    post_ok(addr, &format!("/api/enrollments/{code}/grant"), "hq", json!({"role": "driver", "subject_id": 6, "name": "K6"}));
    let mut drv = Dev::with_key(kp, [93; 8], hq, "Telefon K6");
    drv.sync(addr);
    drv.emit(beacon(0));
    drv.sync(addr);
    let pending_code = enroll(addr, &Keypair::from_seed([94u8; 32]), "Telefon bez roli");
    post_ok(addr, "/api/announcements", "hq", json!({"text": "Komunikat sprzed migawki", "alarm": false}));
    post_ok(addr, "/api/stock", "hq", json!({"site_id": 10, "product": "water", "qty": 500}));
    Zestaw { drv, pending_code }
}

/// Okres testów: komunikat, utrudnienie, zmiana stanu magazynu, potrzeba, zatwierdzenie, akceptacja,
/// odpowiedź kierowcy i odbiór towaru. Zwraca numer zlecenia z okresu testów.
fn testuj(addr: &str, hq: [u8; 32], z: &mut Zestaw) -> u64 {
    post_ok(addr, "/api/announcements", "hq", json!({"text": "Komunikat z testów", "alarm": true}));
    post_ok(addr, "/api/obstructions", "hq", json!({"lat": 52.2297, "lon": 21.0122, "kind": "debris", "passable": false}));
    post_ok(addr, "/api/stock", "hq", json!({"site_id": 10, "product": "water", "qty": 123}));
    z.drv.emit(beacon(700));
    z.drv.sync(addr);
    let (_fac, key) = critical_water_need(addr, hq);
    post_ok(addr, "/api/plan/approve", "hq", json!({"keys": [key]}));
    let offers = pending_offers(&state(addr));
    assert_eq!(offers.len(), 1, "{offers:?}");
    let oid = offers[0]["order_id"].as_u64().unwrap();
    let carrier = offers[0]["carrier_id"].as_u64().unwrap();
    post_ok(addr, &format!("/api/offers/{}/answer", offers[0]["id"]), &format!("carrier:{carrier}"), json!({"accept": true}));
    poll("zlecenie czeka na kierowcę", 5, || (order_json(&state(addr), oid)["state"] == "awaiting_driver").then_some(()));
    z.drv.sync(addr);
    let prop = z.drv.proposals().into_iter().find(|p| p.order_id as u64 == oid).expect("propozycja dla telefonu kierowcy");
    z.drv.emit(Payload::ProposalAnswer(pb::ProposalAnswer { proposal_id: prop.proposal_id, accept: true }));
    z.drv.sync(addr);
    poll("confirmed", 5, || (order_json(&state(addr), oid)["state"] == "confirmed").then_some(()));
    z.drv.emit(Payload::OrderProgress(pb::OrderProgress { order_id: oid as u32, stage: pb::Stage::PickedUp as i32 }));
    z.drv.sync(addr);
    poll("picked_up", 5, || (order_json(&state(addr), oid)["state"] == "picked_up").then_some(()));
    oid
}

#[test]
fn przywrocenie_wraca_do_stanu_migawki_i_nic_z_testow_nie_wraca() {
    let (dir, db) = tmp_db("migawka-pelna");
    let srv = Srv::start_with(&db, &FLAGA);
    let a = srv.addr.clone();
    let hq = hq_pub_of(&a);
    let mut z = przygotuj(&a, hq);
    let st0 = settled(&a);
    let doc = snapshot(&a);
    assert_eq!(doc["format"], "sztafeta-snapshot");
    assert_eq!(doc["version"], 1);
    assert_eq!(doc["summary"]["real_devices"], 1, "{}", doc["summary"]);
    assert_eq!(doc["enrollments"].as_array().unwrap().len(), 1);
    let drv_author = z.drv.kp.author_id();
    let seq_at_snapshot = max_seq(&server_have(&a), &drv_author);

    let oid = testuj(&a, hq, &mut z);
    let seq_after_tests = max_seq(&server_have(&a), &drv_author);
    assert!(seq_after_tests > seq_at_snapshot);
    assert_ne!(settled(&a), st0, "testy powinny zmienić stan");

    let (code, r) = restore(&a, &doc);
    assert_eq!(code, 200, "{r}");
    assert_eq!(r["ok"], true);
    assert_eq!(r["events"], doc["summary"]["events"]);
    assert_eq!(settled(&a), st0, "po przywróceniu stan musi być identyczny ze stanem migawki");
    assert_eq!(arr(&state(&a), "enrollments")[0]["code"], z.pending_code.as_str());

    // Granice numeracji: nic z okresu testów nie może wrócić ani kolidować (autor prawdziwy i sztab).
    let have = server_have(&a);
    assert!(max_seq(&have, &drv_author) >= seq_after_tests, "granica telefonu kierowcy poniżej numerów z testów");
    // Stare zdarzenia z okresu testów, które telefon nadal ma, są po cichu ignorowane.
    z.drv.sync(&a);
    assert_eq!(settled(&a), st0, "stare zdarzenia telefonu zmieniły stan");
    assert_eq!(rejected_total(&state(&a)), 0, "ignorowanie starych zdarzeń ma być ciche (po przywróceniu liczniki są zerowane)");
    assert_eq!(order_json(&state(&a), oid), Value::Null, "zlecenie z testów nie może wrócić");

    // Nowe zlecenie dostaje numer powyżej wszystkich z okresu testów, a nowy komunikat sztabu dociera do telefonu.
    post_ok(&a, "/api/announcements", "hq", json!({"text": "Po przywróceniu", "alarm": false}));
    z.drv.sync(&a);
    assert!(announcements(&z.drv).iter().any(|t| t == "Po przywróceniu"), "nowy komunikat nie dotarł do telefonu");
    let r = post_ok(&a, "/api/orders", "hq", json!({"to_site": 1, "product": "food", "qty": 2, "deadline_min": 600, "critical": false}));
    assert!(r["order_id"].as_u64().unwrap() > oid, "nowy numer zlecenia {} nie jest wyższy niż {oid}", r["order_id"]);

    // Świeży telefon po przywróceniu dostaje zdarzenia z czasów migawki, ale nie komunikat z testów.
    let mut fresh = Dev::new(Role::Facility, 1, hq, "Świeży telefon");
    fresh.sync(&a);
    let texts = announcements(&fresh);
    assert!(texts.iter().any(|t| t == "Komunikat sprzed migawki"), "brak komunikatu z czasów migawki: {texts:?}");
    assert!(!texts.iter().any(|t| t == "Komunikat z testów"), "komunikat z testów wrócił: {texts:?}");
    assert!(
        fresh.received.iter().any(|p| matches!(p, Payload::KeyGrant(g) if g.pubkey == z.drv.kp.public().to_vec())),
        "świeży telefon nie dostał nadania roli kierowcy"
    );
    let _ = std::fs::remove_dir_all(&dir);
}

#[test]
fn uszkodzona_migawka_jest_odrzucona_a_stan_nietkniety() {
    let (dir, db) = tmp_db("migawka-zla");
    let srv = Srv::start_with(&db, &FLAGA);
    let a = srv.addr.clone();
    let hq = hq_pub_of(&a);
    let z = przygotuj(&a, hq);
    let doc = snapshot(&a);
    let _ = &z;
    post_ok(&a, "/api/announcements", "hq", json!({"text": "Komunikat z testów", "alarm": false}));
    let st1 = settled(&a);

    // Zmieniony jeden znak w środku zdarzenia sztabu.
    let mut bad = doc.clone();
    let idx = bad["events"].as_array().unwrap().len() / 2;
    let s = bad["events"][idx]["event_b64"].as_str().unwrap().to_string();
    let mid = s.len() / 2;
    let c = s.as_bytes()[mid] as char;
    let repl = if c == 'A' { 'B' } else { 'A' };
    let mut t = s.clone();
    t.replace_range(mid..mid + 1, &repl.to_string());
    bad["events"][idx]["event_b64"] = Value::String(t);
    let (code, r) = restore(&a, &bad);
    assert_eq!(code, 400, "{r}");
    assert!(r["message"].as_str().unwrap_or("").contains("Zdarzenie nr"), "{r}");
    assert_eq!(settled(&a), st1, "stan zmienił się mimo odrzucenia migawki");

    for (name, mutate) in [
        ("format", Box::new(|d: &mut Value| d["format"] = json!("inny")) as Box<dyn Fn(&mut Value)>),
        ("wersja", Box::new(|d: &mut Value| d["version"] = json!(2))),
        ("scenariusz", Box::new(|d: &mut Value| d["scenario"] = json!("inne miasto"))),
        ("base64", Box::new(|d: &mut Value| d["events"][0]["event_b64"] = json!("to nie jest base64!!"))),
        ("brak zdarzeń", Box::new(|d: &mut Value| d["events"] = json!("x"))),
    ] {
        let mut d = doc.clone();
        mutate(&mut d);
        let (code, r) = restore(&a, &d);
        assert_eq!(code, 400, "{name}: {r}");
        assert!(r["message"].as_str().is_some_and(|m| !m.is_empty()), "{name}: {r}");
    }
    assert_eq!(settled(&a), st1, "stan zmienił się mimo odrzuconych migawek");

    // Tylko sztab.
    let (code, _) = json_req(&a, "GET", "/api/demo/snapshot", "carrier:1", Value::Null);
    assert_eq!(code, 403);
    let (code, _) = json_req(&a, "POST", "/api/demo/restore", "carrier:1", doc.clone());
    assert_eq!(code, 403);
    let _ = std::fs::remove_dir_all(&dir);
}

#[test]
fn przywrocony_stan_przezywa_restart_serwera() {
    let (dir, db) = tmp_db("migawka-restart");
    let srv = Srv::start_with(&db, &FLAGA);
    let a = srv.addr.clone();
    let hq = hq_pub_of(&a);
    let mut z = przygotuj(&a, hq);
    let st0 = settled(&a);
    let doc = snapshot(&a);
    testuj(&a, hq, &mut z);
    let (code, r) = restore(&a, &doc);
    assert_eq!(code, 200, "{r}");
    assert_eq!(settled(&a), st0);
    srv.stop();

    let srv = Srv::start_with(&db, &FLAGA);
    assert_eq!(settled(&srv.addr), st0, "po restarcie stan różni się od migawki");
    // Numeracja po restarcie nadal wyższa niż wszystko z testów.
    let have = server_have(&srv.addr);
    assert!(max_seq(&have, &z.drv.kp.author_id()) >= z.drv.node.store.next_seq(z.drv.kp.author_id()) - 1);
    let _ = std::fs::remove_dir_all(&dir);
}
