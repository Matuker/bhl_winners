//! Testy sesji, bramy i zbieżności z prawdziwym `sz-core` (klucze demo, prawdziwe podpisy)
//! oraz generatory wektorów z prawdziwie podpisanych zdarzeń.

use prost::Message;
use sz_core::pb::{self, frame::Kind, Codec};
use sz_core::{demo_seed, Keypair, Payload, Role, Trust, Verified};

use crate::compress::*;
use crate::*;

pub const PHRASE: &str = "sztafeta-bhl-2026";
pub const T0: u64 = 1_780_000_000_000;

pub(crate) fn kp(role: Role, subject: u32) -> Keypair {
    Keypair::from_seed(demo_seed(PHRASE, role, subject))
}

pub(crate) fn node(label: &str, dev: u8, sqlite: bool) -> Node {
    let hq = kp(Role::Hq, 0);
    let store: Box<dyn EventStore> =
        if sqlite { Box::new(SqliteStore::open_in_memory().unwrap()) } else { Box::new(MemStore::new()) };
    Node::new(Trust::new(hq.public()), store, [dev; 8], label)
}

fn grant(hq: &Keypair, n: &mut Node, who: &Keypair, role: Role, subject: u32, name: &str, t: u64) -> Verified {
    n.emit(
        hq,
        Payload::KeyGrant(pb::KeyGrant { pubkey: who.public().to_vec(), role: role as i32, subject_id: subject, name: name.into() }),
        t,
    )
}

fn announce(hq: &Keypair, n: &mut Node, text: &str, alarm: bool, t: u64) -> Verified {
    n.emit(hq, Payload::Announcement(pb::Announcement { text: text.into(), alarm }), t)
}

fn need(fac: &Keypair, n: &mut Node, product: pb::Product, t: u64) -> Verified {
    n.emit(
        fac,
        Payload::Need(pb::NeedReported { site_id: 1, product: product as i32, qty: 3, lasts_min: 90, life_threat: false, rate_per_h: 0, note: String::new(), supersedes_seq: 0 }),
        t,
    )
}

fn frame_len(f: &Frame) -> usize {
    f.encoded_len()
}

/// Symuluje sesję dwóch węzłów. `limit` = ile ramek najwyżej dostarczyć (None = wszystkie).
/// Zwraca (suma bajtów ramek, ramki a→b, ramki b→a).
fn pump(a: &mut Node, b: &mut Node, now: u64, limit: Option<usize>) -> (usize, Vec<Frame>, Vec<Frame>) {
    let (ha, hb) = (Session::start(a), Session::start(b));
    pump_with(a, b, now, limit, ha, hb)
}

fn pump_with(a: &mut Node, b: &mut Node, now: u64, limit: Option<usize>, ha: Frame, hb: Frame) -> (usize, Vec<Frame>, Vec<Frame>) {
    let (mut sa, mut sb) = (Session::default(), Session::default());
    let mut to_b = vec![ha];
    let mut to_a = vec![hb];
    let (mut log_ab, mut log_ba) = (Vec::new(), Vec::new());
    let mut delivered = 0usize;
    let mut bytes = 0;
    while !to_a.is_empty() || !to_b.is_empty() {
        for f in std::mem::take(&mut to_b) {
            if limit.is_some_and(|l| delivered >= l) {
                return (bytes, log_ab, log_ba);
            }
            delivered += 1;
            bytes += frame_len(&f);
            log_ab.push(f.clone());
            to_a.extend(sb.on_frame(b, f, Via::Sim, now).frames);
        }
        for f in std::mem::take(&mut to_a) {
            if limit.is_some_and(|l| delivered >= l) {
                return (bytes, log_ab, log_ba);
            }
            delivered += 1;
            bytes += frame_len(&f);
            log_ba.push(f.clone());
            to_b.extend(sa.on_frame(a, f, Via::Sim, now).frames);
        }
    }
    (bytes, log_ab, log_ba)
}

