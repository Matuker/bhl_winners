//! Silnik ALNS: reprezentacja rozwiązania, funkcja celu, operatory, akceptacja, wyjaśnienia.

use crate::why::{render_why, WhyNames};
use crate::*;
use rand::{Rng, SeedableRng};
use rand_chacha::ChaCha8Rng;
use std::collections::HashMap;
use std::time::{Duration, Instant};

const NO_TARGET: usize = usize::MAX;
/// Stała „kara minut” za dostawę po zablokowanym odcinku zamrożonej trasy (zamiast ETA z `u32::MAX`).
const BLOCKED_LATE_MIN: f64 = 1440.0;
const BLOCKED_REASON: &str = "Brak przejazdu na zamrożonej trasie";
/// Pętla ALNS kończy się po tym ułamku limitu czasu; reszta zostaje na zbudowanie wyniku.
const TIME_FRACTION: f64 = 0.85;

#[derive(Clone, Copy, Debug)]
struct Node {
    ord: u32,
    pick: bool,
}

/// Wybrane źródło odbioru: indeks puli w `Problem::sources` (jeśli jest), magazyn i lokalizacja.
#[derive(Clone, Copy, Debug)]
struct Src {
    pool: Option<usize>,
    site: u32,
    loc: usize,
}

const NO_SRC: Src = Src { pool: None, site: 0, loc: 0 };

/// Zlecenie po przygotowaniu do planowania.
struct Ord_ {
    qty: u32,
    dest: usize,
    deadline: i64,
    weight: f64,
    /// Zamrożone (wejście `frozen`, ewentualnie wynikające z `committed` albo `onboard`).
    frozen: bool,
    onboard: bool,
    fixed_v: Option<usize>,
    fixed_src: Option<Src>,
    /// Może być usunięte w operatorach usuwania.
    movable: bool,
    dead: Option<&'static str>,
    has_prev: bool,
    prev_v: Option<usize>,
    prev_site: Option<u32>,
    prev_carrier: Option<u32>,
    banned: Vec<bool>,
    pools: Vec<usize>,
}

struct Ctx<'a> {
    p: &'a Problem,
    o: Vec<Ord_>,
    committed: Vec<Vec<Node>>,
    onboard_load: Vec<u32>,
    t0: Vec<i64>,
    /// Pojazd z niepoprawną lokalizacją startu (nie bierze udziału w planowaniu).
    vbad: Vec<bool>,
    /// Przystanki nieznanych zleceń w `committed`.
    extras: Vec<UnassignedOut>,
}

#[derive(Clone)]
struct Sol {
    routes: Vec<Vec<Node>>,
    rcost: Vec<f64>,
    rbad: Vec<bool>,
    assign: Vec<Option<usize>>,
    src: Vec<Src>,
    used: Vec<u32>,
}

/// Stan symulacji trasy.
#[derive(Clone)]
struct St {
    t: i64,
    loc: usize,
    load: u32,
    peak: u32,
    drive: u64,
    cost: f64,
    eta: i64,
    bad: bool,
    blocked: bool,
}

#[derive(PartialEq)]
enum Fail {
    Capacity,
    NoPath,
}

#[derive(Clone, Copy)]
struct Cand {
    delta: f64,
    new_cost: f64,
    v: usize,
    src: Src,
    i: usize,
    j: usize,
    eta: i64,
}

