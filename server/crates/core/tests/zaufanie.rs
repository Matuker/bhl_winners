//! R1 — zaufanie, uprawnienia, unieważnienia, zakresy, wygasanie i kolejność weryfikacji
//! (spec 03 §2 „Kto może co napisać”, §3, §6; 05 §7; 10 §2 „R1 / M1”).

mod common;

use common::*;
use sz_core::pb;
use sz_core::*;

// ───────────────────────── Nieznany autor ─────────────────────────

#[test]
fn autor_bez_nadania_unknown_author_a_po_nadaniu_to_samo_zdarzenie_przechodzi() {
    let mut t = trust_empty();
    let e = ev(FAC, 1, 0, p_need(1, true, 30));
    assert_eq!(t.verify(&e, NOW, Origin::Mesh).err(), Some(Reject::UnknownAuthor));
    assert_eq!(t.role_of(&FAC.id()), None);

    let g = grant_event(&FAC, 1);
    let v = t.verify(&g, NOW, Origin::Mesh).expect("nadanie sztabu przechodzi z meshu");
    assert_eq!((v.class, v.scope), (0, Scope::Mesh));
    t.apply(&v);
    assert_eq!(t.role_of(&FAC.id()), Some((Role::Facility, 1)));

    let v = t.verify(&e, NOW, Origin::Mesh).expect("po nadaniu to samo zdarzenie przechodzi");
    assert_eq!(v.raw, e);
}

#[test]
fn sztab_jest_znany_bez_nadania() {
    let t = trust_empty();
    assert_eq!(t.role_of(&HQ.id()), Some((Role::Hq, 0)));
    assert!(t.verify(&ev(HQ, 100, 0, p_announcement(false)), NOW, Origin::Mesh).is_ok());
}

// ───────────────────────── Macierz uprawnień ─────────────────────────

/// Pełna tabela 03 §2: każdy typ × każda rola, z warunkami „własny site_id / pojazd / magazyn”.
/// Warunki zależne od stanu (ProposalAnswer, OrderProgress, DeliveryConfirmed, firma oferty i
/// pojazdu) sprawdza projekcja, nie zaufanie — tu wystarcza właściwa rola.
/// Uczestnicy: HQ, DISPATCHER firmy 1, DRIVER pojazdu 1, FACILITY punktu 1, WAREHOUSE magazynu 10.
/// Celowo wszyscy poza magazynierem mają podmiot 1, żeby wyłapać sprawdzanie samego podmiotu bez roli.
#[test]
fn pelna_macierz_uprawnien_wg_tabeli_03_2() {
    use pb::OfferAnswer as A;
    let rows: Vec<(&str, Payload, &[Actor])> = vec![
        ("KeyGrant", p_grant(&STRANGER), &[HQ]),
        ("KeyRevoked", p_revoke(DRV2.id(), 9), &[HQ]),
        ("SiteUpsert", p_site_upsert(1), &[HQ]),
        ("SiteStatusSet własny punkt placówki (1)", p_status(1), &[HQ, FAC]),
        ("SiteStatusSet cudzy punkt (2)", p_status(2), &[HQ]),
        ("SiteStatusSet magazynu 10", p_status(10), &[HQ]),
        ("NeedReported własny punkt (1)", p_need(1, true, 30), &[FAC]),
        ("NeedReported cudzy punkt (2)", p_need(2, false, 500), &[]),
        ("OrderSet", p_order(false), &[HQ]),
        ("OrderSet krytyczne", p_order(true), &[HQ]),
        ("Proposal", p_proposal(1), &[HQ]),
        ("ProposalAnswer", p_answer(), &[DRV]),
        ("OrderProgress", p_progress(), &[DRV]),
        ("DeliveryConfirmed", p_delivery(), &[FAC]),
        ("ObstructionObs", p_obstruction(), &[DRV, DISP, HQ]),
        ("Announcement", p_announcement(false), &[HQ]),
        ("Announcement alarm", p_announcement(true), &[HQ]),
        ("ChatMessage", p_chat(), &[HQ, DISP, DRV, FAC, WH]),
        ("PositionBeacon własny pojazd (1)", p_beacon(1), &[DRV]),
        ("PositionBeacon cudzy pojazd (2)", p_beacon(2), &[]),
        ("StockSet własny magazyn (10)", p_stock(10), &[HQ, WH]),
        ("StockSet cudzy magazyn (11)", p_stock(11), &[HQ]),
        ("StockSet site 1", p_stock(1), &[HQ]),
        ("OfferIssued", p_offer(), &[HQ]),
        ("OfferAnswered ACCEPT", p_offer_answered(A::Accept), &[DISP]),
        ("OfferAnswered REJECT", p_offer_answered(A::Reject), &[DISP]),
        ("OfferAnswered EXPIRED", p_offer_answered(A::Expired), &[HQ]),
        ("VehicleAvailability", p_vehicle_avail(1), &[DISP]),
    ];
    let t = trust_all();
    let mut bledy = vec![];
    for (name, p, allowed) in &rows {
        for (i, a) in five_roles().iter().enumerate() {
            // Origin::Local: zakres nie przeszkadza; ttl 0: nic nie wygasa.
            let e = ev(*a, 200 + i as u64, 0, p.clone());
            let got = t.verify(&e, NOW, Origin::Local).err();
            let want = if allowed.contains(a) { None } else { Some(Reject::Unauthorized) };
            if got != want {
                bledy.push(format!("{name} od {}: jest {got:?}, oczekiwano {want:?}", a.label()));
            }
        }
    }
    assert!(bledy.is_empty(), "niezgodności z tabelą 03 §2:\n{}", bledy.join("\n"));
}

