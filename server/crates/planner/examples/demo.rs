//! Demo i benchmark planisty: 6 pojazdów, 24 zlecenia, 3 magazyny; potem przeliczenie po odmowie.
//! Uruchom: `cargo run -p sz-planner --example demo --release`.

use rand::{Rng, SeedableRng};
use rand_chacha::ChaCha8Rng;
use sz_planner::*;

fn instance(seed: u64, nv: usize, no: usize) -> Problem {
    let mut rng = ChaCha8Rng::seed_from_u64(seed);
    let nloc = 3 + nv + no;
    let pts: Vec<(f64, f64)> = (0..nloc).map(|_| (rng.random_range(0.0..25.0), rng.random_range(0.0..25.0))).collect();
    let travel_s = pts
        .iter()
        .map(|a| pts.iter().map(|b| (((a.0 - b.0).powi(2) + (a.1 - b.1).powi(2)).sqrt() * 100.0) as u32).collect())
        .collect();
    let carriers = ["SpedPol", "TransMaz", "LogiNord"];
    let vehicles = (0..nv)
        .map(|i| VehicleIn {
            id: i as u32 + 1,
            carrier_id: (i % 3) as u32 + 1,
            name: format!("K{}", i + 1),
            carrier_name: carriers[i % 3].to_string(),
            capacity: rng.random_range(10..24),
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
            available: rng.random_range(10..60),
        })
        .collect();
    let orders = (0..no)
        .map(|i| OrderIn {
            key: format!("order:{}", i + 1),
            product: rng.random_range(0..2),
            qty: rng.random_range(1..8),
            dest: 3 + nv + i,
            deadline_s: rng.random_range(2400..14000),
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
        params: Params { seed, ..Params::default() },
    }
}

fn print_plan(p: &Problem, plan: &Plan) {
    for r in &plan.routes {
        let v = p.vehicles.iter().find(|v| v.id == r.vehicle_id).unwrap();
        let s: Vec<String> = r
            .stops
            .iter()
            .map(|s| format!("{}{}", if matches!(s.kind, StopKind::Pickup { .. }) { "P" } else { "D" }, s.order_key.trim_start_matches("order:")))
            .collect();
        println!("  {} ({}): {}", v.name, v.carrier_name, s.join(" "));
    }
    for it in &plan.items {
        println!(
            "  {:<9} {:?}{} spóźn. {:>5.1} min | {}",
            it.order_key,
            it.change,
            if it.frozen { " [zamr.]" } else { "" },
            it.late_min,
            it.why
        );
    }
    for u in &plan.unassigned {
        println!("  {:<9} NIEPRZYDZIELONE: {}", u.order_key, u.reason);
    }
}

fn main() {
    let mut p = instance(42, 6, 24);
    let mut base = p.clone();
    base.params.time_limit_ms = 0;
    let init = solve(&base);
    let plan = solve(&p);
    println!("== Plan (6 pojazdów, 24 zlecenia, 3 magazyny) ==");
    print_plan(&p, &plan);
    check_plan(&p, &plan).expect("plan niedopuszczalny");
    let ips = plan.iterations as f64 / (plan.elapsed_ms.max(1) as f64 / 1000.0);
    println!(
        "\nIteracje: {} w {} ms ({:.0} iter/s); koszt początkowy {:.1} -> końcowy {:.1}",
        plan.iterations, plan.elapsed_ms, ips, init.cost, plan.cost
    );

    // Odmowa: pierwszy przydział trafia na listę wykluczeń, reszta zamrożona.
    let victim = plan.items.iter().find(|i| !i.frozen).expect("brak przydziałów");
    let (vkey, vcar) = (victim.order_key.clone(), victim.carrier_id);
    for it in &plan.items {
        if it.order_key != vkey {
            let o = p.orders.iter_mut().find(|o| o.key == it.order_key).unwrap();
            o.frozen = Some(Fixed { vehicle_id: it.vehicle_id, source_site: it.source_site });
            o.prev = o.frozen;
        }
    }
    for r in &plan.routes {
        let v = p.vehicles.iter_mut().find(|v| v.id == r.vehicle_id).unwrap();
        v.committed = r.stops.iter().filter(|s| s.order_key != vkey).cloned().collect();
    }
    p.orders.iter_mut().find(|o| o.key == vkey).unwrap().banned_carriers.push(vcar);
    let after = solve(&p);
    println!("\n== Po odmowie przewoźnika {} dla {} ==", vcar, vkey);
    print_plan(&p, &after);
    check_plan(&p, &after).expect("plan po odmowie niedopuszczalny");
    let moved = plan
        .items
        .iter()
        .filter(|i| i.order_key != vkey)
        .filter(|i| after.items.iter().find(|a| a.order_key == i.order_key).map_or(true, |a| a.vehicle_id != i.vehicle_id || a.source_site != i.source_site))
        .count();
    println!("\nZamrożone zlecenia, które zmieniły pojazd/magazyn: {moved} (oczekiwane 0)");

    let big = instance(7, 10, 40);
    let mut bi = big.clone();
    bi.params.time_limit_ms = 0;
    let ini = solve(&bi);
    let t = std::time::Instant::now();
    let b = solve(&big);
    println!(
        "\n10 pojazdów x 40 zleceń: {} ms łącznie, {} iteracji, koszt {:.1} -> {:.1}, nieprzydzielone {}",
        t.elapsed().as_millis(),
        b.iterations,
        ini.cost,
        b.cost,
        b.unassigned.len()
    );
    check_plan(&big, &b).expect("plan 10x40 niedopuszczalny");
}
