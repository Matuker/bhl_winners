//! Testy samokontroli paczki R2 (bez logiki `sz-core`: zdarzenia budowane ręcznie z `fixtures`)
//! oraz generatory wektorów zgodności `testdata/vectors/sync_*.json`.
//!
//! Testy sesji i `handle_sync` wymagają `Trust::verify` (paczka R1), więc są `#[ignore = "wymaga R1"]`.

use std::path::PathBuf;

use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use sz_core::pb::{self, Codec, Product};
use sz_core::{AuthorId, Payload, Scope, Verified};

use crate::compress::*;
use crate::fixtures::*;
use crate::*;

const A1: AuthorId = [0xA1, 0x5C, 0x3E, 0x90, 0x42, 0x7B, 0xD8, 0x11];
const A2: AuthorId = [0x07, 0x99, 0x10, 0xEE, 0x31, 0x5A, 0xC2, 0x6D];
const A3: AuthorId = [0xF4, 0x20, 0x8B, 0x03, 0xD9, 0x66, 0x1C, 0x7E];
const T0: u64 = 1_796_000_000_000;

fn stores() -> Vec<Box<dyn EventStore>> {
    vec![Box::new(MemStore::new()), Box::new(SqliteStore::open_in_memory().unwrap())]
}

fn ev(author: AuthorId, seq: u64, t: u64, ttl: u32, class: u8, p: Payload) -> Verified {
    fake_event(author, seq, T0 + t, ttl, class, p)
}

fn ann(alarm: bool) -> Payload {
    Payload::Announcement(pb::Announcement { text: "Uwaga: komunikat sztabu".into(), alarm })
}

fn keys(evs: &[pb::SignedEvent]) -> Vec<(AuthorId, u64)> {
    evs.iter().map(|e| event_key(e).unwrap()).collect()
}

// ───────────────────────── zakresy ─────────────────────────

#[test]
fn zakresy_w_losowej_kolejnosci_daja_te_same_pary() {
    let base: Vec<u64> = vec![1, 2, 3, 4, 5, 8, 9, 12];
    let mut perm = base.clone();
    // kilka deterministycznych permutacji
    for k in 0..7 {
        perm.rotate_left(k % 3 + 1);
        let last = perm.len() - 1 - k % 2;
        perm.swap(0, last);
        let mut r = RangeSet::default();
        for s in &perm {
            r.insert(*s);
        }
        assert_eq!(r.to_pairs(), vec![(1, 5), (8, 9), (12, 12)]);
    }
}

#[test]
fn skrot_have_to_8_pierwszych_bajtow_sha256() {
    let mut h = Have::default();
    h.insert(A1, 1);
    h.insert(A1, 2);
    h.insert(A2, 5);
    let bytes = prost::Message::encode_to_vec(&h.to_proto());
    assert_eq!(h.hash().to_vec(), Sha256::digest(&bytes)[..8].to_vec());
}

// ───────────────────────── magazyny ─────────────────────────

#[test]
fn insert_jest_idempotentny() {
    for mut s in stores() {
        let e = ev(A1, 1, 0, 0, 1, ann(false));
        assert!(s.insert(&e, Via::Local, 5).unwrap());
        assert!(!s.insert(&e, Via::Nearby, 6).unwrap());
        assert!(!s.insert(&e, Via::Nearby, 7).unwrap());
        let mut n = 0;
        s.replay(&mut |_| n += 1);
        assert_eq!(n, 1);
        assert_eq!(s.have().0[&A1].to_pairs(), vec![(1, 1)]);
        assert_eq!(s.next_seq(A1), 2);
        assert_eq!(s.next_seq(A2), 1);
    }
}

