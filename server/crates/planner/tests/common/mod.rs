//! Wspólne narzędzia testów odbiorczych R4 (spec 04, 10 §2 „R4 — planista”).
//!
//! Wszystko tutaj jest napisane wprost ze specyfikacji, bez korzystania z kodu planisty:
//! własny generator instancji (SplitMix64), niezależny weryfikator ograniczeń twardych (04 §2),
//! weryfikator zamrożenia (04 §5), spójność pozycji planu z trasami i funkcja celu (04 §3).
#![allow(dead_code)]

use std::collections::{BTreeMap, BTreeSet};
use sz_planner::*;

pub const SERWIS_ODBIOR_S: i64 = 300;
pub const SERWIS_ROZLADUNEK_S: i64 = 300;
pub const POWOD_BRAK_TOWARU: &str = "Brak towaru w magazynach";
pub const POWOD_BRAK_POJEMNOSCI: &str = "Brak wolnej pojemności przed terminem";
pub const POWOD_ODMOWY: &str = "Wszyscy przewoźnicy odmówili";
pub const TERAZ: i64 = 1_000_000;

// ---------------------------------------------------------------------------------------------
// Generator liczb losowych (własny, deterministyczny)
// ---------------------------------------------------------------------------------------------

pub struct Los(u64);

impl Los {
    pub fn new(seed: u64) -> Self {
        Los(seed.wrapping_mul(0x2545_F491_4F6C_DD1D) ^ 0x9E37_79B9_7F4A_7C15)
    }
    pub fn u64(&mut self) -> u64 {
        self.0 = self.0.wrapping_add(0x9E37_79B9_7F4A_7C15);
        let mut z = self.0;
        z = (z ^ (z >> 30)).wrapping_mul(0xBF58_476D_1CE4_E5B9);
        z = (z ^ (z >> 27)).wrapping_mul(0x94D0_49BB_1331_11EB);
        z ^ (z >> 31)
    }
    /// Liczba z przedziału [lo, hi).
    pub fn zakres(&mut self, lo: u64, hi: u64) -> u64 {
        assert!(hi > lo);
        lo + self.u64() % (hi - lo)
    }
    pub fn i(&mut self, lo: i64, hi: i64) -> i64 {
        lo + (self.u64() % (hi - lo) as u64) as i64
    }
    pub fn f(&mut self) -> f64 {
        (self.u64() >> 11) as f64 / (1u64 << 53) as f64
    }
    pub fn szansa(&mut self, p: f64) -> bool {
        self.f() < p
    }
    pub fn wybierz<T: Copy>(&mut self, xs: &[T]) -> T {
        xs[self.zakres(0, xs.len() as u64) as usize]
    }
}

// ---------------------------------------------------------------------------------------------
// Budowanie problemów
// ---------------------------------------------------------------------------------------------

/// Parametry z wagami domyślnymi, z limitem czasu tak dużym, że wiąże tylko `max_iters`.
pub fn parametry(seed: u64, max_iters: u32) -> Params {
    Params { seed, max_iters, time_limit_ms: 600_000, ..Params::default() }
}

pub fn pojazd(id: u32, carrier_id: u32, name: &str, carrier_name: &str, capacity: u32, start: usize) -> VehicleIn {
    VehicleIn {
        id,
        carrier_id,
        name: name.to_string(),
        carrier_name: carrier_name.to_string(),
        capacity,
        start,
        ready_s: TERAZ,
        committed: vec![],
    }
}

pub fn zlecenie(key: &str, product: u8, qty: u32, dest: usize, deadline_s: i64, weight: f64) -> OrderIn {
    OrderIn {
        key: key.to_string(),
        product,
        qty,
        dest,
        deadline_s,
        weight,
        frozen: None,
        prev: None,
        banned_vehicles: vec![],
        banned_carriers: vec![],
        expired_carriers: vec![],
        onboard: false,
        source_lock: None,
    }
}

