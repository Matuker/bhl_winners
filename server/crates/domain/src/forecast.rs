//! Prognoza wyczerpania (spec 04 §9) — własność paczki R5.
//!
//! Logika to czyste funkcje na jawnych strukturach wejściowych (`FacilityInput`,
//! `WarehouseInput`), niezależne od `World`. Funkcja `forecast(w, plan, now_ms)`
//! zostaje stubem: zepnie ją paczka serwera (R7), budując wejścia ze stanu świata.
//!
//! Konwencje:
//! - `series`: 12 punktów co godzinę, `(czas w ms od epoki, wartość)`, pierwszy punkt = teraz.
//!   Magazyn: dostępna ilość; placówka: godziny do wyczerpania (>= 0).
//! - progi alertów (spec 04 §9 podaje je dla magazynu; placówce stosujemy te same):
//!   `warn` < 12 h, `critical` < 3 h albo już wyczerpane.

use sz_planner::Plan;

use crate::dto::{Alert, Forecast, ForecastSubject, Id, Product};
use crate::World;

const HOUR_MS: u64 = 3_600_000;
const MIN_MS: u64 = 60_000;
const SERIES_POINTS: usize = 12;
const WARN_H: f64 = 12.0;
const CRIT_H: f64 = 3.0;

/// Dostawa do placówki.
#[derive(Debug, Clone, PartialEq)]
pub struct Delivery {
    pub at_ms: u64,
    pub qty: f64,
    /// `DeliveryConfirmed.lasts_min` — wartość podana przez placówkę nadpisuje prognozę.
    pub lasts_min_override: Option<u32>,
}

/// Wejście prognozy placówki.
#[derive(Debug, Clone, PartialEq)]
pub struct FacilityInput {
    pub site_id: Id,
    pub product: Product,
    pub reported_at_ms: u64,
    /// Na ile minut starcza zapasu wg ostatniego zgłoszenia.
    pub lasts_min: u32,
    /// Znane tempo zużycia (j.ł. na godzinę); `None` lub <= 0 = nieznane.
    pub rate_per_h: Option<f64>,
    pub deliveries: Vec<Delivery>,
}

/// Magazyn alternatywny z tym produktem.
#[derive(Debug, Clone, PartialEq)]
pub struct Alternative {
    pub site_id: Id,
    pub name: String,
    pub available: f64,
    /// Czas przejazdu w sekundach; `u32::MAX` = brak przejazdu.
    pub travel_s: u32,
}

/// Wejście prognozy magazynu.
#[derive(Debug, Clone, PartialEq)]
pub struct WarehouseInput {
    pub site_id: Id,
    /// Nazwa magazynu do podpowiedzi (np. „W2”).
    pub name: String,
    pub product: Product,
    pub qty: f64,
    pub reserved: f64,
    /// Suma odbiorów z ostatnich 60 minut (j.ł.).
    pub pickups_last_60min: f64,
    /// Planowane odbiory z bieżącego planu, jeszcze niezarezerwowane: (eta_ms, ilość).
    pub planned_pickups: Vec<(u64, f64)>,
    /// Planowane odbiory już zarezerwowane (zamrożone pozycje planu): (eta_ms, ilość). Ich ilość
    /// siedzi w `reserved`, więc nie obniża „dostępne”, ale wchodzi do tempa.
    pub reserved_pickups: Vec<(u64, f64)>,
    /// Otwarte potrzeby na ten produkt (j.ł.).
    pub open_demand: f64,
    pub alternatives: Vec<Alternative>,
}

/// Klej prognozy: buduje wejścia z `World` i bieżącego planu. Czasy przejazdu między
/// magazynami (do podpowiedzi „najbliższy zapas”) to oszacowanie z odległości w linii prostej
/// (30 km/h, współczynnik krętości 1,4); serwer, który zna graf, woła `forecast_with_travel`
/// z czasami z grafu.
pub fn forecast(w: &World, plan: Option<&Plan>, now_ms: u64) -> Vec<Forecast> {
    let straight = |a: u32, b: u32| -> u32 {
        match (w.site(a), w.site(b)) {
            (Some(x), Some(y)) => {
                let dy = (x.lat - y.lat) * 111_320.0;
                let dx = (x.lon - y.lon) * 111_320.0 * x.lat.to_radians().cos();
                ((dx * dx + dy * dy).sqrt() * 1.4 / (30_000.0 / 3600.0)).round() as u32
            }
            _ => u32::MAX,
        }
    };
    forecast_with_travel(w, plan, now_ms, &straight)
}

