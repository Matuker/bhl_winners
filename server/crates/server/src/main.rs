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
mod migawka;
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
pub use static_files::WebApp;

/// Składa całą aplikację HTTP; `kind` wybiera serwowany panel, API i `/data/*` są wspólne.
pub fn build_router(app: AppHandle, kind: WebApp) -> Router {
    Router::new()
        .merge(http_sync::router())
        .merge(http_panel::router())
        .merge(static_files::router(&app.cfg, kind))
        .layer(static_files::compression())
        .with_state(app)
}

/// Uruchamia aktora i serwuje HTTP (panel Sztabu) na podanym gnieździe aż do `shutdown`.
pub async fn serve(
    cfg: Config,
    listener: tokio::net::TcpListener,
    shutdown: impl std::future::Future<Output = ()> + Send + 'static,
) -> anyhow::Result<()> {
    serve_all(cfg, vec![(WebApp::Sztab, listener)], shutdown).await
}

/// Jeden aktor i wspólny stan, a na każdym gnieździe własny panel. Zatrzymanie wszystkich naraz.
pub async fn serve_all(
    cfg: Config,
    listeners: Vec<(WebApp, tokio::net::TcpListener)>,
    shutdown: impl std::future::Future<Output = ()> + Send + 'static,
) -> anyhow::Result<()> {
    let (app, _actor) = state::start(cfg)?;
    let (stop_tx, stop_rx) = tokio::sync::watch::channel(false);
    let mut tasks = tokio::task::JoinSet::new();
    for (kind, listener) in listeners {
        tracing::info!("nasłuch na {} ({})", listener.local_addr()?, kind.dir_name());
        let router = build_router(app.clone(), kind);
        let mut rx = stop_rx.clone();
        tasks.spawn(async move {
            axum::serve(listener, router)
                .with_graceful_shutdown(async move {
                    let _ = rx.wait_for(|v| *v).await;
                })
                .await
        });
    }
    tokio::spawn(async move {
        shutdown.await;
        let _ = stop_tx.send(true);
    });
    let mut result = Ok(());
    while let Some(r) = tasks.join_next().await {
        if let Err(e) = r.map_err(anyhow::Error::from).and_then(|r| r.map_err(anyhow::Error::from)) {
            result = Err(e);
        }
    }
    result
}

#[tokio::main]
async fn main() -> anyhow::Result<()> {
    tracing_subscriber::fmt()
        .with_env_filter(tracing_subscriber::EnvFilter::try_from_default_env().unwrap_or_else(|_| "info".into()))
        .init();

    let cfg = Config::parse();
    tracing::info!(
        "start sz-server: nasłuch {} / {} / {}, dziennik {}, dane {}, panel {}, czasy demo: {}, auto-oferta: {}, tylko prawdziwi kierowcy: {}, limit planisty: {} ms",
        cfg.listen,
        cfg.listen_dispatch,
        cfg.listen_topology,
        cfg.db.display(),
        cfg.data.display(),
        cfg.web.display(),
        cfg.demo_timeouts,
        cfg.auto_reoffer,
        cfg.real_drivers_only,
        cfg.planner_ms
    );
    let mut listeners = Vec::new();
    for (kind, addr) in [
        (WebApp::Sztab, cfg.listen),
        (WebApp::Spedycja, cfg.listen_dispatch),
        (WebApp::Topologia, cfg.listen_topology),
    ] {
        let listener = tokio::net::TcpListener::bind(addr)
            .await
            .map_err(|e| anyhow::anyhow!("nie można nasłuchiwać na {addr} (panel {}): {e}", kind.dir_name()))?;
        listeners.push((kind, listener));
    }
    serve_all(cfg, listeners, async {
        let _ = tokio::signal::ctrl_c().await;
        tracing::info!("zatrzymywanie serwera");
    })
    .await
}
