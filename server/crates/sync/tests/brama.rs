//! R2 po oddaniu: synchronizacja telefon ↔ serwer (`handle_sync`, `SyncClient`; spec 03 §5, 05 §2 i §7).

mod common;

use std::collections::BTreeSet;
use std::path::Path;

use common::*;
use prost::Message;
use sz_core::pb::{self, Codec, SignedEvent, SyncRequest};
use sz_core::{AuthorId, Origin, Payload, Reject, Role, Scope, Verified};
use sz_sync::{
    decode_batch, encode_batch, handle_sync, handle_sync_detailed, EventStore, MemStore, Node, SqliteStore,
    SyncClient, Via, MAX_BATCH_BYTES,
};

const SRV: u8 = 0x5;

fn server_node(kind: usize, cast: &Cast) -> Node {
    let store: Box<dyn EventStore> =
        if kind % 2 == 0 { Box::new(MemStore::new()) } else { Box::new(SqliteStore::open_in_memory().unwrap()) };
    Node::new(cast.trust(), store, [SRV; 8], "Serwer")
}

fn fill(node: &mut Node, evs: &[Verified]) {
    for v in evs {
        assert!(node.store.insert(v, Via::Local, v.hlc.wall_ms()).unwrap());
        node.trust.apply(v);
    }
}

fn mesh_keys(node: &Node) -> BTreeSet<(AuthorId, u64)> {
    let mut s = BTreeSet::new();
    node.store.replay(&mut |e| {
        if e.v.scope == Scope::Mesh {
            s.insert((e.v.author, e.v.seq));
        }
    });
    s
}

fn all_keys(node: &Node) -> BTreeSet<(AuthorId, u64)> {
    content(node.store.as_ref()).keys().copied().collect()
}

/// Zdarzenia zakresu serwer wystawione przez sztab i spedytora.
fn server_scope_events(cast: &mut Cast) -> Vec<Verified> {
    let mut out = Vec::new();
    let raw = cast.hq.sign(T0 + 10, 0, Payload::OfferIssued(pb::OfferIssued {
        offer_id: 1, order_id: 1, carrier_id: 1, vehicle_id: 1, from_site: 10, timeout_s: 120,
    }));
    out.push(cast.verify(&raw, T0));
    let raw = cast.dispatcher.sign(T0 + 11, 0, Payload::OfferAnswered(pb::OfferAnswered {
        offer_id: 1, answer: pb::OfferAnswer::Accept as i32,
    }));
    out.push(cast.verify(&raw, T0));
    let raw = cast.dispatcher.sign(T0 + 12, 0, Payload::VehicleAvail(pb::VehicleAvailability { vehicle_id: 2, available: false }));
    out.push(cast.verify(&raw, T0));
    out
}

fn response_events(o: &sz_sync::SyncOutcome) -> Vec<SignedEvent> {
    o.response.batch.as_ref().map(|b| decode_batch(b).unwrap()).unwrap_or_default()
}

// ───────────────────────── zbieżność w dwóch rundach ─────────────────────────

#[test]
fn zbieznosc_w_najwyzej_dwoch_rundach_w_obie_strony() {
    for seed in 0..12u64 {
        let mut cast = Cast::new();
        let mut rng = Rng::new(seed);
        let n = 5 + (seed as usize * 11) % 60;
        let mut srv_evs = cast.grants.clone();
        srv_evs.extend(cast.random_mesh_set(&mut rng, n));
        srv_evs.extend(server_scope_events(&mut cast));
        let phone_evs = cast.random_mesh_set(&mut rng, n);
        let mut server = server_node(seed as usize, &cast);
        fill(&mut server, &srv_evs);
        let mut phone = Node::new(cast.trust(), Box::new(MemStore::new()), [0x77; 8], "Telefon");
        fill(&mut phone, &phone_evs);

        let mut client = SyncClient::new();
        let run = gateway_sync(&mut phone, &mut client, &mut server, NOW, 2);
        assert!(run.finished, "ziarno {seed}: po 2 rundach klient chce kolejnej");
        let srv_mesh = mesh_keys(&server);
        assert_eq!(mesh_keys(&phone), srv_mesh, "ziarno {seed}: telefon ≠ serwer (zakres mesh)");
        let want: BTreeSet<_> = srv_evs.iter().chain(&phone_evs).filter(|v| v.scope == Scope::Mesh).map(|v| (v.author, v.seq)).collect();
        assert_eq!(srv_mesh, want, "ziarno {seed}");
        assert!(run.outcomes.iter().all(|o| o.rejects.is_empty() && o.response.rejected == 0));

        // kolejna synchronizacja bez zmian: jedna runda, nic nie płynie, serwer nie dołącza `have`
        let again = gateway_sync(&mut phone, &mut client, &mut server, NOW + 1, 3);
        assert!(again.finished && again.rounds == 1, "ziarno {seed}: rundy {}", again.rounds);
        let req = &again.requests[0];
        assert!(req.have.is_none(), "ziarno {seed}: stan klienta bez zmian, a wysłał have");
        assert!(req.batch.is_none());
        let resp = &again.outcomes[0].response;
        assert!(resp.have.is_none(), "ziarno {seed}: known_peer_hash aktualny, a serwer dołączył have");
        assert!(resp.batch.is_none() && !resp.more && !resp.need_have);
        println!(
            "POMIAR synchronizacja bez zmian: żądanie {} B, odpowiedź {} B",
            req.encoded_len(),
            resp.encoded_len()
        );
    }
}

