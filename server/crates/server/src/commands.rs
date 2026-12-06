// Własność: orkiestracja serwera (paczka R7). Polecenia panelu (spec 05 §3) i ewidencja magazynów.
//
// Każde polecenie działa w aktorze stanu, więc jest atomowe względem reszty serwera.
// Wynikowe zdarzenia podpisuje klucz odpowiedniej roli: sztab (HQ) albo spedytor firmy.

use serde_json::{json, Value};
use sz_core::pb;
use sz_core::{AuthorId, Hlc, Keypair, Origin, Payload, Role};
use sz_domain::derive::prod_to_pb;
use sz_domain::dto;

use crate::error::{ApiError, ApiResult};
use crate::offers::{self, Approved};
use crate::orchestrator;
use crate::state::{Actor, Core, PanelReq, PanelRoute};

/// Obsługa polecenia panelu w aktorze. Zwraca pola doklejane do `{ok:true}`.
pub fn handle_panel(core: &mut Core, req: PanelReq) -> ApiResult<Value> {
    use PanelRoute::*;
    match req.route {
        PlanRecompute => {
            hq(&req)?;
            orchestrator::recompute_now(core);
            Ok(Value::Null)
        }
        PlanApprove => plan_approve(core, &req),
        OrderCreate => order_create(core, &req),
        StockSources => stock_sources_cmd(core, &req),
        EnrollGrant => enroll_grant(core, &req),
        EnrollReject => {
            hq(&req)?;
            let code = path_id(&req)?;
            match core.enrollments.take(&code) {
                Ok(Some(_)) => Ok(Value::Null),
                Ok(None) => Err(ApiError::not_found("brak_prosby", format!("Nie ma prośby o kodzie {code}."))),
                Err(e) => Err(internal(e)),
            }
        }
        OrderCancel => {
            hq(&req)?;
            offers::cancel_order(core, path_u32(&req)?)?;
            Ok(Value::Null)
        }
        OrderDuplicate => {
            hq(&req)?;
            offers::duplicate_order(core, path_u32(&req)?)?;
            Ok(Value::Null)
        }
        OfferAnswer => {
            let accept = body_bool(&req.body, "accept")?;
            offers::answer_offer(core, req.actor, path_u32(&req)?, accept)?;
            Ok(Value::Null)
        }
        VehicleAvailability => vehicle_availability(core, &req),
        SiteStatus => site_status(core, &req),
        StockSet => stock_set(core, &req),
        Obstruction => obstruction(core, &req),
        KeyRevoke => key_revoke(core, &req),
        Announcement => {
            hq(&req)?;
            let text = body_str(&req.body, "text")?;
            let alarm = req.body.get("alarm").and_then(Value::as_bool).unwrap_or(false);
            let line = if alarm { format!("ALARM — Komunikat do mieszkańców: „{text}”") } else { format!("Komunikat do mieszkańców: „{text}”") };
            core.emit_hq(Payload::Announcement(pb::Announcement { text, alarm }));
            core.push_feed(if alarm { dto::FeedLevel::Alert } else { dto::FeedLevel::Info }, line, None);
            Ok(Value::Null)
        }
        DemoReset => {
            hq(&req)?;
            core.reset_journal().map_err(internal)?;
            orchestrator::on_start(core);
            core.push_feed(dto::FeedLevel::Info, "Dziennik wyczyszczony; scenariusz załadowany od nowa.", None);
            Ok(Value::Null)
        }
        DemoSnapshot => {
            hq(&req)?;
            crate::migawka::snapshot(core)
        }
        DemoRestore => {
            hq(&req)?;
            let out = crate::migawka::restore(core, &req.body)?;
            orchestrator::on_start(core);
            core.push_feed(dto::FeedLevel::Info, "Przywrócono stan z migawki.", None);
            Ok(out)
        }
        DemoInjectFake => inject_fake(core, &req),
    }
}

// ───────────────────────── pomocnicze ─────────────────────────

fn hq(req: &PanelReq) -> ApiResult<()> {
    if req.actor == Actor::Hq {
        Ok(())
    } else {
        Err(ApiError::forbidden("tylko_sztab", "To polecenie może wydać tylko sztab."))
    }
}

fn internal(e: impl std::fmt::Display) -> ApiError {
    tracing::error!("błąd polecenia: {e}");
    ApiError::internal("Polecenie nie powiodło się; szczegóły są w dzienniku serwera.")
}