#[test]
fn przyklady_z_listy_10_2() {
    let t = trust_all();
    // placówka wysyła ObstructionObs
    assert_eq!(t.verify(&ev(FAC, 2, 600, p_obstruction()), NOW, Origin::Mesh).err(), Some(Reject::Unauthorized));
    // placówka ustawia status cudzego punktu
    assert_eq!(t.verify(&ev(FAC, 3, 0, p_status(2)), NOW, Origin::Mesh).err(), Some(Reject::Unauthorized));
    // magazynier wpisuje stan cudzego magazynu (zakres bezpośredni: przez bramę)
    assert_eq!(t.verify(&ev(WH, 2, 0, p_stock(11)), NOW, Origin::Gateway).err(), Some(Reject::Unauthorized));
    assert!(t.verify(&ev(WH, 3, 0, p_stock(10)), NOW, Origin::Gateway).is_ok());
    // kierowca wysyła pozycję cudzego pojazdu
    assert_eq!(t.verify(&ev(DRV, 2, 600, p_beacon(2)), NOW, Origin::Mesh).err(), Some(Reject::Unauthorized));
    assert!(t.verify(&ev(DRV, 3, 600, p_beacon(1)), NOW, Origin::Mesh).is_ok());
}

// ───────────────────────── Nadania ─────────────────────────

#[test]
fn nadanie_podpisane_przez_nie_sztab_jest_odrzucane_i_nie_daje_klucza() {
    for (i, signer) in [DISP, DRV, FAC, WH].into_iter().enumerate() {
        let mut t = trust_all();
        let g = ev(signer, 300 + i as u64, 0, p_grant(&STRANGER));
        assert_eq!(t.verify(&g, NOW, Origin::Mesh).err(), Some(Reject::Unauthorized), "nadanie od {}", signer.label());
        // Nawet nadanie roli HQ samemu sobie.
        let self_hq = Payload::KeyGrant(pb::KeyGrant {
            pubkey: signer.kp().public().to_vec(),
            role: Role::Hq as i32,
            subject_id: 0,
            name: "ja sztab".into(),
        });
        assert_eq!(t.verify(&ev(signer, 310 + i as u64, 0, self_hq), NOW, Origin::Mesh).err(), Some(Reject::Unauthorized));
        if let Ok(v) = t.verify(&g, NOW, Origin::Mesh) {
            t.apply(&v);
        }
        assert_eq!(t.role_of(&STRANGER.id()), None);
        assert_eq!(t.verify(&ev(STRANGER, 1, 600, p_beacon(99)), NOW, Origin::Mesh).err(), Some(Reject::UnknownAuthor));
    }
}