#[test]
fn duzy_zbior_liczba_rund_i_paczki_do_16_kb() {
    let mut cast = Cast::new();
    let mut rng = Rng::new(9);
    let mut srv_evs = cast.grants.clone();
    srv_evs.extend(cast.random_mesh_set(&mut rng, 500));
    let phone_evs = cast.random_mesh_set(&mut rng, 300);
    let mut server = server_node(1, &cast);
    fill(&mut server, &srv_evs);
    let mut phone = Node::new(cast.trust(), Box::new(MemStore::new()), [0x77; 8], "Telefon");
    fill(&mut phone, &phone_evs);
    let mut client = SyncClient::new();
    let run = gateway_sync(&mut phone, &mut client, &mut server, NOW, 30);
    assert!(run.finished, "brak zbieżności w 30 rundach");
    assert_eq!(mesh_keys(&phone), mesh_keys(&server));
    for (i, (req, o)) in run.requests.iter().zip(&run.outcomes).enumerate() {
        if let Some(b) = &req.batch {
            assert!(b.data.len() <= MAX_BATCH_BYTES, "runda {i}: żądanie {} B", b.data.len());
        }
        if let Some(b) = &o.response.batch {
            assert!(b.data.len() <= MAX_BATCH_BYTES, "runda {i}: odpowiedź {} B", b.data.len());
        }
    }
    let up: usize = run.requests.iter().map(|r| r.encoded_len()).sum();
    let down: usize = run.outcomes.iter().map(|o| o.response.encoded_len()).sum();
    println!(
        "POMIAR brama: serwer 507 zdarzeń, telefon 300 zdarzeń → {} rund, w górę {up} B, w dół {down} B",
        run.rounds
    );
}

// ───────────────────────── idempotencja żądania ─────────────────────────

#[test]
fn powtorzenie_zadania_niczego_nie_zmienia() {
    let mut cast = Cast::new();
    let mut rng = Rng::new(21);
    let mut server = server_node(1, &cast);
    fill(&mut server, &cast.grants.clone());
    let mut phone = Node::new(cast.trust(), Box::new(MemStore::new()), [0x77; 8], "Telefon");
    fill(&mut phone, &cast.grants.clone());
    let mut client = SyncClient::new();
    gateway_sync(&mut phone, &mut client, &mut server, NOW, 4);
    for v in cast.random_mesh_set(&mut rng, 25) {
        fill(&mut phone, &[v]);
    }
    let req = client.build_request(&mut phone, NOW + 1);
    assert!(req.batch.is_some(), "klient zna stan serwera, więc wysyła brakujące od razu");
    let first = handle_sync_detailed(&mut server, req.clone(), NOW + 1);
    assert_eq!(first.accepted.len(), 25);
    let before = content(server.store.as_ref());
    let have_before = server.store.have();
    for k in 0..3 {
        let o = handle_sync_detailed(&mut server, req.clone(), NOW + 2 + k);
        assert!(o.accepted.is_empty(), "powtórzenie {k}: przyjęto ponownie {}", o.accepted.len());
        assert!(o.rejects.is_empty() && o.response.rejected == 0);
        let (r, acc, _) = handle_sync(&mut server, req.clone(), NOW + 2 + k);
        assert!(acc.is_empty() && r.rejected == 0);
    }
    assert_eq!(content(server.store.as_ref()), before);
    assert_eq!(server.store.have(), have_before);
}

