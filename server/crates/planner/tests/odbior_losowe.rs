//! Testy odbiorcze R4 na losowych instancjach (10 §2 „R4 — planista”): zamrożenie,
//! ograniczenia twarde, funkcja celu, determinizm, ALNS nie gorszy od rozwiązania początkowego,
//! porównanie z `check_plan`. Asercje opierają się wyłącznie na weryfikatorach z `common`.

mod common;

use common::*;
use sz_planner::*;

/// Wyniki planisty, na których sprawdzamy ograniczenia twarde: 50 instancji przyrostowych
/// (plan poprzedni i przeliczenie), 30 instancji z brakami przejazdu, różne `max_iters`.
fn wszystkie_wyniki() -> Vec<(String, Problem, Plan)> {
    let mut out = Vec::new();
    for seed in 0..50u64 {
        let x = instancja_przyrostowa(seed);
        let plan1 = solve(&x.p1);
        out.push((format!("przyrostowa {seed} / plan poprzedni"), x.p0, x.plan0));
        out.push((format!("przyrostowa {seed} / przeliczenie"), x.p1, plan1));
    }
    for seed in 0..30u64 {
        let mut los = Los::new(10_000 + seed);
        let mut o = Opcje::zwykle(3 + (seed % 5) as usize, 6 + (seed % 20) as usize, 2 + (seed % 2) as usize);
        o.brak_przejazdu = 0.08 + 0.02 * (seed % 5) as f64;
        let mut p = instancja(&mut los, &o);
        p.params = parametry(seed, if seed % 3 == 0 { 1 } else { 80 });
        let plan = solve(&p);
        out.push((format!("braki przejazdu {seed}"), p, plan));
    }
    out
}

#[test]
fn parametry_domyslne_zgodne_ze_specyfikacja() {
    let d = Params::default();
    assert_eq!(d.time_limit_ms, 1500, "04 §2: time_limit_ms 1500");
    assert_eq!(d.max_iters, 0, "04 §2: max_iters 0 = bez limitu");
    assert_eq!(d.alpha, 0.05, "04 §3: α = 0,05");
    assert_eq!(d.beta, 1.0, "04 §3: β = 1");
    assert_eq!(d.unassigned_penalty, 10_000.0, "04 §3: U = 10 000");
    assert_eq!(d.gamma, 60.0, "04 §3: γ = 60");
    assert_eq!(d.gamma2, 120.0, "04 §3: γ₂ = 120");
    assert_eq!(d.pickup_service_s, 300, "04 §2: odbiór 300 s");
    assert_eq!(d.dropoff_service_s, 300, "04 §2: rozładunek 300 s");
}

/// 10 §2 R4, punkt 1; 04 §5: każde zamrożone zlecenie ma w wyniku ten sam pojazd, magazyn
/// i względną kolejność przystanków co na wejściu (50 losowych instancji).
#[test]
fn zamrozenie_50_losowych_instancji() {
    let mut bledy = Vec::new();
    let (mut n_zamr, mut n_comm, mut n_onb, mut n_prev, mut n_wykl) = (0, 0, 0, 0, 0);
    for seed in 0..50u64 {
        let x = instancja_przyrostowa(seed);
        n_zamr += x.p1.orders.iter().filter(|o| o.frozen.is_some()).count();
        n_comm += x.p1.vehicles.iter().map(|v| v.committed.len()).sum::<usize>();
        n_onb += x.p1.orders.iter().filter(|o| o.onboard).count();
        n_prev += x.p1.orders.iter().filter(|o| o.prev.is_some()).count();
        n_wykl += x.p1.orders.iter().filter(|o| !o.banned_vehicles.is_empty() || !o.banned_carriers.is_empty()).count();
        let plan = solve(&x.p1);
        for e in naruszenia_zamrozenia(&x.p1, &plan) {
            bledy.push(format!("seed {seed}: {e}"));
        }
    }
    // Generator naprawdę pokrywa wszystkie rodzaje wejścia.
    assert!(
        n_zamr >= 80 && n_comm >= 80 && n_onb >= 10 && n_prev >= 40 && n_wykl >= 40,
        "za słabe pokrycie: zamrożone {n_zamr}, committed {n_comm}, onboard {n_onb}, prev {n_prev}, wykluczenia {n_wykl}"
    );
    assert!(bledy.is_empty(), "naruszenia zamrożenia ({}):\n{}", bledy.len(), bledy.join("\n"));
}

