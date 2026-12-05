//! R1 — podpisy i fałszerstwa (spec 03 §1, §3; 10 §2 „R1 / M1”, punkty 1 i 11 zlecenia testów).
//!
//! Oczekiwane przyczyny odrzuceń wyznacza wyrocznia zbudowana z kolejności weryfikacji 03 §3:
//! 1. dekodowanie (błąd → Malformed), 2. autor znany (→ UnknownAuthor), 3. podpis (→ BadSignature).

mod common;

use common::*;
use ed25519_dalek::{Signer, SigningKey, VerifyingKey};
use prost::Message;
use sz_core::pb;
use sz_core::*;

/// Podpis dowolnych bajtów kluczem uczestnika (niezależnie od `sign_event`).
fn raw_sign(a: Actor, bytes: &[u8]) -> Vec<u8> {
    SigningKey::from_bytes(&demo_seed(PHRASE, a.role, a.subject)).sign(bytes).to_bytes().to_vec()
}

fn body(author: Vec<u8>, seq: u64, ttl_s: u32, p: Payload) -> Vec<u8> {
    pb::EventBody { author, seq, hlc: hlc_ms(T0 + seq).0, ttl_s, payload: Some(p) }.encode_to_vec()
}

/// Dopuszczalne wyniki weryfikacji bajtów `body`, których podpis nie pasuje, wg kolejności 03 §3.
/// Uwaga: dla `KeyGrant` z kluczem, który nie jest punktem Ed25519, albo z nieznaną rolą
/// specyfikacja nie przesądza, czy to błąd dekodowania (Malformed), czy dopiero podpisu
/// (BadSignature) — dopuszczamy oba.
fn oracle(bytes: &[u8], t: &Trust) -> Vec<Reject> {
    let Ok(b) = pb::EventBody::decode(bytes) else { return vec![Reject::Malformed] };
    let Ok(author) = <AuthorId>::try_from(b.author.as_slice()) else { return vec![Reject::Malformed] };
    let Some(p) = b.payload else { return vec![Reject::Malformed] };
    if b.seq == 0 {
        // 03 §1: seq „od 1” — zero nie jest poprawnym numerem w dzienniku.
        return vec![Reject::Malformed];
    }
    let mut grant_bad = false;
    if let Payload::KeyGrant(g) = &p {
        let pk_ok = <[u8; 32]>::try_from(g.pubkey.as_slice()).ok().map(|k| VerifyingKey::from_bytes(&k).is_ok()) == Some(true);
        let role_ok = (1..=5).contains(&g.role);
        grant_bad = !(pk_ok && role_ok);
    }
    if grant_bad {
        return if t.role_of(&author).is_some() {
            vec![Reject::Malformed, Reject::BadSignature]
        } else {
            vec![Reject::Malformed, Reject::UnknownAuthor]
        };
    }
    if t.role_of(&author).is_none() {
        return vec![Reject::UnknownAuthor];
    }
    vec![Reject::BadSignature]
}

#[test]
fn kazdy_typ_zdarzenia_podpisany_weryfikuje_sie_bez_zmiany_bajtow() {
    let t = trust_all();
    for (name, a, p) in samples() {
        let e = ev(a, 5, 0, p.clone());
        let v = t.verify(&e, NOW, Origin::Local).unwrap_or_else(|r| panic!("{name}: odrzucone {r:?}"));
        assert_eq!(v.author, a.id(), "{name}: author");
        assert_eq!(v.seq, 5, "{name}: seq");
        assert_eq!(v.hlc, hlc_ms(T0 + 5), "{name}: hlc");
        assert_eq!(v.ttl_s, 0, "{name}: ttl");
        assert_eq!(v.payload, p, "{name}: ładunek");
        assert_eq!(v.raw, e, "{name}: Verified.raw musi zawierać bajty dokładnie w postaci otrzymanej");
        assert_eq!(v.class, class_of(&p), "{name}: klasa");
        assert_eq!(v.scope, scope_of(&p), "{name}: zakres");
        assert_eq!(e.sig.len(), 64, "{name}: podpis Ed25519 ma 64 B");
        // Podpis jest niezależnie poprawny: sprawdzamy go czystym ed25519-dalek nad bajtami body.
        let vk = VerifyingKey::from_bytes(&a.kp().public()).unwrap();
        let sig = ed25519_dalek::Signature::from_slice(&e.sig).unwrap();
        vk.verify_strict(&e.body, &sig).unwrap_or_else(|_| panic!("{name}: podpis nie obejmuje bajtów body"));
    }
}