fn zestaw() -> Vec<Verified> {
    vec![
        ev(A1, 1, 100, 0, 3, Payload::SiteStatus(pb::SiteStatusSet { site_id: 1, avail: 1, lacking: vec![], note: String::new(), free_places: None })),
        ev(A1, 2, 200, 0, 5, Payload::Beacon(pb::PositionBeacon { vehicle_id: 1, lat_e5: 1, lon_e5: 2, battery_pct: 50 })),
        ev(A2, 1, 300, 0, 0, Payload::KeyGrant(pb::KeyGrant { pubkey: vec![7; 32], role: 3, subject_id: 1, name: "K1".into() })),
        ev(A2, 2, 310, 0, 0, Payload::KeyRevoked(pb::KeyRevoked { author: A3.to_vec(), last_valid_seq: 4 })),
        ev(A2, 3, 320, 0, 0, ann(true)),
        ev(A3, 1, 330, 0, 1, Payload::OrderProgress(pb::OrderProgress { order_id: 1, stage: 1 })),
        ev(A3, 2, 340, 0, 1, Payload::OrderProgress(pb::OrderProgress { order_id: 2, stage: 1 })),
        ev(A3, 3, 350, 1, 2, Payload::Obstruction(pb::ObstructionObs { edge_id: 1, kind: 1, passable: false, lat_e5: 0, lon_e5: 0 })), // wygasa po 1 s
        ev(A1, 3, 360, 0, 1, Payload::StockSet(pb::StockSet { site_id: 10, product: 1, qty: 3 })), // bezpośredni
        ev(A1, 4, 370, 0, 9, Payload::VehicleAvail(pb::VehicleAvailability { vehicle_id: 1, available: true })), // serwer
    ]
}

#[test]
fn missing_for_kolejnosc_zakres_i_wygasanie() {
    for mut s in stores() {
        for e in zestaw() {
            s.insert(&e, Via::Sim, 1).unwrap();
        }
        let now = T0 + 5_000; // zdarzenie A3#3 (hlc T0+350, ttl 1 s) wygasło
        let got = keys(&s.missing_for(&Have::default(), now, 0));
        // klasa 0: KeyRevoked, KeyGrant, reszta; potem klasa 1 (nowsze hlc pierwsze), 3, 5; bez Direct/Server/wygasłych
        assert_eq!(
            got,
            vec![(A2, 2), (A2, 1), (A2, 3), (A3, 2), (A3, 1), (A1, 1), (A1, 2)]
        );
        // dla bramy dochodzi zakres bezpośredni (klasa 1, hlc 360 najnowszy)
        let srv = keys(&s.missing_for_server(&Have::default(), now, 0));
        assert_eq!(srv[3], (A1, 3));
        assert_eq!(srv.len(), 8);
        assert!(!srv.contains(&(A1, 4)));
        // niewygasłe przed upływem ttl
        assert!(keys(&s.missing_for(&Have::default(), T0 + 351, 0)).contains(&(A3, 3)));
        // różnica z `Have` rozmówcy
        let mut peer = Have::default();
        peer.insert(A2, 1);
        peer.insert(A2, 2);
        peer.insert(A3, 2);
        assert_eq!(
            keys(&s.missing_for(&peer, now, 0)),
            vec![(A2, 3), (A3, 1), (A1, 1), (A1, 2)]
        );
    }
}

#[test]
fn missing_for_respektuje_max_bytes_i_priorytet() {
    for mut s in stores() {
        for e in zestaw() {
            s.insert(&e, Via::Sim, 1).unwrap();
        }
        let all = s.missing_for(&Have::default(), T0 + 5_000, 0);
        let two = wire_cost(&all[0]) + wire_cost(&all[1]);
        let got = s.missing_for(&Have::default(), T0 + 5_000, two);
        assert_eq!(keys(&got), vec![(A2, 2), (A2, 1)]);
        assert_eq!(keys(&s.missing_for(&Have::default(), T0 + 5_000, two - 1)), vec![(A2, 2)]);
    }
}

#[test]
fn replay_rosnaco_i_purge() {
    for mut s in stores() {
        for e in zestaw().into_iter().rev() {
            s.insert(&e, Via::Sim, 1).unwrap();
        }
        let mut order = Vec::new();
        s.replay(&mut |e| order.push((e.v.hlc.0, e.v.author, e.v.seq)));
        let mut sorted = order.clone();
        sorted.sort();
        assert_eq!(order, sorted);
        s.purge_author_after(A3, 1).unwrap();
        assert_eq!(s.have().0[&A3].to_pairs(), vec![(1, 1)]);
        assert_eq!(s.next_seq(A3), 2);
        assert!(!s.mesh_have().0[&A3].contains(2));
    }
}