impl<'a> Ctx<'a> {
    fn new(p: &'a Problem) -> Ctx<'a> {
        let m = p.vehicles.len();
        let n = p.orders.len();
        let nloc = p.travel_s.iter().map(|r| r.len()).min().unwrap_or(0).min(p.travel_s.len());
        let mut key_idx: HashMap<&str, usize> = HashMap::new();
        let mut dup = vec![false; n];
        for (i, o) in p.orders.iter().enumerate() {
            if key_idx.contains_key(o.key.as_str()) {
                dup[i] = true;
            } else {
                key_idx.insert(o.key.as_str(), i);
            }
        }
        let vidx = |id: u32| p.vehicles.iter().position(|v| v.id == id);
        let vbad: Vec<bool> = p.vehicles.iter().map(|v| v.start >= nloc).collect();
        let mut forced: Vec<Option<&'static str>> = vec![None; n];
        let mut extras: Vec<UnassignedOut> = Vec::new();
        let mut comm_v: Vec<Option<usize>> = vec![None; n];
        let mut comm_pick: Vec<Option<(u32, usize)>> = vec![None; n];
        let mut comm_drop = vec![false; n];
        let mut committed: Vec<Vec<Node>> = vec![Vec::new(); m];
        for (vi, veh) in p.vehicles.iter().enumerate() {
            for st in &veh.committed {
                let Some(&o) = key_idx.get(st.order_key.as_str()) else {
                    if !extras.iter().any(|u| u.order_key == st.order_key) {
                        extras.push(UnassignedOut {
                            order_key: st.order_key.clone(),
                            reason: format!("Przystanek nieznanego zlecenia w trasie zamrożonej pojazdu {}", veh.id),
                        });
                    }
                    continue;
                };
                if vbad[vi] {
                    forced[o].get_or_insert("Pojazd zamrożonego zlecenia ma niepoprawną lokalizację startu");
                    continue;
                }
                if matches!(comm_v[o], Some(cv) if cv != vi) {
                    forced[o].get_or_insert("Zlecenie w trasach zamrożonych więcej niż jednego pojazdu");
                    continue;
                }
                match st.kind {
                    StopKind::Pickup { source_site } => {
                        if comm_pick[o].is_some() {
                            continue;
                        }
                        comm_v[o] = Some(vi);
                        comm_pick[o] = Some((source_site, st.loc));
                        committed[vi].push(Node { ord: o as u32, pick: true });
                    }
                    StopKind::Dropoff => {
                        if comm_drop[o] {
                            continue;
                        }
                        comm_v[o] = Some(vi);
                        comm_drop[o] = true;
                        committed[vi].push(Node { ord: o as u32, pick: false });
                    }
                }
            }
        }
        // Odbiór bez rozładunku w `committed`: rozładunek dopisujemy na końcu trasy.
        for o in 0..n {
            if comm_pick[o].is_some() && !comm_drop[o] {
                if let Some(v) = comm_v[o] {
                    committed[v].push(Node { ord: o as u32, pick: false });
                }
            }
        }

        let mut ords = Vec::with_capacity(n);
        for (i, od) in p.orders.iter().enumerate() {
            let pools: Vec<usize> = p
                .sources
                .iter()
                .enumerate()
                .filter(|(_, s)| s.product == od.product && s.loc < nloc)
                // Magazyn nie bywa źródłem zlecenia do samego siebie (przesunięcie W3 -> W3).
                .filter(|(_, s)| s.loc != od.dest)
                // Przypięte źródło (`source_lock`): wyłącznie ten magazyn.
                .filter(|(_, s)| od.source_lock.map_or(true, |l| s.site_id == l))
                .map(|(k, _)| k)
                .collect();
            let find_src = |site: u32, stop_loc: Option<usize>| -> Option<Src> {
                if let Some(&k) = pools.iter().find(|&&k| p.sources[k].site_id == site) {
                    Some(Src { pool: Some(k), site, loc: p.sources[k].loc })
                } else {
                    stop_loc.filter(|&l| l < nloc).map(|loc| Src { pool: None, site, loc })
                }
            };
            let onboard = od.onboard || (comm_drop[i] && comm_pick[i].is_none());
            let mut frozen = od.frozen.is_some() || onboard || comm_v[i].is_some();
            let mut fixed_v = None;
            let mut fixed_src = None;
            let mut dead: Option<&'static str> = None;
            if dup[i] {
                dead = Some("Zduplikowany klucz zlecenia");
            } else if let Some(r) = forced[i] {
                dead = Some(r);
            } else if od.dest >= nloc {
                dead = Some("Niepoprawna lokalizacja celu zlecenia");
            }
            if dead.is_none() {
                if let Some(cv) = comm_v[i] {
                    if let Some(f) = od.frozen {
                        let site_conflict = !onboard && comm_pick[i].map_or(false, |(s, _)| s != f.source_site);
                        if p.vehicles[cv].id != f.vehicle_id || site_conflict {
                            dead = Some("Zamrożenie sprzeczne z trasą zamrożoną pojazdu");
                        }
                    }
                    fixed_v = Some(cv);
                    if let Some((site, loc)) = comm_pick[i] {
                        fixed_src = find_src(site, Some(loc));
                    } else if let Some(f) = od.frozen {
                        fixed_src = Some(Src { pool: None, site: f.source_site, loc: 0 });
                    }
                } else if let Some(f) = od.frozen {
                    match vidx(f.vehicle_id) {
                        Some(v) if vbad[v] => dead = Some("Pojazd zamrożonego zlecenia ma niepoprawną lokalizację startu"),
                        Some(v) => {
                            fixed_v = Some(v);
                            fixed_src = find_src(f.source_site, None);
                            if onboard && fixed_src.is_none() {
                                fixed_src = Some(Src { pool: None, site: f.source_site, loc: 0 });
                            }
                        }
                        None => dead = Some("Zamrożony pojazd nie istnieje w problemie"),
                    }
                }
            }
            if dead.is_none() && onboard && fixed_v.is_none() {
                dead = Some("Brak pojazdu, w którym jest ładunek");
            }
            if dead.is_none() && frozen && !onboard && fixed_src.is_none() {
                dead = Some("Brak źródła dla zamrożonego zlecenia");
            }
            if dead.is_some() {
                frozen = od.frozen.is_some();
                fixed_v = None;
            }
            let prev_v = od.prev.and_then(|f| vidx(f.vehicle_id));
            ords.push(Ord_ {
                qty: od.qty,
                dest: od.dest,
                deadline: od.deadline_s,
                weight: od.weight,
                frozen,
                onboard,
                fixed_v,
                fixed_src,
                movable: !frozen && dead.is_none(),
                dead,
                has_prev: od.prev.is_some(),
                prev_v,
                prev_site: od.prev.map(|f| f.source_site),
                prev_carrier: prev_v.map(|v| p.vehicles[v].carrier_id),
                banned: p
                    .vehicles
                    .iter()
                    .map(|v| {
                        od.banned_vehicles.contains(&v.id) || od.banned_carriers.contains(&v.carrier_id)
                    })
                    .collect(),
                pools,
            });
        }
        for r in committed.iter_mut() {
            r.retain(|nd| ords[nd.ord as usize].dead.is_none());
        }
        let mut onboard_load = vec![0u32; m];
        for od in &ords {
            if od.onboard && od.dead.is_none() {
                if let Some(v) = od.fixed_v {
                    onboard_load[v] += od.qty;
                }
            }
        }
        let t0 = p.vehicles.iter().map(|v| p.now_s.max(v.ready_s)).collect();
        Ctx { p, o: ords, committed, onboard_load, t0, vbad, extras }
    }

    /// Kara za zmianę planu (γ, γ₂) dla zlecenia niezamrożonego z `prev`.
    fn chg(&self, o: usize, v: usize) -> f64 {
        let od = &self.o[o];
        if od.frozen || !od.has_prev || od.prev_v == Some(v) {
            return 0.0;
        }
        let pr = &self.p.params;
        let mut c = pr.gamma;
        if let Some(pc) = od.prev_carrier {
            if pc != self.p.vehicles[v].carrier_id {
                c += pr.gamma2;
            }
        }
        c
    }

    fn st_start(&self, v: usize) -> St {
        let veh = &self.p.vehicles[v];
        let load = self.onboard_load[v];
        St {
            t: self.t0[v],
            loc: veh.start,
            load,
            peak: load,
            drive: 0,
            cost: 0.0,
            eta: 0,
            bad: load > veh.capacity,
            blocked: false,
        }
    }

    /// Dolna granica kosztu trasy dla stanu częściowego (koszty tylko rosną).
    fn lb(&self, st: &St) -> f64 {
        st.cost + self.p.params.beta * st.drive as f64 / 60.0
    }

    /// Jeden krok symulacji. W trybie ścisłym zwraca błąd przy naruszeniu; w `lenient` oznacza trasę
    /// jako złą, a brakujący odcinek ma czas 0 i stały koszt (zamiast ETA z `u32::MAX`).
    #[allow(clippy::too_many_arguments)]
    fn step(
        &self,
        v: usize,
        st: &mut St,
        n: Node,
        src: &[Src],
        ov: (usize, usize),
        target: usize,
        lenient: bool,
    ) -> Result<(), Fail> {
        let p = self.p;
        let pr = &p.params;
        let cap = p.vehicles[v].capacity;
        let o = n.ord as usize;
        let od = &self.o[o];
        let l = if n.pick {
            if o == ov.0 {
                ov.1
            } else {
                src[o].loc
            }
        } else {
            od.dest
        };
        let tr = p.travel_s[st.loc][l];
        if tr == u32::MAX {
            if !lenient {
                return Err(Fail::NoPath);
            }
            st.bad = true;
            st.blocked = true;
        } else {
            st.t += tr as i64;
            st.drive += tr as u64;
        }
        if n.pick {
            st.load += od.qty;
            if st.load > cap {
                if !lenient {
                    return Err(Fail::Capacity);
                }
                st.bad = true;
            }
            st.peak = st.peak.max(st.load);
            st.t += pr.pickup_service_s as i64;
        } else {
            st.load = st.load.saturating_sub(od.qty);
            let late = if st.blocked { BLOCKED_LATE_MIN } else { ((st.t - od.deadline).max(0)) as f64 / 60.0 };
            let dm = ((st.t - p.now_s).max(0)) as f64 / 60.0;
            st.cost += od.weight * late + pr.alpha * od.weight * dm;
            if o == target {
                st.eta = st.t;
            }
            st.t += pr.dropoff_service_s as i64;
        }
        st.loc = l;
        Ok(())
    }

    /// Pełna (łagodna) ocena trasy.
    fn eval_lenient(&self, v: usize, nodes: &[Node], src: &[Src], ov: (usize, usize), target: usize) -> (St, f64) {
        let mut st = self.st_start(v);
        for n in nodes {
            let _ = self.step(v, &mut st, *n, src, ov, target, true);
        }
        let c = self.lb(&st);
        (st, c)
    }

    fn refresh(&self, sol: &mut Sol, v: usize) {
        if self.vbad[v] {
            sol.rcost[v] = 0.0;
            sol.rbad[v] = true;
            return;
        }
        let (st, c) = self.eval_lenient(v, &sol.routes[v], &sol.src, (NO_TARGET, 0), NO_TARGET);
        sol.rcost[v] = c;
        sol.rbad[v] = st.bad;
    }

    fn total(&self, sol: &Sol) -> f64 {
        let u = self.p.params.unassigned_penalty;
        let mut j: f64 = sol.rcost.iter().sum();
        for (o, a) in sol.assign.iter().enumerate() {
            match a {
                Some(v) => j += self.chg(o, *v),
                None => j += u * self.o[o].weight,
            }
        }
        j
    }

    fn pool_room(&self, sol: &Sol, pool: usize) -> u32 {
        self.p.sources[pool].available.saturating_sub(sol.used[pool])
    }

    /// Najlepsze wstawienie zlecenia do pojazdu (pozycje odbioru i rozładunku oraz magazyn).
    /// Ocena przyrostowa: stan początku trasy jest zapamiętany, pozycje po przekroczeniu pojemności
    /// są ucinane, a kandydaci o koszcie częściowym nie mniejszym niż najlepszy są odrzucani.
    fn best_in_vehicle(
        &self,
        _sc: &mut Vec<Node>,
        sol: &Sol,
        o: usize,
        v: usize,
        cap_seen: &mut bool,
    ) -> Option<Cand> {
        let od = &self.o[o];
        match od.fixed_v {
            Some(fv) if fv != v => return None,
            Some(_) => {}
            None => {
                if od.banned[v] {
                    return None;
                }
            }
        }
        if sol.rbad[v] || self.vbad[v] {
            return None;
        }
        let route = &sol.routes[v];
        let l = route.len();
        let chg = self.chg(o, v);
        let opts: Vec<Src> = if od.onboard {
            vec![NO_SRC]
        } else if let Some(s) = od.fixed_src {
            vec![s]
        } else {
            od.pools
                .iter()
                .filter(|&&k| self.pool_room(sol, k) >= od.qty)
                .map(|&k| Src { pool: Some(k), site: self.p.sources[k].site_id, loc: self.p.sources[k].loc })
                .collect()
        };
        // Stany przed każdą pozycją trasy (nie zależą od wstawianego zlecenia).
        let mut pre: Vec<St> = Vec::with_capacity(l + 1);
        let mut st = self.st_start(v);
        pre.push(st.clone());
        for nd in route {
            let _ = self.step(v, &mut st, *nd, &sol.src, (NO_TARGET, 0), NO_TARGET, true);
            pre.push(st.clone());
        }
        let pn = Node { ord: o as u32, pick: true };
        let dn = Node { ord: o as u32, pick: false };
        let mut best: Option<Cand> = None;
        let mut best_cost = f64::INFINITY;
        for s in opts {
            let ov = (o, s.loc);
            let i_max = if od.onboard { 0 } else { l };
            for i in 0..=i_max {
                let mut run = pre[i].clone();
                if !od.onboard {
                    match self.step(v, &mut run, pn, &sol.src, ov, o, false) {
                        Ok(()) => {}
                        Err(Fail::Capacity) => {
                            *cap_seen = true;
                            continue;
                        }
                        Err(Fail::NoPath) => continue,
                    }
                }
                for j in i..=l {
                    if self.lb(&run) >= best_cost {
                        break;
                    }
                    // Rozładunek przed route[j], potem reszta trasy.
                    let mut e = run.clone();
                    let mut ok = self.step(v, &mut e, dn, &sol.src, ov, o, false).is_ok();
                    if ok {
                        for nd in &route[j..] {
                            if self.lb(&e) >= best_cost {
                                ok = false;
                                break;
                            }
                            match self.step(v, &mut e, *nd, &sol.src, ov, o, false) {
                                Ok(()) => {}
                                Err(Fail::Capacity) => {
                                    *cap_seen = true;
                                    ok = false;
                                    break;
                                }
                                Err(Fail::NoPath) => {
                                    ok = false;
                                    break;
                                }
                            }
                        }
                    }
                    if ok {
                        let new_cost = self.lb(&e);
                        if new_cost < best_cost {
                            best_cost = new_cost;
                            best = Some(Cand {
                                delta: new_cost - sol.rcost[v] + chg,
                                new_cost,
                                v,
                                src: s,
                                i,
                                j,
                                eta: e.eta,
                            });
                        }
                    }
                    if j < l {
                        match self.step(v, &mut run, route[j], &sol.src, ov, o, false) {
                            Ok(()) => {}
                            Err(Fail::Capacity) => {
                                *cap_seen = true;
                                break;
                            }
                            Err(Fail::NoPath) => break,
                        }
                    }
                }
            }
        }
        best
    }

    fn apply(&self, sol: &mut Sol, o: usize, c: &Cand) {
        let route = &mut sol.routes[c.v];
        route.insert(c.j, Node { ord: o as u32, pick: false });
        if !self.o[o].onboard {
            route.insert(c.i, Node { ord: o as u32, pick: true });
            sol.src[o] = c.src;
            if let Some(k) = c.src.pool {
                sol.used[k] += self.o[o].qty;
            }
        }
        sol.assign[o] = Some(c.v);
        sol.rcost[c.v] = c.new_cost;
    }

    fn remove(&self, sol: &mut Sol, o: usize) {
        let Some(v) = sol.assign[o] else { return };
        sol.routes[v].retain(|n| n.ord as usize != o);
        if !self.o[o].onboard {
            if let Some(k) = sol.src[o].pool {
                sol.used[k] -= self.o[o].qty;
            }
        }
        sol.assign[o] = None;
        self.refresh(sol, v);
    }

    /// Rozwiązanie początkowe: trasy zamrożone, potem zachłanne wstawianie wg wagi malejąco i terminu rosnąco.
    fn construct(&self, sc: &mut Vec<Node>) -> Sol {
        let m = self.p.vehicles.len();
        let n = self.o.len();
        let mut sol = Sol {
            routes: self.committed.clone(),
            rcost: vec![0.0; m],
            rbad: vec![false; m],
            assign: vec![None; n],
            src: vec![NO_SRC; n],
            used: vec![0; self.p.sources.len()],
        };
        for o in 0..n {
            if let Some(s) = self.o[o].fixed_src {
                sol.src[o] = s;
            }
        }
        for v in 0..m {
            for nd in &self.committed[v] {
                let o = nd.ord as usize;
                sol.assign[o] = Some(v);
                if nd.pick {
                    if let Some(k) = sol.src[o].pool {
                        sol.used[k] += self.o[o].qty;
                    }
                }
            }
        }
        for v in 0..m {
            self.refresh(&mut sol, v);
        }
        let mut pending: Vec<usize> = (0..n).filter(|&o| sol.assign[o].is_none() && self.o[o].dead.is_none()).collect();
        pending.sort_by(|&a, &b| {
            let (x, y) = (&self.o[a], &self.o[b]);
            y.frozen
                .cmp(&x.frozen)
                .then(y.weight.partial_cmp(&x.weight).unwrap_or(std::cmp::Ordering::Equal))
                .then(x.deadline.cmp(&y.deadline))
                .then(a.cmp(&b))
        });
        let mut cs = false;
        for o in pending {
            let mut best: Option<Cand> = None;
            for v in 0..m {
                if let Some(c) = self.best_in_vehicle(sc, &sol, o, v, &mut cs) {
                    if best.as_ref().map_or(true, |b| c.delta < b.delta) {
                        best = Some(c);
                    }
                }
            }
            if let Some(c) = best {
                self.apply(&mut sol, o, &c);
            }
        }
        sol
    }

    // ---- operatory usuwania ----

    fn removable(&self, sol: &Sol) -> Vec<usize> {
        (0..self.o.len()).filter(|&o| self.o[o].movable && sol.assign[o].is_some()).collect()
    }

    fn pick_q(&self, rng: &mut ChaCha8Rng, avail: usize) -> usize {
        let nm = self.o.iter().filter(|o| o.movable).count();
        let frac: f64 = rng.random_range(0.1..0.4);
        ((nm as f64 * frac).round() as usize).max(1).min(avail)
    }

    fn destroy_random(&self, sol: &mut Sol, rng: &mut ChaCha8Rng) {
        let mut cand = self.removable(sol);
        if cand.is_empty() {
            return;
        }
        let q = self.pick_q(rng, cand.len());
        for _ in 0..q {
            let k = rng.random_range(0..cand.len());
            let o = cand.swap_remove(k);
            self.remove(sol, o);
        }
    }

    fn destroy_worst(&self, sol: &mut Sol, rng: &mut ChaCha8Rng) {
        let cand = self.removable(sol);
        if cand.is_empty() {
            return;
        }
        let q = self.pick_q(rng, cand.len());
        let mut contrib: Vec<(f64, usize)> = Vec::with_capacity(cand.len());
        let mut tmp: Vec<Node> = Vec::new();
        for &o in &cand {
            let v = sol.assign[o].unwrap();
            tmp.clear();
            tmp.extend(sol.routes[v].iter().filter(|n| n.ord as usize != o));
            let (_, without) = self.eval_lenient(v, &tmp, &sol.src, (NO_TARGET, 0), NO_TARGET);
            contrib.push((sol.rcost[v] - without + self.chg(o, v), o));
        }
        contrib.sort_by(|a, b| b.0.partial_cmp(&a.0).unwrap_or(std::cmp::Ordering::Equal).then(a.1.cmp(&b.1)));
        for _ in 0..q {
            let y: f64 = rng.random();
            let idx = ((y.powi(3) * contrib.len() as f64) as usize).min(contrib.len() - 1);
            let (_, o) = contrib.remove(idx);
            self.remove(sol, o);
        }
    }

    // ---- operatory wstawiania ----

    /// Zwraca `false`, gdy przerwano z powodu terminu (rozwiązanie częściowe do odrzucenia).
    fn repair(&self, sol: &mut Sol, regret: bool, sc: &mut Vec<Node>, deadline: Option<Instant>) -> bool {
        let m = self.p.vehicles.len();
        let pending: Vec<usize> = (0..self.o.len())
            .filter(|&o| sol.assign[o].is_none() && self.o[o].dead.is_none())
            .collect();
        if pending.is_empty() {
            return true;
        }
        let late = || deadline.map_or(false, |d| Instant::now() >= d);
        let mut cs = false;
        let mut cache: Vec<Vec<Option<Cand>>> = Vec::with_capacity(pending.len());
        for &o in &pending {
            if late() {
                return false;
            }
            cache.push((0..m).map(|v| self.best_in_vehicle(sc, sol, o, v, &mut cs)).collect());
        }
        let mut alive = vec![true; pending.len()];
        loop {
            if late() {
                return false;
            }
            let mut pick: Option<(usize, Cand, f64, f64)> = None; // (idx, cand, klucz, delta)
            for (k, row) in cache.iter().enumerate() {
                if !alive[k] {
                    continue;
                }
                let mut b1: Option<Cand> = None;
                let mut b2 = f64::INFINITY;
                for c in row.iter().flatten() {
                    match &b1 {
                        None => b1 = Some(*c),
                        Some(b) if c.delta < b.delta => {
                            b2 = b.delta;
                            b1 = Some(*c);
                        }
                        Some(_) => {
                            if c.delta < b2 {
                                b2 = c.delta;
                            }
                        }
                    }
                }
                let Some(b) = b1 else {
                    alive[k] = false;
                    continue;
                };
                let key = if regret {
                    if b2.is_finite() {
                        b2 - b.delta
                    } else {
                        1e12
                    }
                } else {
                    -b.delta
                };
                let better = match &pick {
                    None => true,
                    Some((_, _, pk, pd)) => key > *pk || (key == *pk && b.delta < *pd),
                };
                if better {
                    pick = Some((k, b, key, b.delta));
                }
            }
            let Some((k, c, _, _)) = pick else { break };
            let o = pending[k];
            self.apply(sol, o, &c);
            alive[k] = false;
            for (k2, &o2) in pending.iter().enumerate() {
                if !alive[k2] {
                    continue;
                }
                cache[k2][c.v] = self.best_in_vehicle(sc, sol, o2, c.v, &mut cs);
                if let Some(pool) = c.src.pool {
                    for v2 in 0..m {
                        if v2 == c.v {
                            continue;
                        }
                        let stale = matches!(&cache[k2][v2], Some(x) if x.src.pool == Some(pool))
                            && self.pool_room(sol, pool) < self.o[o2].qty;
                        if stale {
                            cache[k2][v2] = self.best_in_vehicle(sc, sol, o2, v2, &mut cs);
                        }
                    }
                }
            }
        }
        true
    }

    // ---- wyjście ----

    /// Przystanki z ETA oraz zlecenia, których rozładunek leży za zablokowanym odcinkiem trasy zamrożonej.
    fn schedule(&self, sol: &Sol, v: usize) -> (Vec<Stop>, Vec<usize>) {
        let p = self.p;
        let pr = &p.params;
        let veh = &p.vehicles[v];
        let mut out = Vec::with_capacity(sol.routes[v].len());
        let mut blocked_ords = Vec::new();
        if self.vbad[v] {
            return (out, blocked_ords);
        }
        let mut t = self.t0[v];
        let mut loc = veh.start;
        let mut blocked = false;
        for n in &sol.routes[v] {
            let o = n.ord as usize;
            let l = if n.pick { sol.src[o].loc } else { self.o[o].dest };
            let tr = p.travel_s[loc][l];
            if tr == u32::MAX {
                blocked = true;
            } else {
                t += tr as i64;
            }
            let key = p.orders[o].key.clone();
            if n.pick {
                out.push(Stop { order_key: key, kind: StopKind::Pickup { source_site: sol.src[o].site }, loc: l, eta_s: t });
                t += pr.pickup_service_s as i64;
            } else {
                if blocked {
                    blocked_ords.push(o);
                }
                out.push(Stop { order_key: key, kind: StopKind::Dropoff, loc: l, eta_s: t });
                t += pr.dropoff_service_s as i64;
            }
            loc = l;
        }
        (out, blocked_ords)
    }

    fn explain(&self, sol: &Sol, o: usize, sc: &mut Vec<Node>) -> WhySpec {
        let p = self.p;
        let od = &self.o[o];
        let v = sol.assign[o].expect("przydzielone");
        let src = sol.src[o];
        let (ev, _) = self.eval_lenient(v, &sol.routes[v], &sol.src, (o, src.loc), o);
        let free = p.vehicles[v].capacity.saturating_sub(ev.peak);
        // Magazyn dalszy: najbliższy (do celu) magazyn z produktem nie miał towaru dla tego zlecenia.
        let nearest = od
            .pools
            .iter()
            .copied()
            .min_by_key(|&k| p.travel_s[p.sources[k].loc][od.dest]);
        let mut far = match (nearest, src.pool) {
            (Some(nk), Some(ck)) if nk != ck => self.pool_room(sol, nk) < od.qty,
            _ => false,
        };
        let same_vehicle = od.has_prev && od.prev_v == Some(v);
        let source_changed = same_vehicle && od.prev_site.map_or(false, |s| s != src.site);
        if source_changed {
            far = true; // dopisek „towar z {magazyn}”
        }
        let mut spec = WhySpec {
            code: WhyKind::Unchanged,
            alt_vehicle_id: 0,
            delta_min: 0,
            free_units: free,
            refused_carrier_id: 0,
            source_site: src.site,
            far_source: far,
            critical: od.weight >= 100.0,
        };
        if od.frozen || (same_vehicle && !source_changed) {
            return spec;
        }
        if let Some(&c) = p.orders[o].banned_carriers.last() {
            spec.code = if p.orders[o].expired_carriers.contains(&c) { WhyKind::AfterExpiry } else { WhyKind::AfterRefusal };
            spec.refused_carrier_id = c;
            return spec;
        }
        if same_vehicle {
            // Ten sam pojazd, inny magazyn: zdanie jak przy utrzymanym przydziale, z dopiskiem o magazynie.
            return spec;
        }
        let mut s2 = sol.clone();
        self.remove(&mut s2, o);
        let mut best_alt: Option<Cand> = None;
        let mut any_cand = false;
        let mut cap_seen = false;
        for v2 in 0..p.vehicles.len() {
            if v2 == v || od.banned[v2] {
                continue;
            }
            any_cand = true;
            if let Some(c) = self.best_in_vehicle(sc, &s2, o, v2, &mut cap_seen) {
                if best_alt.as_ref().map_or(true, |b| c.delta < b.delta) {
                    best_alt = Some(c);
                }
            }
        }
        match best_alt {
            Some(c) => {
                spec.code = WhyKind::Fastest;
                spec.alt_vehicle_id = p.vehicles[c.v].id;
                let d = (c.eta - ev.eta) as f64 / 60.0;
                spec.delta_min = d.round().max(0.0) as u32;
            }
            None => {
                spec.code = if any_cand && cap_seen { WhyKind::OnlyCapacity } else { WhyKind::OnlyAvailable };
            }
        }
        spec
    }

    fn unassigned_reason(&self, sol: &Sol, o: usize, sc: &mut Vec<Node>) -> String {
        let od = &self.o[o];
        if let Some(r) = od.dead {
            return r.to_string();
        }
        if self.p.vehicles.is_empty() {
            return "Brak dostępnych pojazdów".into();
        }
        if od.banned.iter().all(|&b| b) {
            return "Wszyscy przewoźnicy odmówili".into();
        }
        if !od.pools.iter().any(|&k| self.pool_room(sol, k) >= od.qty) {
            if let Some(site) = self.p.orders[o].source_lock {
                let name = self.p.sources.iter().find(|s| s.site_id == site).map_or(String::new(), |s| format!(" {}", s.name));
                return format!("Brak towaru we wskazanym magazynie{name} (nr {site})");
            }
            return "Brak towaru w magazynach".into();
        }
        let mut cap_seen = false;
        let mut any = false;
        for v in 0..self.p.vehicles.len() {
            if self.best_in_vehicle(sc, sol, o, v, &mut cap_seen).is_some() {
                any = true;
            }
        }
        if !any && !cap_seen {
            return "Brak przejazdu do celu (zablokowane odcinki)".into();
        }
        "Brak wolnej pojemności przed terminem".into()
    }

    fn build_plan(&self, sol: &Sol, cost: f64, iterations: u32, elapsed_ms: u32) -> Plan {
        let p = self.p;
        let mut sc = Vec::new();
        let mut blocked_all: Vec<bool> = vec![false; self.o.len()];
        let routes: Vec<RouteOut> = (0..p.vehicles.len())
            .map(|v| {
                let (stops, blocked) = self.schedule(sol, v);
                for o in blocked {
                    blocked_all[o] = true;
                }
                RouteOut { vehicle_id: p.vehicles[v].id, stops }
            })
            .collect();
        let mut eta_pick: HashMap<&str, i64> = HashMap::new();
        let mut eta_drop: HashMap<&str, i64> = HashMap::new();
        for r in &routes {
            for s in &r.stops {
                match s.kind {
                    StopKind::Pickup { .. } => eta_pick.insert(s.order_key.as_str(), s.eta_s),
                    StopKind::Dropoff => eta_drop.insert(s.order_key.as_str(), s.eta_s),
                };
            }
        }
        let mut items = Vec::new();
        let mut unassigned = Vec::new();
        for (o, od) in self.o.iter().enumerate() {
            let key = p.orders[o].key.as_str();
            let Some(v) = sol.assign[o] else {
                unassigned.push(UnassignedOut { order_key: key.to_string(), reason: self.unassigned_reason(sol, o, &mut sc) });
                continue;
            };
            let veh = &p.vehicles[v];
            let spec = self.explain(sol, o, &mut sc);
            let eta_d = eta_drop.get(key).copied().unwrap_or(0);
            let eta_p = eta_pick.get(key).copied().unwrap_or(p.now_s);
            let change = match p.orders[o].prev {
                Some(f) if f.vehicle_id == veh.id => Change::Kept,
                Some(_) => Change::Moved,
                None if od.frozen => Change::Kept,
                None => Change::New,
            };
            let name_of_veh = |id: u32| p.vehicles.iter().find(|x| x.id == id);
            let carrier_name = |id: u32| {
                p.vehicles.iter().find(|x| x.carrier_id == id).map(|x| x.carrier_name.as_str()).unwrap_or("")
            };
            let src_name = p.sources.iter().find(|s| s.site_id == spec.source_site).map(|s| s.name.as_str()).unwrap_or("");
            let names = WhyNames {
                vehicle: &veh.name,
                carrier: &veh.carrier_name,
                alt_vehicle: name_of_veh(spec.alt_vehicle_id).map(|x| x.name.as_str()).unwrap_or(""),
                refused_carrier: carrier_name(spec.refused_carrier_id),
                source: src_name,
            };
            let mut late_min = ((eta_d - od.deadline).max(0)) as f64 / 60.0;
            let mut why = render_why(&spec, &names);
            if blocked_all[o] {
                late_min = late_min.max(BLOCKED_LATE_MIN);
                why = format!("{} ({}): {}", veh.name, veh.carrier_name, BLOCKED_REASON).chars().take(120).collect();
            }
            items.push(ItemOut {
                order_key: key.to_string(),
                vehicle_id: veh.id,
                carrier_id: veh.carrier_id,
                source_site: spec.source_site,
                eta_pickup_s: eta_p,
                eta_delivery_s: eta_d,
                late_min,
                why,
                why_spec: spec,
                change,
                frozen: od.frozen,
            });
        }
        unassigned.extend(self.extras.iter().cloned());
        Plan { routes, items, unassigned, cost, iterations, elapsed_ms }
    }
}

fn roulette(rng: &mut ChaCha8Rng, w: &[f64]) -> usize {
    let tot: f64 = w.iter().sum();
    let mut x = rng.random::<f64>() * tot;
    for (i, &wi) in w.iter().enumerate() {
        if x < wi {
            return i;
        }
        x -= wi;
    }
    w.len() - 1
}

pub(crate) fn solve(p: &Problem) -> Plan {
    let start = Instant::now();
    let ctx = Ctx::new(p);
    let mut rng = ChaCha8Rng::seed_from_u64(p.params.seed);
    let mut sc: Vec<Node> = Vec::new();
    let init = ctx.construct(&mut sc);
    let j0 = ctx.total(&init);
    let mut best = init.clone();
    let mut jbest = j0;
    let mut cur = init;
    let mut jcur = j0;

    // Temperatura: rozwiązanie o 5% gorsze przyjmowane z p = 0,5. Z kosztu wyłączamy stałe składniki:
    // karę za nieprzydzielone i trasy z zablokowanym odcinkiem zamrożonym.
    let pen: f64 = (0..ctx.o.len())
        .filter(|&o| cur.assign[o].is_none())
        .map(|o| p.params.unassigned_penalty * ctx.o[o].weight)
        .sum();
    let bad_cost: f64 = (0..cur.routes.len()).filter(|&v| cur.rbad[v]).map(|v| cur.rcost[v]).sum();
    let t0 = 0.05 * (j0 - pen - bad_cost).max(1.0) / std::f64::consts::LN_2;

    // Nic do usunięcia: ewentualne wstawienia zostały już wyczerpane w rozwiązaniu początkowym.
    let has_work = !ctx.removable(&cur).is_empty() && p.params.time_limit_ms > 0; // 0 ms = tylko rozwiązanie początkowe
    let max_iters = p.params.max_iters;
    // Zegar obowiązuje tylko bez limitu iteracji (determinizm przy `max_iters > 0`).
    let soft_ms = p.params.time_limit_ms as f64 * TIME_FRACTION;
    let soft_deadline = start + Duration::from_secs_f64(soft_ms / 1000.0);
    let deadline = if max_iters == 0 { Some(soft_deadline) } else { None };
    let mut dw = [1.0f64; 2];
    let mut rw = [1.0f64; 2];
    let mut dscore = [0.0f64; 2];
    let mut rscore = [0.0f64; 2];
    let mut duse = [0u32; 2];
    let mut ruse = [0u32; 2];
    let mut it: u32 = 0;
    while has_work {
        if max_iters > 0 && it >= max_iters {
            break;
        }
        let now = Instant::now();
        if deadline.map_or(false, |d| now >= d) {
            break;
        }
        let frac = if max_iters > 0 {
            it as f64 / max_iters as f64
        } else {
            (now - start).as_secs_f64() * 1000.0 / soft_ms.max(1.0)
        };
        let temp = (t0 * (1.0 - frac)).max(1e-9);
        let d = roulette(&mut rng, &dw);
        let r = roulette(&mut rng, &rw);
        duse[d] += 1;
        ruse[r] += 1;
        let mut cand = cur.clone();
        if d == 0 {
            ctx.destroy_random(&mut cand, &mut rng);
        } else {
            ctx.destroy_worst(&mut cand, &mut rng);
        }
        if !ctx.repair(&mut cand, r == 1, &mut sc, deadline) {
            break; // termin w trakcie naprawy: odrzucamy rozwiązanie częściowe
        }
        let jc = ctx.total(&cand);
        let mut reward = 0.0;
        if jc < jbest - 1e-9 {
            best = cand.clone();
            jbest = jc;
            reward = 33.0;
            cur = cand;
            jcur = jc;
        } else if jc < jcur - 1e-9 {
            reward = 13.0;
            cur = cand;
            jcur = jc;
        } else if jc > jcur + 1e-9 {
            if rng.random::<f64>() < (-(jc - jcur) / temp).exp() {
                reward = 9.0;
                cur = cand;
                jcur = jc;
            }
        } else {
            cur = cand;
            jcur = jc;
        }
        dscore[d] += reward;
        rscore[r] += reward;
        it += 1;
        if it % 50 == 0 {
            for k in 0..2 {
                if duse[k] > 0 {
                    dw[k] = (0.9 * dw[k] + 0.1 * dscore[k] / duse[k] as f64).max(0.01);
                }
                if ruse[k] > 0 {
                    rw[k] = (0.9 * rw[k] + 0.1 * rscore[k] / ruse[k] as f64).max(0.01);
                }
                dscore[k] = 0.0;
                rscore[k] = 0.0;
                duse[k] = 0;
                ruse[k] = 0;
            }
        }
    }
    let mut plan = ctx.build_plan(&best, jbest, it, 0);
    plan.elapsed_ms = start.elapsed().as_millis().min(u32::MAX as u128) as u32;
    plan
}