fn count(n: &Node) -> usize {
    let mut c = 0;
    n.store.replay(&mut |_| c += 1);
    c
}

fn keys_of(n: &Node) -> Vec<(sz_core::AuthorId, u64)> {
    let mut v = Vec::new();
    n.store.replay(&mut |e| v.push((e.v.author, e.v.seq)));
    v.sort();
    v
}

#[test]
fn kontakt_bez_zmian_to_hello_i_done() {
    let hq = kp(Role::Hq, 0);
    let mut a = node("A", 1, false);
    let mut b = node("B", 2, false);
    announce(&hq, &mut a, "x", false, T0);
    let evs = a.store.missing_for(&Have::default(), T0, 0);
    for e in evs {
        b.ingest(e, Via::Sim, sz_core::Origin::Mesh, T0).unwrap();
    }
    let (bytes, ab, ba) = pump(&mut a, &mut b, T0, None);
    for f in ab.iter().chain(&ba) {
        assert!(matches!(f.kind, Some(Kind::Hello(_)) | Some(Kind::Done(_))), "{f:?}");
    }
    assert_eq!(ab.len(), 2);
    assert!(bytes <= 100, "{bytes} B");
}

#[test]
fn zbieznosc_rozlacznych_zbiorow_i_known_peer_hash() {
    for sqlite in [false, true] {
        let hq = kp(Role::Hq, 0);
        let fac = kp(Role::Facility, 1);
        let mut a = node("A", 1, sqlite);
        let mut b = node("B", 2, sqlite);
        // wspólne nadanie, potem rozłączne zdarzenia
        let g = grant(&hq, &mut a, &fac, Role::Facility, 1, "Szpital", T0);
        b.ingest(g.raw.clone(), Via::Sim, sz_core::Origin::Mesh, T0).unwrap();
        announce(&hq, &mut a, "od A", false, T0 + 10);
        need(&fac, &mut b, pb::Product::Water, T0 + 20);
        let (_, _, _) = pump(&mut a, &mut b, T0 + 1000, None);
        assert_eq!(a.store.have(), b.store.have());
        assert_eq!(keys_of(&a), keys_of(&b));
        assert_eq!(count(&a), 3);
        // drugi kontakt: stany równe → bez Have i Batch
        let (bytes, ab, ba) = pump(&mut a, &mut b, T0 + 2000, None);
        assert!(bytes <= 100, "{bytes}");
        assert!(ab.iter().chain(&ba).all(|f| !matches!(f.kind, Some(Kind::Have(_)) | Some(Kind::Batch(_)))));
        // known_peer_hash: B ma nowe zdarzenie, A bez zmian → A nie wysyła Have
        need(&fac, &mut b, pb::Product::Food, T0 + 3000);
        let (_, ab, ba) = pump(&mut a, &mut b, T0 + 4000, None);
        assert!(!ab.iter().any(|f| matches!(f.kind, Some(Kind::Have(_)))), "A nie powinien słać Have");
        assert!(ba.iter().any(|f| matches!(f.kind, Some(Kind::Have(_)))), "B (zmieniony) wysyła Have");
        assert_eq!(a.store.have(), b.store.have());
        assert_eq!(count(&a), 4);
    }
}

#[test]
fn zerwanie_sesji_w_dowolnym_miejscu_konczy_sie_zbieznoscia() {
    let hq = kp(Role::Hq, 0);
    let fac = kp(Role::Facility, 1);
    for cut in 0..9 {
        let mut a = node("A", 1, false);
        let mut b = node("B", 2, false);
        let g = grant(&hq, &mut a, &fac, Role::Facility, 1, "Szpital", T0);
        b.ingest(g.raw, Via::Sim, sz_core::Origin::Mesh, T0).unwrap();
        for i in 0..5 {
            announce(&hq, &mut a, &format!("a{i}"), i == 0, T0 + 10 + i);
            need(&fac, &mut b, pb::Product::Water, T0 + 100 + i);
        }
        let _ = pump(&mut a, &mut b, T0 + 1000, Some(cut));
        let _ = pump(&mut a, &mut b, T0 + 2000, None);
        assert_eq!(a.store.have(), b.store.have(), "cut={cut}");
        assert_eq!(count(&a), count(&b));
        assert_eq!(count(&a), 11, "cut={cut}");
    }
}

