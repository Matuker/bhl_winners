// Własność: powłoka serwera (paczka R6). Konfiguracja wg spec 05 §1: flagi albo zmienne środowiskowe.

use std::net::SocketAddr;
use std::path::PathBuf;

use clap::{ArgAction, Parser};

#[derive(Debug, Clone, Parser)]
#[command(name = "sz-server", version, about = "Serwer SZTAFETA")]
pub struct Config {
    /// Adres nasłuchu głównego (telefony i panel Sztabu).
    #[arg(long, env = "SZ_LISTEN", default_value = "0.0.0.0:8080")]
    pub listen: SocketAddr,
    /// Adres nasłuchu panelu Spedycji.
    #[arg(long, env = "SZ_LISTEN_DISPATCH", default_value = "0.0.0.0:8081")]
    pub listen_dispatch: SocketAddr,
    /// Adres nasłuchu panelu Topologii.
    #[arg(long, env = "SZ_LISTEN_TOPOLOGY", default_value = "0.0.0.0:8082")]
    pub listen_topology: SocketAddr,
    /// Plik SQLite.
    #[arg(long, env = "SZ_DB", default_value = "var/sztafeta.db")]
    pub db: PathBuf,
    /// Katalog danych: scenariusz, graf, kafle.
    #[arg(long, env = "SZ_DATA", default_value = "data")]
    pub data: PathBuf,
    /// Katalog zbudowanych paneli (podkatalogi `sztab`, `spedycja`, `topologia`).
    #[arg(long, env = "SZ_WEB", default_value = "web/dist")]
    pub web: PathBuf,
    /// Plik scenariusza w katalogu `<data>/scenario/` (pokaz: `pokaz.json` z dwiema firmami spedycyjnymi).
    #[arg(long, env = "SZ_SCENARIO", default_value = "warszawa.json")]
    pub scenario: String,
    /// Krótkie czasy ofert i dublowania.
    #[arg(long, env = "SZ_DEMO_TIMEOUTS", default_value_t = true, action = ArgAction::Set)]
    pub demo_timeouts: bool,
    /// Automatyczna oferta do kolejnego przewoźnika.
    #[arg(long, env = "SZ_AUTO_REOFFER", default_value_t = true, action = ArgAction::Set)]
    pub auto_reoffer: bool,
    /// Zlecenia trafiają tylko do pojazdów z kierowcą na prawdziwym telefonie (klucz spoza kluczy demo,
    /// rola nadana przez sztab). Domyślnie wyłączone: demo i symulator jeżdżą kierowcami demo.
    #[arg(long, env = "SZ_REAL_DRIVERS_ONLY", default_value_t = false, action = ArgAction::Set)]
    pub real_drivers_only: bool,
    /// Limit planisty w ms.
    #[arg(long, env = "SZ_PLANNER_MS", default_value_t = 1500)]
    pub planner_ms: u32,
}
