//! R2 po oddaniu: sesja telefon ↔ telefon (spec 03 §5, spec 10 §2).

mod common;

use std::collections::BTreeSet;

use common::*;
use prost::Message;
use sz_core::pb::{self, frame::Kind};
use sz_core::{AuthorId, Origin, Payload, Reject, Verified};
use sz_sync::{decode_batch, EventStore, Frame, MemStore, Node, Session, SqliteStore, SyncClient, Via, MAX_BATCH_BYTES};

fn store(i: usize) -> Box<dyn EventStore> {
    if i % 2 == 0 {
        Box::new(MemStore::new())
    } else {
        Box::new(SqliteStore::open_in_memory().unwrap())
    }
}

/// Wszechświat: nadania + losowe zdarzenia mesh wielu autorów i typów.
fn universe(seed: u64, n: usize) -> (Cast, Vec<Verified>) {
    let mut cast = Cast::new();
    let mut rng = Rng::new(seed);
    let mut all = cast.grants.clone();
    all.extend(cast.random_mesh_set(&mut rng, n));
    (cast, all)
}

/// Rozłączny podział na dwa węzły (każde zdarzenie w dokładnie jednym).
fn split(seed: u64, all: &[Verified]) -> (Vec<Verified>, Vec<Verified>) {
    let mut rng = Rng::new(seed ^ 0xABCD);
    let (mut a, mut b) = (Vec::new(), Vec::new());
    for v in all {
        if rng.chance(50) {
            a.push(v.clone())
        } else {
            b.push(v.clone())
        }
    }
    (a, b)
}

fn node_with(label: &str, dev: u8, trust: sz_core::Trust, kind: usize, evs: &[Verified]) -> Node {
    // Zdarzenia są już zweryfikowane przez `Cast::master`: zapis wprost do magazynu (szybciej niż
    // ponowna weryfikacja Ed25519 w trybie debug), nadania i unieważnienia nanosimy na zaufanie.
    let mut n = Node::new(trust, store(kind), [dev; 8], label);
    for v in evs {
        assert!(n.store.insert(v, Via::Local, v.hlc.wall_ms()).unwrap());
        n.trust.apply(v);
    }
    n
}

fn universe_keys(all: &[Verified]) -> BTreeSet<(AuthorId, u64)> {
    all.iter().map(|v| (v.author, v.seq)).collect()
}

fn assert_converged(a: &Node, b: &Node, all: &[Verified], ctx: &str) {
    assert_eq!(a.store.have(), b.store.have(), "{ctx}: różne Have");
    let ca = content(a.store.as_ref());
    let cb = content(b.store.as_ref());
    assert_eq!(ca, cb, "{ctx}: różne zbiory zdarzeń");
    assert_eq!(ca.keys().copied().collect::<BTreeSet<_>>(), universe_keys(all), "{ctx}: zbiór ≠ suma zbiorów");
    for v in all {
        assert_eq!(ca[&(v.author, v.seq)], (v.raw.body.clone(), v.raw.sig.clone()), "{ctx}: bajty zdarzenia zmienione");
    }
}

// ───────────────────────── zbieżność ─────────────────────────

#[test]
fn zbieznosc_rozlaczne_zbiory_po_jednej_sesji() {
    for seed in 0..20u64 {
        let n = 10 + (seed as usize * 7) % 140;
        let (cast, all) = universe(seed, n);
        let (sa, sb) = split(seed, &all);
        let mut a = node_with("A", 1, cast.trust(), seed as usize, &sa);
        let mut b = node_with("B", 2, cast.trust(), seed as usize + 1, &sb);
        let run = session(&mut a, &mut b, Via::Sim, NOW);
        assert_eq!(run.done, [true, true], "ziarno {seed}: sesja nie zakończyła się dwoma Done");
        assert!(run.rejected.iter().all(|r| r.is_empty()), "ziarno {seed}: odrzucenia {:?}", run.rejected);
        assert_converged(&a, &b, &all, &format!("ziarno {seed}, n {n}"));
        // każde zdarzenie przyjęte dokładnie raz, przez stronę, która go nie miała
        let got_a: BTreeSet<_> = run.accepted[0].iter().copied().collect();
        let got_b: BTreeSet<_> = run.accepted[1].iter().copied().collect();
        assert_eq!(got_a.len(), run.accepted[0].len());
        assert_eq!(got_a, universe_keys(&sb));
        assert_eq!(got_b, universe_keys(&sa));
    }
}

