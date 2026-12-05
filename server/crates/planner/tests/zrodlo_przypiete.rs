//! Przypięte źródło zlecenia (`OrderIn.source_lock`, usterka D1): zlecenie z magazynu wskazanego
//! przez sztab dostaje w planie ten magazyn, a brak towaru w nim to `unassigned`, nie zamiana.

mod common;

use common::*;
use sz_planner::*;

fn sprawdz_poprawnosc(opis: &str, p: &Problem, plan: &Plan) {
    let mut e = naruszenia_twarde(p, plan);
    e.extend(naruszenia_zamrozenia(p, plan));
    e.extend(niespojnosci(p, plan));
    assert!(e.is_empty(), "{opis}: {}", e.join("\n"));
}

/// 0 W1 (site 11), 1 W2 (site 12), 2 cel, 3 start K1, 4 start K2. Cel jest bliżej W1 (600 s) niż W2 (700 s).
fn dwa_magazyny(zapas_w1: u32, zapas_w2: u32) -> Problem {
    let m = macierz_sym(
        5,
        &[(0, 1, 900), (0, 2, 600), (0, 3, 300), (0, 4, 500), (1, 2, 700), (1, 3, 800), (1, 4, 400), (2, 3, 700), (2, 4, 650), (3, 4, 450)],
    );
    Problem {
        now_s: TERAZ,
        vehicles: vec![pojazd(1, 1, "K1", "SpedPol", 20, 3), pojazd(2, 2, "K2", "TransMaz", 20, 4)],
        orders: vec![zlecenie("order:4", 0, 6, 2, TERAZ + 3 * 3600, 30.0)],
        sources: vec![zrodlo(11, "W1", 0, 0, zapas_w1), zrodlo(12, "W2", 1, 0, zapas_w2)],
        travel_s: m,
        params: parametry(9, 50),
    }
}

#[test]
fn przypiete_zrodlo_wygrywa_z_blizszym_magazynem() {
    let mut p = dwa_magazyny(100, 100);
    let plan = solve(&p);
    assert_eq!(pozycja(&plan, "order:4").map(|i| i.source_site), Some(11), "bez blokady wybierany jest bliższy W1");
    p.orders[0].source_lock = Some(12);
    let plan = solve(&p);
    sprawdz_poprawnosc("przypięte źródło", &p, &plan);
    assert_eq!(pozycja(&plan, "order:4").map(|i| i.source_site), Some(12), "przypięty W2, choć W1 bliżej");
    let zrodla_na_trasach: Vec<u32> = plan
        .routes
        .iter()
        .flat_map(|r| r.stops.iter())
        .filter_map(|s| match s.kind {
            StopKind::Pickup { source_site } => Some(source_site),
            StopKind::Dropoff => None,
        })
        .collect();
    assert_eq!(zrodla_na_trasach, vec![12], "odbiór na trasie też z przypiętego magazynu");
}

#[test]
fn przypiete_zrodlo_bez_towaru_to_nieprzydzielone_z_powodem_a_nie_zamiana() {
    let mut p = dwa_magazyny(100, 2);
    p.orders[0].source_lock = Some(12);
    let plan = solve(&p);
    sprawdz_poprawnosc("przypięte bez towaru", &p, &plan);
    assert!(pozycja(&plan, "order:4").is_none(), "nie wolno po cichu wziąć towaru z W1");
    let r = powod(&plan, "order:4").expect("powinno być nieprzydzielone");
    assert!(r.contains("wskazanym magazynie") && r.contains("W2"), "powód: {r}");
    // przypięty magazyn, którego nie ma wśród źródeł: to samo
    p.orders[0].source_lock = Some(99);
    let plan = solve(&p);
    assert!(pozycja(&plan, "order:4").is_none());
    assert!(powod(&plan, "order:4").is_some_and(|r| r.contains("wskazanym magazynie")));
}

#[test]
fn magazyn_nie_jest_zrodlem_przesuniecia_do_samego_siebie() {
    // cel zlecenia = lokalizacja W1 (loc 0); W1 ma towar i jest „najbliżej”
    let mut p = dwa_magazyny(100, 100);
    p.orders[0].dest = 0;
    let plan = solve(&p);
    sprawdz_poprawnosc("przesunięcie do W1", &p, &plan);
    assert_eq!(pozycja(&plan, "order:4").map(|i| i.source_site), Some(12));
}
