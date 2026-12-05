//! sz-routing — graf drogowy, najkrótsza trasa, macierz czasów (spec 05 §7, spec 06).
//! Bez zależności od innych crate'ów workspace.
//!
//! Format pliku `SZG1` opisany w spec 06 §2. Czas odcinka = `len_m / speed_kmh`
//! w sekundach, zaokrąglony w górę (arytmetyka całkowita, identyczna w Dart).

use std::cmp::Reverse;
use std::collections::{BinaryHeap, HashSet};

use anyhow::{bail, ensure};

const HEADER_LEN: usize = 28;
const NODE_LEN: usize = 8;
const EDGE_LEN: usize = 12;
const M_PER_DEG: f64 = 111_194.9;
/// Maks. liczba komórek siatki przestrzennej (zabezpieczenie przed absurdalnym bbox).
const MAX_CELLS: i64 = 4_000_000;

/// Flaga: odcinek jednokierunkowy (a → b).
pub const FLAG_ONEWAY: u8 = 1;
/// Flaga: most.
pub const FLAG_BRIDGE: u8 = 1 << 4;

/// Węzeł grafu (stopnie × 10⁶).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Node {
    pub lat_e6: i32,
    pub lon_e6: i32,
}

/// Odcinek grafu; `edge_id` to jego indeks w liście.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Edge {
    pub a: u32,
    pub b: u32,
    pub len_m: u16,
    pub speed_kmh: u8,
    pub flags: u8,
}

impl Edge {
    /// Czas przejazdu w sekundach, zaokrąglony w górę (`speed_kmh` > 0).
    pub fn secs(&self) -> u32 {
        let num = self.len_m as u64 * 36;
        let den = self.speed_kmh as u64 * 10;
        num.div_ceil(den) as u32
    }
}

/// Siatka przestrzenna (CSR): komórka → lista identyfikatorów.
#[derive(Debug, Clone)]
struct Grid {
    lat0: i64,
    lon0: i64,
    dlat: i64,
    dlon: i64,
    nx: i64,
    ny: i64,
    cell_m: f64,
    start: Vec<u32>,
    items: Vec<u32>,
}

impl Grid {
    fn new(nodes: &[Node]) -> Grid {
        let (mut lat_min, mut lat_max, mut lon_min, mut lon_max) = (i64::MAX, i64::MIN, i64::MAX, i64::MIN);
        for n in nodes {
            lat_min = lat_min.min(n.lat_e6 as i64);
            lat_max = lat_max.max(n.lat_e6 as i64);
            lon_min = lon_min.min(n.lon_e6 as i64);
            lon_max = lon_max.max(n.lon_e6 as i64);
        }
        let mid_lat = ((lat_min + lat_max) as f64 / 2.0) / 1e6;
        let cos = mid_lat.to_radians().cos().max(0.05);
        // ok. 200 m: 200 / 111195 stopnia = ok. 1799 e6
        let mut dlat = 1800_i64;
        let mut dlon = (1800.0 / cos).round() as i64;
        loop {
            let nx = (lon_max - lon_min) / dlon + 1;
            let ny = (lat_max - lat_min) / dlat + 1;
            if nx * ny <= MAX_CELLS {
                let cell_m = (dlat as f64 / 1e6 * M_PER_DEG).min(dlon as f64 / 1e6 * M_PER_DEG * cos);
                return Grid {
                    lat0: lat_min,
                    lon0: lon_min,
                    dlat,
                    dlon,
                    nx,
                    ny,
                    cell_m,
                    start: Vec::new(),
                    items: Vec::new(),
                };
            }
            dlat *= 2;
            dlon *= 2;
        }
    }

    fn cell_of(&self, lat_e6: i64, lon_e6: i64) -> (i64, i64) {
        let cx = (lon_e6 - self.lon0).div_euclid(self.dlon).clamp(0, self.nx - 1);
        let cy = (lat_e6 - self.lat0).div_euclid(self.dlat).clamp(0, self.ny - 1);
        (cx, cy)
    }

    /// `pairs`: (komórka, id).
    fn fill(&mut self, mut pairs: Vec<(u32, u32)>) {
        let cells = (self.nx * self.ny) as usize;
        let mut count = vec![0u32; cells + 1];
        for &(c, _) in &pairs {
            count[c as usize + 1] += 1;
        }
        for i in 0..cells {
            count[i + 1] += count[i];
        }
        let mut items = vec![0u32; pairs.len()];
        let mut pos = count.clone();
        pairs.sort_unstable_by_key(|p| p.1);
        for (c, id) in pairs {
            items[pos[c as usize] as usize] = id;
            pos[c as usize] += 1;
        }
        self.start = count;
        self.items = items;
    }