// ───────────────────────── restart serwera, need_have ─────────────────────────

fn open_server(path: &Path, cast: &Cast) -> Node {
    let store = SqliteStore::open(path).unwrap();
    let mut trust = cast.bare_trust();
    store.replay(&mut |e| trust.apply(&e.v));
    Node::new(trust, Box::new(store), [SRV; 8], "Serwer")
}

fn restart_case(forget_peers: bool) {
    let mut cast = Cast::new();
    let mut rng = Rng::new(if forget_peers { 31 } else { 32 });
    let dir = temp_dir(if forget_peers { "restart-bez-pamieci" } else { "restart" });
    let path = dir.join("srv.db");
    let mut phone = Node::new(cast.trust(), Box::new(MemStore::new()), [0x77; 8], "Telefon");
    fill(&mut phone, &cast.random_mesh_set(&mut rng, 20));
    let mut client = SyncClient::new();
    {
        let mut server = open_server(&path, &cast);
        fill(&mut server, &cast.grants.clone());
        let r = gateway_sync(&mut phone, &mut client, &mut server, NOW, 2);
        assert!(r.finished);
    }
    if forget_peers {
        let c = rusqlite::Connection::open(&path).unwrap();
        c.execute("DELETE FROM meta", []).unwrap();
    }
    // „restart serwera”: nowy węzeł na tym samym pliku; w międzyczasie serwer dostał nowe zdarzenia
    let mut server = open_server(&path, &cast);
    let new_srv = cast.random_mesh_set(&mut rng, 5);
    for v in &new_srv {
        server.ingest(v.raw.clone(), Via::Http, Origin::Gateway, NOW).unwrap();
    }
    let r = gateway_sync(&mut phone, &mut client, &mut server, NOW + 10, 2);
    let first = &r.outcomes[0].response;
    if forget_peers {
        assert!(r.requests[0].have.is_none(), "stan telefonu bez zmian: pierwsze żądanie bez have");
        assert!(first.need_have, "serwer nie zna stanu klienta: musi poprosić o have");
        assert!(first.batch.is_none(), "bez stanu klienta serwer nie może wybrać brakujących");
        assert!(r.requests.get(1).is_some_and(|q| q.have.is_some()), "po need_have klient dołącza have");
    }
    assert!(r.finished, "po restarcie brak zbieżności w 2 rundach");
    assert_eq!(mesh_keys(&phone), mesh_keys(&server));
    for v in &new_srv {
        assert!(mesh_keys(&phone).contains(&(v.author, v.seq)));
    }
    drop(server);
    let _ = std::fs::remove_dir_all(&dir);
}

#[test]
fn restart_serwera_na_tym_samym_sqlite_zbieznosc() {
    restart_case(false);
}

#[test]
fn need_have_gdy_serwer_nie_pamieta_klienta() {
    restart_case(true);
}

#[test]
fn need_have_dla_nieznanego_skrotu_bez_have() {
    let cast = Cast::new();
    let mut server = server_node(0, &cast);
    fill(&mut server, &cast.grants.clone());
    let req = SyncRequest {
        hello: Some(pb::Hello { proto: 1, device: vec![9; 8], label: "X".into(), have_hash: vec![1; 8], dict: 1, ..Default::default() }),
        ..Default::default()
    };
    let o = handle_sync_detailed(&mut server, req, NOW);
    assert!(o.response.need_have);
    assert!(o.response.batch.is_none());
    assert!(o.response.have.is_some(), "known_peer_hash pusty → serwer dołącza swoje have");
}

// ───────────────────────── zakresy: bezpośredni i serwer ─────────────────────────

