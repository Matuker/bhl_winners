// Własność: orkiestracja serwera (paczka R7). Cykl życia ofert: wystawienie, odpowiedź, wygaśnięcie, ponowna oferta.
//
// Wszystkie zdarzenia powstają tu jawnie: z decyzji człowieka (zatwierdzenie, odpowiedź firmy)
// albo z reguł spec 05 §5 (wygaśnięcie, `auto_reoffer`, propozycje anulowania).

use sz_core::pb;
use sz_core::{Payload, Role};
use sz_domain::derive::{prod_to_pb, urgency_at, OrderRt};
use sz_domain::{dto, parse_key, why_from_spec, ItemKey};
use sz_planner::{solve, ItemOut, Params};

use crate::error::{ApiError, ApiResult};
use crate::state::{Actor, Core};

/// Czas oferty w sekundach wg pilności (spec 01 §3 pytanie 3): realnie 5/10/20/30 min,
/// w demo 45/60/90/120 s.
pub fn offer_timeout_s(demo: bool, u: dto::Urgency) -> u32 {
    match (demo, u) {
        (true, dto::Urgency::Critical) => 45,
        (true, dto::Urgency::High) => 60,
        (true, dto::Urgency::Normal) => 90,
        (true, dto::Urgency::Low) => 120,
        (false, dto::Urgency::Critical) => 300,
        (false, dto::Urgency::High) => 600,
        (false, dto::Urgency::Normal) => 1200,
        (false, dto::Urgency::Low) => 1800,
    }
}

pub fn order_label(id: u32) -> String {
    format!("Z-{id}")
}

fn carrier_name(core: &Core, id: u32) -> String {
    core.world.scenario().carriers.iter().find(|c| c.id == id).map(|c| c.name.clone()).unwrap_or_else(|| format!("firma {id}"))
}

fn vehicle_name(core: &Core, id: u32) -> String {
    core.world.scenario().vehicles.iter().find(|v| v.id == id).map(|v| v.name.clone()).unwrap_or_else(|| format!("pojazd {id}"))
}

/// `OrderSet` z istniejącego zlecenia (zmiana magazynu: wersja + 1, anulowanie: status CANCELLED).
pub fn order_set_from(o: &OrderRt, version: u32, status: pb::OrderStatus, from_site: Option<u32>) -> Payload {
    let (need_author, need_seq) = match o.need_id.as_deref().and_then(|n| n.split_once('-')) {
        Some((a, s)) => (hex::decode(a).unwrap_or_default(), s.parse().unwrap_or(0)),
        None => (Vec::new(), 0),
    };
    Payload::Order(pb::OrderSet {
        order_id: o.id,
        version,
        status: status as i32,
        need_author,
        need_seq,
        product: prod_to_pb(o.product),
        qty: o.qty,
        from_site: from_site.unwrap_or(0),
        to_site: o.to_site,
        deadline_s: o.deadline_ms / 1000,
        critical: o.critical,
    })
}

// ───────────────────────── zatwierdzanie ─────────────────────────

#[derive(Debug)]
pub enum Approved {
    Created { order_id: u32, offer_id: u32, item: Box<ItemOut> },
    /// Pozycja nie wymaga działania (idempotencja): zlecenie już istnieje.
    Already(String),
    /// Nie da się zatwierdzić (brak pozycji w planie, brak towaru).
    Refused(String),
}

fn plan_item(core: &Core, key: &str) -> Option<ItemOut> {
    core.plan.as_ref().and_then(|p| p.items.iter().find(|i| i.order_key == key)).cloned()
}

/// Podpowiedź planu bywa starsza niż stan świata (plan przelicza się po 300 ms ciszy). Zatwierdzenie
/// sprawdza więc bieżącą dostępność pojazdu i nie wystawia oferty pojazdowi wyłączonemu po policzeniu planu.
fn vehicle_unavailable(core: &Core, item: &ItemOut) -> Option<String> {
    let available = core.world.vehicle(item.vehicle_id).is_none_or(|v| v.available);
    (!available).then(|| format!("Pojazd {} jest niedostępny; podpowiedź planu jest nieaktualna, przelicz plan.", vehicle_name(core, item.vehicle_id)))
}