#[test]
fn lancuch_a_b_c_i_krotki_kontakt() {
    let hq = kp(Role::Hq, 0);
    let mut a = node("A", 1, false);
    let mut b = node("B", 2, false);
    let mut c = node("C", 3, false);
    for i in 0..4 {
        announce(&hq, &mut a, &format!("n{i}"), false, T0 + i);
    }
    pump(&mut a, &mut b, T0 + 100, None);
    pump(&mut b, &mut c, T0 + 200, None);
    assert_eq!(count(&c), 4);
    assert_eq!(keys_of(&a), keys_of(&c));

    // krótki kontakt: Hello z max_bytes mieszczącym 2 zdarzenia → dwa najwyższego priorytetu
    let mut d = node("D", 4, false);
    announce(&hq, &mut a, "alarm", true, T0 + 500); // klasa 0
    let all = a.store.missing_for(&Have::default(), T0 + 600, 0);
    let two = wire_cost(&all[0]) + wire_cost(&all[1]);
    let ha = Session::start(&a);
    let hd = Session::start_for(&d, None, two as u32);
    pump_with(&mut a, &mut d, T0 + 600, None, ha, hd);
    assert_eq!(count(&d), 2, "dwa zdarzenia o najwyższym priorytecie");
    let mut got = keys_of(&d);
    let mut want: Vec<_> = all[..2].iter().map(|e| event_key(e).unwrap()).collect();
    got.sort();
    want.sort();
    assert_eq!(got, want);
}

#[test]
fn odrzucone_zdarzenie_nie_idzie_dalej() {
    let hq = kp(Role::Hq, 0);
    let mut a = node("A", 1, false);
    let mut b = node("B", 2, false);
    let mut c = node("C", 3, false);
    let ok = announce(&hq, &mut a, "dobre", false, T0);
    let mut bad = announce(&hq, &mut a, "zepsute", false, T0 + 1);
    // psujemy podpis w paczce wysyłanej do B (ale A trzyma poprawne)
    bad.raw.sig[0] ^= 0xFF;
    let batch = encode_batch(&[ok.raw.clone(), bad.raw.clone()], 1);
    let mut sb = Session::default();
    let out = sb.on_frame(&mut b, Frame { kind: Some(Kind::Batch(batch)) }, Via::Sim, T0 + 10);
    assert_eq!(out.accepted.len(), 1);
    assert_eq!(out.rejected, vec![sz_core::Reject::BadSignature]);
    assert_eq!(out.hops[0].rejected, 1);
    assert_eq!(out.hops[0].events, 1);
    assert!(out.hops[0].raw_bytes as usize >= out.hops[0].bytes as usize || out.hops[0].raw_bytes > 0);
    pump(&mut b, &mut c, T0 + 20, None);
    assert_eq!(count(&c), 1);
    assert_eq!(count(&b), 1);
}

#[test]
fn hop_report_i_przekazywanie_w_done() {
    let hq = kp(Role::Hq, 0);
    let mut a = node("A", 1, false);
    let mut b = node("B", 2, false);
    let mut c = node("C", 3, false);
    announce(&hq, &mut a, "x", false, T0);
    pump(&mut a, &mut b, T0 + 10, None);
    // B → C: Done B niesie raport A→B
    let (_, ab, _) = pump(&mut b, &mut c, T0 + 20, None);
    let done = ab.iter().find_map(|f| if let Some(Kind::Done(d)) = &f.kind { Some(d.clone()) } else { None }).unwrap();
    assert_eq!(done.hops.len(), 1);
    assert_eq!(done.hops[0].from_label, "A");
    assert_eq!(done.hops[0].to_label, "B");
    assert_eq!(done.hops[0].events, 1);
}

