//! Testy integracyjne WebSocketu (`/api/ws`) oraz wpływu utrudnień na trasy i `stock/sources`
//! (R6 + R7). Pisane ze specyfikacji (spec 05 §3–§5, §8; spec 10 §2 „R6 / R7 — serwer”).
//! Czerwony test = zachowanie niezgodne ze specyfikacją.

mod common;

use std::collections::HashSet;
use std::time::{Duration, Instant};

use common::*;
use serde_json::{json, Value};
use sz_core::pb;
use sz_core::{Payload, Role};
use sz_routing::Graph;

fn graph() -> Graph {
    Graph::load(&std::fs::read(data_dir().join("graph/warszawa.szg")).unwrap()).unwrap()
}

// ───────────────────────── WebSocket ─────────────────────────

/// Spec 05 §1, §3, spec 10 §2: po połączeniu klient dostaje od razu pełny `state`, a po poleceniu
/// nowy `state` z jego skutkiem w ≤ 1 s.
#[test]
fn ws_po_poleceniu_nowy_state_w_1_s() {
    let (dir, db) = tmp_db("ws-state");
    let srv = Srv::start(&db);
    let a = srv.addr.clone();
    let mut ws = Ws::connect(&a);
    let first = ws.next(Duration::from_secs(3)).expect("pierwsza wiadomość po połączeniu");
    assert_eq!(first["t"], "state", "pierwsza wiadomość to pełny stan");
    assert!(first["state"]["sites"].as_array().is_some_and(|s| s.len() >= 11));
    // Po starcie plan dopiero się liczy; czekamy na uspokojenie, żeby nie pomylić wiadomości.
    while ws.next(Duration::from_millis(700)).is_some() {}
    let t = Instant::now();
    post_ok(&a, "/api/sites/1/status", "hq", json!({"avail": "limited", "lacking": [], "note": "ws-test"}));
    let got = loop {
        let m = ws.next(Duration::from_millis(1200).saturating_sub(t.elapsed())).expect("brak nowego state w 1 s po poleceniu");
        if m["t"] == "state" {
            let note = m["state"]["sites"].as_array().unwrap().iter().find(|s| s["id"] == 1).unwrap()["status"]["note"].clone();
            if note == "ws-test" {
                break m;
            }
        }
        assert!(t.elapsed() < Duration::from_millis(1200), "po poleceniu nie przyszedł state ze skutkiem polecenia w 1 s");
    };
    assert!(t.elapsed() <= Duration::from_secs(1), "state po poleceniu po {:?}", t.elapsed());
    assert!(got["state"]["rev"].as_u64().unwrap() > first["state"]["rev"].as_u64().unwrap());
    let _ = std::fs::remove_dir_all(&dir);
}

/// Spec 05 §3: nowy stan idzie do klientów także po zdarzeniu z telefonu (`/v1/sync`), w ≤ 1 s.
#[test]
fn ws_po_zdarzeniu_z_telefonu_nowy_state_w_1_s() {
    let (dir, db) = tmp_db("ws-sync");
    let srv = Srv::start(&db);
    let a = srv.addr.clone();
    let mut fac = Dev::new(Role::Facility, 1, hq_pub_of(&a), "P1");
    fac.sync(&a);
    let mut ws = Ws::connect(&a);
    ws.next(Duration::from_secs(3)).expect("stan początkowy");
    while ws.next(Duration::from_millis(700)).is_some() {}
    let t = Instant::now();
    fac.emit(Payload::Need(pb::NeedReported { site_id: 1, product: pb::Product::Water as i32, qty: 2, lasts_min: 600, life_threat: false, rate_per_h: 0, note: String::new(), supersedes_seq: 0 }));
    fac.sync(&a);
    loop {
        let m = ws.next(Duration::from_millis(1200).saturating_sub(t.elapsed())).expect("brak state po zdarzeniu z telefonu");
        if m["t"] == "state" && m["state"]["needs"].as_array().is_some_and(|n| !n.is_empty()) {
            break;
        }
        assert!(t.elapsed() < Duration::from_millis(1200));
    }
    assert!(t.elapsed() <= Duration::from_secs(1), "state po {:?}", t.elapsed());
    let _ = std::fs::remove_dir_all(&dir);
}

/// Spec 05 §4 (`WsMsg`): odrzucona fałszywka daje wiadomość `{t:"rejected", reason, via, at_ms}`.
#[test]
fn ws_wysyla_rejected_po_odrzuconej_falszywce() {
    let (dir, db) = tmp_db("ws-rej");
    let srv = Srv::start(&db);
    let a = srv.addr.clone();
    let mut ws = Ws::connect(&a);
    ws.next(Duration::from_secs(3)).expect("stan początkowy");
    post_ok(&a, "/api/demo/inject-fake", "hq", json!({"variant": "bad_sig"}));
    let t = Instant::now();
    let msg = loop {
        let m = ws.next(Duration::from_secs(2).saturating_sub(t.elapsed())).expect("brak wiadomości rejected w 2 s");
        if m["t"] == "rejected" {
            break m;
        }
    };
    assert_eq!(msg["reason"], "bad_signature");
    assert!(msg["via"].is_string() && msg["at_ms"].is_u64(), "{msg}");
    let _ = std::fs::remove_dir_all(&dir);
}

