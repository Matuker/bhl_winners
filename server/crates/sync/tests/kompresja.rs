//! R2 po oddaniu: kompresja paczek (spec 03 §9, spec 10 §2) i pomiary rozmiarów na prawdziwych podpisach.
//!
//! Rozstrzygnięcie orkiestratora (a): nadawca wybiera NAJMNIEJSZY z trzech wariantów także dla
//! pojedynczego zdarzenia (punkt „paczka jednego krótkiego zdarzenia idzie jako RAW” nie obowiązuje).

mod common;

use common::*;
use sz_core::pb::{self, Codec, SignedEvent};
use sz_core::{json_equiv_len, Payload, Verified};
use sz_sync::compress::{batch_list_bytes, encode_batch_with, event_list_bytes};
use sz_sync::{decode_batch, encode_batch, pack_all, DICT_V1, DICT_VERSION, MAX_BATCH_BYTES};

const CODECS: [Codec; 3] = [Codec::Raw, Codec::Deflate, Codec::DeflateDict];

fn raws(v: &[Verified]) -> Vec<SignedEvent> {
    v.iter().map(|e| e.raw.clone()).collect()
}

/// Realistyczna mieszanka (potrzeby, statusy, utrudnienia, zlecenia, odpowiedzi, pozycje),
/// prawdziwie podpisana kluczami demo placówek, kierowców i sztabu.
fn realistic(cast: &mut Cast, n: usize) -> Vec<Verified> {
    let mut out = Vec::new();
    for i in 0..n {
        let t = T0 + 60_000 + i as u64 * 2_300;
        let f = i % FACILITIES as usize;
        let d = i % DRIVERS as usize;
        let raw = match i % 6 {
            0 => {
                let site = cast.facilities[f].subject;
                cast.facilities[f].sign(t, 0, Payload::Need(pb::NeedReported {
                    site_id: site,
                    product: pb::Product::Water as i32,
                    qty: 3 + i as u32 % 4,
                    lasts_min: 120 + i as u32,
                    life_threat: false,
                    rate_per_h: 0,
                    note: if i % 4 == 0 { "Brak wody pitnej".into() } else { String::new() },
                    supersedes_seq: 0,
                }))
            }
            1 => {
                let site = cast.facilities[f].subject;
                cast.facilities[f].sign(t, 0, Payload::SiteStatus(pb::SiteStatusSet {
                    site_id: site,
                    avail: 1 + i as i32 % 4,
                    lacking: vec![1, 3],
                    note: "Brak miejsc".into(),
                    free_places: None,
                }))
            }
            2 => cast.drivers[d].sign(t, 7_200, Payload::Obstruction(pb::ObstructionObs {
                edge_id: 1_200 + i as u32,
                kind: 1 + i as i32 % 3,
                passable: false,
                lat_e5: 5_222_600 + i as i32 * 37,
                lon_e5: 2_100_300 - i as i32 * 21,
            })),
            3 => {
                let need_author = cast.facilities[f].id().to_vec();
                cast.hq.sign(t, 0, Payload::Order(pb::OrderSet {
                    order_id: 1 + i as u32 / 6,
                    version: 1,
                    status: pb::OrderStatus::Active as i32,
                    need_author,
                    need_seq: 1 + i as u64 / 6,
                    product: pb::Product::Water as i32,
                    qty: 4,
                    from_site: WAREHOUSE_SITE,
                    to_site: 1 + f as u32,
                    deadline_s: T0 / 1000 + 3_600,
                    critical: false,
                }))
            }
            4 => cast.drivers[d].sign(t, 0, Payload::ProposalAnswer(pb::ProposalAnswer {
                proposal_id: 1 + i as u32 / 6,
                accept: true,
            })),
            _ => {
                let v = cast.drivers[d].subject;
                cast.drivers[d].sign(t, 600, Payload::Beacon(pb::PositionBeacon {
                    vehicle_id: v,
                    lat_e5: 5_223_180 + i as i32 * 11,
                    lon_e5: 2_100_670 + i as i32 * 7,
                    battery_pct: 90 - i as u32 % 40,
                }))
            }
        };
        out.push(cast.verify(&raw, t));
    }
    out
}

fn sizes(evs: &[SignedEvent]) -> [usize; 3] {
    CODECS.map(|c| encode_batch_with(evs, c, DICT_VERSION).unwrap().data.len())
}

