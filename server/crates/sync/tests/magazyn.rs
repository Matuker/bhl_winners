//! R2 po oddaniu: magazyn zdarzeń (spec 03 §6, §8; spec 05 §7; spec 10 §2).

mod common;

use std::collections::BTreeSet;

use common::*;
use sz_core::pb;
use sz_core::{AuthorId, Origin, Payload, Reject, Scope, Verified};
use sz_sync::{EventStore, Have, MemStore, SqliteStore, Via};

fn stores() -> Vec<(&'static str, Box<dyn EventStore>)> {
    vec![
        ("MemStore", Box::new(MemStore::new())),
        ("SqliteStore", Box::new(SqliteStore::open_in_memory().unwrap())),
    ]
}

// ───────────────────────── idempotencja ─────────────────────────

#[test]
fn idempotencja_to_samo_zdarzenie_3_razy_daje_1_wiersz() {
    let mut cast = Cast::new();
    let mut rng = Rng::new(1);
    let v = cast.random_mesh(&mut rng, T0);
    for (name, mut s) in stores() {
        let r1 = s.insert(&v, Via::Local, T0).unwrap();
        let r2 = s.insert(&v, Via::Nearby, T0 + 1).unwrap();
        let r3 = s.insert(&v, Via::Http, T0 + 2).unwrap();
        assert_eq!((r1, r2, r3), (true, false, false), "{name}: insert zwraca true tylko raz");
        assert_eq!(rows(s.as_ref()), 1, "{name}: jeden wiersz");
        let mut via = None;
        s.replay(&mut |e| via = Some((e.via, e.received_ms)));
        assert_eq!(via, Some((Via::Local, T0)), "{name}: zostaje pierwszy zapis");
    }
}

#[test]
fn idempotencja_przez_wezel() {
    let mut cast = Cast::new();
    let mut rng = Rng::new(2);
    let v = cast.random_mesh(&mut rng, T0);
    for (name, s) in stores() {
        let mut node = sz_sync::Node::new(cast.trust(), s, [1; 8], "W");
        let a = node.ingest(v.raw.clone(), Via::Nearby, Origin::Mesh, T0).unwrap();
        let b = node.ingest(v.raw.clone(), Via::Nearby, Origin::Mesh, T0).unwrap();
        let c = node.ingest(v.raw.clone(), Via::Http, Origin::Gateway, T0).unwrap();
        assert!(a.is_some() && b.is_none() && c.is_none(), "{name}: ingest zwraca nowe zdarzenie raz");
        assert_eq!(rows(node.store.as_ref()), 1, "{name}");
    }
}

// ───────────────────────── missing_for ─────────────────────────

/// Wszechświat do testów wyboru: mesh, bezpośredni, serwer, wygasłe, unieważnienie.
fn universe(seed: u64) -> (Cast, Vec<Verified>) {
    let mut cast = Cast::new();
    let mut rng = Rng::new(seed);
    let mut all: Vec<Verified> = cast.grants.clone();
    all.extend(cast.random_mesh_set(&mut rng, 60));
    // zakres bezpośredni: stany magazynu
    for i in 0..4 {
        let raw = cast.warehouse.sign(T0 + 1_000 * i, 0, Payload::StockSet(pb::StockSet {
            site_id: WAREHOUSE_SITE,
            product: 1 + i as i32,
            qty: 40 + i as u32,
        }));
        all.push(cast.verify(&raw, T0));
    }
    // zakres serwer: oferta, odpowiedź, dostępność
    let raw = cast.hq.sign(T0 + 5_000, 0, Payload::OfferIssued(pb::OfferIssued {
        offer_id: 1, order_id: 1, carrier_id: 1, vehicle_id: 1, from_site: 10, timeout_s: 120,
    }));
    all.push(cast.verify(&raw, T0));
    let raw = cast.dispatcher.sign(T0 + 6_000, 0, Payload::OfferAnswered(pb::OfferAnswered {
        offer_id: 1, answer: pb::OfferAnswer::Accept as i32,
    }));
    all.push(cast.verify(&raw, T0));
    let raw = cast.dispatcher.sign(T0 + 7_000, 0, Payload::VehicleAvail(pb::VehicleAvailability {
        vehicle_id: 2, available: false,
    }));
    all.push(cast.verify(&raw, T0));
    // klasa 0: unieważnienie (niczego tu nie usuwa: last_valid_seq duże)
    let raw = cast.hq.sign(T0 + 8_000, 0, Payload::KeyRevoked(pb::KeyRevoked {
        author: cast.dispatcher.id().to_vec(),
        last_valid_seq: 1_000,
    }));
    all.push(cast.verify(&raw, T0));
    // wygasłe przed NOW: pozycje sprzed 20 min (TTL 600 s) i utrudnienie sprzed 3 h (TTL 7200 s)
    for d in 0..2 {
        let raw = cast.drivers[d].sign(NOW - 1_200_000, 600, Payload::Beacon(pb::PositionBeacon {
            vehicle_id: d as u32 + 1, lat_e5: 1, lon_e5: 2, battery_pct: 50,
        }));
        all.push(cast.verify(&raw, NOW - 1_200_000));
    }
    let raw = cast.drivers[2].sign(NOW - 3 * 3_600_000, 7_200, Payload::Obstruction(pb::ObstructionObs {
        edge_id: 7, kind: 1, passable: false, lat_e5: 1, lon_e5: 1,
    }));
    all.push(cast.verify(&raw, NOW - 3 * 3_600_000));
    (cast, all)
}

