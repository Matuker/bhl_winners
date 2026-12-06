//! Składanie zdania wyjaśnienia z samych kodów `WhySpec` (spec 04 §6).
//! Telefon robi to samo z lokalnych szablonów, więc szablony muszą zostać zgodne.

use crate::{WhyKind, WhySpec};

/// Nazwy potrzebne do złożenia zdania; pola nieużywane przez dany kod mogą być puste.
#[derive(Debug, Clone, Copy, Default)]
pub struct WhyNames<'a> {
    pub vehicle: &'a str,
    pub carrier: &'a str,
    pub alt_vehicle: &'a str,
    pub refused_carrier: &'a str,
    pub source: &'a str,
}

/// Maksymalna długość zdania w znakach.
pub const WHY_MAX_CHARS: usize = 120;

/// Składa zdanie wyjaśnienia (do 120 znaków; dłuższe jest ucinane z wielokropkiem).
pub fn render_why(s: &WhySpec, n: &WhyNames) -> String {
    let head = if n.carrier.is_empty() {
        n.vehicle.to_string()
    } else {
        format!("{} ({})", n.vehicle, n.carrier)
    };
    let mut out = match s.code {
        WhyKind::Fastest if s.delta_min > 0 => format!(
            "{head}: dostawa o {} min szybciej niż {}, wolne {} j.ł.",
            s.delta_min, n.alt_vehicle, s.free_units
        ),
        WhyKind::Fastest => format!(
            "{head}: najniższy koszt trasy (następny: {}), wolne {} j.ł.",
            n.alt_vehicle, s.free_units
        ),
        WhyKind::OnlyCapacity => format!(
            "{head}: jedyny pojazd z wolną pojemnością {} j.ł.",
            s.free_units
        ),
        WhyKind::AfterRefusal => format!(
            "{head}: {} odmówił; zaakceptowane trasy bez zmian",
            n.refused_carrier
        ),
        WhyKind::AfterExpiry => format!(
            "{head}: {} nie odpowiedział w terminie; zaakceptowane trasy bez zmian",
            n.refused_carrier
        ),
        WhyKind::Unchanged => format!("{head}: bez zmian względem poprzedniego planu"),
        WhyKind::OnlyAvailable => format!("{head}: jedyny dostępny pojazd"),
    };
    if s.critical && matches!(s.code, WhyKind::Fastest | WhyKind::OnlyCapacity | WhyKind::OnlyAvailable) {
        out.push_str(", zlecenie krytyczne");
    }
    if s.far_source {
        out.push_str(&format!(", towar z {}", n.source));
    }
    if out.chars().count() > WHY_MAX_CHARS {
        out = out.chars().take(WHY_MAX_CHARS - 1).collect();
        out.push('…');
    }
    out
}