// ───────────────────────── zerwanie sesji ─────────────────────────

fn cut_case(seed: u64, n: usize) -> [usize; 2] {
    let (cast, all) = universe(seed, n);
    let (sa, sb) = split(seed, &all);
    let mk = |k: usize| {
        (
            node_with("A", 1, cast.trust(), k, &sa),
            node_with("B", 2, cast.trust(), k + 1, &sb),
        )
    };
    let (mut a, mut b) = mk(0);
    let full = session(&mut a, &mut b, Via::Sim, NOW);
    let total = full.log.len();
    assert!(total >= 4);
    let batches = [0, 1].map(|side| full.log.iter().filter(|s| s.from == side && s.kind == "Batch").count());
    for k in 0..total {
        let (mut a, mut b) = mk(k);
        let ha = Session::start(&a);
        let hb = Session::start(&b);
        let first = session_with(&mut a, &mut b, ha, hb, Via::Sim, NOW, Some(k));
        assert!(first.lost > 0 || k == total, "zerwanie po {k} z {total}");
        // To, co doszło, jest ważne: w magazynach wyłącznie zdarzenia z wszechświata, nienaruszone.
        let u = universe_keys(&all);
        for (side, node) in [(0, &a), (1, &b)] {
            let c = content(node.store.as_ref());
            assert!(c.keys().all(|k| u.contains(k)), "ziarno {seed}, cięcie {k}, strona {side}");
        }
        let second = session(&mut a, &mut b, Via::Sim, NOW + 1);
        assert_eq!(second.done, [true, true], "ziarno {seed}, cięcie po {k}: druga sesja nie skończyła się");
        assert_converged(&a, &b, &all, &format!("ziarno {seed}, cięcie po ramce {k}/{total}"));
        // nic zdublowanego: każde zdarzenie przyjęte co najwyżej raz w obu sesjach razem
        for side in 0..2 {
            let mut seen = BTreeSet::new();
            for key in first.accepted[side].iter().chain(second.accepted[side].iter()) {
                assert!(seen.insert(*key), "ziarno {seed}, cięcie {k}: {key:?} przyjęte dwa razy");
            }
            let want = if side == 0 { universe_keys(&sb) } else { universe_keys(&sa) };
            assert_eq!(seen, want, "ziarno {seed}, cięcie {k}, strona {side}");
        }
        assert_eq!(rows(a.store.as_ref()), all.len());
        assert_eq!(rows(b.store.as_ref()), all.len());
    }
    batches
}

#[test]
fn zerwanie_po_kazdej_ramce_male_zbiory() {
    for seed in 0..4u64 {
        let _ = cut_case(seed, 20 + seed as usize * 15);
    }
}

#[test]
fn zerwanie_po_kazdej_ramce_kilka_paczek_w_kazda_strone() {
    // ok. 220 zdarzeń na stronę: więcej niż jedna paczka 16 KB w każdą stronę
    let batches = cut_case(77, 440);
    assert!(batches[0] >= 2 && batches[1] >= 2, "paczki w każdą stronę: {batches:?}");
}

// ───────────────────────── krótki kontakt ─────────────────────────

