//! Deterministyczny generator słownika kompresji `proto/dict-v1.bin` (tylko testy).
//!
//! Uruchomienie: `cargo test -p sz-sync -- --ignored gen_dict` (potem przebuduj crate, bo plik
//! jest wbudowany przez `include_bytes!`). Test `dict_v1_zgodny_z_generatorem` pilnuje, żeby
//! plik w repozytorium nie rozjechał się z generatorem.
//!
//! Zawartość (od najmniej do najbardziej przydatnej; zlib liczy odległość wstecz od końca
//! słownika, więc to, co najczęstsze, ma być na końcu): zdania i nazwy ze scenariusza,
//! nadania kluczy, punkty, a na końcu typowe ciała zdarzeń z nagłówkiem koperty.

use prost::Message;
use serde_json::Value;
use sz_core::pb::{self, EventBody, SignedEvent};
use sz_core::Payload;

pub const MAX_DICT: usize = 8 * 1024;

fn scenario() -> Value {
    let p = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../../data/scenario/warszawa.json");
    serde_json::from_slice(&std::fs::read(p).expect("brak data/scenario/warszawa.json")).unwrap()
}

pub fn dict_path() -> std::path::PathBuf {
    std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../../proto/dict-v1.bin")
}

/// Ciało zdarzenia z typowym nagłówkiem (autor 8 B, seq, hlc z końca 2026 r.).
fn body(seq: u64, ttl_s: u32, payload: Payload) -> Vec<u8> {
    let author = [0xA1, 0x5C, 0x3E, 0x90, 0x42, 0x7B, 0xD8, 0x11];
    // 2026-12 w ms ≈ 1.796e12; licznik 0.
    let hlc: u64 = (1_796_000_000_000u64) << 16;
    EventBody { author: author.to_vec(), seq, hlc, ttl_s, payload: Some(payload) }.encode_to_vec()
}

/// Koperta: `EventList { events: [ SignedEvent { body, sig(64 zer) } ] }` bez bajtów podpisu.
fn enveloped(b: Vec<u8>) -> Vec<u8> {
    let se = SignedEvent { body: b, sig: vec![] };
    let mut v = se.encode_to_vec();
    // wzorzec nagłówka `sig` (tag 0x12, długość 0x40) po ciele
    v.extend_from_slice(&[0x12, 0x40]);
    let mut out = vec![0x0a, v.len() as u8];
    out.extend(v);
    out
}