#[test]
fn zakres_bezposredni_idzie_do_serwera_i_nie_wraca_do_innych() {
    let cast = Cast::new();
    let mut server = server_node(1, &cast);
    fill(&mut server, &cast.grants.clone());
    let mut w = Node::new(cast.trust(), Box::new(SqliteStore::open_in_memory().unwrap()), [0x30; 8], "Magazyn W1");
    fill(&mut w, &cast.grants.clone());
    let stock = w.emit(&keypair(Role::Warehouse, WAREHOUSE_SITE), Payload::StockSet(pb::StockSet {
        site_id: WAREHOUSE_SITE, product: pb::Product::Water as i32, qty: 120,
    }), NOW);
    assert_eq!(stock.scope, Scope::Direct);
    let key = (stock.author, stock.seq);

    let mut cw = SyncClient::new();
    let r = gateway_sync(&mut w, &mut cw, &mut server, NOW, 3);
    assert!(r.finished && r.rounds <= 2);
    let mut via = None;
    server.store.replay(&mut |e| if (e.v.author, e.v.seq) == key { via = Some(e.via) });
    assert_eq!(via, Some(Via::Http), "stan magazynu dotarł do serwera");

    // inny telefon synchronizuje się z serwerem: stan magazynu nie wraca
    let mut p = Node::new(cast.trust(), Box::new(MemStore::new()), [0x40; 8], "Kierowca");
    let mut cp = SyncClient::new();
    let r = gateway_sync(&mut p, &mut cp, &mut server, NOW + 1, 3);
    assert!(r.finished);
    for o in &r.outcomes {
        assert!(response_events(o).iter().all(|e| scope_of_raw(e) == Scope::Mesh), "w odpowiedzi tylko mesh");
    }
    assert!(!all_keys(&p).contains(&key), "stan magazynu trafił na cudzy telefon przez serwer");

    // i przez mesh: magazynier spotyka kierowcę
    let run = session(&mut w, &mut p, Via::Nearby, NOW + 2);
    assert!(!all_keys(&p).contains(&key), "stan magazynu trafił na cudzy telefon przez mesh");
    assert!(run.rejected[1].is_empty());
}

#[test]
fn zakres_serwer_nigdy_w_odpowiedzi() {
    let mut cast = Cast::new();
    let mut rng = Rng::new(44);
    let mut server = server_node(1, &cast);
    fill(&mut server, &cast.grants.clone());
    let srv_scope = server_scope_events(&mut cast);
    fill(&mut server, &srv_scope);
    fill(&mut server, &cast.random_mesh_set(&mut rng, 30));
    // serwer wystawia też własne zdarzenia zakresu serwer przez emit
    server.emit(&keypair(Role::Hq, 0), Payload::OfferIssued(pb::OfferIssued { offer_id: 2, order_id: 2, carrier_id: 1, vehicle_id: 3, from_site: 10, timeout_s: 60 }), NOW);
    for (i, max_bytes) in [0u32, 500].into_iter().enumerate() {
        let mut p = Node::new(cast.bare_trust(), Box::new(MemStore::new()), [0x40 + i as u8; 8], "Telefon");
        let mut c = SyncClient::new();
        c.max_bytes = max_bytes;
        let r = gateway_sync(&mut p, &mut c, &mut server, NOW, 40);
        assert!(r.finished);
        for o in &r.outcomes {
            for e in response_events(o) {
                assert_eq!(scope_of_raw(&e), Scope::Mesh, "zdarzenie zakresu {:?} w odpowiedzi", scope_of_raw(&e));
            }
        }
        let mut leaked = 0;
        p.store.replay(&mut |e| if e.v.scope != Scope::Mesh { leaked += 1 });
        assert_eq!(leaked, 0);
        assert_eq!(mesh_keys(&p), mesh_keys(&server));
    }
}

// ───────────────────────── odrzucenia ─────────────────────────

