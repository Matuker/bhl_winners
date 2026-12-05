//! Testy integracyjne API panelu (R6/R7: `http_panel.rs`, `commands.rs`): uprawnienia `X-Actor`, walidacja,
//! `stock/sources`, kanał zdarzeń, rejestracja urządzeń. Pisane ze specyfikacji (spec 05 §3, §8, §9;
//! spec 02 §7; spec 10 §2 „R6 / R7 — serwer”). Czerwony test = zachowanie niezgodne ze specyfikacją.

mod common;

use common::*;
use prost::Message;
use serde_json::{json, Value};
use sz_core::pb;
use sz_core::{Keypair, Payload, Role};

// ───────────────────────── uprawnienia i role ─────────────────────────

/// Polecenia sztabu (spec 05 §3: „podpisany przez sztab”, „… sztabu”) wydane przez firmę dostają 403
/// i nie zmieniają stanu (ani liczby zdarzeń, ani zleceń).
#[test]
fn polecenia_sztabu_wydane_przez_firme_to_403_bez_skutku() {
    let (dir, db) = tmp_db("perm-hq");
    let srv = Srv::start(&db);
    let a = srv.addr.clone();
    let before = state(&a);
    let cmds: Vec<(&str, String, Value)> = vec![
        ("POST", "/api/plan/recompute".into(), Value::Null),
        ("POST", "/api/plan/approve".into(), json!({"all": true})),
        ("POST", "/api/orders".into(), json!({"to_site": 1, "product": "water", "qty": 1, "deadline_min": 60, "critical": false})),
        ("POST", "/api/enrollments/AAAA-BBBB/grant".into(), json!({"role": "driver", "subject_id": 1, "name": "X"})),
        ("POST", "/api/enrollments/AAAA-BBBB/reject".into(), Value::Null),
        ("POST", "/api/orders/1/cancel".into(), Value::Null),
        ("POST", "/api/orders/1/duplicate".into(), Value::Null),
        ("POST", "/api/sites/1/status".into(), json!({"avail": "closed", "lacking": [], "note": ""})),
        ("POST", "/api/stock".into(), json!({"site_id": 10, "product": "water", "qty": 0})),
        ("POST", "/api/obstructions".into(), json!({"lat": 52.24, "lon": 21.03, "kind": "blocked", "passable": false})),
        ("POST", "/api/keys/revoke".into(), json!({"author": "0000000000000000"})),
        ("POST", "/api/announcements".into(), json!({"text": "alarm", "alarm": true})),
        ("POST", "/api/demo/reset".into(), Value::Null),
        ("POST", "/api/demo/inject-fake".into(), json!({"variant": "bad_sig"})),
    ];
    let mut bad = vec![];
    for (m, p, body) in &cmds {
        let (code, v) = json_req(&a, m, p, "carrier:1", body.clone());
        if code != 403 {
            bad.push(format!("{m} {p} jako carrier:1 -> {code} {v}"));
        }
    }
    assert!(bad.is_empty(), "polecenia sztabu dostępne dla firmy:\n{}", bad.join("\n"));
    let after = state(&a);
    assert_eq!(after["stats"]["events_total"], before["stats"]["events_total"]);
    assert_eq!(normalized(after), normalized(before), "stan nie może się zmienić");
    let _ = std::fs::remove_dir_all(&dir);
}

/// Spec 05 §3 i §8 („Poufność”) oraz spec 02 §7: stany magazynów widzą magazynier i sztab, firma nie.
/// „Gdzie jest towar” (`stock/sources`) wydane przez firmę to 403.
#[test]
fn stock_sources_dla_firmy_to_403_bo_stany_magazynow_sa_poufne() {
    let (dir, db) = tmp_db("sources-perm");
    let srv = Srv::start(&db);
    let a = srv.addr.clone();
    let (code, v) = json_req(&a, "GET", "/api/stock/sources?product=water&to_site=1&qty=1", "carrier:1", Value::Null);
    assert_eq!(code, 403, "firma nie powinna widzieć stanów magazynów: {v}");
    let (code, _) = json_req(&a, "GET", "/api/stock/sources?product=water&to_site=1&qty=1", "hq", Value::Null);
    assert_eq!(code, 200);
    let _ = std::fs::remove_dir_all(&dir);
}

