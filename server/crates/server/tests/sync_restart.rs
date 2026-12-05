//! Testy integracyjne `/v1/sync` i restartu (R6): idempotencja, zakresy zdarzeń, odtwarzanie stanu z dziennika.
//! Pisane ze specyfikacji (spec 03 §2, §6; spec 05 §2, §6; spec 10 §2 „R6 / R7 — serwer”).
//! Czerwony test = zachowanie niezgodne ze specyfikacją.

mod common;

use common::*;
use prost::Message;
use serde_json::{json, Value};
use sz_core::pb;
use sz_core::{Payload, Role};

fn rejected(st: &Value, k: &str) -> u64 {
    st["stats"]["rejected"][k].as_u64().unwrap_or(0)
}

fn events_total(st: &Value) -> u64 {
    st["stats"]["events_total"].as_u64().unwrap()
}

// ───────────────────────── idempotencja ─────────────────────────

/// Spec 05 §2, §6; spec 10 §2: ta sama paczka zdarzeń wysłana wielokrotnie (tu z różnych „bram”) daje jeden
/// wiersz i jeden skutek: stan i `events_total` bez zmian, duplikaty nie są liczone jako odrzucone,
/// odpowiedź nie zgłasza błędów (`rejected = 0`).
#[test]
fn ta_sama_paczka_trzy_razy_nie_zmienia_stanu_ani_licznikow() {
    let (dir, db) = tmp_db("idem");
    let srv = Srv::start(&db);
    let a = srv.addr.clone();
    let hq = hq_pub_of(&a);
    let mut fac = Dev::new(Role::Facility, 1, hq, "P1");
    let mut drv = Dev::new(Role::Driver, 5, hq, "K5");
    fac.emit(Payload::Need(pb::NeedReported { site_id: 1, product: pb::Product::Food as i32, qty: 3, lasts_min: 300, life_threat: false, rate_per_h: 0, note: "x".into(), supersedes_seq: 0 }));
    fac.emit(Payload::SiteStatus(pb::SiteStatusSet { site_id: 1, avail: pb::Availability::Limited as i32, lacking: vec![pb::Product::Food as i32], note: "mało".into(), free_places: None }));
    drv.emit(Payload::Beacon(pb::PositionBeacon { vehicle_id: 5, lat_e5: 5_222_000, lon_e5: 2_101_000, battery_pct: 50 }));
    let raws: Vec<_> = fac.sent.iter().chain(drv.sent.iter()).map(|v| v.raw.clone()).collect();
    let n0 = events_total(&state(&a));
    let mut totals = vec![];
    let mut snapshots = vec![];
    for i in 0..3u8 {
        let req = pb::SyncRequest {
            hello: Some(pb::Hello { proto: 1, device: vec![i; 8], label: format!("brama {i}"), dict: sz_sync::DICT_VERSION, ..Default::default() }),
            batch: Some(sz_sync::encode_batch(&raws, sz_sync::DICT_VERSION)),
            ..Default::default()
        };
        let (code, body) = http(&a, "POST", "/v1/sync", None, "application/x-protobuf", &req.encode_to_vec());
        assert_eq!(code, 200);
        let resp = pb::SyncResponse::decode(body.as_slice()).unwrap();
        assert_eq!(resp.rejected, 0, "duplikat nie jest błędem zdarzenia (przebieg {i})");
        let st = state(&a);
        totals.push(events_total(&st));
        snapshots.push(normalized(st));
    }
    assert_eq!(totals[0], n0 + 3, "pierwsza paczka dodaje trzy zdarzenia");
    assert_eq!(totals[1], totals[0]);
    assert_eq!(totals[2], totals[0]);
    assert_eq!(snapshots[1], snapshots[0]);
    assert_eq!(snapshots[2], snapshots[0]);
    assert_eq!(arr(&snapshots[2], "needs").len(), 1, "jedna potrzeba, nie trzy");
    let _ = std::fs::remove_dir_all(&dir);
}

// ───────────────────────── zakresy zdarzeń ─────────────────────────