fn short_contact(preloaded: bool) {
    let (mut cast, mut all) = universe(31, 80);
    let rev = cast.hq.sign(T0 + 250_000, 0, Payload::KeyRevoked(pb::KeyRevoked {
        author: cast.dispatcher.id().to_vec(),
        last_valid_seq: 100,
    }));
    all.push(cast.verify(&rev, T0));
    let a_trust = cast.trust();
    let mut a = node_with("A", 1, a_trust, 0, &all);
    // B: świeży telefon (zna tylko sztab) albo telefon po aktywacji (ma nadania i unieważnienie)
    let b_has: Vec<Verified> = if preloaded {
        all.iter().filter(|v| matches!(v.payload, Payload::KeyGrant(_) | Payload::KeyRevoked(_))).cloned().collect()
    } else {
        Vec::new()
    };
    let mut b = node_with("B", 2, if preloaded { cast.trust() } else { cast.bare_trust() }, 1, &b_has);
    let mut want: Vec<&Verified> = all.iter().filter(|v| !b_has.iter().any(|h| h.author == v.author && h.seq == v.seq)).collect();
    want.sort_by_key(|v| spec_order_key(v));
    let top2: Vec<_> = want[..2].iter().map(|v| v.raw.clone()).collect();
    let limit = list_len(&top2);
    let ha = Session::start(&a);
    let hb = Session::start_for(&b, None, limit as u32);
    let run = session_with(&mut a, &mut b, ha, hb, Via::Nearby, NOW, None);
    assert_eq!(run.done, [true, true]);
    assert_eq!(run.accepted[1], keys(&top2), "przy max_bytes = {limit} B mają dotrzeć dwa zdarzenia o najwyższym priorytecie");
    let batch_bytes: usize = run.log.iter().filter(|s| s.from == 0 && s.kind == "Batch").map(|s| s.bytes).sum();
    assert!(batch_bytes > 0);
}

#[test]
fn krotki_kontakt_swiezy_telefon_dostaje_dwa_najwazniejsze() {
    short_contact(false);
}

#[test]
fn krotki_kontakt_telefon_po_aktywacji_dostaje_dwa_najwazniejsze() {
    short_contact(true);
}

// ───────────────────────── nieważny podpis ─────────────────────────

#[test]
fn zly_podpis_w_paczce_odrzucony_reszta_przyjeta_i_nie_idzie_dalej() {
    let (cast, all) = universe(41, 40);
    // A: węzeł złośliwy/uszkodzony, ma w magazynie zdarzenie z zepsutym podpisem
    let mut a = node_with("A", 1, cast.trust(), 0, &all);
    let mut rng = Rng::new(41);
    let mut fake = fresh_event(&mut rng);
    fake.raw.sig[10] ^= 0x40;
    assert!(a.store.insert(&fake, Via::Nearby, T0).unwrap());
    let fake_key = (fake.author, fake.seq);

    let mut b = node_with("B", 2, cast.trust(), 1, &[]);
    let run = session(&mut a, &mut b, Via::Nearby, NOW);
    assert_eq!(run.rejected[1], vec![Reject::BadSignature], "odrzucone z przyczyną");
    let cb = content(b.store.as_ref());
    assert!(!cb.contains_key(&fake_key));
    assert_eq!(cb.keys().copied().collect::<BTreeSet<_>>(), universe_keys(&all), "pozostałe przyjęte");
    let hop_rejected: u32 = run.hops[1].iter().map(|h| h.rejected).sum();
    assert_eq!(hop_rejected, 1, "raport przeskoku liczy odrzucenie");

    // B przekazuje dalej do C: fałszywki nie ma w żadnej paczce
    let mut c = node_with("C", 3, cast.trust(), 0, &[]);
    let run2 = session(&mut b, &mut c, Via::Nearby, NOW + 1);
    for s in run2.log.iter().filter(|s| s.from == 0) {
        if let Some(Kind::Batch(bt)) = &s.frame.kind {
            for e in decode_batch(bt).unwrap() {
                assert_ne!(key_of(&e), fake_key, "odrzucone zdarzenie poszło dalej");
            }
        }
    }
    assert!(!content(c.store.as_ref()).contains_key(&fake_key));
    assert!(run2.rejected[1].is_empty());
    // także do serwera przez bramę
    let mut server = node_with("Serwer", 9, cast.trust(), 1, &[]);
    let mut client = SyncClient::new();
    let sr = gateway_sync(&mut b, &mut client, &mut server, NOW + 2, 6);
    assert!(sr.finished);
    assert!(!content(server.store.as_ref()).contains_key(&fake_key));
    assert!(sr.outcomes.iter().all(|o| o.rejects.is_empty()));
}