fn bad(msg: impl Into<String>) -> ApiError {
    ApiError::bad_request("zle_dane", msg)
}

fn path_id(req: &PanelReq) -> ApiResult<String> {
    req.id.clone().ok_or_else(|| bad("Brak identyfikatora w ścieżce."))
}

fn path_u32(req: &PanelReq) -> ApiResult<u32> {
    path_id(req)?.parse().map_err(|_| bad("Identyfikator w ścieżce musi być liczbą."))
}

fn body_u32(b: &Value, k: &str) -> ApiResult<u32> {
    b.get(k).and_then(Value::as_u64).and_then(|x| u32::try_from(x).ok()).ok_or_else(|| bad(format!("Pole „{k}” musi być nieujemną liczbą całkowitą.")))
}

fn body_bool(b: &Value, k: &str) -> ApiResult<bool> {
    b.get(k).and_then(Value::as_bool).ok_or_else(|| bad(format!("Pole „{k}” musi być wartością logiczną.")))
}

fn body_str(b: &Value, k: &str) -> ApiResult<String> {
    match b.get(k).and_then(Value::as_str).map(str::trim) {
        Some(s) if !s.is_empty() => Ok(s.to_string()),
        _ => Err(bad(format!("Pole „{k}” musi być niepustym tekstem."))),
    }
}

fn body_f64(b: &Value, k: &str) -> ApiResult<f64> {
    b.get(k).and_then(Value::as_f64).ok_or_else(|| bad(format!("Pole „{k}” musi być liczbą.")))
}

fn parse_product(v: &Value) -> ApiResult<dto::Product> {
    serde_json::from_value::<dto::Product>(v.clone()).map_err(|_| bad("Nieznany produkt (water, food, meds, fuel, blankets, generator)."))
}

fn site_kind(core: &Core, id: u32) -> Option<dto::SiteKind> {
    core.world.site(id).map(|s| s.kind)
}

// ───────────────────────── plan i zlecenia ─────────────────────────

fn plan_approve(core: &mut Core, req: &PanelReq) -> ApiResult<Value> {
    hq(req)?;
    let keys: Vec<String> = if req.body.get("all").and_then(Value::as_bool) == Some(true) {
        let Some(p) = &core.plan else {
            return Err(ApiError::conflict("brak_planu", "Nie ma jeszcze podpowiedzi planu."));
        };
        p.items.iter().filter(|i| !i.frozen).map(|i| i.order_key.clone()).collect()
    } else {
        match req.body.get("keys").and_then(Value::as_array) {
            Some(a) => a.iter().filter_map(|k| k.as_str().map(str::to_string)).collect(),
            None => return Err(bad("Podaj {keys: [...]} albo {all: true}.")),
        }
    };
    let (mut created, mut already, mut refused) = (Vec::new(), Vec::new(), Vec::new());
    for key in keys {
        match offers::approve_key(core, &key) {
            Approved::Created { order_id, offer_id, item } => {
                let carrier = core.world.scenario().carriers.iter().find(|c| c.id == item.carrier_id).map(|c| c.name.clone()).unwrap_or_default();
                let veh = core.world.scenario().vehicles.iter().find(|v| v.id == item.vehicle_id).map(|v| v.name.clone()).unwrap_or_default();
                core.push_feed(
                    dto::FeedLevel::Info,
                    format!("Zatwierdzono {}: oferta dla {carrier} ({veh}).", offers::order_label(order_id)),
                    Some(format!("order:{order_id}")),
                );
                created.push(json!({"key": key, "order_id": order_id, "offer_id": offer_id}));
            }
            Approved::Already(why) => already.push(json!({"key": key, "reason": why})),
            Approved::Refused(why) => refused.push(json!({"key": key, "reason": why})),
        }
    }
    if created.is_empty() && already.is_empty() && !refused.is_empty() {
        let msg = refused[0]["reason"].as_str().unwrap_or("Nie udało się zatwierdzić.").to_string();
        return Err(ApiError::conflict("nie_zatwierdzono", msg));
    }
    Ok(json!({"approved": created, "already": already, "refused": refused}))
}