/// Spec 03 §2 (tabela zakresów), spec 10 §2: zdarzenie zakresu „serwer” (`OfferIssued`, `OfferAnswered`,
/// `VehicleAvailability`) nie pojawia się w żadnej odpowiedzi `/v1/sync`, a zdarzenie „bezpośrednie”
/// (`StockSet`) serwer nie odsyła innym urządzeniom. Zdarzenia mesh (np. `OrderSet`) dochodzą normalnie.
#[test]
fn zdarzenia_zakresu_serwer_i_bezposredniego_nie_wychodza_w_odpowiedzi_sync() {
    let (dir, db) = tmp_db("scope-out");
    let srv = Srv::start(&db);
    let a = srv.addr.clone();
    let hq = hq_pub_of(&a);
    let (_fac, key) = critical_water_need(&a, hq);
    post_ok(&a, "/api/plan/approve", "hq", json!({"keys": [key]}));
    let o = pending_offers(&state(&a))[0].clone();
    let (c, vid) = (o["carrier_id"].as_u64().unwrap(), o["vehicle_id"].as_u64().unwrap());
    answer(&a, o["id"].as_u64().unwrap(), c, true); // OfferAnswered(ACCEPT)
    post_ok(&a, &format!("/api/vehicles/{vid}/availability"), &format!("carrier:{c}"), json!({"available": true})); // VehicleAvailability
    post_ok(&a, "/api/stock", "hq", json!({"site_id": 12, "product": "food", "qty": 11})); // StockSet (bezpośredni)
    // Dziennik zawiera już zdarzenia wszystkich zakresów; nowe urządzenia synchronizują się od zera.
    for (role, subject) in [(Role::Facility, 2u32), (Role::Driver, vid as u32), (Role::Dispatcher, c as u32), (Role::Warehouse, 12)] {
        let mut d = Dev::new(role, subject, hq, "nowe urządzenie");
        d.sync(&a);
        assert!(d.received.iter().any(|p| matches!(p, Payload::Order(_))), "{role:?}: powinny dojść zdarzenia mesh (OrderSet)");
        for p in &d.received {
            assert!(
                !matches!(p, Payload::OfferIssued(_) | Payload::OfferAnswered(_) | Payload::VehicleAvail(_)),
                "{role:?}: zdarzenie zakresu serwer w odpowiedzi /v1/sync: {p:?}"
            );
            assert!(!matches!(p, Payload::StockSet(_)), "{role:?}: zdarzenie bezpośrednie (StockSet) odesłane innemu urządzeniu");
        }
    }
    let _ = std::fs::remove_dir_all(&dir);
}

/// Spec 03 §4 pkt 6, spec 05 §7 (`Origin::Gateway`): zdarzenie zakresu „serwer” przysłane przez bramę
/// (`/v1/sync`) to `WrongScope`; nie wchodzi do stanu, jest policzone w odrzuconych.
#[test]
fn zdarzenie_zakresu_serwer_przeslane_przez_brame_jest_odrzucone() {
    let (dir, db) = tmp_db("scope-in");
    let srv = Srv::start(&db);
    let a = srv.addr.clone();
    let hq = hq_pub_of(&a);
    let mut sztab = Dev::new(Role::Hq, 0, hq, "podrobiony sztab");
    sztab.emit(Payload::OfferIssued(pb::OfferIssued { offer_id: 77, order_id: 77, carrier_id: 1, vehicle_id: 1, from_site: 10, timeout_s: 45 }));
    let n0 = events_total(&state(&a));
    // Klient `SyncClient` sam nie wysyła zdarzeń zakresu serwer, więc paczkę składamy ręcznie (jak zła brama).
    let raws: Vec<_> = sztab.sent.iter().map(|v| v.raw.clone()).collect();
    let req = pb::SyncRequest {
        hello: Some(pb::Hello { proto: 1, device: vec![7; 8], label: "zła brama".into(), dict: sz_sync::DICT_VERSION, ..Default::default() }),
        batch: Some(sz_sync::encode_batch(&raws, sz_sync::DICT_VERSION)),
        ..Default::default()
    };
    let (code, body) = http(&a, "POST", "/v1/sync", None, "application/x-protobuf", &req.encode_to_vec());
    assert_eq!(code, 200);
    assert_eq!(pb::SyncResponse::decode(body.as_slice()).unwrap().rejected, 1, "odpowiedź zgłasza jedno odrzucone zdarzenie");
    let st = state(&a);
    assert_eq!(rejected(&st, "wrong_scope"), 1, "{}", st["stats"]);
    assert_eq!(events_total(&st), n0, "odrzucone zdarzenie nie liczy się do dziennika");
    assert!(arr(&st, "offers").is_empty());
    let _ = std::fs::remove_dir_all(&dir);
}

/// Spec 03 §2, spec 05 §8: `StockSet` magazyniera (zakres bezpośredni) przychodzi z jego telefonu przez
/// `/v1/sync` i zmienia stan magazynu w sztabie.
#[test]
fn stock_set_od_magazyniera_trafia_do_stanu_przez_sync() {
    let (dir, db) = tmp_db("stock-direct");
    let srv = Srv::start(&db);
    let a = srv.addr.clone();
    let mut mag = Dev::new(Role::Warehouse, 10, hq_pub_of(&a), "Magazynier W1");
    mag.emit(Payload::StockSet(pb::StockSet { site_id: 10, product: pb::Product::Water as i32, qty: 7 }));
    mag.sync(&a);
    let st = state(&a);
    assert_eq!(stock_row(&st, 10, "water")["qty"], 7);
    assert_eq!(rejected(&st, "wrong_scope"), 0);
    let _ = std::fs::remove_dir_all(&dir);
}