#[test]
fn zepsute_cialo_w_paczce_odrzucone_reszta_przyjeta() {
    let (cast, all) = universe(42, 20);
    let mut a = node_with("A", 1, cast.trust(), 0, &all);
    let mut rng = Rng::new(42);
    let mut fake = fresh_event(&mut rng);
    let last = fake.raw.body.len() - 1;
    fake.raw.body[last] ^= 0x01; // bajt ładunku: podpis przestaje pasować
    a.store.insert(&fake, Via::Nearby, T0).unwrap();
    let mut b = node_with("B", 2, cast.trust(), 1, &[]);
    let run = session(&mut a, &mut b, Via::Nearby, NOW);
    assert_eq!(run.rejected[1].len(), 1);
    assert!(matches!(run.rejected[1][0], Reject::BadSignature | Reject::Malformed));
    assert_eq!(content(b.store.as_ref()).len(), all.len());
}

// ───────────────────────── łańcuch A–B–C ─────────────────────────

#[test]
fn lancuch_a_b_c_zdarzenie_dociera_a_raporty_przeskokow_ida_dalej() {
    let cast = Cast::new();
    // A: telefon placówki po aktywacji (ma nadania); B, C: świeże telefony (znają tylko sztab)
    let mut a = node_with("Placówka", 0xA, cast.bare_trust(), 0, &cast.grants.clone());
    let fac = keypair(sz_core::Role::Facility, 1);
    let need = a.emit(&fac, Payload::Need(pb::NeedReported {
        site_id: 1, product: pb::Product::Meds as i32, qty: 2, lasts_min: 60, life_threat: true,
        rate_per_h: 0, note: "Brak insuliny".into(), supersedes_seq: 0,
    }), T0);
    let key = (need.author, need.seq);
    let mut b = mem_node("Mieszkaniec", 0xB, cast.bare_trust());
    let mut c = sqlite_mem_node("Kierowca", 0xC, cast.bare_trust());

    let ab = session(&mut a, &mut b, Via::Nearby, NOW);
    assert!(ab.rejected[1].is_empty(), "{:?}", ab.rejected[1]);
    assert!(content(b.store.as_ref()).contains_key(&key));
    assert!(!content(c.store.as_ref()).contains_key(&key));

    let bc = session(&mut b, &mut c, Via::Nearby, NOW + 1_000);
    assert!(bc.rejected[1].is_empty(), "{:?}", bc.rejected[1]);
    assert!(content(c.store.as_ref()).contains_key(&key), "zdarzenie z A dotarło do C przez B");
    assert_converged(&a, &c, &{
        let mut v = cast.grants.clone();
        v.push(need.clone());
        v
    }, "A i C");

    // raport przeskoku A→B przyszedł do C w `Done` od B
    let dev = |d: u8| vec![d; 8];
    let done_hops: Vec<&pb::HopReport> = bc
        .log
        .iter()
        .filter(|s| s.from == 0)
        .filter_map(|s| match &s.frame.kind {
            Some(Kind::Done(d)) => Some(d.hops.iter()),
            _ => None,
        })
        .flatten()
        .collect();
    assert!(
        done_hops.iter().any(|h| h.from_device == dev(0xA) && h.to_device == dev(0xB) && h.events >= 1),
        "Done od B nie niesie raportu A→B: {done_hops:?}"
    );
    assert!(bc.hops[1].iter().any(|h| h.from_device == dev(0xA) && h.to_device == dev(0xB)));
    assert!(bc.hops[1].iter().any(|h| h.from_device == dev(0xB) && h.to_device == dev(0xC)), "C zapisał własny przeskok");

    // C jest bramą: raporty A→B i B→C trafiają do serwera razem z danymi
    let mut server = node_with("Serwer", 0x5, cast.trust(), 1, &cast.grants.clone());
    let mut client = SyncClient::new();
    let sr = gateway_sync(&mut c, &mut client, &mut server, NOW + 2_000, 6);
    assert!(sr.finished);
    let sent_hops: Vec<&pb::HopReport> = sr.requests.iter().flat_map(|r| r.hops.iter()).collect();
    assert!(sent_hops.iter().any(|h| h.from_device == dev(0xA) && h.to_device == dev(0xB)), "{sent_hops:?}");
    assert!(sent_hops.iter().any(|h| h.from_device == dev(0xB) && h.to_device == dev(0xC)));
    let srv_hops: Vec<&pb::HopReport> = sr.outcomes.iter().flat_map(|o| o.hops.iter()).collect();
    assert!(srv_hops.iter().any(|h| h.from_device == dev(0xA) && h.to_device == dev(0xB)));
    assert!(srv_hops.iter().any(|h| h.from_device == dev(0xC) && h.to_device == dev(0x5)), "przeskok C→serwer");
    let mut via = None;
    server.store.replay(&mut |e| {
        if (e.v.author, e.v.seq) == key {
            via = Some(e.via)
        }
    });
    assert_eq!(via, Some(Via::Http), "potrzeba w serwerze z `via: http`");
}