/// Spec 05 §3: aktora wskazuje `X-Actor` (`hq` albo `carrier:<id>`). Brak albo zła postać nagłówka
/// to 400 w formacie `{ok:false, error, message}`; `GET /api/state` nagłówka nie wymaga.
#[test]
fn brak_lub_zly_naglowek_x_actor_to_400() {
    let (dir, db) = tmp_db("actor");
    let srv = Srv::start(&db);
    let a = srv.addr.clone();
    let body = serde_json::to_vec(&json!({"text": "x", "alarm": false})).unwrap();
    let (code, resp) = http(&a, "POST", "/api/announcements", None, "application/json", &body);
    assert_eq!(code, 400);
    let v: Value = serde_json::from_slice(&resp).unwrap();
    assert_eq!(v["ok"], false);
    assert!(v["error"].is_string() && v["message"].is_string(), "{v}");
    for bad in ["admin", "carrier:", "carrier:abc", "carrier:-1", "carrier:1:2", ""] {
        let (code, _) = http(&a, "POST", "/api/announcements", Some(bad), "application/json", &body);
        assert_eq!(code, 400, "X-Actor: {bad:?}");
    }
    let (code, _) = http(&a, "GET", "/api/state", None, "", &[]);
    assert_eq!(code, 200);
    let _ = std::fs::remove_dir_all(&dir);
}

/// Spec 05 §3: `vehicles/:id/availability` ustawia firma-właściciel pojazdu (albo sztab); cudza firma 403.
/// Skutek: pojazd niedostępny w stanie i wykluczony z kolejnej podpowiedzi planu.
#[test]
fn dostepnosc_pojazdu_tylko_przez_wlasna_firme_i_wyklucza_z_planu() {
    let (dir, db) = tmp_db("avail");
    let srv = Srv::start(&db);
    let a = srv.addr.clone();
    let (code, _) = json_req(&a, "POST", "/api/vehicles/1/availability", "carrier:2", json!({"available": false}));
    assert_eq!(code, 403);
    assert_eq!(vehicle_json(&state(&a), 1)["available"], true);
    let (code, _) = json_req(&a, "POST", "/api/vehicles/999/availability", "carrier:1", json!({"available": false}));
    assert_eq!(code, 404);
    // Ustawienie wszystkich pojazdów firmy 1 jako niedostępnych: plan nie używa jej pojazdów.
    for v in [1, 2] {
        post_ok(&a, &format!("/api/vehicles/{v}/availability"), "carrier:1", json!({"available": false}));
    }
    let st = state(&a);
    assert_eq!(vehicle_json(&st, 1)["available"], false);
    assert_eq!(vehicle_json(&st, 2)["available"], false);
    let (_fac, key) = critical_water_need(&a, hq_pub_of(&a));
    let it = plan_item(&state(&a), &key).unwrap();
    assert_ne!(it["carrier_id"], 1, "plan nie może używać pojazdów firmy, która wyłączyła całą flotę: {it}");
    let _ = std::fs::remove_dir_all(&dir);
}

// ───────────────────────── odporność na błędne dane ─────────────────────────