pub fn zrodlo(site_id: u32, name: &str, loc: usize, product: u8, available: u32) -> SourceIn {
    SourceIn { site_id, name: name.to_string(), loc, product, available }
}

/// Macierz symetryczna z listy krawędzi (s); przekątna 0, brakujące pary — `u32::MAX`.
pub fn macierz_sym(n: usize, krawedzie: &[(usize, usize, u32)]) -> Vec<Vec<u32>> {
    let mut m = vec![vec![u32::MAX; n]; n];
    for (i, row) in m.iter_mut().enumerate() {
        row[i] = 0;
    }
    for &(a, b, s) in krawedzie {
        m[a][b] = s;
        m[b][a] = s;
    }
    m
}

pub struct Opcje {
    pub nv: usize,
    pub no: usize,
    pub nw: usize,
    /// Zakres pojemności pojazdów [lo, hi).
    pub poj: (u64, u64),
    /// Zakres `available` w magazynach [lo, hi).
    pub zapas: (u64, u64),
    /// Zakres ilości w zleceniu [lo, hi).
    pub ilosc: (u64, u64),
    /// Udział par lokalizacji bez przejazdu (`u32::MAX`).
    pub brak_przejazdu: f64,
    /// Udział pojazdów gotowych dopiero w przyszłości.
    pub gotowosc_pozniej: f64,
}

impl Opcje {
    pub fn zwykle(nv: usize, no: usize, nw: usize) -> Self {
        Opcje { nv, no, nw, poj: (6, 21), zapas: (0, 40), ilosc: (1, 8), brak_przejazdu: 0.0, gotowosc_pozniej: 0.3 }
    }
}

/// Losowa instancja: lokalizacje 0..nw to magazyny, potem starty pojazdów, potem cele zleceń.
/// Identyfikatory pojazdów nie są kolejnymi liczbami od 0 (wykrywa mylenie indeksu z `id`).
pub fn instancja(los: &mut Los, o: &Opcje) -> Problem {
    let nloc = o.nw + o.nv + o.no;
    let pkt: Vec<(f64, f64)> = (0..nloc).map(|_| (los.f() * 30.0, los.f() * 30.0)).collect();
    let mut travel_s = vec![vec![0u32; nloc]; nloc];
    for i in 0..nloc {
        for j in 0..nloc {
            if i == j {
                continue;
            }
            if o.brak_przejazdu > 0.0 && los.szansa(o.brak_przejazdu) {
                travel_s[i][j] = u32::MAX;
                continue;
            }
            let d = ((pkt[i].0 - pkt[j].0).powi(2) + (pkt[i].1 - pkt[j].1).powi(2)).sqrt();
            travel_s[i][j] = (d * 120.0 * (1.0 + 0.15 * los.f())).round().max(1.0) as u32;
        }
    }
    let nc = ((o.nv + 1) / 2).max(2).min(o.nv.max(1));
    let vehicles: Vec<VehicleIn> = (0..o.nv)
        .map(|i| {
            let id = 10 + 3 * i as u32;
            let c = 1 + (i % nc) as u32;
            let mut v = pojazd(
                id,
                c,
                &format!("K{id}"),
                &format!("Przewoźnik{c}"),
                los.zakres(o.poj.0, o.poj.1) as u32,
                o.nw + i,
            );
            if los.szansa(o.gotowosc_pozniej) {
                v.ready_s = TERAZ + los.i(60, 3600);
            }
            v
        })
        .collect();
    let mut sources = Vec::new();
    for w in 0..o.nw {
        for pr in 0..2u8 {
            sources.push(zrodlo(500 + w as u32, &format!("W{}", w + 1), w, pr, los.zakres(o.zapas.0, o.zapas.1) as u32));
        }
    }
    let wagi = [100.0, 30.0, 10.0, 3.0];
    let orders = (0..o.no)
        .map(|i| {
            let key = if i % 3 == 2 { format!("need:a{i}-{}", i * 7) } else { format!("order:{}", 100 + i) };
            zlecenie(
                &key,
                los.zakres(0, 2) as u8,
                los.zakres(o.ilosc.0, o.ilosc.1) as u32,
                o.nw + o.nv + i,
                TERAZ + los.i(-1800, 20_000),
                los.wybierz(&wagi),
            )
        })
        .collect();
    Problem { now_s: TERAZ, vehicles, orders, sources, travel_s, params: parametry(los.u64(), 30) }
}