#[test]
fn stan_magazynu_nie_idzie_przez_mesh_ale_idzie_do_serwera() {
    let hq = kp(Role::Hq, 0);
    let wh = kp(Role::Warehouse, 1);
    let mut gw = node("Brama", 1, false);
    let mut other = node("Inny", 2, false);
    let mut server = node("Serwer", 9, true);
    server.set_demo(true);
    let g = grant(&hq, &mut gw, &wh, Role::Warehouse, 10, "Magazynier", T0);
    other.ingest(g.raw.clone(), Via::Sim, sz_core::Origin::Mesh, T0).unwrap();
    server.ingest(g.raw.clone(), Via::Http, sz_core::Origin::Gateway, T0).unwrap();
    gw.emit(&wh, Payload::StockSet(pb::StockSet { site_id: 10, product: 1, qty: 5 }), T0 + 5);
    pump(&mut gw, &mut other, T0 + 10, None);
    assert_eq!(count(&other), 1, "mesh nie niesie StockSet");
    // brama → serwer
    let mut cl = SyncClient::new();
    let mut rounds = 0;
    loop {
        let req = cl.build_request(&mut gw, T0 + 20);
        let (resp, _, _) = handle_sync(&mut server, req, T0 + 20);
        rounds += 1;
        if !cl.apply_response(&mut gw, resp, T0 + 20) {
            break;
        }
        assert!(rounds < 5);
    }
    assert_eq!(count(&server), 2);
}

#[test]
fn brama_dwie_rundy_idempotencja_i_zbieznosc_w_obie_strony() {
    let hq = kp(Role::Hq, 0);
    let fac = kp(Role::Facility, 1);
    let mut server = node("Serwer", 9, true);
    let mut gw = node("Brama", 1, false);
    // serwer ma zdarzenia sztabu; brama ma potrzebę placówki (po nadaniu od serwera)
    let g = grant(&hq, &mut server, &fac, Role::Facility, 1, "Szpital", T0);
    for i in 0..3 {
        announce(&hq, &mut server, &format!("s{i}"), false, T0 + 1 + i);
    }
    gw.ingest(g.raw, Via::Sim, sz_core::Origin::Mesh, T0).unwrap();
    need(&fac, &mut gw, pb::Product::Meds, T0 + 50);
    need(&fac, &mut gw, pb::Product::Water, T0 + 51);

    let mut cl = SyncClient::new();
    let mut rounds = 0;
    let mut all_hops = 0;
    loop {
        let req = cl.build_request(&mut gw, T0 + 100);
        let (resp, _acc, hops) = handle_sync(&mut server, req, T0 + 100);
        all_hops += hops.len();
        rounds += 1;
        if !cl.apply_response(&mut gw, resp, T0 + 100) {
            break;
        }
        assert!(rounds <= 3, "za dużo rund");
    }
    assert!(rounds <= 3);
    assert!(all_hops >= 1);
    assert_eq!(gw.store.have(), server.store.have());
    assert_eq!(count(&server), 6);

    // synchronizacja bez zmian: małe żądanie i odpowiedź, bez paczek i bez Have
    let req = cl.build_request(&mut gw, T0 + 200);
    assert!(req.batch.is_none() && req.have.is_none());
    let req_len = req.encoded_len();
    let (resp, acc, _) = handle_sync(&mut server, req, T0 + 200);
    assert!(acc.is_empty() && resp.batch.is_none() && resp.have.is_none() && !resp.more && !resp.need_have);
    assert!(req_len <= 60 && resp.encoded_len() <= 60, "{} {}", req_len, resp.encoded_len());
    assert!(!cl.apply_response(&mut gw, resp, T0 + 200));

    // powtórzone to samo żądanie niczego nie zmienia
    let mut gw2 = node("Brama2", 2, false);
    let mut cl2 = SyncClient::new();
    let req = cl2.build_request(&mut gw2, T0 + 300);
    let (r1, _, _) = handle_sync(&mut server, req.clone(), T0 + 300);
    let before = count(&server);
    let (r2, a2, _) = handle_sync(&mut server, req, T0 + 300);
    assert_eq!(count(&server), before);
    assert!(a2.is_empty());
    assert_eq!(r1.have_hash, r2.have_hash);
}

