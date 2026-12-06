//! Budowa problemu dla planisty (spec 04 §5) i odwzorowanie planu na `dto::PlanDraft`.

use std::collections::{BTreeMap, BTreeSet};

use sz_planner::{Change, Fixed, OrderIn, Params, Plan, Problem, SourceIn, Stop, StopKind, VehicleIn};

use crate::derive::{prod_u8, urgency_at};
use crate::dto::{self, OrderState};
use crate::{order_key, parse_key, ItemKey, SnapshotExtras, TravelTimes, World};

/// Waga klasy pilności (spec 04 §1).
pub fn urgency_weight(u: dto::Urgency) -> f64 {
    match u {
        dto::Urgency::Critical => 100.0,
        dto::Urgency::High => 30.0,
        dto::Urgency::Normal => 10.0,
        dto::Urgency::Low => 3.0,
    }
}

#[derive(Default)]
struct Locs {
    pts: Vec<(f64, f64)>,
    by_site: BTreeMap<u32, usize>,
}

impl Locs {
    fn site(&mut self, w: &World, id: u32) -> Option<usize> {
        if let Some(i) = self.by_site.get(&id) {
            return Some(*i);
        }
        let s = w.core().sites.get(&id)?;
        self.pts.push((s.lat, s.lon));
        self.by_site.insert(id, self.pts.len() - 1);
        Some(self.pts.len() - 1)
    }
    fn point(&mut self, lat: f64, lon: f64) -> usize {
        self.pts.push((lat, lon));
        self.pts.len() - 1
    }
}

impl World {
    pub fn planning_problem(&self, now_ms: u64, tt: &dyn TravelTimes, params: &Params) -> Problem {
        self.planning_problem_with_prev(now_ms, tt, params, &BTreeMap::new())
    }

