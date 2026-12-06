//! Telefon z historią innego serwera. Wszystkie serwery demo mają ten sam klucz sztabu (z frazy scenariusza),
//! więc telefon używany wcześniej z innym serwerem przynosi poprawnie podpisane zdarzenia sztabu, których ten
//! serwer nigdy nie wystawił: stare nadania ról, zlecenia, propozycje. Serwer nie może ich przyjąć (wskrzeszają
//! obcy stan), a jego własne nowe nadania muszą do takiego telefonu dotrzeć, choć telefon „ma” już wysokie numery.

mod common;

use common::*;
use serde_json::{json, Value};
use sz_core::pb;
use sz_core::{demo_seed, Keypair, Payload, Role};

fn enroll(addr: &str, kp: &Keypair, label: &str) -> String {
    let body = json!({"pubkey": hex::encode(kp.public()), "label": label}).to_string();
    let (code, resp) = http(addr, "POST", "/v1/enroll", None, "application/json", body.as_bytes());
    assert_eq!(code, 200, "{}", String::from_utf8_lossy(&resp));
    serde_json::from_slice::<Value>(&resp).unwrap()["code"].as_str().unwrap().to_string()
}

fn has_grant(dev: &Dev) -> bool {
    let mut found = false;
    let me = dev.kp.public().to_vec();
    dev.node.store.replay(&mut |e| {
        if let Payload::KeyGrant(g) = &e.v.payload {
            if g.pubkey == me && g.role == pb::Role::Driver as i32 && g.subject_id == 6 {
                found = true;
            }
        }
    });
    found
}

/// Wkłada do telefonu „obcą” historię sztabu: nadanie tej samej osobie innej roli i zlecenie, z wysokimi numerami.
fn plant_foreign_history(dev: &mut Dev) {
    let hq = Keypair::from_seed(demo_seed(SEED, Role::Hq, 0));
    dev.node.seq_base = 5000;
    let me = dev.kp.public().to_vec();
    dev.node.emit(&hq, Payload::KeyGrant(pb::KeyGrant { pubkey: me, role: pb::Role::Facility as i32, subject_id: 1, name: "stara rola".into() }), now_ms());
    dev.node.emit(
        &hq,
        Payload::Order(pb::OrderSet {
            order_id: 777,
            version: 1,
            product: pb::Product::Water as i32,
            qty: 3,
            to_site: 1,
            from_site: 10,
            deadline_s: now_ms() / 1000 + 3600,
            ..Default::default()
        }),
        now_ms(),
    );
    dev.node.seq_base = 0;
}

#[test]
fn obce_zdarzenia_sztabu_z_telefonu_nie_wchodza_do_stanu_a_nowe_nadanie_dociera() {
    let (dir, db) = tmp_db("obca-historia");
    let srv = Srv::start(&db);
    let a = srv.addr.clone();
    let hq = hq_pub_of(&a);
    let before = normalized_bez_feed(state(&a));

    // Wariant „nadanie przed pierwszym kontaktem”: sztab nadaje rolę, zanim telefon wyśle obcą historię.
    let kp = Keypair::from_seed([91u8; 32]);
    let code = enroll(&a, &kp, "Telefon z obcą historią");
    post_ok(&a, &format!("/api/enrollments/{code}/grant"), "hq", json!({"role": "driver", "subject_id": 6, "name": "K6"}));
    let mut dev = Dev::with_key(kp, [91; 8], hq, "Telefon z obcą historią");
    plant_foreign_history(&mut dev);

    dev.sync(&a);
    dev.sync(&a);

    let st = state(&a);
    assert!(arr(&st, "orders").iter().all(|o| o["id"] != 777), "obce zlecenie 777 weszło do stanu serwera: {}", st["orders"]);
    assert!(has_grant(&dev), "telefon z obcą historią nie dostał nadania roli kierowcy K6");
    assert!(feed_texts(&st).iter().any(|t| t.contains("dane z innego serwera")), "brak ostrzeżenia w kanale zdarzeń: {:?}", feed_texts(&st));

    // Telefon działa w nadanej roli: jego sygnał pozycji jest przyjęty.
    dev.emit(Payload::Beacon(pb::PositionBeacon { vehicle_id: 6, lat_e5: 5_222_000, lon_e5: 2_101_000, battery_pct: 70 }));
    dev.sync(&a);
    let st = state(&a);
    assert!(!vehicle_json(&st, 6)["last_contact_ms"].is_null(), "sygnał telefonu nie został przyjęty: {}", st["stats"]);

    // Poza nadaniem i pozycją stan serwera się nie zmienił (nic z obcej historii nie zostało).
    let mut after = normalized_bez_feed(state(&a));
    let mut b = before;
    for s in [&mut after, &mut b] {
        s["vehicles"] = Value::Null;
        s["devices"] = Value::Null;
        s["plan"] = Value::Null;
        s["stats"] = Value::Null;
    }
    assert_eq!(after["orders"], b["orders"]);
    assert_eq!(after["needs"], b["needs"]);
    assert_eq!(after["sites"], b["sites"]);

    // Nowe zdarzenie sztabu po tym wszystkim też dociera (numer ponad to, co telefon „ma”).
    post_ok(&a, "/api/announcements", "hq", json!({"text": "Po obcej historii", "alarm": false}));
    dev.sync(&a);
    assert!(dev.received.iter().any(|p| matches!(p, Payload::Announcement(x) if x.text == "Po obcej historii")));
    let _ = std::fs::remove_dir_all(&dir);
}