    fn cell_items(&self, cx: i64, cy: i64) -> &[u32] {
        let c = (cy * self.nx + cx) as usize;
        &self.items[self.start[c] as usize..self.start[c + 1] as usize]
    }

    /// Przegląda pierścienie komórek wokół punktu, aż najlepszy wynik jest pewny.
    /// `visit` zwraca kwadrat odległości (m²) kandydata. Remis rozstrzyga mniejszy id.
    fn search(&self, lat_e6: i64, lon_e6: i64, mut visit: impl FnMut(u32) -> f64) -> u32 {
        let (cx, cy) = self.cell_of(lat_e6, lon_e6);
        let max_r = self.nx.max(self.ny);
        let mut best: Option<(f64, u32)> = None;
        for r in 0..=max_r {
            let mut scan = |x: i64, y: i64| {
                if x < 0 || y < 0 || x >= self.nx || y >= self.ny {
                    return;
                }
                for &id in self.cell_items(x, y) {
                    let d = visit(id);
                    if best.is_none_or(|(bd, bid)| d < bd || (d == bd && id < bid)) {
                        best = Some((d, id));
                    }
                }
            };
            if r == 0 {
                scan(cx, cy);
            } else {
                for x in cx - r..=cx + r {
                    scan(x, cy - r);
                    scan(x, cy + r);
                }
                for y in cy - r + 1..=cy + r - 1 {
                    scan(cx - r, y);
                    scan(cx + r, y);
                }
            }
            if let Some((bd, _)) = best {
                let safe = r as f64 * self.cell_m;
                if bd <= safe * safe {
                    break;
                }
            }
        }
        best.expect("graf ma co najmniej jeden węzeł i odcinek").1
    }
}

/// Wczytany graf drogowy (format `.szg`).
#[derive(Debug, Clone)]
pub struct Graph {
    nodes: Vec<Node>,
    edges: Vec<Edge>,
    bbox: [i32; 4],
    edge_secs: Vec<u32>,
    adj_start: Vec<u32>,
    adj_to: Vec<u32>,
    adj_edge: Vec<u32>,
    node_grid: Grid,
    edge_grid: Grid,
}

/// Wynik wyznaczania trasy.
#[derive(Debug, Clone)]
pub struct Route {
    pub secs: u32,
    pub meters: u32,
    /// Identyfikatory odcinków w kolejności jazdy.
    pub edges: Vec<u32>,
    /// Linia trasy jako pary (lat, lon).
    pub line: Vec<(f64, f64)>,
}

fn rd_u32(b: &[u8], at: usize) -> u32 {
    u32::from_le_bytes(b[at..at + 4].try_into().unwrap())
}
fn rd_i32(b: &[u8], at: usize) -> i32 {
    i32::from_le_bytes(b[at..at + 4].try_into().unwrap())
}

impl Graph {
    /// Wczytuje plik `SZG1`; waliduje nagłówek, długość i indeksy węzłów.
    pub fn load(bytes: &[u8]) -> anyhow::Result<Graph> {
        ensure!(bytes.len() >= HEADER_LEN, "plik grafu krótszy niż nagłówek");
        ensure!(&bytes[0..4] == b"SZG1", "zły nagłówek pliku grafu (oczekiwano SZG1)");
        let n = rd_u32(bytes, 4) as usize;
        let m = rd_u32(bytes, 8) as usize;
        let bbox = [rd_i32(bytes, 12), rd_i32(bytes, 16), rd_i32(bytes, 20), rd_i32(bytes, 24)];
        let expected = HEADER_LEN as u64 + n as u64 * NODE_LEN as u64 + m as u64 * EDGE_LEN as u64;
        ensure!(
            bytes.len() as u64 == expected,
            "zła długość pliku grafu: {} B, oczekiwano {} B",
            bytes.len(),
            expected
        );
        let mut nodes = Vec::with_capacity(n);
        for i in 0..n {
            let at = HEADER_LEN + i * NODE_LEN;
            nodes.push(Node { lat_e6: rd_i32(bytes, at), lon_e6: rd_i32(bytes, at + 4) });
        }
        let base = HEADER_LEN + n * NODE_LEN;
        let mut edges = Vec::with_capacity(m);
        for i in 0..m {
            let at = base + i * EDGE_LEN;
            edges.push(Edge {
                a: rd_u32(bytes, at),
                b: rd_u32(bytes, at + 4),
                len_m: u16::from_le_bytes([bytes[at + 8], bytes[at + 9]]),
                speed_kmh: bytes[at + 10],
                flags: bytes[at + 11],
            });
        }
        Graph::build(nodes, edges, Some(bbox))
    }