#[test]
fn zmiana_dowolnego_bajtu_body_odrzuca_zgodnie_z_kolejnoscia_spec() {
    let t = trust_all();
    let mut bledy = vec![];
    let mut bad_sig = 0;
    let mut total = 0;
    for (name, a, p) in samples() {
        let e = ev(a, 5, 0, p);
        for i in 0..e.body.len() {
            for mask in [0x01u8, 0xFF] {
                let mut m = e.clone();
                m.body[i] ^= mask;
                let allowed = oracle(&m.body, &t);
                let got = t.verify(&m, NOW, Origin::Local).err();
                total += 1;
                if got == Some(Reject::BadSignature) {
                    bad_sig += 1;
                }
                if !got.map(|g| allowed.contains(&g)).unwrap_or(false) {
                    bledy.push(format!("{name}: bajt {i} ^ {mask:#04x}: jest {got:?}, oczekiwano jednego z {allowed:?}"));
                }
            }
        }
    }
    assert!(bad_sig > total / 4, "zbyt mało przypadków doszło do sprawdzenia podpisu ({bad_sig}/{total})");
    assert!(bledy.is_empty(), "{} niezgodności, np.:\n{}", bledy.len(), bledy.iter().take(25).cloned().collect::<Vec<_>>().join("\n"));
}

#[test]
fn zmiana_dowolnego_bajtu_sig_daje_bad_signature() {
    let t = trust_all();
    let mut bledy = vec![];
    for (name, a, p) in samples() {
        let e = ev(a, 5, 0, p);
        for i in 0..64 {
            let masks: &[u8] = if i == 63 { &[0x01, 0x80] } else { &[0x01] };
            for &mask in masks {
                let mut m = e.clone();
                m.sig[i] ^= mask;
                let got = t.verify(&m, NOW, Origin::Local).err();
                if got != Some(Reject::BadSignature) {
                    bledy.push(format!("{name}: sig[{i}] ^ {mask:#04x}: {got:?}"));
                }
            }
        }
    }
    assert!(bledy.is_empty(), "{}", bledy.join("\n"));
}

#[test]
fn podpis_poprawnym_kluczem_z_cudzym_author_w_tresci() {
    let t = trust_all();
    // Kierowca podpisuje własnym kluczem treść, w której `author` wskazuje placówkę: weryfikujemy
    // kluczem wskazanego autora, więc podpis nie pasuje.
    let b = body(FAC.id().to_vec(), 3, 0, p_need(1, true, 30));
    let e = SignedEvent { sig: raw_sign(DRV, &b), body: b };
    assert_eq!(t.verify(&e, NOW, Origin::Mesh).err(), Some(Reject::BadSignature), "podszycie pod placówkę");
    // To samo z podszyciem pod sztab.
    let b = body(HQ.id().to_vec(), 3, 0, p_grant(&STRANGER));
    let e = SignedEvent { sig: raw_sign(DRV, &b), body: b };
    assert_eq!(t.verify(&e, NOW, Origin::Mesh).err(), Some(Reject::BadSignature), "podszycie pod sztab");
    // Wskazanie autora, którego nikt nie zna: krok 2 przed krokiem 3.
    let b = body(STRANGER.id().to_vec(), 3, 0, p_beacon(1));
    let e = SignedEvent { sig: raw_sign(DRV, &b), body: b };
    assert_eq!(t.verify(&e, NOW, Origin::Mesh).err(), Some(Reject::UnknownAuthor), "nieznany autor w treści");
}