/// To samo co `forecast`, z podanym czasem przejazdu `(z_magazynu, do_magazynu)` w sekundach
/// (`u32::MAX` = brak przejazdu).
///
/// Planowane odbiory z planu dzielą się wg `frozen`: zamrożone (już zarezerwowane, odjęte od
/// „dostępne”) trafiają do `reserved_pickups`, reszta do `planned_pickups`. Odbiory z ETA
/// w przeszłości pomija `forecast_warehouse`.
pub fn forecast_with_travel(w: &World, plan: Option<&Plan>, now_ms: u64, travel: &dyn Fn(u32, u32) -> u32) -> Vec<Forecast> {
    use crate::dto::OrderState;
    let facilities: Vec<FacilityInput> = w
        .facility_facts()
        .into_iter()
        .map(|f| {
            let mut deliveries: Vec<Delivery> = f
                .deliveries
                .iter()
                .map(|&(at, q)| Delivery { at_ms: at, qty: f64::from(q), lasts_min_override: None })
                .collect();
            if let Some((at, m)) = f.confirmed_lasts_min {
                match deliveries.iter_mut().find(|d| d.at_ms == at) {
                    Some(d) => d.lasts_min_override = Some(m),
                    None => deliveries.push(Delivery { at_ms: at, qty: 0.0, lasts_min_override: Some(m) }),
                }
            }
            FacilityInput {
                site_id: f.site_id,
                product: f.product,
                reported_at_ms: f.reported_at_ms,
                lasts_min: f.lasts_min,
                rate_per_h: (f.rate_per_h > 0).then(|| f64::from(f.rate_per_h)),
                deliveries,
            }
        })
        .collect();

    // planowane odbiory: (magazyn, produkt) -> [(eta_ms, ilość, zarezerwowane)]
    let mut planned: std::collections::BTreeMap<(u32, Product), Vec<(u64, f64, bool)>> = Default::default();
    if let Some(p) = plan {
        for i in &p.items {
            let Some(key) = crate::parse_key(&i.order_key) else { continue };
            let (product, qty) = match key {
                crate::ItemKey::Order(id) => match w.order(id) {
                    Some(o)
                        if matches!(
                            o.state,
                            OrderState::Unassigned | OrderState::Offered | OrderState::AwaitingDriver | OrderState::Confirmed
                        ) =>
                    {
                        (o.product, o.qty)
                    }
                    _ => continue,
                },
                crate::ItemKey::Need(id) => match w.needs_iter().find(|n| n.id == id) {
                    Some(n) => (n.product, n.qty),
                    None => continue,
                },
            };
            let eta_ms = u64::try_from(i.eta_pickup_s).unwrap_or(0) * 1000;
            planned.entry((i.source_site, product)).or_default().push((eta_ms, f64::from(qty), i.frozen));
        }
    }

    let facts = w.warehouse_facts(now_ms);
    let warehouses: Vec<WarehouseInput> = facts
        .iter()
        .map(|m| {
            let mine = planned.get(&(m.site_id, m.product)).cloned().unwrap_or_default();
            WarehouseInput {
                site_id: m.site_id,
                name: w.site(m.site_id).map(|s| s.name.clone()).unwrap_or_default(),
                product: m.product,
                qty: f64::from(m.qty),
                reserved: f64::from(m.reserved),
                pickups_last_60min: f64::from(m.picked_last_60min),
                planned_pickups: mine.iter().filter(|(_, _, r)| !*r).map(|(e, q, _)| (*e, *q)).collect(),
                reserved_pickups: mine.iter().filter(|(_, _, r)| *r).map(|(e, q, _)| (*e, *q)).collect(),
                open_demand: f64::from(m.open_needs_qty),
                alternatives: facts
                    .iter()
                    .filter(|a| a.product == m.product && a.site_id != m.site_id && a.available > 0)
                    .map(|a| Alternative {
                        site_id: a.site_id,
                        name: w.site(a.site_id).map(|s| s.name.clone()).unwrap_or_default(),
                        available: f64::from(a.available),
                        travel_s: travel(a.site_id, m.site_id),
                    })
                    .collect(),
            }
        })
        .collect();

    forecast_inputs(&facilities, &warehouses, now_ms)
}

