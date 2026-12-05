//! Testy odbiorcze R4 na scenariuszach (10 §2 „R4 — planista”): przeliczenie po odmowie,
//! kara za zmianę, pilność, powody nieprzydzielenia, dalszy magazyn, wyjaśnienia, przypadki brzegowe.

mod common;

use common::*;
use std::collections::BTreeSet;
use sz_planner::*;

fn sprawdz_poprawnosc(opis: &str, p: &Problem, plan: &Plan) {
    let mut e = naruszenia_twarde(p, plan);
    e.extend(naruszenia_zamrozenia(p, plan));
    e.extend(niespojnosci(p, plan));
    assert!(e.is_empty(), "{opis}: {}", e.join("\n"));
}

fn nazwa_przewoznika(p: &Problem, c: u32) -> String {
    p.vehicles.iter().find(|v| v.carrier_id == c).map(|v| v.carrier_name.clone()).unwrap_or_default()
}

// ---------------------------------------------------------------------------------------------
// 2. Przeliczenie po odmowie
// ---------------------------------------------------------------------------------------------

struct Odmowa {
    p1: Problem,
    ofiara: String,
    odmowil: u32,
}

/// Plan poprzedni → połowa przydziałów zaakceptowana (zamrożona z `committed`), reszta to
/// podpowiedzi (`prev`); jedno zlecenie odrzucone przez spedytora: `banned_carriers`, `prev` puste (04 §5).
fn scenariusz_odmowy(seed: u64) -> Odmowa {
    let mut los = Los::new(77_000 + seed);
    let mut o = Opcje::zwykle(6, 14, 3);
    o.poj = (25, 40);
    o.zapas = (60, 100);
    o.ilosc = (1, 6);
    o.gotowosc_pozniej = 0.0;
    let mut p0 = instancja(&mut los, &o);
    p0.params = parametry(seed, 40);
    let plan0 = solve(&p0);
    let ofiara = plan0.items[los.zakres(0, plan0.items.len() as u64) as usize].clone();
    let mut p1 = p0.clone();
    p1.params = parametry(seed + 1, 150);
    let mut w_comm = BTreeSet::new();
    for it in &plan0.items {
        if it.order_key == ofiara.order_key {
            continue;
        }
        let f = Fixed { vehicle_id: it.vehicle_id, source_site: it.source_site };
        let o = p1.orders.iter_mut().find(|o| o.key == it.order_key).unwrap();
        if los.szansa(0.5) {
            o.frozen = Some(f);
            w_comm.insert(it.order_key.clone());
        } else {
            o.prev = Some(f);
        }
    }
    for r in &plan0.routes {
        let v = p1.vehicles.iter_mut().find(|v| v.id == r.vehicle_id).unwrap();
        v.committed = r.stops.iter().filter(|s| w_comm.contains(&s.order_key)).cloned().collect();
    }
    let o = p1.orders.iter_mut().find(|o| o.key == ofiara.order_key).unwrap();
    o.banned_carriers.push(ofiara.carrier_id);
    o.prev = None;
    Odmowa { p1, ofiara: ofiara.order_key, odmowil: ofiara.carrier_id }
}

/// Liczba zleceń wolnych z `prev`, które w planie nie zostały w poprzednim pojeździe.
fn zmiany_wolnych(p: &Problem, plan: &Plan) -> usize {
    p.orders
        .iter()
        .filter(|o| o.frozen.is_none() && !o.onboard)
        .filter_map(|o| o.prev.map(|f| (o, f)))
        .filter(|(o, f)| pozycja(plan, &o.key).map_or(true, |it| it.vehicle_id != f.vehicle_id))
        .count()
}

