// Własność: powłoka serwera (paczka R6). Wspólny format błędu API: `{ok:false, error, message}`.

use axum::http::StatusCode;
use axum::response::{IntoResponse, Response};
use axum::Json;
use serde_json::json;

/// Błąd API. `error` to stabilny kod dla maszyn, `message` to opis po polsku dla człowieka.
#[derive(Debug, Clone)]
pub struct ApiError {
    pub status: StatusCode,
    pub error: String,
    pub message: String,
}

pub type ApiResult<T> = Result<T, ApiError>;

#[allow(dead_code)] // konstruktory używane także przez paczkę R7
impl ApiError {
    pub fn new(status: StatusCode, error: impl Into<String>, message: impl Into<String>) -> ApiError {
        ApiError { status, error: error.into(), message: message.into() }
    }
    pub fn bad_request(error: &str, message: impl Into<String>) -> ApiError {
        ApiError::new(StatusCode::BAD_REQUEST, error, message)
    }
    pub fn forbidden(error: &str, message: impl Into<String>) -> ApiError {
        ApiError::new(StatusCode::FORBIDDEN, error, message)
    }
    pub fn not_found(error: &str, message: impl Into<String>) -> ApiError {
        ApiError::new(StatusCode::NOT_FOUND, error, message)
    }
    pub fn conflict(error: &str, message: impl Into<String>) -> ApiError {
        ApiError::new(StatusCode::CONFLICT, error, message)
    }
    pub fn internal(message: impl Into<String>) -> ApiError {
        ApiError::new(StatusCode::INTERNAL_SERVER_ERROR, "blad_wewnetrzny", message)
    }
    /// Aktor stanu nie odpowiada (zakończył pracę albo polecenie się przewróciło).
    pub fn unavailable() -> ApiError {
        ApiError::new(
            StatusCode::SERVICE_UNAVAILABLE,
            "serwer_niedostepny",
            "Serwer nie mógł obsłużyć polecenia. Szczegóły są w dzienniku serwera.",
        )
    }
    pub fn not_implemented(what: &str) -> ApiError {
        ApiError::new(
            StatusCode::NOT_IMPLEMENTED,
            "nie_zaimplementowano",
            format!("Polecenie „{what}” nie jest jeszcze obsługiwane."),
        )
    }
}

impl IntoResponse for ApiError {
    fn into_response(self) -> Response {
        let body = json!({ "ok": false, "error": self.error, "message": self.message });
        (self.status, Json(body)).into_response()
    }
}

/// Odpowiedź sukcesu: `{ok:true}` z ewentualnymi polami z `extra` (obiekt JSON).
pub fn ok_response(extra: serde_json::Value) -> Response {
    let mut obj = match extra {
        serde_json::Value::Object(m) => m,
        serde_json::Value::Null => serde_json::Map::new(),
        other => {
            let mut m = serde_json::Map::new();
            m.insert("data".into(), other);
            m
        }
    };
    obj.insert("ok".into(), serde_json::Value::Bool(true));
    Json(serde_json::Value::Object(obj)).into_response()
}

/// Odpowiedź dla nieznanej trasy API.
pub async fn api_not_found() -> ApiError {
    ApiError::not_found("nie_znaleziono", "Nie ma takiego punktu końcowego API.")
}
