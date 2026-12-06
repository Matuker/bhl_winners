//! Widoki stanu: `snapshot` w kształcie `web/src/api/types.ts`, odczyty dla serwera, `tick`.

use std::collections::{BTreeMap, BTreeSet};

use sz_core::pb::{self, Role};
use sz_core::AuthorId;
use sz_planner::Plan;

use crate::derive::{urgency_at, Delivery, Meta, Names, OrderRt, Pickup};
use crate::dto::{self, OrderState};
use crate::why::why_sentence;
use crate::{Due, SnapshotExtras, World};

/// Zaufanie do obserwacji wg roli autora (spec 06 §4).
fn trust(role: Role) -> f64 {
    match role {
        Role::Driver => 0.5,
        Role::Dispatcher => 0.6,
        Role::Hq => 1.0,
        _ => 0.0,
    }
}

const EPS: f64 = 1e-9;

fn urgency_rank(u: dto::Urgency) -> u8 {
    match u {
        dto::Urgency::Critical => 0,
        dto::Urgency::High => 1,
        dto::Urgency::Normal => 2,
        dto::Urgency::Low => 3,
    }
}

/// Zebrana wiarygodność utrudnienia na odcinku.
struct ObsAgg {
    edge_id: u32,
    credibility: f64,
    confirmations: u32,
    denials: u32,
    expires_at_ms: u64,
    kind: dto::ObstructionKind,
    lat: f64,
    lon: f64,
    meta: Meta,
}

/// Streszczenie zlecenia na potrzeby serwera (krótszy odczyt niż pełne `dto::Order`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct MaxIds {
    pub order: u32,
    pub offer: u32,
    pub proposal: u32,
}

