//! Niezależny weryfikator ograniczeń twardych (spec 04 §2) działający wyłącznie na `Problem` i `Plan`.

use crate::*;
use std::collections::{HashMap, HashSet};

/// Sprawdza wynik `solve`: pojemność, odbiór przed rozładunkiem, dostępność w magazynach,
/// wykluczenia, zamrożenia (pojazd, magazyn, względna kolejność przystanków) i kompletność.
pub fn check_plan(p: &Problem, plan: &Plan) -> Result<(), String> {
    let ord: HashMap<&str, &OrderIn> = p.orders.iter().map(|o| (o.key.as_str(), o)).collect();
    let mut seen: HashSet<&str> = HashSet::new();
    let mut used: HashMap<(u32, u8), u32> = HashMap::new();
    let mut veh_of: HashMap<&str, u32> = HashMap::new();

    for r in &plan.routes {
        let veh = p
            .vehicles
            .iter()
            .find(|v| v.id == r.vehicle_id)
            .ok_or_else(|| format!("trasa nieznanego pojazdu {}", r.vehicle_id))?;
        let picked: HashSet<&str> = r
            .stops
            .iter()
            .filter(|s| matches!(s.kind, StopKind::Pickup { .. }))
            .map(|s| s.order_key.as_str())
            .collect();
        let mut load: u32 = r
            .stops
            .iter()
            .filter(|s| s.kind == StopKind::Dropoff && !picked.contains(s.order_key.as_str()))
            .map(|s| ord.get(s.order_key.as_str()).map_or(0, |o| o.qty))
            .sum();
        let dropped: HashSet<&str> = r
            .stops
            .iter()
            .filter(|s| s.kind == StopKind::Dropoff)
            .map(|s| s.order_key.as_str())
            .collect();
        for s in &r.stops {
            let o = ord
                .get(s.order_key.as_str())
                .ok_or_else(|| format!("nieznane zlecenie {}", s.order_key))?;
            let only_drop_ok = o.onboard
                || veh.committed.iter().any(|c| c.order_key == s.order_key && c.kind == StopKind::Dropoff)
                    && !veh.committed.iter().any(|c| c.order_key == s.order_key && matches!(c.kind, StopKind::Pickup { .. }));
            if s.kind == StopKind::Dropoff && !picked.contains(s.order_key.as_str()) && !only_drop_ok {
                return Err(format!("rozładunek {} bez odbioru (zlecenie nie jest onboard)", s.order_key));
            }
            if matches!(s.kind, StopKind::Pickup { .. }) && !dropped.contains(s.order_key.as_str()) {
                return Err(format!("odbiór {} bez rozładunku w tym samym pojeździe", s.order_key));
            }
        }
        let frozen_stops: HashSet<(&str, bool)> = veh
            .committed
            .iter()
            .map(|c| (c.order_key.as_str(), matches!(c.kind, StopKind::Pickup { .. })))
            .collect();
        let mut have: HashSet<&str> = HashSet::new();
        let mut prev_eta = i64::MIN;
        let mut prev_loc = veh.start;
        for s in &r.stops {
            let o = ord
                .get(s.order_key.as_str())
                .ok_or_else(|| format!("nieznane zlecenie {}", s.order_key))?;
            let leg = p
                .travel_s
                .get(prev_loc)
                .and_then(|row| row.get(s.loc))
                .ok_or_else(|| format!("niepoprawna lokalizacja na trasie pojazdu {}", veh.id))?;
            let is_frozen_stop = frozen_stops.contains(&(s.order_key.as_str(), matches!(s.kind, StopKind::Pickup { .. })));
            if *leg == u32::MAX && !is_frozen_stop {
                return Err(format!("użyty brak przejazdu na trasie pojazdu {}", veh.id));
            }
            prev_loc = s.loc;
            match s.kind {
                StopKind::Dropoff if s.loc != o.dest => {
                    return Err(format!("rozładunek {} poza celem zlecenia", s.order_key));
                }
                StopKind::Pickup { source_site } => {
                    if o.source_lock.is_some_and(|l| l != source_site) {
                        return Err(format!("odbiór {} poza przypiętym magazynem", s.order_key));
                    }
                    match p.sources.iter().find(|x| x.site_id == source_site && x.product == o.product) {
                        Some(x) if x.loc == s.loc => {}
                        Some(_) => return Err(format!("odbiór {} w złej lokalizacji magazynu", s.order_key)),
                        None => return Err(format!("odbiór {} z magazynu bez produktu", s.order_key)),
                    }
                }
                _ => {}
            }
            if s.eta_s < prev_eta {
                return Err(format!("ETA maleje na trasie pojazdu {}", veh.id));
            }
            prev_eta = s.eta_s;
            match s.kind {
                StopKind::Pickup { source_site } => {
                    load += o.qty;
                    if load > veh.capacity {
                        return Err(format!("przekroczona pojemność pojazdu {}", veh.id));
                    }
                    have.insert(s.order_key.as_str());
                    *used.entry((source_site, o.product)).or_insert(0) += o.qty;
                    if !seen.insert(s.order_key.as_str()) {
                        return Err(format!("zlecenie {} odebrane dwa razy", s.order_key));
                    }
                }
                StopKind::Dropoff => {
                    if picked.contains(s.order_key.as_str()) && !have.contains(s.order_key.as_str()) {
                        return Err(format!("rozładunek przed odbiorem: {}", s.order_key));
                    }
                    load = load.saturating_sub(o.qty);
                    seen.insert(s.order_key.as_str());
                }
            }
            veh_of.insert(s.order_key.as_str(), veh.id);
            if o.frozen.is_none() && !o.onboard {
                let v = veh;
                if o.banned_vehicles.contains(&v.id) || o.banned_carriers.contains(&v.carrier_id) {
                    return Err(format!("zlecenie {} u wykluczonego pojazdu/przewoźnika", s.order_key));
                }
            }
        }
        // Zamrożone przystanki: ta sama względna kolejność co w `committed`.
        let committed: Vec<(&str, bool)> = veh
            .committed
            .iter()
            .filter(|s| ord.contains_key(s.order_key.as_str()))
            .map(|s| (s.order_key.as_str(), matches!(s.kind, StopKind::Pickup { .. })))
            .collect();
        let set: HashSet<(&str, bool)> = committed.iter().copied().collect();
        let got: Vec<(&str, bool)> = r
            .stops
            .iter()
            .map(|s| (s.order_key.as_str(), matches!(s.kind, StopKind::Pickup { .. })))
            .filter(|x| set.contains(x))
            .collect();
        if got != committed {
            return Err(format!("zmieniona kolejność zamrożonych przystanków pojazdu {}", veh.id));
        }
    }
    for s in &p.sources {
        let u = used.get(&(s.site_id, s.product)).copied().unwrap_or(0);
        // Zamrożone odbiory są z założenia dopuszczalne nawet ponad `available`.
        let frozen_use: u32 = p
            .orders
            .iter()
            .filter(|o| {
                !o.onboard && o.product == s.product && o.frozen.map_or(false, |f| f.source_site == s.site_id)
            })
            .map(|o| o.qty)
            .sum();
        if u > s.available.max(frozen_use) {
            return Err(format!("przekroczona dostępność w magazynie {}", s.site_id));
        }
    }
    for it in &plan.items {
        let o = ord.get(it.order_key.as_str()).ok_or("pozycja planu o nieznanym kluczu")?;
        if let Some(f) = o.frozen {
            if f.vehicle_id != it.vehicle_id || (!o.onboard && f.source_site != it.source_site) {
                return Err(format!("zamrożone {} zmieniło pojazd lub magazyn", it.order_key));
            }
        }
        if veh_of.get(it.order_key.as_str()) != Some(&it.vehicle_id) {
            return Err(format!("pozycja {} nie zgadza się z trasą", it.order_key));
        }
        if it.why.is_empty() || it.why.chars().count() > 120 {
            return Err(format!("wyjaśnienie {} puste lub dłuższe niż 120 znaków", it.order_key));
        }
    }
    let assigned: HashSet<&str> = plan.items.iter().map(|i| i.order_key.as_str()).collect();
    for o in &p.orders {
        let un = plan.unassigned.iter().any(|u| u.order_key == o.key);
        if assigned.contains(o.key.as_str()) == un {
            return Err(format!("zlecenie {} jest jednocześnie przydzielone i nie (albo wcale)", o.key));
        }
    }
    Ok(())
}
