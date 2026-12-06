// Własność: orkiestracja serwera (paczka R7). Wyzwalacze i reakcje wg spec 05 §5; wywołanie planisty w spawn_blocking.
//
// Planista nigdy nie emituje zdarzeń. Po zmianach istotnych dla planu orkiestrator czeka 300 ms
// ciszy, składa problem (macierz czasów liczona poza aktorem), uruchamia `solve` w `spawn_blocking`
// i odkłada wynik w `Core::plan`. Zdarzenia powstają dopiero z decyzji człowieka (zatwierdzenie)
// albo z jawnie włączonej reguły `auto_reoffer` (moduł `offers`).

use std::cell::RefCell;
use std::collections::{BTreeMap, BTreeSet, HashSet};
use std::panic::{catch_unwind, AssertUnwindSafe};
use std::time::Duration;

use sz_core::{Payload, Verified};
use sz_domain::{dto, parse_key, Due, ItemKey, TravelTimes};
use sz_planner::{solve, Fixed, Params, Plan, Problem, WhySpec};
use sz_routing::Graph;

use crate::offers;
use crate::state::{now_ms, Cmd, Core};

/// Cisza po ostatniej zmianie, po której rusza planista (spec 05 §5, §10).
pub const DEBOUNCE_MS: u64 = 300;

/// Stan orkiestracji trzymany w `Core`.
#[derive(Default)]
pub struct Orch {
    /// Licznik zmian istotnych dla planu; odroczone zadanie rusza planistę, gdy nie wzrósł.
    pub dirty_gen: u64,
    pub in_flight: bool,
    pub replan_after: bool,
    /// Przyczyna najbliższego przeliczenia (pokazywana w `PlanDraft.trigger`).
    pub trigger: String,
    /// Poprzednia podpowiedź dla potrzeb bez zlecenia (kara za zmianę).
    pub prev: BTreeMap<String, Fixed>,
    /// Linie tras pojazdów z ostatniego planu `[lat, lon]`.
    pub route_lines: BTreeMap<u32, Vec<(f64, f64)>>,
    /// Kody wyjaśnienia z planu dla zatwierdzonych zleceń (do `Proposal.why`); po restarcie
    /// brak wpisu zastępuje wyjaśnienie z bieżącego planu.
    pub why_by_order: BTreeMap<u32, WhySpec>,
    pub last_blocked: Option<BTreeSet<u32>>,
    /// Wpisy w kanale po odmowie, już zrobione: `(zlecenie, id ostatniej oferty)`.
    pub noted: BTreeSet<(u32, u32)>,
    pub no_graph_warned: bool,
}

#[derive(Debug)]
pub struct PlanReady {
    pub gen: u64,
    pub plan: Plan,
    pub route_lines: BTreeMap<u32, Vec<(f64, f64)>>,
    pub trigger: String,
}

/// Wiadomości wewnętrzne wysyłane do aktora przez własne zadania.
#[derive(Debug)]
pub enum Internal {
    /// Minęło 300 ms od zmiany o numerze `gen`.
    Debounce(u64),
    PlanReady(Box<PlanReady>),
    PlanFailed(u64),
}

/// Nazwa przyczyny przeliczenia dla zdarzenia istotnego dla planu; `None` = nieistotne.
fn trigger_of(p: &Payload) -> Option<&'static str> {
    Some(match p {
        Payload::Need(_) => "Nowa potrzeba",
        Payload::Order(_)
        | Payload::OfferIssued(_)
        | Payload::OfferAnswered(_)
        | Payload::Proposal(_)
        | Payload::ProposalAnswer(_)
        | Payload::OrderProgress(_)
        | Payload::DeliveryConfirmed(_) => "Zmiana stanu zlecenia",
        Payload::StockSet(_) => "Zmiana stanów magazynu",
        Payload::Obstruction(_) => "Zmiana utrudnień",
        Payload::VehicleAvail(_) => "Zmiana dostępności pojazdu",
        Payload::SiteUpsert(_) | Payload::KeyRevoked(_) => "Zmiana danych",
        _ => return None,
    })
}

/// Zgłasza zdarzenie; jeśli jest istotne dla planu, uruchamia odliczanie 300 ms.
pub fn note_payload(core: &mut Core, p: &Payload) {
    // Nadanie roli kierowcy zmienia, które pojazdy są dostępne dla planisty (tylko z flagą).
    let t = trigger_of(p).or_else(|| (core.cfg.real_drivers_only && matches!(p, Payload::KeyGrant(_))).then_some("Zmiana danych"));
    if let Some(t) = t {
        mark_dirty(core, t);
    }
}