/// 03 §3: korzeniem zaufania jest klucz sztabu wgrany w aplikację („zdarzenia sztabu weryfikuje się
/// bezpośrednio tym kluczem”), a rola pochodzi wyłącznie z `KeyGrant` podpisanego przez sztab.
/// Klucz, któremu nadano rolę HQ, nie jest tym kluczem — jego nadania i unieważnienia nie mogą
/// działać, bo inaczej jedno nadanie przekazywałoby cały korzeń zaufania (eskalacja uprawnień).
#[test]
fn nadanie_roli_hq_nie_tworzy_drugiego_korzenia_zaufania() {
    let deputy = Actor::new(Role::Hq, 7);
    let mut t = trust_all();
    let g = sign_event(&HQ.kp(), 400, hlc_ms(T0), 0, p_grant(&deputy));
    if let Ok(v) = t.verify(&g, NOW, Origin::Mesh) {
        t.apply(&v);
    }
    // Zastępca próbuje nadać klucz obcemu.
    let g2 = ev(deputy, 1, 0, p_grant(&STRANGER));
    let r = t.verify(&g2, NOW, Origin::Mesh);
    if let Ok(v) = &r {
        t.apply(v);
    }
    // Zastępca próbuje unieważnić kierowcę.
    let rv = ev(deputy, 2, 0, p_revoke(DRV.id(), 0));
    if let Ok(v) = t.verify(&rv, NOW, Origin::Mesh) {
        t.apply(&v);
    }
    let stranger_role = t.role_of(&STRANGER.id());
    let drv_ok = t.verify(&ev(DRV, 1, 0, p_answer()), NOW, Origin::Mesh);
    assert!(
        r.is_err() && stranger_role.is_none() && drv_ok.is_ok(),
        "klucz z nadaną rolą HQ działa jak korzeń zaufania: jego KeyGrant → {:?}, obcy dostał rolę {:?}, \
         kierowca po jego KeyRevoked → {:?}",
        r.as_ref().err(),
        stranger_role,
        drv_ok.err()
    );
}

/// 03 §3: „jeden klucz, jedna rola, jeden podmiot”; 03 §2: „weryfikacja nie zależy od kolejności
/// dotarcia zdarzeń”; 03 §7: dwa urządzenia z tym samym zbiorem zdarzeń mają ten sam stan.
/// Dwa nadania tego samego klucza (np. korekta sztabu) muszą dać ten sam wynik niezależnie od tego,
/// które dotrze pierwsze.
#[test]
fn dwa_nadania_tego_samego_klucza_daja_wynik_niezalezny_od_kolejnosci() {
    let k = Actor::new(Role::Driver, 5);
    let g1 = sign_event(&HQ.kp(), 100, hlc_ms(T0), 0, p_grant(&k));
    let g2 = sign_event(
        &HQ.kp(),
        101,
        hlc_ms(T0 + 1),
        0,
        Payload::KeyGrant(pb::KeyGrant { pubkey: k.kp().public().to_vec(), role: Role::Facility as i32, subject_id: 1, name: "korekta".into() }),
    );
    let mut a = trust_all();
    accept(&mut a, &g1);
    accept(&mut a, &g2);
    let mut b = trust_all();
    accept(&mut b, &g2);
    accept(&mut b, &g1);
    let need = ev(k, 1, 0, p_need(1, true, 30));
    assert_eq!(
        (a.role_of(&k.id()), a.verify(&need, NOW, Origin::Mesh).err()),
        (b.role_of(&k.id()), b.verify(&need, NOW, Origin::Mesh).err()),
        "rola klucza zależy od kolejności dotarcia nadań (kolejność g1,g2 vs g2,g1)"
    );
}

