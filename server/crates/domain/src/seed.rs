//! Zdarzenia startowe ze scenariusza (spec 05 §1 „Start”).

use sz_core::pb;
use sz_core::{Payload, Role};

use crate::derive::prod_to_pb;
use crate::dto::SiteKind;
use crate::scenario::ScenarioRole;
use crate::Scenario;

pub fn role_of_scenario(r: ScenarioRole) -> Role {
    match r {
        ScenarioRole::Hq => Role::Hq,
        ScenarioRole::Dispatcher => Role::Dispatcher,
        ScenarioRole::Driver => Role::Driver,
        ScenarioRole::Facility => Role::Facility,
        ScenarioRole::Warehouse => Role::Warehouse,
    }
}

/// Zdarzenia startowe z kluczami demo wyprowadzonymi przez `sz_core::demo_seed` + `Keypair`.
/// Wymaga gotowego R1 (`demo_seed`, `Keypair::from_seed`); do testów bez R1 służy `seed_events_with`.
pub fn seed_events(s: &Scenario) -> Vec<(Role, u32, Payload)> {
    let seed = s.demo_seed.clone();
    seed_events_with(s, &|role, subject| {
        sz_core::Keypair::from_seed(sz_core::demo_seed(&seed, role, subject)).public()
    })
}

/// To samo z jawnie podaną funkcją klucza publicznego `(rola, subject_id) -> [u8; 32]`.
///
/// Wszystkie zdarzenia mają autora `(Role::Hq, 0)` — serwer podpisuje je kluczem sztabu.
/// Kolejność: `KeyGrant` (każda tożsamość ze scenariusza), `SiteUpsert`, `StockSet`.
/// Nadania HQ nie ma: klucz sztabu jest korzeniem zaufania.
pub fn seed_events_with(s: &Scenario, pubkey: &dyn Fn(Role, u32) -> [u8; 32]) -> Vec<(Role, u32, Payload)> {
    let mut out = Vec::new();
    for id in &s.identities {
        let role = role_of_scenario(id.role);
        if role == Role::Hq {
            continue;
        }
        out.push((
            Role::Hq,
            0,
            Payload::KeyGrant(pb::KeyGrant {
                pubkey: pubkey(role, id.subject_id).to_vec(),
                role: role.into(),
                subject_id: id.subject_id,
                name: id.name.clone(),
            }),
        ));
    }
    for site in &s.sites {
        let kind = match site.kind {
            SiteKind::Hospital => pb::SiteKind::Hospital,
            SiteKind::AidPoint => pb::SiteKind::AidPoint,
            SiteKind::Shelter => pb::SiteKind::Shelter,
            SiteKind::WaterPoint => pb::SiteKind::WaterPoint,
            SiteKind::Warehouse => pb::SiteKind::WarehouseSite,
        };
        out.push((
            Role::Hq,
            0,
            Payload::SiteUpsert(pb::SiteUpsert {
                site_id: site.id,
                kind: kind.into(),
                name: site.name.clone(),
                lat_e5: (site.lat * 1e5).round() as i32,
                lon_e5: (site.lon * 1e5).round() as i32,
                contact: site.contact.clone(),
            }),
        ));
    }
    for st in &s.stock {
        out.push((
            Role::Hq,
            0,
            Payload::StockSet(pb::StockSet { site_id: st.site_id, product: prod_to_pb(st.product), qty: st.qty }),
        ));
    }
    out
}
