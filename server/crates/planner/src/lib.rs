//! sz-planner — czysta biblioteka planisty (spec 04). Bez zależności od innych crate'ów.
//!
//! Planista ALNS (paczka R4): zamrażanie zaakceptowanych przydziałów, kara za zmianę planu,
//! wybór magazynu źródłowego i wyjaśnienia jako kody `WhySpec` plus zdanie (`render_why`).

mod check;
mod engine;
mod why;

pub use check::check_plan;
pub use why::{render_why, WhyNames};

/// Wejście planisty. `travel_s[i][j] == u32::MAX` oznacza brak przejazdu.
#[derive(Debug, Clone)]
pub struct Problem {
    pub now_s: i64,
    pub vehicles: Vec<VehicleIn>,
    pub orders: Vec<OrderIn>,
    pub sources: Vec<SourceIn>,
    pub travel_s: Vec<Vec<u32>>,
    pub params: Params,
}

#[derive(Debug, Clone)]
pub struct VehicleIn {
    pub id: u32,
    pub carrier_id: u32,
    pub name: String,
    pub carrier_name: String,
    pub capacity: u32,
    pub start: usize,
    pub ready_s: i64,
    pub committed: Vec<Stop>,
}

#[derive(Debug, Clone)]
pub struct OrderIn {
    /// `order:<id>` albo `need:<autor>-<seq>`.
    pub key: String,
    pub product: u8,
    pub qty: u32,
    pub dest: usize,
    pub deadline_s: i64,
    pub weight: f64,
    pub frozen: Option<Fixed>,
    pub prev: Option<Fixed>,
    pub banned_vehicles: Vec<u32>,
    pub banned_carriers: Vec<u32>,
    /// Podzbiór `banned_carriers`: przewoźnicy, których ostatnia oferta tego zlecenia wygasła (nie została odrzucona).
    pub expired_carriers: Vec<u32>,
    pub onboard: bool,
    /// Zlecenie ze wskazanego magazynu (`from_site`): planista rozważa wyłącznie ten magazyn.
    /// Brak towaru w nim = zlecenie nieprzydzielone (nigdy cicha zamiana na inny magazyn).
    pub source_lock: Option<u32>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Fixed {
    pub vehicle_id: u32,
    pub source_site: u32,
}

#[derive(Debug, Clone)]
pub struct SourceIn {
    pub site_id: u32,
    pub name: String,
    pub loc: usize,
    pub product: u8,
    pub available: u32,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum StopKind {
    Pickup { source_site: u32 },
    Dropoff,
}

#[derive(Debug, Clone)]
pub struct Stop {
    pub order_key: String,
    pub kind: StopKind,
    pub loc: usize,
    pub eta_s: i64,
}

#[derive(Debug, Clone)]
pub struct Plan {
    pub routes: Vec<RouteOut>,
    pub items: Vec<ItemOut>,
    pub unassigned: Vec<UnassignedOut>,
    pub cost: f64,
    pub iterations: u32,
    pub elapsed_ms: u32,
}

#[derive(Debug, Clone)]
pub struct ItemOut {
    pub order_key: String,
    pub vehicle_id: u32,
    pub carrier_id: u32,
    pub source_site: u32,
    pub eta_pickup_s: i64,
    pub eta_delivery_s: i64,
    pub late_min: f64,
    pub why: String,
    pub why_spec: WhySpec,
    pub change: Change,
    pub frozen: bool,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct WhySpec {
    pub code: WhyKind,
    pub alt_vehicle_id: u32,
    pub delta_min: u32,
    pub free_units: u32,
    pub refused_carrier_id: u32,
    pub source_site: u32,
    pub far_source: bool,
    pub critical: bool,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum WhyKind {
    Fastest,
    OnlyCapacity,
    AfterRefusal,
    /// Poprzednia oferta tego zlecenia wygasła (przewoźnik nie odpowiedział w terminie).
    AfterExpiry,
    Unchanged,
    OnlyAvailable,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Change {
    New,
    Kept,
    Moved,
}

// --- Typy, których spec 04 §11 używa, ale nie definiuje (patrz raport S1: prośba o zmianę kontraktu).
// Pola wzięte z 04 §2 (parametry), §3 (wagi funkcji celu), §11 (RouteOut, UnassignedOut).

/// Parametry planisty (spec 04 §2 i §3).
#[derive(Debug, Clone)]
pub struct Params {
    /// Limit czasu ALNS w ms (domyślnie 1500).
    pub time_limit_ms: u32,
    /// Limit iteracji; 0 = bez limitu. Przy stałym `seed` i `max_iters` wynik jest deterministyczny.
    pub max_iters: u32,
    pub seed: u64,
    /// α — presja na szybką dostawę (0,05).
    pub alpha: f64,
    /// β — łączny czas jazdy (1).
    pub beta: f64,
    /// U — kara za nieprzydzielone (10 000).
    pub unassigned_penalty: f64,
    /// γ — zmiana pojazdu (60).
    pub gamma: f64,
    /// γ₂ — zmiana przewoźnika (120).
    pub gamma2: f64,
    /// Czas obsługi odbioru, s (300).
    pub pickup_service_s: u32,
    /// Czas obsługi rozładunku, s (300).
    pub dropoff_service_s: u32,
}

impl Default for Params {
    fn default() -> Self {
        Params {
            time_limit_ms: 1500,
            max_iters: 0,
            seed: 0,
            alpha: 0.05,
            beta: 1.0,
            unassigned_penalty: 10_000.0,
            gamma: 60.0,
            gamma2: 120.0,
            pickup_service_s: 300,
            dropoff_service_s: 300,
        }
    }
}

/// Trasa jednego pojazdu: przystanki w kolejności jazdy.
#[derive(Debug, Clone)]
pub struct RouteOut {
    pub vehicle_id: u32,
    pub stops: Vec<Stop>,
}

/// Zlecenie, którego nie udało się przydzielić, z powodem.
#[derive(Debug, Clone)]
pub struct UnassignedOut {
    pub order_key: String,
    pub reason: String,
}

/// Rozwiązuje problem; zawsze zwraca najlepsze znalezione rozwiązanie dopuszczalne.
pub fn solve(p: &Problem) -> Plan {
    engine::solve(p)
}
