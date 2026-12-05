//! sz-domain — projekcja zdarzeń na stan świata, DTO panelu, scenariusz (spec 05 §7).
//! Zależy od sz-core, sz-sync i typów sz-planner; nie zależy od sz-routing.
//!
//! Szkielet S1: `dto` i `Scenario` są kompletne (dane), reszta to sygnatury (`todo!()`) dla R3.
// Stuby: parametry są jeszcze nieużywane.
#![allow(unused_variables, dead_code)]

pub mod dto;
pub mod forecast;
pub mod scenario;

pub use dto::Urgency;
pub use scenario::Scenario;

use sz_core::{Payload, Role};
use sz_planner::{Params, Plan, Problem};
use sz_sync::StoredEvent;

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

/// Zdarzenia początkowe sztabu ze scenariusza: `(rola autora, subject_id autora, ładunek)`.
pub fn seed_events(s: &Scenario) -> Vec<(Role, u32, Payload)> {
    todo!("R3")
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
}

/// Projekcja zdarzeń: sites, potrzeby, zlecenia, oferty, pojazdy, magazyny, utrudnienia.
#[derive(Debug)]
pub struct World;

impl World {
    pub fn new(s: &Scenario) -> World {
        todo!("R3")
    }
    pub fn apply(&mut self, ev: &StoredEvent) {
        todo!("R3")
    }
    pub fn tick(&mut self, now_ms: u64) -> Vec<Due> {
        todo!("R3")
    }
    pub fn snapshot(&self, now_ms: u64, plan: Option<&Plan>, extras: &SnapshotExtras) -> dto::State {
        todo!("R3")
    }
    pub fn planning_problem(&self, now_ms: u64, tt: &dyn TravelTimes, params: &Params) -> Problem {
        todo!("R3")
    }
}

/// Klasa pilności z czasu pozostałego do terminu (spec 04 §1).
pub fn urgency(left_min: i64, life_threat: bool) -> Urgency {
    todo!("R3")
}