/// 10 §2 R4, punkt 4; 04 §2: pojemność w każdym punkcie, odbiór przed rozładunkiem w tym samym
/// pojeździe, odbiory ≤ dostępne, wykluczenia pojazdów i przewoźników, brak przejazdu nieużyty.
#[test]
fn ograniczenia_twarde_w_kazdym_wyniku() {
    let mut bledy = Vec::new();
    let mut n_przydz = 0;
    for (opis, p, plan) in wszystkie_wyniki() {
        n_przydz += plan.items.len();
        for e in naruszenia_twarde(&p, &plan) {
            bledy.push(format!("{opis}: {e}"));
        }
    }
    assert!(n_przydz > 500, "za mało przydziałów do sprawdzenia: {n_przydz}");
    assert!(bledy.is_empty(), "naruszenia ograniczeń twardych ({}):\n{}", bledy.len(), bledy.join("\n"));
}

/// Wynik spójny: każde zlecenie albo w `items`, albo w `unassigned` (z powodem); pozycje planu
/// zgodne z trasami; czasy przyjazdu zgodne z macierzą i czasami obsługi 300 s (04 §2).
#[test]
fn pozycje_planu_i_czasy_przyjazdu_spojne_z_trasami() {
    let mut bledy = Vec::new();
    for (opis, p, plan) in wszystkie_wyniki() {
        for e in niespojnosci(&p, &plan) {
            bledy.push(format!("{opis}: {e}"));
        }
    }
    assert!(bledy.is_empty(), "niespójności ({}):\n{}", bledy.len(), bledy.join("\n"));
}

/// 04 §3: `Plan.cost` to J policzone wprost ze wzoru (α=0,05, β=1, U=10 000, γ=60, γ₂=120).
#[test]
fn koszt_planu_rowny_funkcji_celu_ze_specyfikacji() {
    let mut bledy = Vec::new();
    for (opis, p, plan) in wszystkie_wyniki() {
        if !naruszenia_twarde(&p, &plan).is_empty() {
            continue; // trasy z brakiem przejazdu mają koszt umowny; zgłasza je inny test
        }
        let j = koszt_wg_spec(&p, &plan);
        if (j - plan.cost).abs() > 1e-6 * j.abs().max(1.0) {
            bledy.push(format!("{opis}: cost {} != J {}", plan.cost, j));
        }
    }
    assert!(bledy.is_empty(), "koszt niezgodny z 04 §3 ({}):\n{}", bledy.len(), bledy.join("\n"));
}

/// 10 §2 R4, punkt 8: ten sam `seed` i `max_iters` → identyczny plan (cała struktura poza `elapsed_ms`).
#[test]
fn determinizm_ten_sam_seed_i_max_iters() {
    for seed in 0..12u64 {
        let x = instancja_przyrostowa(500 + seed);
        let mut p = x.p1.clone();
        p.params.max_iters = 120;
        let a = solve(&p);
        let b = solve(&p);
        assert_eq!(odcisk(&a), odcisk(&b), "seed {seed}: dwa wywołania dały różne plany");
        // Klon problemu (inne adresy w pamięci) też daje ten sam plan.
        let c = solve(&p.clone());
        assert_eq!(odcisk(&a), odcisk(&c), "seed {seed}: klon problemu dał inny plan");
    }
}

/// 10 §2 R4, punkt 11: ALNS nie gorszy od rozwiązania początkowego na każdej instancji.
/// Koszt liczony niezależnie (`koszt_wg_spec`); porównanie z `max_iters = 1` i z samym
/// rozwiązaniem początkowym (`time_limit_ms = 0`, zero iteracji).
#[test]
fn alns_nie_gorszy_od_rozwiazania_poczatkowego_20_instancji() {
    let mut bledy = Vec::new();
    let mut poprawy = 0;
    for seed in 0..20u64 {
        let x = instancja_przyrostowa(2000 + seed);
        let mut p = x.p1.clone();
        p.params.max_iters = 1;
        let jeden = solve(&p);
        p.params.max_iters = 400;
        let duzo = solve(&p);
        p.params.time_limit_ms = 0;
        let pocz = solve(&p);
        assert_eq!(pocz.iterations, 0, "time_limit_ms = 0 powinno dać samo rozwiązanie początkowe");
        let (j1, jd, j0) = (koszt_wg_spec(&p, &jeden), koszt_wg_spec(&p, &duzo), koszt_wg_spec(&p, &pocz));
        if jd > j1 + 1e-6 {
            bledy.push(format!("seed {seed}: J(400 iteracji) {jd} > J(1 iteracja) {j1}"));
        }
        if jd > j0 + 1e-6 {
            bledy.push(format!("seed {seed}: J(400 iteracji) {jd} > J(początkowe) {j0}"));
        }
        if jd < j0 - 1e-6 {
            poprawy += 1;
        }
    }
    assert!(bledy.is_empty(), "{}", bledy.join("\n"));
    assert!(poprawy >= 5, "ALNS poprawił rozwiązanie początkowe tylko na {poprawy} z 20 instancji");
}