/// Zatwierdza jedną pozycję planu: `OrderSet` (nowe zlecenie albo wersja + 1) i `OfferIssued`.
/// Powtórzenie tej samej pozycji nie tworzy drugiego zlecenia.
pub fn approve_key(core: &mut Core, key: &str) -> Approved {
    let now = core.now();
    match parse_key(key) {
        None => Approved::Refused(format!("Nieznany klucz pozycji „{key}”.")),
        Some(ItemKey::Need(nid)) => {
            let Some(n) = core.world.needs_iter().find(|n| n.id == nid).cloned() else {
                return Approved::Refused(format!("Nie ma potrzeby {nid}."));
            };
            if n.state != dto::NeedState::Open {
                return Approved::Already("potrzeba ma już zlecenie".into());
            }
            let Some(item) = plan_item(core, key) else {
                return Approved::Refused("Pozycji nie ma w bieżącej podpowiedzi planu; przelicz plan.".into());
            };
            if item.frozen {
                return Approved::Already("pozycja zamrożona".into());
            }
            if let Some(why) = vehicle_unavailable(core, &item) {
                return Approved::Refused(why);
            }
            let avail = core.world.stock_available(item.source_site, n.product).2;
            if avail < n.qty {
                return Approved::Refused(format!("W magazynie {} jest tylko {} j.ł. wolnych (potrzeba {}).", item.source_site, avail, n.qty));
            }
            let order_id = core.world.max_ids().order + 1;
            let (author, seq) = nid.split_once('-').unwrap_or(("", "0"));
            let urgency = urgency_at(n.depletes_at_ms, now, n.life_threat);
            core.emit_hq(Payload::Order(pb::OrderSet {
                order_id,
                version: 1,
                status: pb::OrderStatus::Active as i32,
                need_author: hex::decode(author).unwrap_or_default(),
                need_seq: seq.parse().unwrap_or(0),
                product: prod_to_pb(n.product),
                qty: n.qty,
                from_site: item.source_site,
                to_site: n.site_id,
                deadline_s: n.depletes_at_ms / 1000,
                critical: urgency == dto::Urgency::Critical,
            }));
            let offer_id = issue_offer(core, order_id, item.source_site, &item);
            core.plan_approved.push(key.to_string());
            Approved::Created { order_id, offer_id, item: Box::new(item) }
        }
        Some(ItemKey::Order(id)) => {
            let Some(o) = core.world.order(id).cloned() else {
                return Approved::Refused(format!("Nie ma zlecenia {}.", order_label(id)));
            };
            if o.state != dto::OrderState::Unassigned {
                return Approved::Already("zlecenie ma już ofertę albo jest zamknięte".into());
            }
            let Some(item) = plan_item(core, key) else {
                return Approved::Refused("Pozycji nie ma w bieżącej podpowiedzi planu; przelicz plan.".into());
            };
            if item.frozen {
                return Approved::Already("pozycja zamrożona".into());
            }
            if let Some(why) = vehicle_unavailable(core, &item) {
                return Approved::Refused(why);
            }
            // Magazyn wskazany przez sztab przy „Zleć przewóz” obowiązuje do pierwszej oferty.
            // Planista przypina go (`OrderIn.source_lock`), więc pozycja planu ma ten sam magazyn;
            // rozjazd oznacza nieaktualną podpowiedź i nie jest maskowany podmianą źródła.
            let ever_offered = core.world.offers_iter().any(|x| x.order_id == id);
            let src = match (o.from_site, ever_offered) {
                (Some(s), false) => {
                    if item.source_site != s {
                        return Approved::Refused(format!(
                            "Podpowiedź planu wskazuje magazyn {}, a zlecenie {} ma wskazany magazyn {}; przelicz plan.",
                            item.source_site,
                            order_label(id),
                            s
                        ));
                    }
                    s
                }
                _ => item.source_site,
            };
            let avail = core.world.stock_available(src, o.product).2;
            if avail < o.qty {
                return Approved::Refused(format!("W magazynie {} jest tylko {} j.ł. wolnych (zlecenie {} wymaga {}).", src, avail, order_label(id), o.qty));
            }
            if o.from_site != Some(src) {
                core.emit_hq(order_set_from(&o, o.version + 1, pb::OrderStatus::Active, Some(src)));
            }
            let offer_id = issue_offer(core, id, src, &item);
            core.plan_approved.push(key.to_string());
            Approved::Created { order_id: id, offer_id, item: Box::new(item) }
        }
    }
}