/// Prognozy dla zestawu wejść: najpierw placówki, potem magazyny (kolejność wejścia).
pub fn forecast_inputs(facilities: &[FacilityInput], warehouses: &[WarehouseInput], now_ms: u64) -> Vec<Forecast> {
    facilities
        .iter()
        .map(|f| forecast_facility(f, now_ms))
        .chain(warehouses.iter().map(|m| forecast_warehouse(m, now_ms)))
        .collect()
}

fn alert_for_hours(hours_left: f64) -> Alert {
    if hours_left < CRIT_H {
        Alert::Critical
    } else if hours_left < WARN_H {
        Alert::Warn
    } else {
        Alert::None
    }
}

/// Termin wyczerpania placówki: zgłoszenie + `lasts_min`; dostawa `qty` przy znanym tempie
/// wydłuża o `qty / rate`; `lasts_min_override` nadpisuje. Dostawy sprzed zgłoszenia są
/// już ujęte w zgłoszeniu i pomijane. Dostawa bez tempa i bez nadpisania zamyka potrzebę
/// (`depletes_at_ms = None`).
pub fn forecast_facility(f: &FacilityInput, now_ms: u64) -> Forecast {
    let rate = f.rate_per_h.filter(|r| *r > 0.0);
    let mut depletes: Option<u64> = Some(f.reported_at_ms + f.lasts_min as u64 * MIN_MS);
    let mut deliveries: Vec<&Delivery> = f.deliveries.iter().filter(|d| d.at_ms >= f.reported_at_ms).collect();
    deliveries.sort_by_key(|d| d.at_ms);
    for d in deliveries {
        if let Some(m) = d.lasts_min_override {
            depletes = Some(d.at_ms + m as u64 * MIN_MS);
        } else if let Some(r) = rate {
            let prev = depletes.unwrap_or(d.at_ms);
            let add_ms = (d.qty / r * HOUR_MS as f64).round() as u64;
            depletes = Some(prev.max(d.at_ms) + add_ms);
        } else {
            depletes = None;
        }
    }
    let alert = match depletes {
        None => Alert::None,
        Some(t) => alert_for_hours((t as f64 - now_ms as f64) / HOUR_MS as f64),
    };
    // Bez terminu wyczerpania (potrzeba zamknięta dostawą) nie ma „godzin do wyczerpania”:
    // seria jest pusta, a nie same zera (zero oznaczałoby „wyczerpane”).
    let series = match depletes {
        None => Vec::new(),
        Some(d) => (0..SERIES_POINTS as u64)
            .map(|i| {
                let t = now_ms + i * HOUR_MS;
                (t as f64, ((d as f64 - t as f64) / HOUR_MS as f64).max(0.0))
            })
            .collect(),
    };
    Forecast {
        subject: ForecastSubject::Facility,
        site_id: f.site_id,
        product: f.product,
        depletes_at_ms: depletes,
        rate_per_h: rate.unwrap_or(0.0),
        series,
        alert,
        hint: None,
    }
}