fn serwis(k: &StopKind) -> i64 {
    match k {
        StopKind::Pickup { .. } => SERWIS_ODBIOR_S,
        StopKind::Dropoff => SERWIS_ROZLADUNEK_S,
    }
}

/// Instancja „po upływie czasu” zbudowana z planu poprzedniego przeliczenia (04 §5):
/// część tras jest przycięta (zlecenia dostarczone znikają, odebrane jadą jako `onboard`
/// z samym rozładunkiem w `committed`), część zleceń jest zamrożona z `committed`, część
/// zamrożona bez przystanków, część wolna z `prev`, część z wykluczeniami, plus nowe zlecenia.
pub struct Przyrostowa {
    pub p0: Problem,
    pub plan0: Plan,
    pub p1: Problem,
}

pub fn instancja_przyrostowa(seed: u64) -> Przyrostowa {
    let mut los = Los::new(seed);
    let nv = los.zakres(3, 9) as usize;
    let no = los.zakres(5, 31) as usize;
    let nw = los.zakres(2, 4) as usize;
    let mut p0 = instancja(&mut los, &Opcje::zwykle(nv, no, nw));
    p0.params = parametry(seed, 25);
    let plan0 = solve(&p0);
    let mut p1 = p0.clone();
    p1.params = parametry(seed.wrapping_mul(7919).wrapping_add(13), 60);

    let zl: BTreeMap<String, OrderIn> = p0.orders.iter().map(|o| (o.key.clone(), o.clone())).collect();
    let mut usuniete: BTreeSet<String> = BTreeSet::new();
    let mut zamr: BTreeMap<String, Fixed> = BTreeMap::new();
    let mut onboard: BTreeSet<String> = BTreeSet::new();
    let mut prev: BTreeMap<String, Fixed> = BTreeMap::new();

    for r in &plan0.routes {
        let vi = p1.vehicles.iter().position(|v| v.id == r.vehicle_id).expect("trasa znanego pojazdu");
        let st = &r.stops;
        let cut = if !st.is_empty() && los.szansa(0.5) { los.zakres(1, st.len() as u64 + 1) as usize } else { 0 };
        let mut odebrane: BTreeMap<String, u32> = BTreeMap::new();
        let mut dostarczone: BTreeSet<String> = BTreeSet::new();
        for s in &st[..cut] {
            match s.kind {
                StopKind::Pickup { source_site } => {
                    let o = &zl[&s.order_key];
                    odebrane.insert(s.order_key.clone(), source_site);
                    // Odbiór zmniejszył stan magazynu.
                    let src = p1
                        .sources
                        .iter_mut()
                        .find(|x| x.site_id == source_site && x.product == o.product)
                        .expect("odbiór z istniejącego źródła");
                    src.available = src.available.saturating_sub(o.qty);
                }
                StopKind::Dropoff => {
                    dostarczone.insert(s.order_key.clone());
                }
            }
        }
        if cut > 0 {
            let last = &st[cut - 1];
            p1.vehicles[vi].start = last.loc;
            p1.vehicles[vi].ready_s = last.eta_s + serwis(&last.kind);
        }
        let mut w_committed: BTreeSet<String> = BTreeSet::new();
        for (k, site) in &odebrane {
            if !dostarczone.contains(k) {
                onboard.insert(k.clone());
                zamr.insert(k.clone(), Fixed { vehicle_id: r.vehicle_id, source_site: *site });
                w_committed.insert(k.clone());
            }
        }
        for s in &st[cut..] {
            if let StopKind::Pickup { source_site } = s.kind {
                let f = Fixed { vehicle_id: r.vehicle_id, source_site };
                let x = los.f();
                if x < 0.3 {
                    zamr.insert(s.order_key.clone(), f);
                    w_committed.insert(s.order_key.clone());
                } else if x < 0.45 {
                    zamr.insert(s.order_key.clone(), f); // zamrożone bez przystanków w `committed`
                } else if los.szansa(0.6) {
                    prev.insert(s.order_key.clone(), f);
                }
            }
        }
        p1.vehicles[vi].committed = st[cut..].iter().filter(|s| w_committed.contains(&s.order_key)).cloned().collect();
        usuniete.extend(dostarczone);
    }
    p1.orders.retain(|o| !usuniete.contains(&o.key));
    let vids: Vec<u32> = p1.vehicles.iter().map(|v| v.id).collect();
    let cids: Vec<u32> = p1.vehicles.iter().map(|v| v.carrier_id).collect();
    for o in p1.orders.iter_mut() {
        if let Some(f) = zamr.get(&o.key) {
            o.frozen = Some(*f);
            o.onboard = onboard.contains(&o.key);
            continue;
        }
        o.prev = prev.get(&o.key).copied();
        if los.szansa(0.2) {
            o.banned_vehicles.push(los.wybierz(&vids));
        }
        if los.szansa(0.15) {
            o.banned_carriers.push(los.wybierz(&cids));
        }
        if let Some(pv) = o.prev {
            if los.szansa(0.15) {
                // Wykluczenie ma pierwszeństwo przed karą za zmianę.
                o.banned_vehicles.push(pv.vehicle_id);
            }
        }
    }
    // Nowe zgłoszenia od ostatniego przeliczenia.
    let cele: Vec<usize> = p0.orders.iter().map(|o| o.dest).collect();
    for k in 0..los.zakres(0, 4) {
        let mut o = zlecenie(
            &format!("order:{}", 900 + k),
            los.zakres(0, 2) as u8,
            los.zakres(1, 6) as u32,
            los.wybierz(&cele),
            TERAZ + los.i(-600, 15_000),
            los.wybierz(&[100.0, 30.0, 10.0, 3.0]),
        );
        if los.szansa(0.3) {
            o.banned_carriers.push(los.wybierz(&cids));
        }
        p1.orders.push(o);
    }
    Przyrostowa { p0, plan0, p1 }
}

