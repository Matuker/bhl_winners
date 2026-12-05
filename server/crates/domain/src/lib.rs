//! sz-domain — projekcja zdarzeń na stan świata, DTO panelu, scenariusz (spec 05 §7).
//! Zależy od sz-core, sz-sync i typów sz-planner; nie zależy od sz-routing.
//!
//! `World` składa stan leniwie z kompletu zdarzeń, więc wynik nie zależy od kolejności ich
//! dotarcia (spec 03 §7). Czas bieżący wchodzi tylko przez parametry `now_ms`.

use std::collections::BTreeMap;

pub mod access;
pub mod derive;
pub mod dto;
pub mod forecast;
pub mod problem;
pub mod scenario;
pub mod seed;
pub mod views;
pub mod why;
pub mod world;

pub use access::{FacilityFacts, WarehouseFacts};
pub use dto::Urgency;
pub use scenario::Scenario;
pub use seed::{seed_events, seed_events_with};
pub use views::MaxIds;
pub use why::{spec_from_why, why_from_spec, why_sentence};
pub use world::World;

/// Czasy przejazdu między punktami (sekundy; `u32::MAX` = brak przejazdu).
/// Implementuje serwer nad `sz_routing::Graph`.
pub trait TravelTimes {
    fn matrix(&self, points: &[(f64, f64)]) -> Vec<Vec<u32>>;
}

/// Zdarzenia czasowe, które aktor stanu ma obsłużyć po `World::tick`.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Due {
    OfferExpired { offer_id: u32 },
    DriverSilent { order_id: u32 },
}

/// Dane spoza projekcji, które serwer dokłada do stanu (liczniki, urządzenia, prośby o rolę, meta planu).
#[derive(Debug, Clone, Default)]
pub struct SnapshotExtras {
    pub rev: u64,
    pub devices: Vec<dto::DeviceInfo>,
    pub stats: dto::Stats,
    pub enrollments: Vec<dto::Enrollment>,
    pub feed: Vec<dto::FeedItem>,
    pub plan_id: u32,
    pub plan_trigger: String,
    pub plan_computed_at_ms: u64,
    /// Klucze pozycji planu zatwierdzone przez sztab.
    pub plan_approved: Vec<String>,
    /// Dodatek: linie tras pojazdów `[lat, lon]` (domena nie zna grafu) -> `PlanRoute.line`, `Vehicle.route`.
    pub route_lines: BTreeMap<u32, Vec<(f64, f64)>>,
    /// Dodatek: geometria odcinków `[lat, lon]` -> `Obstruction.line`.
    pub edge_lines: BTreeMap<u32, Vec<(f64, f64)>>,
}

/// Klucz pozycji planu: `order:<id>` albo `need:<autor hex>-<seq>`.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum ItemKey {
    Order(u32),
    /// Identyfikator potrzeby `<autor hex>-<seq>`.
    Need(String),
}

pub fn order_key(order_id: u32) -> String {
    format!("order:{order_id}")
}

pub fn need_key(need_id: &str) -> String {
    format!("need:{need_id}")
}

pub fn parse_key(key: &str) -> Option<ItemKey> {
    if let Some(id) = key.strip_prefix("order:") {
        return id.parse().ok().map(ItemKey::Order);
    }
    key.strip_prefix("need:").filter(|s| s.contains('-')).map(|s| ItemKey::Need(s.to_string()))
}

/// Klasa pilności z czasu pozostałego do terminu (spec 04 §1).
pub fn urgency(left_min: i64, life_threat: bool) -> Urgency {
    if life_threat || left_min <= 120 {
        Urgency::Critical
    } else if left_min <= 360 {
        Urgency::High
    } else if left_min <= 1440 {
        Urgency::Normal
    } else {
        Urgency::Low
    }
}

#[cfg(test)]
mod tests;