impl World {
    pub(crate) fn names(&self) -> Names<'_> {
        Names { scn: &self.scenario, sites: &self.core().sites }
    }

    fn info(&self, m: &Meta) -> dto::Info {
        let label = match self.core().idents.get(&m.author) {
            Some(i) => i.name.clone(),
            None => "Sztab".to_string(),
        };
        dto::Info { at_ms: m.at_ms, author: hex::encode(m.author), author_label: label, via: via_to_dto(m.via), via_label: None }
    }

    /// Pilność zlecenia na `now_ms` (termin 0 = brak terminu: niska, chyba że krytyczne).
    pub(crate) fn order_urgency(o: &OrderRt, now_ms: u64) -> dto::Urgency {
        if o.deadline_ms == 0 {
            return if o.critical { dto::Urgency::Critical } else { dto::Urgency::Low };
        }
        urgency_at(o.deadline_ms, now_ms, o.critical)
    }

    fn silent_threshold_ms(&self, critical: bool) -> u64 {
        match (self.demo_timeouts, critical) {
            (true, true) => 60_000,
            (true, false) => 180_000,
            (false, true) => 600_000,
            (false, false) => 1_800_000,
        }
    }

    // ----------------------------------------------------------- odczyty

    pub fn sites(&self) -> Vec<dto::Site> {
        self.core()
            .sites
            .values()
            .map(|s| dto::Site {
                id: s.id,
                kind: s.kind,
                name: s.name.clone(),
                lat: s.lat,
                lon: s.lon,
                contact: s.contact.clone(),
                status: s.status.as_ref().map(|st| dto::SiteStatus {
                    avail: st.avail,
                    lacking: st.lacking.clone(),
                    note: st.note.clone(),
                    free_places: st.free_places,
                    info: self.info(&st.meta),
                }),
            })
            .collect()
    }

    /// Potrzeby posortowane: klasa pilności, potem czas do wyczerpania, potem identyfikator.
    pub fn needs(&self, now_ms: u64) -> Vec<dto::Need> {
        let mut v: Vec<dto::Need> = self
            .core()
            .needs
            .iter()
            .map(|n| dto::Need {
                id: n.id.clone(),
                site_id: n.site_id,
                product: n.product,
                qty: n.qty,
                lasts_min: n.lasts_min,
                life_threat: n.life_threat,
                depletes_at_ms: n.depletes_at_ms,
                urgency: urgency_at(n.depletes_at_ms, now_ms, n.life_threat),
                state: n.state,
                order_id: n.order_id,
                note: n.note.clone(),
                info: self.info(&n.meta),
                bytes: n.bytes,
            })
            .collect();
        v.sort_by(|a, b| {
            (urgency_rank(a.urgency), a.depletes_at_ms, &a.id).cmp(&(urgency_rank(b.urgency), b.depletes_at_ms, &b.id))
        });
        v
    }

    pub fn orders(&self, now_ms: u64) -> Vec<dto::Order> {
        self.orders_with(now_ms, None)
    }

    pub fn order_dto(&self, id: u32, now_ms: u64) -> Option<dto::Order> {
        self.orders(now_ms).into_iter().find(|o| o.id == id)
    }

    fn orders_with(&self, now_ms: u64, plan: Option<&Plan>) -> Vec<dto::Order> {
        let core = self.core();
        let names = self.names();
        let items: BTreeMap<&str, &sz_planner::ItemOut> = plan
            .map(|p| p.items.iter().map(|i| (i.order_key.as_str(), i)).collect())
            .unwrap_or_default();
        core.orders
            .values()
            .map(|o| {
                let urgency = Self::order_urgency(o, now_ms);
                let item = items.get(crate::order_key(o.id).as_str());
                let why = o
                    .why
                    .as_ref()
                    .zip(o.vehicle)
                    .map(|(w, v)| why_sentence(w, v, &names))
                    .filter(|s| !s.is_empty())
                    .or_else(|| item.map(|i| i.why.clone()).filter(|s| !s.is_empty()));
                let can_duplicate = o.state == OrderState::AwaitingDriver
                    && !o.duplicate_pending()
                    && o.waiting_since_ms.is_some_and(|w| {
                        now_ms.saturating_sub(w) >= self.silent_threshold_ms(urgency == dto::Urgency::Critical)
                    });
                dto::Order {
                    id: o.id,
                    version: o.version,
                    kind: o.kind,
                    need_id: o.need_id.clone(),
                    product: o.product,
                    qty: o.qty,
                    from_site: o.from_site,
                    to_site: o.to_site,
                    deadline_ms: o.deadline_ms,
                    urgency,
                    state: o.state,
                    vehicle_id: o.vehicle,
                    carrier_id: o.carrier,
                    offer_id: o.offer,
                    why,
                    eta_ms: item.and_then(|i| u64::try_from(i.eta_delivery_s).ok()).map(|s| s * 1000),
                    waiting_since_ms: o.waiting_since_ms,
                    can_duplicate,
                    duplicate_pending: o.duplicate_pending(),
                    history: o.history.clone(),
                }
            })
            .collect()
    }

    pub fn offers(&self) -> Vec<dto::Offer> {
        self.offers_with(None)
    }

    fn offers_with(&self, plan: Option<&Plan>) -> Vec<dto::Offer> {
        let core = self.core();
        let names = self.names();
        core.offers
            .values()
            .map(|o| {
                let order = core.orders.get(&o.order_id);
                let why = order
                    .and_then(|ord| ord.why.as_ref().map(|w| why_sentence(w, o.vehicle, &names)))
                    .filter(|s| !s.is_empty())
                    .or_else(|| {
                        plan.and_then(|p| p.items.iter().find(|i| i.order_key == crate::order_key(o.order_id)))
                            .map(|i| i.why.clone())
                    })
                    .unwrap_or_default();
                dto::Offer {
                    id: o.id,
                    order_id: o.order_id,
                    carrier_id: o.carrier,
                    vehicle_id: o.vehicle,
                    from_site: o.from_site,
                    issued_at_ms: o.issued_ms,
                    expires_at_ms: o.expires_ms,
                    state: o.state,
                    why,
                }
            })
            .collect()
    }

    pub fn carriers(&self) -> Vec<dto::Carrier> {
        self.scenario.carriers.iter().map(|c| dto::Carrier { id: c.id, name: c.name.clone() }).collect()
    }

    pub fn vehicles(&self, now_ms: u64) -> Vec<dto::Vehicle> {
        self.vehicles_with(now_ms, &BTreeMap::new())
    }

    fn vehicles_with(&self, now_ms: u64, route_lines: &BTreeMap<u32, Vec<(f64, f64)>>) -> Vec<dto::Vehicle> {
        let core = self.core();
        self.scenario
            .vehicles
            .iter()
            .map(|sv| {
                let rt = core.vehicles.get(&sv.id);
                let pos = rt.and_then(|r| r.pos.as_ref()).filter(|p| p.expires_ms.map_or(true, |e| now_ms < e)).map(|p| {
                    dto::VehiclePos { lat: p.lat, lon: p.lon, info: self.info(&p.meta) }
                });
                dto::Vehicle {
                    id: sv.id,
                    carrier_id: sv.carrier_id,
                    name: sv.name.clone(),
                    driver_name: sv.driver_name.clone(),
                    capacity: sv.capacity,
                    available: rt.map_or(true, |r| r.available),
                    pos,
                    last_contact_ms: rt.and_then(|r| r.last_contact_ms),
                    queue: rt.map(|r| r.queue.clone()).unwrap_or_default(),
                    pending: rt.map(|r| r.pending.clone()).unwrap_or_default(),
                    route: route_lines.get(&sv.id).cloned(),
                }
            })
            .collect()
    }

    /// Stany magazynów: `available = qty − reserved` (spec 04 §8).
    pub fn stock_rows(&self) -> Vec<dto::StockRow> {
        self.core()
            .stock
            .values()
            .map(|s| dto::StockRow {
                site_id: s.site,
                product: s.product,
                qty: s.qty,
                reserved: s.reserved,
                available: s.qty.saturating_sub(s.reserved),
                info: self.info(&s.meta),
            })
            .collect()
    }

    /// Wolna ilość produktu w magazynie (0, gdy brak wpisu).
    pub fn available(&self, site_id: u32, product: dto::Product) -> u32 {
        self.core().stock.get(&(site_id, product)).map_or(0, |s| s.qty.saturating_sub(s.reserved))
    }

    pub fn max_ids(&self) -> MaxIds {
        let c = self.core();
        MaxIds { order: c.max_order_id, offer: c.max_offer_id, proposal: c.max_proposal_id }
    }

    /// Pary `(zlecenie, pojazd)`, którym sztab powinien wysłać `Proposal{CANCEL}`: przegrani po
    /// zdublowaniu oraz kierowcy zlecenia anulowanego przez sztab. Bez tych, które CANCEL już dostały.
    pub fn cancel_proposals_due(&self) -> Vec<(u32, u32)> {
        self.core().cancel_due.clone()
    }

    pub fn pickups(&self) -> Vec<Pickup> {
        self.core().pickups.clone()
    }

    pub fn deliveries(&self) -> Vec<Delivery> {
        self.core().deliveries.clone()
    }

    /// Komunikaty sztabu do panelu: od najnowszego, najwyżej 20.
    fn announcement_items(&self) -> Vec<dto::AnnouncementItem> {
        let mut v: Vec<_> = self
            .raw
            .announcements
            .values()
            .filter(|a| self.raw.revoked.get(&a.author).map_or(true, |l| a.seq <= *l))
            .collect();
        v.sort_by(|a, b| (b.hlc, b.author, b.seq).cmp(&(a.hlc, a.author, a.seq)));
        v.into_iter()
            .take(20)
            .map(|a| dto::AnnouncementItem { text: a.p.text.clone(), alarm: a.p.alarm, info: self.info(&a.meta()) })
            .collect()
    }

    /// Komunikaty sztabu niewygasłe na `now_ms`: `(at_ms, tekst, alarm)`.
    pub fn announcements(&self, now_ms: u64) -> Vec<(u64, String, bool)> {
        self.raw
            .announcements
            .values()
            .filter(|a| !a.expired_at(now_ms))
            .map(|a| (a.at_ms(), a.p.text.clone(), a.p.alarm))
            .collect::<BTreeSet<_>>()
            .into_iter()
            .collect()
    }

    /// Wiadomości czatu niewygasłe na `now_ms`, porządek wg `hlc`: `(at_ms, autor, adresat, tekst)`.
    pub fn chat(&self, now_ms: u64) -> Vec<(u64, AuthorId, Vec<u8>, String)> {
        let mut v: Vec<_> = self
            .raw
            .chats
            .values()
            .filter(|c| !c.expired_at(now_ms))
            .map(|c| (c.hlc, c.author, c.seq, c.p.to.clone(), c.p.text.clone()))
            .collect();
        v.sort();
        v.into_iter().map(|(h, a, _, to, t)| (h >> 16, a, to, t)).collect()
    }

    /// Autor jest unieważniony dla danego `seq`.
    pub fn is_revoked(&self, author: &AuthorId, seq: u64) -> bool {
        self.raw.revoked.get(author).is_some_and(|l| seq > *l)
    }

    /// Rola i podmiot autora z nadania (`None` = brak nadania, czyli sztab albo nieznany).
    pub fn identity(&self, author: &AuthorId) -> Option<(Role, u32, String)> {
        self.core().idents.get(author).map(|i| (i.role, i.subject, i.name.clone()))
    }

    /// Zdanie z kodów `Why` (to samo składa telefon z lokalnych szablonów).
    pub fn why_text(&self, why: &pb::Why, vehicle_id: u32) -> String {
        why_sentence(why, vehicle_id, &self.names())
    }

    // ----------------------------------------------------------- utrudnienia

    fn obstruction_aggs(&self, now_ms: u64) -> Vec<ObsAgg> {
        let core = self.core();
        let live = |a: &AuthorId, s: u64| self.raw.revoked.get(a).map_or(true, |l| s <= *l);
        // ostatnia obserwacja każdego autora na odcinek (wg seq)
        let mut last: BTreeMap<(u32, AuthorId), &crate::world::Rec<pb::ObstructionObs>> = BTreeMap::new();
        for o in self.raw.obstructions.values().filter(|o| live(&o.author, o.seq)) {
            let e = last.entry((o.p.edge_id, o.author)).or_insert(o);
            if o.seq > e.seq {
                *e = o;
            }
        }
        let mut by_edge: BTreeMap<u32, Vec<&crate::world::Rec<pb::ObstructionObs>>> = BTreeMap::new();
        for ((edge, _), o) in last {
            if !o.expired_at(now_ms) {
                by_edge.entry(edge).or_default().push(o);
            }
        }
        let mut out = Vec::new();
        for (edge, obs) in by_edge {
            let t = |o: &crate::world::Rec<pb::ObstructionObs>| trust(core.idents.get(&o.author).map_or(Role::Hq, |i| i.role));
            let blocked: Vec<_> = obs.iter().filter(|o| !o.p.passable).collect();
            let Some(latest) = blocked.iter().max_by_key(|o| o.ord()) else { continue };
            let clear: Vec<_> = obs.iter().filter(|o| o.p.passable).collect();
            let p_block: f64 = 1.0 - blocked.iter().map(|o| 1.0 - t(o)).product::<f64>();
            let p_clear: f64 = clear.iter().map(|o| 1.0 - t(o)).product();
            let kind = match pb::ObstructionKind::try_from(latest.p.kind).unwrap_or(pb::ObstructionKind::Unspecified) {
                pb::ObstructionKind::Flooded => dto::ObstructionKind::Flooded,
                pb::ObstructionKind::BridgeOut => dto::ObstructionKind::BridgeOut,
                pb::ObstructionKind::Accident => dto::ObstructionKind::Accident,
                pb::ObstructionKind::Debris => dto::ObstructionKind::Debris,
                pb::ObstructionKind::Blocked | pb::ObstructionKind::Unspecified => dto::ObstructionKind::Blocked,
            };
            out.push(ObsAgg {
                edge_id: edge,
                credibility: p_block * p_clear,
                confirmations: u32::try_from(blocked.len()).unwrap_or(u32::MAX),
                denials: u32::try_from(clear.len()).unwrap_or(u32::MAX),
                expires_at_ms: obs.iter().filter_map(|o| o.expires_ms()).max().unwrap_or(u64::MAX),
                kind,
                lat: f64::from(latest.p.lat_e5) / 1e5,
                lon: f64::from(latest.p.lon_e5) / 1e5,
                meta: latest.meta(),
            });
        }
        out
    }

    /// Utrudnienia z wiarygodnością (spec 06 §4). `edge_lines` — geometria odcinków z grafu
    /// (domena nie zna grafu); brak odcinka w mapie daje linię z jednego punktu zgłoszenia.
    pub fn obstructions(&self, now_ms: u64, edge_lines: &BTreeMap<u32, Vec<(f64, f64)>>) -> Vec<dto::Obstruction> {
        self.obstruction_aggs(now_ms)
            .into_iter()
            // Odwołane przez sztab (wiarygodność 0) nie są już utrudnieniem: znikają z listy i mapy.
            .filter(|a| a.credibility > EPS)
            .map(|a| {
                let c = a.credibility;
                let level = if c >= 0.85 - EPS {
                    dto::ObstructionLevel::Confirmed
                } else if c >= 0.75 - EPS {
                    dto::ObstructionLevel::Probable
                } else {
                    dto::ObstructionLevel::Unconfirmed
                };
                dto::Obstruction {
                    edge_id: a.edge_id,
                    kind: a.kind,
                    lat: a.lat,
                    lon: a.lon,
                    line: edge_lines.get(&a.edge_id).cloned().unwrap_or_else(|| vec![(a.lat, a.lon)]),
                    credibility: c,
                    level,
                    confirmations: a.confirmations,
                    denials: a.denials,
                    expires_at_ms: a.expires_at_ms,
                    blocks_routing: c >= 0.5 - EPS,
                    info: self.info(&a.meta),
                }
            })
            .collect()
    }

    /// Odcinki blokujące routing (wiarygodność ≥ 0,5) na `now_ms`; rosnąco.
    pub fn blocked_edges(&self, now_ms: u64) -> std::collections::HashSet<u32> {
        self.obstruction_aggs(now_ms).into_iter().filter(|a| a.credibility >= 0.5 - EPS).map(|a| a.edge_id).collect()
    }

    // ----------------------------------------------------------- czas

    /// Zdarzenia czasowe: wygasłe oferty i brak kontaktu z kierowcą.
    ///
    /// `OfferExpired` jest zwracane przy każdym takcie, dopóki serwer nie zapisze
    /// `OfferAnswered{EXPIRED}` (po zapisie oferta przestaje być oczekująca). `DriverSilent`
    /// jest zwracane raz na zlecenie (nie ma zdarzenia, które by go „zamykało”).
    pub fn tick(&mut self, now_ms: u64) -> Vec<Due> {
        let mut due = Vec::new();
        let mut silent: Vec<u32> = Vec::new();
        let mut awaiting: BTreeSet<u32> = BTreeSet::new();
        {
            let core = self.core();
            for o in core.offers.values() {
                let order_open = core.orders.get(&o.order_id).is_some_and(|ord| ord.state == OrderState::Offered);
                if o.state == dto::OfferState::Pending && order_open && now_ms >= o.expires_ms {
                    due.push(Due::OfferExpired { offer_id: o.id });
                }
            }
            for ord in core.orders.values().filter(|o| o.state == OrderState::AwaitingDriver) {
                awaiting.insert(ord.id);
                let critical = Self::order_urgency(ord, now_ms) == dto::Urgency::Critical;
                if !ord.duplicate_pending()
                    && ord.waiting_since_ms.is_some_and(|w| now_ms.saturating_sub(w) >= self.silent_threshold_ms(critical))
                {
                    silent.push(ord.id);
                }
            }
        }
        self.silent_notified.retain(|id| awaiting.contains(id));
        for id in silent {
            if self.silent_notified.insert(id) {
                due.push(Due::DriverSilent { order_id: id });
            }
        }
        due
    }

    // ----------------------------------------------------------- migawka

    /// Pełny stan dla panelu (`forecasts` puste — wypełnia je `forecast::forecast`).
    pub fn snapshot(&self, now_ms: u64, plan: Option<&Plan>, extras: &SnapshotExtras) -> dto::State {
        dto::State {
            rev: extras.rev,
            now_ms,
            scenario: dto::ScenarioInfo { name: self.scenario.name.clone(), bbox: self.scenario.bbox },
            products: self
                .scenario
                .products
                .iter()
                .map(|p| dto::ProductInfo { product: p.key, label: p.label.clone(), unit_label: p.unit_label.clone() })
                .collect(),
            sites: self.sites(),
            needs: self.needs(now_ms),
            orders: self.orders_with(now_ms, plan),
            offers: self.offers_with(plan),
            carriers: self.carriers(),
            vehicles: self.vehicles_with(now_ms, &extras.route_lines),
            stock: self.stock_rows(),
            forecasts: Vec::new(),
            obstructions: self.obstructions(now_ms, &extras.edge_lines),
            plan: plan.map(|p| self.plan_draft(p, extras)),
            feed: extras.feed.clone(),
            devices: extras.devices.clone(),
            stats: extras.stats.clone(),
            enrollments: extras.enrollments.clone(),
            announcements: self.announcement_items(),
        }
    }
}

pub fn via_to_dto(v: sz_sync::Via) -> dto::Via {
    match v {
        sz_sync::Via::Local => dto::Via::Local,
        sz_sync::Via::Server => dto::Via::Server,
        sz_sync::Via::Nearby => dto::Via::Nearby,
        sz_sync::Via::Lan => dto::Via::Lan,
        sz_sync::Via::Sim => dto::Via::Sim,
        sz_sync::Via::Http => dto::Via::Http,
    }
}