/// 10 §2 R4, punkt 2: odrzucone zlecenie trafia do innego przewoźnika; żadne zamrożone się nie
/// zmienia; wyjaśnienie „X odmówił; zaakceptowane trasy bez zmian” (04 §6).
#[test]
fn przeliczenie_po_odmowie_inny_przewoznik_i_zamrozone_bez_zmian() {
    for seed in 0..20u64 {
        let x = scenariusz_odmowy(seed);
        let plan = solve(&x.p1);
        sprawdz_poprawnosc(&format!("seed {seed}"), &x.p1, &plan);
        let it = pozycja(&plan, &x.ofiara).unwrap_or_else(|| {
            panic!("seed {seed}: odrzucone zlecenie nieprzydzielone: {:?}", powod(&plan, &x.ofiara))
        });
        assert_ne!(it.carrier_id, x.odmowil, "seed {seed}: zlecenie wróciło do przewoźnika, który odmówił");
        assert_eq!(it.why_spec.code, WhyKind::AfterRefusal, "seed {seed}: {:?}", it.why_spec);
        assert_eq!(it.why_spec.refused_carrier_id, x.odmowil, "seed {seed}");
        let nazwa = nazwa_przewoznika(&x.p1, x.odmowil);
        assert!(it.why.contains(&format!("{nazwa} odmówił")), "seed {seed}: „{}”", it.why);
    }
}

/// 10 §2 R4, punkt 2 (część trzecia): liczba zmian zleceń wolnych nie większa niż w rozwiązaniu
/// bez kary za zmianę (γ = γ₂ = 0).
#[test]
fn po_odmowie_kara_za_zmiane_nie_zwieksza_liczby_zmian() {
    let mut bledy = Vec::new();
    let (mut suma_z, mut suma_bez) = (0, 0);
    for seed in 0..20u64 {
        let x = scenariusz_odmowy(seed);
        let z_kara = solve(&x.p1);
        let mut bez = x.p1.clone();
        bez.params.gamma = 0.0;
        bez.params.gamma2 = 0.0;
        let bez_kary = solve(&bez);
        let (a, b) = (zmiany_wolnych(&x.p1, &z_kara), zmiany_wolnych(&bez, &bez_kary));
        suma_z += a;
        suma_bez += b;
        if a > b {
            bledy.push(format!("seed {seed}: z karą {a} zmian, bez kary {b}"));
        }
    }
    assert!(bledy.is_empty(), "{}", bledy.join("\n"));
    eprintln!("zmiany zleceń wolnych: z karą {suma_z}, bez kary {suma_bez}");
}

// ---------------------------------------------------------------------------------------------
// 3. Kara za zmianę
// ---------------------------------------------------------------------------------------------

/// Dwa pojazdy, jedno zlecenie (w = 10). K8 dojeżdża do magazynu o `dodatkowe_min` dłużej niż K4.
/// Różnica J między K8 a K4 = β·Δ + α·w·Δ = 1,5·Δ.
fn dwa_pojazdy(dodatkowe_min: u32, ten_sam_przewoznik: bool, prev_k8: bool) -> Problem {
    // 0 W1, 1 cel, 2 start K4, 3 start K8
    let d = 60 * dodatkowe_min;
    let m = macierz_sym(4, &[(0, 1, 900), (0, 2, 600), (0, 3, 600 + d), (1, 2, 1200), (1, 3, 1200 + d), (2, 3, 100)]);
    let (c8, n8) = if ten_sam_przewoznik { (1, "SpedPol") } else { (2, "TransMaz") };
    let mut o = zlecenie("need:a-1", 0, 5, 1, TERAZ + 4 * 3600, 10.0);
    if prev_k8 {
        o.prev = Some(Fixed { vehicle_id: 8, source_site: 7 });
    }
    Problem {
        now_s: TERAZ,
        vehicles: vec![pojazd(4, 1, "K4", "SpedPol", 10, 2), pojazd(8, c8, "K8", n8, 10, 3)],
        orders: vec![o],
        sources: vec![zrodlo(7, "W1", 0, 0, 20)],
        travel_s: m,
        params: parametry(3, 50),
    }
}

/// 10 §2 R4, punkt 3: przy dwóch prawie równoważnych pojazdach zostaje pojazd z `prev`.
#[test]
fn kara_za_zmiane_zostaje_pojazd_z_prev() {
    for ten_sam in [true, false] {
        let p = dwa_pojazdy(1, ten_sam, true);
        let plan = solve(&p);
        sprawdz_poprawnosc("prev K8", &p, &plan);
        let it = pozycja(&plan, "need:a-1").expect("przydzielone");
        assert_eq!(it.vehicle_id, 8, "ten sam przewoźnik = {ten_sam}: pojazd z prev powinien zostać");
        assert_eq!(it.change, Change::Kept);
        assert_eq!(it.why_spec.code, WhyKind::Unchanged);
        assert!(it.why.contains("bez zmian względem poprzedniego planu"), "„{}”", it.why);
    }
}

