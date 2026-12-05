//! Wspólne pomocniki testów integracyjnych `sz-server`: prawdziwy proces serwera, HTTP, WebSocket
//! i urządzenie podpisujące zdarzenia kluczami demo (wzór: `sciezka.rs`).
//! Każdy test dostaje własny port i własną bazę tymczasową.

#![allow(dead_code)]

use std::io::{Read, Write};
use std::net::{SocketAddr, TcpListener, TcpStream};
use std::path::{Path, PathBuf};
use std::process::{Child, Command, Stdio};
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

use prost::Message;
use serde_json::{json, Value};
use sz_core::pb;
use sz_core::{demo_seed, Keypair, Payload, Role, Trust, Verified};
use sz_sync::{MemStore, Node, SyncClient};

pub const SEED: &str = "sztafeta-bhl-2026";

pub fn now_ms() -> u64 {
    SystemTime::now().duration_since(UNIX_EPOCH).unwrap().as_millis() as u64
}

pub fn data_dir() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../../data")
}

pub fn tmp_db(tag: &str) -> (PathBuf, PathBuf) {
    let dir = std::env::temp_dir().join(format!("sz-e2e-{tag}-{}-{}", std::process::id(), now_ms()));
    std::fs::create_dir_all(&dir).unwrap();
    (dir.clone(), dir.join("sz.db"))
}

// ───────────────────────── HTTP ─────────────────────────