// ───────────────────────── restart ─────────────────────────

/// Przygotowuje serię poleceń różnych rodzajów i zostawia zlecenie z ofertą oczekującą oraz jedno przyjęte.
fn seria_polecen(a: &str) {
    let hq = hq_pub_of(a);
    post_ok(a, "/api/stock", "hq", json!({"site_id": 11, "product": "water", "qty": 20}));
    post_ok(a, "/api/sites/2/status", "hq", json!({"avail": "limited", "lacking": ["water", "meds"], "note": "tylko izolatki"}));
    post_ok(a, "/api/announcements", "hq", json!({"text": "Komunikat testowy", "alarm": false}));
    post_ok(a, "/api/obstructions", "hq", json!({"lat": 52.2400, "lon": 21.0300, "kind": "flooded", "passable": false}));
    post_ok(a, "/api/vehicles/3/availability", "carrier:2", json!({"available": false}));
    let mut fac = Dev::new(Role::Facility, 3, hq, "P3");
    fac.sync(a);
    report_need(&mut fac, a, 3, pb::Product::Meds, 2, 120, true);
    let r = post_ok(a, "/api/orders", "hq", json!({"to_site": 4, "product": "water", "qty": 3, "deadline_min": 600, "critical": false, "from_site": 10}));
    let (nk, ok_) = (wait_plan_item(a, |k| k.starts_with("need:"), 8).1["key"].as_str().unwrap().to_string(), format!("order:{}", r["order_id"]));
    wait_plan_item(a, |k| k == ok_, 8);
    post_ok(a, "/api/plan/approve", "hq", json!({"keys": [nk, ok_]}));
    let st = state(a);
    let offers = pending_offers(&st);
    assert_eq!(offers.len(), 2, "{st}");
    // Jedna oferta przyjęta, druga oczekuje.
    answer(a, offers[0]["id"].as_u64().unwrap(), offers[0]["carrier_id"].as_u64().unwrap(), true);
    // Prośba o rolę czeka w tabeli pomocniczej.
    let kp = sz_core::Keypair::from_seed([21u8; 32]);
    let (c, _) = http(a, "POST", "/v1/enroll", None, "application/json", json!({"pubkey": hex::encode(kp.public()), "label": "Czeka"}).to_string().as_bytes());
    assert_eq!(c, 200);
    // Zlecenie anulowane (druga oferta nadal oczekuje do restartu).
    post_ok(a, "/api/orders", "hq", json!({"to_site": 5, "product": "food", "qty": 1, "deadline_min": 600, "critical": false, "from_site": 10}));
    // Spokój: nic nie jest w trakcie przeliczania ani rozsyłania.
    std::thread::sleep(std::time::Duration::from_millis(800));
}

/// Spec 05 §6, spec 10 §2: seria poleceń → stan A → zatrzymanie → start na tej samej bazie → stan równy A
/// (bez `rev`, `now_ms`; podpowiedź planu liczy się na nowo). Zatrzymanie twarde: dziennik musi wystarczyć.
#[test]
fn restart_po_serii_polecen_daje_ten_sam_stan() {
    let (dir, db) = tmp_db("restart");
    let srv = Srv::start(&db);
    let a = srv.addr.clone();
    seria_polecen(&a);
    let before = normalized_bez_feed(state(&a));
    srv.stop();
    let srv2 = Srv::start(&db);
    let after = normalized_bez_feed(state(&srv2.addr));
    assert_eq!(after, before, "stan po restarcie różni się od stanu sprzed");
    // Drugi restart bez żadnych poleceń też nic nie zmienia.
    srv2.stop();
    let srv3 = Srv::start(&db);
    assert_eq!(normalized_bez_feed(state(&srv3.addr)), before);
    let _ = std::fs::remove_dir_all(&dir);
}