/// Prognoza magazynu: tempo = odbiory z ostatnich 60 min + planowane w najbliższych 60 min;
/// czas do zera = dostępne / tempo; alert wg progów albo gdy potrzeby przekraczają dostępne.
///
/// Odbiory z ETA w przeszłości są pomijane (już ujęte w stanie i w odbiorach z ostatnich 60 min).
/// „Dostępne” ma odjęte rezerwacje, więc krzywa nie odejmuje ich drugi raz: obniżają ją tylko
/// przyszłe odbiory niezarezerwowane (`planned_pickups`), a `reserved_pickups` nie. Do tempa
/// wchodzą oba rodzaje odbiorów z najbliższych 60 min (spec 04 §9: także rezerwacje).
pub fn forecast_warehouse(m: &WarehouseInput, now_ms: u64) -> Forecast {
    let available = (m.qty - m.reserved).max(0.0);
    let future = |v: &[(u64, f64)]| -> Vec<(u64, f64)> { v.iter().copied().filter(|(eta, _)| *eta >= now_ms).collect() };
    let future_free = future(&m.planned_pickups);
    let future_reserved = future(&m.reserved_pickups);
    let planned_1h: f64 = future_free
        .iter()
        .chain(&future_reserved)
        .filter(|(eta, _)| *eta <= now_ms + HOUR_MS)
        .map(|(_, q)| *q)
        .sum();
    let rate = m.pickups_last_60min.max(0.0) + planned_1h;
    let hours_left = if rate > 0.0 { Some(available / rate) } else { None };
    let depletes = hours_left.map(|h| now_ms + (h * HOUR_MS as f64).round() as u64);
    let demand_exceeds = m.open_demand > available;
    let alert = if demand_exceeds {
        Alert::Critical
    } else {
        hours_left.map_or(Alert::None, alert_for_hours)
    };

    // Krzywa: spadki w planowanych czasach odbioru, dalej linia wg tempa od ostatniego odbioru.
    let last_eta = future_free.iter().chain(&future_reserved).map(|(e, _)| *e).max().unwrap_or(0).max(now_ms);
    let series = (0..SERIES_POINTS as u64)
        .map(|i| {
            let t = now_ms + i * HOUR_MS;
            let planned: f64 = future_free.iter().filter(|(e, _)| *e <= t).map(|(_, q)| *q).sum();
            let decline = rate * (t.saturating_sub(last_eta)) as f64 / HOUR_MS as f64;
            (t as f64, (available - planned - decline).max(0.0))
        })
        .collect();

    let hint = if alert == Alert::None { None } else { Some(warehouse_hint(m, available, hours_left)) };
    Forecast {
        subject: ForecastSubject::Warehouse,
        site_id: m.site_id,
        product: m.product,
        depletes_at_ms: depletes,
        rate_per_h: rate,
        series,
        alert,
        hint,
    }
}

fn product_pl(p: Product) -> (&'static str, bool) {
    // (nazwa, liczba mnoga)
    match p {
        Product::Water => ("woda", false),
        Product::Food => ("żywność", false),
        Product::Meds => ("leki", true),
        Product::Fuel => ("paliwo", false),
        Product::Blankets => ("koce", true),
        Product::Generator => ("agregaty", true),
    }
}

fn warehouse_hint(m: &WarehouseInput, available: f64, hours_left: Option<f64>) -> String {
    let (name, plural) = product_pl(m.product);
    let verb = if plural { "skończą się" } else { "skończy się" };
    let head = match hours_left {
        Some(h) if h * 60.0 < 90.0 => {
            format!("{}: {} {} za ok. {} min przy obecnym tempie.", m.name, name, verb, (h * 60.0).round() as u32)
        }
        Some(h) => format!("{}: {} {} za ok. {} h przy obecnym tempie.", m.name, name, verb, h.round() as u32),
        None => format!(
            "{}: zapotrzebowanie ({}) przekracza dostępne ({}).",
            m.name,
            m.open_demand.round() as i64,
            available.round() as i64
        ),
    };
    let alt = m
        .alternatives
        .iter()
        .filter(|a| a.site_id != m.site_id && a.available > 0.0 && a.travel_s != u32::MAX)
        .min_by_key(|a| (a.travel_s, a.site_id));
    let tail = match alt {
        Some(a) => format!(" Najbliższy zapas: {} ({} min)", a.name, a.travel_s.div_ceil(60)),
        None => " Brak innego magazynu z tym produktem.".to_string(),
    };
    format!("{head}{tail}")
}

#[cfg(test)]
mod tests {
    use super::*;

    const NOW: u64 = 1_000_000_000;

    fn wh(qty: f64, reserved: f64, last60: f64) -> WarehouseInput {
        WarehouseInput {
            site_id: 2,
            name: "W2".into(),
            product: Product::Water,
            qty,
            reserved,
            pickups_last_60min: last60,
            planned_pickups: vec![],
            reserved_pickups: vec![],
            open_demand: 0.0,
            alternatives: vec![
                Alternative { site_id: 7, name: "W7".into(), available: 50.0, travel_s: 1500 },
                Alternative { site_id: 5, name: "W5".into(), available: 20.0, travel_s: 840 },
                Alternative { site_id: 9, name: "W9".into(), available: 0.0, travel_s: 60 },
                Alternative { site_id: 8, name: "W8".into(), available: 99.0, travel_s: u32::MAX },
            ],
        }
    }