#[test]
fn restart_serwera_need_have() {
    let hq = kp(Role::Hq, 0);
    let mut server = node("Serwer", 9, false);
    let mut gw = node("Brama", 1, false);
    announce(&hq, &mut server, "a", false, T0);
    let mut cl = SyncClient::new();
    for _ in 0..4 {
        let req = cl.build_request(&mut gw, T0 + 10);
        let (resp, _, _) = handle_sync(&mut server, req, T0 + 10);
        if !cl.apply_response(&mut gw, resp, T0 + 10) {
            break;
        }
    }
    assert_eq!(count(&gw), 1);
    // „restart”: nowy węzeł serwera z tym samym stanem, ale bez pamięci rozmówców
    let mut server2 = node("Serwer", 9, false);
    let evs = server.store.missing_for(&Have::default(), T0 + 20, 0);
    for e in evs {
        server2.ingest(e, Via::Http, sz_core::Origin::Gateway, T0 + 20).unwrap();
    }
    announce(&hq, &mut gw, "po restarcie", false, T0 + 30); // brama zmieniła stan → wyśle have
    let mut rounds = 0;
    loop {
        let req = cl.build_request(&mut gw, T0 + 40);
        let (resp, _, _) = handle_sync(&mut server2, req, T0 + 40);
        rounds += 1;
        if !cl.apply_response(&mut gw, resp, T0 + 40) {
            break;
        }
        assert!(rounds <= 4);
    }
    assert_eq!(gw.store.have(), server2.store.have());
}

#[test]
fn unieważnienie_czyści_magazyn() {
    let hq = kp(Role::Hq, 0);
    let fac = kp(Role::Facility, 1);
    let mut n = node("A", 1, false);
    let mut m = node("M", 2, false);
    let g = grant(&hq, &mut m, &fac, Role::Facility, 1, "Szpital", T0);
    let e1 = need(&fac, &mut m, pb::Product::Water, T0 + 1);
    let e2 = need(&fac, &mut m, pb::Product::Food, T0 + 2);
    for v in [&g, &e1, &e2] {
        n.ingest(v.raw.clone(), Via::Sim, sz_core::Origin::Mesh, T0 + 5).unwrap();
    }
    assert_eq!(count(&n), 3);
    let rev = hq_revoke(&hq, &mut m, fac.author_id(), 1, T0 + 10);
    n.ingest(rev.raw, Via::Sim, sz_core::Origin::Mesh, T0 + 11).unwrap();
    assert_eq!(count(&n), 3); // grant + e1 + revoke; e2 usunięte
    assert_eq!(n.store.have().0[&fac.author_id()].to_pairs(), vec![(1, 1)]);
    assert!(n.ingest(e2.raw, Via::Sim, sz_core::Origin::Mesh, T0 + 12).is_err());
}

fn hq_revoke(hq: &Keypair, n: &mut Node, author: sz_core::AuthorId, last: u64, t: u64) -> Verified {
    n.emit(hq, Payload::KeyRevoked(pb::KeyRevoked { author: author.to_vec(), last_valid_seq: last }), t)
}

#[test]
fn emit_uzywa_ttl_wg_trybu_demo() {
    let drv = kp(Role::Driver, 1);
    let obs = || Payload::Obstruction(pb::ObstructionObs { edge_id: 1, kind: 1, passable: false, lat_e5: 0, lon_e5: 0 });
    let mut n = node("A", 1, false);
    assert_eq!(n.emit(&drv, obs(), T0).ttl_s, 7200);
    n.set_demo(true);
    assert_eq!(n.emit(&drv, obs(), T0 + 1).ttl_s, 600);
}