pub fn build_dict_v1() -> Vec<u8> {
    use pb::{Availability, Product};
    let sc = scenario();
    let mut parts: Vec<Vec<u8>> = Vec::new();

    // 1. Częste frazy (notatki, komunikaty, czat).
    for phrase in [
        "Brak miejsc", "Brak prądu", "Brak wody pitnej", "Brak leków", "Brak insuliny", "Brak tlenu",
        "Potrzebne koce", "Potrzebne paliwo do agregatu", "Potrzebny agregat prądotwórczy",
        "Zagrożenie życia", "Pilne", "Most nieprzejezdny", "Droga zalana", "Wypadek na trasie",
        "Gruz na jezdni", "Droga przejezdna", "Utrudnienia na trasie", "Uwaga: komunikat sztabu",
        "Alarm: ewakuacja", "Dostawa potwierdzona", "Dostawa w drodze", "Dojazd za 20 minut",
        "Wiadomość od kierowcy", "Placówka otwarta", "Placówka zamknięta", "Magazyn wydał towar",
    ] {
        parts.push(phrase.as_bytes().to_vec());
    }

    // 2. Produkty, jednostki.
    for p in sc["products"].as_array().unwrap() {
        for k in ["key", "label", "unit_label"] {
            parts.push(p[k].as_str().unwrap().as_bytes().to_vec());
        }
    }

    // 3. Przewoźnicy, pojazdy, kierowcy, tożsamości (jako `KeyGrant` bez klucza).
    for c in sc["carriers"].as_array().unwrap() {
        parts.push(c["name"].as_str().unwrap().as_bytes().to_vec());
    }
    for v in sc["vehicles"].as_array().unwrap() {
        parts.push(format!("{} · {}", v["name"].as_str().unwrap(), v["driver_name"].as_str().unwrap()).into_bytes());
    }
    for i in sc["identities"].as_array().unwrap() {
        let role = match i["role"].as_str().unwrap() {
            "facility" => pb::Role::Facility,
            "driver" => pb::Role::Driver,
            "dispatcher" => pb::Role::Dispatcher,
            "warehouse" => pb::Role::Warehouse,
            _ => pb::Role::Hq,
        };
        let kg = Payload::KeyGrant(pb::KeyGrant {
            pubkey: vec![],
            role: role as i32,
            subject_id: i["subject_id"].as_u64().unwrap() as u32,
            name: i["name"].as_str().unwrap().to_string(),
        });
        parts.push(enveloped(body(1, 0, kg)));
    }

    // 4. Punkty: `SiteUpsert` z nazwami, kontaktami i współrzędnymi (e5).
    for s in sc["sites"].as_array().unwrap() {
        let kind = match s["kind"].as_str().unwrap() {
            "hospital" => pb::SiteKind::Hospital,
            "aid_point" => pb::SiteKind::AidPoint,
            "shelter" => pb::SiteKind::Shelter,
            "water_point" => pb::SiteKind::WaterPoint,
            _ => pb::SiteKind::WarehouseSite,
        };
        let su = Payload::SiteUpsert(pb::SiteUpsert {
            site_id: s["id"].as_u64().unwrap() as u32,
            kind: kind as i32,
            name: s["name"].as_str().unwrap().to_string(),
            lat_e5: (s["lat"].as_f64().unwrap() * 1e5).round() as i32,
            lon_e5: (s["lon"].as_f64().unwrap() * 1e5).round() as i32,
            contact: s["contact"].as_str().unwrap().to_string(),
        });
        parts.push(enveloped(body(2, 0, su)));
    }

    // 5. Typowe ciała pozostałych zdarzeń (najbliżej końca = najtańsze odwołania).
    let products = [Product::Water, Product::Food, Product::Meds, Product::Fuel, Product::Blankets, Product::Generator];
    for (i, p) in products.iter().enumerate() {
        let need = Payload::Need(pb::NeedReported {
            site_id: 1 + i as u32,
            product: *p as i32,
            qty: 4 + i as u32,
            lasts_min: 90 + 30 * i as u32,
            life_threat: i == 2,
            rate_per_h: 0,
            note: ["Brak wody pitnej", "Brak leków", "Potrzebne koce"][i % 3].to_string(),
            supersedes_seq: 0,
        });
        parts.push(enveloped(body(3 + i as u64, 0, need)));
        let st = Payload::StockSet(pb::StockSet { site_id: 10 + (i as u32 % 3), product: *p as i32, qty: 10 * (i as u32 + 1) });
        parts.push(enveloped(body(4 + i as u64, 0, st)));
    }
    for (i, a) in [Availability::Open, Availability::Limited, Availability::Full, Availability::Closed].iter().enumerate() {
        let ss = Payload::SiteStatus(pb::SiteStatusSet {
            site_id: 1 + i as u32,
            avail: *a as i32,
            lacking: vec![Product::Water as i32, Product::Meds as i32],
            note: "Brak miejsc".to_string(),
            free_places: None,
        });
        parts.push(enveloped(body(5 + i as u64, 0, ss)));
    }
    let order = Payload::Order(pb::OrderSet {
        order_id: 7,
        version: 1,
        status: pb::OrderStatus::Active as i32,
        need_author: vec![0xA1, 0x5C, 0x3E, 0x90, 0x42, 0x7B, 0xD8, 0x11],
        need_seq: 3,
        product: Product::Water as i32,
        qty: 4,
        from_site: 10,
        to_site: 1,
        deadline_s: 1_796_003_600,
        critical: false,
    });
    parts.push(enveloped(body(6, 0, order)));
    let prop = Payload::Proposal(pb::Proposal {
        proposal_id: 3,
        kind: pb::ProposalKind::Add as i32,
        order_id: 7,
        vehicle_id: 2,
        position: 1,
        why: Some(pb::Why { code: pb::WhyCode::Fastest as i32, alt_vehicle_id: 3, delta_min: 12, free_units: 4, ..Default::default() }),
    });
    parts.push(enveloped(body(7, 0, prop)));
    parts.push(enveloped(body(8, 0, Payload::ProposalAnswer(pb::ProposalAnswer { proposal_id: 3, accept: true }))));
    parts.push(enveloped(body(9, 0, Payload::OrderProgress(pb::OrderProgress { order_id: 7, stage: pb::Stage::PickedUp as i32 }))));
    parts.push(enveloped(body(10, 0, Payload::DeliveryConfirmed(pb::DeliveryConfirmed { order_id: 7, qty_received: 4, lasts_min: 240 }))));
    for k in [pb::ObstructionKind::Blocked, pb::ObstructionKind::Flooded, pb::ObstructionKind::BridgeOut] {
        let o = Payload::Obstruction(pb::ObstructionObs { edge_id: 1204, kind: k as i32, passable: false, lat_e5: 5_222_600, lon_e5: 2_100_300 });
        parts.push(enveloped(body(11, 7200, o)));
    }
    parts.push(enveloped(body(12, 600, Payload::Beacon(pb::PositionBeacon { vehicle_id: 2, lat_e5: 5_223_180, lon_e5: 2_100_670, battery_pct: 80 }))));
    parts.push(enveloped(body(13, 86400, Payload::Announcement(pb::Announcement { text: "Uwaga: komunikat sztabu".into(), alarm: false }))));
    parts.push(enveloped(body(14, 86400, Payload::Chat(pb::ChatMessage { to: vec![], text: "Dojazd za 20 minut".into() }))));

    // Składanie od końca do limitu; przy przekroczeniu odpadają najwcześniejsze części.
    let mut out: Vec<u8> = Vec::new();
    for p in parts.iter().rev() {
        if out.len() + p.len() > MAX_DICT {
            continue;
        }
        let mut n = p.clone();
        n.extend_from_slice(&out);
        out = n;
    }
    out
}

#[test]
fn dict_v1_zgodny_z_generatorem() {
    let on_disk = std::fs::read(dict_path()).expect("brak proto/dict-v1.bin");
    assert_eq!(on_disk, build_dict_v1(), "uruchom: cargo test -p sz-sync -- --ignored gen_dict");
    assert!(!on_disk.is_empty() && on_disk.len() <= MAX_DICT);
}

#[test]
#[ignore = "generator: zapisuje proto/dict-v1.bin"]
fn gen_dict() {
    let d = build_dict_v1();
    assert!(d.len() <= MAX_DICT);
    std::fs::write(dict_path(), &d).unwrap();
    println!("dict-v1.bin: {} B", d.len());
}