pub fn http(addr: &str, method: &str, path: &str, actor: Option<&str>, ctype: &str, body: &[u8]) -> (u16, Vec<u8>) {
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

pub fn json_req(addr: &str, method: &str, path: &str, actor: &str, body: Value) -> (u16, Value) {
    let bytes = if body.is_null() { Vec::new() } else { serde_json::to_vec(&body).unwrap() };
    let (st, resp) = http(addr, method, path, Some(actor), "application/json", &bytes);
    (st, serde_json::from_slice(&resp).unwrap_or(Value::Null))
}

pub fn post_ok(addr: &str, path: &str, actor: &str, body: Value) -> Value {
    let (st, v) = json_req(addr, "POST", path, actor, body);
    assert_eq!(st, 200, "POST {path} -> {st}: {v}");
    assert_eq!(v["ok"], true, "{v}");
    v
}

pub fn state(addr: &str) -> Value {
    let (st, body) = http(addr, "GET", "/api/state", None, "", &[]);
    assert_eq!(st, 200);
    serde_json::from_slice(&body).unwrap()
}

pub fn poll<T>(what: &str, secs: u64, mut f: impl FnMut() -> Option<T>) -> T {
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

pub struct Srv {
    pub child: Child,
    pub addr: String,
}

impl Srv {
    pub fn start(db: &Path) -> Srv {
        Srv::start_with(db, &[])
    }

    /// `extra`: dodatkowe flagi CLI (np. `["--auto-reoffer", "false"]`).
    pub fn start_with(db: &Path, extra: &[&str]) -> Srv {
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
            .args(extra)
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

    /// Twarde zatrzymanie procesu (bez łagodnego zamknięcia): dziennik musi wystarczyć.
    pub fn stop(mut self) {
        let _ = self.child.kill();
        let _ = self.child.wait();
    }
}

impl Drop for Srv {
    fn drop(&mut self) {
        let _ = self.child.kill();
        let _ = self.child.wait();
    }
}

pub fn hq_pub_of(addr: &str) -> [u8; 32] {
    let (_, boot) = json_req(addr, "GET", "/v1/bootstrap", "hq", Value::Null);
    let mut k = [0u8; 32];
    k.copy_from_slice(&hex::decode(boot["hq_pubkey"].as_str().unwrap()).unwrap());
    k
}

// ───────────────────────── urządzenie ─────────────────────────

pub struct Dev {
    pub node: Node,
    pub client: SyncClient,
    pub kp: Keypair,
    pub sent: Vec<Verified>,
    /// Rodzaje ładunków ze wszystkich odpowiedzi `/v1/sync` odebranych przez to urządzenie (surowo, przed filtrem `Node`).
    pub received: Vec<Payload>,
}

impl Dev {
    pub fn new(role: Role, subject: u32, hq_pub: [u8; 32], label: &str) -> Dev {
        let kp = Keypair::from_seed(demo_seed(SEED, role, subject));
        let mut device = [0u8; 8];
        device[..4].copy_from_slice(&subject.to_le_bytes());
        device[7] = role as u8;
        Dev::with_key(kp, device, hq_pub, label)
    }

    pub fn with_key(kp: Keypair, device: [u8; 8], hq_pub: [u8; 32], label: &str) -> Dev {
        Dev {
            node: Node::new(Trust::new(hq_pub), Box::new(MemStore::new()), device, label),
            client: SyncClient::new(),
            kp,
            sent: vec![],
            received: vec![],
        }
    }

    pub fn emit(&mut self, p: Payload) {
        let v = self.node.emit(&self.kp, p, now_ms());
        self.sent.push(v);
    }

    /// Synchronizacja z serwerem aż do zbieżności (jak brama w telefonie).
    pub fn sync(&mut self, addr: &str) {
        for _ in 0..8 {
            let req = self.client.build_request(&mut self.node, now_ms());
            let (st, body) = http(addr, "POST", "/v1/sync", None, "application/x-protobuf", &req.encode_to_vec());
            assert_eq!(st, 200, "sync: {}", String::from_utf8_lossy(&body));
            let resp = pb::SyncResponse::decode(body.as_slice()).unwrap();
            if let Some(b) = &resp.batch {
                for ev in sz_sync::decode_batch(b).unwrap_or_default() {
                    if let Ok(body) = pb::EventBody::decode(ev.body.as_slice()) {
                        if let Some(p) = body.payload {
                            self.received.push(p);
                        }
                    }
                }
            }
            if !self.client.apply_response(&mut self.node, resp, now_ms()) {
                return;
            }
        }
        panic!("synchronizacja nie doszła do zbieżności");
    }

    pub fn proposals(&self) -> Vec<pb::Proposal> {
        let mut out = Vec::new();
        self.node.store.replay(&mut |e| {
            if let Payload::Proposal(p) = &e.v.payload {
                out.push(p.clone());
            }
        });
        out
    }
}

// ───────────────────────── skróty do stanu ─────────────────────────

pub fn arr<'a>(v: &'a Value, k: &str) -> &'a Vec<Value> {
    v[k].as_array().unwrap_or_else(|| panic!("pole {k} nie jest tablicą"))
}

pub fn order_json(st: &Value, id: u64) -> Value {
    arr(st, "orders").iter().find(|o| o["id"] == id).cloned().unwrap_or(Value::Null)
}

pub fn vehicle_json(st: &Value, id: u64) -> Value {
    arr(st, "vehicles").iter().find(|v| v["id"] == id).cloned().unwrap_or(Value::Null)
}

pub fn stock_row(st: &Value, site: u64, product: &str) -> Value {
    arr(st, "stock").iter().find(|r| r["site_id"] == site && r["product"] == product).cloned().unwrap_or(Value::Null)
}

pub fn pending_offers(st: &Value) -> Vec<Value> {
    arr(st, "offers").iter().filter(|o| o["state"] == "pending").cloned().collect()
}

pub fn plan_item(st: &Value, key: &str) -> Option<Value> {
    st["plan"]["items"].as_array()?.iter().find(|i| i["key"] == key).cloned()
}

pub fn feed_texts(st: &Value) -> Vec<String> {
    arr(st, "feed").iter().map(|f| f["text"].as_str().unwrap_or("").to_string()).collect()
}

/// Stan bez pól, które z założenia zmieniają się po restarcie albo pochodzą z podpowiedzi planu
/// (spec 05 §6: podpowiedź planu nie jest zapisywana; `now_ms` i `rev` z definicji pomijane).
/// Zostawia `feed` (zob. `normalized_bez_feed`).
pub fn normalized(mut st: Value) -> Value {
    let o = st.as_object_mut().unwrap();
    for k in ["now_ms", "rev", "plan", "devices", "forecasts"] {
        o.remove(k);
    }
    if let Some(s) = o.get_mut("stats").and_then(Value::as_object_mut) {
        for k in ["bytes_in", "bytes_out", "raw_bytes", "rejected"] {
            s.remove(k);
        }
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

pub fn normalized_bez_feed(st: Value) -> Value {
    let mut st = normalized(st);
    st.as_object_mut().unwrap().remove("feed");
    st
}

/// Placówka zgłasza potrzebę (jak telefon), sztab dostaje ją w stanie.
pub fn report_need(fac: &mut Dev, addr: &str, site: u32, product: pb::Product, qty: u32, lasts_min: u32, life_threat: bool) {
    fac.emit(Payload::Need(pb::NeedReported {
        site_id: site,
        product: product as i32,
        qty,
        lasts_min,
        life_threat,
        rate_per_h: 0,
        note: String::new(),
        supersedes_seq: 0,
    }));
    fac.sync(addr);
}

/// Czeka na podpowiedź planu z pozycją o danym kluczu i zwraca (stan, pozycja).
pub fn wait_plan_item(addr: &str, key_pred: impl Fn(&str) -> bool, secs: u64) -> (Value, Value) {
    poll("pozycja planu", secs, || {
        let s = state(addr);
        let it = s["plan"]["items"].as_array()?.iter().find(|i| key_pred(i["key"].as_str().unwrap_or(""))).cloned()?;
        Some((s, it))
    })
}

// ───────────────────────── WebSocket (klient minimalny) ─────────────────────────

pub struct Ws {
    s: TcpStream,
    buf: Vec<u8>,
}

impl Ws {
    pub fn connect(addr: &str) -> Ws {
        let mut s = TcpStream::connect(addr).expect("połączenie z serwerem");
        let req = "GET /api/ws HTTP/1.1\r\nHost: x\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\nSec-WebSocket-Version: 13\r\n\r\n";
        s.write_all(req.as_bytes()).unwrap();
        s.set_read_timeout(Some(Duration::from_millis(50))).unwrap();
        let mut buf = Vec::new();
        let t = Instant::now();
        let split = loop {
            let mut tmp = [0u8; 4096];
            match s.read(&mut tmp) {
                Ok(0) => panic!("serwer zamknął połączenie przy handshake WebSocket"),
                Ok(n) => buf.extend_from_slice(&tmp[..n]),
                Err(_) => {}
            }
            if let Some(p) = buf.windows(4).position(|w| w == b"\r\n\r\n") {
                break p + 4;
            }
            assert!(t.elapsed() < Duration::from_secs(5), "brak odpowiedzi na handshake WebSocket");
        };
        let head = String::from_utf8_lossy(&buf[..split]).to_string();
        assert!(head.starts_with("HTTP/1.1 101"), "handshake WebSocket: {head}");
        buf.drain(..split);
        Ws { s, buf }
    }

    /// Następna wiadomość tekstowa (JSON) albo `None` po upływie `wait`.
    pub fn next(&mut self, wait: Duration) -> Option<Value> {
        let end = Instant::now() + wait;
        let mut msg: Vec<u8> = Vec::new();
        loop {
            if let Some((fin, op, payload, used)) = parse_frame(&self.buf) {
                self.buf.drain(..used);
                match op {
                    0x1 | 0x0 => {
                        msg.extend_from_slice(&payload);
                        if fin {
                            return serde_json::from_slice(&msg).ok();
                        }
                    }
                    0x8 => return None,
                    _ => {}
                }
                continue;
            }
            if Instant::now() >= end {
                return None;
            }
            let mut tmp = [0u8; 65536];
            match self.s.read(&mut tmp) {
                Ok(0) => return None,
                Ok(n) => self.buf.extend_from_slice(&tmp[..n]),
                Err(_) => {}
            }
        }
    }
}

fn parse_frame(b: &[u8]) -> Option<(bool, u8, Vec<u8>, usize)> {
    if b.len() < 2 {
        return None;
    }
    let fin = b[0] & 0x80 != 0;
    let op = b[0] & 0x0f;
    let masked = b[1] & 0x80 != 0;
    let mut len = (b[1] & 0x7f) as usize;
    let mut i = 2;
    if len == 126 {
        if b.len() < 4 {
            return None;
        }
        len = u16::from_be_bytes([b[2], b[3]]) as usize;
        i = 4;
    } else if len == 127 {
        if b.len() < 10 {
            return None;
        }
        len = u64::from_be_bytes(b[2..10].try_into().unwrap()) as usize;
        i = 10;
    }
    let mask = if masked {
        if b.len() < i + 4 {
            return None;
        }
        let m = [b[i], b[i + 1], b[i + 2], b[i + 3]];
        i += 4;
        Some(m)
    } else {
        None
    };
    if b.len() < i + len {
        return None;
    }
    let mut payload = b[i..i + len].to_vec();
    if let Some(m) = mask {
        for (k, x) in payload.iter_mut().enumerate() {
            *x ^= m[k % 4];
        }
    }
    Some((fin, op, payload, i + len))
}

// ───────────────────────── zlecenia: skróty ─────────────────────────

/// Potrzeba krytyczna placówki 1 na wodę (jak w `sciezka.rs`), czeka na pozycję planu i zwraca klucz.
pub fn critical_water_need(addr: &str, hq: [u8; 32]) -> (Dev, String) {
    let mut fac = Dev::new(Role::Facility, 1, hq, "Telefon placówki 1");
    fac.sync(addr);
    report_need(&mut fac, addr, 1, pb::Product::Water, 6, 90, true);
    let (_, it) = wait_plan_item(addr, |k| k.starts_with("need:"), 8);
    let key = it["key"].as_str().unwrap().to_string();
    (fac, key)
}

pub fn answer(addr: &str, offer_id: u64, carrier: u64, accept: bool) -> (u16, Value) {
    json_req(addr, "POST", &format!("/api/offers/{offer_id}/answer"), &format!("carrier:{carrier}"), json!({ "accept": accept }))
}
