//! sz-server — jeden proces serwera SZTAFETA (spec 05 §1).
//!
//! Powłoka (R6): aktor stanu, start z dziennika, endpointy dla urządzeń, odczyt stanu, WebSocket
//! i pliki statyczne. Logikę poleceń (plan, oferty, liczniki) dopisuje R7 w `commands.rs`,
//! `orchestrator.rs` i `offers.rs`.

mod commands;
mod config;
mod enroll;
mod error;
mod http_panel;
mod http_sync;
mod offers;
mod orchestrator;
mod state;
mod static_files;
mod travel;
mod ws;

#[cfg(test)]
mod skeleton_tests;

use axum::Router;
use clap::Parser;

use config::Config;
use state::AppHandle;

/// Składa całą aplikację HTTP.
pub fn build_router(app: AppHandle) -> Router {
    Router::new()
        .merge(http_sync::router())
        .merge(http_panel::router())
        .merge(static_files::router(&app.cfg))
        .layer(static_files::compression())
        .with_state(app)
}

/// Uruchamia aktora i serwuje HTTP na podanym gnieździe aż do `shutdown`.
pub async fn serve(
    cfg: Config,
    listener: tokio::net::TcpListener,
    shutdown: impl std::future::Future<Output = ()> + Send + 'static,
) -> anyhow::Result<()> {
    let (app, _actor) = state::start(cfg)?;
    tracing::info!("nasłuch na {}", listener.local_addr()?);
    axum::serve(listener, build_router(app)).with_graceful_shutdown(shutdown).await?;
    Ok(())
}

#[tokio::main]
async fn main() -> anyhow::Result<()> {
    tracing_subscriber::fmt()
        .with_env_filter(tracing_subscriber::EnvFilter::try_from_default_env().unwrap_or_else(|_| "info".into()))
        .init();

    let cfg = Config::parse();
    tracing::info!(
        "start sz-server: nasłuch {}, dziennik {}, dane {}, panel {}, czasy demo: {}, auto-oferta: {}, limit planisty: {} ms",
        cfg.listen,
        cfg.db.display(),
        cfg.data.display(),
        cfg.web.display(),
        cfg.demo_timeouts,
        cfg.auto_reoffer,
        cfg.planner_ms
    );
    let listener = tokio::net::TcpListener::bind(cfg.listen)
        .await
        .map_err(|e| anyhow::anyhow!("nie można nasłuchiwać na {}: {e}", cfg.listen))?;
    serve(cfg, listener, async {
        let _ = tokio::signal::ctrl_c().await;
        tracing::info!("zatrzymywanie serwera");
    })
    .await
}
