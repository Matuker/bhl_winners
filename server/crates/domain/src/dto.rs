//! Struktury JSON dla panelu — kopia kształtów z `web/src/api/types.ts`
//! (spec 05 §4). Nazwy pól snake_case jak w TS, enumy jako napisy snake_case,
//! pola opcjonalne pomijane przy serializacji, gdy brak wartości.
//! Zmiany tylko przez orkiestratora, razem z `types.ts`.

use serde::{Deserialize, Serialize};

pub type Id = u32;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, PartialOrd, Ord, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Product {
    Water,
    Food,
    Meds,
    Fuel,
    Blankets,
    Generator,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Urgency {
    Critical,
    High,
    Normal,
    Low,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Via {
    Local,
    Server,
    Nearby,
    Lan,
    Sim,
    Http,
}

/// Wiek i źródło — obowiązkowe przy każdej informacji pokazywanej użytkownikowi.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Info {
    pub at_ms: u64,
    pub author: String,
    pub author_label: String,
    pub via: Via,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub via_label: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct ScenarioInfo {
    pub name: String,
    pub bbox: [f64; 4],
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct ProductInfo {
    pub product: Product,
    pub label: String,
    pub unit_label: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct State {
    pub rev: u64,
    pub now_ms: u64,
    pub scenario: ScenarioInfo,
    pub products: Vec<ProductInfo>,
    pub sites: Vec<Site>,
    pub needs: Vec<Need>,
    pub orders: Vec<Order>,
    pub offers: Vec<Offer>,
    pub carriers: Vec<Carrier>,
    pub vehicles: Vec<Vehicle>,
    pub stock: Vec<StockRow>,
    pub forecasts: Vec<Forecast>,
    pub obstructions: Vec<Obstruction>,
    /// Zawsze obecne w JSON (`null`, gdy brak planu).
    pub plan: Option<PlanDraft>,
    pub feed: Vec<FeedItem>,
    pub devices: Vec<DeviceInfo>,
    pub stats: Stats,
    pub enrollments: Vec<Enrollment>,
    /// Komunikaty sztabu od najnowszego (najwyżej 20).
    pub announcements: Vec<AnnouncementItem>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct AnnouncementItem {
    pub text: String,
    pub alarm: bool,
    pub info: Info,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Enrollment {
    pub code: String,
    pub label: String,
    pub author: String,
    pub requested_at_ms: u64,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum SiteKind {
    Hospital,
    AidPoint,
    Shelter,
    WaterPoint,
    Warehouse,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Avail {
    Open,
    Limited,
    Full,
    Closed,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct SiteStatus {
    pub avail: Avail,
    pub lacking: Vec<Product>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub note: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub free_places: Option<u32>,
    pub info: Info,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Site {
    pub id: Id,
    pub kind: SiteKind,
    pub name: String,
    pub lat: f64,
    pub lon: f64,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub contact: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub status: Option<SiteStatus>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum NeedState {
    Open,
    Ordered,
    Delivered,
    Superseded,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Need {
    /// `<autor hex>-<seq>`.
    pub id: String,
    pub site_id: Id,
    pub product: Product,
    pub qty: u32,
    pub lasts_min: u32,
    pub life_threat: bool,
    pub depletes_at_ms: u64,
    pub urgency: Urgency,
    pub state: NeedState,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub order_id: Option<Id>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub note: Option<String>,
    pub info: Info,
    pub bytes: u32,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum OrderState {
    Unassigned,
    Offered,
    AwaitingDriver,
    Confirmed,
    PickedUp,
    Delivered,
    Closed,
    Cancelled,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum OrderKind {
    Delivery,
    Transfer,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct HistoryItem {
    pub at_ms: u64,
    pub text: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Order {
    pub id: Id,
    pub version: u32,
    pub kind: OrderKind,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub need_id: Option<String>,
    pub product: Product,
    pub qty: u32,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub from_site: Option<Id>,
    pub to_site: Id,
    pub deadline_ms: u64,
    pub urgency: Urgency,
    pub state: OrderState,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub vehicle_id: Option<Id>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub carrier_id: Option<Id>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub offer_id: Option<Id>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub why: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub eta_ms: Option<u64>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub waiting_since_ms: Option<u64>,
    pub can_duplicate: bool,
    pub duplicate_pending: bool,
    pub history: Vec<HistoryItem>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum OfferState {
    Pending,
    Accepted,
    Rejected,
    Expired,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Offer {
    pub id: Id,
    pub order_id: Id,
    pub carrier_id: Id,
    pub vehicle_id: Id,
    pub from_site: Id,
    pub issued_at_ms: u64,
    pub expires_at_ms: u64,
    pub state: OfferState,
    pub why: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Carrier {
    pub id: Id,
    pub name: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct VehiclePos {
    pub lat: f64,
    pub lon: f64,
    pub info: Info,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Vehicle {
    pub id: Id,
    pub carrier_id: Id,
    pub name: String,
    pub driver_name: String,
    pub capacity: u32,
    pub available: bool,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub pos: Option<VehiclePos>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub last_contact_ms: Option<u64>,
    pub queue: Vec<Id>,
    pub pending: Vec<Id>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub route: Option<Vec<(f64, f64)>>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct StockRow {
    pub site_id: Id,
    pub product: Product,
    pub qty: u32,
    pub reserved: u32,
    pub available: u32,
    pub info: Info,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ForecastSubject {
    Warehouse,
    Facility,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Alert {
    None,
    Warn,
    Critical,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Forecast {
    pub subject: ForecastSubject,
    pub site_id: Id,
    pub product: Product,
    /// Zawsze obecne w JSON (`null` = brak prognozy wyczerpania).
    pub depletes_at_ms: Option<u64>,
    pub rate_per_h: f64,
    pub series: Vec<(f64, f64)>,
    pub alert: Alert,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub hint: Option<String>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ObstructionKind {
    Blocked,
    Flooded,
    BridgeOut,
    Accident,
    Debris,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ObstructionLevel {
    Unconfirmed,
    Probable,
    Confirmed,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Obstruction {
    pub edge_id: u32,
    pub kind: ObstructionKind,
    pub lat: f64,
    pub lon: f64,
    pub line: Vec<(f64, f64)>,
    pub credibility: f64,
    pub level: ObstructionLevel,
    pub confirmations: u32,
    pub denials: u32,
    pub expires_at_ms: u64,
    pub blocks_routing: bool,
    pub info: Info,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct UnassignedItem {
    pub key: String,
    pub reason: String,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum StopKind {
    Pickup,
    Dropoff,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct PlanStop {
    pub key: String,
    pub kind: StopKind,
    pub site_id: Id,
    pub eta_ms: u64,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct PlanRoute {
    pub vehicle_id: Id,
    pub line: Vec<(f64, f64)>,
    pub stops: Vec<PlanStop>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct PlanDraft {
    pub id: u32,
    pub computed_at_ms: u64,
    pub elapsed_ms: u32,
    pub iterations: u32,
    pub cost: f64,
    pub trigger: String,
    pub items: Vec<PlanItem>,
    pub unassigned: Vec<UnassignedItem>,
    pub routes: Vec<PlanRoute>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum PlanChange {
    New,
    Kept,
    Moved,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct PlanItem {
    pub key: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub order_id: Option<Id>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub need_id: Option<String>,
    pub product: Product,
    pub qty: u32,
    pub to_site: Id,
    pub from_site: Id,
    pub vehicle_id: Id,
    pub carrier_id: Id,
    pub eta_ms: u64,
    pub late_min: f64,
    pub why: String,
    pub change: PlanChange,
    pub frozen: bool,
    pub approved: bool,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum FeedLevel {
    Info,
    Warn,
    Alert,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct FeedItem {
    pub id: u64,
    pub at_ms: u64,
    pub level: FeedLevel,
    pub text: String,
    #[serde(default, rename = "ref", skip_serializing_if = "Option::is_none")]
    pub ref_: Option<String>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum DeviceKind {
    Server,
    Phone,
    Sim,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct DeviceInfo {
    pub device: String,
    pub label: String,
    pub kind: DeviceKind,
    pub last_seen_ms: u64,
}

#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct RejectedStats {
    pub malformed: u64,
    pub unknown_author: u64,
    pub bad_signature: u64,
    pub revoked: u64,
    pub unauthorized: u64,
    pub wrong_scope: u64,
    pub expired: u64,
}

/// `bytes_*` = na łączu (po kompresji); `raw_bytes` = przed kompresją;
/// `json_equiv_bytes` = gdyby to był JSON.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct Stats {
    pub events_total: u64,
    pub bytes_in: u64,
    pub bytes_out: u64,
    pub raw_bytes: u64,
    pub json_equiv_bytes: u64,
    pub rejected: RejectedStats,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct HopSample {
    #[serde(rename = "ref")]
    pub ref_: String,
    pub kind: String,
    pub bytes: u32,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Hop {
    pub from: String,
    pub to: String,
    pub from_label: String,
    pub to_label: String,
    pub transport: Via,
    pub bytes: u32,
    pub raw_bytes: u32,
    pub events: u32,
    pub rejected: u32,
    pub at_ms: u64,
    pub sample: Vec<HopSample>,
}

/// Wiadomość WebSocket: `{t:'state', state}` | `{t:'hop', hop}` | `{t:'rejected', reason, via, at_ms}`.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(tag = "t", rename_all = "snake_case")]
pub enum WsMsg {
    State { state: Box<State> },
    Hop { hop: Hop },
    Rejected { reason: String, via: Via, at_ms: u64 },
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    fn info() -> Info {
        Info { at_ms: 1000, author: "a1b2c3d4e5f60718".into(), author_label: "Szpital Praski".into(), via: Via::Nearby, via_label: None }
    }

    fn sample_state() -> State {
        State {
            rev: 7,
            now_ms: 2000,
            scenario: ScenarioInfo { name: "Warszawa".into(), bbox: [52.185, 20.94, 52.275, 21.09] },
            products: vec![ProductInfo { product: Product::Water, label: "Woda".into(), unit_label: "paleta".into() }],
            sites: vec![Site {
                id: 1, kind: SiteKind::AidPoint, name: "P".into(), lat: 52.2, lon: 21.0, contact: None,
                status: Some(SiteStatus { avail: Avail::Limited, lacking: vec![Product::Meds], note: None, free_places: Some(40), info: info() }),
            }],
            needs: vec![Need {
                id: "a1b2c3d4e5f60718-42".into(), site_id: 1, product: Product::Meds, qty: 2, lasts_min: 90,
                life_threat: true, depletes_at_ms: 5000, urgency: Urgency::Critical, state: NeedState::Open,
                order_id: None, note: None, info: info(), bytes: 105,
            }],
            orders: vec![Order {
                id: 3, version: 1, kind: OrderKind::Transfer, need_id: None, product: Product::Water, qty: 4,
                from_site: Some(10), to_site: 11, deadline_ms: 9000, urgency: Urgency::High,
                state: OrderState::AwaitingDriver, vehicle_id: None, carrier_id: None, offer_id: None, why: None,
                eta_ms: None, waiting_since_ms: None, can_duplicate: false, duplicate_pending: false,
                history: vec![HistoryItem { at_ms: 1, text: "utworzono".into() }],
            }],
            offers: vec![Offer {
                id: 1, order_id: 3, carrier_id: 1, vehicle_id: 1, from_site: 10, issued_at_ms: 1, expires_at_ms: 2,
                state: OfferState::Pending, why: "najszybszy".into(),
            }],
            carriers: vec![Carrier { id: 1, name: "TransMaz".into() }],
            vehicles: vec![Vehicle {
                id: 1, carrier_id: 1, name: "K1".into(), driver_name: "Anna".into(), capacity: 6, available: true,
                pos: None, last_contact_ms: None, queue: vec![3], pending: vec![], route: Some(vec![(52.2, 21.0)]),
            }],
            stock: vec![],
            forecasts: vec![Forecast {
                subject: ForecastSubject::Warehouse, site_id: 11, product: Product::Water, depletes_at_ms: None,
                rate_per_h: 1.5, series: vec![(0.0, 4.0)], alert: Alert::Warn, hint: None,
            }],
            obstructions: vec![Obstruction {
                edge_id: 9, kind: ObstructionKind::BridgeOut, lat: 52.2, lon: 21.0, line: vec![(52.2, 21.0), (52.3, 21.1)],
                credibility: 0.8, level: ObstructionLevel::Probable, confirmations: 2, denials: 0, expires_at_ms: 3,
                blocks_routing: true, info: info(),
            }],
            plan: None,
            feed: vec![FeedItem { id: 1, at_ms: 1, level: FeedLevel::Alert, text: "x".into(), ref_: Some("order:3".into()) }],
            devices: vec![DeviceInfo { device: "ab".into(), label: "Serwer".into(), kind: DeviceKind::Server, last_seen_ms: 1 }],
            stats: Stats::default(),
            enrollments: vec![],
            announcements: vec![],
        }
    }

    #[test]
    fn state_serializuje_sie_do_ksztaltu_z_types_ts() {
        let v = serde_json::to_value(sample_state()).unwrap();
        // pola opcjonalne bez wartości są pomijane
        assert!(v["sites"][0].get("contact").is_none());
        assert!(v["sites"][0]["status"].get("note").is_none());
        assert!(v["needs"][0].get("order_id").is_none());
        assert!(v["sites"][0]["status"]["info"].get("via_label").is_none());
        // `plan: null` i `depletes_at_ms: null` są obecne
        assert_eq!(v["plan"], serde_json::Value::Null);
        assert!(v["forecasts"][0].as_object().unwrap().contains_key("depletes_at_ms"));
        // enumy jako snake_case
        assert_eq!(v["sites"][0]["kind"], "aid_point");
        assert_eq!(v["sites"][0]["status"]["avail"], "limited");
        assert_eq!(v["orders"][0]["state"], "awaiting_driver");
        assert_eq!(v["orders"][0]["kind"], "transfer");
        assert_eq!(v["obstructions"][0]["kind"], "bridge_out");
        assert_eq!(v["needs"][0]["info"]["via"], "nearby");
        // krotki jako tablice, `ref` jako nazwa pola
        assert_eq!(v["scenario"]["bbox"], json!([52.185, 20.94, 52.275, 21.09]));
        assert_eq!(v["vehicles"][0]["route"], json!([[52.2, 21.0]]));
        assert_eq!(v["feed"][0]["ref"], "order:3");
        assert_eq!(v["stats"]["rejected"]["bad_signature"], 0);
        // round-trip
        let back: State = serde_json::from_value(v).unwrap();
        assert_eq!(back, sample_state());
    }

    #[test]
    fn wsmsg_ma_znacznik_t() {
        let m = WsMsg::Rejected { reason: "bad_signature".into(), via: Via::Http, at_ms: 5 };
        assert_eq!(serde_json::to_value(&m).unwrap(), json!({"t":"rejected","reason":"bad_signature","via":"http","at_ms":5}));
        let s = serde_json::to_value(WsMsg::State { state: Box::new(sample_state()) }).unwrap();
        assert_eq!(s["t"], "state");
        assert_eq!(s["state"]["rev"], 7);
    }
}