#[test]
fn author_o_dlugosci_innej_niz_8_bajtow_jest_malformed() {
    let t = trust_all();
    let full = FAC.id();
    let pubkey = FAC.kp().public();
    let warianty: Vec<(&str, Vec<u8>)> = vec![
        ("0 B", vec![]),
        ("7 B", full[..7].to_vec()),
        ("9 B", [full.as_slice(), &[0]].concat()),
        ("16 B", [full, full].concat()),
        ("32 B (cały klucz publiczny)", pubkey.to_vec()),
    ];
    for (opis, author) in warianty {
        let b = body(author, 2, 0, p_need(1, false, 500));
        let e = SignedEvent { sig: raw_sign(FAC, &b), body: b };
        assert_eq!(t.verify(&e, NOW, Origin::Mesh).err(), Some(Reject::Malformed), "author {opis}");
    }
}

#[test]
fn puste_body_jest_malformed() {
    let t = trust_all();
    for sig in [vec![], vec![0u8; 64], raw_sign(FAC, &[])] {
        let e = SignedEvent { body: vec![], sig };
        assert_eq!(t.verify(&e, NOW, Origin::Mesh).err(), Some(Reject::Malformed));
    }
}

#[test]
fn smieci_zamiast_protobuf_sa_malformed() {
    let t = trust_all();
    let smieci: Vec<Vec<u8>> = vec![
        vec![0xff, 0xff, 0xff],
        vec![0x0a, 0x08, 1, 2, 3],                        // pole author zapowiada 8 B, a jest 3
        vec![0x0a, 0xff, 0xff, 0xff, 0xff, 0x0f],         // długość pola ponad bufor
        vec![0x07],                                       // numer pola 0
        b"{\"author\":\"a1b2c3d4e5f60718\",\"seq\":1}".to_vec(), // JSON zamiast protobuf
        vec![0x1a; 40],                                   // `hlc` z niewłaściwym typem przewodu
    ];
    for s in smieci {
        let e = SignedEvent { sig: raw_sign(FAC, &s), body: s.clone() };
        assert_eq!(t.verify(&e, NOW, Origin::Mesh).err(), Some(Reject::Malformed), "body {}", hex::encode(&s));
    }
}

/// proto3: pole `string` musi być poprawnym UTF-8, więc takie bajty to błąd dekodowania (03 §3 krok 1),
/// nawet gdy autor poprawnie je podpisał. (Dart musi dać to samo — patrz uwagi w raporcie recenzji.)
#[test]
fn niepoprawne_utf8_w_polu_tekstowym_jest_malformed() {
    let t = trust_all();
    let p = Payload::Need(pb::NeedReported { site_id: 1, product: 1, qty: 1, lasts_min: 500, note: "Ż".into(), ..Default::default() });
    let mut b = body(FAC.id().to_vec(), 4, 0, p);
    let pos = b.windows(2).position(|w| w == [0xC5, 0xBB]).expect("„Ż” w UTF-8");
    b[pos + 1] = 0x41; // 0xC5 0x41: niedokończona sekwencja UTF-8
    let e = SignedEvent { sig: raw_sign(FAC, &b), body: b };
    assert_eq!(t.verify(&e, NOW, Origin::Mesh).err(), Some(Reject::Malformed));
}

#[test]
fn zdarzenie_bez_ladunku_jest_malformed() {
    let t = trust_all();
    let b = pb::EventBody { author: FAC.id().to_vec(), seq: 2, hlc: hlc_ms(T0).0, ttl_s: 0, payload: None }.encode_to_vec();
    let e = SignedEvent { sig: raw_sign(FAC, &b), body: b };
    assert_eq!(t.verify(&e, NOW, Origin::Mesh).err(), Some(Reject::Malformed));
}

/// 03 §1: `seq` — „numer w dzienniku autora, od 1, bez dziur”. Zero nie jest numerem zdarzenia,
/// więc treść jest niepoprawna (krok 1 z 03 §3 → Malformed).
#[test]
fn seq_zero_jest_odrzucane_jako_malformed() {
    let t = trust_all();
    let e = ev(FAC, 0, 0, p_need(1, true, 30));
    assert_eq!(t.verify(&e, NOW, Origin::Mesh).err(), Some(Reject::Malformed), "seq = 0 przeszło weryfikację");
}

