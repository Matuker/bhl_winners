//! Test odbiorczy R4, punkt 9 (10 §2): `solve` wraca w ≤ 1,7 s dla 10 pojazdów i 40 zleceń
//! przy domyślnych parametrach (limit ALNS 1,5 s, 04 §10).
//!
//! Pomiar ma sens tylko w kompilacji zoptymalizowanej:
//! `cd server && cargo test -p sz-planner --release --test odbior_czas`

mod common;

use common::*;
use std::time::Instant;
use sz_planner::*;

const LIMIT_MS: u128 = 1700;

fn zmierz(p: &Problem) -> (u128, Plan) {
    let t = Instant::now();
    let plan = solve(p);
    (t.elapsed().as_millis(), plan)
}

fn typowa(seed: u64) -> Problem {
    let mut los = Los::new(31_000 + seed);
    let mut o = Opcje::zwykle(10, 40, 3);
    o.poj = (10, 30);
    o.zapas = (40, 120);
    let mut p = instancja(&mut los, &o);
    p.params = Params { seed, ..Params::default() };
    p
}

/// Typowe instancje 10 × 40 z domyślnymi parametrami.
#[test]
#[cfg_attr(debug_assertions, ignore = "pomiar czasu: cargo test -p sz-planner --release --test odbior_czas")]
fn limit_czasu_10_pojazdow_40_zlecen() {
    let mut wyniki = Vec::new();
    for seed in 0..4u64 {
        let p = typowa(seed);
        let (ms, plan) = zmierz(&p);
        assert!(naruszenia_twarde(&p, &plan).is_empty());
        wyniki.push(format!("seed {seed}: {ms} ms, {} iteracji, elapsed_ms {}", plan.iterations, plan.elapsed_ms));
        assert!(ms <= LIMIT_MS, "seed {seed}: solve trwał {ms} ms > {LIMIT_MS} ms ({} iteracji)", plan.iterations);
    }
    eprintln!("{}", wyniki.join("\n"));
}

/// Przeliczenie przyrostowe 10 × 40: część zamrożona z `committed`, część z `prev`.
#[test]
#[cfg_attr(debug_assertions, ignore = "pomiar czasu: cargo test -p sz-planner --release --test odbior_czas")]
fn limit_czasu_10x40_przeliczenie_z_zamrozeniem() {
    let mut p = typowa(7);
    p.params.max_iters = 50;
    p.params.time_limit_ms = 600_000;
    let plan0 = solve(&p);
    for (i, it) in plan0.items.iter().enumerate() {
        let o = p.orders.iter_mut().find(|o| o.key == it.order_key).unwrap();
        let f = Fixed { vehicle_id: it.vehicle_id, source_site: it.source_site };
        if i % 3 == 0 {
            o.frozen = Some(f);
        } else {
            o.prev = Some(f);
        }
    }
    for r in &plan0.routes {
        let v = p.vehicles.iter_mut().find(|v| v.id == r.vehicle_id).unwrap();
        v.committed = r
            .stops
            .iter()
            .filter(|s| p.orders.iter().any(|o| o.key == s.order_key && o.frozen.is_some()))
            .cloned()
            .collect();
    }
    p.params = Params { seed: 7, ..Params::default() };
    let (ms, plan) = zmierz(&p);
    eprintln!("przeliczenie: {ms} ms, {} iteracji", plan.iterations);
    assert!(naruszenia_zamrozenia(&p, &plan).is_empty());
    assert!(ms <= LIMIT_MS, "solve trwał {ms} ms > {LIMIT_MS} ms ({} iteracji)", plan.iterations);
}

/// Instancja niekorzystna, ale dopuszczalna w kontrakcie: 10 pojazdów i 40 zleceń, z czego
/// dziewięć pojazdów jest wykluczonych (odmowy przewoźników), więc cała praca trafia na jeden
/// pojazd o dużej pojemności (trasa ~80 przystanków). Limit z 10 §2 nie ma wyjątków.
#[test]
#[cfg_attr(debug_assertions, ignore = "pomiar czasu: cargo test -p sz-planner --release --test odbior_czas")]
fn limit_czasu_10x40_jeden_dostepny_pojazd() {
    let mut p = typowa(3);
    for (i, v) in p.vehicles.iter_mut().enumerate() {
        v.carrier_id = 1 + i as u32;
        v.capacity = if i == 0 { 1000 } else { 20 };
    }
    let zakazani: Vec<u32> = (2..=10).collect();
    for o in p.orders.iter_mut() {
        o.banned_carriers = zakazani.clone();
    }
    for s in p.sources.iter_mut() {
        s.available = 1000;
    }
    let (ms, plan) = zmierz(&p);
    eprintln!("jeden pojazd: {ms} ms, {} iteracji, {} przydzielonych", plan.iterations, plan.items.len());
    assert!(naruszenia_twarde(&p, &plan).is_empty());
    assert!(ms <= LIMIT_MS, "solve trwał {ms} ms > {LIMIT_MS} ms ({} iteracji)", plan.iterations);
}
