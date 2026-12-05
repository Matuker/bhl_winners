// Własność: powłoka serwera (paczka R6). `POST /v1/sync`, `GET /v1/bootstrap`, `POST /v1/enroll`.

use axum::body::Bytes;
use axum::extract::rejection::BytesRejection;
use axum::extract::{DefaultBodyLimit, State};
use axum::http::{header, StatusCode};
use axum::response::{IntoResponse, Response};
use axum::routing::{get, post};
use axum::{Json, Router};
use prost::Message;
use serde::Deserialize;
use serde_json::json;
use sz_core::pb::SyncRequest;

use crate::error::{ApiError, ApiResult};
use crate::state::{now_ms, AppHandle, Cmd};

/// Limit ciała `POST /v1/sync` (spec 05 §2).
pub const SYNC_BODY_LIMIT: usize = 1024 * 1024;

pub fn router() -> Router<AppHandle> {
    Router::new()
        .route("/v1/sync", post(sync).layer(DefaultBodyLimit::max(SYNC_BODY_LIMIT)))
        .route("/v1/bootstrap", get(bootstrap))
        .route("/v1/enroll", post(enroll).layer(DefaultBodyLimit::max(16 * 1024)))
}

fn body_error(e: BytesRejection) -> ApiError {
    if e.status() == StatusCode::PAYLOAD_TOO_LARGE {
        ApiError::new(StatusCode::PAYLOAD_TOO_LARGE, "za_duze_cialo", "Ciało żądania przekracza dozwolony limit.")
    } else {
        ApiError::bad_request("zle_cialo", "Nie udało się odczytać ciała żądania.")
    }
}

async fn sync(State(app): State<AppHandle>, body: Result<Bytes, BytesRejection>) -> ApiResult<Response> {
    let body = body.map_err(body_error)?;
    let req = SyncRequest::decode(body.as_ref())
        .map_err(|_| ApiError::bad_request("zly_protobuf", "Ciało nie jest poprawnym SyncRequest (protobuf)."))?;
    let bytes_in = body.len();
    let out = app.ask(|reply| Cmd::Sync { req, bytes_in, reply }).await??;
    Ok(([(header::CONTENT_TYPE, "application/x-protobuf")], out).into_response())
}

/// Dane stałe po starcie; nie wymaga aktora, więc działa jako kontrola zdrowia także pod obciążeniem.
async fn bootstrap(State(app): State<AppHandle>) -> Json<serde_json::Value> {
    let b = &app.boot;
    Json(json!({
        "hq_pubkey": b.hq_pubkey,
        "graph_sha256": b.graph_sha256,
        "tiles_bytes": b.tiles_bytes,
        "server_ms": now_ms(),
        "proto": b.proto,
        "dict": b.dict,
    }))
}

#[derive(Deserialize)]
struct EnrollBody {
    /// Klucz publiczny Ed25519, 32 B zapisane szesnastkowo (64 znaki).
    pubkey: String,
    label: String,
}

async fn enroll(State(app): State<AppHandle>, body: Result<Bytes, BytesRejection>) -> ApiResult<Json<serde_json::Value>> {
    let body = body.map_err(body_error)?;
    let req: EnrollBody = serde_json::from_slice(&body)
        .map_err(|_| ApiError::bad_request("zly_json", "Oczekiwano JSON {pubkey, label}."))?;
    let pubkey: [u8; 32] = hex::decode(req.pubkey.trim())
        .ok()
        .and_then(|v| v.try_into().ok())
        .ok_or_else(|| ApiError::bad_request("zly_klucz", "pubkey musi być 32 bajtami zapisanymi szesnastkowo (64 znaki)."))?;
    let label: String = req.label.trim().chars().take(64).collect();
    if label.is_empty() {
        return Err(ApiError::bad_request("brak_nazwy", "Podaj nazwę urządzenia (label)."));
    }
    let code = app.ask(|reply| Cmd::Enroll { pubkey, label, reply }).await??;
    Ok(Json(json!({ "code": code })))
}