fn issue_offer(core: &mut Core, order_id: u32, from_site: u32, item: &ItemOut) -> u32 {
    let now = core.now();
    let urgency = core.world.order_dto(order_id, now).map(|o| o.urgency).unwrap_or(dto::Urgency::Normal);
    let offer_id = core.world.max_ids().offer + 1;
    core.emit_hq(Payload::OfferIssued(pb::OfferIssued {
        offer_id,
        order_id,
        carrier_id: item.carrier_id,
        vehicle_id: item.vehicle_id,
        from_site,
        timeout_s: offer_timeout_s(core.cfg.demo_timeouts, urgency),
    }));
    core.orch.why_by_order.insert(order_id, item.why_spec);
    offer_id
}

/// Reguła `auto_reoffer`: zlecenie, które już miało ofertę i znów jest wolne (odmowa, wygaśnięcie,
/// odrzucenie przez kierowcę), dostaje ofertę dla kolejnego przewoźnika bez kliknięcia.
/// Bez flagi sztab widzi tylko wpis i zatwierdza ręcznie.
pub fn auto_reoffer(core: &mut Core) {
    let Some(plan) = core.plan.clone() else { return };
    let candidates: Vec<(String, u32)> = plan
        .items
        .iter()
        .filter(|i| !i.frozen)
        .filter_map(|i| crate::orchestrator::order_id_of(&i.order_key).map(|id| (i.order_key.clone(), id)))
        .collect();
    for (key, id) in candidates {
        let Some(o) = core.world.order(id).cloned() else { continue };
        if o.state != dto::OrderState::Unassigned {
            continue;
        }
        let Some(last) = core.world.offers_iter().filter(|x| x.order_id == id).max_by_key(|x| (x.ord, x.id)).cloned() else {
            continue; // zlecenie ręczne, jeszcze nigdy nie zatwierdzone
        };
        let cause = match last.state {
            dto::OfferState::Rejected => format!("{} odmówił {}", carrier_name(core, last.carrier), order_label(id)),
            dto::OfferState::Expired => format!("{} nie odpowiedział na ofertę {}", carrier_name(core, last.carrier), order_label(id)),
            _ => format!("Kierowca {} odrzucił {}", vehicle_name(core, last.vehicle), order_label(id)),
        };
        if !core.cfg.auto_reoffer {
            if core.orch.noted.insert((id, last.id)) {
                core.push_feed(
                    dto::FeedLevel::Warn,
                    format!("{cause}. Nowy przydział czeka na zatwierdzenie."),
                    Some(key.clone()),
                );
            }
            continue;
        }
        if let Approved::Created { item, .. } = approve_key(core, &key) {
            core.orch.noted.insert((id, last.id));
            core.push_feed(
                dto::FeedLevel::Warn,
                format!("{cause} → oferta dla {} ({}): {}", carrier_name(core, item.carrier_id), vehicle_name(core, item.vehicle_id), item.why),
                Some(format!("order:{id}")),
            );
        }
    }
    // Zlecenia po odmowie, dla których planista nie ma już przewoźnika.
    for u in &plan.unassigned {
        let Some(id) = crate::orchestrator::order_id_of(&u.order_key) else { continue };
        let Some(o) = core.world.order(id) else { continue };
        if o.state != dto::OrderState::Unassigned {
            continue;
        }
        let Some(last) = core.world.offers_iter().filter(|x| x.order_id == id).max_by_key(|x| (x.ord, x.id)).cloned() else { continue };
        if core.orch.noted.insert((id, last.id)) {
            core.push_feed(
                dto::FeedLevel::Alert,
                format!("{}: nie ma kogo poprosić o przewóz ({}).", order_label(id), u.reason),
                Some(u.order_key.clone()),
            );
        }
    }
}

// ───────────────────────── odpowiedzi na oferty ─────────────────────────