fn expected_missing(all: &[Verified], peer: &Have, now: u64, include_direct: bool) -> Vec<(AuthorId, u64)> {
    let mut c: Vec<&Verified> = all
        .iter()
        .filter(|v| match v.scope {
            Scope::Mesh => true,
            Scope::Direct => include_direct,
            Scope::Server => false,
        })
        .filter(|v| !peer.contains(&v.author, v.seq))
        .filter(|v| !spec_expired(v, now))
        .collect();
    c.sort_by_key(|v| spec_order_key(v));
    c.iter().map(|v| (v.author, v.seq)).collect()
}

fn random_peer(rng: &mut Rng, all: &[Verified], percent: u64) -> Have {
    let mut h = Have::default();
    for v in all {
        if rng.chance(percent) {
            h.insert(v.author, v.seq);
        }
    }
    h
}

#[test]
fn missing_for_dokladna_roznica_i_kolejnosc_wg_spec() {
    for seed in 0..10u64 {
        let (_cast, all) = universe(100 + seed);
        let mut rng = Rng::new(seed);
        for (name, mut s) in stores() {
            for v in &all {
                assert!(s.insert(v, Via::Sim, T0).unwrap());
            }
            for pct in [0u64, 30, 70, 100] {
                let peer = random_peer(&mut rng, &all, pct);
                let got = keys(&s.missing_for(&peer, NOW, 0));
                let want = expected_missing(&all, &peer, NOW, false);
                assert_eq!(got, want, "{name}, ziarno {seed}, rozmówca ma {pct}%");
            }
        }
    }
}

#[test]
fn missing_for_klasa_0_unieważnienie_przed_nadaniem_przed_reszta() {
    let (_cast, all) = universe(5);
    for (name, mut s) in stores() {
        for v in &all {
            s.insert(v, Via::Sim, T0).unwrap();
        }
        let got = s.missing_for(&Have::default(), NOW, 0);
        let kinds: Vec<u32> = got.iter().map(kind_num).collect();
        assert_eq!(kinds[0], 11, "{name}: pierwsze KeyRevoked");
        let n_grants = all.iter().filter(|v| matches!(v.payload, Payload::KeyGrant(_))).count();
        assert!(kinds[1..=n_grants].iter().all(|k| *k == 10), "{name}: potem wszystkie KeyGrant: {kinds:?}");
        // klasy niemalejąco
        let classes: Vec<u8> = got
            .iter()
            .map(|e| {
                let b = <pb::EventBody as prost::Message>::decode(e.body.as_slice()).unwrap();
                sz_core::class_of(&b.payload.unwrap())
            })
            .collect();
        assert!(classes.windows(2).all(|w| w[0] <= w[1]), "{name}: klasy rosnąco {classes:?}");
    }
}

#[test]
fn missing_for_pomija_wygasle_bezposredni_i_serwer() {
    let (_cast, all) = universe(6);
    for (name, mut s) in stores() {
        for v in &all {
            s.insert(v, Via::Sim, T0).unwrap();
        }
        let got = s.missing_for(&Have::default(), NOW, 0);
        for e in &got {
            assert_eq!(scope_of_raw(e), Scope::Mesh, "{name}: w paczce mesh tylko zakres mesh");
        }
        let expired: BTreeSet<_> = all.iter().filter(|v| spec_expired(v, NOW)).map(|v| (v.author, v.seq)).collect();
        assert_eq!(expired.len(), 3);
        assert!(keys(&got).iter().all(|k| !expired.contains(k)), "{name}: wygasłe nie idą");
    }
}