// ───────────────────────── kontakt bez zmian, known_peer_hash ─────────────────────────

#[test]
fn kontakt_bez_zmian_hello_i_done_najwyzej_100_bajtow() {
    let (cast, all) = universe(51, 60);
    let mut a = node_with("K1", 1, cast.trust(), 0, &all);
    let mut b = node_with("K2", 2, cast.trust(), 1, &all);
    let run = session(&mut a, &mut b, Via::Nearby, NOW);
    let kinds: Vec<&str> = run.log.iter().map(|s| s.kind).collect();
    assert_eq!(run.done, [true, true]);
    assert!(!kinds.contains(&"Have") && !kinds.contains(&"Batch"), "ramki: {kinds:?}");
    assert_eq!(kinds.iter().filter(|k| **k == "Hello").count(), 2);
    assert_eq!(kinds.iter().filter(|k| **k == "Done").count(), 2);
    println!("POMIAR kontakt bez zmian (etykiety K1/K2): {} B, ramki {kinds:?}", run.bytes());
    assert!(run.bytes() <= 100, "kontakt bez zmian: {} B > 100 B", run.bytes());

    // ta sama sytuacja z etykietami z rozdz. 03 (tylko pomiar)
    let mut a = node_with("Telefon placówki", 1, cast.trust(), 0, &all);
    let mut b = node_with("Kierowca K3", 2, cast.trust(), 1, &all);
    let run = session(&mut a, &mut b, Via::Nearby, NOW);
    println!("POMIAR kontakt bez zmian (etykiety „Telefon placówki”/„Kierowca K3”): {} B", run.bytes());
}