#[test]
fn przyczyny_odrzucen_w_sync_outcome() {
    let mut cast = Cast::new();
    let mut server = server_node(1, &cast);
    fill(&mut server, &cast.grants.clone());
    let mut rng = Rng::new(55);
    let good = cast.random_mesh(&mut rng, NOW - 1_000);
    // zły podpis
    let mut bad_sig = cast.random_mesh(&mut rng, NOW - 1_000).raw;
    bad_sig.sig[3] ^= 0x01;
    // nieznany autor (klucz bez nadania)
    let mut stranger = Actor::new(Role::Driver, 999);
    let unknown = stranger.sign(NOW - 1_000, 0, Payload::Chat(pb::ChatMessage { to: vec![], text: "kto to?".into() }));
    // brak uprawnień: placówka wystawia zlecenie
    let unauthorized = cast.facilities[0].sign(NOW - 1_000, 0, Payload::Order(pb::OrderSet { order_id: 1, ..Default::default() }));
    // zły zakres: zdarzenie zakresu serwer od bramy
    let wrong_scope = cast.hq.sign(NOW - 1_000, 0, Payload::OfferIssued(pb::OfferIssued { offer_id: 9, ..Default::default() }));
    // wygasłe
    let expired = cast.drivers[0].sign(NOW - 3_600_000, 600, Payload::Beacon(pb::PositionBeacon { vehicle_id: 1, ..Default::default() }));
    // uszkodzone
    let malformed = SignedEvent { body: vec![0xFF, 0xFF, 0xFF], sig: vec![0; 64] };
    let batch = encode_batch(
        &[bad_sig, good.raw.clone(), unknown, unauthorized, wrong_scope, expired, malformed],
        1,
    );
    let req = SyncRequest {
        hello: Some(pb::Hello { proto: 1, device: vec![0x66; 8], label: "Brama".into(), dict: 1, ..Default::default() }),
        batch: Some(batch),
        ..Default::default()
    };
    let o = handle_sync_detailed(&mut server, req, NOW);
    assert_eq!(o.accepted.iter().map(|v| (v.author, v.seq)).collect::<Vec<_>>(), vec![(good.author, good.seq)]);
    let mut got = o.rejects.clone();
    got.sort_by_key(|r| r.code());
    let mut want = vec![
        Reject::BadSignature,
        Reject::UnknownAuthor,
        Reject::Unauthorized,
        Reject::WrongScope,
        Reject::Expired,
        Reject::Malformed,
    ];
    want.sort_by_key(|r| r.code());
    assert_eq!(got, want);
    assert_eq!(o.response.rejected, 6);
    let hop = o.hops.iter().find(|h| h.from_device == vec![0x66; 8]).expect("raport przeskoku brama → serwer");
    assert_eq!((hop.events, hop.rejected), (1, 6));
}

#[test]
fn nieczytelna_paczka_jedno_malformed_bez_paniki() {
    let cast = Cast::new();
    let mut server = server_node(0, &cast);
    let mut rng = Rng::new(56);
    for codec in [Codec::Raw, Codec::Deflate, Codec::DeflateDict] {
        for _ in 0..20 {
            let req = SyncRequest {
                hello: Some(pb::Hello { device: vec![1; 8], ..Default::default() }),
                batch: Some(pb::Batch { data: rng.bytes_upto(500), codec: codec as i32, dict: rng.below(3) as u32 }),
                ..Default::default()
            };
            let before = rows(server.store.as_ref());
            let o = handle_sync_detailed(&mut server, req, NOW);
            assert!(o.accepted.is_empty());
            assert_eq!(rows(server.store.as_ref()), before);
            assert!(o.rejects.iter().all(|r| *r == Reject::Malformed || *r == Reject::UnknownAuthor));
        }
    }
}

// ───────────────────────── złośliwe wejście: rozmiar ─────────────────────────

#[test]
fn bomba_dekompresyjna_w_zadaniu_odrzucona_szybko() {
    let small = deflate_bomb(3);
    assert_eq!(sz_sync::compress::inflate_raw(&small, None).unwrap().len(), 3 << 20, "konstrukcja bomby");
    let bomb = deflate_bomb(400); // 400 MB po rozpakowaniu
    println!("bomba: {} B → 400 MB", bomb.len());
    assert!(bomb.len() < 1 << 20, "mieści się w limicie 1 MB ciała /v1/sync");
    let t = std::time::Instant::now();
    assert!(sz_sync::compress::inflate_raw(&bomb, None).is_err());
    let cast = Cast::new();
    let mut server = server_node(1, &cast);
    let req = SyncRequest {
        hello: Some(pb::Hello { device: vec![1; 8], ..Default::default() }),
        batch: Some(pb::Batch { data: bomb.clone(), codec: Codec::Deflate as i32, dict: 0 }),
        ..Default::default()
    };
    let o = handle_sync_detailed(&mut server, req, NOW);
    assert_eq!(o.rejects, vec![Reject::Malformed]);
    let dt = t.elapsed();
    println!("POMIAR bomba 400 MB: odrzucona w {dt:?}");
    assert!(dt.as_secs_f64() < 5.0, "{dt:?}");

    // ta sama bomba w ramce mesh
    let mut node = server_node(0, &cast);
    let mut s = sz_sync::Session::default();
    let out = s.on_frame(
        &mut node,
        sz_sync::Frame { kind: Some(pb::frame::Kind::Batch(pb::Batch { data: bomb, codec: Codec::Deflate as i32, dict: 0 })) },
        Via::Nearby,
        NOW,
    );
    assert_eq!(out.rejected, vec![Reject::Malformed]);
}

