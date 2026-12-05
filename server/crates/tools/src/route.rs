//! Najbliższy węzeł i prosty Dijkstra (kontrola danych, nie routing produkcyjny).

use crate::szg::{haversine_m, Graph};
use std::cmp::Ordering;
use std::collections::BinaryHeap;

/// Najbliższy węzeł: (indeks, odległość w metrach).
pub fn nearest_node(g: &Graph, lat: f64, lon: f64) -> Option<(usize, f64)> {
    g.nodes
        .iter()
        .enumerate()
        .map(|(i, n)| (i, haversine_m(lat, lon, n.lat_e6 as f64 / 1e6, n.lon_e6 as f64 / 1e6)))
        .min_by(|a, b| a.1.partial_cmp(&b.1).unwrap_or(Ordering::Equal))
}

#[derive(PartialEq)]
struct State(f64, u32);
impl Eq for State {}
impl Ord for State {
    fn cmp(&self, o: &Self) -> Ordering {
        o.0.partial_cmp(&self.0).unwrap_or(Ordering::Equal)
    }
}
impl PartialOrd for State {
    fn partial_cmp(&self, o: &Self) -> Option<Ordering> {
        Some(self.cmp(o))
    }
}

pub struct Route {
    pub seconds: f64,
    pub length_m: u32,
    /// Kolejne odcinki (indeksy w grafie).
    pub edges: Vec<u32>,
}

/// Najkrótsza czasowo trasa; `blocked` to zablokowane odcinki.
pub fn dijkstra(g: &Graph, from: usize, to: usize, blocked: &[u32]) -> Option<Route> {
    let n = g.nodes.len();
    // lista sąsiedztwa: (węzeł docelowy, indeks odcinka)
    let mut adj: Vec<Vec<(u32, u32)>> = vec![Vec::new(); n];
    for (i, e) in g.edges.iter().enumerate() {
        if blocked.contains(&(i as u32)) {
            continue;
        }
        adj[e.a as usize].push((e.b, i as u32));
        if !e.oneway() {
            adj[e.b as usize].push((e.a, i as u32));
        }
    }
    let mut dist = vec![f64::INFINITY; n];
    let mut prev: Vec<Option<(u32, u32)>> = vec![None; n];
    dist[from] = 0.0;
    let mut heap = BinaryHeap::new();
    heap.push(State(0.0, from as u32));
    while let Some(State(d, u)) = heap.pop() {
        if d > dist[u as usize] {
            continue;
        }
        if u as usize == to {
            break;
        }
        for &(v, ei) in &adj[u as usize] {
            let e = &g.edges[ei as usize];
            let nd = d + e.len_m as f64 * 3.6 / e.speed_kmh.max(1) as f64;
            if nd < dist[v as usize] {
                dist[v as usize] = nd;
                prev[v as usize] = Some((u, ei));
                heap.push(State(nd, v));
            }
        }
    }
    if !dist[to].is_finite() {
        return None;
    }
    let mut edges = Vec::new();
    let mut cur = to as u32;
    while let Some((p, ei)) = prev[cur as usize] {
        edges.push(ei);
        cur = p;
    }
    edges.reverse();
    let length_m = edges.iter().map(|&i| g.edges[i as usize].len_m as u32).sum();
    Some(Route { seconds: dist[to], length_m, edges })
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::szg::{Edge, Node};

    fn line() -> Graph {
        // 0 -> 1 jednokierunkowo, 1 - 2 dwukierunkowo, 0 - 2 objazd wolniejszy
        let n = |lat| Node { lat_e6: lat, lon_e6: 21_000_000 };
        Graph {
            bbox: [0; 4],
            nodes: vec![n(52_000_000), n(52_001_000), n(52_002_000)],
            edges: vec![
                Edge { a: 0, b: 1, len_m: 100, speed_kmh: 50, flags: 1 },
                Edge { a: 1, b: 2, len_m: 100, speed_kmh: 50, flags: 0 },
                Edge { a: 0, b: 2, len_m: 500, speed_kmh: 50, flags: 0 },
            ],
        }
    }

    #[test]
    fn jednokierunkowosc_wymusza_objazd() {
        let g = line();
        let r = dijkstra(&g, 0, 2, &[]).unwrap();
        assert_eq!(r.edges, vec![0, 1]);
        let back = dijkstra(&g, 2, 0, &[]).unwrap();
        assert_eq!(back.edges, vec![2]); // 1->0 niedozwolone
    }

    #[test]
    fn blokada_i_brak_trasy() {
        let g = line();
        assert_eq!(dijkstra(&g, 0, 2, &[1]).unwrap().edges, vec![2]);
        assert!(dijkstra(&g, 0, 2, &[1, 2]).is_none());
    }
}
