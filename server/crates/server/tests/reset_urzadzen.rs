//! `POST /api/demo/reset` a urządzenia prawdziwe (klucz inny niż sztabu i demo): prośby o rolę, nadane role
//! i własne zdarzenia przeżywają reset, a numeracja sztabu i kluczy demo nie wraca do 1 (granice numeracji,
//! spec 03 §8). Bez tego telefon po resecie traciłby rolę, a nowe zdarzenia sztabu miałyby numery, które
//! telefon już ma ze starego dziennika, i nigdy by do niego nie dotarły.

mod common;

use common::*;
use prost::Message;
use serde_json::{json, Value};
use sz_core::pb;
use sz_core::{author_of, Keypair, Payload, Role};
use sz_sync::Have;

fn enroll(addr: &str, kp: &Keypair, label: &str) -> String {
    let body = json!({"pubkey": hex::encode(kp.public()), "label": label}).to_string();
    let (code, resp) = http(addr, "POST", "/v1/enroll", None, "application/json", body.as_bytes());
    assert_eq!(code, 200, "{}", String::from_utf8_lossy(&resp));
    serde_json::from_slice::<Value>(&resp).unwrap()["code"].as_str().unwrap().to_string()
}

fn beacon(vehicle: u32) -> Payload {
    Payload::Beacon(pb::PositionBeacon { vehicle_id: vehicle, lat_e5: 5_222_000, lon_e5: 2_101_000, battery_pct: 70 })
}

fn rejected(st: &Value, k: &str) -> u64 {
    st["stats"]["rejected"][k].as_u64().unwrap_or(0)
}

/// `Have` serwera: żądanie bez stanu klienta (`known_peer_hash` puste), więc serwer dołącza swoje `have`.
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

fn grants_for(dev: &Dev) -> usize {
    dev.received.iter().filter(|p| matches!(p, Payload::KeyGrant(g) if g.pubkey == dev.kp.public().to_vec())).count()
}

/// Oczekująca prośba o rolę przeżywa reset (ten sam kod i nazwa) i da się ją nadać po resecie.
#[test]
fn oczekujaca_prosba_o_role_przezywa_reset() {
    let (dir, db) = tmp_db("reset-prosba");
    let srv = Srv::start(&db);
    let a = srv.addr.clone();
    let kp = Keypair::from_seed([21u8; 32]);
    let code = enroll(&a, &kp, "Telefon z demo");
    post_ok(&a, "/api/demo/reset", "hq", Value::Null);
    let st = state(&a);
    let reqs = arr(&st, "enrollments");
    assert_eq!(reqs.len(), 1, "{reqs:?}");
    assert_eq!(reqs[0]["code"], code.as_str());
    assert_eq!(reqs[0]["label"], "Telefon z demo");
    assert_eq!(reqs[0]["author"], hex::encode(kp.author_id()));
    // Operator nadaje rolę już po resecie.
    let r = post_ok(&a, &format!("/api/enrollments/{code}/grant"), "hq", json!({"role": "driver", "subject_id": 6, "name": "K6"}));
    assert_eq!(r["author"], hex::encode(kp.author_id()));
    assert!(arr(&state(&a), "enrollments").is_empty());
    let _ = std::fs::remove_dir_all(&dir);
}

/// Urządzenie z nadaną rolą po resecie nadal ją ma, jego zdarzenia są w stanie, dostaje nowe `KeyGrant`
/// i może dalej pisać (jego numeracja jest ciągła).
#[test]
fn nadana_rola_i_wlasne_zdarzenia_przezywaja_reset() {
    let (dir, db) = tmp_db("reset-rola");
    let srv = Srv::start(&db);
    let a = srv.addr.clone();
    let hq = hq_pub_of(&a);
    let kp = Keypair::from_seed([22u8; 32]);
    let code = enroll(&a, &kp, "Zapasowy kierowca");
    post_ok(&a, &format!("/api/enrollments/{code}/grant"), "hq", json!({"role": "driver", "subject_id": 6, "name": "K6 zapasowy"}));
    let mut dev = Dev::with_key(kp, [22; 8], hq, "Telefon K6");
    dev.emit(beacon(6));
    dev.sync(&a);
    assert!(!vehicle_json(&state(&a), 6)["pos"].is_null());
    assert_eq!(grants_for(&dev), 1);

    post_ok(&a, "/api/demo/reset", "hq", Value::Null);
    let st = state(&a);
    assert!(!vehicle_json(&st, 6)["pos"].is_null(), "zdarzenie prawdziwego urządzenia musi przeżyć reset");
    assert!(arr(&st, "enrollments").is_empty());

    // Telefon dalej pisze (seq 2) i nie jest odrzucany jako nieznany autor.
    dev.emit(Payload::Beacon(pb::PositionBeacon { vehicle_id: 6, lat_e5: 5_223_000, lon_e5: 2_102_000, battery_pct: 60 }));
    dev.sync(&a);
    let st = state(&a);
    assert_eq!(rejected(&st, "unknown_author"), 0, "{}", st["stats"]);
    assert_eq!(rejected(&st, "unauthorized"), 0, "{}", st["stats"]);
    assert_eq!(vehicle_json(&st, 6)["pos"]["lat"].as_f64().map(|l| (l * 1000.0).round()), Some(52_230.0), "nowa pozycja weszła do stanu");
    assert_eq!(grants_for(&dev), 2, "sztab nadał rolę od nowa i telefon dostał nowe KeyGrant");
    // Zdarzenia telefonu zostały w dzienniku dosłownie: serwer ma oba numery autora.
    let h = server_have(&a);
    assert!(h.contains(&dev.kp.author_id(), 1) && h.contains(&dev.kp.author_id(), 2));
    let _ = std::fs::remove_dir_all(&dir);
}