/// Spec 05 §6 (wyjątek): kanał zdarzeń (`feed`) żyje tylko w pamięci i po restarcie zaczyna od pustego;
/// reszta stanu (tu: utworzone zlecenie) zostaje. Pełne porównanie stanu bez `feed` robi test restartu wyżej.
#[test]
fn restart_zaczyna_kanal_zdarzen_feed_od_nowa_a_zlecenie_zostaje() {
    let (dir, db) = tmp_db("restart-feed");
    let srv = Srv::start(&db);
    let a = srv.addr.clone();
    post_ok(&a, "/api/orders", "hq", json!({"to_site": 4, "product": "water", "qty": 1, "deadline_min": 600, "critical": false}));
    let before = state(&a);
    let feed_before = feed_texts(&before);
    assert!(!feed_before.is_empty());
    let orders_before = arr(&before, "orders").len();
    assert!(orders_before >= 1);
    srv.stop();
    let srv2 = Srv::start(&db);
    let after = state(&srv2.addr);
    assert_eq!(arr(&after, "orders").len(), orders_before, "zlecenia po restarcie");
    let feed_after = feed_texts(&after);
    for t in &feed_before {
        assert!(!feed_after.contains(t), "wpis {t:?} sprzed restartu nie powinien wrócić (feed tylko w pamięci)");
    }
    let _ = std::fs::remove_dir_all(&dir);
}

/// Spec 05 §6 („Trwałość”: zapis przed potwierdzeniem żądania): polecenie potwierdzone przez serwer jest w
/// dzienniku także po twardym zabiciu procesu zaraz po odpowiedzi.
#[test]
fn potwierdzone_polecenie_przezywa_twarde_zabicie_procesu() {
    let (dir, db) = tmp_db("durable");
    let srv = Srv::start(&db);
    let a = srv.addr.clone();
    post_ok(&a, "/api/stock", "hq", json!({"site_id": 10, "product": "water", "qty": 33}));
    post_ok(&a, "/api/sites/1/status", "hq", json!({"avail": "closed", "lacking": [], "note": "zamknięte"}));
    srv.stop();
    let srv2 = Srv::start(&db);
    let st = state(&srv2.addr);
    assert_eq!(stock_row(&st, 10, "water")["qty"], 33);
    assert_eq!(arr(&st, "sites").iter().find(|s| s["id"] == 1).unwrap()["status"]["avail"], "closed");
    let _ = std::fs::remove_dir_all(&dir);
}

/// Spec 05 §6: stan po restarcie jest odtwarzany z dziennika także po `demo/reset` (dziennik od nowa).
#[test]
fn po_demo_reset_i_restarcie_scenariusz_jest_swiezy() {
    let (dir, db) = tmp_db("reset-restart");
    let srv = Srv::start(&db);
    let a = srv.addr.clone();
    post_ok(&a, "/api/orders", "hq", json!({"to_site": 4, "product": "water", "qty": 1, "deadline_min": 600, "critical": false}));
    post_ok(&a, "/api/demo/reset", "hq", Value::Null);
    let after_reset = normalized_bez_feed(state(&a));
    assert!(arr(&after_reset, "orders").is_empty());
    srv.stop();
    let srv2 = Srv::start(&db);
    assert_eq!(normalized_bez_feed(state(&srv2.addr)), after_reset);
    let _ = std::fs::remove_dir_all(&dir);
}

/// Spec 05 §2: `POST /v1/sync` przyjmuje ciało do 1 MB (większe to 413), śmieci zamiast protobufu to 400;
/// `GET /v1/bootstrap` zwraca pola `{hq_pubkey, graph_sha256, tiles_bytes, server_ms, proto, dict}`.
#[test]
fn sync_limit_ciala_bledny_protobuf_i_bootstrap() {
    let (dir, db) = tmp_db("sync-limits");
    let srv = Srv::start(&db);
    let a = srv.addr.clone();
    let big = vec![0u8; 1024 * 1024 + 1];
    let (code, _) = http(&a, "POST", "/v1/sync", None, "application/x-protobuf", &big);
    assert_eq!(code, 413, "ciało ponad 1 MB");
    let (code, _) = http(&a, "POST", "/v1/sync", None, "application/x-protobuf", &[0xff, 0xff, 0xff, 0xff, 0x01]);
    assert_eq!(code, 400, "to nie jest SyncRequest");
    let (code, body) = http(&a, "GET", "/v1/bootstrap", None, "", &[]);
    assert_eq!(code, 200);
    let v: Value = serde_json::from_slice(&body).unwrap();
    for k in ["hq_pubkey", "graph_sha256", "tiles_bytes", "server_ms", "proto", "dict"] {
        assert!(!v[k].is_null(), "brak pola {k}: {v}");
    }
    assert_eq!(v["hq_pubkey"].as_str().unwrap().len(), 64);
    let skew = now_ms().abs_diff(v["server_ms"].as_u64().unwrap());
    assert!(skew < 5_000, "server_ms odbiega od zegara o {skew} ms");
    let _ = std::fs::remove_dir_all(&dir);
}