/// Numer dostawy zlecenia na trasie pojazdu w bieżącej podpowiedzi planu (liczony od 1 po dostawach).
fn route_position(core: &Core, order_id: u32, vehicle_id: u32) -> Option<u32> {
    let route = core.plan.as_ref()?.routes.iter().find(|r| r.vehicle_id == vehicle_id)?;
    let need_key = core.world.order(order_id).and_then(|o| o.need_id.clone()).map(|n| format!("need:{n}"));
    let order_key = format!("order:{order_id}");
    let drops: Vec<&str> = route.stops.iter().filter(|s| s.kind == sz_planner::StopKind::Dropoff).map(|s| s.order_key.as_str()).collect();
    let idx = drops.iter().position(|k| *k == order_key || Some(*k) == need_key.as_deref())?;
    Some(idx as u32 + 1)
}

/// `Proposal{ADD}` dla pojazdu z ofertą; `why` jako kody z planu.
fn add_proposal(core: &mut Core, order_id: u32, vehicle_id: u32, spec: Option<sz_planner::WhySpec>) {
    let spec = spec
        .or_else(|| core.orch.why_by_order.get(&order_id).copied())
        .or_else(|| plan_item(core, &format!("order:{order_id}")).map(|i| i.why_spec));
    // Miejsce w trasie z planu (1 = pierwsza dostawa pojazdu), nie kolejność akceptacji. Gdy planu
    // nie ma albo nie zawiera tej dostawy (np. drugi pojazd przy dublowaniu), pozycja trafia na koniec kolejki.
    let position = route_position(core, order_id, vehicle_id)
        .unwrap_or_else(|| core.world.vehicle(vehicle_id).map_or(1, |v| (v.queue.len() + v.pending.len()) as u32 + 1));
    let proposal_id = core.world.max_ids().proposal + 1;
    core.emit_hq(Payload::Proposal(pb::Proposal {
        proposal_id,
        kind: pb::ProposalKind::Add as i32,
        order_id,
        vehicle_id,
        position,
        why: spec.map(|s| why_from_spec(&s)),
    }));
}

/// `POST /api/offers/:id/answer`: odpowiada firma-właściciel oferty.
pub fn answer_offer(core: &mut Core, actor: Actor, offer_id: u32, accept: bool) -> ApiResult<()> {
    let Some(offer) = core.world.offer(offer_id).cloned() else {
        return Err(ApiError::not_found("brak_oferty", format!("Nie ma oferty {offer_id}.")));
    };
    if actor != Actor::Carrier(offer.carrier) {
        return Err(ApiError::forbidden("cudza_oferta", "Na ofertę może odpowiedzieć tylko firma, do której jest skierowana."));
    }
    match (offer.state, accept) {
        (dto::OfferState::Pending, _) => {}
        (dto::OfferState::Accepted, true) | (dto::OfferState::Rejected, false) => return Ok(()),
        (st, _) => {
            return Err(ApiError::conflict("oferta_rozstrzygnieta", format!("Oferta jest już rozstrzygnięta ({st:?}).")));
        }
    }
    let state = core.world.order(offer.order_id).map(|o| o.state);
    if state != Some(dto::OrderState::Offered) {
        return Err(ApiError::conflict("zlecenie_nieaktualne", "Zlecenie nie czeka już na odpowiedź na tę ofertę."));
    }
    let kp = core.keypair_for(Role::Dispatcher, offer.carrier);
    core.emit(
        &kp,
        Payload::OfferAnswered(pb::OfferAnswered {
            offer_id,
            answer: if accept { pb::OfferAnswer::Accept } else { pb::OfferAnswer::Reject } as i32,
        }),
    );
    if accept {
        add_proposal(core, offer.order_id, offer.vehicle, None);
    }
    Ok(())
}

/// Wygasła oferta: `OfferAnswered{EXPIRED}` zapisywane dokładnie raz (po zapisie oferta przestaje być oczekująca).
pub fn expire_offer(core: &mut Core, offer_id: u32) {
    if core.world.offer(offer_id).is_some_and(|o| o.state == dto::OfferState::Pending) {
        core.emit_hq(Payload::OfferAnswered(pb::OfferAnswered { offer_id, answer: pb::OfferAnswer::Expired as i32 }));
    }
}

