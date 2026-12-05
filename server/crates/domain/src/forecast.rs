//! Prognoza wyczerpania (spec 04 §9) — własność paczki R5. Szkielet S1: sygnatura.
#![allow(unused_variables)] // stub

use sz_planner::Plan;

use crate::{dto, World};

/// Czysta funkcja stanu, planu i czasu.
pub fn forecast(w: &World, plan: Option<&Plan>, now_ms: u64) -> Vec<dto::Forecast> {
    todo!("R5: prognoza wg spec 04 §9")
}