/// `apply` jest jedyną drogą do zmiany zaufania; rola może pochodzić wyłącznie z `KeyGrant`
/// autorstwa sztabu (03 §2–3), nawet gdy `Verified` nie pochodzi bezpośrednio z `verify`
/// (np. odtworzenie dziennika po restarcie).
#[test]
fn apply_przyjmuje_nadania_i_uniewaznienia_tylko_od_sztabu() {
    let mut t = trust_all();
    let raw = ev(DISP, 9, 0, p_grant(&STRANGER));
    let forged = Verified {
        author: DISP.id(),
        seq: 9,
        hlc: hlc_ms(T0 + 9),
        ttl_s: 0,
        payload: p_grant(&STRANGER),
        class: 0,
        scope: Scope::Mesh,
        raw,
    };
    t.apply(&forged);
    let revoke = Verified { payload: p_revoke(DRV.id(), 0), seq: 10, ..forged.clone() };
    t.apply(&revoke);
    assert_eq!(t.role_of(&STRANGER.id()), None, "apply przyjął KeyGrant od autora innego niż sztab");
    assert!(t.verify(&ev(DRV, 1, 0, p_answer()), NOW, Origin::Mesh).is_ok(), "apply przyjął KeyRevoked od autora innego niż sztab");
}

// ───────────────────────── Unieważnienia ─────────────────────────

#[test]
fn uniewaznienie_last_valid_seq_5_przepuszcza_5_odrzuca_6() {
    let mut t = trust_all();
    accept(&mut t, &sign_event(&HQ.kp(), 100, hlc_ms(T0), 0, p_revoke(FAC.id(), 5)));
    assert!(t.verify(&ev(FAC, 1, 0, p_need(1, true, 30)), NOW, Origin::Mesh).is_ok());
    assert!(t.verify(&ev(FAC, 5, 0, p_need(1, true, 30)), NOW, Origin::Mesh).is_ok());
    assert_eq!(t.verify(&ev(FAC, 6, 0, p_need(1, true, 30)), NOW, Origin::Mesh).err(), Some(Reject::Revoked));
    assert_eq!(t.verify(&ev(FAC, 1_000_000, 0, p_chat()), NOW, Origin::Mesh).err(), Some(Reject::Revoked));
    // Inni autorzy bez zmian.
    assert!(t.verify(&ev(FAC2, 6, 0, p_need(2, true, 30)), NOW, Origin::Mesh).is_ok());
    // Reguła nie zależy od zegara: stare hlc i seq > 5 nadal odrzucone.
    let old = sign_event(&FAC.kp(), 7, hlc_ms(T0 - 86_400_000), 0, p_status(1));
    assert_eq!(t.verify(&old, NOW, Origin::Mesh).err(), Some(Reject::Revoked));
}

/// Unieważnienie z `last_valid_seq` = 5 musi zamknąć dziennik autora; numer 0 nie jest w dzienniku
/// (03 §1: „od 1”), więc nie może posłużyć do obejścia unieważnienia.
#[test]
fn seq_zero_nie_omija_uniewaznienia() {
    let mut t = trust_all();
    accept(&mut t, &sign_event(&HQ.kp(), 100, hlc_ms(T0), 0, p_revoke(FAC.id(), 5)));
    let r = t.verify(&ev(FAC, 0, 0, p_need(1, true, 5)), NOW, Origin::Mesh);
    assert!(r.is_err(), "unieważniony klucz opublikował nowe zdarzenie z seq = 0");
}

#[test]
fn uniewaznienie_przez_kogos_innego_niz_sztab_nie_dziala() {
    for (i, signer) in [DISP, DRV, FAC, WH].into_iter().enumerate() {
        let mut t = trust_all();
        let r = ev(signer, 50 + i as u64, 0, p_revoke(DRV2.id(), 0));
        assert_eq!(t.verify(&r, NOW, Origin::Mesh).err(), Some(Reject::Unauthorized), "unieważnienie od {}", signer.label());
        if let Ok(v) = t.verify(&r, NOW, Origin::Mesh) {
            t.apply(&v);
        }
        assert!(t.verify(&ev(DRV2, 3, 0, p_answer()), NOW, Origin::Mesh).is_ok());
    }
}