/// Spec 05 §1: „po każdej zmianie aktor publikuje nowy stan (nie częściej niż co 200 ms)”.
/// Seria szybkich poleceń nie może zalać klienta wiadomościami `state`.
#[test]
fn ws_state_nie_czesciej_niz_co_200_ms() {
    let (dir, db) = tmp_db("ws-rate");
    let srv = Srv::start(&db);
    let a = srv.addr.clone();
    let mut ws = Ws::connect(&a);
    ws.next(Duration::from_secs(3)).expect("stan początkowy");
    while ws.next(Duration::from_millis(700)).is_some() {}
    for i in 0..25 {
        post_ok(&a, "/api/announcements", "hq", json!({"text": format!("komunikat {i}"), "alarm": false}));
        post_ok(&a, "/api/sites/1/status", "hq", json!({"avail": "open", "lacking": [], "note": format!("n{i}")}));
    }
    let mut times: Vec<Instant> = vec![];
    let end = Instant::now() + Duration::from_millis(1500);
    while let Some(m) = ws.next(end.saturating_duration_since(Instant::now())) {
        if m["t"] == "state" {
            times.push(Instant::now());
        }
    }
    assert!(!times.is_empty());
    let gaps: Vec<u128> = times.windows(2).map(|w| w[1].duration_since(w[0]).as_millis()).collect();
    assert!(gaps.iter().all(|g| *g >= 120), "wiadomości state częściej niż co ~200 ms: odstępy {gaps:?} ms");
    let _ = std::fs::remove_dir_all(&dir);
}

// ───────────────────────── utrudnienia a trasy ─────────────────────────

/// Spec 05 §3, §5, spec 10 §2: „Zgłoszenie blokady przez `/api/obstructions` zmienia trasy w następnym planie”.
/// Blokujemy odcinek leżący na trasie z podpowiedzi; po przeliczeniu żadna trasa planu nie przechodzi
/// przez zablokowany odcinek, a obstrukcja ma `blocks_routing` i geometrię.
#[test]
fn blokada_odcinka_na_trasie_zmienia_trasy_w_nastepnym_planie() {
    let (dir, db) = tmp_db("block-route");
    let srv = Srv::start(&db);
    let a = srv.addr.clone();
    let (_fac, key) = critical_water_need(&a, hq_pub_of(&a));
    let st = state(&a);
    let it = plan_item(&st, &key).unwrap();
    let v = it["vehicle_id"].as_u64().unwrap();
    let route = st["plan"]["routes"].as_array().unwrap().iter().find(|r| r["vehicle_id"] == v).expect("trasa pojazdu").clone();
    let line: Vec<(f64, f64)> = route["line"].as_array().unwrap().iter().map(|p| (p[0].as_f64().unwrap(), p[1].as_f64().unwrap())).collect();
    assert!(line.len() > 4, "trasa po ulicach ma wiele wierzchołków");
    let old_plan_id = st["plan"]["id"].as_u64().unwrap();

    // Odcinek z trasy: para kolejnych wierzchołków, której środek przyciąga się dokładnie do tego odcinka.
    let g = graph();
    let same = |p: (f64, f64), q: (f64, f64)| (p.0 - q.0).abs() < 1e-6 && (p.1 - q.1).abs() < 1e-6;
    let mid_idx = line.len() / 2;
    let mut order: Vec<usize> = (0..line.len() - 1).collect();
    order.sort_by_key(|i| (*i as i64 - mid_idx as i64).abs());
    let (i, mid, ne) = order
        .iter()
        .find_map(|&i| {
            let mid = ((line[i].0 + line[i + 1].0) / 2.0, (line[i].1 + line[i + 1].1) / 2.0);
            let ne = g.nearest_edge(mid.0, mid.1);
            let [p, q] = g.edge_line(ne);
            ((same(p, line[i]) && same(q, line[i + 1])) || (same(q, line[i]) && same(p, line[i + 1]))).then_some((i, mid, ne))
        })
        .expect("odcinek trasy do zablokowania");
    let blocked_pair = (line[i], line[i + 1]);

    let r = post_ok(&a, "/api/obstructions", "hq", json!({"lat": mid.0, "lon": mid.1, "kind": "blocked", "passable": false}));
    assert_eq!(r["edge_id"].as_u64(), Some(ne as u64), "przyciągnięcie do najbliższego odcinka");
    let t = Instant::now();
    let st = poll("nowy plan po blokadzie", 10, || {
        let s = state(&a);
        (s["plan"]["id"].as_u64()? > old_plan_id && s["plan"]["computed_at_ms"].as_u64()? >= s["obstructions"].as_array()?.first()?["info"]["at_ms"].as_u64()?).then_some(s)
    });
    assert!(t.elapsed() < Duration::from_secs(5), "nowy plan po {:?}", t.elapsed());
    let ob = &st["obstructions"][0];
    assert_eq!(ob["blocks_routing"], true);
    assert!(ob["line"].as_array().unwrap().len() >= 2);
    for r in st["plan"]["routes"].as_array().unwrap() {
        let l: Vec<(f64, f64)> = r["line"].as_array().unwrap().iter().map(|p| (p[0].as_f64().unwrap(), p[1].as_f64().unwrap())).collect();
        for w in l.windows(2) {
            let on = (same(w[0], blocked_pair.0) && same(w[1], blocked_pair.1)) || (same(w[1], blocked_pair.0) && same(w[0], blocked_pair.1));
            assert!(!on, "trasa pojazdu {} nadal przechodzi przez zablokowany odcinek {ne}", r["vehicle_id"]);
        }
    }
    let _ = std::fs::remove_dir_all(&dir);
}