fn order_create(core: &mut Core, req: &PanelReq) -> ApiResult<Value> {
    hq(req)?;
    let b = &req.body;
    let to_site = body_u32(b, "to_site")?;
    let product = parse_product(b.get("product").unwrap_or(&Value::Null))?;
    let qty = body_u32(b, "qty")?;
    let deadline_min = body_u32(b, "deadline_min")?;
    let critical = b.get("critical").and_then(Value::as_bool).unwrap_or(false);
    if qty == 0 {
        return Err(bad("Ilość musi być większa od zera."));
    }
    let Some(dest_kind) = site_kind(core, to_site) else {
        return Err(ApiError::not_found("brak_punktu", format!("Nie ma punktu {to_site}.")));
    };
    let mut from_site = match b.get("from_site") {
        None | Some(Value::Null) => None,
        Some(v) => Some(v.as_u64().and_then(|x| u32::try_from(x).ok()).ok_or_else(|| bad("Pole „from_site” musi być liczbą."))?),
    };
    if let Some(f) = from_site {
        if site_kind(core, f) != Some(dto::SiteKind::Warehouse) {
            return Err(bad(format!("Punkt {f} nie jest magazynem.")));
        }
        if f == to_site {
            return Err(bad("Magazyn źródłowy i cel muszą być różne."));
        }
        let avail = core.world.stock_available(f, product).2;
        if avail < qty {
            return Err(ApiError::conflict("brak_towaru", format!("W magazynie {f} jest wolne tylko {avail} j.ł.")));
        }
    } else if dest_kind == dto::SiteKind::Warehouse {
        // Przesunięcie bez wskazanego źródła: najbliższy magazyn z towarem (planista mógłby wskazać cel jako źródło).
        let sources = stock_sources(core, product, to_site, qty)?;
        match sources.first() {
            Some(s) => from_site = Some(s.site_id),
            None => return Err(ApiError::conflict("brak_towaru", "Żaden inny magazyn nie ma wolnego towaru w tej ilości.")),
        }
    }
    offers::ensure_real_driver_exists(core)?;
    let order_id = core.max_ids().order + 1;
    let now = core.now();
    core.emit_hq(Payload::Order(pb::OrderSet {
        order_id,
        version: 1,
        status: pb::OrderStatus::Active as i32,
        need_author: Vec::new(),
        need_seq: 0,
        product: prod_to_pb(product),
        qty,
        from_site: from_site.unwrap_or(0),
        to_site,
        deadline_s: now / 1000 + u64::from(deadline_min) * 60,
        critical,
    }));
    let dest_name = core.world.site(to_site).map_or_else(|| format!("punkt {to_site}"), |s| s.name.clone());
    core.push_feed(
        dto::FeedLevel::Info,
        format!("Zlecono przewóz {}: {} j.ł. do placówki {dest_name}{}.", offers::order_label(order_id), qty, if dest_kind == dto::SiteKind::Warehouse { " (przesunięcie)" } else { "" }),
        Some(format!("order:{order_id}")),
    );
    Ok(json!({"order_id": order_id, "from_site": from_site}))
}

#[derive(Debug, Clone)]
struct Source {
    site_id: u32,
    name: String,
    available: u32,
    travel_s: u32,
}

/// Magazyny z wolnym towarem ≥ `qty`, posortowane czasem dojazdu do celu po grafie z pominięciem blokad.
fn stock_sources(core: &Core, product: dto::Product, to_site: u32, qty: u32) -> ApiResult<Vec<Source>> {
    let Some(dest) = core.world.site(to_site) else {
        return Err(ApiError::not_found("brak_punktu", format!("Nie ma punktu {to_site}.")));
    };
    let Some(tt) = core.travel_times() else {
        return Err(ApiError::new(axum::http::StatusCode::SERVICE_UNAVAILABLE, "brak_grafu", "Brak grafu drogowego: nie można policzyć czasów dojazdu."));
    };
    let cands: Vec<(u32, String, f64, f64, u32)> = core
        .world
        .sites()
        .into_iter()
        .filter(|s| s.kind == dto::SiteKind::Warehouse && s.id != to_site)
        .filter_map(|s| {
            let avail = core.world.stock_available(s.id, product).2;
            (avail >= qty).then_some((s.id, s.name, s.lat, s.lon, avail))
        })
        .collect();
    let mut points = vec![(dest.lat, dest.lon)];
    points.extend(cands.iter().map(|c| (c.2, c.3)));
    use sz_domain::TravelTimes;
    let m = tt.matrix(&points);
    let mut out: Vec<Source> = cands
        .iter()
        .enumerate()
        .filter_map(|(i, c)| {
            let t = m[i + 1][0];
            (t != u32::MAX).then(|| Source { site_id: c.0, name: c.1.clone(), available: c.4, travel_s: t })
        })
        .collect();
    out.sort_by_key(|s| (s.travel_s, s.site_id));
    Ok(out)
}