/// Spec 05 §3: „`4xx {ok: false, error, message}`”. Błędne dane poleceń kończą się 4xx (nigdy 5xx/503, czyli
/// paniką albo błędem wewnętrznym aktora), nie zmieniają stanu, a serwer dalej wykonuje polecenia.
#[test]
fn bledne_dane_polecen_daja_4xx_nie_zmieniaja_stanu_i_nie_psuja_serwera() {
    let (dir, db) = tmp_db("badinput");
    let srv = Srv::start(&db);
    let a = srv.addr.clone();
    let before = normalized(state(&a));
    let events = state(&a)["stats"]["events_total"].clone();
    let big_note = "x".repeat(81);
    let cases: Vec<(&str, &str, Value)> = vec![
        // zlecenie ręczne
        ("POST", "/api/orders", json!({"to_site": 1, "product": "water", "qty": 0, "deadline_min": 60})),
        ("POST", "/api/orders", json!({"to_site": 999, "product": "water", "qty": 1, "deadline_min": 60})),
        ("POST", "/api/orders", json!({"to_site": 1, "product": "zloto", "qty": 1, "deadline_min": 60})),
        ("POST", "/api/orders", json!({"to_site": 1, "product": "water", "qty": 1, "deadline_min": 60, "from_site": 2})),
        ("POST", "/api/orders", json!({"to_site": 10, "product": "water", "qty": 1, "deadline_min": 60, "from_site": 10})),
        ("POST", "/api/orders", json!({"to_site": 1, "product": "water", "qty": 1, "deadline_min": 60, "from_site": 999})),
        ("POST", "/api/orders", json!({"to_site": 1, "product": "water", "qty": -3, "deadline_min": 60})),
        ("POST", "/api/orders", json!({"to_site": "jeden", "product": "water", "qty": 1, "deadline_min": 60})),
        ("POST", "/api/orders", json!({"product": "water", "qty": 1, "deadline_min": 60})),
        ("POST", "/api/orders", json!([1, 2, 3])),
        ("POST", "/api/orders", json!(null)),
        // plan
        ("POST", "/api/plan/approve", json!({})),
        ("POST", "/api/plan/approve", json!({"keys": "order:1"})),
        ("POST", "/api/plan/approve", json!({"keys": ["order:999"]})),
        ("POST", "/api/plan/approve", json!({"keys": ["need:zly"]})),
        ("POST", "/api/plan/approve", json!({"keys": ["???"]})),
        // zlecenia i oferty
        ("POST", "/api/orders/999/cancel", Value::Null),
        ("POST", "/api/orders/abc/cancel", Value::Null),
        ("POST", "/api/orders/999/duplicate", Value::Null),
        ("POST", "/api/orders/abc/duplicate", Value::Null),
        ("POST", "/api/offers/999/answer", json!({"accept": true})),
        ("POST", "/api/offers/abc/answer", json!({"accept": true})),
        // punkty, magazyny, utrudnienia
        ("POST", "/api/sites/1/status", json!({"avail": "nieznany", "lacking": [], "note": ""})),
        ("POST", "/api/sites/999/status", json!({"avail": "open", "lacking": [], "note": ""})),
        ("POST", "/api/sites/1/status", json!({"avail": "open", "lacking": ["zloto"], "note": ""})),
        ("POST", "/api/stock", json!({"site_id": 1, "product": "water", "qty": 5})),
        ("POST", "/api/stock", json!({"site_id": 10, "product": "water", "qty": -1})),
        ("POST", "/api/stock", json!({"site_id": 10, "product": "water"})),
        ("POST", "/api/obstructions", json!({"lat": 52.24, "lon": 21.03, "kind": "meteoryt", "passable": false})),
        ("POST", "/api/obstructions", json!({"lat": 52.24, "lon": 21.03, "kind": "blocked", "passable": "nie"})),
        ("POST", "/api/obstructions", json!({"lat": "północ", "lon": 21.03, "kind": "blocked", "passable": false})),
        ("POST", "/api/obstructions", json!({"kind": "blocked", "passable": false})),
        // klucze, role, komunikaty
        ("POST", "/api/keys/revoke", json!({"author": "zz"})),
        ("POST", "/api/keys/revoke", json!({"author": "0000000000000000"})),
        ("POST", "/api/keys/revoke", json!({})),
        ("POST", "/api/enrollments/AAAA-BBBB/grant", json!({"role": "driver", "subject_id": 1, "name": "X"})),
        ("POST", "/api/enrollments/AAAA-BBBB/grant", json!({"role": "wladca", "subject_id": 1, "name": "X"})),
        ("POST", "/api/enrollments/AAAA-BBBB/grant", json!({"role": "driver", "subject_id": 999, "name": "X"})),
        ("POST", "/api/enrollments/AAAA-BBBB/reject", Value::Null),
        ("POST", "/api/announcements", json!({"text": "", "alarm": false})),
        ("POST", "/api/announcements", json!({"alarm": false})),
        ("POST", "/api/demo/inject-fake", json!({"variant": "nieznany"})),
        ("POST", "/api/demo/inject-fake", json!({})),
        // trasa bez dopasowania
        ("POST", "/api/nie-ma-takiej", json!({})),
        ("GET", "/api/stock/sources?product=water", Value::Null),
        ("GET", "/api/stock/sources?product=zloto&to_site=1&qty=1", Value::Null),
        ("GET", "/api/stock/sources?product=water&to_site=999&qty=1", Value::Null),
        ("GET", "/api/stock/sources?product=water&to_site=1&qty=abc", Value::Null),
    ];
    let mut bad = vec![];
    for (m, p, body) in &cases {
        let (code, v) = json_req(&a, m, p, "hq", body.clone());
        if !(400..500).contains(&code) {
            bad.push(format!("{m} {p} {body} -> {code} {v}"));
        } else if v["ok"] == Value::Bool(true) {
            bad.push(format!("{m} {p} {body} -> {code} z ok:true"));
        }
    }
    // Dwa ciała nie będące JSON-em.
    for raw in ["{nie json", "\u{0}\u{1}"] {
        let (code, _) = http(&a, "POST", "/api/orders", Some("hq"), "application/json", raw.as_bytes());
        if !(400..500).contains(&code) {
            bad.push(format!("POST /api/orders z ciałem {raw:?} -> {code}"));
        }
    }
    let (code, _) = json_req(&a, "POST", "/api/sites/1/status", "hq", json!({"avail": "open", "lacking": [], "note": big_note}));
    if !(400..500).contains(&code) {
        bad.push(format!("note > 80 znaków -> {code}"));
    }
    // Zdarzenia z błędnych poleceń nie mogą trafić do dziennika, a serwer ma dalej odpowiadać.
    let st = state(&a);
    let (code, v) = json_req(&a, "POST", "/api/announcements", "hq", json!({"text": "po serii błędów", "alarm": false}));
    assert_eq!(code, 200, "serwer po serii błędnych poleceń: {v}");
    assert!(bad.is_empty(), "błędne dane powinny dawać 4xx bez skutku:\n{}", bad.join("\n"));
    assert_eq!(st["stats"]["events_total"], events, "błędne polecenia zostawiły zdarzenia w dzienniku");
    assert_eq!(normalized(st), before);
    let _ = std::fs::remove_dir_all(&dir);
}

