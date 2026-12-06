//! Testy dymne planisty: dopuszczalność, zamrożenie, determinizm, wyjaśnienia.

use rand::{Rng, SeedableRng};
use rand_chacha::ChaCha8Rng;
use sz_planner::*;

/// Losowa instancja: `nv` pojazdów, `no` zleceń, 3 magazyny, 2 produkty.
fn instance(seed: u64, nv: usize, no: usize) -> Problem {
    let mut rng = ChaCha8Rng::seed_from_u64(seed);
    let nloc = 3 + nv + no;
    let pts: Vec<(f64, f64)> = (0..nloc).map(|_| (rng.random_range(0.0..30.0), rng.random_range(0.0..30.0))).collect();
    let travel_s: Vec<Vec<u32>> = pts
        .iter()
        .map(|a| pts.iter().map(|b| (((a.0 - b.0).powi(2) + (a.1 - b.1).powi(2)).sqrt() * 120.0) as u32).collect())
        .collect();
    let vehicles = (0..nv)
        .map(|i| VehicleIn {
            id: i as u32 + 1,
            carrier_id: (i / 2) as u32 + 1,
            name: format!("K{}", i + 1),
            carrier_name: format!("Firma{}", i / 2 + 1),
            capacity: rng.random_range(8..20),
            start: 3 + i,
            ready_s: 0,
            committed: vec![],
        })
        .collect();
    let sources = (0..3)
        .flat_map(|w| (0..2u8).map(move |pr| (w, pr)))
        .map(|(w, pr)| SourceIn {
            site_id: 100 + w as u32,
            name: format!("W{}", w + 1),
            loc: w,
            product: pr,
            available: rng.random_range(0..40),
        })
        .collect();
    let orders = (0..no)
        .map(|i| OrderIn {
            key: format!("order:{i}"),
            product: rng.random_range(0..2),
            qty: rng.random_range(1..8),
            dest: 3 + nv + i,
            deadline_s: rng.random_range(1800..20000),
            weight: [100.0, 30.0, 10.0, 3.0][rng.random_range(0..4)],
            frozen: None,
            prev: None,
            banned_vehicles: vec![],
            banned_carriers: vec![],
            expired_carriers: vec![],
            onboard: false,
            source_lock: None,
        })
        .collect();
    Problem {
        now_s: 0,
        vehicles,
        orders,
        sources,
        travel_s,
        params: Params { max_iters: 300, seed, time_limit_ms: 20_000, ..Params::default() },
    }
}

#[test]
fn wynik_jest_dopuszczalny_i_nie_gorszy_od_poczatkowego() {
    for seed in 0..25 {
        let mut p = instance(seed, 4 + (seed % 4) as usize, 8 + (seed % 12) as usize);
        let plan = solve(&p);
        check_plan(&p, &plan).unwrap_or_else(|e| panic!("seed {seed}: {e}"));
        p.params.time_limit_ms = 0; // sam etap początkowy
        p.params.max_iters = 0;
        let init = solve(&p);
        assert!(plan.cost <= init.cost + 1e-6, "seed {seed}: {} > {}", plan.cost, init.cost);
    }
}

#[test]
fn determinizm() {
    let p = instance(7, 5, 15);
    let a = solve(&p);
    let b = solve(&p);
    assert_eq!(a.cost, b.cost);
    let sig = |pl: &Plan| format!("{:?}", pl.routes.iter().map(|r| r.stops.iter().map(|s| (&s.order_key, s.eta_s)).collect::<Vec<_>>()).collect::<Vec<_>>());
    assert_eq!(sig(&a), sig(&b));
}

#[test]
fn zamrozenie_po_odmowie() {
    for seed in 0..20 {
        let mut p = instance(seed + 100, 5, 14);
        let first = solve(&p);
        check_plan(&p, &first).unwrap();
        // Zamrażamy wszystkie przydzielone poza jednym (odmowa jego przewoźnika).
        let victim = first.items.first().map(|i| (i.order_key.clone(), i.carrier_id));
        let Some((vkey, vcar)) = victim else { continue };
        for it in &first.items {
            if it.order_key == vkey {
                continue;
            }
            let o = p.orders.iter_mut().find(|o| o.key == it.order_key).unwrap();
            o.frozen = Some(Fixed { vehicle_id: it.vehicle_id, source_site: it.source_site });
        }
        for r in &first.routes {
            let v = p.vehicles.iter_mut().find(|v| v.id == r.vehicle_id).unwrap();
            v.committed = r.stops.iter().filter(|s| s.order_key != vkey).cloned().collect();
        }
        let o = p.orders.iter_mut().find(|o| o.key == vkey).unwrap();
        o.banned_carriers.push(vcar);
        p.params.seed = seed;
        let second = solve(&p);
        check_plan(&p, &second).unwrap_or_else(|e| panic!("seed {seed}: {e}"));
        if let Some(it) = second.items.iter().find(|i| i.order_key == vkey) {
            assert_ne!(it.carrier_id, vcar);
        }
    }
}

#[test]
fn wyjasnienia_i_nieprzydzielone() {
    let mut p = instance(3, 3, 10);
    p.orders[0].qty = 1000; // nie zmieści się w żadnym pojeździe ani magazynie
    let plan = solve(&p);
    check_plan(&p, &plan).unwrap();
    assert!(plan.unassigned.iter().any(|u| u.order_key == "order:0" && !u.reason.is_empty()));
    for it in &plan.items {
        assert!(!it.why.is_empty() && it.why.chars().count() <= 120);
    }
}

#[test]
fn render_why_z_samych_kodow() {
    let spec = WhySpec {
        code: WhyKind::Fastest,
        alt_vehicle_id: 5,
        delta_min: 12,
        free_units: 4,
        refused_carrier_id: 0,
        source_site: 2,
        far_source: false,
        critical: true,
    };
    let n = WhyNames { vehicle: "K3", carrier: "SpedPol", alt_vehicle: "K5", refused_carrier: "", source: "W2" };
    assert_eq!(render_why(&spec, &n), "K3 (SpedPol): dostawa o 12 min szybciej niż K5, wolne 4 j.ł., zlecenie krytyczne");
}