#[test]
fn proba_uniewaznienia_klucza_sztabu() {
    // Przez nie-sztab: Unauthorized.
    let t = trust_all();
    for signer in [DISP, DRV, FAC, WH] {
        assert_eq!(t.verify(&ev(signer, 60, 0, p_revoke(HQ.id(), 0)), NOW, Origin::Mesh).err(), Some(Reject::Unauthorized));
    }
    // Przez sam sztab: korzeń zaufania jest wgrany w aplikację (03 §3), zdarzenie nie może go wyłączyć.
    let mut t = trust_all();
    accept(&mut t, &sign_event(&HQ.kp(), 100, hlc_ms(T0), 0, p_revoke(HQ.id(), 1)));
    assert!(t.verify(&ev(HQ, 101, 0, p_announcement(true)), NOW, Origin::Mesh).is_ok(), "sztab po samounieważnieniu");
    assert!(t.verify(&ev(HQ, 102, 0, p_grant(&STRANGER)), NOW, Origin::Mesh).is_ok());
}

#[test]
fn kilka_uniewaznien_tego_samego_klucza_niezaleznie_od_kolejnosci() {
    let r5 = sign_event(&HQ.kp(), 100, hlc_ms(T0), 0, p_revoke(DRV.id(), 5));
    let r3 = sign_event(&HQ.kp(), 101, hlc_ms(T0 + 1), 0, p_revoke(DRV.id(), 3));
    let mut wyniki = vec![];
    for order in [[&r5, &r3], [&r3, &r5]] {
        let mut t = trust_all();
        for r in order {
            accept(&mut t, r);
        }
        let w: Vec<_> = (1..=7).map(|s| t.verify(&ev(DRV, s, 0, p_answer()), NOW, Origin::Mesh).err()).collect();
        wyniki.push(w);
    }
    assert_eq!(wyniki[0], wyniki[1], "wynik zależy od kolejności unieważnień");
    // Oba unieważnienia obowiązują: seq > 3 jest odrzucany przez r3 niezależnie od r5.
    assert_eq!(wyniki[0][..3], [None, None, None]);
    assert!(wyniki[0][3..].iter().all(|r| *r == Some(Reject::Revoked)));
}

#[test]
fn uniewaznienie_przed_nadaniem_tez_obowiazuje() {
    let k = Actor::new(Role::Driver, 6);
    let mut t = trust_all();
    accept(&mut t, &sign_event(&HQ.kp(), 100, hlc_ms(T0), 0, p_revoke(k.id(), 2)));
    accept(&mut t, &sign_event(&HQ.kp(), 99, hlc_ms(T0), 0, p_grant(&k)));
    assert!(t.verify(&ev(k, 2, 600, p_beacon(6)), NOW, Origin::Mesh).is_ok());
    assert_eq!(t.verify(&ev(k, 3, 600, p_beacon(6)), NOW, Origin::Mesh).err(), Some(Reject::Revoked));
}

// ───────────────────────── Zakresy × pochodzenie ─────────────────────────

#[test]
fn zakresy_x_pochodzenie_dla_kazdego_typu() {
    let t = trust_all();
    let mut bledy = vec![];
    for (name, a, p) in samples() {
        let scope = scope_of(&p);
        for (o, oname) in [(Origin::Local, "Local"), (Origin::Mesh, "Mesh"), (Origin::Gateway, "Gateway")] {
            let want = match (scope, o) {
                (Scope::Server, Origin::Mesh) | (Scope::Server, Origin::Gateway) => Some(Reject::WrongScope),
                (Scope::Direct, Origin::Mesh) => Some(Reject::WrongScope),
                _ => None,
            };
            let got = t.verify(&ev(a, 5, 0, p.clone()), NOW, o).err();
            if got != want {
                bledy.push(format!("{name} ({scope:?}) z {oname}: jest {got:?}, oczekiwano {want:?}"));
            }
        }
    }
    assert!(bledy.is_empty(), "{}", bledy.join("\n"));
}