/// 10 §2 R4, punkt 3: bez `prev` wynik może być dowolnym z dwóch pojazdów.
#[test]
fn bez_prev_dowolny_z_dwoch_pojazdow() {
    let p = dwa_pojazdy(1, false, false);
    let plan = solve(&p);
    sprawdz_poprawnosc("bez prev", &p, &plan);
    let it = pozycja(&plan, "need:a-1").expect("przydzielone");
    assert!(it.vehicle_id == 4 || it.vehicle_id == 8);
    assert_eq!(it.change, Change::New);
}

/// 04 §3: kara γ = 60 za zmianę pojazdu i γ₂ = 120 dodatkowo za zmianę przewoźnika.
/// Przy różnicy kosztu 150 (Δ = 100 min): ten sam przewoźnik → zmiana (150 > 60),
/// inny przewoźnik → zostaje (150 < 180).
#[test]
fn kara_za_zmiane_ma_wagi_gamma_i_gamma2() {
    let p = dwa_pojazdy(100, true, true);
    let plan = solve(&p);
    sprawdz_poprawnosc("Δ100, ten sam przewoźnik", &p, &plan);
    let it = pozycja(&plan, "need:a-1").unwrap();
    assert_eq!(it.vehicle_id, 4, "zysk 150 > γ = 60: zlecenie powinno zmienić pojazd");
    assert_eq!(it.change, Change::Moved);

    let p = dwa_pojazdy(100, false, true);
    let plan = solve(&p);
    sprawdz_poprawnosc("Δ100, inny przewoźnik", &p, &plan);
    let it = pozycja(&plan, "need:a-1").unwrap();
    assert_eq!(it.vehicle_id, 8, "zysk 150 < γ + γ₂ = 180: zlecenie powinno zostać");
}

// ---------------------------------------------------------------------------------------------
// 5. Pilność
// ---------------------------------------------------------------------------------------------

/// Jeden pojazd o pojemności 10, dwa zlecenia po 8 j.ł. (mieści się jedno naraz).
/// Cel normalnego leży „po drodze”, cel krytycznego dalej; krytyczne ma termin za 30 min.
fn krytyczne_i_normalne(zapas: u32) -> Problem {
    // 0 W1, 1 cel normalnego (blisko), 2 cel krytycznego (dalej), 3 start
    let m = macierz_sym(4, &[(0, 1, 300), (0, 2, 1200), (1, 2, 1300), (3, 0, 60), (3, 1, 300), (3, 2, 1200)]);
    Problem {
        now_s: TERAZ,
        vehicles: vec![pojazd(5, 1, "K5", "SpedPol", 10, 3)],
        orders: vec![
            zlecenie("order:2", 0, 8, 1, TERAZ + 10 * 3600, 10.0),
            zlecenie("need:k-1", 0, 8, 2, TERAZ + 30 * 60, 100.0),
        ],
        sources: vec![zrodlo(7, "W1", 0, 0, zapas)],
        travel_s: m,
        params: parametry(5, 100),
    }
}

/// 10 §2 R4, punkt 5: zlecenie krytyczne obsłużone przed normalnym, gdy pojemność starcza na jedno.
#[test]
fn krytyczne_przed_normalnym_gdy_pojemnosc_na_jedno() {
    let p = krytyczne_i_normalne(100);
    let plan = solve(&p);
    sprawdz_poprawnosc("krytyczne", &p, &plan);
    let k = pozycja(&plan, "need:k-1").expect("krytyczne przydzielone");
    let n = pozycja(&plan, "order:2").expect("normalne przydzielone");
    assert!(k.eta_delivery_s < n.eta_delivery_s, "krytyczne dostarczone {} po normalnym {}", k.eta_delivery_s, n.eta_delivery_s);
    assert_eq!(k.late_min, 0.0, "krytyczne zdąży przed terminem, jeśli jedzie pierwsze");
}

