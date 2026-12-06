//! Stan pochodny: tożsamości, punkty, zlecenia (automat stanów), oferty, kolejki kierowców,
//! ewidencja magazynów i rezerwacje. Czysta funkcja kompletu zdarzeń (`Raw`) — bez czasu bieżącego.
//! Wszystko, co zależy od „teraz” (pilność, wygasanie, wiarygodność utrudnień), liczy `views`.

use std::collections::{BTreeMap, BTreeSet};

use sha2::{Digest, Sha256};
use sz_core::pb::{self, Role};
use sz_core::AuthorId;
use sz_sync::Via;

use crate::dto::{self, OfferState, OrderKind, OrderState, Product};
use crate::world::{Raw, Rec};
use crate::Scenario;

/// `AuthorId` = SHA-256(klucz publiczny)[0..8] (spec 03 §1).
pub fn author_of_pubkey(pubkey: &[u8]) -> AuthorId {
    let h = Sha256::digest(pubkey);
    let mut a = [0u8; 8];
    a.copy_from_slice(&h[..8]);
    a
}

pub fn prod_from_pb(p: i32) -> Option<Product> {
    match pb::Product::try_from(p).ok()? {
        pb::Product::Water => Some(Product::Water),
        pb::Product::Food => Some(Product::Food),
        pb::Product::Meds => Some(Product::Meds),
        pb::Product::Fuel => Some(Product::Fuel),
        pb::Product::Blankets => Some(Product::Blankets),
        pb::Product::Generator => Some(Product::Generator),
        pb::Product::Unspecified => None,
    }
}

pub fn prod_to_pb(p: Product) -> i32 {
    match p {
        Product::Water => pb::Product::Water,
        Product::Food => pb::Product::Food,
        Product::Meds => pb::Product::Meds,
        Product::Fuel => pb::Product::Fuel,
        Product::Blankets => pb::Product::Blankets,
        Product::Generator => pb::Product::Generator,
    }
    .into()
}

/// Numer produktu w proto (to samo, co `OrderIn.product`).
pub fn prod_u8(p: Product) -> u8 {
    u8::try_from(prod_to_pb(p)).unwrap_or(0)
}

#[derive(Debug, Clone)]
pub struct Ident {
    pub role: Role,
    pub subject: u32,
    pub name: String,
}

/// Skąd i kiedy pochodzi informacja (do `dto::Info`).
#[derive(Debug, Clone)]
pub struct Meta {
    pub at_ms: u64,
    pub author: AuthorId,
    pub via: Via,
}

impl<T> Rec<T> {
    pub fn meta(&self) -> Meta {
        Meta { at_ms: self.at_ms(), author: self.author, via: self.via }
    }
}

#[derive(Debug, Clone)]
pub struct StatusRt {
    pub avail: dto::Avail,
    pub lacking: Vec<Product>,
    pub note: Option<String>,
    pub free_places: Option<u32>,
    pub meta: Meta,
}

#[derive(Debug, Clone)]
pub struct SiteRt {
    pub id: u32,
    pub kind: dto::SiteKind,
    pub name: String,
    pub lat: f64,
    pub lon: f64,
    pub contact: Option<String>,
    pub status: Option<StatusRt>,
}

#[derive(Debug, Clone)]
pub struct NeedRt {
    pub id: String,
    pub site_id: u32,
    pub product: Product,
    pub qty: u32,
    pub lasts_min: u32,
    pub life_threat: bool,
    pub rate_per_h: u32,
    pub depletes_at_ms: u64,
    pub note: Option<String>,
    pub meta: Meta,
    pub bytes: u32,
    pub state: dto::NeedState,
    pub order_id: Option<u32>,
}

#[derive(Debug, Clone)]
pub struct HolderRt {
    pub vehicle: u32,
    /// Pozycja z `Proposal.position` przyjętej propozycji.
    pub position: u32,
    pub accepted_at_ms: u64,
}

#[derive(Debug, Clone)]
pub struct PendingRt {
    pub vehicle: u32,
    pub position: u32,
    pub proposed_at_ms: u64,
}

#[derive(Debug, Clone)]
pub struct OrderRt {
    pub id: u32,
    pub version: u32,
    pub kind: OrderKind,
    pub product: Product,
    pub qty: u32,
    pub need_id: Option<String>,
    pub from_site: Option<u32>,
    pub to_site: u32,
    pub deadline_ms: u64,
    pub critical: bool,
    pub state: OrderState,
    pub vehicle: Option<u32>,
    pub carrier: Option<u32>,
    pub offer: Option<u32>,
    /// Zwycięzca pierwszy.
    pub holders: Vec<HolderRt>,
    pub pending: Vec<PendingRt>,
    pub waiting_since_ms: Option<u64>,
    pub banned_carriers: Vec<u32>,
    pub expired_carriers: Vec<u32>,
    pub banned_vehicles: Vec<u32>,
    pub why: Option<pb::Why>,
    pub stage: u8,
    pub cancel_requested: bool,
    pub delivered_at_ms: Option<u64>,
    pub meta: Meta,
    pub history: Vec<dto::HistoryItem>,
}

impl OrderRt {
    pub fn live_vehicles(&self) -> BTreeSet<u32> {
        self.holders.iter().map(|h| h.vehicle).chain(self.pending.iter().map(|p| p.vehicle)).collect()
    }
    pub fn duplicate_pending(&self) -> bool {
        self.live_vehicles().len() > 1
    }
    /// Zlecenie rezerwuje towar w magazynie (spec 04 §8).
    pub fn reserves(&self) -> bool {
        matches!(self.state, OrderState::Offered | OrderState::AwaitingDriver | OrderState::Confirmed)
    }
    /// Zlecenie w toku (wchodzi do problemu planisty).
    pub fn in_flight(&self) -> bool {
        matches!(
            self.state,
            OrderState::Unassigned | OrderState::Offered | OrderState::AwaitingDriver | OrderState::Confirmed | OrderState::PickedUp
        )
    }
    pub fn terminal(&self) -> bool {
        matches!(self.state, OrderState::Delivered | OrderState::Closed | OrderState::Cancelled)
    }
}