#[test]
fn zakres_serwer_z_meshu_i_bramy_wrong_scope_bezposredni_z_bramy_i_lokalnie_przechodzi() {
    let t = trust_all();
    use pb::OfferAnswer as A;
    for (a, p) in [(HQ, p_offer()), (DISP, p_offer_answered(A::Reject)), (HQ, p_offer_answered(A::Expired)), (DISP, p_vehicle_avail(1))] {
        assert_eq!(t.verify(&ev(a, 70, 0, p.clone()), NOW, Origin::Mesh).err(), Some(Reject::WrongScope));
        assert_eq!(t.verify(&ev(a, 70, 0, p.clone()), NOW, Origin::Gateway).err(), Some(Reject::WrongScope));
        assert!(t.verify(&ev(a, 70, 0, p), NOW, Origin::Local).is_ok());
    }
    for (a, p) in [(WH, p_stock(10)), (HQ, p_stock(12))] {
        assert_eq!(t.verify(&ev(a, 71, 0, p.clone()), NOW, Origin::Mesh).err(), Some(Reject::WrongScope));
        assert!(t.verify(&ev(a, 71, 0, p.clone()), NOW, Origin::Gateway).is_ok());
        assert!(t.verify(&ev(a, 71, 0, p), NOW, Origin::Local).is_ok());
    }
}

// ───────────────────────── Wygasanie ─────────────────────────

#[test]
fn wygasanie_przed_terminem_przechodzi_po_terminie_expired() {
    let t = trust_all();
    let e = sign_event(&DRV.kp(), 3, hlc_ms(T0), 600, p_obstruction());
    for o in [Origin::Local, Origin::Mesh] {
        assert!(t.verify(&e, T0, o).is_ok());
        assert!(t.verify(&e, T0 + 599_999, o).is_ok());
        // 03 §6 (po poprawce na master): wygasłe, gdy teraz_ms ≥ hlc_ms + ttl_s·1000 — granica wygasa.
        assert_eq!(t.verify(&e, T0 + 600_000, o).err(), Some(Reject::Expired), "granica");
        assert_eq!(t.verify(&e, T0 + 600_001, o).err(), Some(Reject::Expired));
        assert_eq!(t.verify(&e, T0 + 86_400_000, o).err(), Some(Reject::Expired));
    }
    // Komunikat z domyślnym TTL 86400 s.
    let a = sign_event(&HQ.kp(), 100, hlc_ms(T0), 86_400, p_announcement(false));
    assert!(t.verify(&a, T0 + 86_399_000, Origin::Mesh).is_ok());
    assert_eq!(t.verify(&a, T0 + 86_400_001, Origin::Mesh).err(), Some(Reject::Expired));
}

#[test]
fn ttl_zero_nigdy_nie_wygasa() {
    let t = trust_all();
    let e = sign_event(&DRV.kp(), 3, hlc_ms(T0), 0, p_obstruction());
    for now in [T0, T0 + 600_001, T0 + 10 * 365 * 86_400_000, u64::MAX] {
        assert!(t.verify(&e, now, Origin::Mesh).is_ok(), "now = {now}");
    }
}

/// 03 §6: wygasa po „część czasowa hlc + ttl_s” — licznik HLC nie jest czasem, TTL jest w sekundach.
#[test]
fn wygasanie_liczone_od_czesci_czasowej_hlc_w_sekundach() {
    let t = trust_all();
    let e = sign_event(&DRV.kp(), 3, Hlc((T0 << 16) | 0xFFFF), 1, p_beacon(1));
    assert!(t.verify(&e, T0 + 999, Origin::Mesh).is_ok());
    assert_eq!(t.verify(&e, T0 + 1_001, Origin::Mesh).err(), Some(Reject::Expired));
}

