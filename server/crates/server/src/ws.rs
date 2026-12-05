// Własność: powłoka serwera (paczka R6). WebSocket `GET /api/ws`, strumień `WsMsg`.

use axum::extract::ws::{Message, WebSocket, WebSocketUpgrade};
use axum::extract::State;
use axum::response::Response;
use sz_domain::dto::WsMsg;
use tokio::sync::broadcast::error::RecvError;

use crate::state::{AppHandle, Cmd};

pub async fn ws_handler(State(app): State<AppHandle>, upgrade: WebSocketUpgrade) -> Response {
    upgrade.on_upgrade(move |socket| serve(app, socket))
}

/// Pobiera świeży pełny stan od aktora i zamienia go na tekst JSON wiadomości `state`.
async fn full_state(app: &AppHandle) -> Option<String> {
    let state = app.ask(|reply| Cmd::State { reply }).await.ok()?;
    serde_json::to_string(&WsMsg::State { state: Box::new(state) }).ok()
}

/// Po połączeniu od razu pełny stan, potem `state` po każdej zmianie (aktor rozgłasza najwyżej co 200 ms)
/// oraz `hop` i `rejected`. Subskrypcja jest przed pobraniem stanu, żeby nic nie zginęło między nimi.
async fn serve(app: AppHandle, mut socket: WebSocket) {
    let mut rx = app.subscribe();
    let Some(first) = full_state(&app).await else { return };
    if socket.send(Message::text(first)).await.is_err() {
        return;
    }
    loop {
        tokio::select! {
            msg = rx.recv() => {
                let text = match msg {
                    Ok(t) => t.to_string(),
                    // Wolny klient: pomijamy zaległe wiadomości i wysyłamy aktualny pełny stan.
                    Err(RecvError::Lagged(n)) => {
                        tracing::warn!("klient WebSocket nie nadąża, pominięto {n} wiadomości");
                        match full_state(&app).await { Some(s) => s, None => break }
                    }
                    Err(RecvError::Closed) => break,
                };
                if socket.send(Message::text(text)).await.is_err() {
                    break;
                }
            }
            incoming = socket.recv() => match incoming {
                None | Some(Err(_)) | Some(Ok(Message::Close(_))) => break,
                Some(Ok(_)) => {} // ping/pong obsługuje axum; reszty od klienta nie przyjmujemy
            }
        }
    }
}