#[derive(Debug, Clone)]
pub struct OfferRt {
    pub id: u32,
    pub order_id: u32,
    pub carrier: u32,
    pub vehicle: u32,
    pub from_site: u32,
    pub timeout_s: u32,
    pub issued_ms: u64,
    pub expires_ms: u64,
    pub state: OfferState,
    pub answered_ms: Option<u64>,
    pub ord: (u64, AuthorId, u64),
}

#[derive(Debug, Clone)]
pub struct PosRt {
    pub lat: f64,
    pub lon: f64,
    pub meta: Meta,
    pub expires_ms: Option<u64>,
}

#[derive(Debug, Clone)]
pub struct VehRt {
    pub available: bool,
    pub pos: Option<PosRt>,
    pub last_contact_ms: Option<u64>,
    pub queue: Vec<u32>,
    pub pending: Vec<u32>,
}

#[derive(Debug, Clone)]
pub struct StockRt {
    pub site: u32,
    pub product: Product,
    pub qty: u32,
    pub reserved: u32,
    pub meta: Meta,
}

/// Odbiór towaru z magazynu (do prognozy zużycia).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Pickup {
    pub order_id: u32,
    pub site_id: u32,
    pub product: Product,
    pub qty: u32,
    pub at_ms: u64,
}

/// Potwierdzenie dostawy przez placówkę.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Delivery {
    pub order_id: u32,
    pub site_id: u32,
    pub product: Product,
    pub qty_received: u32,
    pub lasts_min: u32,
    pub at_ms: u64,
}

#[derive(Debug, Default)]
pub struct Core {
    pub idents: BTreeMap<AuthorId, Ident>,
    pub sites: BTreeMap<u32, SiteRt>,
    pub needs: Vec<NeedRt>,
    pub orders: BTreeMap<u32, OrderRt>,
    pub offers: BTreeMap<u32, OfferRt>,
    pub vehicles: BTreeMap<u32, VehRt>,
    pub stock: BTreeMap<(u32, Product), StockRt>,
    pub pickups: Vec<Pickup>,
    pub deliveries: Vec<Delivery>,
    pub max_order_id: u32,
    pub max_offer_id: u32,
    pub max_proposal_id: u32,
    /// `(zlecenie, pojazd)`, którym sztab powinien wysłać `Proposal{CANCEL}`.
    pub cancel_due: Vec<(u32, u32)>,
    pub announcements: Vec<(u64, AuthorId, u64, String, bool)>,
}

/// Nazwy do tekstów (historia, uzasadnienia).
pub struct Names<'a> {
    pub scn: &'a Scenario,
    pub sites: &'a BTreeMap<u32, SiteRt>,
}

impl Names<'_> {
    pub fn site(&self, id: u32) -> String {
        self.sites.get(&id).map(|s| s.name.clone()).unwrap_or_else(|| format!("punkt {id}"))
    }
    pub fn vehicle(&self, id: u32) -> String {
        self.scn.vehicles.iter().find(|v| v.id == id).map(|v| v.name.clone()).unwrap_or_else(|| format!("pojazd {id}"))
    }
    pub fn carrier(&self, id: u32) -> String {
        self.scn.carriers.iter().find(|c| c.id == id).map(|c| c.name.clone()).unwrap_or_else(|| format!("przewoźnik {id}"))
    }
    pub fn product(&self, p: Product) -> String {
        self.scn.products.iter().find(|x| x.key == p).map(|x| x.label.clone()).unwrap_or_else(|| format!("{p:?}"))
    }
}

struct Ans {
    prop_id: u32,
    kind: pb::ProposalKind,
    accept: bool,
    vehicle: u32,
    position: u32,
    ord: (u64, AuthorId, u64),
    at_ms: u64,
}

fn ceil_div_ms(ms: i64) -> i64 {
    -((-ms).div_euclid(60_000))
}

/// Pilność potrzeby/zlecenia na chwilę `now_ms` (termin bezwzględny w ms).
pub fn urgency_at(deadline_ms: u64, now_ms: u64, life_threat: bool) -> dto::Urgency {
    let left = i64::try_from(deadline_ms).unwrap_or(i64::MAX) - i64::try_from(now_ms).unwrap_or(i64::MAX);
    crate::urgency(ceil_div_ms(left), life_threat)
}

