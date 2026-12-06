// Własność: powłoka serwera (paczka R6). Pliki statyczne panelu i `/data/*` z obsługą `Range`.

use axum::http::{header, StatusCode};
use axum::Router;
use tower_http::compression::{CompressionLayer, Predicate};
use tower_http::services::{ServeDir, ServeFile};

use crate::config::Config;

/// Trasy aplikacji jednostronicowej: zawsze `index.html`.
const SPA_ROUTES: [&str; 5] = ["/", "/spedytor", "/strefa", "/topologia", "/wzornik"];

/// Pliki statyczne: panel z `--web` oraz dane z `--data`. Brak katalogu nie jest błędem —
/// odpowiedzi są wtedy 404, a serwer działa dalej.
pub fn router<S>(cfg: &Config) -> Router<S>
where
    S: Clone + Send + Sync + 'static,
{
    let index = cfg.web.join("index.html");
    if !index.is_file() {
        tracing::warn!("brak panelu {}; trasy panelu będą zwracać 404 (zbuduj web albo podaj --web)", index.display());
    }

    let mut r: Router<S> = Router::new();
    for path in SPA_ROUTES {
        r = r.route_service(path, ServeFile::new(&index));
    }
    // `ServeDir` obsługuje `Range` (206, `Accept-Ranges`), czego wymaga PMTiles.
    r = r
        .nest_service("/data/graph", ServeDir::new(cfg.data.join("graph")))
        .nest_service("/data/tiles", ServeDir::new(cfg.data.join("tiles")))
        .nest_service("/data/map-assets", ServeDir::new(cfg.data.join("map-assets")));
    // Zasoby panelu (`/assets/...`, favicon); nieznane ścieżki zostają 404.
    r.fallback_service(ServeDir::new(&cfg.web).append_index_html_on_directories(false))
}

/// Kompresja tylko odpowiedzi tekstowych. Binariów (kafle, graf, czcionki) nie ruszamy,
/// a odpowiedzi częściowych (`Content-Range`) nigdy — inaczej `Range` zwracałby zły zakres bajtów.
#[derive(Clone, Copy)]
pub struct TextOnly;

impl Predicate for TextOnly {
    fn should_compress<B>(&self, response: &axum::http::Response<B>) -> bool {
        let h = response.headers();
        if h.contains_key(header::CONTENT_RANGE) || response.status() == StatusCode::PARTIAL_CONTENT {
            return false;
        }
        let ct = h.get(header::CONTENT_TYPE).and_then(|v| v.to_str().ok()).unwrap_or("");
        ct.starts_with("text/")
            || ct.starts_with("application/json")
            || ct.starts_with("application/javascript")
            || ct.starts_with("application/xml")
            || ct.starts_with("image/svg+xml")
            || ct.starts_with("application/manifest+json")
    }
}

pub fn compression() -> CompressionLayer<TextOnly> {
    CompressionLayer::new().compress_when(TextOnly)
}
