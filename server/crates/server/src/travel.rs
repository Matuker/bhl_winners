// Własność: powłoka serwera (paczka R6). Czasy przejazdu dla `World::planning_problem` nad `sz_routing::Graph`.

// Część publicznego API jest przeznaczona dla paczki R7 i nie jest jeszcze używana.
#![allow(dead_code)]

use std::collections::HashSet;
use std::sync::Arc;

use sz_domain::TravelTimes;
use sz_routing::Graph;

/// Czasy przejazdu po grafie drogowym z bieżącym zbiorem zablokowanych odcinków.
/// Tani w budowie (trzyma `Arc` grafu), więc można go zrobić na każde przeliczenie
/// i przenieść do `spawn_blocking`.
#[derive(Clone)]
pub struct GraphTravel {
    pub graph: Arc<Graph>,
    pub blocked: HashSet<u32>,
}

impl GraphTravel {
    pub fn new(graph: Arc<Graph>, blocked: HashSet<u32>) -> GraphTravel {
        GraphTravel { graph, blocked }
    }
}

impl TravelTimes for GraphTravel {
    /// `points` to pary `(lat, lon)`; wynik w sekundach, `u32::MAX` = brak przejazdu.
    fn matrix(&self, points: &[(f64, f64)]) -> Vec<Vec<u32>> {
        let nodes: Vec<u32> = points.iter().map(|&(lat, lon)| self.graph.nearest_node(lat, lon)).collect();
        self.graph.matrix(&nodes, &self.blocked)
    }
}