#[test]
fn podpis_o_dlugosci_innej_niz_64_bajty_jest_odrzucany() {
    let t = trust_all();
    let good = ev(FAC, 2, 0, p_need(1, false, 500));
    for n in [0usize, 1, 32, 63, 65, 128] {
        let mut e = good.clone();
        e.sig.resize(n, 0);
        if n > 64 {
            e.sig[..64].copy_from_slice(&good.sig);
        }
        let got = t.verify(&e, NOW, Origin::Mesh).err();
        assert!(matches!(got, Some(Reject::Malformed) | Some(Reject::BadSignature)), "sig {n} B: {got:?}");
    }
}

/// Ed25519 (RFC 8032 §5.1.7): S musi być < L. Podpis (R, S + L) jest ciągiem innych bajtów i nie
/// może przejść — inaczej ktoś bez klucza wyprodukowałby „inną wersję” tego samego zdarzenia.
#[test]
fn podpis_niekanoniczny_s_plus_l_jest_odrzucany() {
    const L: [u8; 32] = [
        0xed, 0xd3, 0xf5, 0x5c, 0x1a, 0x63, 0x12, 0x58, 0xd6, 0x9c, 0xf7, 0xa2, 0xde, 0xf9, 0xde, 0x14, 0, 0, 0, 0, 0, 0, 0, 0, 0,
        0, 0, 0, 0, 0, 0, 0x10,
    ];
    let t = trust_all();
    let good = ev(DRV, 2, 0, p_answer());
    assert!(t.verify(&good, NOW, Origin::Mesh).is_ok());
    let mut e = good.clone();
    let mut carry = 0u16;
    for i in 0..32 {
        let s = e.sig[32 + i] as u16 + L[i] as u16 + carry;
        e.sig[32 + i] = s as u8;
        carry = s >> 8;
    }
    assert_eq!(carry, 0);
    assert_ne!(e.sig, good.sig);
    assert_eq!(t.verify(&e, NOW, Origin::Mesh).err(), Some(Reject::BadSignature));
}

#[test]
fn podpis_przeniesiony_z_innego_zdarzenia_jest_odrzucany() {
    let t = trust_all();
    let a = ev(FAC, 2, 0, p_need(1, false, 500));
    let b = ev(FAC, 3, 0, p_need(1, true, 10));
    let e = SignedEvent { body: b.body.clone(), sig: a.sig.clone() };
    assert_eq!(t.verify(&e, NOW, Origin::Mesh).err(), Some(Reject::BadSignature));
}

/// 03 §1: „Podpis obejmuje bajty pola body w postaci, w jakiej przyszły. Nikt nie serializuje ich
/// ponownie przed weryfikacją ani przekazaniem dalej.” Treść zakodowana w innej (poprawnej dla
/// protobuf) kolejności pól ma przejść, a `Verified.raw` ma zachować dokładnie te bajty.
#[test]
fn weryfikacja_nad_bajtami_otrzymanymi_a_nie_ponownie_zserializowanymi() {
    let t = trust_all();
    let p = p_need(1, true, 45);
    let part = |b: pb::EventBody| b.encode_to_vec();
    let author = FAC.id().to_vec();
    let hlc = hlc_ms(T0 + 9).0;
    // Pola w odwrotnej kolejności: payload, ttl, hlc, seq, author.
    let reordered = [
        part(pb::EventBody { payload: Some(p.clone()), ..Default::default() }),
        part(pb::EventBody { ttl_s: 3600, ..Default::default() }),
        part(pb::EventBody { hlc, ..Default::default() }),
        part(pb::EventBody { seq: 9, ..Default::default() }),
        part(pb::EventBody { author: author.clone(), ..Default::default() }),
    ]
    .concat();
    let canonical = pb::EventBody { author, seq: 9, hlc, ttl_s: 3600, payload: Some(p.clone()) }.encode_to_vec();
    assert_ne!(reordered, canonical, "przygotowanie testu: bajty mają się różnić");
    assert_eq!(pb::EventBody::decode(reordered.as_slice()).unwrap(), pb::EventBody::decode(canonical.as_slice()).unwrap());

    let e = SignedEvent { sig: raw_sign(FAC, &reordered), body: reordered.clone() };
    let v = t.verify(&e, NOW, Origin::Mesh).expect("treść w innej kolejności pól z poprawnym podpisem musi przejść");
    assert_eq!(v.raw.body, reordered, "Verified.raw.body musi być bajtami otrzymanymi");
    assert_eq!((v.seq, v.ttl_s, v.payload), (9, 3600, p));

    // Ten sam podpis przy bajtach kanonicznych nie pasuje — dowód, że liczy się postać otrzymana.
    let e2 = SignedEvent { sig: e.sig.clone(), body: canonical };
    assert_eq!(t.verify(&e2, NOW, Origin::Mesh).err(), Some(Reject::BadSignature));
}