    /// Jak `planning_problem`, z poprzednią podpowiedzią (`klucz -> (pojazd, magazyn)`) dla potrzeb
    /// bez zlecenia (`OrderIn.prev`). Dla zleceń po odmowie `prev` jest zawsze puste.
    ///
    /// Decyzje tam, gdzie spec milczy: czasy w problemie to sekundy unixowe (`now_s`, `deadline_s`,
    /// `eta_s`); `Stop.eta_s` zamrożonych przystanków = 0 (planista liczy je od nowa); zamrożone
    /// zlecenia kierowcy ułożone kolejno wg `Proposal.position`, odebrane (`onboard`) najpierw;
    /// pojazd niedostępny bez zamrożonej pracy jest pomijany, a z pracą zostaje, lecz jest
    /// wykluczony dla wolnych zleceń (`banned_vehicles`).
    pub fn planning_problem_with_prev(
        &self,
        now_ms: u64,
        tt: &dyn TravelTimes,
        params: &Params,
        prev: &BTreeMap<String, Fixed>,
    ) -> Problem {
        let core = self.core();
        let now_s = i64::try_from(now_ms / 1000).unwrap_or(i64::MAX);
        let mut locs = Locs::default();

        // zamrożone przydziały
        let mut frozen_by_veh: BTreeMap<u32, Vec<(u32, u32, u64, u32)>> = BTreeMap::new(); // pojazd -> (onboard?0:1, pozycja, ord, zlecenie)
        for o in core.orders.values() {
            if !matches!(o.state, OrderState::Offered | OrderState::AwaitingDriver | OrderState::Confirmed | OrderState::PickedUp) {
                continue;
            }
            let Some(v) = o.vehicle else { continue };
            let pos = o.holders.iter().find(|h| h.vehicle == v).map(|h| h.position).unwrap_or(u32::MAX);
            let onboard = u32::from(o.state != OrderState::PickedUp);
            frozen_by_veh.entry(v).or_default().push((onboard, pos, u64::from(o.id), o.id));
        }

        // pojazdy
        let mut vehicles: Vec<VehicleIn> = Vec::new();
        let mut in_problem: BTreeSet<u32> = BTreeSet::new();
        let mut unavailable: Vec<u32> = Vec::new();
        for sv in &self.scenario.vehicles {
            let rt = core.vehicles.get(&sv.id);
            let available = rt.map_or(true, |r| r.available);
            let has_work = frozen_by_veh.contains_key(&sv.id);
            if !available {
                unavailable.push(sv.id);
                if !has_work {
                    continue;
                }
            }
            let fresh = rt.and_then(|r| r.pos.as_ref()).filter(|p| p.expires_ms.map_or(true, |e| now_ms < e));
            let start = match fresh {
                Some(p) => Some(locs.point(p.lat, p.lon)),
                None => locs.site(self, sv.start_site),
            };
            let Some(start) = start else { continue }; // nieznany punkt startu (brak SiteUpsert) — pojazd pominięty
            vehicles.push(VehicleIn {
                id: sv.id,
                carrier_id: sv.carrier_id,
                name: sv.name.clone(),
                carrier_name: self.names().carrier(sv.carrier_id),
                capacity: sv.capacity,
                start,
                ready_s: now_s,
                committed: Vec::new(),
            });
            in_problem.insert(sv.id);
        }

        // zlecenia i zamrożone przystanki
        let mut orders: Vec<OrderIn> = Vec::new();
        let mut included: BTreeSet<u32> = BTreeSet::new();
        let mut committed: BTreeMap<u32, Vec<Stop>> = BTreeMap::new();
        let mut order_ids: Vec<&crate::derive::OrderRt> = core.orders.values().filter(|o| o.in_flight()).collect();
        order_ids.sort_by_key(|o| o.id);
        let mut frozen_sorted: BTreeMap<u32, Vec<(u32, u32, u64, u32)>> = frozen_by_veh.clone();
        for v in frozen_sorted.values_mut() {
            v.sort_unstable();
        }
        let seq_of = |veh: u32, id: u32| frozen_sorted.get(&veh).and_then(|v| v.iter().position(|x| x.3 == id)).unwrap_or(usize::MAX);
        let mut staged: Vec<(u32, usize, Vec<Stop>)> = Vec::new();
        for o in order_ids {
            let Some(dest) = locs.site(self, o.to_site) else { continue };
            let urgency = Self::order_urgency(o, now_ms);
            let deadline_s = if o.deadline_ms == 0 { now_s + 86_400 } else { i64::try_from(o.deadline_ms / 1000).unwrap_or(i64::MAX) };
            let frozen = o.state != OrderState::Unassigned;
            let mut fixed = None;
            if frozen {
                let (Some(v), true) = (o.vehicle, true) else { continue };
                if !in_problem.contains(&v) {
                    continue;
                }
                let src = o.from_site.unwrap_or(0);
                let onboard = o.state == OrderState::PickedUp;
                let mut stops = Vec::new();
                if !onboard {
                    let Some(sl) = locs.site(self, src) else { continue };
                    stops.push(Stop { order_key: order_key(o.id), kind: StopKind::Pickup { source_site: src }, loc: sl, eta_s: 0 });
                }
                stops.push(Stop { order_key: order_key(o.id), kind: StopKind::Dropoff, loc: dest, eta_s: 0 });
                staged.push((v, seq_of(v, o.id), stops));
                fixed = Some(Fixed { vehicle_id: v, source_site: src });
            }
            let mut banned_vehicles = o.banned_vehicles.clone();
            if !frozen {
                banned_vehicles.extend(unavailable.iter().copied());
                banned_vehicles.sort_unstable();
                banned_vehicles.dedup();
            }
            orders.push(OrderIn {
                key: order_key(o.id),
                product: prod_u8(o.product),
                qty: o.qty,
                dest,
                deadline_s,
                weight: urgency_weight(urgency),
                frozen: fixed,
                prev: None,
                banned_vehicles: if frozen { Vec::new() } else { banned_vehicles },
                banned_carriers: if frozen { Vec::new() } else { o.banned_carriers.clone() },
                expired_carriers: if frozen { Vec::new() } else { o.expired_carriers.clone() },
                onboard: o.state == OrderState::PickedUp,
                // Źródło wskazane przez sztab obowiązuje do pierwszej oferty (spójnie z `offers.rs`); źródłem nie bywa cel.
                source_lock: if frozen { None } else { o.from_site.filter(|&f| f != o.to_site && !core.offers.values().any(|x| x.order_id == o.id)) },
            });
            included.insert(o.id);
        }
        staged.sort_by_key(|(v, s, _)| (*v, *s));
        for (v, _, stops) in staged {
            committed.entry(v).or_default().extend(stops);
        }
        for v in &mut vehicles {
            v.committed = committed.remove(&v.id).unwrap_or_default();
        }

        // potrzeby bez zlecenia
        for n in core.needs.iter().filter(|n| n.state == dto::NeedState::Open && n.qty > 0) {
            let Some(dest) = locs.site(self, n.site_id) else { continue };
            let Some((author, seq)) = n.id.split_once('-') else { continue };
            let key = format!("need:{author}-{seq}");
            let urgency = urgency_at(n.depletes_at_ms, now_ms, n.life_threat);
            orders.push(OrderIn {
                key: key.clone(),
                product: prod_u8(n.product),
                qty: n.qty,
                dest,
                deadline_s: i64::try_from(n.depletes_at_ms / 1000).unwrap_or(i64::MAX),
                weight: urgency_weight(urgency),
                frozen: None,
                prev: prev.get(&key).copied(),
                banned_vehicles: unavailable.clone(),
                banned_carriers: Vec::new(),
                expired_carriers: Vec::new(),
                onboard: false,
                source_lock: None,
            });
        }

        // źródła: dostępne = stan − rezerwacje zleceń spoza tego przeliczenia
        let mut outside: BTreeMap<(u32, dto::Product), u32> = BTreeMap::new();
        for o in core.orders.values().filter(|o| o.reserves() && !included.contains(&o.id)) {
            if let Some(s) = o.from_site {
                let e = outside.entry((s, o.product)).or_default();
                *e = e.saturating_add(o.qty); // nasycenie: skrajne ilości nie mogą przepełnić sumy
            }
        }
        let mut sources = Vec::new();
        for s in core.stock.values() {
            if core.sites.get(&s.site).map(|x| x.kind) != Some(dto::SiteKind::Warehouse) {
                continue;
            }
            let Some(loc) = locs.site(self, s.site) else { continue };
            let res = outside.get(&(s.site, s.product)).copied().unwrap_or(0);
            sources.push(SourceIn {
                site_id: s.site,
                name: core.sites[&s.site].name.clone(),
                loc,
                product: prod_u8(s.product),
                available: s.qty.saturating_sub(res),
            });
        }

        Problem { now_s, vehicles, orders, sources, travel_s: tt.matrix(&locs.pts), params: params.clone() }
    }