    /// Buduje graf z części (testy, narzędzia). bbox liczony z węzłów.
    pub fn from_parts(nodes: Vec<Node>, edges: Vec<Edge>) -> anyhow::Result<Graph> {
        Graph::build(nodes, edges, None)
    }

    fn build(nodes: Vec<Node>, edges: Vec<Edge>, bbox: Option<[i32; 4]>) -> anyhow::Result<Graph> {
        if nodes.is_empty() {
            bail!("graf bez węzłów");
        }
        if edges.is_empty() {
            bail!("graf bez odcinków");
        }
        let n = nodes.len();
        for (i, e) in edges.iter().enumerate() {
            ensure!((e.a as usize) < n && (e.b as usize) < n, "odcinek {i}: węzeł poza zakresem");
            ensure!(e.speed_kmh > 0, "odcinek {i}: prędkość 0");
        }
        let bbox = bbox.unwrap_or_else(|| {
            let lat = nodes.iter().map(|n| n.lat_e6);
            let lon = nodes.iter().map(|n| n.lon_e6);
            [
                lat.clone().min().unwrap(),
                lon.clone().min().unwrap(),
                lat.max().unwrap(),
                lon.max().unwrap(),
            ]
        });
        let edge_secs: Vec<u32> = edges.iter().map(Edge::secs).collect();
        // lista sąsiedztwa (CSR)
        let mut deg = vec![0u32; n + 1];
        for e in &edges {
            deg[e.a as usize + 1] += 1;
            if e.flags & FLAG_ONEWAY == 0 {
                deg[e.b as usize + 1] += 1;
            }
        }
        for i in 0..n {
            deg[i + 1] += deg[i];
        }
        let total = deg[n] as usize;
        let (mut adj_to, mut adj_edge) = (vec![0u32; total], vec![0u32; total]);
        let mut pos = deg.clone();
        for (id, e) in edges.iter().enumerate() {
            let p = pos[e.a as usize] as usize;
            adj_to[p] = e.b;
            adj_edge[p] = id as u32;
            pos[e.a as usize] += 1;
            if e.flags & FLAG_ONEWAY == 0 {
                let p = pos[e.b as usize] as usize;
                adj_to[p] = e.a;
                adj_edge[p] = id as u32;
                pos[e.b as usize] += 1;
            }
        }
        // siatki przestrzenne
        let mut node_grid = Grid::new(&nodes);
        let pairs = nodes
            .iter()
            .enumerate()
            .map(|(i, nd)| {
                let (cx, cy) = node_grid.cell_of(nd.lat_e6 as i64, nd.lon_e6 as i64);
                ((cy * node_grid.nx + cx) as u32, i as u32)
            })
            .collect();
        node_grid.fill(pairs);
        let mut edge_grid = Grid::new(&nodes);
        let mut pairs = Vec::new();
        for (id, e) in edges.iter().enumerate() {
            let (na, nb) = (nodes[e.a as usize], nodes[e.b as usize]);
            let (x0, y0) = edge_grid.cell_of(na.lat_e6 as i64, na.lon_e6 as i64);
            let (x1, y1) = edge_grid.cell_of(nb.lat_e6 as i64, nb.lon_e6 as i64);
            for y in y0.min(y1)..=y0.max(y1) {
                for x in x0.min(x1)..=x0.max(x1) {
                    pairs.push(((y * edge_grid.nx + x) as u32, id as u32));
                }
            }
        }
        edge_grid.fill(pairs);
        Ok(Graph { nodes, edges, bbox, edge_secs, adj_start: deg, adj_to, adj_edge, node_grid, edge_grid })
    }

