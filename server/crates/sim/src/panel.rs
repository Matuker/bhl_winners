//! Klient API panelu (spec 05 §3): odczyt stanu i polecenia z nagłówkiem `X-Actor`.

use std::fmt;
use std::time::{Duration, Instant};

use anyhow::{anyhow, Context, Result};
use serde::Deserialize;
use serde_json::{json, Value};
use sz_domain::dto::State;

use crate::http::Http;

/// Błąd polecenia panelu: `4xx/5xx {ok:false, error, message}`.
#[derive(Debug, Clone)]
pub struct PanelError {
    pub status: u16,
    pub code: String,
    pub message: String,
    pub route: String,
}

impl fmt::Display for PanelError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "{} → HTTP {} [{}] {}", self.route, self.status, self.code, self.message)
    }
}

impl std::error::Error for PanelError {}

/// Źródło magazynowe z `GET /api/stock/sources`.
#[derive(Debug, Clone, Deserialize)]
pub struct StockSource {
    pub site_id: u32,
    pub name: String,
    pub available: u32,
    pub travel_s: u32,
    #[serde(default)]
    pub suggested: bool,
}

/// Parametry „Zleć przewóz” (`POST /api/orders`).
#[derive(Debug, Clone)]
pub struct NewOrder {
    pub to_site: u32,
    /// Nazwa produktu jak w JSON (`water`, `food`, …).
    pub product: String,
    pub qty: u32,
    pub deadline_min: u32,
    pub critical: bool,
    pub from_site: Option<u32>,
}

/// Klient panelu. `actor` to domyślny `X-Actor` (`hq` albo `carrier:<id>`).
#[derive(Debug, Clone)]
pub struct PanelClient {
    pub http: Http,
    pub actor: String,
}

impl PanelClient {
    pub fn new(url: &str) -> Result<PanelClient> {
        Ok(PanelClient { http: Http::new(url)?, actor: "hq".into() })
    }

    fn call(&self, method: &str, path: &str, actor: &str, body: Option<Value>) -> Result<Value> {
        let payload = body.map(|b| b.to_string().into_bytes()).unwrap_or_default();
        let headers = [("X-Actor", actor), ("Content-Type", "application/json"), ("Accept", "application/json")];
        let r = self.http.request(method, path, &headers, &payload)?;
        let parsed: Value = serde_json::from_slice(&r.body).unwrap_or(Value::Null);
        if r.status >= 400 {
            return Err(PanelError {
                status: r.status,
                code: parsed.get("error").and_then(Value::as_str).unwrap_or("?").to_string(),
                message: parsed
                    .get("message")
                    .and_then(Value::as_str)
                    .map(str::to_string)
                    .unwrap_or_else(|| String::from_utf8_lossy(&r.body).chars().take(200).collect()),
                route: format!("{method} {path}"),
            }
            .into());
        }
        Ok(parsed)
    }

    /// `GET /api/state` jako surowy JSON (do porównań stanu).
    pub fn state_json(&self) -> Result<Value> {
        self.call("GET", "/api/state", &self.actor, None)
    }

    /// `GET /api/state` zdeserializowany do `sz_domain::dto::State`.
    pub fn state(&self) -> Result<State> {
        let r = self.http.request("GET", "/api/state", &[("Accept", "application/json")], &[])?;
        if r.status != 200 {
            return Err(anyhow!("GET /api/state → HTTP {}", r.status));
        }
        serde_json::from_slice(&r.body).context("odpowiedź GET /api/state nie pasuje do sz_domain::dto::State")
    }

    pub fn recompute(&self) -> Result<()> {
        self.call("POST", "/api/plan/recompute", &self.actor, Some(json!({}))).map(|_| ())
    }

    /// Zatwierdza wszystkie pozycje podpowiedzi.
    pub fn approve_all(&self) -> Result<()> {
        self.call("POST", "/api/plan/approve", &self.actor, Some(json!({"all": true}))).map(|_| ())
    }

    /// Zatwierdza wskazane pozycje (`PlanItem.key`).
    pub fn approve(&self, keys: &[String]) -> Result<()> {
        self.call("POST", "/api/plan/approve", &self.actor, Some(json!({"keys": keys}))).map(|_| ())
    }

    pub fn order(&self, o: &NewOrder) -> Result<()> {
        let mut b = json!({
            "to_site": o.to_site, "product": o.product, "qty": o.qty,
            "deadline_min": o.deadline_min, "critical": o.critical,
        });
        if let Some(f) = o.from_site {
            b["from_site"] = json!(f);
        }
        self.call("POST", "/api/orders", &self.actor, Some(b)).map(|_| ())
    }

    pub fn cancel_order(&self, order_id: u32) -> Result<()> {
        self.call("POST", &format!("/api/orders/{order_id}/cancel"), &self.actor, Some(json!({}))).map(|_| ())
    }

