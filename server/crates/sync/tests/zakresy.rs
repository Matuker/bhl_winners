//! R2 po oddaniu: zakresy „co mam” i skrót stanu (spec 03 §5, spec 10 §2).

mod common;

use std::collections::BTreeSet;

use common::Rng;
use prost::Message;
use sha2::{Digest, Sha256};
use sz_core::pb;
use sz_sync::{Have, RangeSet};

/// Pary [od, do] wprost ze zbioru numerów: rosnąco, rozłączne, sąsiednie sklejone.
fn expected_pairs(set: &BTreeSet<u64>) -> Vec<(u64, u64)> {
    let mut out: Vec<(u64, u64)> = Vec::new();
    for &s in set {
        match out.last_mut() {
            Some(last) if last.1 + 1 == s => last.1 = s,
            _ => out.push((s, s)),
        }
    }
    out
}

#[test]
fn rangeset_wlasnosc_200_losowych_sekwencji() {
    let mut rng = Rng::new(2026);
    for case in 0..200 {
        let top = rng.range(1, 80);
        let len = rng.below(120) as usize;
        let seq: Vec<u64> = (0..len).map(|_| rng.range(1, top)).collect(); // z powtórzeniami
        let set: BTreeSet<u64> = seq.iter().copied().collect();
        let want = expected_pairs(&set);

        let mut r = RangeSet::default();
        for s in &seq {
            r.insert(*s);
        }
        assert_eq!(r.to_pairs(), want, "przypadek {case}: wstawienia {seq:?}");

        // inna losowa kolejność tych samych numerów → te same pary
        let mut perm = seq.clone();
        rng.shuffle(&mut perm);
        let mut r2 = RangeSet::default();
        for s in &perm {
            r2.insert(*s);
        }
        assert_eq!(r2.to_pairs(), want, "przypadek {case}: permutacja {perm:?}");
        assert_eq!(r2, r);

        // dziury zachowane, `contains` zgodne ze zbiorem
        for s in 0..=top + 2 {
            assert_eq!(r.contains(s), set.contains(&s), "przypadek {case}: contains({s})");
        }
        // pary są kanoniczne: rosnąco, od ≤ do, między parami przerwa ≥ 1
        for w in want.windows(2) {
            assert!(w[0].1 + 1 < w[1].0, "sąsiednie zakresy nie zostały sklejone: {want:?}");
        }
        // round trip przez pary
        assert_eq!(RangeSet::from_pairs(&r.to_pairs()), r);
    }
}

#[test]
fn rangeset_laczy_sasiednie_i_zachowuje_dziury() {
    let mut r = RangeSet::default();
    for s in [1, 2, 3] {
        r.insert(s);
    }
    for s in [5, 6] {
        r.insert(s);
    }
    assert_eq!(r.to_pairs(), vec![(1, 3), (5, 6)], "dziura 4 zachowana");
    r.insert(4);
    assert_eq!(r.to_pairs(), vec![(1, 6)], "wstawienie 4 skleja oba zakresy");
    r.insert(9);
    r.insert(8);
    assert_eq!(r.to_pairs(), vec![(1, 6), (8, 9)]);
    r.insert(7);
    assert_eq!(r.to_pairs(), vec![(1, 9)]);
}

#[test]
fn from_pairs_normalizuje_dowolne_pary() {
    let mut rng = Rng::new(7);
    for _ in 0..200 {
        let n = rng.below(10) as usize;
        let mut pairs = Vec::new();
        let mut set = BTreeSet::new();
        for _ in 0..n {
            let lo = rng.range(1, 60);
            let hi = lo + rng.below(6);
            pairs.push((lo, hi));
            set.extend(lo..=hi);
        }
        rng.shuffle(&mut pairs);
        assert_eq!(RangeSet::from_pairs(&pairs).to_pairs(), expected_pairs(&set), "pary {pairs:?}");
    }
}

fn have_from(rng: &mut Rng, authors: &[[u8; 8]]) -> Vec<([u8; 8], u64)> {
    let mut items = Vec::new();
    for a in authors {
        for _ in 0..rng.below(30) {
            items.push((*a, rng.range(1, 40)));
        }
    }
    items
}

