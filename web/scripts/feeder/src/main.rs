//! sz-feeder: mały klient podpisujący zdarzenia kluczami demo i wysyłający je przez `POST /v1/sync`.
//! Zastępuje symulator (sz-sim, jeszcze szkielet) przy ręcznym przejściu panelu. Każde wywołanie to jedno urządzenie:
//! najpierw synchronizacja (pobranie własnych nadań i zleceń), potem zdarzenie, potem synchronizacja.
//!
//! Użycie (`cargo run --manifest-path web/scripts/feeder/Cargo.toml -- [--server H:P] <polecenie>`, domyślnie 127.0.0.1:8090):
//!   need <site> <water|food|meds|fuel|blankets|generator> <qty> <lasts_min> <life_threat 0|1> [uwaga]
//!   accept <vehicle> <order>              kierowca przyjmuje propozycję dla zlecenia
//!   progress <vehicle> <order> <picked|delivered>
//!   confirm <site> <order> <qty>          placówka potwierdza dostawę
//!   mesh <site> <vehicle>                 raporty przeskoków mesh: placówka → mieszkaniec → brama → serwer
//!   hello                                 tylko synchronizacja z urządzenia „brama” (przeskok HTTP)

use std::io::{Read, Write};
use std::net::TcpStream;
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use prost::Message;
use serde_json::Value;
use sz_core::pb;
use sz_core::{demo_seed, Keypair, Payload, Role, Trust};
use sz_sync::{MemStore, Node, SyncClient};

const SEED: &str = "sztafeta-bhl-2026";

fn now_ms() -> u64 {
    SystemTime::now().duration_since(UNIX_EPOCH).unwrap().as_millis() as u64
}