/// Wariant: towaru starcza na jedno zlecenie — dostaje je krytyczne, normalne czeka z powodem.
#[test]
fn krytyczne_wygrywa_gdy_towaru_na_jedno() {
    let p = krytyczne_i_normalne(8);
    let plan = solve(&p);
    sprawdz_poprawnosc("towar na jedno", &p, &plan);
    assert!(pozycja(&plan, "need:k-1").is_some(), "krytyczne powinno być przydzielone");
    assert_eq!(powod(&plan, "order:2"), Some(POWOD_BRAK_TOWARU));
}

// ---------------------------------------------------------------------------------------------
// 6. Powody nieprzydzielenia
// ---------------------------------------------------------------------------------------------

fn jedno_zlecenie(qty: u32, zrodla: Vec<SourceIn>, poj: u32) -> Problem {
    // 0 W1, 1 W2, 2 cel, 3 start K1, 4 start K2
    let m = macierz_sym(
        5,
        &[(0, 1, 900), (0, 2, 600), (0, 3, 300), (0, 4, 500), (1, 2, 700), (1, 3, 800), (1, 4, 400), (2, 3, 700), (2, 4, 650), (3, 4, 450)],
    );
    Problem {
        now_s: TERAZ,
        vehicles: vec![pojazd(1, 1, "K1", "SpedPol", poj, 3), pojazd(2, 2, "K2", "TransMaz", poj, 4)],
        orders: vec![zlecenie("need:z-1", 0, qty, 2, TERAZ + 3 * 3600, 30.0)],
        sources: zrodla,
        travel_s: m,
        params: parametry(9, 50),
    }
}

/// 10 §2 R4, punkt 6: brak towaru → `unassigned` z powodem „Brak towaru w magazynach”.
#[test]
fn brak_towaru_powod() {
    let przypadki = [
        ("produkt nieobecny w żadnym magazynie", vec![zrodlo(11, "W1", 0, 1, 50)]),
        ("za mało w jedynym magazynie", vec![zrodlo(11, "W1", 0, 0, 4)]),
        ("towar rozproszony (bez dzielenia zlecenia)", vec![zrodlo(11, "W1", 0, 0, 4), zrodlo(12, "W2", 1, 0, 4)]),
        ("brak źródeł", vec![]),
    ];
    for (opis, zr) in przypadki {
        let p = jedno_zlecenie(6, zr, 20);
        let plan = solve(&p);
        sprawdz_poprawnosc(opis, &p, &plan);
        assert_eq!(powod(&plan, "need:z-1"), Some(POWOD_BRAK_TOWARU), "{opis}");
    }
}

/// 10 §2 R4, punkt 6: brak pojemności → inny powód niż brak towaru (04 §6: „Brak wolnej pojemności przed terminem”).
#[test]
fn brak_pojemnosci_inny_powod() {
    let p = jedno_zlecenie(30, vec![zrodlo(11, "W1", 0, 0, 100)], 20);
    let plan = solve(&p);
    sprawdz_poprawnosc("brak pojemności", &p, &plan);
    let r = powod(&plan, "need:z-1").expect("zlecenie ponad pojemność musi być nieprzydzielone");
    assert_ne!(r, POWOD_BRAK_TOWARU);
    assert_eq!(r, POWOD_BRAK_POJEMNOSCI);
}

/// 04 §6: wszyscy przewoźnicy odmówili → „Wszyscy przewoźnicy odmówili”.
#[test]
fn wszyscy_odmowili_powod() {
    let mut p = jedno_zlecenie(3, vec![zrodlo(11, "W1", 0, 0, 100)], 20);
    p.orders[0].banned_carriers = vec![1, 2];
    let plan = solve(&p);
    sprawdz_poprawnosc("odmowy", &p, &plan);
    assert_eq!(powod(&plan, "need:z-1"), Some(POWOD_ODMOWY));
}

// ---------------------------------------------------------------------------------------------
// 7. Dalszy magazyn
// ---------------------------------------------------------------------------------------------