/// `check_plan` implementatora i własny weryfikator zgadzają się na wynikach planisty.
#[test]
fn check_plan_zgodny_z_wlasnym_weryfikatorem_na_wynikach() {
    let mut bledy = Vec::new();
    for (opis, p, plan) in wszystkie_wyniki() {
        let moje = naruszenia_twarde(&p, &plan).len() + naruszenia_zamrozenia(&p, &plan).len();
        let ich = check_plan(&p, &plan);
        if (moje == 0) != ich.is_ok() {
            bledy.push(format!("{opis}: własny weryfikator {moje} naruszeń, check_plan {:?}", ich));
        }
    }
    assert!(bledy.is_empty(), "{}", bledy.join("\n"));
}

/// Mała instancja z dwoma pojazdami różnych przewoźników, każdy z co najmniej jednym zleceniem.
fn baza_do_mutacji() -> (Problem, Plan) {
    // 0 W1, 1 W2, 2 start A, 3 start B, 4..6 cele przy A, 7..8 cele przy B
    let pkt: [(f64, f64); 9] =
        [(0.0, 0.0), (20.0, 0.0), (1.0, 1.0), (19.0, 1.0), (2.0, 3.0), (3.0, 2.0), (1.0, 4.0), (18.0, 3.0), (21.0, 3.0)];
    let n = pkt.len();
    let mut m = vec![vec![0u32; n]; n];
    for i in 0..n {
        for j in 0..n {
            m[i][j] = ((pkt[i].0 - pkt[j].0).hypot(pkt[i].1 - pkt[j].1) * 120.0).round() as u32;
        }
    }
    let p = Problem {
        now_s: TERAZ,
        vehicles: vec![pojazd(7, 1, "K7", "SpedPol", 10, 2), pojazd(9, 2, "K9", "TransMaz", 10, 3)],
        orders: vec![
            zlecenie("order:1", 0, 3, 4, TERAZ + 7200, 10.0),
            zlecenie("order:2", 0, 4, 5, TERAZ + 7200, 30.0),
            zlecenie("order:3", 0, 2, 6, TERAZ + 7200, 10.0),
            zlecenie("order:4", 0, 3, 7, TERAZ + 7200, 10.0),
            zlecenie("order:5", 0, 3, 8, TERAZ + 7200, 100.0),
        ],
        sources: vec![zrodlo(11, "W1", 0, 0, 20), zrodlo(12, "W2", 1, 0, 20)],
        travel_s: m,
        params: parametry(1, 50),
    };
    let plan = solve(&p);
    assert!(naruszenia_twarde(&p, &plan).is_empty());
    assert!(plan.routes.iter().filter(|r| !r.stops.is_empty()).count() == 2, "oczekiwano dwóch niepustych tras: {plan:?}");
    (p, plan)
}

const MUTACJE: [&str; 13] = [
    "zmieniona kolejność zamrożonych przystanków",
    "pojemność przekroczona",
    "rozładunek przed odbiorem",
    "odbiór w innym pojeździe niż rozładunek",
    "rozładunek w innym pojeździe niż odbiór",
    "odbiory ponad dostępne",
    "wykluczony pojazd",
    "wykluczony przewoźnik",
    "użyty brak przejazdu",
    "rozładunek bez odbioru (zlecenie nie jest onboard)",
    "rozładunek poza celem zlecenia",
    "odbiór z magazynu bez tego produktu",
    "zamrożone przeniesione do innego pojazdu",
];

fn indeks(plan: &Plan, r: usize, k: &str, odbior: bool) -> usize {
    plan.routes[r]
        .stops
        .iter()
        .position(|s| s.order_key == k && matches!(s.kind, StopKind::Pickup { .. }) == odbior)
        .unwrap()
}

