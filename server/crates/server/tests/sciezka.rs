//! Test integracyjny: prawdziwy proces `sz-server` i klient podpisujący zdarzenia kluczami demo.
//! Przechodzi kroki 1–7 i 10–12 scenariusza E2E ze spec 10 §4 (bez symulatora):
//! potrzeba → plan → oferta → odmowa → przeliczenie → propozycja → potwierdzenie → dostawa → zamknięcie.

use std::io::{Read, Write};
use std::net::{SocketAddr, TcpListener, TcpStream};
use std::path::PathBuf;
use std::process::{Child, Command, Stdio};
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

use prost::Message;
use serde_json::{json, Value};
use sz_core::pb;
use sz_core::{demo_seed, Keypair, Payload, Role, Trust, Verified};
use sz_sync::{MemStore, Node, SyncClient};

const SEED: &str = "sztafeta-bhl-2026";

fn now_ms() -> u64 {
    SystemTime::now().duration_since(UNIX_EPOCH).unwrap().as_millis() as u64
}

fn data_dir() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../../data")
}

// ───────────────────────── HTTP ─────────────────────────

fn http(addr: &str, method: &str, path: &str, actor: Option<&str>, ctype: &str, body: &[u8]) -> (u16, Vec<u8>) {
    let mut s = TcpStream::connect(addr).expect("połączenie z serwerem");
    s.set_read_timeout(Some(Duration::from_secs(20))).unwrap();
    let mut head = format!("{method} {path} HTTP/1.1\r\nHost: x\r\nConnection: close\r\nContent-Length: {}\r\n", body.len());
    if let Some(a) = actor {
        head.push_str(&format!("X-Actor: {a}\r\n"));
    }
    if !body.is_empty() {
        head.push_str(&format!("Content-Type: {ctype}\r\n"));
    }
    head.push_str("\r\n");
    s.write_all(head.as_bytes()).unwrap();
    s.write_all(body).unwrap();
    let mut buf = Vec::new();
    s.read_to_end(&mut buf).unwrap();
    let split = buf.windows(4).position(|w| w == b"\r\n\r\n").expect("koniec nagłówków") + 4;
    let hdr = String::from_utf8_lossy(&buf[..split]).to_lowercase();
    let status: u16 = hdr.split_whitespace().nth(1).unwrap().parse().unwrap();
    let raw = &buf[split..];
    let body = if hdr.contains("transfer-encoding: chunked") { dechunk(raw) } else { raw.to_vec() };
    (status, body)
}

fn dechunk(mut b: &[u8]) -> Vec<u8> {
    let mut out = Vec::new();
    loop {
        let Some(p) = b.windows(2).position(|w| w == b"\r\n") else { break };
        let n = usize::from_str_radix(std::str::from_utf8(&b[..p]).unwrap().trim(), 16).unwrap_or(0);
        if n == 0 {
            break;
        }
        out.extend_from_slice(&b[p + 2..p + 2 + n]);
        b = &b[p + 2 + n + 2..];
    }
    out
}

fn json_req(addr: &str, method: &str, path: &str, actor: &str, body: Value) -> (u16, Value) {
    let bytes = if body.is_null() { Vec::new() } else { serde_json::to_vec(&body).unwrap() };
    let (st, resp) = http(addr, method, path, Some(actor), "application/json", &bytes);
    (st, serde_json::from_slice(&resp).unwrap_or(Value::Null))
}

fn post_ok(addr: &str, path: &str, actor: &str, body: Value) -> Value {
    let (st, v) = json_req(addr, "POST", path, actor, body);
    assert_eq!(st, 200, "POST {path} -> {st}: {v}");
    assert_eq!(v["ok"], true, "{v}");
    v
}

fn state(addr: &str) -> Value {
    let (st, body) = http(addr, "GET", "/api/state", None, "", &[]);
    assert_eq!(st, 200);
    serde_json::from_slice(&body).unwrap()
}