#[test]
fn sqlite_po_ponownym_otwarciu_ma_te_same_dane() {
    let dir = std::env::temp_dir().join(format!("sz-sync-test-{}", std::process::id()));
    std::fs::create_dir_all(&dir).unwrap();
    let path = dir.join("ev.db");
    let _ = std::fs::remove_file(&path);
    let mut replay1 = Vec::new();
    let have1;
    {
        let mut s = SqliteStore::open(&path).unwrap();
        for e in zestaw() {
            s.insert(&e, Via::Nearby, 42).unwrap();
        }
        s.remember_peer([9; 8], s.have());
        have1 = s.have();
        s.replay(&mut |e| replay1.push((e.v.author, e.v.seq, e.v.hlc, e.v.ttl_s, e.v.class, e.v.scope, e.v.raw.clone(), e.via, e.received_ms)));
    }
    let s = SqliteStore::open(&path).unwrap();
    let mut replay2 = Vec::new();
    s.replay(&mut |e| replay2.push((e.v.author, e.v.seq, e.v.hlc, e.v.ttl_s, e.v.class, e.v.scope, e.v.raw.clone(), e.via, e.received_ms)));
    assert_eq!(s.have(), have1);
    assert_eq!(replay1.len(), 10);
    // klasa zakresu serwer wraca jako 9 (kolumna `class`), reszta identyczna
    for (a, b) in replay1.iter().zip(&replay2) {
        assert_eq!((a.0, a.1, a.2, a.3, &a.6, a.7, a.8), (b.0, b.1, b.2, b.3, &b.6, b.7, b.8));
        assert_eq!(a.5, b.5);
    }
    assert_eq!(s.recall_peer([9; 8]), Some(have1));
    drop(s);
    let _ = std::fs::remove_dir_all(&dir);
}

// ───────────────────────── kompresja ─────────────────────────

/// Realistyczna mieszanka zdarzeń (potrzeby, statusy, utrudnienia, zlecenia, odpowiedzi).
pub fn sample_events(n: usize) -> Vec<Verified> {
    let authors = [A1, A2, A3];
    let mut seqs = [0u64; 3];
    let mut out = Vec::new();
    for i in 0..n {
        let a = i % 3;
        seqs[a] += 1;
        let seq = seqs[a];
        let t = 60_000 + (i as u64) * 2_300;
        let e = match i % 6 {
            0 => ev(authors[a], seq, t, 0, 1, need_payload(1 + (i as u32 % 6), Product::Water, 3 + i as u32 % 4, 120 + i as u32, if i % 4 == 0 { "Brak wody pitnej" } else { "" })),
            1 => ev(authors[a], seq, t, 0, 3, Payload::SiteStatus(pb::SiteStatusSet { site_id: 1 + i as u32 % 8, avail: 1 + i as i32 % 4, lacking: vec![1, 3], note: "Brak miejsc".into(), free_places: None })),
            2 => ev(authors[a], seq, t, 7200, 2, Payload::Obstruction(pb::ObstructionObs { edge_id: 1200 + i as u32, kind: 1 + i as i32 % 3, passable: false, lat_e5: 5_222_600 + i as i32 * 37, lon_e5: 2_100_300 - i as i32 * 21 })),
            3 => ev(authors[a], seq, t, 0, 1, Payload::Order(pb::OrderSet { order_id: 1 + i as u32 / 6, version: 1, status: 1, need_author: A1.to_vec(), need_seq: 1 + i as u64 / 6, product: 1, qty: 4, from_site: 10, to_site: 1 + i as u32 % 6, deadline_s: 1_796_003_600, critical: false })),
            4 => ev(authors[a], seq, t, 0, 1, Payload::ProposalAnswer(pb::ProposalAnswer { proposal_id: 1 + i as u32 / 6, accept: true })),
            _ => ev(authors[a], seq, t, 600, 5, Payload::Beacon(pb::PositionBeacon { vehicle_id: 1 + i as u32 % 6, lat_e5: 5_223_180 + i as i32 * 11, lon_e5: 2_100_670 + i as i32 * 7, battery_pct: 90 - i as u32 % 40 })),
        };
        out.push(e);
    }
    out
}

fn raws(v: &[Verified]) -> Vec<pb::SignedEvent> {
    v.iter().map(|e| e.raw.clone()).collect()
}

#[test]
fn slownik_jest_wbudowany_i_ma_wersje_1() {
    assert_eq!(DICT_VERSION, 1);
    assert!(!DICT_V1.is_empty() && DICT_V1.len() <= 8 * 1024, "{} B", DICT_V1.len());
}

