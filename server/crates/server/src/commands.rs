// Własność: orkiestracja serwera (paczka R7). Polecenia panelu (spec 05 §3) i ewidencja magazynów.
//
// Paczka R6 zostawiła tu wyłącznie punkt wejścia delegowany przez aktora stanu.

use serde_json::Value;

use crate::error::{ApiError, ApiResult};
use crate::state::{Core, PanelReq};

/// Obsługa polecenia panelu w aktorze. Zwraca pola doklejane do `{ok:true}` (`Value::Null` = samo `ok`).
/// R7 zastępuje ciało dopasowaniem po `req.route`; do czasu R7 każde polecenie kończy się
/// jawnym błędem 501, a nie udawanym sukcesem.
pub fn handle_panel(core: &mut Core, req: PanelReq) -> ApiResult<Value> {
    let _ = core;
    Err(ApiError::not_implemented(req.route.name()))
}
