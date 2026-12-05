//! Tanie odczyty dla serwera i dane wejściowe prognozy (bez budowania pełnej migawki).

use crate::derive::{NeedRt, OfferRt, OrderRt, SiteRt, VehRt};
use crate::dto::{self, NeedState};
use crate::World;

/// Surowe liczby dla prognozy magazynu (spec 04 §9).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct WarehouseFacts {
    pub site_id: u32,
    pub product: dto::Product,
    pub qty: u32,
    pub reserved: u32,
    pub available: u32,
    /// Suma `qty` odbiorów z tego magazynu w ciągu ostatnich 60 min.
    pub picked_last_60min: u32,
    /// Odbiory z ostatnich 60 min: `(czas_ms, qty)`.
    pub pickups_last_60min: Vec<(u64, u32)>,
    /// Suma `qty` otwartych potrzeb (bez zlecenia) na ten produkt w całym systemie.
    pub open_needs_qty: u32,
}

/// Surowe liczby dla prognozy placówki.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct FacilityFacts {
    pub need_id: String,
    pub site_id: u32,
    pub product: dto::Product,
    pub state: NeedState,
    pub reported_at_ms: u64,
    pub lasts_min: u32,
    pub rate_per_h: u32,
    /// Dostawy do tej potrzeby: `(czas_ms, qty)` — z potwierdzeń albo z „dostarczono”.
    pub deliveries: Vec<(u64, u32)>,
    /// Ostatnie `lasts_min` podane w potwierdzeniu dostawy: `(czas_ms, lasts_min)`; 0 = nie podano.
    pub confirmed_lasts_min: Option<(u64, u32)>,
}

impl World {
    pub fn order(&self, id: u32) -> Option<&OrderRt> {
        self.core().orders.get(&id)
    }
    pub fn offer(&self, id: u32) -> Option<&OfferRt> {
        self.core().offers.get(&id)
    }
    pub fn vehicle(&self, id: u32) -> Option<&VehRt> {
        self.core().vehicles.get(&id)
    }
    pub fn site(&self, id: u32) -> Option<&SiteRt> {
        self.core().sites.get(&id)
    }
    pub fn orders_iter(&self) -> impl Iterator<Item = &OrderRt> {
        self.core().orders.values()
    }
    pub fn needs_iter(&self) -> impl Iterator<Item = &NeedRt> {
        self.core().needs.iter()
    }
    pub fn offers_iter(&self) -> impl Iterator<Item = &OfferRt> {
        self.core().offers.values()
    }

    /// `(stan, zarezerwowane, dostępne)`; `(0, 0, 0)` bez wpisu.
    pub fn stock_available(&self, site_id: u32, product: dto::Product) -> (u32, u32, u32) {
        self.core()
            .stock
            .get(&(site_id, product))
            .map_or((0, 0, 0), |s| (s.qty, s.reserved, s.qty.saturating_sub(s.reserved)))
    }

    /// Dane do prognozy magazynów: po jednym wpisie na wiersz ewidencji.
    pub fn warehouse_facts(&self, now_ms: u64) -> Vec<WarehouseFacts> {
        let core = self.core();
        core.stock
            .values()
            .map(|s| {
                let picks: Vec<(u64, u32)> = core
                    .pickups
                    .iter()
                    .filter(|p| p.site_id == s.site && p.product == s.product && p.at_ms <= now_ms && now_ms - p.at_ms <= 3_600_000)
                    .map(|p| (p.at_ms, p.qty))
                    .collect();
                WarehouseFacts {
                    site_id: s.site,
                    product: s.product,
                    qty: s.qty,
                    reserved: s.reserved,
                    available: s.qty.saturating_sub(s.reserved),
                    picked_last_60min: picks.iter().fold(0u32, |a, p| a.saturating_add(p.1)),
                    pickups_last_60min: picks,
                    open_needs_qty: core
                        .needs
                        .iter()
                        .filter(|n| n.state == NeedState::Open && n.product == s.product)
                        .fold(0u32, |a, n| a.saturating_add(n.qty)),
                }
            })
            .collect()
    }

    /// Dane do prognozy placówek: po jednym wpisie na niezastąpioną potrzebę.
    pub fn facility_facts(&self) -> Vec<FacilityFacts> {
        let core = self.core();
        core.needs
            .iter()
            .filter(|n| n.state != NeedState::Superseded)
            .map(|n| {
                let mut deliveries = Vec::new();
                let mut confirmed = None;
                for o in core.orders.values().filter(|o| o.need_id.as_deref() == Some(n.id.as_str())) {
                    let confs: Vec<_> = core.deliveries.iter().filter(|d| d.order_id == o.id).collect();
                    for d in &confs {
                        deliveries.push((d.at_ms, d.qty_received));
                        if d.lasts_min > 0 && confirmed.map_or(true, |(t, _)| d.at_ms >= t) {
                            confirmed = Some((d.at_ms, d.lasts_min));
                        }
                    }
                    if confs.is_empty() {
                        if let Some(at) = o.delivered_at_ms {
                            deliveries.push((at, o.qty));
                        }
                    }
                }
                deliveries.sort_unstable();
                FacilityFacts {
                    need_id: n.id.clone(),
                    site_id: n.site_id,
                    product: n.product,
                    state: n.state,
                    reported_at_ms: n.meta.at_ms,
                    lasts_min: n.lasts_min,
                    rate_per_h: n.rate_per_h,
                    deliveries,
                    confirmed_lasts_min: confirmed,
                }
            })
            .collect()
    }
}