/// Unieważnienie klucza prawdziwego urządzenia też przeżywa reset.
#[test]
fn uniewazniony_klucz_prawdziwego_urzadzenia_zostaje_uniewazniony() {
    let (dir, db) = tmp_db("reset-revoke");
    let srv = Srv::start(&db);
    let a = srv.addr.clone();
    let hq = hq_pub_of(&a);
    let kp = Keypair::from_seed([23u8; 32]);
    let code = enroll(&a, &kp, "Do unieważnienia");
    post_ok(&a, &format!("/api/enrollments/{code}/grant"), "hq", json!({"role": "driver", "subject_id": 6, "name": "K6"}));
    let mut dev = Dev::with_key(kp, [23; 8], hq, "Telefon K6");
    dev.emit(beacon(6));
    dev.sync(&a);
    post_ok(&a, "/api/keys/revoke", "hq", json!({"author": hex::encode(dev.kp.author_id())}));
    post_ok(&a, "/api/demo/reset", "hq", Value::Null);
    dev.emit(beacon(6));
    dev.sync(&a);
    let st = state(&a);
    assert_eq!(rejected(&st, "revoked"), 1, "{}", st["stats"]);
    let _ = std::fs::remove_dir_all(&dir);
}

/// Główny przypadek: telefon ma stare zdarzenia sztabu `(hq, 1..N)`. Po resecie nowe zdarzenie sztabu ma numer
/// powyżej `N` (także po restarcie serwera) i telefon je dostaje; `Have` serwera obejmuje `1..=N`.
#[test]
fn zdarzenie_sztabu_po_resecie_ma_numer_nad_stara_granica_i_dociera_do_telefonu() {
    let (dir, db) = tmp_db("reset-seq");
    let srv = Srv::start(&db);
    let a = srv.addr.clone();
    let hq = hq_pub_of(&a);
    let hq_author = author_of(&hq);
    post_ok(&a, "/api/announcements", "hq", json!({"text": "przed resetem", "alarm": false}));
    let mut phone = Dev::new(Role::Facility, 1, hq, "Telefon placówki");
    phone.sync(&a);
    let old_max = max_seq(&server_have(&a), &hq_author);
    assert!(old_max > 1);
    assert!(phone.node.store.have().contains(&hq_author, old_max - 1) || phone.node.store.have().contains(&hq_author, 1));

    post_ok(&a, "/api/demo/reset", "hq", Value::Null);
    let h = server_have(&a);
    let pairs = h.0[&hq_author].to_pairs();
    assert_eq!(pairs[0].0, 1, "Have serwera zaczyna się od 1: {pairs:?}");
    assert!(pairs[0].1 >= old_max, "Have serwera obejmuje 1..={old_max}: {pairs:?}");
    assert!(h.contains(&hq_author, old_max) && h.contains(&hq_author, 1));

    post_ok(&a, "/api/announcements", "hq", json!({"text": "po resecie", "alarm": false}));
    phone.sync(&a);
    let mut got = vec![];
    phone.node.store.replay(&mut |e| {
        if let Payload::Announcement(an) = &e.v.payload {
            got.push((an.text.clone(), e.v.seq));
        }
    });
    let after = got.iter().find(|(t, _)| t == "po resecie").unwrap_or_else(|| panic!("telefon nie dostał komunikatu po resecie: {got:?}"));
    assert!(after.1 > old_max, "numer po resecie {} musi być powyżej {old_max}", after.1);

    // Granice przeżywają restart serwera: nowe zdarzenie nadal dostaje numer nad starą granicą.
    srv.stop();
    let srv2 = Srv::start(&db);
    let a2 = srv2.addr.clone();
    assert!(server_have(&a2).contains(&hq_author, old_max), "granica zniknęła po restarcie");
    post_ok(&a2, "/api/announcements", "hq", json!({"text": "po restarcie", "alarm": false}));
    phone.client = sz_sync::SyncClient::new();
    phone.sync(&a2);
    let mut seqs = vec![];
    phone.node.store.replay(&mut |e| {
        if matches!(&e.v.payload, Payload::Announcement(an) if an.text == "po restarcie") {
            seqs.push(e.v.seq);
        }
    });
    assert_eq!(seqs.len(), 1);
    assert!(seqs[0] > after.1, "numer po restarcie {} musi być powyżej {}", seqs[0], after.1);
    let _ = std::fs::remove_dir_all(&dir);
}