    /// Serializacja do formatu `SZG1`.
    pub fn to_bytes(&self) -> Vec<u8> {
        let mut v = Vec::with_capacity(HEADER_LEN + self.nodes.len() * NODE_LEN + self.edges.len() * EDGE_LEN);
        v.extend_from_slice(b"SZG1");
        v.extend_from_slice(&(self.nodes.len() as u32).to_le_bytes());
        v.extend_from_slice(&(self.edges.len() as u32).to_le_bytes());
        for b in self.bbox {
            v.extend_from_slice(&b.to_le_bytes());
        }
        for n in &self.nodes {
            v.extend_from_slice(&n.lat_e6.to_le_bytes());
            v.extend_from_slice(&n.lon_e6.to_le_bytes());
        }
        for e in &self.edges {
            v.extend_from_slice(&e.a.to_le_bytes());
            v.extend_from_slice(&e.b.to_le_bytes());
            v.extend_from_slice(&e.len_m.to_le_bytes());
            v.push(e.speed_kmh);
            v.push(e.flags);
        }
        v
    }

    pub fn node_count(&self) -> usize {
        self.nodes.len()
    }
    pub fn edge_count(&self) -> usize {
        self.edges.len()
    }
    /// Odcinek o danym `edge_id` (panika przy złym indeksie, jak indeksowanie).
    pub fn edge(&self, edge_id: u32) -> Edge {
        self.edges[edge_id as usize]
    }
    /// bbox jako (min_lat, min_lon, max_lat, max_lon) w stopniach.
    pub fn bbox(&self) -> (f64, f64, f64, f64) {
        let b = self.bbox.map(|v| v as f64 / 1e6);
        (b[0], b[1], b[2], b[3])
    }
    /// Pozycja węzła (lat, lon).
    pub fn node_pos(&self, node: u32) -> (f64, f64) {
        let n = self.nodes[node as usize];
        (n.lat_e6 as f64 / 1e6, n.lon_e6 as f64 / 1e6)
    }
    /// Końce odcinka jako (lat, lon).
    pub fn edge_line(&self, edge_id: u32) -> [(f64, f64); 2] {
        let e = self.edges[edge_id as usize];
        [self.node_pos(e.a), self.node_pos(e.b)]
    }
    /// Czy odcinek jest mostem (flaga bit 4).
    pub fn edge_is_bridge(&self, edge_id: u32) -> bool {
        self.edges[edge_id as usize].flags & FLAG_BRIDGE != 0
    }

    /// Indeks najbliższego węzła.
    pub fn nearest_node(&self, lat: f64, lon: f64) -> u32 {
        let (lat_e6, lon_e6) = ((lat * 1e6).round() as i64, (lon * 1e6).round() as i64);
        let cos = lat.to_radians().cos();
        self.node_grid.search(lat_e6, lon_e6, |id| {
            let n = self.nodes[id as usize];
            let dy = (n.lat_e6 as i64 - lat_e6) as f64 / 1e6 * M_PER_DEG;
            let dx = (n.lon_e6 as i64 - lon_e6) as f64 / 1e6 * M_PER_DEG * cos;
            dx * dx + dy * dy
        })
    }

    /// Identyfikator najbliższego odcinka (odległość punktu od odcinka).
    pub fn nearest_edge(&self, lat: f64, lon: f64) -> u32 {
        let (lat_e6, lon_e6) = ((lat * 1e6).round() as i64, (lon * 1e6).round() as i64);
        let cos = lat.to_radians().cos();
        let rel = |n: Node| -> (f64, f64) {
            (
                (n.lon_e6 as i64 - lon_e6) as f64 / 1e6 * M_PER_DEG * cos,
                (n.lat_e6 as i64 - lat_e6) as f64 / 1e6 * M_PER_DEG,
            )
        };
        self.edge_grid.search(lat_e6, lon_e6, |id| {
            let e = self.edges[id as usize];
            let (ax, ay) = rel(self.nodes[e.a as usize]);
            let (bx, by) = rel(self.nodes[e.b as usize]);
            let (vx, vy) = (bx - ax, by - ay);
            let l2 = vx * vx + vy * vy;
            let t = if l2 == 0.0 { 0.0 } else { (-(ax * vx + ay * vy) / l2).clamp(0.0, 1.0) };
            let (px, py) = (ax + t * vx, ay + t * vy);
            px * px + py * py
        })
    }

    fn mask(&self, blocked: &HashSet<u32>) -> Vec<bool> {
        if blocked.is_empty() {
            return Vec::new();
        }
        let mut m = vec![false; self.edges.len()];
        for &b in blocked {
            if let Some(x) = m.get_mut(b as usize) {
                *x = true;
            }
        }
        m
    }