// ---------------------------------------------------------------------------------------------
// Czasy i funkcja celu wprost ze specyfikacji
// ---------------------------------------------------------------------------------------------

/// Czasy przyjazdu na przystanki: start w `max(now, ready_s)`, przejazd z macierzy,
/// obsługa odbioru 300 s i rozładunku 300 s (04 §2). Brak przejazdu liczony jako 0 (zgłaszany osobno).
pub fn czasy_przyjazdu(p: &Problem, v: &VehicleIn, stops: &[Stop]) -> Vec<i64> {
    let mut t = p.now_s.max(v.ready_s);
    let mut loc = v.start;
    let mut out = Vec::with_capacity(stops.len());
    for s in stops {
        let tr = p.travel_s[loc][s.loc];
        if tr != u32::MAX {
            t += tr as i64;
        }
        out.push(t);
        t += serwis(&s.kind);
        loc = s.loc;
    }
    out
}

/// Funkcja celu J z 04 §3, policzona z tras planu i macierzy problemu (nie z pól `Plan`).
/// Czas dostawy = przyjazd na przystanek rozładunku (zgodnie z „czasami przyjazdu” z 04 §2).
pub fn koszt_wg_spec(p: &Problem, plan: &Plan) -> f64 {
    let pr = &p.params;
    let veh: BTreeMap<u32, &VehicleIn> = p.vehicles.iter().map(|v| (v.id, v)).collect();
    let mut jazda_s: f64 = 0.0;
    let mut dostawa: BTreeMap<&str, (i64, u32)> = BTreeMap::new();
    for r in &plan.routes {
        let v = veh[&r.vehicle_id];
        let mut loc = v.start;
        for s in &r.stops {
            let tr = p.travel_s[loc][s.loc];
            jazda_s += if tr == u32::MAX { 0.0 } else { tr as f64 };
            loc = s.loc;
        }
        let czasy = czasy_przyjazdu(p, v, &r.stops);
        for (s, t) in r.stops.iter().zip(czasy) {
            if s.kind == StopKind::Dropoff {
                dostawa.insert(s.order_key.as_str(), (t, v.id));
            }
        }
    }
    let mut j = pr.beta * jazda_s / 60.0;
    for o in &p.orders {
        match dostawa.get(o.key.as_str()) {
            Some(&(t, vid)) => {
                let spoz = (t - o.deadline_s).max(0) as f64 / 60.0;
                let czas = (t - p.now_s).max(0) as f64 / 60.0;
                j += o.weight * spoz + pr.alpha * o.weight * czas;
                let zamrozone = o.frozen.is_some() || o.onboard;
                if let (false, Some(f)) = (zamrozone, o.prev) {
                    if f.vehicle_id != vid {
                        j += pr.gamma;
                        let pc = veh.get(&f.vehicle_id).map(|x| x.carrier_id);
                        if pc.is_some() && pc != Some(veh[&vid].carrier_id) {
                            j += pr.gamma2;
                        }
                    }
                }
            }
            None => j += pr.unassigned_penalty * o.weight,
        }
    }
    j
}