/// Stare zdarzenia (numery w granicy) wysłane po resecie, ręcznie albo przez telefon, który je ma, są
/// ignorowane po cichu: bez odrzuceń, bez zmiany stanu i bez wskrzeszania starych danych.
#[test]
fn stare_zdarzenia_po_resecie_sa_ignorowane() {
    let (dir, db) = tmp_db("reset-stare");
    let srv = Srv::start(&db);
    let a = srv.addr.clone();
    let hq = hq_pub_of(&a);
    let mut fac = Dev::new(Role::Facility, 1, hq, "Telefon placówki");
    fac.sync(&a);
    report_need(&mut fac, &a, 1, pb::Product::Water, 7, 120, true);
    assert_eq!(arr(&state(&a), "needs").len(), 1);
    let old_raws: Vec<_> = fac.sent.iter().map(|v| v.raw.clone()).collect();

    post_ok(&a, "/api/demo/reset", "hq", Value::Null);
    assert!(arr(&state(&a), "needs").is_empty());
    let before = state(&a);

    // Surowa paczka ze starym zdarzeniem.
    let req = pb::SyncRequest {
        hello: Some(pb::Hello { proto: 1, device: vec![5; 8], label: "brama".into(), dict: sz_sync::DICT_VERSION, ..Default::default() }),
        batch: Some(sz_sync::encode_batch(&old_raws, sz_sync::DICT_VERSION)),
        ..Default::default()
    };
    let (code, body) = http(&a, "POST", "/v1/sync", None, "application/x-protobuf", &req.encode_to_vec());
    assert_eq!(code, 200);
    let resp = pb::SyncResponse::decode(body.as_slice()).unwrap();
    assert_eq!(resp.rejected, 0);
    let st = state(&a);
    assert!(arr(&st, "needs").is_empty(), "stara potrzeba nie może wrócić");
    assert_eq!(events_total(&st), events_total(&before));
    assert_eq!(normalized_bez_feed(st), normalized_bez_feed(before));

    // Telefon, który ma stare zdarzenia, synchronizuje się po resecie: niczego nie odsyła.
    fac.sync(&a);
    let st = state(&a);
    assert!(arr(&st, "needs").is_empty(), "telefon nie może odesłać starej potrzeby");
    assert_eq!(rejected(&st, "unknown_author") + rejected(&st, "unauthorized") + rejected(&st, "bad_signature"), 0, "{}", st["stats"]);
    let _ = std::fs::remove_dir_all(&dir);
}

fn events_total(st: &Value) -> u64 {
    st["stats"]["events_total"].as_u64().unwrap()
}

/// Komunikat i utrudnienie wydane przez sztab w panelu przeżywają reset demo (symulator resetuje co ~90 s),
/// a utrudnienie trafia do kanału zdarzeń.
#[test]
fn komunikat_i_utrudnienie_sztabu_przezywaja_reset() {
    let (dir, db) = tmp_db("reset-operator");
    let srv = Srv::start(&db);
    let a = srv.addr.clone();
    post_ok(&a, "/api/announcements", "hq", json!({"text": "Punkt wody czynny do 20:00", "alarm": false}));
    post_ok(&a, "/api/obstructions", "hq", json!({"lat": 52.2297, "lon": 21.0122, "kind": "debris", "passable": false}));
    let feed = arr(&state(&a), "feed").iter().map(|f| f["text"].as_str().unwrap_or("").to_string()).collect::<Vec<_>>();
    assert!(feed.iter().any(|t| t.contains("gruz na drodze")), "{feed:?}");
    post_ok(&a, "/api/demo/reset", "hq", Value::Null);
    let st = state(&a);
    let obs = arr(&st, "obstructions");
    assert!(obs.iter().any(|o| o["kind"] == "debris"), "{obs:?}");
    let _ = std::fs::remove_dir_all(&dir);
}