    /// Dijkstra z `src`; kończy, gdy ustalono `left` węzłów oznaczonych w `targets`.
    /// Zwraca (czasy, odcinek wejściowy do węzła).
    fn search(&self, src: u32, mask: &[bool], targets: &[bool], mut left: usize) -> (Vec<u32>, Vec<u32>) {
        let n = self.nodes.len();
        let mut dist = vec![u32::MAX; n];
        let mut pred = vec![u32::MAX; n];
        let mut heap = BinaryHeap::new();
        dist[src as usize] = 0;
        heap.push(Reverse((0u32, src)));
        while let Some(Reverse((d, u))) = heap.pop() {
            if d > dist[u as usize] {
                continue;
            }
            if targets[u as usize] {
                left -= 1;
                if left == 0 {
                    break;
                }
            }
            let (s, e) = (self.adj_start[u as usize] as usize, self.adj_start[u as usize + 1] as usize);
            for k in s..e {
                let eid = self.adj_edge[k];
                if !mask.is_empty() && mask[eid as usize] {
                    continue;
                }
                let v = self.adj_to[k];
                let nd = d.saturating_add(self.edge_secs[eid as usize]);
                if nd < dist[v as usize] {
                    dist[v as usize] = nd;
                    pred[v as usize] = eid;
                    heap.push(Reverse((nd, v)));
                }
            }
        }
        (dist, pred)
    }

    /// Trasa z `from` do `to` (indeksy węzłów) z pominięciem odcinków z `blocked`
    /// (w obu kierunkach). Brak trasy (także zły indeks węzła) to `None`.
    pub fn route(&self, from: u32, to: u32, blocked: &HashSet<u32>) -> Option<Route> {
        let n = self.nodes.len() as u32;
        if from >= n || to >= n {
            return None;
        }
        let mut targets = vec![false; n as usize];
        targets[to as usize] = true;
        let (dist, pred) = self.search(from, &self.mask(blocked), &targets, 1);
        if dist[to as usize] == u32::MAX {
            return None;
        }
        let mut edges = Vec::new();
        let mut path = vec![to];
        let mut cur = to;
        while cur != from {
            let eid = pred[cur as usize];
            let e = self.edges[eid as usize];
            cur = if e.b == cur { e.a } else { e.b };
            edges.push(eid);
            path.push(cur);
        }
        edges.reverse();
        path.reverse();
        let meters = edges.iter().map(|&e| self.edges[e as usize].len_m as u32).sum();
        let line = path.iter().map(|&p| self.node_pos(p)).collect();
        Some(Route { secs: dist[to as usize], meters, edges, line })
    }

    /// Trasa między punktami (lat, lon): przyciąga oba do najbliższych węzłów.
    pub fn route_between_points(
        &self,
        from: (f64, f64),
        to: (f64, f64),
        blocked: &HashSet<u32>,
    ) -> Option<Route> {
        self.route(self.nearest_node(from.0, from.1), self.nearest_node(to.0, to.1), blocked)
    }

    /// Macierz czasów przejazdu w sekundach; `u32::MAX` = brak przejazdu.
    /// Jeden Dijkstra na źródło, źródła rozdzielone na wątki.
    pub fn matrix(&self, nodes: &[u32], blocked: &HashSet<u32>) -> Vec<Vec<u32>> {
        let n = self.nodes.len();
        let k = nodes.len();
        let mut targets = vec![false; n];
        let mut distinct = 0;
        for &t in nodes {
            if (t as usize) < n && !targets[t as usize] {
                targets[t as usize] = true;
                distinct += 1;
            }
        }
        let mask = self.mask(blocked);
        let row = |i: usize| -> Vec<u32> {
            let s = nodes[i];
            if s as usize >= n {
                return vec![u32::MAX; k];
            }
            let (dist, _) = self.search(s, &mask, &targets, distinct);
            nodes.iter().map(|&t| if (t as usize) < n { dist[t as usize] } else { u32::MAX }).collect()
        };
        let threads = std::thread::available_parallelism().map_or(1, |p| p.get()).min(k);
        if threads <= 1 {
            return (0..k).map(row).collect();
        }
        let mut out: Vec<Vec<u32>> = vec![Vec::new(); k];
        let chunk = k.div_ceil(threads);
        std::thread::scope(|sc| {
            for (ci, part) in out.chunks_mut(chunk).enumerate() {
                let row = &row;
                sc.spawn(move || {
                    for (j, slot) in part.iter_mut().enumerate() {
                        *slot = row(ci * chunk + j);
                    }
                });
            }
        });
        out
    }
}

#[cfg(test)]
mod tests;