/// W1 (site 21) blisko pojazdów i celu, W2 (site 22) daleko. W1 ma `blizszy` j.ł. produktu 0.
fn dalszy_magazyn(blizszy: u32) -> Problem {
    // 0 W1, 1 W2, 2 cel, 3 start K1, 4 start K2
    let m = macierz_sym(
        5,
        &[(0, 1, 2400), (0, 2, 300), (0, 3, 300), (0, 4, 400), (1, 2, 1800), (1, 3, 1800), (1, 4, 1700), (2, 3, 500), (2, 4, 600), (3, 4, 200)],
    );
    Problem {
        now_s: TERAZ,
        vehicles: vec![pojazd(1, 1, "K1", "SpedPol", 10, 3), pojazd(2, 2, "K2", "TransMaz", 10, 4)],
        orders: vec![zlecenie("need:d-1", 0, 5, 2, TERAZ + 6 * 3600, 30.0)],
        sources: vec![zrodlo(21, "W1", 0, 0, blizszy), zrodlo(21, "W1", 0, 1, 50), zrodlo(22, "W2", 1, 0, 37)],
        travel_s: m,
        params: parametry(11, 50),
    }
}

/// 10 §2 R4, punkt 7: bliższy magazyn bez towaru → dalszy; dopisek „towar z W2” bez ilości (04 §6).
#[test]
fn dalszy_magazyn_gdy_blizszy_bez_towaru() {
    for blizszy in [0, 3] {
        let p = dalszy_magazyn(blizszy);
        let plan = solve(&p);
        sprawdz_poprawnosc("dalszy magazyn", &p, &plan);
        let it = pozycja(&plan, "need:d-1").expect("przydzielone");
        assert_eq!(it.source_site, 22, "W1 ma {blizszy} < 5: towar musi być z W2");
        assert!(it.why_spec.far_source, "{:?}", it.why_spec);
        assert!(it.why.contains("towar z W2"), "„{}”", it.why);
        assert!(!it.why.contains("37"), "zdanie nie może zdradzać stanu magazynu: „{}”", it.why);
    }
}

/// Kontrola: bliższy magazyn ma towar → bierze z niego, bez dopisku.
#[test]
fn blizszy_magazyn_z_towarem_bez_dopisku() {
    let p = dalszy_magazyn(50);
    let plan = solve(&p);
    sprawdz_poprawnosc("bliższy magazyn", &p, &plan);
    let it = pozycja(&plan, "need:d-1").expect("przydzielone");
    assert_eq!(it.source_site, 21);
    assert!(!it.why_spec.far_source);
    assert!(!it.why.contains("towar z"), "„{}”", it.why);
}

// ---------------------------------------------------------------------------------------------
// 10. Wyjaśnienia
// ---------------------------------------------------------------------------------------------

fn bledy_wyjasnien(opis: &str, p: &Problem, plan: &Plan) -> Vec<String> {
    let mut e = Vec::new();
    for it in &plan.items {
        let v = p.vehicles.iter().find(|v| v.id == it.vehicle_id).unwrap();
        let n = it.why.chars().count();
        if it.why.trim().is_empty() || n > 120 {
            e.push(format!("{opis} {}: długość {n}: „{}”", it.order_key, it.why));
        }
        if !it.why.contains(&v.name) {
            e.push(format!("{opis} {}: brak nazwy pojazdu {}: „{}”", it.order_key, v.name, it.why));
        }
        let z_kodow = zdanie_z_kodow(p, it);
        if z_kodow != it.why {
            e.push(format!("{opis} {}: render_why „{}” != why „{}”", it.order_key, z_kodow, it.why));
        }
        let s = &it.why_spec;
        let alt = p.vehicles.iter().find(|x| x.id == s.alt_vehicle_id).map_or("", |x| x.name.as_str());
        let zr = p.sources.iter().find(|x| x.site_id == s.source_site).map_or("", |x| x.name.as_str());
        let oczekiwane = match s.code {
            WhyKind::Fastest if s.delta_min > 0 => Some(format!("dostawa o {} min szybciej niż {alt}", s.delta_min)),
            WhyKind::OnlyCapacity => Some(format!("jedyny pojazd z wolną pojemnością {} j.ł.", s.free_units)),
            WhyKind::AfterRefusal => Some(format!("{} odmówił; zaakceptowane trasy bez zmian", nazwa_przewoznika(p, s.refused_carrier_id))),
            WhyKind::Unchanged => Some("bez zmian względem poprzedniego planu".to_string()),
            _ => None,
        };
        if let Some(fr) = oczekiwane {
            if !it.why.contains(&fr) && n < 120 {
                e.push(format!("{opis} {}: brak fragmentu szablonu „{fr}”: „{}”", it.order_key, it.why));
            }
        }
        if s.far_source && s.code != WhyKind::Unchanged && !it.why.contains(&format!("towar z {zr}")) && n < 120 {
            e.push(format!("{opis} {}: brak dopisku „towar z {zr}”: „{}”", it.order_key, it.why));
        }
    }
    e
}