#[test]
fn missing_for_server_zawiera_bezposredni_nigdy_serwer() {
    for seed in 0..5u64 {
        let (_cast, all) = universe(200 + seed);
        let mut rng = Rng::new(seed);
        for (name, mut s) in stores() {
            for v in &all {
                s.insert(v, Via::Sim, T0).unwrap();
            }
            let peer = random_peer(&mut rng, &all, 40);
            let got = s.missing_for_server(&peer, NOW, 0);
            assert_eq!(keys(&got), expected_missing(&all, &peer, NOW, true), "{name}");
            assert!(got.iter().all(|e| scope_of_raw(e) != Scope::Server), "{name}: zakres serwer nie wychodzi");
            let direct = got.iter().filter(|e| scope_of_raw(e) == Scope::Direct).count();
            let want_direct = all
                .iter()
                .filter(|v| v.scope == Scope::Direct && !peer.contains(&v.author, v.seq))
                .count();
            assert_eq!(direct, want_direct, "{name}: wszystkie brakujące stany magazynu idą do serwera");
        }
    }
}

#[test]
fn missing_for_respektuje_max_bytes_jako_najdluzszy_prefiks() {
    let (_cast, all) = universe(7);
    for (name, mut s) in stores() {
        for v in &all {
            s.insert(v, Via::Sim, T0).unwrap();
        }
        let full = s.missing_for(&Have::default(), NOW, 0);
        let total = list_len(&full);
        for limit in [1usize, 50, 150, 151, 300, 1_000, 2_345, 5_000, total - 1, total, total + 100] {
            let got = s.missing_for(&Have::default(), NOW, limit);
            assert!(list_len(&got) <= limit, "{name}: limit {limit}, wysłano {} B", list_len(&got));
            assert_eq!(keys(&got), keys(&full[..got.len()]), "{name}: limit {limit}: to nie jest prefiks kolejności");
            if got.len() < full.len() {
                assert!(
                    list_len(&full[..got.len() + 1]) > limit,
                    "{name}: limit {limit}: zmieściłoby się jeszcze jedno zdarzenie"
                );
            }
        }
    }
}

/// Rozstrzygnięcie orkiestratora (b): wygasłe, gdy `now_ms >= hlc_ms + ttl_s·1000` (jak `sz-core`).
/// Na samej granicy zdarzenie nie może pójść w paczce, bo odbiorca odrzuci je jako `Expired`.
#[test]
fn granica_wygasniecia_now_rowne_hlc_plus_ttl() {
    let mut cast = Cast::new();
    let raw = cast.drivers[0].sign(T0, 600, Payload::Beacon(pb::PositionBeacon {
        vehicle_id: 1, lat_e5: 1, lon_e5: 1, battery_pct: 1,
    }));
    let v = cast.verify(&raw, T0);
    let boundary = T0 + 600_000;
    // sz-core na granicy odrzuca
    assert_eq!(cast.master.verify(&raw, boundary, Origin::Mesh).unwrap_err(), Reject::Expired);
    assert!(cast.master.verify(&raw, boundary - 1, Origin::Mesh).is_ok());
    for (name, mut s) in stores() {
        s.insert(&v, Via::Local, T0).unwrap();
        assert_eq!(s.missing_for(&Have::default(), boundary - 1, 0).len(), 1, "{name}: ms przed granicą jeszcze idzie");
        assert!(
            s.missing_for(&Have::default(), boundary, 0).is_empty(),
            "{name}: na granicy now == hlc_ms + ttl·1000 zdarzenie jest wygasłe i nie może iść"
        );
        assert!(s.missing_for_server(&Have::default(), boundary, 0).is_empty(), "{name}: brama też");
    }
}

// ───────────────────────── SQLite: trwałość i replay ─────────────────────────

type Row = (AuthorId, u64, u64, u32, Vec<u8>, Vec<u8>, Via, u64);

fn dump(s: &dyn EventStore) -> Vec<Row> {
    let mut out = Vec::new();
    s.replay(&mut |e| {
        out.push((e.v.author, e.v.seq, e.v.hlc.0, e.v.ttl_s, e.v.raw.body.clone(), e.v.raw.sig.clone(), e.via, e.received_ms))
    });
    out
}