pub fn mark_dirty(core: &mut Core, trigger: &str) {
    core.orch.dirty_gen += 1;
    if core.orch.trigger.is_empty() {
        core.orch.trigger = trigger.to_string();
    }
    let gen = core.orch.dirty_gen;
    let tx = core.tx.clone();
    tokio::spawn(async move {
        tokio::time::sleep(Duration::from_millis(DEBOUNCE_MS)).await;
        let _ = tx.send(Cmd::Internal(Internal::Debounce(gen))).await;
    });
}

/// Przeliczenie na żądanie: bez czekania na ciszę.
pub fn recompute_now(core: &mut Core) {
    core.orch.dirty_gen += 1;
    core.orch.trigger = "Przeliczenie na żądanie".to_string();
    if core.orch.in_flight {
        core.orch.replan_after = true;
    } else {
        start_plan(core);
    }
}

/// Start aktora: pierwsza podpowiedź (liczy się na nowo, nie jest zapisywana).
pub fn on_start(core: &mut Core) {
    mark_dirty(core, "Start serwera");
}

/// Hak: aktor wywołuje go po tym, jak nowe zdarzenia zostały przyjęte (`POST /v1/sync`),
/// zapisane w dzienniku i naniesione na `World`.
pub fn on_events(core: &mut Core, events: &[Verified]) {
    for v in events {
        note_payload(core, &v.payload);
    }
    if events.iter().any(|v| matches!(v.payload, Payload::KeyRevoked(_))) {
        // `Node::ingest` wyczyścił dziennik z zdarzeń po unieważnieniu; projekcja musi to odzwierciedlić.
        core.rebuild_world();
    }
    offers::process_cancel_due(core);
}

/// Hak: co 1 s. Obsługuje wygasłe oferty, milczących kierowców, anulowania i zmianę zbioru blokad.
pub fn on_tick(core: &mut Core, now: u64) {
    for d in core.world.tick(now) {
        match d {
            Due::OfferExpired { offer_id } => offers::expire_offer(core, offer_id),
            Due::DriverSilent { order_id } => offers::driver_silent(core, order_id, now),
        }
    }
    offers::process_cancel_due(core);

    let blocked: BTreeSet<u32> = core.world.blocked_edges(now).into_iter().collect();
    if core.orch.last_blocked.as_ref() != Some(&blocked) {
        let first = core.orch.last_blocked.is_none();
        core.orch.last_blocked = Some(blocked);
        if !first {
            mark_dirty(core, "Zmiana zbioru blokad");
        }
    }
}

/// Hak: obsługa `Cmd::Internal`.
pub fn on_internal(core: &mut Core, msg: Internal) {
    match msg {
        Internal::Debounce(g) => {
            if g == core.orch.dirty_gen {
                if core.orch.in_flight {
                    core.orch.replan_after = true;
                } else {
                    start_plan(core);
                }
            }
        }
        Internal::PlanReady(r) => finish_plan(core, *r),
        Internal::PlanFailed(_) => {
            core.orch.in_flight = false;
            core.push_feed(dto::FeedLevel::Warn, "Planista nie zwrócił wyniku; podpowiedź nie została odświeżona.", None);
        }
    }
}

/// Rejestruje punkty, o które pyta `World::planning_problem`; macierz liczy się poza aktorem.
#[derive(Default)]
struct PointRecorder(RefCell<Vec<(f64, f64)>>);

impl TravelTimes for PointRecorder {
    fn matrix(&self, points: &[(f64, f64)]) -> Vec<Vec<u32>> {
        *self.0.borrow_mut() = points.to_vec();
        vec![vec![0; points.len()]; points.len()]
    }
}

/// Parametry planisty z konfiguracji.
pub fn planner_params(core: &Core) -> Params {
    Params { time_limit_ms: core.cfg.planner_ms, ..Params::default() }
}

fn start_plan(core: &mut Core) {
    let Some(graph) = core.graph.clone() else {
        if !core.orch.no_graph_warned {
            core.orch.no_graph_warned = true;
            core.push_feed(dto::FeedLevel::Warn, "Brak grafu drogowego: planowanie tras jest niedostępne.", None);
        }
        return;
    };
    core.orch.in_flight = true;
    core.orch.replan_after = false;
    let gen = core.orch.dirty_gen;
    let trigger = if core.orch.trigger.is_empty() { "Przeliczenie".to_string() } else { std::mem::take(&mut core.orch.trigger) };
    let now = now_ms();
    let rec = PointRecorder::default();
    let params = planner_params(core);
    let mut problem = core.world.planning_problem_with_prev(now, &rec, &params, &core.orch.prev);
    restrict_to_real_drivers(core, &mut problem);
    let points = rec.0.take();
    let blocked = core.world.blocked_edges(now);
    let tx = core.tx.clone();
    tokio::task::spawn_blocking(move || {
        let r = catch_unwind(AssertUnwindSafe(|| compute(&graph, &blocked, &points, problem)));
        let msg = match r {
            Ok((plan, route_lines)) => Internal::PlanReady(Box::new(PlanReady { gen, plan, route_lines, trigger })),
            Err(_) => Internal::PlanFailed(gen),
        };
        let _ = tx.blocking_send(Cmd::Internal(msg));
    });
}