#[test]
fn kompresja_round_trip_i_wybor_najmniejszego() {
    for n in [1usize, 2, 5, 30, 120] {
        let evs = raws(&sample_events(n));
        let list = event_list_bytes(&evs).len();
        let b = encode_batch(&evs, DICT_VERSION);
        assert_eq!(decode_batch(&b).unwrap(), evs, "n={n}");
        let sizes: Vec<usize> = [Codec::Raw, Codec::Deflate, Codec::DeflateDict]
            .iter()
            .map(|c| encode_batch_with(&evs, *c, 1).unwrap().data.len())
            .collect();
        assert_eq!(b.data.len(), *sizes.iter().min().unwrap(), "n={n} {sizes:?}");
        assert_eq!(sizes[0], list);
        // każdy wariant rozpakowuje się do tych samych bajtów
        for c in [Codec::Raw, Codec::Deflate, Codec::DeflateDict] {
            let bb = encode_batch_with(&evs, c, 1).unwrap();
            assert_eq!(batch_list_bytes(&bb).unwrap(), event_list_bytes(&evs));
        }
        // rozmówca bez słownika: nigdy DEFLATE_DICT
        let nd = encode_batch(&evs, 0);
        assert_ne!(nd.codec, Codec::DeflateDict as i32);
        assert_eq!(decode_batch(&nd).unwrap(), evs);
    }
}

#[test]
fn pomiar_rozmiarow_30_zdarzen() {
    let evs = raws(&sample_events(30));
    let raw = encode_batch_with(&evs, Codec::Raw, 0).unwrap().data.len();
    let z = encode_batch_with(&evs, Codec::Deflate, 0).unwrap().data.len();
    let zd = encode_batch_with(&evs, Codec::DeflateDict, 1).unwrap().data.len();
    println!("POMIAR 30 zdarzeń: RAW {raw} B, DEFLATE {z} B, DEFLATE_DICT {zd} B, słownik {} B", DICT_V1.len());
    for n in [1usize, 5, 120] {
        let e = raws(&sample_events(n));
        let r = encode_batch_with(&e, Codec::Raw, 0).unwrap().data.len();
        let d = encode_batch_with(&e, Codec::Deflate, 0).unwrap().data.len();
        let dd = encode_batch_with(&e, Codec::DeflateDict, 1).unwrap().data.len();
        println!("POMIAR {n} zdarzeń: RAW {r} B, DEFLATE {d} B, DEFLATE_DICT {dd} B");
    }
    let obcy = raws(&[ev([0x55, 0x12, 0xC3, 0x9D, 0x08, 0xE1, 0x7A, 0x3F], 1, 5, 0, 1, need_payload(3, Product::Meds, 2, 60, ""))]);
    println!(
        "POMIAR 1 zdarzenie obcego autora: RAW {} B, DEFLATE {} B, DEFLATE_DICT {} B, wybrano kodek {}",
        encode_batch_with(&obcy, Codec::Raw, 0).unwrap().data.len(),
        encode_batch_with(&obcy, Codec::Deflate, 0).unwrap().data.len(),
        encode_batch_with(&obcy, Codec::DeflateDict, 1).unwrap().data.len(),
        encode_batch(&obcy, 1).codec
    );
    assert!(zd <= z, "słownik nie powinien pogarszać paczki 30 zdarzeń");
}

#[test]
fn paczki_nie_przekraczaja_16_kb() {
    let evs = raws(&sample_events(900));
    let batches = pack_all(&evs, DICT_VERSION);
    assert!(batches.len() > 1);
    let mut back = Vec::new();
    for b in &batches {
        assert!(b.data.len() <= MAX_BATCH_BYTES, "{} B", b.data.len());
        back.extend(decode_batch(b).unwrap());
    }
    assert_eq!(back, evs);
}

#[test]
fn nieznany_slownik_i_smieci_daja_blad() {
    let evs = raws(&sample_events(3));
    let mut b = encode_batch_with(&evs, Codec::DeflateDict, 1).unwrap();
    b.dict = 9;
    assert!(decode_batch(&b).is_err());
    let junk = pb::Batch { data: vec![0xFF; 40], codec: Codec::Deflate as i32, dict: 0 };
    assert!(decode_batch(&junk).is_err());
}

// ───────────────────────── generatory wektorów ─────────────────────────

fn vectors_dir() -> PathBuf {
    let d = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../../testdata/vectors");
    std::fs::create_dir_all(&d).unwrap();
    d
}

fn write_json(name: &str, v: &Value) {
    let mut s = serde_json::to_string_pretty(v).unwrap();
    s.push('\n');
    std::fs::write(vectors_dir().join(name), s).unwrap();
}