/// 10 §2 R4, punkt 10: wyjaśnienie niepuste, ≤ 120 znaków, zawiera nazwę pojazdu;
/// `render_why(why_spec, nazwy)` odtwarza to samo zdanie co `why` (04 §6).
#[test]
fn wyjasnienia_niepuste_krotkie_z_nazwa_pojazdu_i_zgodne_z_kodami() {
    let mut e = Vec::new();
    let mut rodzaje = BTreeSet::new();
    for seed in 0..50u64 {
        let x = instancja_przyrostowa(seed);
        let plan = solve(&x.p1);
        rodzaje.extend(plan.items.iter().map(|i| format!("{:?}", i.why_spec.code)));
        e.extend(bledy_wyjasnien(&format!("przyrostowa {seed}"), &x.p1, &plan));
    }
    for seed in 0..10u64 {
        let x = scenariusz_odmowy(seed);
        let plan = solve(&x.p1);
        rodzaje.extend(plan.items.iter().map(|i| format!("{:?}", i.why_spec.code)));
        e.extend(bledy_wyjasnien(&format!("odmowa {seed}"), &x.p1, &plan));
    }
    assert!(rodzaje.len() >= 4, "za mało rodzajów wyjaśnień w próbie: {rodzaje:?}");
    assert!(e.is_empty(), "błędy wyjaśnień ({}):\n{}", e.len(), e.join("\n"));
}

/// Długie nazwy: zdanie nadal ≤ 120 znaków i zaczyna się od nazwy pojazdu.
#[test]
fn wyjasnienie_przy_dlugich_nazwach() {
    let mut p = dalszy_magazyn(0);
    p.vehicles[0].name = "Ciężarówka sanitarna numer 1 z Pragi".into();
    p.vehicles[0].carrier_name = "Przedsiębiorstwo Transportowo-Spedycyjne Mazowsze Logistyka i Dystrybucja Sp. z o.o.".into();
    p.vehicles[1].name = "Ciężarówka sanitarna numer 2 z Woli".into();
    p.vehicles[1].carrier_name = "Ogólnopolska Spółdzielnia Przewozów Ratunkowych i Humanitarnych".into();
    p.sources[2].name = "Magazyn Centralny Rezerw Strategicznych Żerań".into();
    let plan = solve(&p);
    let e = bledy_wyjasnien("długie nazwy", &p, &plan);
    assert!(e.is_empty(), "{}", e.join("\n"));
}

// ---------------------------------------------------------------------------------------------
// Zamrożenie — przypadek pojedynczy
// ---------------------------------------------------------------------------------------------

/// Zlecenie odebrane (`onboard`) i zamrożone, bez przystanku w `committed`: wynik ma zachować
/// pojazd i magazyn z `frozen` (04 §5), także w `ItemOut.source_site`.
#[test]
fn zamrozone_onboard_bez_committed_zachowuje_magazyn() {
    let mut p = dalszy_magazyn(50);
    p.orders[0].onboard = true;
    p.orders[0].frozen = Some(Fixed { vehicle_id: 2, source_site: 22 });
    let plan = solve(&p);
    let e = naruszenia_twarde(&p, &plan);
    assert!(e.is_empty(), "{}", e.join("\n"));
    let it = pozycja(&plan, "need:d-1").expect("zamrożone zlecenie w pojeździe musi zostać w planie");
    assert_eq!(it.vehicle_id, 2);
    assert_eq!(it.source_site, 22, "ItemOut.source_site zamrożonego zlecenia: {:?}", it);
}

// ---------------------------------------------------------------------------------------------
// 12. Przypadki brzegowe
// ---------------------------------------------------------------------------------------------

#[test]
fn brzeg_pusty_problem() {
    let p = Problem { now_s: TERAZ, vehicles: vec![], orders: vec![], sources: vec![], travel_s: vec![], params: parametry(1, 10) };
    let plan = solve(&p);
    assert!(plan.items.is_empty() && plan.unassigned.is_empty());
    assert_eq!(plan.cost, 0.0);
}