#[test]
fn sqlite_po_zamknieciu_i_otwarciu_have_i_replay_te_same() {
    let (_cast, all) = universe(8);
    let dir = temp_dir("reopen");
    let path = dir.join("ev.db");
    let (have1, dump1, mesh1);
    {
        let mut s = SqliteStore::open(&path).unwrap();
        // wstawiamy w losowej kolejności, z różnymi drogami
        let mut order: Vec<usize> = (0..all.len()).collect();
        Rng::new(3).shuffle(&mut order);
        for (k, i) in order.iter().enumerate() {
            let via = [Via::Local, Via::Nearby, Via::Http, Via::Server, Via::Lan, Via::Sim][k % 6];
            s.insert(&all[*i], via, T0 + k as u64).unwrap();
        }
        have1 = s.have();
        dump1 = dump(&s);
        mesh1 = keys(&s.missing_for(&Have::default(), NOW, 0));
    }
    let s = SqliteStore::open(&path).unwrap();
    assert_eq!(s.have(), have1);
    assert_eq!(dump(&s), dump1);
    assert_eq!(dump1.len(), all.len());
    assert_eq!(keys(&s.missing_for(&Have::default(), NOW, 0)), mesh1);
    // `replay` rosnąco wg (hlc, author, seq)
    let order: Vec<(u64, AuthorId, u64)> = dump1.iter().map(|r| (r.2, r.0, r.1)).collect();
    let mut sorted = order.clone();
    sorted.sort();
    assert_eq!(order, sorted);
    // ten sam zbiór co wstawiony
    let want: BTreeSet<_> = all.iter().map(|v| (v.author, v.seq)).collect();
    assert_eq!(dump1.iter().map(|r| (r.0, r.1)).collect::<BTreeSet<_>>(), want);
    drop(s);
    let _ = std::fs::remove_dir_all(&dir);
}

#[test]
fn replay_rosnaco_hlc_author_seq_takze_przy_remisach() {
    let mut cast = Cast::new();
    // Ten sam hlc u kilku autorów i rosnące seq: remis rozstrzyga author, potem seq.
    let mut all = Vec::new();
    for d in 0..3 {
        for _ in 0..2 {
            let raw = cast.drivers[d].sign(T0, 0, Payload::OrderProgress(pb::OrderProgress { order_id: 1, stage: 1 }));
            all.push(cast.verify(&raw, T0));
        }
    }
    let mut rng = Rng::new(4);
    for (name, mut s) in stores() {
        let mut shuffled = all.clone();
        rng.shuffle(&mut shuffled);
        for v in &shuffled {
            s.insert(v, Via::Sim, T0).unwrap();
        }
        let got: Vec<(u64, AuthorId, u64)> = dump(s.as_ref()).iter().map(|r| (r.2, r.0, r.1)).collect();
        let mut want: Vec<(u64, AuthorId, u64)> = all.iter().map(|v| (v.hlc.0, v.author, v.seq)).collect();
        want.sort();
        assert_eq!(got, want, "{name}");
    }
}

// ───────────────────────── unieważnienie ─────────────────────────

fn revocation_case(mut node: sz_sync::Node, cast: &mut Cast, name: &str) {
    for g in &cast.grants {
        put(&mut node, g);
    }
    let driver = cast.drivers[0].id();
    let mut evs = Vec::new();
    for i in 0..6u64 {
        let raw = cast.drivers[0].sign(T0 + i, 0, Payload::OrderProgress(pb::OrderProgress { order_id: i as u32, stage: 1 }));
        evs.push(raw.clone());
        node.ingest(raw, Via::Nearby, Origin::Mesh, T0 + 10).unwrap();
    }
    assert_eq!(node.store.have().0[&driver].to_pairs(), vec![(1, 6)]);
    let rev = cast.hq.sign(T0 + 20, 0, Payload::KeyRevoked(pb::KeyRevoked { author: driver.to_vec(), last_valid_seq: 3 }));
    assert!(node.ingest(rev, Via::Nearby, Origin::Mesh, T0 + 20).unwrap().is_some());
    assert_eq!(node.store.have().0[&driver].to_pairs(), vec![(1, 3)], "{name}: seq 4..6 usunięte z magazynu");
    let left: Vec<u64> = content(node.store.as_ref()).keys().filter(|(a, _)| *a == driver).map(|(_, s)| *s).collect();
    assert_eq!(left, vec![1, 2, 3], "{name}: replay bez seq > last_valid_seq");
    assert!(
        keys(&node.store.missing_for(&Have::default(), T0 + 30, 0)).iter().all(|(a, s)| *a != driver || *s <= 3),
        "{name}: unieważnione nie idą dalej"
    );
    for (i, raw) in evs.iter().enumerate() {
        let r = node.ingest(raw.clone(), Via::Nearby, Origin::Mesh, T0 + 40);
        if i < 3 {
            assert!(matches!(r, Ok(None)), "{name}: seq {} ważne (duplikat)", i + 1);
        } else {
            assert_eq!(r.unwrap_err(), Reject::Revoked, "{name}: seq {} odrzucone przy ponownym przyjęciu", i + 1);
        }
    }
    assert_eq!(node.store.have().0[&driver].to_pairs(), vec![(1, 3)]);
}