/// Spec 05 §3: współrzędne spoza mapy w `obstructions` nie mogą przewrócić serwera ani zostawić stanu
/// w połowie zmienionego; wynik to 4xx albo poprawne przyciągnięcie do odcinka, a serwer żyje.
#[test]
fn skrajne_wspolrzedne_utrudnienia_nie_przewracaja_serwera() {
    let (dir, db) = tmp_db("extreme");
    let srv = Srv::start(&db);
    let a = srv.addr.clone();
    let extremes = [(1e300, 1e300), (-1e300, 5.0), (91.0, 181.0), (0.0, 0.0), (52.24, -1e300), (f64::MAX, f64::MIN)];
    let mut bad = vec![];
    for (lat, lon) in extremes {
        let (code, v) = json_req(&a, "POST", "/api/obstructions", "hq", json!({"lat": lat, "lon": lon, "kind": "blocked", "passable": false}));
        if code >= 500 {
            bad.push(format!("lat={lat} lon={lon} -> {code} {v}"));
        }
    }
    let (code, v) = json_req(&a, "POST", "/api/announcements", "hq", json!({"text": "żyję", "alarm": false}));
    assert_eq!(code, 200, "serwer po skrajnych współrzędnych: {v}");
    assert!(bad.is_empty(), "skrajne współrzędne dały błąd serwera:\n{}", bad.join("\n"));
    let _ = std::fs::remove_dir_all(&dir);
}

// ───────────────────────── kanał zdarzeń (feed) ─────────────────────────

/// Spec 05 §4 (`FeedItem.text`: czytelny tekst) i spec 08 (kanał dla człowieka): wpis o zleceniu ręcznym
/// ma nazwę placówki (Plac Defilad), a nie „do punktu 4”.
#[test]
fn wpis_w_feed_o_zleceniu_ma_nazwe_placowki_a_nie_numer_punktu() {
    let (dir, db) = tmp_db("feed-name");
    let srv = Srv::start(&db);
    let a = srv.addr.clone();
    let r = post_ok(&a, "/api/orders", "hq", json!({"to_site": 4, "product": "water", "qty": 2, "deadline_min": 600, "critical": false}));
    let rf = format!("order:{}", r["order_id"]);
    let st = state(&a);
    let item = arr(&st, "feed").iter().find(|f| f["ref"] == rf.as_str()).unwrap_or_else(|| panic!("brak wpisu o zleceniu: {:?}", feed_texts(&st)));
    let text = item["text"].as_str().unwrap();
    assert!(text.contains("Plac Defilad"), "wpis powinien nazywać placówkę: {text:?}");
    assert!(!text.contains("punktu 4"), "numer punktu zamiast nazwy: {text:?}");
    let _ = std::fs::remove_dir_all(&dir);
}

// ───────────────────────── stock/sources ─────────────────────────

