// Własność: orkiestracja serwera (paczka R7). Wyzwalacze i reakcje wg spec 05 §5; wywołanie planisty w spawn_blocking.
//
// Paczka R6 zostawiła tu wyłącznie haki wywoływane przez aktora stanu. R7 wypełnia ich ciała
// i może dodać dowolne własne typy i funkcje.

use sz_core::Verified;

use crate::state::Core;

/// Hak: aktor wywołuje go po tym, jak nowe zdarzenia zostały przyjęte (`POST /v1/sync`),
/// zapisane w dzienniku i naniesione na `World`. Tu R7 ocenia wyzwalacze ze spec 05 §5.
/// Po zmianach, których nie widać w `World`, wołaj `core.touch()`; aktor i tak robi to po tym haku.
pub fn on_events(core: &mut Core, events: &[Verified]) {
    // R7
    let _ = (core, events);
}

/// Hak: wywoływany co 1 s przez aktora. Aktor NIE woła `World::tick` (zwraca `Due`, które można
/// odebrać tylko raz) — robi to R7 i obsługuje wygasłe oferty oraz milczących kierowców.
/// Gdy hak coś zmienił, musi wywołać `core.touch()`.
pub fn on_tick(core: &mut Core, now_ms: u64) {
    // R7
    let _ = (core, now_ms);
}

/// Wiadomości wewnętrzne wysyłane do aktora przez własne zadania R7 (np. wynik planisty
/// z `spawn_blocking`, nadawca: `core.tx`). Dodaj warianty tutaj.
#[derive(Debug)]
pub enum Internal {}

/// Hak: obsługa `Cmd::Internal`.
pub fn on_internal(core: &mut Core, msg: Internal) {
    let _ = core;
    match msg {}
}
