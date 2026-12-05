//! Scenariusz wczytywany z `data/scenario/warszawa.json` (struktura pełna; to dane, nie logika).

use std::collections::BTreeMap;
use std::path::Path;

use serde::Deserialize;

use crate::dto::{Product, SiteKind};

#[derive(Debug, Clone, PartialEq, Deserialize)]
pub struct Scenario {
    pub name: String,
    pub demo_seed: String,
    pub bbox: [f64; 4],
    pub products: Vec<ScenarioProduct>,
    pub sites: Vec<ScenarioSite>,
    pub carriers: Vec<ScenarioCarrier>,
    pub vehicles: Vec<ScenarioVehicle>,
    pub stock: Vec<ScenarioStock>,
    pub identities: Vec<ScenarioIdentity>,
    #[serde(default)]
    pub notes: BTreeMap<String, String>,
}

#[derive(Debug, Clone, PartialEq, Deserialize)]
pub struct ScenarioProduct {
    /// Wartość enuma `Product` z proto (1 = WATER, ...).
    pub id: u8,
    pub key: Product,
    pub label: String,
    pub unit_label: String,
}

#[derive(Debug, Clone, PartialEq, Deserialize)]
pub struct ScenarioSite {
    pub id: u32,
    pub kind: SiteKind,
    pub name: String,
    pub lat: f64,
    pub lon: f64,
    #[serde(default)]
    pub contact: String,
}

#[derive(Debug, Clone, PartialEq, Deserialize)]
pub struct ScenarioCarrier {
    pub id: u32,
    pub name: String,
}

#[derive(Debug, Clone, PartialEq, Deserialize)]
pub struct ScenarioVehicle {
    pub id: u32,
    pub carrier_id: u32,
    pub name: String,
    pub driver_name: String,
    pub capacity: u32,
    pub start_site: u32,
}

#[derive(Debug, Clone, PartialEq, Deserialize)]
pub struct ScenarioStock {
    pub site_id: u32,
    pub product: Product,
    pub qty: u32,
}

/// Rola z napisu w scenariuszu (małe litery); odpowiada `sz_core::Role` bez `Hq`.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ScenarioRole {
    Hq,
    Dispatcher,
    Driver,
    Facility,
    Warehouse,
}

#[derive(Debug, Clone, PartialEq, Deserialize)]
pub struct ScenarioIdentity {
    pub role: ScenarioRole,
    pub subject_id: u32,
    pub name: String,
}

impl Scenario {
    pub fn from_json(json: &str) -> anyhow::Result<Scenario> {
        Ok(serde_json::from_str(json)?)
    }

    pub fn load(path: &Path) -> anyhow::Result<Scenario> {
        Self::from_json(&std::fs::read_to_string(path)?)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn wczytuje_data_scenario_warszawa_json() {
        let path = Path::new(env!("CARGO_MANIFEST_DIR")).join("../../../data/scenario/warszawa.json");
        let s = Scenario::load(&path).expect("scenariusz się wczytuje");
        assert_eq!(s.products.len(), 6);
        assert_eq!(s.sites.len(), 11);
        assert_eq!(s.carriers.len(), 3);
        assert_eq!(s.vehicles.len(), 6);
        assert_eq!(s.stock.len(), 16);
        assert_eq!(s.identities.len(), 18);
        assert_eq!(s.demo_seed, "sztafeta-bhl-2026");
        assert_eq!(s.sites.iter().filter(|x| x.kind == SiteKind::Warehouse).count(), 3);
        assert!(s.notes.contains_key("keys"));
    }
}