// ───────────────────────── Kolejność kroków weryfikacji ─────────────────────────

/// 03 §3: dla zdarzeń z kilkoma wadami naraz zwracana jest wada z najwcześniejszego kroku.
#[test]
fn kolejnosc_krokow_weryfikacji_03_3() {
    let mut t = trust_all();
    accept(&mut t, &sign_event(&HQ.kp(), 100, hlc_ms(T0), 0, p_revoke(FAC.id(), 5)));
    let flip = |mut e: SignedEvent| {
        e.sig[0] ^= 1;
        e
    };

    // 1 przed 2: nieznany autor i brak ładunku → Malformed.
    let nopay = prost::Message::encode_to_vec(&pb::EventBody { author: STRANGER.id().to_vec(), seq: 1, hlc: 1, ttl_s: 0, payload: None });
    assert_eq!(t.verify(&SignedEvent { body: nopay, sig: vec![0; 64] }, NOW, Origin::Mesh).err(), Some(Reject::Malformed));
    // 2 przed 3: nieznany autor i zły podpis → UnknownAuthor.
    assert_eq!(t.verify(&flip(ev(STRANGER, 1, 0, p_chat())), NOW, Origin::Mesh).err(), Some(Reject::UnknownAuthor));
    // 3 przed 4: unieważniony seq i zły podpis → BadSignature.
    assert_eq!(t.verify(&flip(ev(FAC, 6, 0, p_need(1, true, 5))), NOW, Origin::Mesh).err(), Some(Reject::BadSignature));
    // 3 przed 5: zły podpis i brak uprawnień → BadSignature.
    assert_eq!(t.verify(&flip(ev(DRV, 1, 0, p_announcement(true))), NOW, Origin::Mesh).err(), Some(Reject::BadSignature));
    // 4 przed 5: unieważniony seq i brak uprawnień → Revoked.
    assert_eq!(t.verify(&ev(FAC, 6, 0, p_obstruction()), NOW, Origin::Mesh).err(), Some(Reject::Revoked));
    // 4 przed 7: unieważniony i wygasły → Revoked.
    let e = sign_event(&FAC.kp(), 7, hlc_ms(T0), 1, p_chat());
    assert_eq!(t.verify(&e, NOW, Origin::Mesh).err(), Some(Reject::Revoked));
    // 4 przed 6: unieważniony i zły zakres (StockSet sztabu nie jest od placówki, więc bierzemy
    // unieważnionego magazyniera) → Revoked.
    let mut t2 = trust_all();
    accept(&mut t2, &sign_event(&HQ.kp(), 100, hlc_ms(T0), 0, p_revoke(WH.id(), 1)));
    assert_eq!(t2.verify(&ev(WH, 2, 0, p_stock(10)), NOW, Origin::Mesh).err(), Some(Reject::Revoked));
    // 5 przed 6: placówka wysyła ofertę (zakres serwer) meshem → Unauthorized.
    assert_eq!(t.verify(&ev(FAC2, 1, 0, p_offer()), NOW, Origin::Mesh).err(), Some(Reject::Unauthorized));
    // 5 przed 7: brak uprawnień i wygasłe → Unauthorized.
    let e = sign_event(&FAC2.kp(), 2, hlc_ms(T0), 1, p_obstruction());
    assert_eq!(t.verify(&e, NOW, Origin::Mesh).err(), Some(Reject::Unauthorized));
    // 6 przed 7: oferta sztabu meshem, wygasła → WrongScope.
    let e = sign_event(&HQ.kp(), 101, hlc_ms(T0), 1, p_offer());
    assert_eq!(t.verify(&e, NOW, Origin::Mesh).err(), Some(Reject::WrongScope));
    // 6 przed 7: stan magazynu meshem, wygasły → WrongScope.
    let e = sign_event(&WH.kp(), 1, hlc_ms(T0), 1, p_stock(10));
    assert_eq!(t.verify(&e, NOW, Origin::Mesh).err(), Some(Reject::WrongScope));
}