// ---------------------------------------------------------------------------------------------
// Weryfikatory
// ---------------------------------------------------------------------------------------------

/// Ograniczenia twarde z 04 §2 (oraz poprawność przystanków), sprawdzane wyłącznie na `Problem` i `Plan`.
pub fn naruszenia_twarde(p: &Problem, plan: &Plan) -> Vec<String> {
    let mut e = Vec::new();
    let ord: BTreeMap<&str, &OrderIn> = p.orders.iter().map(|o| (o.key.as_str(), o)).collect();
    let veh: BTreeMap<u32, &VehicleIn> = p.vehicles.iter().map(|v| (v.id, v)).collect();
    let mut trasy: BTreeSet<u32> = BTreeSet::new();
    // klucz -> [(pojazd, indeks, magazyn)]
    let mut odbiory: BTreeMap<&str, Vec<(u32, usize, u32)>> = BTreeMap::new();
    let mut rozladunki: BTreeMap<&str, Vec<(u32, usize)>> = BTreeMap::new();
    let mut zuzycie: BTreeMap<(u32, u8), u64> = BTreeMap::new();

    for r in &plan.routes {
        let Some(v) = veh.get(&r.vehicle_id) else {
            e.push(format!("trasa nieznanego pojazdu {}", r.vehicle_id));
            continue;
        };
        if !trasy.insert(v.id) {
            e.push(format!("dwie trasy pojazdu {}", v.id));
        }
        // Ładunek na starcie: zlecenia `onboard` rozładowywane na tej trasie.
        let mut ladunek: i64 = r
            .stops
            .iter()
            .filter(|s| s.kind == StopKind::Dropoff)
            .filter_map(|s| ord.get(s.order_key.as_str()))
            .filter(|o| o.onboard)
            .map(|o| o.qty as i64)
            .sum();
        if ladunek > v.capacity as i64 {
            e.push(format!("pojazd {}: ładunek na starcie {} > pojemność {}", v.id, ladunek, v.capacity));
        }
        let mut loc = v.start;
        for (i, s) in r.stops.iter().enumerate() {
            let Some(o) = ord.get(s.order_key.as_str()) else {
                e.push(format!("pojazd {}: przystanek nieznanego zlecenia {}", v.id, s.order_key));
                continue;
            };
            if p.travel_s[loc][s.loc] == u32::MAX {
                e.push(format!("pojazd {}: użyty brak przejazdu {} -> {} ({})", v.id, loc, s.loc, s.order_key));
            }
            loc = s.loc;
            match s.kind {
                StopKind::Pickup { source_site } => {
                    odbiory.entry(o.key.as_str()).or_default().push((v.id, i, source_site));
                    ladunek += o.qty as i64;
                    if ladunek > v.capacity as i64 {
                        e.push(format!("pojazd {}: ładunek {} > pojemność {} po odbiorze {}", v.id, ladunek, v.capacity, o.key));
                    }
                    *zuzycie.entry((source_site, o.product)).or_default() += o.qty as u64;
                    match p.sources.iter().find(|x| x.site_id == source_site && x.product == o.product) {
                        None => e.push(format!("{}: odbiór z magazynu {} bez produktu {}", o.key, source_site, o.product)),
                        Some(src) if src.loc != s.loc => {
                            e.push(format!("{}: odbiór w lokalizacji {} zamiast {} (magazyn {})", o.key, s.loc, src.loc, source_site))
                        }
                        _ => {}
                    }
                    if o.onboard {
                        e.push(format!("{}: odbiór zlecenia, które już jest w pojeździe", o.key));
                    }
                }
                StopKind::Dropoff => {
                    rozladunki.entry(o.key.as_str()).or_default().push((v.id, i));
                    if s.loc != o.dest {
                        e.push(format!("{}: rozładunek w {} zamiast w celu {}", o.key, s.loc, o.dest));
                    }
                    ladunek -= o.qty as i64;
                    if ladunek < 0 {
                        e.push(format!("pojazd {}: ujemny ładunek po rozładunku {}", v.id, o.key));
                    }
                }
            }
            if o.banned_vehicles.contains(&v.id) {
                e.push(format!("{}: przydzielone do wykluczonego pojazdu {}", o.key, v.id));
            }
            if o.banned_carriers.contains(&v.carrier_id) {
                e.push(format!("{}: przydzielone do wykluczonego przewoźnika {}", o.key, v.carrier_id));
            }
        }
    }
    for o in &p.orders {
        let k = o.key.as_str();
        let pk = odbiory.get(k).cloned().unwrap_or_default();
        let dr = rozladunki.get(k).cloned().unwrap_or_default();
        if pk.len() > 1 {
            e.push(format!("{k}: {} odbiory", pk.len()));
        }
        if dr.len() > 1 {
            e.push(format!("{k}: {} rozładunki", dr.len()));
        }
        match (o.onboard, pk.first(), dr.first()) {
            (false, Some(&(pv, pi, _)), Some(&(dv, di))) => {
                if pv != dv {
                    e.push(format!("{k}: odbiór w pojeździe {pv}, rozładunek w {dv}"));
                } else if pi >= di {
                    e.push(format!("{k}: rozładunek przed odbiorem"));
                }
            }
            (false, None, Some(_)) => e.push(format!("{k}: rozładunek bez odbioru (zlecenie nie jest w pojeździe)")),
            (false, Some(_), None) => e.push(format!("{k}: odbiór bez rozładunku")),
            _ => {}
        }
    }
    for ((site, product), u) in &zuzycie {
        let dost = p.sources.iter().find(|x| x.site_id == *site && x.product == *product).map_or(0, |x| x.available);
        if *u > dost as u64 {
            e.push(format!("magazyn {site}, produkt {product}: odbiory {u} > dostępne {dost}"));
        }
    }
    e
}