pub fn build(raw: &Raw, scn: &Scenario) -> Core {
    let live = |a: &AuthorId, s: u64| raw.revoked.get(a).map_or(true, |l| s <= *l);
    let mut core = Core::default();

    // --- tożsamości z nadań (rola tylko z KeyGrant); autor bez nadania to sztab (klucz-korzeń)
    let mut grants: Vec<&Rec<pb::KeyGrant>> = raw.grants.values().filter(|g| live(&g.author, g.seq)).collect();
    // przy ponownym nadaniu tego samego klucza obowiązuje nadanie o najniższym seq sztabu (jak sz_core::Trust::apply);
    // sortujemy malejąco, by najniższe wstawiło się ostatnie
    grants.sort_by_key(|g| std::cmp::Reverse((g.seq, g.ord())));
    for g in grants {
        let role = Role::try_from(g.p.role).unwrap_or(Role::Unspecified);
        core.idents.insert(
            author_of_pubkey(&g.p.pubkey),
            Ident { role, subject: g.p.subject_id, name: g.p.name.clone() },
        );
    }
    let role_of = |a: &AuthorId| core.idents.get(a).map_or(Role::Hq, |i| i.role);
    let subject_of = |a: &AuthorId| core.idents.get(a).map_or(0, |i| i.subject);

    // --- punkty
    let mut sites: BTreeMap<u32, SiteRt> = BTreeMap::new();
    {
        let mut best: BTreeMap<u32, &Rec<pb::SiteUpsert>> = BTreeMap::new();
        for r in raw.site_upserts.values().filter(|r| live(&r.author, r.seq)) {
            if site_kind(r.p.kind).is_none() {
                continue;
            }
            let e = best.entry(r.p.site_id).or_insert(r);
            if r.ord() > e.ord() {
                *e = r;
            }
        }
        for (id, r) in best {
            sites.insert(
                id,
                SiteRt {
                    id,
                    kind: site_kind(r.p.kind).unwrap_or(dto::SiteKind::AidPoint),
                    name: r.p.name.clone(),
                    lat: f64::from(r.p.lat_e5) / 1e5,
                    lon: f64::from(r.p.lon_e5) / 1e5,
                    contact: (!r.p.contact.is_empty()).then(|| r.p.contact.clone()),
                    status: None,
                },
            );
        }
        let mut st: BTreeMap<u32, &Rec<pb::SiteStatusSet>> = BTreeMap::new();
        for r in raw.statuses.values().filter(|r| live(&r.author, r.seq)) {
            if avail_from_pb(r.p.avail).is_none() || !sites.contains_key(&r.p.site_id) {
                continue;
            }
            let e = st.entry(r.p.site_id).or_insert(r);
            if r.ord() > e.ord() {
                *e = r;
            }
        }
        for (id, r) in st {
            if let (Some(site), Some(avail)) = (sites.get_mut(&id), avail_from_pb(r.p.avail)) {
                site.status = Some(StatusRt {
                    avail,
                    lacking: r.p.lacking.iter().filter_map(|p| prod_from_pb(*p)).collect(),
                    note: (!r.p.note.is_empty()).then(|| r.p.note.clone()),
                    free_places: r.p.free_places,
                    meta: r.meta(),
                });
            }
        }
    }
    let names = Names { scn, sites: &sites };

    // --- propozycje i odpowiedzi kierowców
    let mut props: BTreeMap<u32, &Rec<pb::Proposal>> = BTreeMap::new();
    for p in raw.proposals.values().filter(|p| live(&p.author, p.seq)) {
        if pb::ProposalKind::try_from(p.p.kind).map_or(true, |k| k == pb::ProposalKind::Unspecified) {
            continue;
        }
        let e = props.entry(p.p.proposal_id).or_insert(p);
        if p.key() < e.key() {
            *e = p;
        }
    }
    let mut props_by_order: BTreeMap<u32, Vec<&Rec<pb::Proposal>>> = BTreeMap::new();
    for p in props.values() {
        props_by_order.entry(p.p.order_id).or_default().push(p);
    }
    let mut ans_by_order: BTreeMap<u32, Vec<Ans>> = BTreeMap::new();
    for a in raw.answers.values().filter(|a| live(&a.author, a.seq)) {
        let Some(p) = props.get(&a.p.proposal_id) else { continue };
        // Odpowiedź od autora, którego pojazd ≠ pojazd z propozycji, nie zmienia stanu.
        if role_of(&a.author) != Role::Driver || subject_of(&a.author) != p.p.vehicle_id {
            continue;
        }
        ans_by_order.entry(p.p.order_id).or_default().push(Ans {
            prop_id: p.p.proposal_id,
            kind: pb::ProposalKind::try_from(p.p.kind).unwrap_or(pb::ProposalKind::Unspecified),
            accept: a.p.accept,
            vehicle: p.p.vehicle_id,
            position: p.p.position,
            ord: a.ord(),
            at_ms: a.at_ms(),
        });
    }

    // --- oferty
    let mut offers: BTreeMap<u32, OfferRt> = BTreeMap::new();
    {
        let mut issued: BTreeMap<u32, &Rec<pb::OfferIssued>> = BTreeMap::new();
        for o in raw.offers.values().filter(|o| live(&o.author, o.seq)) {
            let e = issued.entry(o.p.offer_id).or_insert(o);
            if o.key() < e.key() {
                *e = o;
            }
        }
        for (id, o) in &issued {
            offers.insert(
                *id,
                OfferRt {
                    id: *id,
                    order_id: o.p.order_id,
                    carrier: o.p.carrier_id,
                    vehicle: o.p.vehicle_id,
                    from_site: o.p.from_site,
                    timeout_s: o.p.timeout_s,
                    issued_ms: o.at_ms(),
                    expires_ms: o.at_ms() + u64::from(o.p.timeout_s) * 1000,
                    state: OfferState::Pending,
                    answered_ms: None,
                    ord: o.ord(),
                },
            );
        }
        // pierwsza (najniższe hlc) ważna odpowiedź wygrywa
        let mut best: BTreeMap<u32, (&Rec<pb::OfferAnswered>, OfferState)> = BTreeMap::new();
        for a in raw.offer_answers.values().filter(|a| live(&a.author, a.seq)) {
            let Some(o) = offers.get(&a.p.offer_id) else { continue };
            let role = role_of(&a.author);
            let state = match pb::OfferAnswer::try_from(a.p.answer) {
                Ok(pb::OfferAnswer::Accept) if role == Role::Dispatcher && subject_of(&a.author) == o.carrier => OfferState::Accepted,
                Ok(pb::OfferAnswer::Reject) if role == Role::Dispatcher && subject_of(&a.author) == o.carrier => OfferState::Rejected,
                Ok(pb::OfferAnswer::Expired)
                    if !matches!(role, Role::Dispatcher | Role::Driver | Role::Facility | Role::Warehouse) =>
                {
                    OfferState::Expired
                }
                _ => continue,
            };
            let e = best.entry(a.p.offer_id).or_insert((a, state));
            if a.ord() < e.0.ord() {
                *e = (a, state);
            }
        }
        for (id, (a, state)) in best {
            if let Some(o) = offers.get_mut(&id) {
                o.state = state;
                o.answered_ms = Some(a.at_ms());
            }
        }
    }
    let mut offers_by_order: BTreeMap<u32, Vec<&OfferRt>> = BTreeMap::new();
    for o in offers.values() {
        offers_by_order.entry(o.order_id).or_default().push(o);
    }

    // --- postęp i potwierdzenia
    let mut progress_by_order: BTreeMap<u32, Vec<&Rec<pb::OrderProgress>>> = BTreeMap::new();
    for p in raw.progress.values().filter(|p| live(&p.author, p.seq)) {
        progress_by_order.entry(p.p.order_id).or_default().push(p);
    }
    let mut confirms_by_order: BTreeMap<u32, Vec<&Rec<pb::DeliveryConfirmed>>> = BTreeMap::new();
    for c in raw.confirms.values().filter(|c| live(&c.author, c.seq)) {
        confirms_by_order.entry(c.p.order_id).or_default().push(c);
    }

    // --- zlecenia
    let mut sets_by_order: BTreeMap<u32, Vec<&Rec<pb::OrderSet>>> = BTreeMap::new();
    for s in raw.orders.values().filter(|s| live(&s.author, s.seq)) {
        sets_by_order.entry(s.p.order_id).or_default().push(s);
    }
    // (kierowca, zlecenie) -> do wyznaczenia kolejek
    let mut pickups: Vec<Pickup> = Vec::new();
    let mut deliveries: Vec<Delivery> = Vec::new();
    // zdarzenia postępu przypisane do zleceń (do zapasów): (zlecenie, hlc pierwszego odbioru, hlc pierwszego dostarczenia, meta)
    let mut stage_marks: BTreeMap<u32, (Option<(u64, Meta)>, Option<(u64, Meta)>)> = BTreeMap::new();
    let mut orders: BTreeMap<u32, OrderRt> = BTreeMap::new();
    let mut cancel_due: Vec<(u32, u32)> = Vec::new();

    for (oid, sets) in &sets_by_order {
        let Some(latest) = sets.iter().max_by_key(|r| (r.p.version, r.ord())) else { continue };
        let Some(product) = prod_from_pb(latest.p.product) else { continue };
        let cancel_requested = latest.p.status == pb::OrderStatus::Cancelled as i32;
        let to_site = latest.p.to_site;
        let kind = if sites.get(&to_site).is_some_and(|s| s.kind == dto::SiteKind::Warehouse) {
            OrderKind::Transfer
        } else {
            OrderKind::Delivery
        };
        let from_site = (latest.p.from_site != 0).then_some(latest.p.from_site);
        let need_id = (latest.p.need_author.len() == 8 && latest.p.need_seq > 0)
            .then(|| format!("{}-{}", hex::encode(&latest.p.need_author), latest.p.need_seq));
        let empty_p: Vec<&Rec<pb::Proposal>> = Vec::new();
        let empty_a: Vec<Ans> = Vec::new();
        let ord_props = props_by_order.get(oid).unwrap_or(&empty_p);
        let ord_ans = ans_by_order.get(oid).unwrap_or(&empty_a);
        let vehs: BTreeSet<u32> = ord_props.iter().map(|p| p.p.vehicle_id).collect();

        let mut holders: Vec<(HolderRt, (u64, AuthorId, u64))> = Vec::new();
        let mut pending: Vec<(PendingRt, (u64, AuthorId, u64))> = Vec::new();
        let mut banned_vehicles: Vec<u32> = Vec::new();
        let mut ever_acc: BTreeSet<u32> = BTreeSet::new();
        let mut cancel_sent: BTreeSet<u32> = BTreeSet::new();
        // przyjęte odpowiedzi kierowcy (porządek, rodzaj): do ustalenia, czy w chwili zdarzenia
        // postępu zlecenie było jeszcze w jego kolejce
        let mut accepted_by_vehicle: BTreeMap<u32, Vec<((u64, AuthorId, u64), pb::ProposalKind)>> = BTreeMap::new();
        for &v in &vehs {
            let adds: Vec<&&Rec<pb::Proposal>> =
                ord_props.iter().filter(|p| p.p.vehicle_id == v && p.p.kind == pb::ProposalKind::Add as i32).collect();
            let cancels: Vec<&&Rec<pb::Proposal>> =
                ord_props.iter().filter(|p| p.p.vehicle_id == v && p.p.kind == pb::ProposalKind::Cancel as i32).collect();
            let ans: Vec<&Ans> = ord_ans.iter().filter(|a| a.vehicle == v).collect();
            let latest_acc = ans.iter().filter(|a| a.accept).max_by_key(|a| a.ord);
            accepted_by_vehicle.insert(v, ans.iter().filter(|a| a.accept).map(|a| (a.ord, a.kind)).collect());
            let first_add = ans.iter().filter(|a| a.accept && a.kind == pb::ProposalKind::Add).min_by_key(|a| a.ord);
            if ans.iter().any(|a| !a.accept && a.kind == pb::ProposalKind::Add) {
                banned_vehicles.push(v);
            }
            if let Some(f) = first_add {
                ever_acc.insert(v);
                if latest_acc.is_some_and(|a| a.kind == pb::ProposalKind::Add) {
                    holders.push((HolderRt { vehicle: v, position: f.position, accepted_at_ms: f.at_ms }, f.ord));
                }
            }
            let last_add_ord = adds.iter().map(|p| p.ord()).max();
            if let (Some(l), true) = (last_add_ord, cancels.iter().any(|c| Some(c.ord()) > last_add_ord)) {
                let _ = l;
                cancel_sent.insert(v);
            }
            let holding = holders.iter().any(|(h, _)| h.vehicle == v);
            if !holding {
                if let Some(p) = adds
                    .iter()
                    .filter(|p| !ans.iter().any(|a| a.prop_id == p.p.proposal_id) && !cancels.iter().any(|c| c.ord() > p.ord()))
                    .max_by_key(|p| p.ord())
                {
                    pending.push((PendingRt { vehicle: v, position: p.p.position, proposed_at_ms: p.at_ms() }, p.ord()));
                }
            }
        }
        holders.sort_by_key(|(_, o)| *o);
        pending.sort_by_key(|(_, o)| *o);
        let holders: Vec<HolderRt> = holders.into_iter().map(|(h, _)| h).collect();
        let pending: Vec<PendingRt> = pending.into_iter().map(|(p, _)| p).collect();

        // oferty tego zlecenia
        let order_offers: Vec<&OfferRt> = offers_by_order.get(oid).cloned().unwrap_or_default();
        let cur_offer = order_offers.iter().max_by_key(|o| (o.ord, o.id)).copied();
        let mut banned_carriers: Vec<u32> = order_offers
            .iter()
            .filter(|o| matches!(o.state, OfferState::Rejected | OfferState::Expired))
            .map(|o| o.carrier)
            .collect();
        banned_carriers.sort_unstable();
        banned_carriers.dedup();
        // wygasła, a nie odrzucona: ostatnia oferta tego przewoźnika dla zlecenia ma stan Expired
        let expired_carriers: Vec<u32> = banned_carriers
            .iter()
            .copied()
            .filter(|&c| {
                order_offers
                    .iter()
                    .filter(|o| o.carrier == c)
                    .max_by_key(|o| (o.ord, o.id))
                    .is_some_and(|o| o.state == OfferState::Expired)
            })
            .collect();
        banned_vehicles.sort_unstable();

        // postęp: tylko od kierowcy, który kiedykolwiek przyjął to zlecenie (kolejka autora)
        let mut stage = 0u8;
        let mut pickup_mark: Option<(u64, Meta)> = None;
        let mut deliver_mark: Option<(u64, Meta)> = None;
        let mut progress_vehicle: Option<(u64, u32)> = None;
        let mut hist: Vec<(u64, AuthorId, u64, String)> = Vec::new();
        for p in progress_by_order.get(oid).map(Vec::as_slice).unwrap_or(&[]) {
            if role_of(&p.author) != Role::Driver || !ever_acc.contains(&subject_of(&p.author)) {
                continue;
            }
            let veh = subject_of(&p.author);
            // po przyjętym CANCEL pozycji nie ma w kolejce kierowcy (03 §2): późny postęp ignorujemy,
            // chyba że kierowca przyjął zlecenie ponownie (ostatnia przyjęta odpowiedź przed zdarzeniem to ADD)
            let p_ord = (p.hlc, p.author, p.seq);
            let left_queue = accepted_by_vehicle
                .get(&veh)
                .and_then(|v| v.iter().filter(|(o, _)| *o < p_ord).max_by_key(|(o, _)| *o))
                .is_some_and(|(_, k)| *k == pb::ProposalKind::Cancel);
            if left_queue {
                continue;
            }
            let stage_v = pb::Stage::try_from(p.p.stage).unwrap_or(pb::Stage::Unspecified);
            let rank = match stage_v {
                pb::Stage::PickedUp => 1u8,
                pb::Stage::Delivered => 2,
                _ => 0,
            };
            let text = match stage_v {
                pb::Stage::PickedUp => Some(format!("Odebrano towar ({})", names.vehicle(veh))),
                pb::Stage::Delivered => Some(format!("Dostarczono ({})", names.vehicle(veh))),
                pb::Stage::Failed => Some(format!("Kierowca {} zgłosił niepowodzenie dostawy", names.vehicle(veh))),
                pb::Stage::Unspecified => None,
            };
            if let Some(t) = text {
                hist.push((p.at_ms(), p.author, p.seq, t));
            }
            if rank == 0 {
                continue;
            }
            stage = stage.max(rank);
            if progress_vehicle.map_or(true, |(h, _)| p.hlc < h) {
                progress_vehicle = Some((p.hlc, veh));
            }
            if pickup_mark.as_ref().map_or(true, |(h, _)| p.hlc < *h) {
                pickup_mark = Some((p.hlc, p.meta()));
            }
            if rank == 2 && deliver_mark.as_ref().map_or(true, |(h, _)| p.hlc < *h) {
                deliver_mark = Some((p.hlc, p.meta()));
            }
        }
        // potwierdzenie przez placówkę docelową
        let confirm = confirms_by_order
            .get(oid)
            .map(Vec::as_slice)
            .unwrap_or(&[])
            .iter()
            .filter(|c| role_of(&c.author) == Role::Facility && subject_of(&c.author) == to_site)
            .min_by_key(|c| c.ord())
            .copied();
        if let Some(c) = confirm {
            stage = stage.max(2);
            hist.push((
                c.at_ms(),
                c.author,
                c.seq,
                format!("Placówka potwierdziła odbiór: {} j.ł. ({})", c.p.qty_received, names.site(to_site)),
            ));
            deliveries.push(Delivery {
                order_id: *oid,
                site_id: to_site,
                product,
                qty_received: c.p.qty_received,
                lasts_min: c.p.lasts_min,
                at_ms: c.at_ms(),
            });
            if deliver_mark.is_none() {
                deliver_mark = Some((c.hlc, c.meta()));
                if pickup_mark.is_none() {
                    pickup_mark = Some((c.hlc, c.meta()));
                }
            }
        }

        let rejected_vehicle = |v: u32| banned_vehicles.contains(&v);
        let state = if confirm.is_some() {
            OrderState::Closed
        } else if stage >= 2 {
            if kind == OrderKind::Transfer {
                OrderState::Closed
            } else {
                OrderState::Delivered
            }
        } else if stage == 1 {
            OrderState::PickedUp
        } else if cancel_requested && holders.is_empty() {
            OrderState::Cancelled
        } else if !holders.is_empty() {
            OrderState::Confirmed
        } else if !pending.is_empty() {
            OrderState::AwaitingDriver
        } else {
            match cur_offer.map(|o| (o.state, o.vehicle)) {
                None => OrderState::Unassigned,
                Some((OfferState::Pending, _)) => OrderState::Offered,
                Some((OfferState::Accepted, v)) => {
                    if rejected_vehicle(v) {
                        OrderState::Unassigned
                    } else {
                        OrderState::AwaitingDriver
                    }
                }
                Some(_) => OrderState::Unassigned,
            }
        };

        let vehicle = holders
            .first()
            .map(|h| h.vehicle)
            .or_else(|| (stage > 0).then_some(progress_vehicle.map(|(_, v)| v)).flatten())
            .or_else(|| pending.first().map(|p| p.vehicle))
            .or_else(|| {
                matches!(state, OrderState::Offered | OrderState::AwaitingDriver).then(|| cur_offer.map(|o| o.vehicle)).flatten()
            });
        let carrier = vehicle
            .and_then(|v| scn.vehicles.iter().find(|x| x.id == v).map(|x| x.carrier_id))
            .or_else(|| cur_offer.map(|o| o.carrier));
        let offer = (!matches!(state, OrderState::Unassigned | OrderState::Cancelled)).then(|| cur_offer.map(|o| o.id)).flatten();
        let waiting_since_ms = (state == OrderState::AwaitingDriver)
            .then(|| {
                pending
                    .iter()
                    .map(|p| p.proposed_at_ms)
                    .min()
                    .or_else(|| cur_offer.and_then(|o| o.answered_ms.or(Some(o.issued_ms))))
            })
            .flatten();
        let why = ord_props
            .iter()
            .filter(|p| p.p.kind == pb::ProposalKind::Add as i32)
            .max_by_key(|p| p.ord())
            .and_then(|p| p.p.why.clone());

        // historia po polsku
        let lbl = |q: u32| format!("{} ×{}", names.product(product), q);
        let from_name = from_site.map(|s| names.site(s)).unwrap_or_else(|| "magazyn do wyboru".into());
        for s in sets.iter() {
            let t = if s.p.status == pb::OrderStatus::Cancelled as i32 {
                format!("Sztab anulował zlecenie (wersja {})", s.p.version)
            } else if s.p.version <= 1 {
                format!("Utworzono zlecenie: {} z {} do {}", lbl(s.p.qty), if s.p.from_site != 0 { names.site(s.p.from_site) } else { from_name.clone() }, names.site(s.p.to_site))
            } else {
                format!("Zmiana zlecenia (wersja {}): magazyn {}", s.p.version, if s.p.from_site != 0 { names.site(s.p.from_site) } else { "do wyboru".into() })
            };
            hist.push((s.at_ms(), s.author, s.seq, t));
        }
        for o in &order_offers {
            hist.push((o.issued_ms, [0; 8], u64::from(o.id), format!("Oferta dla {} ({}), odbiór: {}", names.carrier(o.carrier), names.vehicle(o.vehicle), names.site(o.from_site))));
            if let (Some(at), st) = (o.answered_ms, o.state) {
                let t = match st {
                    OfferState::Accepted => format!("{} zaakceptował ofertę", names.carrier(o.carrier)),
                    OfferState::Rejected => format!("{} odmówił", names.carrier(o.carrier)),
                    OfferState::Expired => format!("Brak odpowiedzi od {} — oferta wygasła", names.carrier(o.carrier)),
                    OfferState::Pending => continue,
                };
                hist.push((at, [0xff; 8], u64::from(o.id), t));
            }
        }
        for p in ord_props.iter() {
            let t = if p.p.kind == pb::ProposalKind::Cancel as i32 {
                format!("Sztab prosi o anulowanie ({})", names.vehicle(p.p.vehicle_id))
            } else {
                format!("Propozycja dla kierowcy {}", names.vehicle(p.p.vehicle_id))
            };
            hist.push((p.at_ms(), p.author, p.seq, t));
        }
        for a in ord_ans.iter() {
            let t = match (a.kind, a.accept) {
                (pb::ProposalKind::Add, true) => format!("Kierowca {} przyjął zlecenie", names.vehicle(a.vehicle)),
                (pb::ProposalKind::Add, false) => format!("Kierowca {} odrzucił zlecenie", names.vehicle(a.vehicle)),
                (_, true) => format!("Kierowca {} przyjął anulowanie zlecenia", names.vehicle(a.vehicle)),
                (_, false) => format!("Kierowca {} zachował zlecenie mimo prośby o anulowanie", names.vehicle(a.vehicle)),
            };
            hist.push((a.at_ms, [0xfe; 8], u64::from(a.prop_id), t));
        }
        hist.sort();
        let history = hist.into_iter().map(|(at_ms, _, _, text)| dto::HistoryItem { at_ms, text }).collect();

        // do kogo sztab powinien wysłać CANCEL: przegrani po zdublowaniu i (przy anulowaniu) wszyscy
        let mut targets: BTreeSet<u32> = BTreeSet::new();
        if let Some(w) = holders.first() {
            targets.extend(holders.iter().skip(1).map(|h| h.vehicle));
            targets.extend(pending.iter().map(|p| p.vehicle));
            let _ = w;
        }
        if cancel_requested && stage == 0 {
            targets.extend(holders.iter().map(|h| h.vehicle));
            targets.extend(pending.iter().map(|p| p.vehicle));
        }
        for v in targets {
            if !cancel_sent.contains(&v) {
                cancel_due.push((*oid, v));
            }
        }

        if let Some((h, m)) = &pickup_mark {
            if let Some(site) = from_site {
                pickups.push(Pickup { order_id: *oid, site_id: site, product, qty: latest.p.qty, at_ms: h >> 16 });
            }
            let _ = m;
        }
        stage_marks.insert(*oid, (pickup_mark, deliver_mark));

        orders.insert(
            *oid,
            OrderRt {
                id: *oid,
                version: latest.p.version,
                kind,
                product,
                qty: latest.p.qty,
                need_id,
                from_site,
                to_site,
                deadline_ms: latest.p.deadline_s.saturating_mul(1000),
                critical: latest.p.critical,
                state,
                vehicle,
                carrier,
                offer,
                holders,
                pending,
                waiting_since_ms,
                banned_carriers,
                expired_carriers,
                banned_vehicles,
                why,
                stage,
                cancel_requested,
                delivered_at_ms: stage_marks.get(oid).and_then(|(_, d)| d.as_ref()).map(|(h, _)| h >> 16),
                meta: latest.meta(),
                history,
            },
        );
    }

    // --- potrzeby
    let mut needs: Vec<NeedRt> = Vec::new();
    {
        let superseded: BTreeSet<(AuthorId, u64)> = raw
            .needs
            .values()
            .filter(|n| live(&n.author, n.seq) && n.p.supersedes_seq != 0)
            .map(|n| (n.author, n.p.supersedes_seq))
            .collect();
        for n in raw.needs.values().filter(|n| live(&n.author, n.seq)) {
            let Some(product) = prod_from_pb(n.p.product) else { continue };
            let id = format!("{}-{}", hex::encode(n.author), n.seq);
            let linked: Vec<&OrderRt> = orders.values().filter(|o| o.need_id.as_deref() == Some(id.as_str())).collect();
            let (state, order_id) = if superseded.contains(&(n.author, n.seq)) {
                (dto::NeedState::Superseded, None)
            } else if let Some(o) = linked.iter().find(|o| o.state == OrderState::Closed) {
                (dto::NeedState::Delivered, Some(o.id))
            } else if let Some(o) = linked.iter().find(|o| o.state != OrderState::Cancelled) {
                (dto::NeedState::Ordered, Some(o.id))
            } else {
                (dto::NeedState::Open, None)
            };
            needs.push(NeedRt {
                id,
                site_id: n.p.site_id,
                product,
                qty: n.p.qty,
                lasts_min: n.p.lasts_min,
                life_threat: n.p.life_threat,
                rate_per_h: n.p.rate_per_h,
                depletes_at_ms: n.at_ms() + u64::from(n.p.lasts_min) * 60_000,
                note: (!n.p.note.is_empty()).then(|| n.p.note.clone()),
                meta: n.meta(),
                bytes: n.bytes,
                state,
                order_id,
            });
        }
    }

    // --- ewidencja magazynów (spec 04 §8)
    let mut stock: BTreeMap<(u32, Product), (u32, u64, Meta)> = BTreeMap::new();
    {
        // dla (magazyn, produkt): ostatni StockSet — per autor najwyższy seq, potem najwyższe hlc
        let mut per_author: BTreeMap<(u32, Product, AuthorId), &Rec<pb::StockSet>> = BTreeMap::new();
        for s in raw.stock_sets.values().filter(|s| live(&s.author, s.seq)) {
            let Some(p) = prod_from_pb(s.p.product) else { continue };
            let e = per_author.entry((s.p.site_id, p, s.author)).or_insert(s);
            if s.seq > e.seq {
                *e = s;
            }
        }
        let mut best: BTreeMap<(u32, Product), &Rec<pb::StockSet>> = BTreeMap::new();
        for ((site, p, _), s) in per_author {
            let e = best.entry((site, p)).or_insert(s);
            if s.ord() > e.ord() {
                *e = s;
            }
        }
        for (k, s) in best {
            stock.insert(k, (s.p.qty, s.hlc, s.meta()));
        }
    }
    // wydania i przyjęcia po wpisie `StockSet`
    let mut deltas: Vec<((u32, Product), i64, u64, Meta)> = Vec::new();
    for (oid, o) in &orders {
        let Some((pick, deliver)) = stage_marks.get(oid) else { continue };
        if let (Some((h, m)), Some(site)) = (pick, o.from_site) {
            deltas.push(((site, o.product), -i64::from(o.qty), *h, m.clone()));
        }
        if let (Some((h, m)), OrderKind::Transfer) = (deliver, o.kind) {
            deltas.push(((o.to_site, o.product), i64::from(o.qty), *h, m.clone()));
        }
    }
    let mut stock_final: BTreeMap<(u32, Product), (i64, Meta)> = BTreeMap::new();
    for (k, (qty, _, meta)) in &stock {
        stock_final.insert(*k, (i64::from(*qty), meta.clone()));
    }
    // kolejność niezależna od permutacji: deltas powstały z iteracji po posortowanej mapie zleceń
    for (k, d, h, m) in deltas {
        let base_hlc = stock.get(&k).map(|(_, bh, _)| *bh);
        if base_hlc.is_some_and(|b| h <= b) {
            continue; // wpis StockSet jest nowszy niż to zdarzenie — już je obejmuje
        }
        match stock_final.get_mut(&k) {
            Some((q, _)) => *q = (*q + d).max(0),
            None if d > 0 => {
                stock_final.insert(k, (d, m));
            }
            None => {}
        }
    }
    let mut reserved: BTreeMap<(u32, Product), u32> = BTreeMap::new();
    for o in orders.values().filter(|o| o.reserves()) {
        if let Some(site) = o.from_site {
            let e = reserved.entry((site, o.product)).or_default();
            *e = e.saturating_add(o.qty); // nasycenie: skrajne ilości nie mogą przepełnić sumy
        }
    }
    for ((site, product), (qty, meta)) in stock_final {
        let r = reserved.get(&(site, product)).copied().unwrap_or(0);
        core.stock.insert(
            (site, product),
            StockRt { site, product, qty: u32::try_from(qty.max(0)).unwrap_or(u32::MAX), reserved: r, meta },
        );
    }

    // --- pojazdy
    let mut avail_by_veh: BTreeMap<u32, BTreeMap<AuthorId, &Rec<pb::VehicleAvailability>>> = BTreeMap::new();
    for a in raw.vehicle_avail.values().filter(|a| live(&a.author, a.seq)) {
        let Some(sv) = scn.vehicles.iter().find(|v| v.id == a.p.vehicle_id) else { continue };
        if role_of(&a.author) != Role::Dispatcher || subject_of(&a.author) != sv.carrier_id {
            continue;
        }
        let e = avail_by_veh.entry(a.p.vehicle_id).or_default().entry(a.author).or_insert(a);
        if a.seq > e.seq {
            *e = a;
        }
    }
    for sv in &scn.vehicles {
        let available = avail_by_veh
            .get(&sv.id)
            .and_then(|m| m.values().max_by_key(|r| r.ord()))
            .map_or(true, |r| r.p.available);
        let pos = raw
            .beacons
            .iter()
            .filter(|((v, _), r)| *v == sv.id && live(&r.author, r.seq))
            .map(|(_, r)| r)
            .max_by_key(|r| r.ord())
            .map(|r| PosRt {
                lat: f64::from(r.p.lat_e5) / 1e5,
                lon: f64::from(r.p.lon_e5) / 1e5,
                meta: r.meta(),
                expires_ms: r.expires_ms(),
            });
        let last_contact_ms = core
            .idents
            .iter()
            .filter(|(_, i)| i.role == Role::Driver && i.subject == sv.id)
            .filter_map(|(a, _)| raw.last_event_ms.get(a).copied())
            .max();
        let mut queue: Vec<(u32, u64, u32)> = Vec::new();
        let mut pending: Vec<(u64, u32)> = Vec::new();
        for o in orders.values().filter(|o| !o.terminal()) {
            if let Some(h) = o.holders.iter().find(|h| h.vehicle == sv.id) {
                queue.push((h.position, h.accepted_at_ms, o.id));
            }
            if let Some(p) = o.pending.iter().find(|p| p.vehicle == sv.id) {
                pending.push((p.proposed_at_ms, o.id));
            }
        }
        queue.sort_unstable();
        pending.sort_unstable();
        core.vehicles.insert(
            sv.id,
            VehRt {
                available,
                pos,
                last_contact_ms,
                queue: queue.into_iter().map(|(_, _, o)| o).collect(),
                pending: pending.into_iter().map(|(_, o)| o).collect(),
            },
        );
    }

    // --- komunikaty
    for a in raw.announcements.values().filter(|a| live(&a.author, a.seq)) {
        core.announcements.push((a.at_ms(), a.author, a.seq, a.p.text.clone(), a.p.alarm));
    }
    core.announcements.sort();

    needs.sort_by(|a, b| a.id.cmp(&b.id));
    pickups.sort_by_key(|p| (p.at_ms, p.order_id));
    deliveries.sort_by_key(|d| (d.at_ms, d.order_id));
    cancel_due.sort_unstable();
    core.max_order_id = raw.orders.values().map(|o| o.p.order_id).max().unwrap_or(0);
    core.max_offer_id = raw.offers.values().map(|o| o.p.offer_id).max().unwrap_or(0);
    core.max_proposal_id = raw.proposals.values().map(|o| o.p.proposal_id).max().unwrap_or(0);
    core.sites = sites;
    core.needs = needs;
    core.orders = orders;
    core.offers = offers;
    core.pickups = pickups;
    core.deliveries = deliveries;
    core.cancel_due = cancel_due;
    core
}

pub fn site_kind(k: i32) -> Option<dto::SiteKind> {
    match pb::SiteKind::try_from(k).ok()? {
        pb::SiteKind::Hospital => Some(dto::SiteKind::Hospital),
        pb::SiteKind::AidPoint => Some(dto::SiteKind::AidPoint),
        pb::SiteKind::Shelter => Some(dto::SiteKind::Shelter),
        pb::SiteKind::WaterPoint => Some(dto::SiteKind::WaterPoint),
        pb::SiteKind::WarehouseSite => Some(dto::SiteKind::Warehouse),
        pb::SiteKind::Unspecified => None,
    }
}

pub fn avail_from_pb(a: i32) -> Option<dto::Avail> {
    match pb::Availability::try_from(a).ok()? {
        pb::Availability::Open => Some(dto::Avail::Open),
        pb::Availability::Limited => Some(dto::Avail::Limited),
        pb::Availability::Full => Some(dto::Avail::Full),
        pb::Availability::Closed => Some(dto::Avail::Closed),
        pb::Availability::Unspecified => None,
    }
}