#[test]
fn drugi_kontakt_bez_zmian_po_synchronizacji() {
    let (cast, all) = universe(52, 60);
    let (sa, sb) = split(52, &all);
    let mut a = node_with("K1", 1, cast.trust(), 0, &sa);
    let mut b = node_with("K2", 2, cast.trust(), 1, &sb);
    session(&mut a, &mut b, Via::Nearby, NOW);
    let run = session(&mut a, &mut b, Via::Nearby, NOW + 1);
    let kinds: Vec<&str> = run.log.iter().map(|s| s.kind).collect();
    assert!(!kinds.contains(&"Have") && !kinds.contains(&"Batch"), "ramki: {kinds:?}");
    let hops: usize = run
        .log
        .iter()
        .filter_map(|s| match &s.frame.kind {
            Some(Kind::Done(d)) => Some(d.hops.len()),
            _ => None,
        })
        .sum();
    println!("POMIAR drugi kontakt bez zmian po synchronizacji: {} B (w tym {hops} raportów przeskoków w Done)", run.bytes());
    // Spec 10 §2: dwa węzły o równych stanach — łącznie ≤ 100 B (także gdy stan zrównał się w poprzedniej sesji).
    assert!(run.bytes() <= 100, "drugi kontakt bez zmian: {} B > 100 B ({hops} raportów przeskoków w Done)", run.bytes());
}

fn emit_chat(node: &mut Node, role: sz_core::Role, subject: u32, now: u64) -> Verified {
    node.emit(&keypair(role, subject), Payload::Chat(pb::ChatMessage { to: vec![], text: "Nowa wiadomość".into() }), now)
}

#[test]
fn known_peer_hash_strona_bez_zmian_nie_wysyla_have() {
    for changed in [0usize, 1] {
        let (cast, all) = universe(53, 40);
        let (sa, sb) = split(53, &all);
        let mut a = node_with("K1", 1, cast.trust(), 0, &sa);
        let mut b = node_with("K2", 2, cast.trust(), 1, &sb);
        let first = session(&mut a, &mut b, Via::Nearby, NOW);
        assert!(first.kinds_from(0).contains(&"Have") && first.kinds_from(1).contains(&"Have"), "pierwszy kontakt: obie strony wysyłają Have");
        // zmienia się tylko jedna strona
        let new = if changed == 0 {
            emit_chat(&mut a, sz_core::Role::Driver, 1, NOW + 5)
        } else {
            emit_chat(&mut b, sz_core::Role::Driver, 2, NOW + 5)
        };
        let run = session(&mut a, &mut b, Via::Nearby, NOW + 10);
        let unchanged = 1 - changed;
        assert!(
            !run.kinds_from(unchanged).contains(&"Have"),
            "strona bez zmian ({unchanged}) wysłała Have: {:?}",
            run.kinds_from(unchanged)
        );
        assert!(run.kinds_from(changed).contains(&"Have"), "strona zmieniona wysyła Have");
        let mut all2 = all.clone();
        all2.push(new);
        assert_converged(&a, &b, &all2, &format!("zmieniona strona {changed}"));
    }
}

#[test]
fn known_peer_hash_dla_znanego_rozmowcy_po_kontakcie_z_kim_innym() {
    let (cast, all) = universe(54, 40);
    let (sa, sb) = split(54, &all);
    let mut a = node_with("K1", 1, cast.trust(), 0, &sa);
    let mut b = node_with("K2", 2, cast.trust(), 1, &sb);
    let mut c = node_with("K3", 3, cast.trust(), 0, &all);
    session(&mut a, &mut b, Via::Nearby, NOW);
    // A spotyka C (stan A się nie zmienia, bo C ma to samo), potem dostaje nowe zdarzenie
    session(&mut a, &mut c, Via::Nearby, NOW + 1);
    let new = emit_chat(&mut a, sz_core::Role::Driver, 3, NOW + 2);
    // A wie, z kim rozmawia (np. z odkrycia urządzeń)
    let ha = Session::start_for(&a, Some([2; 8]), 0);
    let hb = Session::start(&b);
    let run = session_with(&mut a, &mut b, ha, hb, Via::Nearby, NOW + 3, None);
    assert!(!run.kinds_from(1).contains(&"Have"), "B bez zmian nie powinien wysyłać Have: {:?}", run.kinds_from(1));
    let mut all2 = all.clone();
    all2.push(new);
    assert_converged(&a, &b, &all2, "po kontakcie z C");
}

// ───────────────────────── duże paczki, słownik ─────────────────────────