/// Psuje jedną własność poprawnego planu (trasa `ra` zawiera zlecenie `k`, `rb` to inna trasa).
fn mutuj(nazwa: &str, p: &mut Problem, plan: &mut Plan, ra: usize, rb: usize, k: &str) {
    let vid = plan.routes[ra].vehicle_id;
    match nazwa {
        "zmieniona kolejność zamrożonych przystanków" => {
            // Trasa `ra` zostaje zaakceptowana (zamrożona), potem dwa sąsiednie przystanki
            // różnych zleceń zamieniają się miejscami (kolejność odbiór–rozładunek nadal poprawna).
            let stops = plan.routes[ra].stops.clone();
            for s in &stops {
                if let StopKind::Pickup { source_site } = s.kind {
                    p.orders.iter_mut().find(|o| o.key == s.order_key).unwrap().frozen =
                        Some(Fixed { vehicle_id: vid, source_site });
                }
            }
            p.vehicles.iter_mut().find(|v| v.id == vid).unwrap().committed = stops.clone();
            let i = (0..stops.len() - 1).find(|&i| stops[i].order_key != stops[i + 1].order_key).expect("dwa zlecenia na trasie");
            plan.routes[ra].stops.swap(i, i + 1);
        }
        "pojemność przekroczona" => p.vehicles.iter_mut().find(|v| v.id == vid).unwrap().capacity = 1,
        "rozładunek przed odbiorem" => {
            let (i, j) = (indeks(plan, ra, k, true), indeks(plan, ra, k, false));
            plan.routes[ra].stops.swap(i, j);
        }
        "odbiór w innym pojeździe niż rozładunek" => {
            let i = indeks(plan, ra, k, true);
            let s = plan.routes[ra].stops.remove(i);
            plan.routes[rb].stops.insert(0, s);
        }
        "rozładunek w innym pojeździe niż odbiór" => {
            let j = indeks(plan, ra, k, false);
            let s = plan.routes[ra].stops.remove(j);
            plan.routes[rb].stops.push(s);
        }
        "odbiory ponad dostępne" => p.sources.iter_mut().for_each(|s| s.available = 1),
        "wykluczony pojazd" => p.orders.iter_mut().find(|o| o.key == k).unwrap().banned_vehicles.push(vid),
        "wykluczony przewoźnik" => {
            let c = p.vehicles.iter().find(|v| v.id == vid).unwrap().carrier_id;
            p.orders.iter_mut().find(|o| o.key == k).unwrap().banned_carriers.push(c);
        }
        "użyty brak przejazdu" => {
            let start = p.vehicles.iter().find(|v| v.id == vid).unwrap().start;
            let l = plan.routes[ra].stops[0].loc;
            p.travel_s[start][l] = u32::MAX;
        }
        "rozładunek bez odbioru (zlecenie nie jest onboard)" => {
            let i = indeks(plan, ra, k, true);
            plan.routes[ra].stops.remove(i);
        }
        "rozładunek poza celem zlecenia" => {
            let j = indeks(plan, ra, k, false);
            let zly = (0..p.travel_s.len()).find(|&l| l != plan.routes[ra].stops[j].loc).unwrap();
            plan.routes[ra].stops[j].loc = zly;
        }
        "odbiór z magazynu bez tego produktu" => {
            let i = indeks(plan, ra, k, true);
            plan.routes[ra].stops[i].kind = StopKind::Pickup { source_site: 999 };
        }
        "zamrożone przeniesione do innego pojazdu" => {
            let inny = plan.routes[rb].vehicle_id;
            let src = plan.items.iter().find(|i| i.order_key == k).unwrap().source_site;
            p.orders.iter_mut().find(|o| o.key == k).unwrap().frozen = Some(Fixed { vehicle_id: inny, source_site: src });
        }
        _ => unreachable!("{nazwa}"),
    }
}

/// `check_plan` ma wykrywać naruszenia ograniczeń twardych (04 §2), które wykrywa własny
/// weryfikator. Każda mutacja psuje dokładnie jedną własność poprawnego planu.
#[test]
fn check_plan_wykrywa_naruszenia_ograniczen_twardych() {
    let (p0, plan0) = baza_do_mutacji();
    let ra = plan0.routes.iter().position(|r| !r.stops.is_empty()).unwrap();
    let rb = plan0.routes.iter().rposition(|r| !r.stops.is_empty()).unwrap();
    let k = plan0.routes[ra].stops[0].order_key.clone();
    let mut przeoczone = Vec::new();
    for nazwa in MUTACJE {
        let (mut p, mut plan) = (p0.clone(), plan0.clone());
        mutuj(nazwa, &mut p, &mut plan, ra, rb, &k);
        let moje = naruszenia_twarde(&p, &plan).len() + naruszenia_zamrozenia(&p, &plan).len();
        assert!(moje > 0, "własny weryfikator nie wykrył mutacji „{nazwa}”");
        if check_plan(&p, &plan).is_ok() {
            przeoczone.push(nazwa);
        }
    }
    assert!(przeoczone.is_empty(), "check_plan przepuszcza naruszenia: {przeoczone:?}");
}