#[test]
fn brzeg_zero_zlecen() {
    let mut p = dalszy_magazyn(10);
    p.orders.clear();
    let plan = solve(&p);
    sprawdz_poprawnosc("zero zleceń", &p, &plan);
    assert!(plan.items.is_empty() && plan.unassigned.is_empty());
    assert!(plan.routes.iter().all(|r| r.stops.is_empty()));
}

#[test]
fn brzeg_zero_pojazdow() {
    let mut p = dalszy_magazyn(10);
    p.vehicles.clear();
    let plan = solve(&p);
    sprawdz_poprawnosc("zero pojazdów", &p, &plan);
    assert!(plan.items.is_empty());
    assert_eq!(plan.unassigned.len(), 1);
    assert!(!plan.unassigned[0].reason.is_empty());
}

#[test]
fn brzeg_wszystkie_zamrozone() {
    for seed in 0..10u64 {
        let x = scenariusz_odmowy(300 + seed);
        let mut p = x.p1.clone();
        // Zamrażamy wszystko, co jest w planie przeliczenia; resztę usuwamy.
        let plan1 = solve(&p);
        let w: BTreeSet<String> = plan1.items.iter().map(|i| i.order_key.clone()).collect();
        p.orders.retain(|o| w.contains(&o.key));
        for it in &plan1.items {
            let o = p.orders.iter_mut().find(|o| o.key == it.order_key).unwrap();
            o.frozen = Some(Fixed { vehicle_id: it.vehicle_id, source_site: it.source_site });
            o.prev = None;
            o.banned_carriers.clear();
        }
        for r in &plan1.routes {
            p.vehicles.iter_mut().find(|v| v.id == r.vehicle_id).unwrap().committed = r.stops.clone();
        }
        let plan = solve(&p);
        sprawdz_poprawnosc(&format!("wszystkie zamrożone {seed}"), &p, &plan);
        assert_eq!(plan.items.len(), p.orders.len());
        // Nic do optymalizacji: trasy dokładnie jak na wejściu.
        for r in &plan.routes {
            let v = p.vehicles.iter().find(|v| v.id == r.vehicle_id).unwrap();
            let a: Vec<_> = r.stops.iter().map(|s| (&s.order_key, s.kind)).collect();
            let b: Vec<_> = v.committed.iter().map(|s| (&s.order_key, s.kind)).collect();
            assert_eq!(a, b, "seed {seed}: pojazd {}", v.id);
        }
    }
}

#[test]
fn brzeg_pusty_magazyn() {
    let mut p = dalszy_magazyn(0);
    for s in p.sources.iter_mut() {
        s.available = 0;
    }
    let plan = solve(&p);
    sprawdz_poprawnosc("pusty magazyn", &p, &plan);
    assert_eq!(powod(&plan, "need:d-1"), Some(POWOD_BRAK_TOWARU));
}

#[test]
fn brzeg_gotowosc_w_przyszlosci_i_w_przeszlosci() {
    let mut p = dalszy_magazyn(50);
    p.vehicles[0].ready_s = TERAZ + 2 * 3600;
    p.vehicles[1].ready_s = TERAZ - 3600;
    p.orders.push(zlecenie("order:2", 0, 2, 2, TERAZ + 5 * 3600, 10.0));
    let plan = solve(&p);
    sprawdz_poprawnosc("ready_s", &p, &plan);
    for r in &plan.routes {
        let v = p.vehicles.iter().find(|v| v.id == r.vehicle_id).unwrap();
        if let Some(s) = r.stops.first() {
            assert!(s.eta_s >= v.ready_s.max(TERAZ), "pojazd {} rusza przed gotowością", v.id);
        }
    }
}

#[test]
fn brzeg_termin_juz_minal() {
    let mut p = dalszy_magazyn(50);
    p.orders[0].deadline_s = TERAZ - 3600;
    let plan = solve(&p);
    sprawdz_poprawnosc("termin minął", &p, &plan);
    let it = pozycja(&plan, "need:d-1").expect("zlecenie po terminie nadal przydzielane");
    assert!(it.late_min >= 60.0, "late_min {}", it.late_min);
}