#[test]
fn sesja_500_zdarzen_paczki_do_16_kb() {
    let (cast, all) = universe(61, 500);
    let mut a = node_with("A", 1, cast.trust(), 0, &all);
    let mut b = node_with("B", 2, cast.trust(), 1, &[]);
    let run = session(&mut a, &mut b, Via::Nearby, NOW);
    let batches: Vec<&Sent> = run.log.iter().filter(|s| s.kind == "Batch").collect();
    assert!(batches.len() >= 2, "500 zdarzeń powinno pójść w kilku paczkach");
    for s in &batches {
        if let Some(Kind::Batch(bt)) = &s.frame.kind {
            assert!(bt.data.len() <= MAX_BATCH_BYTES, "paczka {} B > 16 KB", bt.data.len());
        }
    }
    assert_converged(&a, &b, &all, "500 zdarzeń");
    let wire: usize = batches.iter().map(|s| s.bytes).sum();
    println!("POMIAR sesja 507 zdarzeń (500 + 7 nadań): {} paczek, {} B w ramkach Batch, {} B razem", batches.len(), wire, run.bytes());
}

#[test]
fn rozmowca_bez_slownika_nie_dostaje_deflate_dict() {
    for n in [1usize, 5, 40, 300] {
        let (cast, all) = universe(62 + n as u64, n);
        let mut a = node_with("A", 1, cast.trust(), 0, &all);
        let mut b = node_with("B", 2, cast.trust(), 1, &[]);
        let ha = Session::start(&a);
        let mut hb = Session::start(&b);
        if let Some(Kind::Hello(h)) = &mut hb.kind {
            h.dict = 0;
        }
        let run = session_with(&mut a, &mut b, ha, hb, Via::Nearby, NOW, None);
        for s in run.log.iter().filter(|s| s.from == 0) {
            if let Some(Kind::Batch(bt)) = &s.frame.kind {
                assert_ne!(bt.codec, pb::Codec::DeflateDict as i32, "n={n}: rozmówca z dict = 0 dostał DEFLATE_DICT");
            }
        }
        assert_converged(&a, &b, &all, &format!("dict 0, n={n}"));
    }
}

// ───────────────────────── złośliwe ramki ─────────────────────────

fn random_frame(rng: &mut Rng, real_batch: &pb::Batch) -> Frame {
    let kind = match rng.below(4) {
        0 => Kind::Hello(pb::Hello {
            proto: rng.next() as u32,
            device: rng.bytes_upto(12),
            label: "x".repeat(rng.below(50) as usize),
            max_bytes: if rng.chance(50) { rng.below(300) as u32 } else { rng.next() as u32 },
            have_hash: rng.bytes_one_of(&[0usize, 7, 8, 9]),
            known_peer_hash: rng.bytes_one_of(&[0usize, 8, 3]),
            dict: rng.below(4) as u32,
        }),
        1 => {
            let mut authors = Vec::new();
            for _ in 0..rng.below(6) {
                let mut ranges = Vec::new();
                for _ in 0..rng.below(9) {
                    ranges.push(match rng.below(5) {
                        0 => u64::MAX,
                        1 => 0,
                        _ => rng.below(100),
                    });
                }
                authors.push(pb::AuthorRanges { author: rng.bytes_one_of(&[8usize, 8, 0, 7, 9]), ranges });
            }
            Kind::Have(pb::Have { authors })
        }
        2 => {
            let mut data = real_batch.data.clone();
            match rng.below(4) {
                0 => data = rng.bytes_upto(400),
                1 => data.truncate(rng.below(data.len() as u64) as usize),
                2 => {
                    for _ in 0..rng.range(1, 4) {
                        let i = rng.below(data.len() as u64) as usize;
                        data[i] ^= 1 << rng.below(8);
                    }
                }
                _ => {}
            }
            Kind::Batch(pb::Batch {
                data,
                codec: if rng.chance(80) { real_batch.codec } else { rng.below(6) as i32 - 1 },
                dict: if rng.chance(80) { real_batch.dict } else { rng.below(4) as u32 },
            })
        }
        _ => Kind::Done(pb::Done {
            sent: rng.next() as u32,
            hops: (0..rng.below(80))
                .map(|_| pb::HopReport {
                    from_device: rng.bytes_upto(10),
                    to_device: rng.bytes(8),
                    events: rng.next() as u32,
                    at_ms: rng.next(),
                    sample: vec![pb::EventKey { author: rng.bytes(3), seq: rng.next() }],
                    ..Default::default()
                })
                .collect(),
        }),
    };
    Frame { kind: Some(kind) }
}