#[test]
fn have_z_ogromna_liczba_par_w_zadaniu_nie_blokuje_serwera() {
    // SyncRequest.have od niezaufanego klienta: 150 tys. rozłącznych par w kolejności malejącej
    // (ok. 0,9 MB, w limicie 1 MB). Serwer to jeden aktor (spec 05 §1): nie może utknąć na sekundy.
    let n = 150_000u64;
    let mut ranges = Vec::with_capacity(2 * n as usize);
    for i in (0..n).rev() {
        ranges.push(2 * i + 1);
        ranges.push(2 * i + 1);
    }
    let req = SyncRequest {
        hello: Some(pb::Hello { device: vec![1; 8], ..Default::default() }),
        have: Some(pb::Have { authors: vec![pb::AuthorRanges { author: vec![1; 8], ranges }] }),
        ..Default::default()
    };
    let size = req.encoded_len();
    assert!(size <= 1 << 20, "{size} B");
    let cast = Cast::new();
    let mut server = server_node(0, &cast);
    fill(&mut server, &cast.grants.clone());
    let t = std::time::Instant::now();
    let _ = handle_sync_detailed(&mut server, req, NOW);
    let dt = t.elapsed();
    println!("POMIAR handle_sync z Have {size} B (150 tys. par malejąco): {dt:?}");
    assert!(dt.as_secs_f64() < 1.0, "jedno żądanie zajęło aktor serwera na {dt:?}");
}

// ───────────────────────── pętla rund ─────────────────────────

#[test]
fn maly_max_bytes_klienta_nie_daje_nieskonczonej_petli_rund() {
    let cast = Cast::new();
    let mut server = server_node(0, &cast);
    fill(&mut server, &cast.grants.clone()); // każde nadanie ma ok. 150 B
    let mut phone = Node::new(cast.bare_trust(), Box::new(MemStore::new()), [0x77; 8], "Telefon");
    let mut client = SyncClient::new();
    client.max_bytes = 50;
    let run = gateway_sync(&mut phone, &mut client, &mut server, NOW, 25);
    let last = &run.outcomes.last().unwrap().response;
    assert!(
        run.finished,
        "po {} rundach klient wciąż chce następnej (more = {}, batch = {:?}) — nieskończona pętla",
        run.rounds,
        last.more,
        last.batch.as_ref().map(|b| b.data.len())
    );
}

#[test]
fn max_bytes_klienta_respektowany_w_odpowiedzi() {
    let mut cast = Cast::new();
    let mut rng = Rng::new(66);
    let mut server = server_node(1, &cast);
    fill(&mut server, &cast.grants.clone());
    fill(&mut server, &cast.random_mesh_set(&mut rng, 60));
    let mut phone = Node::new(cast.bare_trust(), Box::new(MemStore::new()), [0x77; 8], "Telefon");
    let limit = 1_000u32;
    let mut client = SyncClient::new();
    client.max_bytes = limit;
    let run = gateway_sync(&mut phone, &mut client, &mut server, NOW, 60);
    assert!(run.finished);
    for o in &run.outcomes {
        let evs = response_events(o);
        assert!(list_len(&evs) <= limit as usize, "odpowiedź {} B przed kompresją > max_bytes {limit}", list_len(&evs));
    }
    assert_eq!(mesh_keys(&phone), mesh_keys(&server));
    // kolejność: pierwsza odpowiedź zaczyna się od zdarzeń klasy 0 (nadania)
    let first = response_events(&run.outcomes[0]);
    assert!(first.iter().all(|e| kind_num(e) == 10), "najpierw nadania kluczy");
}
