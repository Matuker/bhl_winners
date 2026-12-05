//! sz-server — jeden proces serwera SZTAFETA (spec 05 §1).
//!
//! Szkielet S1: flagi, nasłuch i stałe `GET /v1/bootstrap`. Resztę wypełniają paczki R6 i R7.

mod commands;
mod config;
mod http_panel;
mod http_sync;
mod offers;
mod orchestrator;
mod state;
mod static_files;
mod ws;

use axum::{routing::get, Json, Router};
use clap::Parser;

use config::Config;

/// Tymczasowa odpowiedź, by kontener miał co sprawdzać. R6 zastąpi ją pełnym JSON-em
/// `{hq_pubkey, graph_sha256, tiles_bytes, server_ms, proto, dict}`.
async fn bootstrap() -> Json<serde_json::Value> {
    Json(serde_json::json!({ "proto": 1 }))
}

#[tokio::main]
async fn main() -> anyhow::Result<()> {
    tracing_subscriber::fmt()
        .with_env_filter(tracing_subscriber::EnvFilter::try_from_default_env().unwrap_or_else(|_| "info".into()))
        .init();

    let cfg = Config::parse();
    tracing::info!(?cfg, "start sz-server");

    let app = Router::new().route("/v1/bootstrap", get(bootstrap));
    let listener = tokio::net::TcpListener::bind(cfg.listen).await?;
    tracing::info!("nasłuch na {}", listener.local_addr()?);
    axum::serve(listener, app).await?;
    Ok(())
}