fn stock_sources_cmd(core: &Core, req: &PanelReq) -> ApiResult<Value> {
    hq(req)?; // stany magazynów są poufne: firmy ich nie widzą
    let q = &req.query;
    let product = parse_product(&Value::String(q.get("product").cloned().unwrap_or_default()))?;
    let to_site: u32 = q.get("to_site").and_then(|s| s.parse().ok()).ok_or_else(|| bad("Brak parametru to_site."))?;
    let qty: u32 = q.get("qty").map_or(Some(1), |s| s.parse().ok()).ok_or_else(|| bad("Parametr qty musi być liczbą."))?;
    let list = stock_sources(core, product, to_site, qty)?;
    Ok(Value::Array(
        list.iter()
            .enumerate()
            .map(|(i, s)| json!({"site_id": s.site_id, "name": s.name, "available": s.available, "travel_s": s.travel_s, "suggested": i == 0}))
            .collect(),
    ))
}

// ───────────────────────── role i klucze ─────────────────────────

fn enroll_grant(core: &mut Core, req: &PanelReq) -> ApiResult<Value> {
    hq(req)?;
    let code = path_id(req)?;
    let role = match body_str(&req.body, "role")?.as_str() {
        "driver" => Role::Driver,
        "dispatcher" => Role::Dispatcher,
        "facility" => Role::Facility,
        "warehouse" => Role::Warehouse,
        other => return Err(bad(format!("Nieznana rola „{other}” (driver, dispatcher, facility, warehouse)."))),
    };
    let subject = body_u32(&req.body, "subject_id")?;
    let name = body_str(&req.body, "name")?;
    let ok = match role {
        Role::Driver => core.world.scenario().vehicles.iter().any(|v| v.id == subject),
        Role::Dispatcher => core.world.scenario().carriers.iter().any(|c| c.id == subject),
        Role::Warehouse => site_kind(core, subject) == Some(dto::SiteKind::Warehouse),
        _ => site_kind(core, subject).is_some_and(|k| k != dto::SiteKind::Warehouse),
    };
    if !ok {
        return Err(bad(format!("Podmiot {subject} nie istnieje dla tej roli.")));
    }
    let row = match core.enrollments.take(&code) {
        Ok(Some(r)) => r,
        Ok(None) => return Err(ApiError::not_found("brak_prosby", format!("Nie ma prośby o kodzie {code}."))),
        Err(e) => return Err(internal(e)),
    };
    core.emit_hq(Payload::KeyGrant(pb::KeyGrant { pubkey: row.pubkey.to_vec(), role: role as i32, subject_id: subject, name: name.clone() }));
    core.push_feed(dto::FeedLevel::Info, format!("Nadano rolę: {name} (urządzenie {code})."), None);
    Ok(json!({"author": row.author_hex()}))
}

fn key_revoke(core: &mut Core, req: &PanelReq) -> ApiResult<Value> {
    hq(req)?;
    let hexs = body_str(&req.body, "author")?;
    let author: AuthorId = hex::decode(&hexs).ok().and_then(|b| b.try_into().ok()).ok_or_else(|| bad("Pole „author” musi być 16 znakami szesnastkowymi."))?;
    if author == core.node.trust.hq_author() {
        return Err(bad("Klucza sztabu nie można unieważnić."));
    }
    if core.node.trust.role_of(&author).is_none() {
        return Err(ApiError::not_found("nieznany_autor", format!("Nie ma autora {hexs}.")));
    }
    // Domyślnie ważne zostaje wszystko, co serwer już ma; opcjonalnie `last_valid_seq` cofa dalej.
    let last = match req.body.get("last_valid_seq").and_then(Value::as_u64) {
        Some(l) => l,
        None => core.node.store.next_seq(author).saturating_sub(1),
    };
    core.emit_hq(Payload::KeyRevoked(pb::KeyRevoked { author: author.to_vec(), last_valid_seq: last }));
    core.node.store.purge_author_after(author, last).map_err(internal)?;
    core.rebuild_world();
    core.push_feed(dto::FeedLevel::Alert, format!("Unieważniono klucz {hexs} (ważne zdarzenia do numeru {last})."), None);
    Ok(json!({"last_valid_seq": last}))
}