#[test]
fn uniewaznienie_usuwa_i_odrzuca_mem() {
    let mut cast = Cast::new();
    let node = mem_node("W", 1, cast.bare_trust());
    revocation_case(node, &mut cast, "MemStore");
}

#[test]
fn uniewaznienie_usuwa_i_odrzuca_sqlite() {
    let mut cast = Cast::new();
    let node = sqlite_mem_node("W", 1, cast.bare_trust());
    revocation_case(node, &mut cast, "SqliteStore");
}

#[test]
fn uniewaznienie_przetrwa_ponowne_otwarcie_sqlite() {
    let mut cast = Cast::new();
    let dir = temp_dir("revoke");
    let path = dir.join("ev.db");
    let driver = cast.drivers[1].id();
    {
        let mut node = sz_sync::Node::new(cast.bare_trust(), Box::new(SqliteStore::open(&path).unwrap()), [2; 8], "S");
        for g in &cast.grants {
            put(&mut node, g);
        }
        for i in 0..5u64 {
            let raw = cast.drivers[1].sign(T0 + i, 0, Payload::OrderProgress(pb::OrderProgress { order_id: 1, stage: 1 }));
            node.ingest(raw, Via::Nearby, Origin::Mesh, T0).unwrap();
        }
        let rev = cast.hq.sign(T0 + 9, 0, Payload::KeyRevoked(pb::KeyRevoked { author: driver.to_vec(), last_valid_seq: 2 }));
        node.ingest(rev, Via::Nearby, Origin::Mesh, T0 + 9).unwrap();
    }
    let s = SqliteStore::open(&path).unwrap();
    assert_eq!(s.have().0[&driver].to_pairs(), vec![(1, 2)]);
    drop(s);
    let _ = std::fs::remove_dir_all(&dir);
}

/// Spec 03 §3: „Zdarzenia tego autora o seq > last_valid_seq są odrzucane i usuwane z magazynu.”
/// Dotyczy także unieważnienia wystawionego przez sam węzeł (serwer: `POST /api/keys/revoke` → `Node::emit`).
#[test]
fn uniewaznienie_wystawione_przez_emit_tez_czysci_magazyn() {
    let mut cast = Cast::new();
    let mut node = mem_node("Serwer", 9, cast.bare_trust());
    for g in &cast.grants {
        put(&mut node, g);
    }
    // sztab w tym węźle: seq sztabu kontynuuje się od nadań
    let driver = cast.drivers[2].id();
    for i in 0..5u64 {
        let raw = cast.drivers[2].sign(T0 + i, 0, Payload::OrderProgress(pb::OrderProgress { order_id: 1, stage: 1 }));
        node.ingest(raw, Via::Http, Origin::Gateway, T0).unwrap();
    }
    let hq = keypair(sz_core::Role::Hq, 0);
    node.emit(&hq, Payload::KeyRevoked(pb::KeyRevoked { author: driver.to_vec(), last_valid_seq: 2 }), T0 + 100);
    assert_eq!(
        node.store.have().0[&driver].to_pairs(),
        vec![(1, 2)],
        "po KeyRevoked wystawionym przez emit zdarzenia seq 3..5 powinny zniknąć z magazynu"
    );
}

/// `seq` jest `uint64`. Zapis w SQLite jako INTEGER ze znakiem nie może psuć reguły `seq > last_valid_seq`.
#[test]
fn uniewaznienie_usuwa_takze_seq_powyzej_2_do_63() {
    let cast = Cast::new();
    let big = (1u64 << 63) + 5;
    let raw = sz_core::sign_event(&cast.drivers[0].kp, big, sz_core::Hlc(T0 << 16), 0,
        Payload::OrderProgress(pb::OrderProgress { order_id: 1, stage: 1 }));
    let v = cast.verify(&raw, T0);
    let driver = cast.drivers[0].id();
    for (name, mut s) in stores() {
        s.insert(&v, Via::Nearby, T0).unwrap();
        assert!(s.have().contains(&driver, big), "{name}");
        s.purge_author_after(driver, 10).unwrap();
        assert!(!s.have().contains(&driver, big), "{name}: seq {big} > 10 musi zniknąć");
        assert_eq!(rows(s.as_ref()), 0, "{name}");
    }
}