/// Gwarancja z 04 §5: zamrożone zlecenie ma ten sam pojazd, magazyn i względną kolejność przystanków.
pub fn naruszenia_zamrozenia(p: &Problem, plan: &Plan) -> Vec<String> {
    let mut e = Vec::new();
    let klucze: BTreeSet<&str> = p.orders.iter().map(|o| o.key.as_str()).collect();
    for o in &p.orders {
        let Some(f) = o.frozen else { continue };
        let Some(it) = plan.items.iter().find(|i| i.order_key == o.key) else {
            e.push(format!("{}: zamrożone, a nie ma go w planie", o.key));
            continue;
        };
        if it.vehicle_id != f.vehicle_id {
            e.push(format!("{}: zamrożone w pojeździe {}, w planie {}", o.key, f.vehicle_id, it.vehicle_id));
        }
        if it.source_site != f.source_site {
            e.push(format!("{}: zamrożone z magazynu {}, w planie {}", o.key, f.source_site, it.source_site));
        }
        if !o.onboard {
            let pk = plan.routes.iter().flat_map(|r| r.stops.iter()).find(|s| {
                s.order_key == o.key && matches!(s.kind, StopKind::Pickup { .. })
            });
            match pk {
                Some(Stop { kind: StopKind::Pickup { source_site }, .. }) if *source_site != f.source_site => {
                    e.push(format!("{}: odbiór z magazynu {} zamiast {}", o.key, source_site, f.source_site))
                }
                None => e.push(format!("{}: zamrożone bez przystanku odbioru", o.key)),
                _ => {}
            }
        }
    }
    for v in &p.vehicles {
        let zam: Vec<(&str, bool)> = v
            .committed
            .iter()
            .filter(|s| klucze.contains(s.order_key.as_str()))
            .map(|s| (s.order_key.as_str(), matches!(s.kind, StopKind::Pickup { .. })))
            .collect();
        if zam.is_empty() {
            continue;
        }
        let zbior: BTreeSet<(&str, bool)> = zam.iter().copied().collect();
        let got: Vec<(&str, bool)> = plan
            .routes
            .iter()
            .filter(|r| r.vehicle_id == v.id)
            .flat_map(|r| r.stops.iter())
            .map(|s| (s.order_key.as_str(), matches!(s.kind, StopKind::Pickup { .. })))
            .filter(|x| zbior.contains(x))
            .collect();
        if got != zam {
            e.push(format!("pojazd {}: zamrożone przystanki {:?}, w planie {:?}", v.id, zam, got));
        }
    }
    e
}

