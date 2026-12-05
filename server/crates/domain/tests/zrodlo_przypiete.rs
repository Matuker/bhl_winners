//! `planning_problem`: blokada źródła (`OrderIn.source_lock`, usterka D1) z `from_site` zlecenia.

mod common;

use common::*;
use sz_core::pb::{self, Role};
use sz_domain::{TravelTimes, World};
use sz_planner::{OrderIn, Params, Problem};

struct Tt;
impl TravelTimes for Tt {
    fn matrix(&self, p: &[(f64, f64)]) -> Vec<Vec<u32>> {
        let n = p.len();
        (0..n).map(|i| (0..n).map(|j| if i == j { 0 } else { 60 }).collect()).collect()
    }
}

fn problem(w: &World) -> Problem {
    w.planning_problem(T0 + 10_000, &Tt, &Params::default())
}

fn order<'a>(p: &'a Problem, key: &str) -> &'a OrderIn {
    p.orders.iter().find(|o| o.key == key).unwrap_or_else(|| panic!("brak {key} w problemie"))
}

#[test]
fn zlecenie_ze_wskazanego_magazynu_ma_blokade_zrodla_do_pierwszej_oferty() {
    let mut g = Gen::new();
    g.emit(Role::Hq, 0, T0 + 1_000, order_set(1, 1, false, 10, 1, 2, deadline_s(100))); // z magazynu 10
    g.emit(Role::Hq, 0, T0 + 1_100, order_set(2, 1, false, 0, 2, 2, deadline_s(100))); // bez wskazania
    g.emit(Role::Hq, 0, T0 + 1_200, order_set(3, 1, false, 10, 12, 2, deadline_s(100))); // przesunięcie 10 -> 12
    g.emit(Role::Hq, 0, T0 + 1_300, order_set(4, 1, false, 12, 12, 2, deadline_s(100))); // źródło = cel: nigdy blokada
    // 5: oferowane — zamrożone, bez blokady
    g.emit(Role::Hq, 0, T0 + 1_400, order_set(5, 1, false, 10, 3, 2, deadline_s(100)));
    g.emit(Role::Hq, 0, T0 + 1_410, offer(50, 5, 2, 3, 10, 600));
    // 6: po odmowie pierwszej oferty wskazanie już nie wiąże (spójnie z offers.rs)
    g.emit(Role::Hq, 0, T0 + 6_000, order_set(6, 1, false, 10, 5, 2, deadline_s(100)));
    g.emit(Role::Hq, 0, T0 + 6_010, offer(60, 6, 1, 1, 10, 60));
    g.emit(Role::Dispatcher, 1, T0 + 6_100, offer_answer(60, pb::OfferAnswer::Reject));
    let w = g.world();
    let p = problem(&w);
    assert_eq!(order(&p, "order:1").source_lock, Some(10));
    assert_eq!(order(&p, "order:2").source_lock, None);
    assert_eq!(order(&p, "order:3").source_lock, Some(10));
    assert_eq!(order(&p, "order:4").source_lock, None);
    assert_eq!(order(&p, "order:5").source_lock, None);
    assert_eq!(order(&p, "order:6").source_lock, None);
    // przesunięcie: przypięte źródło nie jest magazynem docelowym
    let zlecenie = order(&p, "order:3");
    let zrodlo = p.sources.iter().find(|s| s.site_id == zlecenie.source_lock.unwrap()).unwrap();
    assert_ne!(zrodlo.loc, zlecenie.dest);
}