/// Brak kontaktu z kierowcą ponad próg: `Order.can_duplicate` wynika z projekcji; dla krytycznych wpis `alert`.
pub fn driver_silent(core: &mut Core, order_id: u32, now: u64) {
    let Some(o) = core.world.order_dto(order_id, now) else { return };
    let mins = o.waiting_since_ms.map_or(0, |w| now.saturating_sub(w) / 60_000);
    let veh = o.vehicle_id.map(|v| vehicle_name(core, v)).unwrap_or_default();
    let (level, text) = if o.urgency == dto::Urgency::Critical {
        (dto::FeedLevel::Alert, format!("{} (krytyczne): kierowca {veh} nie potwierdził od {mins} min. Można zdublować zlecenie.", order_label(order_id)))
    } else {
        (dto::FeedLevel::Warn, format!("{}: kierowca {veh} nie potwierdził od {mins} min. Można zdublować zlecenie.", order_label(order_id)))
    };
    core.push_feed(level, text, Some(format!("order:{order_id}")));
}

/// Przegrani po zdublowaniu i kierowcy anulowanych zleceń dostają `Proposal{CANCEL}`.
pub fn process_cancel_due(core: &mut Core) {
    for (order_id, vehicle_id) in core.world.cancel_proposals_due() {
        let proposal_id = core.world.max_ids().proposal + 1;
        core.emit_hq(Payload::Proposal(pb::Proposal {
            proposal_id,
            kind: pb::ProposalKind::Cancel as i32,
            order_id,
            vehicle_id,
            position: 0,
            why: None,
        }));
        core.push_feed(
            dto::FeedLevel::Info,
            format!("{}: prośba o anulowanie dla {}.", order_label(order_id), vehicle_name(core, vehicle_id)),
            Some(format!("order:{order_id}")),
        );
    }
}

// ───────────────────────── anulowanie i dublowanie ─────────────────────────

pub fn cancel_order(core: &mut Core, order_id: u32) -> ApiResult<()> {
    let Some(o) = core.world.order(order_id).cloned() else {
        return Err(ApiError::not_found("brak_zlecenia", format!("Nie ma zlecenia {}.", order_label(order_id))));
    };
    match o.state {
        dto::OrderState::Cancelled => return Ok(()),
        dto::OrderState::PickedUp | dto::OrderState::Delivered | dto::OrderState::Closed => {
            return Err(ApiError::conflict("zlecenie_w_toku", "Towar jest już odebrany albo dostarczony; zlecenia nie można anulować."));
        }
        _ if o.cancel_requested => return Ok(()),
        _ => {}
    }
    core.emit_hq(order_set_from(&o, o.version + 1, pb::OrderStatus::Cancelled, o.from_site));
    process_cancel_due(core);
    Ok(())
}