/// Spójność wyniku: podział przydzielone/nieprzydzielone, pozycje planu zgodne z trasami,
/// czasy przyjazdu zgodne z macierzą i czasami obsługi.
pub fn niespojnosci(p: &Problem, plan: &Plan) -> Vec<String> {
    let mut e = Vec::new();
    let veh: BTreeMap<u32, &VehicleIn> = p.vehicles.iter().map(|v| (v.id, v)).collect();
    let mut gdzie: BTreeMap<&str, Vec<(u32, &Stop)>> = BTreeMap::new();
    for r in &plan.routes {
        let Some(v) = veh.get(&r.vehicle_id) else { continue };
        let czasy = czasy_przyjazdu(p, v, &r.stops);
        for (s, t) in r.stops.iter().zip(czasy) {
            if s.eta_s != t {
                e.push(format!("pojazd {}: {} ETA {} zamiast {}", v.id, s.order_key, s.eta_s, t));
            }
            gdzie.entry(s.order_key.as_str()).or_default().push((v.id, s));
        }
    }
    for o in &p.orders {
        let n_it = plan.items.iter().filter(|i| i.order_key == o.key).count();
        let n_un = plan.unassigned.iter().filter(|u| u.order_key == o.key).count();
        if n_it + n_un != 1 {
            e.push(format!("{}: {} pozycji planu i {} nieprzydzielonych", o.key, n_it, n_un));
        }
        let ma_rozladunek = gdzie.get(o.key.as_str()).map_or(false, |x| x.iter().any(|(_, s)| s.kind == StopKind::Dropoff));
        if (n_it == 1) != ma_rozladunek {
            e.push(format!("{}: pozycja planu niezgodna z trasami", o.key));
        }
    }
    for u in &plan.unassigned {
        if u.reason.trim().is_empty() {
            e.push(format!("{}: pusty powód nieprzydzielenia", u.order_key));
        }
    }
    for it in &plan.items {
        let Some(o) = p.orders.iter().find(|o| o.key == it.order_key) else {
            e.push(format!("pozycja nieznanego zlecenia {}", it.order_key));
            continue;
        };
        let st = gdzie.get(it.order_key.as_str()).cloned().unwrap_or_default();
        let dr = st.iter().find(|(_, s)| s.kind == StopKind::Dropoff);
        let pk = st.iter().find(|(_, s)| matches!(s.kind, StopKind::Pickup { .. }));
        if let Some((vid, s)) = dr {
            if *vid != it.vehicle_id {
                e.push(format!("{}: pozycja w pojeździe {}, rozładunek w {}", it.order_key, it.vehicle_id, vid));
            }
            if s.eta_s != it.eta_delivery_s {
                e.push(format!("{}: eta_delivery_s {} != ETA rozładunku {}", it.order_key, it.eta_delivery_s, s.eta_s));
            }
            let late = (s.eta_s - o.deadline_s).max(0) as f64 / 60.0;
            if (late - it.late_min).abs() > 1e-6 {
                e.push(format!("{}: late_min {} zamiast {}", it.order_key, it.late_min, late));
            }
        }
        if let Some((_, Stop { kind: StopKind::Pickup { source_site }, eta_s, .. })) = pk {
            if *source_site != it.source_site {
                e.push(format!("{}: source_site {} != magazyn odbioru {}", it.order_key, it.source_site, source_site));
            }
            if *eta_s != it.eta_pickup_s {
                e.push(format!("{}: eta_pickup_s {} != ETA odbioru {}", it.order_key, it.eta_pickup_s, eta_s));
            }
        }
        match veh.get(&it.vehicle_id) {
            Some(v) if v.carrier_id != it.carrier_id => {
                e.push(format!("{}: carrier_id {} != przewoźnik pojazdu {}", it.order_key, it.carrier_id, v.carrier_id))
            }
            None => e.push(format!("{}: nieznany pojazd {}", it.order_key, it.vehicle_id)),
            _ => {}
        }
        if it.frozen != (o.frozen.is_some() || o.onboard) {
            e.push(format!("{}: flaga frozen {} niezgodna z wejściem", it.order_key, it.frozen));
        }
    }
    e
}

