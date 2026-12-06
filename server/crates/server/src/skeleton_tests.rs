// Własność: powłoka serwera (paczka R6). Testy szkieletu.

use std::path::PathBuf;

use tokio::io::{AsyncReadExt, AsyncWriteExt};
use tokio::net::TcpStream;

use crate::config::Config;

/// Minimalny klient HTTP/1.1 (bez dodatkowych zależności): zwraca (status, nagłówki, ciało).
async fn http(addr: std::net::SocketAddr, req: &str) -> (u16, String, Vec<u8>) {
    let mut s = TcpStream::connect(addr).await.unwrap();
    s.write_all(req.as_bytes()).await.unwrap();
    let mut buf = Vec::new();
    s.read_to_end(&mut buf).await.unwrap();
    let split = buf.windows(4).position(|w| w == b"\r\n\r\n").expect("koniec nagłówków") + 4;
    let head = String::from_utf8_lossy(&buf[..split]).to_string();
    let status: u16 = head.split_whitespace().nth(1).unwrap().parse().unwrap();
    (status, head, buf[split..].to_vec())
}

fn get(path: &str) -> String {
    format!("GET {path} HTTP/1.1\r\nHost: x\r\nConnection: close\r\n\r\n")
}

fn repo_data() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../../data")
}

/// Start w procesie na losowym porcie z bazą tymczasową: bootstrap i pełny stan.
#[tokio::test]
async fn start_serwera_bootstrap_i_stan() {
    let dir = std::env::temp_dir().join(format!("sz-skeleton-{}", std::process::id()));
    std::fs::create_dir_all(&dir).unwrap();
    let cfg = Config {
        listen: "127.0.0.1:0".parse().unwrap(),
        listen_dispatch: "127.0.0.1:0".parse().unwrap(),
        listen_topology: "127.0.0.1:0".parse().unwrap(),
        db: dir.join("sztafeta.db"),
        data: repo_data(),
        web: dir.join("brak-panelu"),
        demo_timeouts: true,
        auto_reoffer: false,
        planner_ms: 100,
        real_drivers_only: false,
        scenario: "warszawa.json".into(),
    };
    let listener = tokio::net::TcpListener::bind(cfg.listen).await.unwrap();
    let addr = listener.local_addr().unwrap();
    let (stop_tx, stop_rx) = tokio::sync::oneshot::channel::<()>();
    let server = tokio::spawn(crate::serve(cfg, listener, async {
        let _ = stop_rx.await;
    }));

    let (st, _, body) = http(addr, &get("/v1/bootstrap")).await;
    assert_eq!(st, 200);
    let v: serde_json::Value = serde_json::from_slice(&body).unwrap();
    assert_eq!(v["hq_pubkey"].as_str().unwrap().len(), 64);
    assert_eq!(v["proto"], 1);
    assert!(v["server_ms"].as_u64().unwrap() > 0);

    let (st, _, body) = http(addr, &get("/api/state")).await;
    assert_eq!(st, 200);
    let v: serde_json::Value = serde_json::from_slice(&body).unwrap();
    assert!(v["sites"].as_array().unwrap().len() >= 11);
    assert!(v["plan"].is_null());

    // Brak panelu nie wywraca serwera.
    let (st, _, _) = http(addr, &get("/")).await;
    assert_eq!(st, 404);
    // Nieznana trasa API: błąd w formacie JSON.
    let (st, _, body) = http(addr, &get("/api/nie-ma")).await;
    assert_eq!(st, 404);
    let v: serde_json::Value = serde_json::from_slice(&body).unwrap();
    assert_eq!(v["ok"], false);

    let _ = stop_tx.send(());
    let _ = server.await;
    let _ = std::fs::remove_dir_all(&dir);
}