#[test]
fn rozne_bajty_tego_samego_author_seq_zostaje_pierwsza_wersja() {
    let cast = Cast::new();
    let p1 = Payload::OrderProgress(pb::OrderProgress { order_id: 1, stage: 1 });
    let p2 = Payload::OrderProgress(pb::OrderProgress { order_id: 1, stage: 2 });
    let a = sz_core::sign_event(&cast.drivers[0].kp, 1, sz_core::Hlc(T0 << 16), 0, p1);
    let b = sz_core::sign_event(&cast.drivers[0].kp, 1, sz_core::Hlc(T0 << 16), 0, p2);
    for (name, s) in stores() {
        let mut node = sz_sync::Node::new(cast.trust(), s, [1; 8], "W");
        assert!(node.ingest(a.clone(), Via::Nearby, Origin::Mesh, T0).unwrap().is_some());
        assert!(node.ingest(b.clone(), Via::Nearby, Origin::Mesh, T0).unwrap().is_none(), "{name}");
        let c = content(node.store.as_ref());
        assert_eq!(c.len(), 1);
        assert_eq!(c.values().next().unwrap().0, a.body, "{name}: zostaje pierwsza wersja");
    }
}

// ───────────────────────── wektor sync_order.json ─────────────────────────

#[test]
fn wektor_sync_order_json() {
    use prost::Message;
    let p = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../../testdata/vectors/sync_order.json");
    let doc: serde_json::Value = serde_json::from_slice(&std::fs::read(p).unwrap()).unwrap();
    let now = doc["now_ms"].as_u64().unwrap();
    let mut all = Vec::new();
    for e in doc["events"].as_array().unwrap() {
        let body = hex::decode(e["body_hex"].as_str().unwrap()).unwrap();
        let sig = hex::decode(e["sig_hex"].as_str().unwrap()).unwrap();
        let b = pb::EventBody::decode(body.as_slice()).unwrap();
        let scope = match e["scope"].as_str().unwrap() {
            "mesh" => Scope::Mesh,
            "direct" => Scope::Direct,
            _ => Scope::Server,
        };
        all.push(Verified {
            author: b.author.as_slice().try_into().unwrap(),
            seq: b.seq,
            hlc: sz_core::Hlc(b.hlc),
            ttl_s: b.ttl_s,
            payload: b.payload.unwrap(),
            class: e["class"].as_u64().unwrap() as u8,
            scope,
            raw: pb::SignedEvent { body, sig },
        });
    }
    let name = |k: &(AuthorId, u64)| format!("{}:{}", hex::encode(k.0), k.1);
    for c in doc["cases"].as_array().unwrap() {
        let mut peer = Have::default();
        for a in c["peer_have"].as_array().unwrap() {
            let id: AuthorId = hex::decode(a["author"].as_str().unwrap()).unwrap().try_into().unwrap();
            for pr in a["pairs"].as_array().unwrap() {
                for s in pr[0].as_u64().unwrap()..=pr[1].as_u64().unwrap() {
                    peer.insert(id, s);
                }
            }
        }
        let expected: Vec<String> =
            c["expected"].as_array().unwrap().iter().map(|x| x.as_str().unwrap().to_string()).collect();
        let direct = c["include_direct"].as_bool().unwrap();
        let max = c["max_bytes"].as_u64().unwrap() as usize;
        if max == 0 {
            // kolejność z wektora zgodna z komparatorem ze specyfikacji
            let spec: Vec<String> = expected_missing(&all, &peer, now, direct).iter().map(name).collect();
            assert_eq!(spec, expected, "{}: wektor ≠ rozdz. 03 §6", c["name"]);
        }
        for (sname, mut s) in stores() {
            for v in &all {
                s.insert(v, Via::Sim, now).unwrap();
            }
            let got = if direct { s.missing_for_server(&peer, now, max) } else { s.missing_for(&peer, now, max) };
            let got: Vec<String> = keys(&got).iter().map(name).collect();
            assert_eq!(got, expected, "{sname}: {}", c["name"]);
        }
    }
}
