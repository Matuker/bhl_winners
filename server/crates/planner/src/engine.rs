//! Silnik ALNS: reprezentacja rozwiązania, funkcja celu, operatory, akceptacja, wyjaśnienia.

use crate::why::{render_why, WhyNames};
use crate::*;
use rand::{Rng, SeedableRng};
use rand_chacha::ChaCha8Rng;
use std::collections::HashMap;
use std::time::Instant;

/// Czas „przejazdu” traktowany jako kara przy brakującym połączeniu w trasie już istniejącej (zamrożonej).
const BIG_S: u64 = 10_000_000;
const NO_TARGET: usize = usize::MAX;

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
    /// Nie może być usunięte w operatorach usuwania.
    movable: bool,
    dead: Option<&'static str>,
    has_prev: bool,
    prev_v: Option<usize>,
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

struct Ev {
    cost: f64,
    eta: i64,
    peak: u32,
    bad: bool,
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
        let mut key_idx: HashMap<&str, usize> = HashMap::new();
        for (i, o) in p.orders.iter().enumerate() {
            key_idx.entry(o.key.as_str()).or_insert(i);
        }
        let vidx = |id: u32| p.vehicles.iter().position(|v| v.id == id);
        let mut comm_v: Vec<Option<usize>> = vec![None; n];
        let mut comm_pick: Vec<Option<(u32, usize)>> = vec![None; n];
        let mut comm_drop = vec![false; n];
        let mut committed: Vec<Vec<Node>> = vec![Vec::new(); m];
        for (vi, veh) in p.vehicles.iter().enumerate() {
            for st in &veh.committed {
                let Some(&o) = key_idx.get(st.order_key.as_str()) else { continue };
                if matches!(comm_v[o], Some(cv) if cv != vi) {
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

        let mut onboard_load = vec![0u32; m];
        let mut ords = Vec::with_capacity(n);
        for (i, od) in p.orders.iter().enumerate() {
            let pools: Vec<usize> = p
                .sources
                .iter()
                .enumerate()
                .filter(|(_, s)| s.product == od.product)
                .map(|(k, _)| k)
                .collect();
            let find_src = |site: u32, stop_loc: Option<usize>| -> Option<Src> {
                if let Some(&k) = pools.iter().find(|&&k| p.sources[k].site_id == site) {
                    Some(Src { pool: Some(k), site, loc: p.sources[k].loc })
                } else {
                    stop_loc.map(|loc| Src { pool: None, site, loc })
                }
            };
            let onboard = od.onboard || (comm_drop[i] && comm_pick[i].is_none());
            let mut frozen = od.frozen.is_some() || onboard || comm_v[i].is_some();
            let mut fixed_v = None;
            let mut fixed_src = None;
            let mut dead = None;
            if let Some(cv) = comm_v[i] {
                fixed_v = Some(cv);
                if let Some((site, loc)) = comm_pick[i] {
                    fixed_src = find_src(site, Some(loc));
                } else if let Some(f) = od.frozen {
                    fixed_src = Some(Src { pool: None, site: f.source_site, loc: 0 });
                }
            } else if let Some(f) = od.frozen {
                match vidx(f.vehicle_id) {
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
            if dead.is_none() && onboard && fixed_v.is_none() {
                dead = Some("Brak pojazdu, w którym jest ładunek");
            }
            if dead.is_none() && frozen && !onboard && fixed_src.is_none() {
                dead = Some("Brak źródła dla zamrożonego zlecenia");
            }
            if dead.is_some() {
                frozen = od.frozen.is_some();
            }
            if onboard && dead.is_none() {
                if let Some(v) = fixed_v {
                    onboard_load[v] += od.qty;
                }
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
        let t0 = p.vehicles.iter().map(|v| p.now_s.max(v.ready_s)).collect();
        Ctx { p, o: ords, committed, onboard_load, t0 }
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

    /// Koszt trasy (jazda + składniki per zlecenie). W trybie `lenient` nie przerywa przy naruszeniach.
    fn eval(
        &self,
        v: usize,
        nodes: &[Node],
        src: &[Src],
        ov: (usize, usize),
        target: usize,
        lenient: bool,
    ) -> Result<Ev, Fail> {
        let p = self.p;
        let pr = &p.params;
        let veh = &p.vehicles[v];
        let cap = veh.capacity;
        let mut t = self.t0[v];
        let mut loc = veh.start;
        let mut load = self.onboard_load[v];
        let mut peak = load;
        let mut bad = false;
        if load > cap {
            if !lenient {
                return Err(Fail::Capacity);
            }
            bad = true;
        }
        let mut drive: u64 = 0;
        let mut cost = 0.0;
        let mut eta_t = 0;
        for n in nodes {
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
            let tr = p.travel_s[loc][l];
            let tr = if tr == u32::MAX {
                if !lenient {
                    return Err(Fail::NoPath);
                }
                bad = true;
                BIG_S
            } else {
                tr as u64
            };
            t += tr as i64;
            drive += tr;
            if n.pick {
                load += od.qty;
                if load > cap {
                    if !lenient {
                        return Err(Fail::Capacity);
                    }
                    bad = true;
                }
                peak = peak.max(load);
                t += pr.pickup_service_s as i64;
            } else {
                load = load.saturating_sub(od.qty);
                let late = ((t - od.deadline).max(0)) as f64 / 60.0;
                let dm = ((t - p.now_s).max(0)) as f64 / 60.0;
                cost += od.weight * late + pr.alpha * od.weight * dm;
                if o == target {
                    eta_t = t;
                }
                t += pr.dropoff_service_s as i64;
            }
            loc = l;
        }
        cost += pr.beta * drive as f64 / 60.0;
        Ok(Ev { cost, eta: eta_t, peak, bad })
    }

    fn refresh(&self, sol: &mut Sol, v: usize) {
        let ev = self
            .eval(v, &sol.routes[v], &sol.src, (NO_TARGET, 0), NO_TARGET, true)
            .ok()
            .expect("tryb lenient nie zwraca błędu");
        sol.rcost[v] = ev.cost;
        sol.rbad[v] = ev.bad;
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
    fn best_in_vehicle(
        &self,
        sc: &mut Vec<Node>,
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
        if sol.rbad[v] {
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
        let mut best: Option<Cand> = None;
        for s in opts {
            let i_max = if od.onboard { 0 } else { l };
            for i in 0..=i_max {
                for j in i..=l {
                    sc.clear();
                    if od.onboard {
                        sc.extend_from_slice(&route[..j]);
                    } else {
                        sc.extend_from_slice(&route[..i]);
                        sc.push(Node { ord: o as u32, pick: true });
                        sc.extend_from_slice(&route[i..j]);
                    }
                    sc.push(Node { ord: o as u32, pick: false });
                    sc.extend_from_slice(&route[j..]);
                    match self.eval(v, sc, &sol.src, (o, s.loc), o, false) {
                        Ok(ev) => {
                            let delta = ev.cost - sol.rcost[v] + chg;
                            if best.as_ref().map_or(true, |b| delta < b.delta) {
                                best = Some(Cand { delta, new_cost: ev.cost, v, src: s, i, j, eta: ev.eta });
                            }
                        }
                        Err(Fail::Capacity) => *cap_seen = true,
                        Err(Fail::NoPath) => {}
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
        for v in 0..m {
            for nd in &self.committed[v] {
                let o = nd.ord as usize;
                sol.assign[o] = Some(v);
                if let Some(s) = self.o[o].fixed_src {
                    sol.src[o] = s;
                }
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
            let without = self
                .eval(v, &tmp, &sol.src, (NO_TARGET, 0), NO_TARGET, true)
                .ok()
                .map_or(0.0, |e| e.cost);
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

    fn repair(&self, sol: &mut Sol, regret: bool, sc: &mut Vec<Node>) {
        let m = self.p.vehicles.len();
        let pending: Vec<usize> = (0..self.o.len())
            .filter(|&o| sol.assign[o].is_none() && self.o[o].dead.is_none())
            .collect();
        if pending.is_empty() {
            return;
        }
        let mut cs = false;
        let mut cache: Vec<Vec<Option<Cand>>> = pending
            .iter()
            .map(|&o| (0..m).map(|v| self.best_in_vehicle(sc, sol, o, v, &mut cs)).collect())
            .collect();
        let mut alive = vec![true; pending.len()];
        loop {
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
    }

    // ---- wyjście ----

    fn schedule(&self, sol: &Sol, v: usize) -> Vec<Stop> {
        let p = self.p;
        let pr = &p.params;
        let veh = &p.vehicles[v];
        let mut t = self.t0[v];
        let mut loc = veh.start;
        let mut out = Vec::with_capacity(sol.routes[v].len());
        for n in &sol.routes[v] {
            let o = n.ord as usize;
            let l = if n.pick { sol.src[o].loc } else { self.o[o].dest };
            let tr = p.travel_s[loc][l];
            t += if tr == u32::MAX { BIG_S as i64 } else { tr as i64 };
            let key = p.orders[o].key.clone();
            if n.pick {
                out.push(Stop { order_key: key, kind: StopKind::Pickup { source_site: sol.src[o].site }, loc: l, eta_s: t });
                t += pr.pickup_service_s as i64;
            } else {
                out.push(Stop { order_key: key, kind: StopKind::Dropoff, loc: l, eta_s: t });
                t += pr.dropoff_service_s as i64;
            }
            loc = l;
        }
        out
    }

    fn explain(&self, sol: &Sol, o: usize, sc: &mut Vec<Node>) -> WhySpec {
        let p = self.p;
        let od = &self.o[o];
        let v = sol.assign[o].expect("przydzielone");
        let src = sol.src[o];
        let ev = self
            .eval(v, &sol.routes[v], &sol.src, (o, src.loc), o, true)
            .ok()
            .expect("lenient");
        let free = p.vehicles[v].capacity.saturating_sub(ev.peak);
        // Magazyn dalszy: najbliższy (do celu) magazyn z produktem nie miał towaru dla tego zlecenia.
        let nearest = od
            .pools
            .iter()
            .copied()
            .min_by_key(|&k| p.travel_s[p.sources[k].loc][od.dest]);
        let far = match (nearest, src.pool) {
            (Some(nk), Some(ck)) if nk != ck => self.pool_room(sol, nk) < od.qty,
            _ => false,
        };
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
        if od.frozen || (od.has_prev && od.prev_v == Some(v)) {
            return spec;
        }
        if let Some(&c) = p.orders[o].banned_carriers.first() {
            spec.code = WhyKind::AfterRefusal;
            spec.refused_carrier_id = c;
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
        let routes: Vec<RouteOut> = (0..p.vehicles.len())
            .map(|v| RouteOut { vehicle_id: p.vehicles[v].id, stops: self.schedule(sol, v) })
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
            items.push(ItemOut {
                order_key: key.to_string(),
                vehicle_id: veh.id,
                carrier_id: veh.carrier_id,
                source_site: spec.source_site,
                eta_pickup_s: eta_p,
                eta_delivery_s: eta_d,
                late_min: ((eta_d - od.deadline).max(0)) as f64 / 60.0,
                why: render_why(&spec, &names),
                why_spec: spec,
                change,
                frozen: od.frozen,
            });
        }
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

    // Temperatura: rozwiązanie o 5% gorsze (bez stałej kary za nieprzydzielone) przyjmowane z p = 0,5.
    let pen: f64 = (0..ctx.o.len())
        .filter(|&o| cur.assign[o].is_none())
        .map(|o| p.params.unassigned_penalty * ctx.o[o].weight)
        .sum();
    let t0 = 0.05 * (j0 - pen).max(1.0) / std::f64::consts::LN_2;

    let has_work = ctx.o.iter().any(|o| o.movable);
    let max_iters = p.params.max_iters;
    let limit_ms = p.params.time_limit_ms as u128;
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
        let el = start.elapsed();
        if el.as_millis() >= limit_ms {
            break;
        }
        let frac = if max_iters > 0 {
            it as f64 / max_iters as f64
        } else {
            el.as_secs_f64() * 1000.0 / limit_ms.max(1) as f64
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
        ctx.repair(&mut cand, r == 1, &mut sc);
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