/// Spec 05 §3, §8, spec 10 §2: `stock/sources` zwraca tylko magazyny z dostępną ilością ≥ `qty`,
/// posortowane czasem dojazdu, dokładnie jeden `suggested` (pierwszy); `available` to stan minus rezerwacje.
#[test]
fn stock_sources_filtruje_po_ilosci_sortuje_i_uwzglednia_rezerwacje() {
    let (dir, db) = tmp_db("sources");
    let srv = Srv::start(&db);
    let a = srv.addr.clone();
    let get = |q: &str| -> Vec<Value> {
        let (code, v) = json_req(&a, "GET", &format!("/api/stock/sources?{q}"), "hq", Value::Null);
        assert_eq!(code, 200, "{q}: {v}");
        v.as_array().unwrap_or_else(|| panic!("{q}: nie tablica: {v}")).clone()
    };
    let ids = |l: &Vec<Value>| -> Vec<u64> { l.iter().map(|s| s["site_id"].as_u64().unwrap()).collect() };
    // Woda: W1 = 40, W2 = 0, W3 = 14.
    let l = get("product=water&to_site=1&qty=1");
    let mut got = ids(&l);
    got.sort();
    assert_eq!(got, vec![10, 12], "tylko magazyny z wodą: {l:?}");
    assert!(l.windows(2).all(|w| w[0]["travel_s"].as_u64() <= w[1]["travel_s"].as_u64()), "sortowanie po czasie dojazdu: {l:?}");
    assert_eq!(l.iter().filter(|s| s["suggested"] == true).count(), 1);
    assert_eq!(l[0]["suggested"], true);
    assert!(l.iter().all(|s| !s["name"].as_str().unwrap_or("").is_empty()));
    let w1 = l.iter().find(|s| s["site_id"] == 10).unwrap();
    assert_eq!(w1["available"], 40);
    // Granice ilości.
    assert_eq!(ids(&get("product=water&to_site=1&qty=14")).len(), 2, "14 mieści się w W3");
    assert_eq!(ids(&get("product=water&to_site=1&qty=15")), vec![10], "15 tylko W1");
    assert_eq!(ids(&get("product=water&to_site=1&qty=40")), vec![10]);
    assert!(get("product=water&to_site=1&qty=41").is_empty(), "żaden magazyn nie ma 41");
    // Cel będący magazynem nie jest własnym źródłem.
    assert!(!ids(&get("product=food&to_site=10&qty=1")).contains(&10));
    // Rezerwacja zmniejsza dostępność: zatwierdzone zlecenie na 10 j. z W1.
    let r = post_ok(&a, "/api/orders", "hq", json!({"to_site": 1, "product": "water", "qty": 10, "deadline_min": 600, "critical": false, "from_site": 10}));
    let key = format!("order:{}", r["order_id"]);
    wait_plan_item(&a, |k| k == key, 8);
    post_ok(&a, "/api/plan/approve", "hq", json!({"keys": [key]}));
    let l = get("product=water&to_site=1&qty=1");
    assert_eq!(l.iter().find(|s| s["site_id"] == 10).unwrap()["available"], 30, "40 − 10 zarezerwowane");
    assert!(!ids(&get("product=water&to_site=1&qty=31")).contains(&10));
    let _ = std::fs::remove_dir_all(&dir);
}

// ───────────────────────── rejestracja urządzeń ─────────────────────────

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