fn inject_fake(core: &mut Core, req: &PanelReq) -> ApiResult<Value> {
    hq(req)?;
    let variant = body_str(&req.body, "variant")?;
    let now = core.now();
    let hlc = Hlc(now << 16);
    let announce = || Payload::Announcement(pb::Announcement { text: "Fałszywka demo".into(), alarm: true });
    let (ev, opis) = match variant.as_str() {
        "bad_sig" => {
            let kp = core.hq.clone();
            let seq = core.node.store.next_seq(kp.author_id());
            let mut ev = sz_core::sign_event(&kp, seq, hlc, 0, announce());
            ev.sig[0] ^= 0xff;
            (ev, "zły podpis")
        }
        "unknown_author" => {
            let kp = Keypair::from_seed([0x5a; 32]);
            (sz_core::sign_event(&kp, 1, hlc, 0, announce()), "nieznany autor")
        }
        "unauthorized" => {
            let Some(id) = core.scenario.identities.iter().find(|i| i.role == sz_domain::scenario::ScenarioRole::Facility) else {
                return Err(ApiError::conflict("brak_placowki", "Scenariusz nie ma żadnej placówki."));
            };
            let kp = core.keypair_for(Role::Facility, id.subject_id);
            let seq = core.node.store.next_seq(kp.author_id());
            let p = Payload::Obstruction(pb::ObstructionObs { edge_id: 1, kind: pb::ObstructionKind::Blocked as i32, passable: false, lat_e5: 0, lon_e5: 0 });
            (sz_core::sign_event(&kp, seq, hlc, 600, p), "brak uprawnień")
        }
        other => return Err(bad(format!("Nieznany wariant „{other}” (bad_sig, unknown_author, unauthorized)."))),
    };
    // Własna weryfikacja serwera, jak dla zdarzenia z meshu. Nic nie trafia do dziennika.
    match core.node.trust.verify(&ev, now, Origin::Mesh) {
        Err(r) => {
            core.note_reject(r, dto::Via::Sim);
            core.push_feed(dto::FeedLevel::Warn, format!("Odrzucono fałszywkę: {opis}."), None);
            Ok(json!({"rejected": r.code()}))
        }
        Ok(_) => Err(ApiError::internal("Fałszywka przeszła weryfikację: to błąd zaufania serwera.")),
    }
}

// ───────────────────────── pozostałe zdarzenia sztabu i firm ─────────────────────────

fn vehicle_availability(core: &mut Core, req: &PanelReq) -> ApiResult<Value> {
    let vid = path_u32(req)?;
    let available = body_bool(&req.body, "available")?;
    let Some(carrier) = core.world.scenario().vehicles.iter().find(|v| v.id == vid).map(|v| v.carrier_id) else {
        return Err(ApiError::not_found("brak_pojazdu", format!("Nie ma pojazdu {vid}.")));
    };
    if req.actor != Actor::Hq && req.actor != Actor::Carrier(carrier) {
        return Err(ApiError::forbidden("cudzy_pojazd", "Dostępność pojazdu ustawia jego firma albo sztab."));
    }
    let kp = core.keypair_for(Role::Dispatcher, carrier);
    core.emit(&kp, Payload::VehicleAvail(pb::VehicleAvailability { vehicle_id: vid, available }));
    Ok(Value::Null)
}

fn site_status(core: &mut Core, req: &PanelReq) -> ApiResult<Value> {
    hq(req)?;
    let id = path_u32(req)?;
    if core.world.site(id).is_none() {
        return Err(ApiError::not_found("brak_punktu", format!("Nie ma punktu {id}.")));
    }
    let avail = match body_str(&req.body, "avail")?.as_str() {
        "open" => pb::Availability::Open,
        "limited" => pb::Availability::Limited,
        "full" => pb::Availability::Full,
        "closed" => pb::Availability::Closed,
        o => return Err(bad(format!("Nieznany status „{o}” (open, limited, full, closed)."))),
    };
    let mut lacking = Vec::new();
    for p in req.body.get("lacking").and_then(Value::as_array).cloned().unwrap_or_default() {
        lacking.push(prod_to_pb(parse_product(&p)?));
    }
    let note = req.body.get("note").and_then(Value::as_str).unwrap_or("").to_string();
    if note.chars().count() > 80 {
        return Err(bad("Uwaga może mieć najwyżej 80 znaków."));
    }
    let free_places = match req.body.get("free_places") {
        None | Some(Value::Null) => None,
        Some(v) => match v.as_u64() {
            Some(n) if n <= 100_000 => Some(n as u32),
            _ => return Err(bad("Wolne miejsca: liczba całkowita od 0 do 100000.")),
        },
    };
    core.emit_hq(Payload::SiteStatus(pb::SiteStatusSet { site_id: id, avail: avail as i32, lacking, note, free_places }));
    Ok(Value::Null)
}