/// Druga propozycja dla innego pojazdu tej samej firmy (pierwszy wykluczony).
pub fn duplicate_order(core: &mut Core, order_id: u32) -> ApiResult<()> {
    let now = core.now();
    let Some(dto_o) = core.world.order_dto(order_id, now) else {
        return Err(ApiError::not_found("brak_zlecenia", format!("Nie ma zlecenia {}.", order_label(order_id))));
    };
    if dto_o.duplicate_pending {
        return Ok(()); // idempotentnie: druga propozycja już jest
    }
    if !dto_o.can_duplicate {
        return Err(ApiError::conflict("za_wczesnie", "Zlecenie nie przekroczyło jeszcze progu braku kontaktu z kierowcą."));
    }
    let o = core.world.order(order_id).cloned().ok_or_else(|| ApiError::not_found("brak_zlecenia", "Brak zlecenia."))?;
    let Some(graph) = core.graph.clone() else {
        return Err(ApiError::new(axum::http::StatusCode::SERVICE_UNAVAILABLE, "brak_grafu", "Brak grafu drogowego: nie można policzyć drugiego pojazdu."));
    };

    // Problem z tym jednym zleceniem odmrożonym: pojazdy z propozycją wykluczone, inne firmy też.
    struct Rec(std::cell::RefCell<Vec<(f64, f64)>>);
    impl sz_domain::TravelTimes for Rec {
        fn matrix(&self, p: &[(f64, f64)]) -> Vec<Vec<u32>> {
            *self.0.borrow_mut() = p.to_vec();
            vec![vec![0; p.len()]; p.len()]
        }
    }
    let rec = Rec(Default::default());
    let params = Params { time_limit_ms: core.cfg.planner_ms.min(400), ..Params::default() };
    let mut problem = core.world.planning_problem(now, &rec, &params);
    let key = format!("order:{order_id}");
    let live: Vec<u32> = o.live_vehicles().into_iter().collect();
    let unavailable: Vec<u32> = core.world.scenario().vehicles.iter().filter(|v| core.world.vehicle(v.id).is_some_and(|r| !r.available)).map(|v| v.id).collect();
    let carriers: Vec<u32> = core.world.scenario().carriers.iter().map(|c| c.id).filter(|c| Some(*c) != o.carrier).collect();
    let Some(oi) = problem.orders.iter_mut().find(|x| x.key == key) else {
        return Err(ApiError::conflict("poza_planem", "Zlecenia nie ma w problemie planisty."));
    };
    oi.frozen = None;
    oi.prev = None;
    oi.banned_vehicles = live.iter().chain(unavailable.iter()).copied().collect();
    oi.banned_carriers = carriers;
    for v in &mut problem.vehicles {
        v.committed.retain(|s| s.order_key != key);
    }
    let points = rec.0.take();
    let blocked = core.world.blocked_edges(now);
    let nodes: Vec<u32> = points.iter().map(|&(la, lo)| graph.nearest_node(la, lo)).collect();
    problem.travel_s = graph.matrix(&nodes, &blocked);
    let plan = solve(&problem);
    match plan.items.iter().find(|i| i.order_key == key) {
        Some(item) if !live.contains(&item.vehicle_id) => {
            let (vehicle, spec) = (item.vehicle_id, item.why_spec);
            add_proposal(core, order_id, vehicle, Some(spec));
            core.push_feed(
                dto::FeedLevel::Info,
                format!("{} zdublowane: druga propozycja dla {}.", order_label(order_id), vehicle_name(core, vehicle)),
                Some(key),
            );
            Ok(())
        }
        _ => {
            let reason = plan.unassigned.iter().find(|u| u.order_key == key).map(|u| u.reason.clone()).unwrap_or_else(|| "brak innego pojazdu".into());
            Err(ApiError::conflict("brak_pojazdu", format!("Nie ma drugiego pojazdu tej firmy: {reason}.")))
        }
    }
}

// ───────────────────────── wyjaśnienie po wygaśnięciu oferty ─────────────────────────

/// Planista wyklucza przewoźnika po `Rejected` i po `Expired` tak samo (`banned_carriers`), więc jego
/// wyjaśnienie `AfterRefusal` zawsze brzmi „odmówił”. Kod w proto nie rozróżnia wygaśnięcia, więc tekst
/// dla sztabu poprawiamy tu: jeśli ostatnia oferta tego zlecenia dla wskazanej firmy wygasła, firma
/// „nie odpowiedziała w czasie”.
pub fn fix_expired_why(core: &Core, plan: &mut sz_planner::Plan) {
    for it in plan.items.iter_mut().filter(|i| i.why_spec.code == sz_planner::WhyKind::AfterRefusal) {
        let Some(id) = crate::orchestrator::order_id_of(&it.order_key) else { continue };
        let c = it.why_spec.refused_carrier_id;
        let last = core.world.offers_iter().filter(|x| x.order_id == id && x.carrier == c).max_by_key(|x| (x.ord, x.id));
        if last.is_some_and(|x| x.state == dto::OfferState::Expired) {
            it.why = expired_why(&it.why, &carrier_name(core, c));
        }
    }
}

fn expired_why(why: &str, carrier: &str) -> String {
    why.replacen(&format!("{carrier} odmówił;"), &format!("{carrier} nie odpowiedział w czasie;"), 1)
}

#[cfg(test)]
mod testy {
    use super::expired_why;

    #[test]
    fn wygasniecie_to_nie_odmowa() {
        let w = "K1 (TransMaz): Flota Miejska odmówił; zaakceptowane trasy bez zmian";
        assert_eq!(
            expired_why(w, "Flota Miejska"),
            "K1 (TransMaz): Flota Miejska nie odpowiedział w czasie; zaakceptowane trasy bez zmian"
        );
        // inna firma w zdaniu: tekst bez zmian
        assert_eq!(expired_why(w, "Inna"), w);
    }
}