/// Spec 05 §9, spec 10 §2: `POST /v1/enroll` tworzy prośbę widoczną w stanie (idempotentnie dla tego samego
/// klucza); zdarzenia tego klucza są odrzucane do chwili `grant`; po `grant` przechodzą, a urządzenie dostaje
/// swoje `KeyGrant` przy synchronizacji; `reject` usuwa prośbę, a klucz nadal jest nieznany.
#[test]
fn rejestracja_prosba_grant_reject_i_zdarzenia_klucza() {
    let (dir, db) = tmp_db("enroll");
    let srv = Srv::start(&db);
    let a = srv.addr.clone();
    let hq = hq_pub_of(&a);

    // Prośba widoczna w stanie; ponowna prośba tego samego klucza nie tworzy drugiej.
    let kp = Keypair::from_seed([9u8; 32]);
    let code = enroll(&a, &kp, "Nowy telefon");
    assert_eq!(enroll(&a, &kp, "Nowy telefon"), code, "ten sam klucz = ten sam kod");
    let st = state(&a);
    let reqs = arr(&st, "enrollments");
    assert_eq!(reqs.len(), 1, "{reqs:?}");
    assert_eq!(reqs[0]["code"], code.as_str());
    assert_eq!(reqs[0]["label"], "Nowy telefon");
    assert_eq!(reqs[0]["author"], hex::encode(kp.author_id()));
    // Zły klucz i pusta nazwa to 400.
    let (c, _) = http(&a, "POST", "/v1/enroll", None, "application/json", json!({"pubkey": "abc", "label": "x"}).to_string().as_bytes());
    assert_eq!(c, 400);
    let (c, _) = http(&a, "POST", "/v1/enroll", None, "application/json", json!({"pubkey": hex::encode(kp.public()), "label": "  "}).to_string().as_bytes());
    assert_eq!(c, 400);

    // Przed grant: zdarzenia klucza są odrzucane jako nieznany autor i nie trafiają do stanu.
    let mut dev = Dev::with_key(kp, [9, 9, 9, 9, 9, 9, 9, 9], hq, "Nowy telefon");
    dev.emit(beacon(6));
    dev.sync(&a);
    let st = state(&a);
    assert_eq!(rejected(&st, "unknown_author"), 1, "{}", st["stats"]);
    assert!(vehicle_json(&st, 6)["pos"].is_null(), "pozycja z nieautoryzowanego klucza nie może wejść do stanu");

    // Grant wymaga sztabu; złe dane i nieznany kod dają 4xx i prośba zostaje.
    let path = format!("/api/enrollments/{code}/grant");
    let body = json!({"role": "driver", "subject_id": 6, "name": "K6 zapasowy"});
    assert_eq!(json_req(&a, "POST", &path, "carrier:1", body.clone()).0, 403);
    assert_eq!(json_req(&a, "POST", &path, "hq", json!({"role": "driver", "subject_id": 999, "name": "X"})).0, 400);
    assert_eq!(json_req(&a, "POST", "/api/enrollments/0000-0000/grant", "hq", body.clone()).0, 404);
    assert_eq!(arr(&state(&a), "enrollments").len(), 1);
    let r = post_ok(&a, &path, "hq", body);
    assert_eq!(r["author"], hex::encode(dev.kp.author_id()));
    assert_eq!(arr(&state(&a), "enrollments").len(), 0, "prośba znika po nadaniu");

    // Po grant nowe zdarzenia przechodzą; urządzenie dostaje własne KeyGrant.
    dev.emit(beacon(6));
    dev.sync(&a);
    let st = state(&a);
    assert_eq!(rejected(&st, "unknown_author"), 1, "po grant nie przybywa odrzuceń: {}", st["stats"]);
    assert!(!vehicle_json(&st, 6)["pos"].is_null(), "pozycja po nadaniu roli powinna wejść do stanu");
    assert!(
        dev.received.iter().any(|p| matches!(p, Payload::KeyGrant(g) if g.pubkey == dev.kp.public().to_vec() && g.subject_id == 6)),
        "urządzenie nie dostało swojego KeyGrant"
    );
    assert_eq!(dev.node.trust.role_of(&dev.kp.author_id()).map(|(r, s)| (r as i32, s)), Some((Role::Driver as i32, 6)));

    // Odrzucenie: prośba znika, klucz dalej nieznany, drugi reject to 404.
    let kp2 = Keypair::from_seed([10u8; 32]);
    let c2 = enroll(&a, &kp2, "Drugi");
    assert_eq!(arr(&state(&a), "enrollments").len(), 1);
    assert_eq!(json_req(&a, "POST", &format!("/api/enrollments/{c2}/reject"), "carrier:1", Value::Null).0, 403);
    post_ok(&a, &format!("/api/enrollments/{c2}/reject"), "hq", Value::Null);
    assert_eq!(arr(&state(&a), "enrollments").len(), 0);
    assert_eq!(json_req(&a, "POST", &format!("/api/enrollments/{c2}/reject"), "hq", Value::Null).0, 404);
    let mut dev2 = Dev::with_key(kp2, [8, 8, 8, 8, 8, 8, 8, 8], hq, "Drugi");
    dev2.emit(beacon(5));
    dev2.sync(&a);
    assert_eq!(rejected(&state(&a), "unknown_author"), 2, "odrzucony klucz nadal jest nieznany");
    let _ = std::fs::remove_dir_all(&dir);
    let _ = pb::SyncRequest::default().encoded_len();
}