/// Spec 05 §3, §8, spec 10 §2: „blokada [mostu] zmienia kolejność” w `stock/sources`. Zablokowanie odcinka
/// na trasie najbliższego magazynu przesuwa go w kolejności zgodnie z grafem (czasy liczone z pominięciem
/// blokad). Odcinek wybiera wyrocznia na tym samym grafie, którego używa serwer.
#[test]
fn blokada_odcinka_zmienia_kolejnosc_w_stock_sources() {
    let (dir, db) = tmp_db("block-sources");
    let srv = Srv::start(&db);
    let a = srv.addr.clone();
    let sources = |a: &str| -> Vec<u64> {
        let (code, v) = json_req(a, "GET", "/api/stock/sources?product=food&to_site=2&qty=1", "hq", Value::Null);
        assert_eq!(code, 200, "{v}");
        v.as_array().unwrap().iter().map(|s| s["site_id"].as_u64().unwrap()).collect()
    };
    let before = sources(&a);
    assert_eq!(before.len(), 3, "żywność mają wszystkie trzy magazyny: {before:?}");

    // Wyrocznia: Szpital Dzieciątka Jezus (2), magazyny 10/11/12 ze scenariusza.
    let g = graph();
    let sc: Value = serde_json::from_slice(&std::fs::read(data_dir().join("scenario/warszawa.json")).unwrap()).unwrap();
    let pos = |id: u64| -> (f64, f64) {
        let s = sc["sites"].as_array().unwrap().iter().find(|s| s["id"] == id).unwrap();
        (s["lat"].as_f64().unwrap(), s["lon"].as_f64().unwrap())
    };
    let dest = g.nearest_node(pos(2).0, pos(2).1);
    let order_with = |blocked: &HashSet<u32>| -> Vec<u64> {
        let mut v: Vec<(u32, u64)> = [10u64, 11, 12].iter().map(|&w| (g.matrix(&[dest, g.nearest_node(pos(w).0, pos(w).1)], blocked)[1][0], w)).collect();
        v.sort();
        v.into_iter().map(|x| x.1).collect()
    };
    assert_eq!(order_with(&HashSet::new()), before, "kolejność serwera zgodna z grafem bez blokad");
    let first = before[0];
    let from = g.nearest_node(pos(first).0, pos(first).1);
    let route = g.route(from, dest, &HashSet::new()).expect("trasa najbliższego magazynu");
    let (mid, ne, after) = route
        .edges
        .iter()
        .find_map(|&e| {
            let l = g.edge_line(e);
            let mid = ((l[0].0 + l[1].0) / 2.0, (l[0].1 + l[1].1) / 2.0);
            let ne = g.nearest_edge(mid.0, mid.1);
            let o = order_with(&[ne].into_iter().collect());
            (o != before).then_some((mid, ne, o))
        })
        .expect("odcinek, którego blokada zmienia kolejność magazynów");
    let r = post_ok(&a, "/api/obstructions", "hq", json!({"lat": mid.0, "lon": mid.1, "kind": "bridge_out", "passable": false}));
    assert_eq!(r["edge_id"].as_u64(), Some(ne as u64));
    let now = sources(&a);
    assert_ne!(now, before, "blokada odcinka {ne} na trasie magazynu {first} nie zmieniła kolejności");
    assert_eq!(now, after, "kolejność po blokadzie zgodna z grafem");
    let _ = std::fs::remove_dir_all(&dir);
}