fn poll<T>(what: &str, secs: u64, mut f: impl FnMut() -> Option<T>) -> T {
    let t = Instant::now();
    loop {
        if let Some(x) = f() {
            return x;
        }
        assert!(t.elapsed() < Duration::from_secs(secs), "przekroczono czas oczekiwania: {what}");
        std::thread::sleep(Duration::from_millis(100));
    }
}

// ───────────────────────── proces serwera ─────────────────────────

struct Srv {
    child: Child,
    addr: String,
}

impl Srv {
    fn start(db: &std::path::Path) -> Srv {
        let port = TcpListener::bind("127.0.0.1:0").unwrap().local_addr().unwrap().port();
        let addr = SocketAddr::from(([127, 0, 0, 1], port)).to_string();
        let child = Command::new(env!("CARGO_BIN_EXE_sz-server"))
            .args(["--listen", &addr, "--planner-ms", "400"])
            .arg("--db")
            .arg(db)
            .arg("--data")
            .arg(data_dir())
            .arg("--web")
            .arg(db.with_file_name("brak-panelu"))
            .env("RUST_LOG", "warn")
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .spawn()
            .expect("start sz-server");
        let srv = Srv { child, addr };
        poll("start serwera", 30, || {
            TcpStream::connect(&srv.addr).ok().and_then(|_| {
                let (st, _) = http(&srv.addr, "GET", "/v1/bootstrap", None, "", &[]);
                (st == 200).then_some(())
            })
        });
        srv
    }
}

impl Drop for Srv {
    fn drop(&mut self) {
        let _ = self.child.kill();
        let _ = self.child.wait();
    }
}

// ───────────────────────── urządzenie ─────────────────────────

struct Dev {
    node: Node,
    client: SyncClient,
    kp: Keypair,
    sent: Vec<Verified>,
}

impl Dev {
    fn new(role: Role, subject: u32, hq_pub: [u8; 32], label: &str) -> Dev {
        let kp = Keypair::from_seed(demo_seed(SEED, role, subject));
        let mut device = [0u8; 8];
        device[..4].copy_from_slice(&subject.to_le_bytes());
        device[7] = role as u8;
        Dev { node: Node::new(Trust::new(hq_pub), Box::new(MemStore::new()), device, label), client: SyncClient::new(), kp, sent: vec![] }
    }

    fn emit(&mut self, p: Payload) {
        let v = self.node.emit(&self.kp, p, now_ms());
        self.sent.push(v);
    }

    /// Synchronizacja z serwerem aż do zbieżności (jak brama w telefonie).
    fn sync(&mut self, addr: &str) {
        for _ in 0..8 {
            let req = self.client.build_request(&mut self.node, now_ms());
            let (st, body) = http(addr, "POST", "/v1/sync", None, "application/x-protobuf", &req.encode_to_vec());
            assert_eq!(st, 200, "sync: {}", String::from_utf8_lossy(&body));
            let resp = pb::SyncResponse::decode(body.as_slice()).unwrap();
            if !self.client.apply_response(&mut self.node, resp, now_ms()) {
                return;
            }
        }
        panic!("synchronizacja nie doszła do zbieżności");
    }

    fn proposals(&self) -> Vec<pb::Proposal> {
        let mut out = Vec::new();
        self.node.store.replay(&mut |e| {
            if let Payload::Proposal(p) = &e.v.payload {
                out.push(p.clone());
            }
        });
        out
    }
}

fn order_json(st: &Value, id: u64) -> Value {
    st["orders"].as_array().unwrap().iter().find(|o| o["id"] == id).cloned().unwrap_or(Value::Null)
}

fn stock_row(st: &Value, site: u64, product: &str) -> Value {
    st["stock"].as_array().unwrap().iter().find(|r| r["site_id"] == site && r["product"] == product).cloned().unwrap_or(Value::Null)
}