fn http(addr: &str, method: &str, path: &str, ctype: &str, body: &[u8]) -> (u16, Vec<u8>) {
    let mut s = TcpStream::connect(addr).expect("połączenie z serwerem");
    s.set_read_timeout(Some(Duration::from_secs(20))).unwrap();
    let mut head = format!("{method} {path} HTTP/1.1\r\nHost: x\r\nConnection: close\r\nContent-Length: {}\r\n", body.len());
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

struct Dev {
    node: Node,
    client: SyncClient,
    kp: Keypair,
    device: [u8; 8],
    extra_hops: Vec<pb::HopReport>,
}

impl Dev {
    fn new(role: Role, subject: u32, hq_pub: [u8; 32], label: &str) -> Dev {
        let kp = Keypair::from_seed(demo_seed(SEED, role, subject));
        let mut device = [0u8; 8];
        device[..4].copy_from_slice(&subject.to_le_bytes());
        device[7] = role as u8;
        Dev { node: Node::new(Trust::new(hq_pub), Box::new(MemStore::new()), device, label), client: SyncClient::new(), kp, device, extra_hops: vec![] }
    }

    fn emit(&mut self, p: Payload) {
        self.node.emit(&self.kp, p, now_ms());
    }

    fn sync(&mut self, addr: &str) {
        for i in 0..8 {
            let mut req = self.client.build_request(&mut self.node, now_ms());
            if i == 0 {
                req.hops.append(&mut self.extra_hops);
            }
            let (st, body) = http(addr, "POST", "/v1/sync", "application/x-protobuf", &req.encode_to_vec());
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

fn product(s: &str) -> i32 {
    match s {
        "water" => pb::Product::Water as i32,
        "food" => pb::Product::Food as i32,
        "meds" => pb::Product::Meds as i32,
        "fuel" => pb::Product::Fuel as i32,
        "blankets" => pb::Product::Blankets as i32,
        "generator" => pb::Product::Generator as i32,
        _ => panic!("nieznany produkt {s}"),
    }
}

fn hq_pub(addr: &str) -> [u8; 32] {
    let (st, body) = http(addr, "GET", "/v1/bootstrap", "", &[]);
    assert_eq!(st, 200);
    let v: Value = serde_json::from_slice(&body).unwrap();
    let mut k = [0u8; 32];
    k.copy_from_slice(&hex::decode(v["hq_pubkey"].as_str().unwrap()).unwrap());
    k
}

#[allow(clippy::too_many_arguments)]
fn hop(from: [u8; 8], to: [u8; 8], fl: &str, tl: &str, t: pb::Transport, bytes: u32, raw: u32, events: u32, at: u64) -> pb::HopReport {
    pb::HopReport {
        from_device: from.to_vec(),
        to_device: to.to_vec(),
        from_label: fl.into(),
        to_label: tl.into(),
        transport: t as i32,
        bytes,
        events,
        rejected: 0,
        at_ms: at,
        sample: vec![],
        raw_bytes: raw,
    }
}

fn main() {
    let mut args: Vec<String> = std::env::args().skip(1).collect();
    let mut addr = "127.0.0.1:8090".to_string();
    if args.first().map(String::as_str) == Some("--server") {
        addr = args[1].clone();
        args.drain(..2);
    }
    let hq = hq_pub(&addr);
    let a = |i: usize| args.get(i).unwrap_or_else(|| panic!("brakuje argumentu {i}")).clone();
    let n = |i: usize| a(i).parse::<u32>().unwrap_or_else(|_| panic!("argument {i} musi być liczbą"));
    match a(0).as_str() {
        "need" => {
            let site = n(1);
            let mut f = Dev::new(Role::Facility, site, hq, &format!("Telefon placówki {site}"));
            f.sync(&addr);
            f.emit(Payload::Need(pb::NeedReported {
                site_id: site,
                product: product(&a(2)),
                qty: n(3),
                lasts_min: n(4),
                life_threat: n(5) == 1,
                rate_per_h: 0,
                note: args.get(6).cloned().unwrap_or_default(),
                supersedes_seq: 0,
            }));
            f.sync(&addr);
        }
        "accept" => {
            let (v, o) = (n(1), n(2));
            let mut d = Dev::new(Role::Driver, v, hq, &format!("Telefon kierowcy {v}"));
            d.sync(&addr);
            let p = d
                .proposals()
                .into_iter()
                .rev()
                .find(|p| p.order_id == o && p.kind == pb::ProposalKind::Add as i32)
                .expect("brak propozycji ADD dla zlecenia");
            d.emit(Payload::ProposalAnswer(pb::ProposalAnswer { proposal_id: p.proposal_id, accept: true }));
            d.sync(&addr);
        }
        "progress" => {
            let (v, o) = (n(1), n(2));
            let stage = match a(3).as_str() {
                "picked" => pb::Stage::PickedUp,
                "delivered" => pb::Stage::Delivered,
                s => panic!("etap {s}"),
            };
            let mut d = Dev::new(Role::Driver, v, hq, &format!("Telefon kierowcy {v}"));
            d.sync(&addr);
            d.emit(Payload::OrderProgress(pb::OrderProgress { order_id: o, stage: stage as i32 }));
            d.sync(&addr);
        }
        "confirm" => {
            let (s, o, q) = (n(1), n(2), n(3));
            let mut f = Dev::new(Role::Facility, s, hq, &format!("Telefon placówki {s}"));
            f.sync(&addr);
            f.emit(Payload::DeliveryConfirmed(pb::DeliveryConfirmed { order_id: o, qty_received: q, lasts_min: 240 }));
            f.sync(&addr);
        }
        "mesh" => {
            let (site, veh) = (n(1), n(2));
            let mut f = Dev::new(Role::Facility, site, hq, &format!("Telefon placówki {site}"));
            let res = [0xA1, 0, 0, 0, 0, 0, 0, 1];
            let t = now_ms();
            let mut g = Dev::new(Role::Driver, veh, hq, &format!("Brama kierowcy {veh}"));
            g.extra_hops.push(hop(f.device, res, &format!("Telefon placówki {site}"), "Mieszkaniec Ania", pb::Transport::Nearby, 105, 160, 1, t));
            g.extra_hops.push(hop(res, g.device, "Mieszkaniec Ania", &format!("Brama kierowcy {veh}"), pb::Transport::Nearby, 105, 160, 1, t + 700));
            f.sync(&addr);
            f.emit(Payload::Need(pb::NeedReported {
                site_id: site,
                product: pb::Product::Meds as i32,
                qty: 3,
                lasts_min: 180,
                life_threat: false,
                rate_per_h: 0,
                note: "z meshu".into(),
                supersedes_seq: 0,
            }));
            f.sync(&addr);
            g.sync(&addr);
        }
        "hello" => {
            let mut g = Dev::new(Role::Driver, 1, hq, "Brama kierowcy 1");
            g.sync(&addr);
        }
        c => panic!("nieznane polecenie {c}"),
    }
    println!("ok");
}