/// Nazwy do `render_why` zebrane z problemu (tak jak zrobiłby to telefon z nadań kluczy).
pub fn zdanie_z_kodow(p: &Problem, it: &ItemOut) -> String {
    let v = p.vehicles.iter().find(|v| v.id == it.vehicle_id).expect("pojazd pozycji");
    let s = &it.why_spec;
    let alt = p.vehicles.iter().find(|x| x.id == s.alt_vehicle_id).map_or("", |x| x.name.as_str());
    let odm = p.vehicles.iter().find(|x| x.carrier_id == s.refused_carrier_id).map_or("", |x| x.carrier_name.as_str());
    let zr = p.sources.iter().find(|x| x.site_id == s.source_site).map_or("", |x| x.name.as_str());
    let n = WhyNames { vehicle: &v.name, carrier: &v.carrier_name, alt_vehicle: alt, refused_carrier: odm, source: zr };
    render_why(s, &n)
}

/// Plan bez pola zależnego od zegara (`elapsed_ms`), do porównań całej struktury.
pub fn odcisk(plan: &Plan) -> String {
    let mut x = plan.clone();
    x.elapsed_ms = 0;
    format!("{x:?}")
}

pub fn pozycja<'a>(plan: &'a Plan, key: &str) -> Option<&'a ItemOut> {
    plan.items.iter().find(|i| i.order_key == key)
}

pub fn powod<'a>(plan: &'a Plan, key: &str) -> Option<&'a str> {
    plan.unassigned.iter().find(|u| u.order_key == key).map(|u| u.reason.as_str())
}