#[test]
fn kazdy_wariant_rozpakowuje_sie_do_identycznych_bajtow() {
    let mut cast = Cast::new();
    let mut rng = Rng::new(1);
    for n in [1usize, 2, 5, 30, 120, 300] {
        let evs = raws(&cast.random_mesh_set(&mut rng, n));
        let list = event_list_bytes(&evs);
        for c in CODECS {
            let b = encode_batch_with(&evs, c, DICT_VERSION).unwrap();
            assert_eq!(b.codec, c as i32);
            assert_eq!(batch_list_bytes(&b).unwrap(), list, "n={n}, {c:?}");
            assert_eq!(decode_batch(&b).unwrap(), evs, "n={n}, {c:?}");
        }
    }
}

#[test]
fn wybrany_wariant_jest_najmniejszy_z_trzech_takze_dla_jednego_zdarzenia() {
    let mut cast = Cast::new();
    let mut rng = Rng::new(2);
    let mut chose = [0usize; 3];
    for case in 0..80 {
        let n = if case < 30 { 1 } else { rng.range(2, 60) as usize };
        let evs = raws(&cast.random_mesh_set(&mut rng, n));
        let s = sizes(&evs);
        let b = encode_batch(&evs, DICT_VERSION);
        assert_eq!(b.data.len(), *s.iter().min().unwrap(), "przypadek {case}, n={n}: rozmiary RAW/DEFLATE/DICT {s:?}");
        assert_eq!(decode_batch(&b).unwrap(), evs);
        chose[b.codec as usize] += 1;
        // rozmówca bez słownika: najmniejszy z RAW i DEFLATE, nigdy DEFLATE_DICT
        let b0 = encode_batch(&evs, 0);
        assert_ne!(b0.codec, Codec::DeflateDict as i32, "dict = 0 dostał DEFLATE_DICT");
        assert_eq!(b0.data.len(), s[0].min(s[1]), "przypadek {case}: bez słownika {s:?}");
        assert_eq!(decode_batch(&b0).unwrap(), evs);
    }
    println!("wybory kodeka (RAW, DEFLATE, DEFLATE_DICT): {chose:?}");
}

#[test]
fn piecset_zdarzen_dzieli_sie_na_paczki_do_16_kb() {
    let mut cast = Cast::new();
    let mut rng = Rng::new(3);
    let evs = raws(&cast.random_mesh_set(&mut rng, 500));
    for dict in [0, DICT_VERSION] {
        let batches = pack_all(&evs, dict);
        assert!(batches.len() >= 2);
        let mut back = Vec::new();
        for b in &batches {
            assert!(b.data.len() <= MAX_BATCH_BYTES, "paczka {} B > 16 KB", b.data.len());
            if dict == 0 {
                assert_ne!(b.codec, Codec::DeflateDict as i32);
            }
            back.extend(decode_batch(b).unwrap());
        }
        assert_eq!(back, evs, "podział zgubił lub przestawił zdarzenia");
        let total: usize = batches.iter().map(|b| b.data.len()).sum();
        println!("POMIAR 500 zdarzeń (dict {dict}): {} paczek, razem {total} B, surowo {} B", batches.len(), event_list_bytes(&evs).len());
    }
}

#[test]
fn zepsute_dane_skompresowane_to_blad_nie_panika() {
    let mut cast = Cast::new();
    let mut rng = Rng::new(4);
    let evs = raws(&cast.random_mesh_set(&mut rng, 40));
    for c in [Codec::Deflate, Codec::DeflateDict] {
        let good = encode_batch_with(&evs, c, DICT_VERSION).unwrap();
        // obcięcie: zawsze błąd
        for cut in [0usize, 1, 2, good.data.len() / 3, good.data.len() / 2, good.data.len() - 1] {
            let mut b = good.clone();
            b.data.truncate(cut);
            assert!(decode_batch(&b).is_err(), "{c:?}: obcięte do {cut} B nie dało błędu");
        }
        // przekłamane bity: wynik dowolny, ale bez paniki; jeśli „się udało”, to inne bajty albo błąd dekodowania
        for _ in 0..300 {
            let mut b = good.clone();
            for _ in 0..rng.range(1, 3) {
                let i = rng.below(b.data.len() as u64) as usize;
                b.data[i] ^= 1 << rng.below(8);
            }
            let _ = decode_batch(&b);
        }
        // śmieci
        for _ in 0..200 {
            let b = pb::Batch { data: rng.bytes_upto(600), codec: c as i32, dict: DICT_VERSION };
            let _ = decode_batch(&b);
        }
        // zła wersja słownika i nieznany kodek
        let mut b = good.clone();
        b.dict = 7;
        if c == Codec::DeflateDict {
            assert!(decode_batch(&b).is_err());
        }
        b.codec = 9;
        assert!(decode_batch(&b).is_err());
    }
    // DEFLATE_DICT rozpakowany bez słownika / ze złym słownikiem nie daje oryginału
    let d = encode_batch_with(&evs, Codec::DeflateDict, DICT_VERSION).unwrap();
    let as_plain = pb::Batch { codec: Codec::Deflate as i32, dict: 0, ..d.clone() };
    assert!(decode_batch(&as_plain).map(|x| x != evs).unwrap_or(true));
}