    /// Odwrotne odwzorowanie: plan planisty -> szkic dla panelu. Linie tras bierze z
    /// `extras.route_lines` (domena nie zna grafu); pozycje, których klucza nie da się rozwiązać
    /// (nieznane zlecenie/potrzeba), są pomijane.
    pub fn plan_draft(&self, plan: &Plan, extras: &SnapshotExtras) -> dto::PlanDraft {
        let core = self.core();
        let resolve = |key: &str| -> Option<(Option<u32>, Option<String>, dto::Product, u32, u32)> {
            match parse_key(key)? {
                ItemKey::Order(id) => {
                    let o = core.orders.get(&id)?;
                    Some((Some(id), None, o.product, o.qty, o.to_site))
                }
                ItemKey::Need(id) => {
                    let n = core.needs.iter().find(|n| n.id == id)?;
                    Some((None, Some(id), n.product, n.qty, n.site_id))
                }
            }
        };
        let ms = |s: i64| u64::try_from(s).unwrap_or(0) * 1000;
        let mut items = Vec::new();
        for i in &plan.items {
            let Some((order_id, need_id, product, qty, to_site)) = resolve(&i.order_key) else { continue };
            items.push(dto::PlanItem {
                key: i.order_key.clone(),
                order_id,
                need_id,
                product,
                qty,
                to_site,
                from_site: i.source_site,
                vehicle_id: i.vehicle_id,
                carrier_id: i.carrier_id,
                eta_ms: ms(i.eta_delivery_s),
                late_min: i.late_min,
                why: i.why.clone(),
                change: match i.change {
                    Change::New => dto::PlanChange::New,
                    Change::Kept => dto::PlanChange::Kept,
                    Change::Moved => dto::PlanChange::Moved,
                },
                frozen: i.frozen,
                approved: i.frozen || extras.plan_approved.contains(&i.order_key),
            });
        }
        let routes = plan
            .routes
            .iter()
            .map(|r| dto::PlanRoute {
                vehicle_id: r.vehicle_id,
                line: extras.route_lines.get(&r.vehicle_id).cloned().unwrap_or_default(),
                stops: r
                    .stops
                    .iter()
                    .filter_map(|s| {
                        let (kind, site_id) = match s.kind {
                            StopKind::Pickup { source_site } => (dto::StopKind::Pickup, source_site),
                            StopKind::Dropoff => (dto::StopKind::Dropoff, resolve(&s.order_key)?.4),
                        };
                        Some(dto::PlanStop { key: s.order_key.clone(), kind, site_id, eta_ms: ms(s.eta_s) })
                    })
                    .collect(),
            })
            .collect();
        dto::PlanDraft {
            id: extras.plan_id,
            computed_at_ms: extras.plan_computed_at_ms,
            elapsed_ms: plan.elapsed_ms,
            iterations: plan.iterations,
            cost: plan.cost,
            trigger: extras.plan_trigger.clone(),
            items,
            unassigned: plan
                .unassigned
                .iter()
                .map(|u| dto::UnassignedItem { key: u.order_key.clone(), reason: u.reason.clone() })
                .collect(),
            routes,
        }
    }
}