    pub fn duplicate_order(&self, order_id: u32) -> Result<()> {
        self.call("POST", &format!("/api/orders/{order_id}/duplicate"), &self.actor, Some(json!({}))).map(|_| ())
    }

    /// Odpowiedź firmy na ofertę (`X-Actor: carrier:<id>`).
    pub fn offer_answer(&self, offer_id: u32, carrier_id: u32, accept: bool) -> Result<()> {
        self.call(
            "POST",
            &format!("/api/offers/{offer_id}/answer"),
            &format!("carrier:{carrier_id}"),
            Some(json!({"accept": accept})),
        )
        .map(|_| ())
    }

    pub fn vehicle_availability(&self, vehicle_id: u32, available: bool) -> Result<()> {
        self.call(
            "POST",
            &format!("/api/vehicles/{vehicle_id}/availability"),
            &self.actor,
            Some(json!({"available": available})),
        )
        .map(|_| ())
    }

    pub fn stock(&self, site_id: u32, product: &str, qty: u32) -> Result<()> {
        self.call("POST", "/api/stock", &self.actor, Some(json!({"site_id": site_id, "product": product, "qty": qty})))
            .map(|_| ())
    }

    /// Utrudnienie sztabu (przyciągane do najbliższego odcinka).
    pub fn obstruction(&self, lat: f64, lon: f64, kind: &str, passable: bool) -> Result<()> {
        self.call(
            "POST",
            "/api/obstructions",
            &self.actor,
            Some(json!({"lat": lat, "lon": lon, "kind": kind, "passable": passable})),
        )
        .map(|_| ())
    }

    pub fn announcement(&self, text: &str, alarm: bool) -> Result<()> {
        self.call("POST", "/api/announcements", &self.actor, Some(json!({"text": text, "alarm": alarm}))).map(|_| ())
    }

    /// Czyści dziennik i ładuje scenariusz od nowa.
    pub fn demo_reset(&self) -> Result<()> {
        self.call("POST", "/api/demo/reset", &self.actor, Some(json!({}))).map(|_| ())
    }

    pub fn inject_fake(&self, variant: &str) -> Result<()> {
        self.call("POST", "/api/demo/inject-fake", &self.actor, Some(json!({"variant": variant}))).map(|_| ())
    }

    /// „Gdzie jest towar”.
    pub fn stock_sources(&self, product: &str, to_site: u32, qty: u32) -> Result<Vec<StockSource>> {
        let v = self.call(
            "GET",
            &format!("/api/stock/sources?product={product}&to_site={to_site}&qty={qty}"),
            &self.actor,
            None,
        )?;
        // Serwer zwraca tablicę; dopuszczamy też obwiednię `{sources: [...]}`.
        let arr = if v.is_array() { v } else { v.get("sources").cloned().unwrap_or(Value::Null) };
        serde_json::from_value(arr).context("odpowiedź /api/stock/sources nie jest listą StockSource")
    }

    /// Czeka, aż `check` zwróci `Some` dla kolejnych odczytów stanu (odpytywanie co 100 ms do limitu).
    /// Zwraca wynik, ostatni stan i czas oczekiwania.
    pub fn wait_for<T>(
        &self,
        what: &str,
        timeout: Duration,
        mut check: impl FnMut(&State) -> Option<T>,
    ) -> Result<(T, State, Duration)> {
        let t0 = Instant::now();
        loop {
            let last_err = match self.state() {
                Ok(s) => {
                    if let Some(v) = check(&s) {
                        return Ok((v, s, t0.elapsed()));
                    }
                    None
                }
                Err(e) => Some(e),
            };
            if t0.elapsed() >= timeout {
                return Err(anyhow!(
                    "przekroczono czas oczekiwania ({:.1} s) na: {what}{}",
                    timeout.as_secs_f64(),
                    last_err.map(|e| format!(" (ostatni błąd odczytu stanu: {e})")).unwrap_or_default()
                ));
            }
            std::thread::sleep(Duration::from_millis(100));
        }
    }

    /// Czeka, aż serwer zacznie odpowiadać na `GET /v1/bootstrap` (np. po restarcie).
    pub fn wait_until_up(&self, timeout: Duration) -> Result<Duration> {
        let t0 = Instant::now();
        loop {
            if matches!(self.http.get("/v1/bootstrap"), Ok(r) if r.status == 200) {
                return Ok(t0.elapsed());
            }
            if t0.elapsed() >= timeout {
                return Err(anyhow!("serwer {} nie odpowiada po {:.0} s", self.http.authority(), timeout.as_secs_f64()));
            }
            std::thread::sleep(Duration::from_millis(200));
        }
    }
}
