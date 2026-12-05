//! Format binarny `SZG1` (docs/spec/06-trasy-i-mapy.md, sekcja 2). Little endian.

use std::io::{self, Read, Write};

pub const MAGIC: &[u8; 4] = b"SZG1";
pub const HEADER_LEN: usize = 28;
pub const NODE_LEN: usize = 8;
pub const EDGE_LEN: usize = 12;

pub const FLAG_ONEWAY: u8 = 1;
pub const FLAG_BRIDGE: u8 = 1 << 4;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Node {
    pub lat_e6: i32,
    pub lon_e6: i32,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Edge {
    pub a: u32,
    pub b: u32,
    pub len_m: u16,
    pub speed_kmh: u8,
    pub flags: u8,
}

impl Edge {
    pub fn oneway(&self) -> bool {
        self.flags & FLAG_ONEWAY != 0
    }
    pub fn class(&self) -> u8 {
        (self.flags >> 1) & 0b111
    }
    pub fn bridge(&self) -> bool {
        self.flags & FLAG_BRIDGE != 0
    }
    pub fn make_flags(oneway: bool, class: u8, bridge: bool) -> u8 {
        (oneway as u8) | ((class & 0b111) << 1) | ((bridge as u8) << 4)
    }
    /// Czas przejazdu w sekundach, zaokrąglony w górę (używany przez serwer/testy).
    #[allow(dead_code)]
    pub fn travel_s(&self) -> u32 {
        let v = self.speed_kmh.max(1) as u64;
        ((self.len_m as u64 * 36 + v * 10 - 1) / (v * 10)) as u32
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Graph {
    /// min_lat, min_lon, max_lat, max_lon (stopnie × 10⁶)
    pub bbox: [i32; 4],
    pub nodes: Vec<Node>,
    pub edges: Vec<Edge>,
}

impl Graph {
    pub fn to_bytes(&self) -> Vec<u8> {
        let mut out = Vec::with_capacity(
            HEADER_LEN + self.nodes.len() * NODE_LEN + self.edges.len() * EDGE_LEN,
        );
        out.extend_from_slice(MAGIC);
        out.extend_from_slice(&(self.nodes.len() as u32).to_le_bytes());
        out.extend_from_slice(&(self.edges.len() as u32).to_le_bytes());
        for v in self.bbox {
            out.extend_from_slice(&v.to_le_bytes());
        }
        for n in &self.nodes {
            out.extend_from_slice(&n.lat_e6.to_le_bytes());
            out.extend_from_slice(&n.lon_e6.to_le_bytes());
        }
        for e in &self.edges {
            out.extend_from_slice(&e.a.to_le_bytes());
            out.extend_from_slice(&e.b.to_le_bytes());
            out.extend_from_slice(&e.len_m.to_le_bytes());
            out.push(e.speed_kmh);
            out.push(e.flags);
        }
        out
    }

    pub fn from_bytes(buf: &[u8]) -> io::Result<Graph> {
        let bad = |m: &str| io::Error::new(io::ErrorKind::InvalidData, m.to_string());
        if buf.len() < HEADER_LEN || &buf[0..4] != MAGIC {
            return Err(bad("brak nagłówka SZG1"));
        }
        let u32_at = |o: usize| u32::from_le_bytes(buf[o..o + 4].try_into().unwrap());
        let i32_at = |o: usize| i32::from_le_bytes(buf[o..o + 4].try_into().unwrap());
        let n = u32_at(4) as usize;
        let m = u32_at(8) as usize;
        let expected = HEADER_LEN + n * NODE_LEN + m * EDGE_LEN;
        if buf.len() != expected {
            return Err(bad("rozmiar pliku niezgodny z nagłówkiem"));
        }
        let bbox = [i32_at(12), i32_at(16), i32_at(20), i32_at(24)];
        let mut nodes = Vec::with_capacity(n);
        for i in 0..n {
            let o = HEADER_LEN + i * NODE_LEN;
            nodes.push(Node { lat_e6: i32_at(o), lon_e6: i32_at(o + 4) });
        }
        let base = HEADER_LEN + n * NODE_LEN;
        let mut edges = Vec::with_capacity(m);
        for i in 0..m {
            let o = base + i * EDGE_LEN;
            let e = Edge {
                a: u32_at(o),
                b: u32_at(o + 4),
                len_m: u16::from_le_bytes([buf[o + 8], buf[o + 9]]),
                speed_kmh: buf[o + 10],
                flags: buf[o + 11],
            };
            if e.a as usize >= n || e.b as usize >= n {
                return Err(bad("odcinek wskazuje nieistniejący węzeł"));
            }
            edges.push(e);
        }
        Ok(Graph { bbox, nodes, edges })
    }

    #[allow(dead_code)]
    pub fn write<W: Write>(&self, mut w: W) -> io::Result<()> {
        w.write_all(&self.to_bytes())
    }

    #[allow(dead_code)]
    pub fn read<R: Read>(mut r: R) -> io::Result<Graph> {
        let mut buf = Vec::new();
        r.read_to_end(&mut buf)?;
        Graph::from_bytes(&buf)
    }

    /// Liczba składowych spójności (graf traktowany jako nieskierowany).
    pub fn components(&self) -> usize {
        self.component_ids().iter().copied().max().map(|m| m + 1).unwrap_or(0)
    }

    /// Numer składowej dla każdego węzła (numery od 0, bez przerw).
    pub fn component_ids(&self) -> Vec<usize> {
        let mut uf = UnionFind::new(self.nodes.len());
        for e in &self.edges {
            uf.union(e.a as usize, e.b as usize);
        }
        let mut ids = vec![usize::MAX; self.nodes.len()];
        let mut out = vec![0; self.nodes.len()];
        let mut next = 0;
        for i in 0..self.nodes.len() {
            let r = uf.find(i);
            if ids[r] == usize::MAX {
                ids[r] = next;
                next += 1;
            }
            out[i] = ids[r];
        }
        out
    }
}

pub struct UnionFind {
    p: Vec<usize>,
}

impl UnionFind {
    pub fn new(n: usize) -> Self {
        UnionFind { p: (0..n).collect() }
    }
    pub fn find(&mut self, mut x: usize) -> usize {
        while self.p[x] != x {
            self.p[x] = self.p[self.p[x]];
            x = self.p[x];
        }
        x
    }
    pub fn union(&mut self, a: usize, b: usize) {
        let (ra, rb) = (self.find(a), self.find(b));
        if ra != rb {
            self.p[ra] = rb;
        }
    }
}

/// Odległość w metrach (haversine).
pub fn haversine_m(lat1: f64, lon1: f64, lat2: f64, lon2: f64) -> f64 {
    const R: f64 = 6_371_000.0;
    let (p1, p2) = (lat1.to_radians(), lat2.to_radians());
    let dphi = p2 - p1;
    let dl = (lon2 - lon1).to_radians();
    let a = (dphi / 2.0).sin().powi(2) + p1.cos() * p2.cos() * (dl / 2.0).sin().powi(2);
    2.0 * R * a.sqrt().asin()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn small() -> Graph {
        Graph {
            bbox: [52_185_000, 20_940_000, 52_275_000, 21_090_000],
            nodes: vec![
                Node { lat_e6: 52_200_000, lon_e6: 21_000_000 },
                Node { lat_e6: 52_201_000, lon_e6: 21_000_000 },
                Node { lat_e6: 52_202_000, lon_e6: 21_001_000 },
                Node { lat_e6: 52_250_000, lon_e6: 21_050_000 },
            ],
            edges: vec![
                Edge { a: 0, b: 1, len_m: 111, speed_kmh: 50, flags: Edge::make_flags(false, 3, false) },
                Edge { a: 1, b: 2, len_m: 130, speed_kmh: 30, flags: Edge::make_flags(true, 6, true) },
            ],
        }
    }

    #[test]
    fn zapis_odczyt_zachowuje_graf() {
        let g = small();
        let bytes = g.to_bytes();
        assert_eq!(bytes.len(), 28 + 4 * 8 + 2 * 12);
        assert_eq!(&bytes[0..4], b"SZG1");
        assert_eq!(Graph::from_bytes(&bytes).unwrap(), g);
        let mut buf = Vec::new();
        g.write(&mut buf).unwrap();
        assert_eq!(Graph::read(&buf[..]).unwrap(), g);
    }

    #[test]
    fn uklad_bajtow_little_endian() {
        let bytes = small().to_bytes();
        assert_eq!(u32::from_le_bytes(bytes[4..8].try_into().unwrap()), 4);
        assert_eq!(u32::from_le_bytes(bytes[8..12].try_into().unwrap()), 2);
        assert_eq!(i32::from_le_bytes(bytes[12..16].try_into().unwrap()), 52_185_000);
        let e0 = 28 + 4 * 8;
        assert_eq!(u16::from_le_bytes(bytes[e0 + 8..e0 + 10].try_into().unwrap()), 111);
        assert_eq!(bytes[e0 + 10], 50);
    }

    #[test]
    fn flagi_jednokierunkowosc_klasa_most() {
        let g = Graph::from_bytes(&small().to_bytes()).unwrap();
        let (e0, e1) = (g.edges[0], g.edges[1]);
        assert!(!e0.oneway() && !e0.bridge());
        assert_eq!(e0.class(), 3);
        assert!(e1.oneway() && e1.bridge());
        assert_eq!(e1.class(), 6);
        assert_eq!(e1.flags, 0b1_1101);
    }

    #[test]
    fn czas_przejazdu_zaokraglany_w_gore() {
        let e = Edge { a: 0, b: 1, len_m: 100, speed_kmh: 50, flags: 0 };
        assert_eq!(e.travel_s(), 8); // 7,2 s
    }

    #[test]
    fn skladowe() {
        assert_eq!(small().components(), 2); // węzeł 3 jest osobno
    }

    #[test]
    fn odrzuca_uszkodzone() {
        let mut b = small().to_bytes();
        b[0] = b'X';
        assert!(Graph::from_bytes(&b).is_err());
        let b = small().to_bytes();
        assert!(Graph::from_bytes(&b[..b.len() - 1]).is_err());
    }

    #[test]
    fn haversine_stopien_szerokosci() {
        let d = haversine_m(52.0, 21.0, 53.0, 21.0);
        assert!((d - 111_195.0).abs() < 100.0);
    }
}
