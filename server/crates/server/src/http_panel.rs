// Własność: powłoka serwera (paczka R6). `GET /api/state` oraz trasy poleceń panelu (same trasy; logika poleceń w commands.rs, R7).

use std::collections::HashMap;

use axum::body::Bytes;
use axum::extract::rejection::BytesRejection;
use axum::extract::{DefaultBodyLimit, FromRequestParts, Query, RawPathParams, State};
use axum::http::request::Parts;
use axum::response::{IntoResponse, Response};
use axum::routing::{any, get, post, MethodRouter};
use axum::{Json, Router};
use sz_domain::dto;

use crate::error::{api_not_found, ok_response, ApiError, ApiResult};
use crate::state::{Actor, AppHandle, Cmd, PanelReq, PanelRoute};
use crate::ws::ws_handler;

/// Nagłówek wskazujący aktora: `hq` albo `carrier:<id>` (spec 05 §3).
pub const ACTOR_HEADER: &str = "x-actor";

/// Największe ciało `POST /api/demo/restore` (migawka z dziennikiem całego stanu).
const RESTORE_BODY_LIMIT: usize = 256 * 1024 * 1024;

impl Actor {
    pub fn parse(s: &str) -> Option<Actor> {
        let s = s.trim();
        if s.eq_ignore_ascii_case("hq") {
            return Some(Actor::Hq);
        }
        let id = s.strip_prefix("carrier:")?;
        id.parse::<u32>().ok().map(Actor::Carrier)
    }
}

/// Ekstraktor aktora z `X-Actor`. Brak albo zły nagłówek to błąd 400 — bez domyślnego aktora.
impl<S: Send + Sync> FromRequestParts<S> for Actor {
    type Rejection = ApiError;

    async fn from_request_parts(parts: &mut Parts, _state: &S) -> Result<Actor, ApiError> {
        let raw = parts
            .headers
            .get(ACTOR_HEADER)
            .ok_or_else(|| ApiError::bad_request("brak_aktora", "Brak nagłówka X-Actor (hq albo carrier:<id>)."))?;
        raw.to_str()
            .ok()
            .and_then(Actor::parse)
            .ok_or_else(|| ApiError::bad_request("zly_aktor", "Nagłówek X-Actor musi mieć postać hq albo carrier:<id>."))
    }
}

pub fn router() -> Router<AppHandle> {
    Router::new()
        .route("/api/state", get(get_state))
        .route("/api/ws", get(ws_handler))
        .route("/api/plan/recompute", cmd_post(PanelRoute::PlanRecompute))
        .route("/api/plan/approve", cmd_post(PanelRoute::PlanApprove))
        .route("/api/orders", cmd_post(PanelRoute::OrderCreate))
        .route("/api/stock/sources", cmd_get(PanelRoute::StockSources))
        .route("/api/enrollments/{code}/grant", cmd_post(PanelRoute::EnrollGrant))
        .route("/api/enrollments/{code}/reject", cmd_post(PanelRoute::EnrollReject))
        .route("/api/orders/{id}/cancel", cmd_post(PanelRoute::OrderCancel))
        .route("/api/orders/{id}/duplicate", cmd_post(PanelRoute::OrderDuplicate))
        .route("/api/offers/{id}/answer", cmd_post(PanelRoute::OfferAnswer))
        .route("/api/vehicles/{id}/availability", cmd_post(PanelRoute::VehicleAvailability))
        .route("/api/sites/{id}/status", cmd_post(PanelRoute::SiteStatus))
        .route("/api/stock", cmd_post(PanelRoute::StockSet))
        .route("/api/obstructions", cmd_post(PanelRoute::Obstruction))
        .route("/api/keys/revoke", cmd_post(PanelRoute::KeyRevoke))
        .route("/api/announcements", cmd_post(PanelRoute::Announcement))
        .route("/api/demo/reset", cmd_post(PanelRoute::DemoReset))
        .route("/api/demo/snapshot", cmd_get(PanelRoute::DemoSnapshot))
        // Migawka ma tysiące zdarzeń: limit ciała większy niż domyślne 2 MB.
        .route("/api/demo/restore", cmd_post(PanelRoute::DemoRestore).layer(DefaultBodyLimit::max(RESTORE_BODY_LIMIT)))
        .route("/api/demo/inject-fake", cmd_post(PanelRoute::DemoInjectFake))
        // Nieznane ścieżki API dostają błąd w formacie JSON, a nie pliki statyczne.
        .route("/api/{*reszta}", any(api_not_found))
}

async fn get_state(State(app): State<AppHandle>) -> ApiResult<Json<dto::State>> {
    Ok(Json(app.ask(|reply| Cmd::State { reply }).await?))
}

fn cmd_post(route: PanelRoute) -> MethodRouter<AppHandle> {
    post(move |State(app): State<AppHandle>, actor: Actor, params: RawPathParams, Query(query): Query<HashMap<String, String>>, body: Result<Bytes, BytesRejection>| {
        forward(app, route, actor, params, query, body)
    })
}

fn cmd_get(route: PanelRoute) -> MethodRouter<AppHandle> {
    get(move |State(app): State<AppHandle>, actor: Actor, params: RawPathParams, Query(query): Query<HashMap<String, String>>| {
        forward(app, route, actor, params, query, Ok(Bytes::new()))
    })
}

/// Zamienia żądanie na `PanelReq`, oddaje aktorowi i opakowuje wynik w `{ok:true,...}`.
async fn forward(
    app: AppHandle,
    route: PanelRoute,
    actor: Actor,
    params: RawPathParams,
    query: HashMap<String, String>,
    body: Result<Bytes, BytesRejection>,
) -> ApiResult<Response> {
    let body = body.map_err(|_| ApiError::bad_request("zle_cialo", "Nie udało się odczytać ciała żądania."))?;
    let body = if body.iter().all(|b| b.is_ascii_whitespace()) {
        serde_json::Value::Null
    } else {
        serde_json::from_slice(&body).map_err(|_| ApiError::bad_request("zly_json", "Ciało żądania nie jest poprawnym JSON."))?
    };
    let id = params.iter().next().map(|(_, v)| v.to_string());
    let req = PanelReq { actor, route, id, query, body };
    let extra = app.ask(|reply| Cmd::Panel { req, reply }).await??;
    // `GET /api/stock/sources` zwraca samą tablicę `StockSource[]` (spec 05 §3).
    if matches!(route, PanelRoute::StockSources | PanelRoute::DemoSnapshot) {
        return Ok(Json(extra).into_response());
    }
    Ok(ok_response(extra))
}