    #[test]
    fn magazyn_stale_tempo_liniowy_czas_do_zera() {
        let f = forecast_warehouse(&wh(100.0, 10.0, 10.0), NOW); // 90 / 10 = 9 h
        assert_eq!(f.depletes_at_ms, Some(NOW + 9 * HOUR_MS));
        assert_eq!(f.rate_per_h, 10.0);
        assert_eq!(f.alert, Alert::Warn);
        assert_eq!(f.series.len(), 12);
        assert_eq!(f.series[0], (NOW as f64, 90.0));
        assert_eq!(f.series[3].1, 60.0);
        assert_eq!(f.series[9].1, 0.0);
        assert_eq!(
            f.hint.as_deref(),
            Some("W2: woda skończy się za ok. 9 h przy obecnym tempie. Najbliższy zapas: W5 (14 min)")
        );
    }

    #[test]
    fn magazyn_progi_alertow() {
        assert_eq!(forecast_warehouse(&wh(130.0, 0.0, 10.0), NOW).alert, Alert::None); // 13 h
        assert_eq!(forecast_warehouse(&wh(110.0, 0.0, 10.0), NOW).alert, Alert::Warn); // 11 h
        assert_eq!(forecast_warehouse(&wh(25.0, 0.0, 10.0), NOW).alert, Alert::Critical); // 2,5 h
        let mut m = wh(500.0, 0.0, 1.0);
        m.open_demand = 600.0;
        assert_eq!(forecast_warehouse(&m, NOW).alert, Alert::Critical);
        let f = forecast_warehouse(&wh(100.0, 0.0, 0.0), NOW);
        assert_eq!((f.depletes_at_ms, f.alert, f.hint), (None, Alert::None, None));
    }

    #[test]
    fn magazyn_planowane_odbiory_w_krzywej_i_tempie() {
        let mut m = wh(100.0, 0.0, 0.0);
        m.planned_pickups = vec![(NOW + 2 * HOUR_MS, 30.0), (NOW + 30 * MIN_MS, 10.0)];
        let f = forecast_warehouse(&m, NOW);
        assert_eq!(f.rate_per_h, 10.0); // tylko odbiór w ciągu 60 min
        assert_eq!(f.series[0].1, 100.0);
        assert_eq!(f.series[1].1, 90.0);
        assert_eq!(f.series[2].1, 60.0);
        assert_eq!(f.series[3].1, 50.0); // dalej linia 10/h od ostatniego odbioru
    }

    #[test]
    fn placowka_termin_dostawa_i_nadpisanie() {
        let mut p = FacilityInput {
            site_id: 4,
            product: Product::Water,
            reported_at_ms: NOW,
            lasts_min: 120,
            rate_per_h: Some(10.0),
            deliveries: vec![],
        };
        let f = forecast_facility(&p, NOW);
        assert_eq!(f.depletes_at_ms, Some(NOW + 2 * HOUR_MS));
        assert_eq!(f.alert, Alert::Critical);
        assert_eq!(f.subject, ForecastSubject::Facility);
        // dostawa 50 przy 10/h wydłuża o 5 h
        p.deliveries = vec![Delivery { at_ms: NOW + HOUR_MS, qty: 50.0, lasts_min_override: None }];
        let f = forecast_facility(&p, NOW);
        assert_eq!(f.depletes_at_ms, Some(NOW + 7 * HOUR_MS));
        assert_eq!(f.alert, Alert::Warn);
        // nadpisanie wartością placówki
        p.deliveries[0].lasts_min_override = Some(1200);
        let f = forecast_facility(&p, NOW);
        assert_eq!(f.depletes_at_ms, Some(NOW + HOUR_MS + 20 * HOUR_MS));
        assert_eq!(f.alert, Alert::None);
        // bez tempa potrzeba się zamyka
        p.deliveries[0].lasts_min_override = None;
        p.rate_per_h = None;
        assert_eq!(forecast_facility(&p, NOW).depletes_at_ms, None);
    }

    #[test]
    fn placowka_dostawa_po_wyczerpaniu_liczy_od_dostawy() {
        let p = FacilityInput {
            site_id: 4,
            product: Product::Food,
            reported_at_ms: NOW,
            lasts_min: 60,
            rate_per_h: Some(20.0),
            deliveries: vec![Delivery { at_ms: NOW + 3 * HOUR_MS, qty: 40.0, lasts_min_override: None }],
        };
        assert_eq!(forecast_facility(&p, NOW).depletes_at_ms, Some(NOW + 5 * HOUR_MS));
    }
}