#[test]
fn zlosliwe_ramki_nie_powoduja_paniki_ani_zapisu_smieci() {
    let (cast, all) = universe(71, 30);
    let real = sz_sync::encode_batch(&all.iter().map(|v| v.raw.clone()).collect::<Vec<_>>(), 1);
    let mut rng = Rng::new(71);
    for round in 0..60 {
        let mut node = node_with("Ofiara", 7, cast.trust(), round, &all[..10]);
        let mut s = Session::default();
        let _ = Session::start(&node);
        for _ in 0..rng.range(1, 12) {
            let f = random_frame(&mut rng, &real);
            let out = s.on_frame(&mut node, f, Via::Nearby, NOW);
            for fr in &out.frames {
                if let Some(Kind::Batch(b)) = &fr.kind {
                    assert!(decode_batch(b).is_ok(), "węzeł wysłał nieczytelną paczkę");
                }
            }
        }
        // w magazynie tylko poprawnie podpisane zdarzenia
        node.store.replay(&mut |e| {
            assert!(cast.master.verify(&e.v.raw, NOW, Origin::Local).is_ok(), "w magazynie zdarzenie nieważne");
        });
    }
}

#[test]
fn have_rozmowcy_z_zakresem_do_u64_max_nie_psuje_sesji() {
    let (cast, all) = universe(72, 20);
    let mut a = node_with("A", 1, cast.trust(), 0, &all);
    let mut s = Session::default();
    let mut hb = Session::start(&mem_node("B", 2, cast.trust()));
    if let Some(Kind::Hello(h)) = &mut hb.kind {
        h.known_peer_hash.clear();
    }
    let _ = s.on_frame(&mut a, hb, Via::Nearby, NOW);
    let mut authors = Vec::new();
    for v in &all {
        authors.push(pb::AuthorRanges { author: v.author.to_vec(), ranges: vec![u64::MAX, u64::MAX, 0, 0] });
    }
    let out = s.on_frame(&mut a, Frame { kind: Some(Kind::Have(pb::Have { authors })) }, Via::Nearby, NOW);
    // rozmówca twierdzi, że nie ma nic poza u64::MAX i 0 → dostaje wszystko
    let mut n = 0;
    for f in &out.frames {
        if let Some(Kind::Batch(b)) = &f.kind {
            n += decode_batch(b).unwrap().len();
        }
    }
    assert_eq!(n, all.len());
}

/// Nowe, prawdziwie podpisane zdarzenie kierowcy 2 (seq 500+) do zepsucia w teście.
fn fresh_event(rng: &mut Rng) -> Verified {
    let mut kp_actor = Actor::new(sz_core::Role::Driver, 2);
    kp_actor.seq = 500 + rng.below(100);
    let raw = kp_actor.sign(T0 + 1, 0, Payload::ProposalAnswer(pb::ProposalAnswer { proposal_id: 9, accept: true }));
    let b = <pb::EventBody as Message>::decode(raw.body.as_slice()).unwrap();
    Verified {
        author: kp_actor.id(),
        seq: b.seq,
        hlc: sz_core::Hlc(b.hlc),
        ttl_s: 0,
        payload: b.payload.unwrap(),
        class: 1,
        scope: sz_core::Scope::Mesh,
        raw,
    }
}
