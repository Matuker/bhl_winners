//! Wyjaśnienia jako kody (`Why`) i zdanie składane z szablonów (spec 04 §6, spec 03 §2).
//! To samo zdanie składa telefon z lokalnych szablonów i nazw z nadań kluczy.

use sz_core::pb;
use sz_planner::{WhyKind, WhySpec};

use crate::derive::Names;

/// `WhySpec` planisty -> `Why` do `Proposal.why`.
pub fn why_from_spec(s: &WhySpec) -> pb::Why {
    pb::Why {
        code: match s.code {
            WhyKind::Fastest => pb::WhyCode::Fastest,
            WhyKind::OnlyCapacity => pb::WhyCode::OnlyCapacity,
            WhyKind::AfterRefusal => pb::WhyCode::AfterRefusal,
            WhyKind::Unchanged => pb::WhyCode::Unchanged,
            WhyKind::OnlyAvailable => pb::WhyCode::OnlyAvailable,
        }
        .into(),
        alt_vehicle_id: s.alt_vehicle_id,
        delta_min: s.delta_min,
        free_units: s.free_units,
        refused_carrier_id: s.refused_carrier_id,
        source_site: s.source_site,
        far_source: s.far_source,
        critical: s.critical,
    }
}

/// `Why` z propozycji -> `WhySpec` (`None` dla `WHY_UNSPECIFIED`).
pub fn spec_from_why(w: &pb::Why) -> Option<WhySpec> {
    let code = match pb::WhyCode::try_from(w.code).ok()? {
        pb::WhyCode::Fastest => WhyKind::Fastest,
        pb::WhyCode::OnlyCapacity => WhyKind::OnlyCapacity,
        pb::WhyCode::AfterRefusal => WhyKind::AfterRefusal,
        // Tymczasowo: planista nie ma jeszcze osobnego rodzaju dla wygasłej oferty.
        pb::WhyCode::AfterExpiry => WhyKind::AfterRefusal,
        pb::WhyCode::Unchanged => WhyKind::Unchanged,
        pb::WhyCode::OnlyAvailable => WhyKind::OnlyAvailable,
        pb::WhyCode::WhyUnspecified => return None,
    };
    Some(WhySpec {
        code,
        alt_vehicle_id: w.alt_vehicle_id,
        delta_min: w.delta_min,
        free_units: w.free_units,
        refused_carrier_id: w.refused_carrier_id,
        source_site: w.source_site,
        far_source: w.far_source,
        critical: w.critical,
    })
}

/// Zdanie z kodów. `vehicle_id` to pojazd, którego dotyczy przydział.
pub fn why_sentence(w: &pb::Why, vehicle_id: u32, n: &Names) -> String {
    let Ok(code) = pb::WhyCode::try_from(w.code) else { return String::new() };
    let veh = n.vehicle(vehicle_id);
    let carrier = n
        .scn
        .vehicles
        .iter()
        .find(|v| v.id == vehicle_id)
        .map(|v| n.carrier(v.carrier_id))
        .map(|c| format!("{veh} ({c})"))
        .unwrap_or_else(|| veh.clone());
    let mut s = match code {
        pb::WhyCode::WhyUnspecified => return String::new(),
        pb::WhyCode::Fastest => {
            let mut s = format!(
                "{carrier}: dostawa o {} min szybciej niż {}, wolne {} j.ł.",
                w.delta_min,
                n.vehicle(w.alt_vehicle_id),
                w.free_units
            );
            if w.critical {
                s.push_str(", zlecenie krytyczne");
            }
            s
        }
        pb::WhyCode::OnlyCapacity => format!("{veh}: jedyny pojazd z wolną pojemnością {} j.ł.", w.free_units),
        pb::WhyCode::AfterRefusal => {
            format!("{carrier}: {} odmówił; zaakceptowane trasy bez zmian", n.carrier(w.refused_carrier_id))
        }
        pb::WhyCode::AfterExpiry => {
            format!("{carrier}: {} nie odpowiedział w terminie; zaakceptowane trasy bez zmian", n.carrier(w.refused_carrier_id))
        }
        pb::WhyCode::Unchanged => format!("{veh}: bez zmian względem poprzedniego planu"),
        // Kod istnieje w proto, ale spec 04 §6 nie podaje dla niego szablonu — szablon własny (do potwierdzenia).
        pb::WhyCode::OnlyAvailable => format!("{veh}: jedyny dostępny pojazd"),
    };
    if w.far_source && w.source_site != 0 {
        s.push_str(&format!("; towar z {}", n.site(w.source_site)));
    }
    s
}