#[test]
fn skrot_have_kanoniczny_niezaleznie_od_kolejnosci_autorow_i_wstawien() {
    let mut rng = Rng::new(99);
    for _ in 0..100 {
        let authors: Vec<[u8; 8]> = (0..rng.range(1, 6)).map(|_| rng.bytes(8).try_into().unwrap()).collect();
        let mut items = have_from(&mut rng, &authors);
        let mut h1 = Have::default();
        for (a, s) in &items {
            h1.insert(*a, *s);
        }
        rng.shuffle(&mut items);
        let mut h2 = Have::default();
        for (a, s) in &items {
            h2.insert(*a, *s);
        }
        assert_eq!(h1.hash(), h2.hash());

        // skrót = SHA-256(proto z autorami rosnąco)[0..8]
        let p = h1.to_proto();
        let sorted: Vec<Vec<u8>> = {
            let mut v: Vec<Vec<u8>> = p.authors.iter().map(|a| a.author.clone()).collect();
            v.sort();
            v
        };
        assert_eq!(p.authors.iter().map(|a| a.author.clone()).collect::<Vec<_>>(), sorted, "autorzy rosnąco");
        for ar in &p.authors {
            assert_eq!(ar.ranges.len() % 2, 0);
            for w in ar.ranges.chunks(2) {
                assert!(w[0] <= w[1]);
            }
        }
        assert_eq!(h1.hash().to_vec(), Sha256::digest(p.encode_to_vec())[..8].to_vec());

        // niekanoniczny proto od rozmówcy (autorzy pomieszani, pary pocięte i nakładające się)
        let mut messy = pb::Have { authors: Vec::new() };
        for ar in p.authors.iter().rev() {
            let mut ranges = Vec::new();
            for w in ar.ranges.chunks(2).rev() {
                // każdą parę rozbijamy na dwie nakładające się
                ranges.extend([w[0], w[1], w[0], w[0]]);
            }
            messy.authors.push(pb::AuthorRanges { author: ar.author.clone(), ranges });
        }
        assert_eq!(Have::from_proto(&messy), h1);
        assert_eq!(Have::from_proto(&messy).hash(), h1.hash());
    }
}

#[test]
fn skrot_have_ignoruje_puste_wpisy_autorow() {
    let mut h = Have::default();
    h.insert([1; 8], 1);
    let mut with_empty = h.clone();
    with_empty.0.insert([2; 8], RangeSet::default());
    assert_eq!(with_empty.hash(), h.hash(), "pusty wpis autora nie może zmieniać skrótu stanu");
}

#[test]
fn wektor_sync_ranges_json() {
    let p = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../../testdata/vectors/sync_ranges.json");
    let v: serde_json::Value = serde_json::from_slice(&std::fs::read(p).unwrap()).unwrap();
    let pairs_of = |x: &serde_json::Value| -> Vec<(u64, u64)> {
        x.as_array().unwrap().iter().map(|p| (p[0].as_u64().unwrap(), p[1].as_u64().unwrap())).collect()
    };
    let have_of = |x: &serde_json::Value| -> Have {
        let mut h = Have::default();
        for a in x.as_array().unwrap() {
            let id: [u8; 8] = hex::decode(a["author"].as_str().unwrap()).unwrap().try_into().unwrap();
            for (lo, hi) in pairs_of(&a["pairs"]) {
                for s in lo..=hi {
                    h.insert(id, s);
                }
            }
        }
        h
    };
    for c in v["inserts"].as_array().unwrap() {
        let mut r = RangeSet::default();
        for s in c["inserts"].as_array().unwrap() {
            r.insert(s.as_u64().unwrap());
        }
        assert_eq!(r.to_pairs(), pairs_of(&c["pairs"]), "{}", c["name"]);
    }
    for c in v["diffs"].as_array().unwrap() {
        let a = have_of(&c["a"]);
        let b = have_of(&c["b"]);
        assert_eq!(a.difference(&b), have_of(&c["a_minus_b"]), "{}", c["name"]);
        assert_eq!(b.difference(&a), have_of(&c["b_minus_a"]), "{}", c["name"]);
    }
    for c in v["have_hashes"].as_array().unwrap() {
        let h = have_of(&c["have"]);
        assert_eq!(hex::encode(h.to_proto().encode_to_vec()), c["have_proto_hex"].as_str().unwrap(), "{}", c["name"]);
        assert_eq!(hex::encode(h.hash()), c["have_hash_hex"].as_str().unwrap(), "{}", c["name"]);
    }
}