// ───────────────────────── prawdziwie podpisane zdarzenia: pomiar i wektory ─────────────────────────

/// Deterministyczny zestaw: stała fraza, stałe czasy. Zwraca zdarzenia kilku autorów (jako Verified).
pub fn signed_sample(n: usize) -> Vec<Verified> {
    let hq = kp(Role::Hq, 0);
    let fac = kp(Role::Facility, 1);
    let drv = kp(Role::Driver, 1);
    let mut nd = node("gen", 1, false);
    let mut out = vec![
        grant(&hq, &mut nd, &fac, Role::Facility, 1, "Szpital Praski", T0),
        grant(&hq, &mut nd, &drv, Role::Driver, 1, "K1 · Anna Nowak", T0 + 1),
    ];
    let mut i = 0u64;
    while out.len() < n {
        let t = T0 + 60_000 + i * 2_300;
        let v = match i % 6 {
            0 => nd.emit(&fac, Payload::Need(pb::NeedReported { site_id: 1, product: 1 + (i % 6) as i32, qty: 3 + (i % 4) as u32, lasts_min: 120 + i as u32, life_threat: false, rate_per_h: 0, note: if i % 4 == 0 { "Brak wody pitnej".into() } else { String::new() }, supersedes_seq: 0 }), t),
            1 => nd.emit(&fac, Payload::SiteStatus(pb::SiteStatusSet { site_id: 1, avail: 1 + (i % 4) as i32, lacking: vec![1, 3], note: "Brak miejsc".into(), free_places: None }), t),
            2 => nd.emit(&drv, Payload::Obstruction(pb::ObstructionObs { edge_id: 1200 + i as u32, kind: 1 + (i % 3) as i32, passable: false, lat_e5: 5_222_600 + i as i32 * 37, lon_e5: 2_100_300 - i as i32 * 21 }), t),
            3 => nd.emit(&hq, Payload::Order(pb::OrderSet { order_id: 1 + i as u32 / 6, version: 1, status: 1, need_author: fac.author_id().to_vec(), need_seq: 1 + i / 6, product: 1, qty: 4, from_site: 10, to_site: 1, deadline_s: 1_780_003_600, critical: false }), t),
            4 => nd.emit(&drv, Payload::ProposalAnswer(pb::ProposalAnswer { proposal_id: 1 + i as u32 / 6, accept: true }), t),
            _ => nd.emit(&drv, Payload::Beacon(pb::PositionBeacon { vehicle_id: 1, lat_e5: 5_223_180 + i as i32 * 11, lon_e5: 2_100_670 + i as i32 * 7, battery_pct: 90 - (i % 40) as u32 }), t),
        };
        out.push(v);
        i += 1;
    }
    out
}

fn raws(v: &[Verified]) -> Vec<pb::SignedEvent> {
    v.iter().map(|e| e.raw.clone()).collect()
}

#[test]
fn pomiar_prawdziwie_podpisanych() {
    for n in [1usize, 30, 120] {
        let evs = raws(&signed_sample(n));
        let r = encode_batch_with(&evs, Codec::Raw, 0).unwrap().data.len();
        let d = encode_batch_with(&evs, Codec::Deflate, 0).unwrap().data.len();
        let dd = encode_batch_with(&evs, Codec::DeflateDict, 1).unwrap().data.len();
        println!("POMIAR-PODPISANE {n}: RAW {r} B, DEFLATE {d} B, DEFLATE_DICT {dd} B");
        assert_eq!(decode_batch(&encode_batch(&evs, 1)).unwrap(), evs);
    }
}

#[test]
fn zdarzenia_z_wektora_przechodza_weryfikacje() {
    let hq = kp(Role::Hq, 0);
    let mut t = Trust::new(hq.public());
    for v in signed_sample(30) {
        let ver = t.verify(&v.raw, T0 + 120_000, sz_core::Origin::Mesh).unwrap();
        t.apply(&ver);
    }
}