/// Macierz czasów po grafie, rozwiązanie i linie tras po ulicach (`[lat, lon]`).
fn compute(
    graph: &Graph,
    blocked: &HashSet<u32>,
    points: &[(f64, f64)],
    mut problem: Problem,
) -> (Plan, BTreeMap<u32, Vec<(f64, f64)>>) {
    let nodes: Vec<u32> = points.iter().map(|&(la, lo)| graph.nearest_node(la, lo)).collect();
    problem.travel_s = graph.matrix(&nodes, blocked);
    let plan = solve(&problem);
    let mut lines = BTreeMap::new();
    for r in &plan.routes {
        let Some(v) = problem.vehicles.iter().find(|v| v.id == r.vehicle_id) else { continue };
        let mut seq = vec![points[v.start]];
        seq.extend(r.stops.iter().map(|s| points[s.loc]));
        let mut line: Vec<(f64, f64)> = Vec::new();
        for w in seq.windows(2) {
            if w[0] == w[1] {
                continue;
            }
            if let Some(rt) = graph.route_between_points(w[0], w[1], blocked) {
                if line.is_empty() {
                    line.extend(rt.line);
                } else {
                    line.extend(rt.line.into_iter().skip(1));
                }
            }
        }
        if line.len() > 1 {
            lines.insert(r.vehicle_id, line);
        }
    }
    (plan, lines)
}

fn finish_plan(core: &mut Core, r: PlanReady) {
    core.orch.in_flight = false;
    core.plan_id += 1;
    core.plan_trigger = r.trigger;
    core.plan_computed_at_ms = now_ms();
    core.orch.prev = r
        .plan
        .items
        .iter()
        .filter(|i| i.order_key.starts_with("need:"))
        .map(|i| (i.order_key.clone(), Fixed { vehicle_id: i.vehicle_id, source_site: i.source_site }))
        .collect();
    core.orch.route_lines = r.route_lines;
    let keys: BTreeSet<&str> = r.plan.items.iter().filter(|i| !i.frozen).map(|i| i.order_key.as_str()).collect();
    core.plan_approved.retain(|k| keys.contains(k.as_str()));
    let mut plan = r.plan;
    if core.cfg.real_drivers_only && core.eligible_vehicle_ids().is_empty() {
        for u in &mut plan.unassigned {
            u.reason = NO_REAL_DRIVER.to_string();
        }
    }
    core.plan = Some(plan);
    core.touch();
    // Reguła `auto_reoffer` działa tylko na planie liczonym już po ostatniej zmianie.
    if r.gen == core.orch.dirty_gen {
        offers::auto_reoffer(core);
    }
    if core.orch.replan_after {
        core.orch.replan_after = false;
        start_plan(core);
    }
}

/// Zlecenie z klucza pozycji planu, jeśli to klucz zlecenia.
pub fn order_id_of(key: &str) -> Option<u32> {
    match parse_key(key)? {
        ItemKey::Order(id) => Some(id),
        ItemKey::Need(_) => None,
    }
}

/// Powód nieprzydziału, gdy z flagą `--real-drivers-only` żaden pojazd nie ma kierowcy z telefonem.
pub const NO_REAL_DRIVER: &str = "Brak kierowcy z telefonem (żaden pojazd nie ma nadanego kierowcy)";

/// Z flagą `--real-drivers-only` wolne zlecenia nie mogą trafić do pojazdów bez prawdziwego kierowcy.
/// Pojazdy zostają w problemie (mogą mieć zamrożoną pracę), ale są wykluczone dla wolnych zleceń.
fn restrict_to_real_drivers(core: &Core, problem: &mut Problem) {
    let banned = core.ineligible_vehicle_ids();
    if banned.is_empty() {
        return;
    }
    for o in problem.orders.iter_mut().filter(|o| o.frozen.is_none()) {
        for v in &banned {
            if !o.banned_vehicles.contains(v) {
                o.banned_vehicles.push(*v);
            }
        }
    }
}