/// Złośliwe wejście z sieci nie może wywrócić procesu (brak paniki), niezależnie od treści.
#[test]
fn zlosliwe_wejscie_nie_powoduje_paniki() {
    let t = trust_all();
    let mut rng = Rng(0x5a7a_fe7a_2026_0001);
    for _ in 0..3000 {
        let n = (rng.next() % 160) as usize;
        let body = rng.bytes(n);
        let sig_len = [0usize, 63, 64, 64, 65][(rng.next() % 5) as usize];
        let sig = rng.bytes(sig_len);
        for o in [Origin::Local, Origin::Mesh, Origin::Gateway] {
            let r = t.verify(&SignedEvent { body: body.clone(), sig: sig.clone() }, rng.next(), o);
            assert!(r.is_err(), "losowe bajty przeszły weryfikację: {}", hex::encode(&body));
        }
    }
    // Ucięte poprawne zdarzenia na każdej długości.
    for (name, a, p) in samples() {
        let e = ev(a, 5, 0, p);
        for n in 0..e.body.len() {
            let r = t.verify(&SignedEvent { body: e.body[..n].to_vec(), sig: e.sig.clone() }, NOW, Origin::Mesh);
            assert!(r.is_err(), "{name}: ucięte do {n} B przeszło");
        }
    }
    // Skrajne wartości liczbowe, poprawnie podpisane.
    for (seq, hlc, ttl, now) in [
        (u64::MAX, u64::MAX, u32::MAX, u64::MAX),
        (1, u64::MAX, u32::MAX, 0),
        (u64::MAX, 0, 1, u64::MAX),
        (1, 0, u32::MAX, u64::MAX),
    ] {
        let e = sign_event(&DRV.kp(), seq, Hlc(hlc), ttl, p_beacon(1));
        let _ = t.verify(&e, now, Origin::Mesh);
    }
    // KeyGrant i KeyRevoked z niepoprawną zawartością, podpisane przez sztab.
    let mut t2 = trust_all();
    let zle: Vec<Payload> = vec![
        Payload::KeyGrant(pb::KeyGrant { pubkey: vec![], role: 3, subject_id: 1, name: String::new() }),
        Payload::KeyGrant(pb::KeyGrant { pubkey: vec![0xff; 32], role: 3, subject_id: 1, name: String::new() }),
        Payload::KeyGrant(pb::KeyGrant { pubkey: STRANGER.kp().public().to_vec(), role: 77, subject_id: 1, name: String::new() }),
        Payload::KeyGrant(pb::KeyGrant { pubkey: STRANGER.kp().public().to_vec(), role: -1, subject_id: 1, name: String::new() }),
        Payload::KeyRevoked(pb::KeyRevoked { author: vec![1, 2, 3], last_valid_seq: 0 }),
        Payload::KeyRevoked(pb::KeyRevoked { author: vec![], last_valid_seq: u64::MAX }),
    ];
    for (i, p) in zle.into_iter().enumerate() {
        let e = sign_event(&HQ.kp(), 500 + i as u64, hlc_ms(T0), 0, p);
        if let Ok(v) = t2.verify(&e, NOW, Origin::Mesh) {
            t2.apply(&v);
        }
    }
    assert!(t2.role_of(&STRANGER.id()).is_none(), "nadanie z niepoprawną rolą nie może dać klucza");
}