fn stock_set(core: &mut Core, req: &PanelReq) -> ApiResult<Value> {
    hq(req)?;
    let site_id = body_u32(&req.body, "site_id")?;
    let product = parse_product(req.body.get("product").unwrap_or(&Value::Null))?;
    let qty = body_u32(&req.body, "qty")?;
    if site_kind(core, site_id) != Some(dto::SiteKind::Warehouse) {
        return Err(bad(format!("Punkt {site_id} nie jest magazynem.")));
    }
    core.emit_hq(Payload::StockSet(pb::StockSet { site_id, product: prod_to_pb(product), qty }));
    Ok(Value::Null)
}

fn obstruction(core: &mut Core, req: &PanelReq) -> ApiResult<Value> {
    hq(req)?;
    let lat = body_f64(&req.body, "lat")?;
    let lon = body_f64(&req.body, "lon")?;
    // Współrzędne spoza globu (albo NaN/∞) nie mają odcinka do przyciągnięcia: 400 zamiast paniki w grafie.
    if !(lat.is_finite() && lon.is_finite() && (-90.0..=90.0).contains(&lat) && (-180.0..=180.0).contains(&lon)) {
        return Err(bad("Współrzędne muszą być liczbami skończonymi: szerokość od -90 do 90, długość od -180 do 180."));
    }
    let passable = body_bool(&req.body, "passable")?;
    let kind = match body_str(&req.body, "kind")?.as_str() {
        "blocked" => pb::ObstructionKind::Blocked,
        "flooded" => pb::ObstructionKind::Flooded,
        "bridge_out" => pb::ObstructionKind::BridgeOut,
        "accident" => pb::ObstructionKind::Accident,
        "debris" => pb::ObstructionKind::Debris,
        o => return Err(bad(format!("Nieznany rodzaj utrudnienia „{o}”."))),
    };
    let Some(g) = core.graph.clone() else {
        return Err(ApiError::new(axum::http::StatusCode::SERVICE_UNAVAILABLE, "brak_grafu", "Brak grafu drogowego: nie można przyciągnąć zgłoszenia do odcinka."));
    };
    // `edge_id` w treści wskazuje odcinek wprost (odwołanie istniejącego zgłoszenia); bez niego przyciągamy punkt.
    let edge_id = match req.body.get("edge_id").and_then(Value::as_u64) {
        Some(e) if (e as usize) < g.edge_count() => e as u32,
        Some(e) => return Err(bad(format!("Nieznany odcinek drogi {e}."))),
        None => g.nearest_edge(lat, lon),
    };
    let [a, b] = g.edge_line(edge_id);
    let (mlat, mlon) = ((a.0 + b.0) / 2.0, (a.1 + b.1) / 2.0);
    core.emit_hq(Payload::Obstruction(pb::ObstructionObs {
        edge_id,
        kind: kind as i32,
        passable,
        lat_e5: (mlat * 1e5).round() as i32,
        lon_e5: (mlon * 1e5).round() as i32,
    }));
    let what = match kind {
        pb::ObstructionKind::Blocked => "droga zablokowana",
        pb::ObstructionKind::Flooded => "zalanie",
        pb::ObstructionKind::BridgeOut => "most wyłączony",
        pb::ObstructionKind::Accident => "wypadek",
        pb::ObstructionKind::Debris => "gruz na drodze",
        _ => "utrudnienie",
    };
    let pass = if passable { "przejezdne" } else { "nieprzejezdne" };
    if passable {
        core.push_feed(dto::FeedLevel::Info, format!("Sztab odwołał utrudnienie: {what} (droga przejezdna); trafia do telefonów i planisty."), None);
    } else {
        core.push_feed(dto::FeedLevel::Warn, format!("Sztab zgłosił utrudnienie: {what} ({pass}); trafia do telefonów i planisty."), None);
    }
    Ok(json!({"edge_id": edge_id}))
}