#[test]
fn bomba_dekompresyjna_to_blad() {
    let bomb = deflate_bomb(300);
    let b = pb::Batch { data: bomb, codec: Codec::Deflate as i32, dict: 0 };
    let t = std::time::Instant::now();
    assert!(decode_batch(&b).is_err());
    assert!(t.elapsed().as_secs_f64() < 5.0);
}

#[test]
fn wektor_sync_compress_json() {
    let p = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../../testdata/vectors/sync_compress.json");
    let v: serde_json::Value = serde_json::from_slice(&std::fs::read(p).unwrap()).unwrap();
    assert_eq!(v["dict_version"].as_u64().unwrap(), u64::from(DICT_VERSION));
    assert_eq!(v["dict_len"].as_u64().unwrap() as usize, DICT_V1.len());
    {
        use sha2::Digest;
        assert_eq!(v["dict_sha256_hex"].as_str().unwrap(), hex::encode(sha2::Sha256::digest(DICT_V1)), "wektor a słownik w crate");
    }
    for c in v["cases"].as_array().unwrap() {
        let list = hex::decode(c["event_list_hex"].as_str().unwrap()).unwrap();
        let mut lens = Vec::new();
        for var in c["variants"].as_array().unwrap() {
            let b = pb::Batch {
                data: hex::decode(var["data_hex"].as_str().unwrap()).unwrap(),
                codec: var["codec_id"].as_i64().unwrap() as i32,
                dict: var["dict"].as_u64().unwrap() as u32,
            };
            assert_eq!(batch_list_bytes(&b).unwrap(), list, "{} / {}", c["name"], var["codec"]);
            lens.push((b.data.len(), b.codec));
        }
        let min = lens.iter().map(|l| l.0).min().unwrap();
        assert_eq!(c["chosen_len"].as_u64().unwrap() as usize, min, "{}: wybrany nie jest najmniejszy", c["name"]);
    }
}

#[test]
fn pomiar_rozmiarow_na_prawdziwych_podpisach() {
    let mut cast = Cast::new();
    println!("POMIAR słownik dict-v1.bin: {} B", DICT_V1.len());
    for n in [1usize, 30, 60, 120] {
        let v = realistic(&mut cast, n);
        let evs = raws(&v);
        let s = sizes(&evs);
        let chosen = encode_batch(&evs, DICT_VERSION);
        let json: usize = v.iter().map(json_equiv_len).sum();
        println!(
            "POMIAR {n} zdarzeń (mieszanka, prawdziwe podpisy): RAW {} B, DEFLATE {} B, DEFLATE_DICT {} B, wybrano {:?} {} B, odpowiednik JSON {json} B",
            s[0], s[1], s[2], Codec::try_from(chosen.codec).unwrap(), chosen.data.len()
        );
    }
    let mut rng = Rng::new(5);
    let catchup = cast.random_mesh_set(&mut rng, 60);
    let evs = raws(&catchup);
    let s = sizes(&evs);
    let json: usize = catchup.iter().map(json_equiv_len).sum();
    println!(
        "POMIAR nadrabianie 60 losowych zdarzeń różnych typów: RAW {} B, DEFLATE {} B, DEFLATE_DICT {} B, JSON {json} B",
        s[0], s[1], s[2]
    );
    let need = {
        let site = cast.facilities[0].subject;
        let raw = cast.facilities[0].sign(T0, 0, Payload::Need(pb::NeedReported {
            site_id: site, product: pb::Product::Meds as i32, qty: 2, lasts_min: 60, life_threat: true,
            rate_per_h: 0, note: String::new(), supersedes_seq: 0,
        }));
        cast.verify(&raw, T0)
    };
    let one = vec![need.raw.clone()];
    let s = sizes(&one);
    let chosen = encode_batch(&one, DICT_VERSION);
    println!(
        "POMIAR pojedyncze zgłoszenie krytyczne: zdarzenie {} B, RAW {} B, DEFLATE {} B, DEFLATE_DICT {} B, wybrano {:?}, JSON {} B",
        prost::Message::encoded_len(&need.raw),
        s[0], s[1], s[2], Codec::try_from(chosen.codec).unwrap(), json_equiv_len(&need)
    );
    let grants = raws(&cast.grants);
    let s = sizes(&grants);
    println!("POMIAR {} nadań kluczy: RAW {} B, DEFLATE {} B, DEFLATE_DICT {} B", grants.len(), s[0], s[1], s[2]);
}