fn have_json(h: &Have) -> Value {
    Value::Array(
        h.0.iter()
            .map(|(a, r)| json!({"author": hex::encode(a), "pairs": r.to_pairs().iter().map(|(l, h)| json!([l, h])).collect::<Vec<_>>()}))
            .collect(),
    )
}

fn have_of(spec: &[(AuthorId, &[(u64, u64)])]) -> Have {
    let mut h = Have::default();
    for (a, pairs) in spec {
        for (l, hi) in *pairs {
            for s in *l..=*hi {
                h.insert(*a, s);
            }
        }
    }
    h
}

#[test]
#[ignore = "generator: zapisuje testdata/vectors/sync_ranges.json"]
fn gen_vectors_ranges() {
    let inserts: Vec<(&str, Vec<u64>)> = vec![
        ("rosnaco", vec![1, 2, 3, 4, 5]),
        ("losowo_z_dziura", vec![5, 1, 3, 2, 9, 4, 10]),
        ("styk_zakresow", vec![1, 3, 2, 4, 6, 5]),
        ("rozlaczne", vec![10, 20, 30, 11, 21]),
        ("duplikaty", vec![7, 7, 7, 8, 8]),
        ("duze_numery", vec![1_000_000, 999_999, 1_000_002]),
    ];
    let ins: Vec<Value> = inserts
        .iter()
        .map(|(n, s)| {
            let mut r = RangeSet::default();
            for x in s {
                r.insert(*x);
            }
            json!({"name": n, "inserts": s, "pairs": r.to_pairs().iter().map(|(l, h)| json!([l, h])).collect::<Vec<_>>()})
        })
        .collect();

    let diffs_in: Vec<(&str, Have, Have)> = vec![
        ("jeden_autor", have_of(&[(A1, &[(1, 10), (20, 30)])]), have_of(&[(A1, &[(3, 4), (8, 22)])])),
        ("rozni_autorzy", have_of(&[(A1, &[(1, 5)]), (A2, &[(1, 2)])]), have_of(&[(A2, &[(1, 5)]), (A3, &[(1, 1)])])),
        ("rowne", have_of(&[(A1, &[(1, 5)])]), have_of(&[(A1, &[(1, 5)])])),
        ("puste", Have::default(), have_of(&[(A1, &[(1, 3)])])),
    ];
    let diffs: Vec<Value> = diffs_in
        .iter()
        .map(|(n, a, b)| json!({"name": n, "a": have_json(a), "b": have_json(b),
            "a_minus_b": have_json(&a.difference(b)), "b_minus_a": have_json(&b.difference(a))}))
        .collect();

    let hashes_in: Vec<(&str, Have)> = vec![
        ("pusty", Have::default()),
        ("jeden_autor_1_n", have_of(&[(A1, &[(1, 12)])])),
        ("dziury", have_of(&[(A1, &[(1, 5), (9, 10)]), (A3, &[(2, 2)])])),
        ("trzech_autorow", have_of(&[(A3, &[(1, 100)]), (A1, &[(1, 7)]), (A2, &[(1, 3), (5, 8)])])),
    ];
    let hashes: Vec<Value> = hashes_in
        .iter()
        .map(|(n, h)| json!({"name": n, "have": have_json(h),
            "have_proto_hex": hex::encode(prost::Message::encode_to_vec(&h.to_proto())),
            "have_hash_hex": hex::encode(h.hash())}))
        .collect();

    write_json(
        "sync_ranges.json",
        &json!({"_opis": "RangeSet: wstawienia -> pary; Have: różnica; Have -> have_hash = SHA-256(proto)[0..8]",
                "inserts": ins, "diffs": diffs, "have_hashes": hashes}),
    );
}