/// Stan bez pól, które z założenia zmieniają się po restarcie (spec 05 §6) albo pochodzą z podpowiedzi planu.
fn normalized(mut st: Value) -> Value {
    let o = st.as_object_mut().unwrap();
    for k in ["now_ms", "rev", "plan", "feed", "devices", "stats", "forecasts"] {
        o.remove(k);
    }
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

#[test]
fn sciezka_od_potrzeby_do_zamkniecia() {
    let dir = std::env::temp_dir().join(format!("sz-e2e-{}-{}", std::process::id(), now_ms()));
    std::fs::create_dir_all(&dir).unwrap();
    let db = dir.join("sz.db");
    let mut srv = Srv::start(&db);
    let addr = srv.addr.clone();

    // 1. Start ze scenariusza: punkty, pojazdy, magazyny w stanie; prognozy policzone.
    let st = state(&addr);
    assert!(st["sites"].as_array().unwrap().len() >= 11);
    assert_eq!(st["vehicles"].as_array().unwrap().len(), 6);
    assert!(!st["stock"].as_array().unwrap().is_empty());
    assert!(st["forecasts"].as_array().unwrap().iter().any(|f| f["subject"] == "warehouse"));
    let (_, boot) = json_req(&addr, "GET", "/v1/bootstrap", "hq", Value::Null);
    let mut hq_pub = [0u8; 32];
    hq_pub.copy_from_slice(&hex::decode(boot["hq_pubkey"].as_str().unwrap()).unwrap());

    // 2. Placówka zgłasza potrzebę krytyczną; sesja z serwerem.
    let mut fac = Dev::new(Role::Facility, 1, hq_pub, "Telefon placówki 1");
    fac.sync(&addr); // pobranie nadań
    fac.emit(Payload::Need(pb::NeedReported {
        site_id: 1,
        product: pb::Product::Water as i32,
        qty: 6,
        lasts_min: 90,
        life_threat: true,
        rate_per_h: 0,
        note: "brak wody pitnej".into(),
        supersedes_seq: 0,
    }));
    let t0 = Instant::now();
    fac.sync(&addr);
    let st = poll("potrzeba w stanie", 5, || {
        let s = state(&addr);
        (!s["needs"].as_array().unwrap().is_empty()).then_some(s)
    });
    let need = &st["needs"][0];
    assert_eq!(need["info"]["via"], "http");
    assert_eq!(need["state"], "open");
    let events_before = st["stats"]["events_total"].as_u64().unwrap();
    assert!(st["stats"]["json_equiv_bytes"].as_u64().unwrap() > 0);

    // 3. Planista: podpowiedź w ≤ 3 s, z wyjaśnieniem.
    let plan = poll("plan z pozycją dla potrzeby", 6, || {
        let s = state(&addr);
        let p = s["plan"].clone();
        (p.is_object() && p["items"].as_array().is_some_and(|i| !i.is_empty())).then_some(p)
    });
    assert!(t0.elapsed() < Duration::from_secs(3), "podpowiedź po {:?}", t0.elapsed());
    let item = &plan["items"][0];
    assert!(item["key"].as_str().unwrap().starts_with("need:"));
    assert!(!item["why"].as_str().unwrap().is_empty());
    assert!(plan["routes"].as_array().unwrap().iter().any(|r| r["line"].as_array().is_some_and(|l| l.len() > 1)), "linie tras po ulicach");
    let key = item["key"].as_str().unwrap().to_string();
    let from_site = item["from_site"].as_u64().unwrap();
    let before = stock_row(&st, from_site, "water");

    // 4. Sztab zatwierdza (dwa razy tę samą pozycję): jedno zlecenie `offered`, rezerwacja.
    post_ok(&addr, "/api/plan/approve", "hq", json!({"keys": [key.clone()]}));
    post_ok(&addr, "/api/plan/approve", "hq", json!({"keys": [key.clone()]}));
    let st = state(&addr);
    assert_eq!(st["orders"].as_array().unwrap().len(), 1, "dwukrotne zatwierdzenie = jedno zlecenie");
    let order = st["orders"][0].clone();
    let oid = order["id"].as_u64().unwrap();
    assert_eq!(order["state"], "offered");
    assert_eq!(stock_row(&st, from_site, "water")["reserved"], 6);
    assert_eq!(stock_row(&st, from_site, "water")["available"].as_u64().unwrap(), before["available"].as_u64().unwrap() - 6);
    let offer1 = st["offers"][0].clone();
    assert_eq!(offer1["state"], "pending");
    let c1 = offer1["carrier_id"].as_u64().unwrap();

    // Cudza firma nie odpowie na ofertę (403).
    let other = if c1 == 1 { 2 } else { 1 };
    let (code, _) = json_req(&addr, "POST", &format!("/api/offers/{}/answer", offer1["id"]), &format!("carrier:{other}"), json!({"accept": true}));
    assert_eq!(code, 403);

    // 5. Firma odmawia → nowa oferta dla innego przewoźnika bez kliknięcia, wpis w kanale.
    post_ok(&addr, &format!("/api/offers/{}/answer", offer1["id"]), &format!("carrier:{c1}"), json!({"accept": false}));
    let t1 = Instant::now();
    let st = poll("nowa oferta po odmowie", 8, || {
        let s = state(&addr);
        let o = s["offers"].as_array().unwrap().iter().find(|o| o["state"] == "pending").cloned();
        o.map(|o| (s, o))
    });
    assert!(t1.elapsed() < Duration::from_secs(3), "nowa oferta po {:?}", t1.elapsed());
    let (st, offer2) = st;
    let c2 = offer2["carrier_id"].as_u64().unwrap();
    assert_ne!(c1, c2);
    assert!(st["feed"].as_array().unwrap().iter().any(|f| f["text"].as_str().unwrap().contains("odmówił") && f["text"].as_str().unwrap().contains("→ oferta dla")), "{}", st["feed"]);
    assert_eq!(stock_row(&st, offer2["from_site"].as_u64().unwrap(), "water")["reserved"], 6);

    // Fałszywki (krok 9): trzy odrzucenia w licznikach, żadna nie trafia do stanu.
    let n_events = st["stats"]["events_total"].as_u64().unwrap();
    for v in ["bad_sig", "unknown_author", "unauthorized"] {
        post_ok(&addr, "/api/demo/inject-fake", "hq", json!({"variant": v}));
    }
    let st = state(&addr);
    let rej = &st["stats"]["rejected"];
    assert_eq!((rej["bad_signature"].as_u64(), rej["unknown_author"].as_u64(), rej["unauthorized"].as_u64()), (Some(1), Some(1), Some(1)));
    assert_eq!(st["stats"]["events_total"].as_u64().unwrap(), n_events);

    // 6. Druga firma akceptuje; kierowca offline: propozycja czeka, kolejka pusta.
    post_ok(&addr, &format!("/api/offers/{}/answer", offer2["id"]), &format!("carrier:{c2}"), json!({"accept": true}));
    let vid = offer2["vehicle_id"].as_u64().unwrap();
    let st = poll("zlecenie awaiting_driver", 5, || {
        let s = state(&addr);
        (order_json(&s, oid)["state"] == "awaiting_driver").then_some(s)
    });
    let veh = st["vehicles"].as_array().unwrap().iter().find(|v| v["id"] == vid).unwrap().clone();
    assert_eq!(veh["queue"].as_array().unwrap().len(), 0);
    assert_eq!(veh["pending"], json!([oid]));

    // 7. Kierowca łączy się i przyjmuje (kody Why dochodzą w propozycji).
    let mut drv = Dev::new(Role::Driver, vid as u32, hq_pub, "Telefon kierowcy");
    drv.sync(&addr);
    let props = drv.proposals();
    let prop = props.iter().find(|p| p.order_id as u64 == oid && p.kind == pb::ProposalKind::Add as i32).expect("propozycja ADD");
    assert_eq!(prop.vehicle_id as u64, vid);
    assert!(prop.why.as_ref().is_some_and(|w| w.code != 0), "kody Why z planu");
    drv.emit(Payload::ProposalAnswer(pb::ProposalAnswer { proposal_id: prop.proposal_id, accept: true }));
    drv.sync(&addr);
    let st = poll("confirmed", 5, || {
        let s = state(&addr);
        (order_json(&s, oid)["state"] == "confirmed").then_some(s)
    });
    let veh = st["vehicles"].as_array().unwrap().iter().find(|v| v["id"] == vid).unwrap().clone();
    assert_eq!(veh["queue"], json!([oid]));

    // 10. Odebrano, dostarczono, placówka potwierdza.
    let src = order_json(&st, oid)["from_site"].as_u64().unwrap();
    let qty_before = stock_row(&st, src, "water")["qty"].as_u64().unwrap();
    drv.emit(Payload::OrderProgress(pb::OrderProgress { order_id: oid as u32, stage: pb::Stage::PickedUp as i32 }));
    drv.sync(&addr);
    let st = poll("picked_up", 5, || {
        let s = state(&addr);
        (order_json(&s, oid)["state"] == "picked_up").then_some(s)
    });
    assert_eq!(stock_row(&st, src, "water")["qty"].as_u64().unwrap(), qty_before - 6);
    assert_eq!(stock_row(&st, src, "water")["reserved"], 0);
    drv.emit(Payload::OrderProgress(pb::OrderProgress { order_id: oid as u32, stage: pb::Stage::Delivered as i32 }));
    drv.sync(&addr);
    poll("delivered", 5, || (order_json(&state(&addr), oid)["state"] == "delivered").then_some(()));
    fac.emit(Payload::DeliveryConfirmed(pb::DeliveryConfirmed { order_id: oid as u32, qty_received: 6, lasts_min: 240 }));
    fac.sync(&addr);
    let st = poll("closed", 5, || {
        let s = state(&addr);
        (order_json(&s, oid)["state"] == "closed").then_some(s)
    });
    assert_eq!(st["needs"][0]["state"], "delivered");

    // 11. Restart serwera: stan identyczny (bez now_ms i rev), liczniki zdarzeń z dziennika.
    let before = normalized(st.clone());
    let total = st["stats"]["events_total"].as_u64().unwrap();
    assert!(total > events_before);
    let _ = srv.child.kill();
    let _ = srv.child.wait();
    drop(srv);
    let srv2 = Srv::start(&db);
    let st2 = state(&srv2.addr);
    assert_eq!(normalized(st2.clone()), before, "stan po restarcie różni się od stanu sprzed");
    assert_eq!(st2["stats"]["events_total"].as_u64().unwrap(), total);

    // 12. Ta sama paczka zdarzeń trzy razy: events_total bez zmian.
    let raws: Vec<_> = fac.sent.iter().chain(drv.sent.iter()).map(|v| v.raw.clone()).collect();
    for i in 0..3 {
        let req = pb::SyncRequest {
            hello: Some(pb::Hello { proto: 1, device: vec![i as u8; 8], label: format!("brama {i}"), dict: sz_sync::DICT_VERSION, ..Default::default() }),
            batch: Some(sz_sync::encode_batch(&raws, sz_sync::DICT_VERSION)),
            ..Default::default()
        };
        let (code, _) = http(&srv2.addr, "POST", "/v1/sync", None, "application/x-protobuf", &req.encode_to_vec());
        assert_eq!(code, 200);
    }
    let st3 = state(&srv2.addr);
    assert_eq!(st3["stats"]["events_total"].as_u64().unwrap(), total);
    assert_eq!(normalized(st3), before);
    let _ = std::fs::remove_dir_all(&dir);
}