/// Pliki statyczne bez aktora: `Range` dla kafli (PMTiles), SPA fallback i brak katalogu `--web`.
#[tokio::test]
async fn pliki_statyczne_range_i_spa() {
    let dir = std::env::temp_dir().join(format!("sz-static-{}", std::process::id()));
    let web = dir.join("web");
    let data = dir.join("data");
    for app in ["sztab", "spedycja", "topologia"] {
        std::fs::create_dir_all(web.join(app).join("assets")).unwrap();
        std::fs::write(web.join(app).join("index.html"), format!("<html>{app}</html>")).unwrap();
    }
    std::fs::create_dir_all(data.join("tiles")).unwrap();
    std::fs::write(data.join("tiles").join("warszawa.pmtiles"), (0u8..=255).collect::<Vec<u8>>()).unwrap();
    let cfg = Config {
        listen: "127.0.0.1:0".parse().unwrap(),
        listen_dispatch: "127.0.0.1:0".parse().unwrap(),
        listen_topology: "127.0.0.1:0".parse().unwrap(),
        db: dir.join("x.db"),
        data: data.clone(),
        web: web.clone(),
        demo_timeouts: true,
        auto_reoffer: true,
        planner_ms: 1,
        real_drivers_only: false,
        scenario: "warszawa.json".into(),
    };
    use crate::WebApp;
    let serve_kind = |kind: WebApp| {
        let cfg = cfg.clone();
        async move {
            let app: axum::Router = crate::static_files::router::<()>(&cfg, kind).layer(crate::static_files::compression());
            let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
            let addr = listener.local_addr().unwrap();
            tokio::spawn(async move { axum::serve(listener, app).await.unwrap() });
            addr
        }
    };
    let addr = serve_kind(WebApp::Sztab).await;
    let addr_dispatch = serve_kind(WebApp::Spedycja).await;
    let addr_topology = serve_kind(WebApp::Topologia).await;

    let req = "GET /data/tiles/warszawa.pmtiles HTTP/1.1\r\nHost: x\r\nConnection: close\r\nRange: bytes=10-19\r\nAccept-Encoding: gzip\r\n\r\n";
    let (st, head, body) = http(addr, req).await;
    assert_eq!(st, 206, "{head}");
    assert_eq!(body, (10u8..20).collect::<Vec<u8>>());
    assert!(!head.to_lowercase().contains("content-encoding"));

    for (a, name, routes) in [
        (addr, "sztab", &["/"][..]),
        (addr_dispatch, "spedycja", &["/"][..]),
        (addr_topology, "topologia", &["/", "/wzornik"][..]),
    ] {
        for p in routes {
            let (st, _, body) = http(a, &get(p)).await;
            assert_eq!(st, 200, "{name} {p}");
            assert_eq!(body, format!("<html>{name}</html>").into_bytes());
        }
    }
    for p in ["/spedytor", "/topologia", "/wzornik"] {
        let (st, _, _) = http(addr, &get(p)).await;
        assert_eq!(st, 404, "sztab {p}");
    }
    let (st, _, _) = http(addr_dispatch, &get("/wzornik")).await;
    assert_eq!(st, 404);
    // `/data/*` dostępne także na portach pozostałych paneli.
    let (st, _, _) = http(addr_topology, &get("/data/tiles/warszawa.pmtiles")).await;
    assert_eq!(st, 200);
    let (st, _, _) = http(addr, &get("/data/graph/brak.szg")).await;
    assert_eq!(st, 404);
    let _ = std::fs::remove_dir_all(&dir);
}

#[test]
fn naglowek_aktora_jest_parsowany() {
    use crate::state::Actor;
    assert_eq!(Actor::parse("hq"), Some(Actor::Hq));
    assert_eq!(Actor::parse("carrier:3"), Some(Actor::Carrier(3)));
    assert_eq!(Actor::parse("carrier:x"), None);
    assert_eq!(Actor::parse(""), None);
}

/// Wszystkie trzy porty jednego procesu: wspólny stan (API) i własny panel na każdym.
#[tokio::test]
async fn trzy_porty_wspolny_stan() {
    let dir = std::env::temp_dir().join(format!("sz-3porty-{}", std::process::id()));
    let web = dir.join("web");
    for app in ["sztab", "spedycja", "topologia"] {
        std::fs::create_dir_all(web.join(app)).unwrap();
        std::fs::write(web.join(app).join("index.html"), format!("<html>{app}</html>")).unwrap();
    }
    let cfg = Config {
        listen: "127.0.0.1:0".parse().unwrap(),
        listen_dispatch: "127.0.0.1:0".parse().unwrap(),
        listen_topology: "127.0.0.1:0".parse().unwrap(),
        db: dir.join("sztafeta.db"),
        data: repo_data(),
        web,
        demo_timeouts: true,
        auto_reoffer: false,
        planner_ms: 100,
        real_drivers_only: false,
        scenario: "warszawa.json".into(),
    };
    let mut listeners = Vec::new();
    let mut addrs = Vec::new();
    for kind in [crate::WebApp::Sztab, crate::WebApp::Spedycja, crate::WebApp::Topologia] {
        let l = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
        addrs.push(l.local_addr().unwrap());
        listeners.push((kind, l));
    }
    let (stop_tx, stop_rx) = tokio::sync::oneshot::channel::<()>();
    let server = tokio::spawn(crate::serve_all(cfg, listeners, async {
        let _ = stop_rx.await;
    }));
    for (addr, name) in addrs.iter().zip(["sztab", "spedycja", "topologia"]) {
        let (st, _, body) = http(*addr, &get("/")).await;
        assert_eq!(st, 200);
        assert_eq!(body, format!("<html>{name}</html>").into_bytes());
        let (st, _, _) = http(*addr, &get("/api/state")).await;
        assert_eq!(st, 200, "API na porcie {name}");
    }
    let _ = stop_tx.send(());
    let _ = server.await.unwrap();
    let _ = std::fs::remove_dir_all(&dir);
}