#[test]
#[ignore = "generator: zapisuje testdata/vectors/sync_compress.json"]
fn gen_vectors_compress() {
    let mut cases = Vec::new();
    for (name, n) in [("jedno_zdarzenie", 1usize), ("pieciu", 5), ("trzydziesci", 30), ("sto_dwadziescia", 120)] {
        let vs = crate::real_tests::signed_sample(n);
        let evs = raws(&vs);
        let list = event_list_bytes(&evs);
        let mut variants = Vec::new();
        for (cn, c) in [("RAW", Codec::Raw), ("DEFLATE", Codec::Deflate), ("DEFLATE_DICT", Codec::DeflateDict)] {
            let b = encode_batch_with(&evs, c, 1).unwrap();
            variants.push(json!({"codec": cn, "codec_id": b.codec, "dict": b.dict, "data_hex": hex::encode(&b.data), "len": b.data.len()}));
        }
        let chosen = encode_batch(&evs, DICT_VERSION);
        cases.push(json!({
            "name": name,
            "events": evs.iter().map(|e| json!({"body_hex": hex::encode(&e.body), "sig_hex": hex::encode(&e.sig)})).collect::<Vec<_>>(),
            "event_list_hex": hex::encode(&list),
            "event_list_len": list.len(),
            "variants": variants,
            "chosen_codec_id": chosen.codec,
            "chosen_len": chosen.data.len(),
        }));
    }
    write_json(
        "sync_compress.json",
        &json!({
            "_opis": "EventList skompresowany przez Rust każdym wariantem (raw DEFLATE poziom 9, bez nagłówka zlib); po rozpakowaniu mają wyjść bajty event_list_hex. Zdarzenia są prawdziwie podpisane kluczami demo (fraza sztafeta-bhl-2026), podpisy można weryfikować. Słownik: proto/dict-v1.bin.",
            "dict_version": DICT_VERSION,
            "dict_format": "zlib",
            "_formaty": "RAW: bajty EventList; DEFLATE: raw DEFLATE (bez nagłówka), poziom 9; DEFLATE_DICT: format zlib RFC 1950 ze słownikiem wstępnym (0x78, FDICT, DICTID, Adler-32), poziom 9",
            "dict_len": DICT_V1.len(),
            "dict_sha256_hex": hex::encode(Sha256::digest(DICT_V1)),
            "cases": cases,
        }),
    );
}

#[test]
#[ignore = "generator: zapisuje testdata/vectors/sync_order.json (prawdziwie podpisane)"]
fn gen_vectors_order() {
    let now = crate::real_tests::T0 + 5_000;
    let set = crate::real_order::signed_order_set();
    let events: Vec<Value> = set
        .iter()
        .map(|v| {
            json!({"author": hex::encode(v.author), "seq": v.seq, "hlc": v.hlc.0, "ttl_s": v.ttl_s,
                   "kind": kind_of(&v.payload), "class": v.class,
                   "scope": match v.scope { Scope::Mesh => "mesh", Scope::Direct => "direct", Scope::Server => "server" },
                   "cost": wire_cost(&v.raw),
                   "body_hex": hex::encode(&v.raw.body), "sig_hex": hex::encode(&v.raw.sig)})
        })
        .collect();
    let mut s = MemStore::new();
    for e in &set {
        s.insert(e, Via::Sim, 1).unwrap();
    }
    let name = |evs: Vec<pb::SignedEvent>| -> Vec<String> {
        keys(&evs).iter().map(|(a, q)| format!("{}:{}", hex::encode(a), q)).collect()
    };
    let mut peer = Have::default();
    peer.insert(set[2].author, set[2].seq);
    peer.insert(set[3].author, set[3].seq);
    peer.insert(set[6].author, set[6].seq);
    let all = s.missing_for(&Have::default(), now, 0);
    let two = wire_cost(&all[0]) + wire_cost(&all[1]);
    let cases = vec![
        json!({"name": "mesh_wszystko", "peer_have": have_json(&Have::default()), "include_direct": false, "max_bytes": 0, "expected": name(all.clone())}),
        json!({"name": "mesh_z_roznica", "peer_have": have_json(&peer), "include_direct": false, "max_bytes": 0, "expected": name(s.missing_for(&peer, now, 0))}),
        json!({"name": "mesh_limit_dwa_zdarzenia", "peer_have": have_json(&Have::default()), "include_direct": false, "max_bytes": two, "expected": name(s.missing_for(&Have::default(), now, two))}),
        json!({"name": "brama_mesh_i_bezposredni", "peer_have": have_json(&Have::default()), "include_direct": true, "max_bytes": 0, "expected": name(s.missing_for_server(&Have::default(), now, 0))}),
    ];
    write_json(
        "sync_order.json",
        &json!({"_opis": "Zbiór zdarzeń -> kolejność wysyłki (spec 03 §6). Zdarzenia PRAWDZIWIE podpisane (klucze demo, fraza sztafeta-bhl-2026); klasa, zakres i kind podane jawnie. Wygasanie: zdarzenie wygasło, gdy now_ms >= (hlc>>16) + ttl_s*1000. max_bytes: ścisły prefiks wg kosztu `cost` (0 = bez limitu).",
                "now_ms": now, "events": events, "cases": cases}),
    );
}
