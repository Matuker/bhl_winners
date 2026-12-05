//! Testy dymne sz-routing (pełne testy wg spec 10 pisze osobna paczka).

use std::collections::HashSet;
use std::time::Instant;

use super::*;

fn node(lat: f64, lon: f64) -> Node {
    Node { lat_e6: (lat * 1e6).round() as i32, lon_e6: (lon * 1e6).round() as i32 }
}

fn edge(a: u32, b: u32, len_m: u16, speed_kmh: u8, flags: u8) -> Edge {
    Edge { a, b, len_m, speed_kmh, flags }
}

/// Romb 0-1-3 (szybko, 100 s + 100 s) i 0-2-3 (wolno, 200 s + 200 s),
/// plus odcinek jednokierunkowy 4 → 5 oraz wyspa 6-7 bez połączenia.
fn small() -> Graph {
    let nodes = vec![
        node(52.2300, 21.0000), // 0
        node(52.2330, 21.0050), // 1
        node(52.2270, 21.0050), // 2
        node(52.2300, 21.0100), // 3
        node(52.2400, 21.0000), // 4
        node(52.2400, 21.0100), // 5
        node(52.2500, 21.0000), // 6
        node(52.2500, 21.0100), // 7
    ];
    let edges = vec![
        edge(0, 1, 1000, 36, 0),
        edge(1, 3, 1000, 36, FLAG_BRIDGE),
        edge(0, 2, 1000, 18, 0),
        edge(2, 3, 1000, 18, 0),
        edge(4, 5, 700, 50, FLAG_ONEWAY),
        edge(6, 7, 700, 50, 0),
    ];
    Graph::from_parts(nodes, edges).unwrap()
}

fn none() -> HashSet<u32> {
    HashSet::new()
}

#[test]
fn czas_odcinka_zaokragla_w_gore() {
    assert_eq!(edge(0, 1, 1000, 36, 0).secs(), 100);
    assert_eq!(edge(0, 1, 100, 50, 0).secs(), 8); // 7,2 s
    assert_eq!(edge(0, 1, 0, 50, 0).secs(), 0);
}

#[test]
fn trasa_na_malym_grafie() {
    let g = small();
    let r = g.route(0, 3, &none()).unwrap();
    assert_eq!((r.secs, r.meters), (200, 2000));
    assert_eq!(r.edges, vec![0, 1]);
    assert_eq!(r.line.len(), 3);
    assert_eq!(r.line[0], g.node_pos(0));
    let back = g.route(3, 0, &none()).unwrap();
    assert_eq!(back.edges, vec![1, 0]);
    let same = g.route(2, 2, &none()).unwrap();
    assert_eq!((same.secs, same.meters, same.edges.len()), (0, 0, 0));
}

#[test]
fn objazd_po_blokadzie_i_brak_trasy() {
    let g = small();
    let r = g.route(0, 3, &HashSet::from([1])).unwrap();
    assert_eq!((r.secs, r.edges), (400, vec![2, 3]));
    // blokada dotyczy obu kierunków
    let r = g.route(3, 0, &HashSet::from([1])).unwrap();
    assert_eq!(r.secs, 400);
    assert!(g.route(0, 3, &HashSet::from([1, 3])).is_none());
    assert!(g.route(0, 6, &none()).is_none());
    assert!(g.route(0, 99, &none()).is_none());
}

#[test]
fn jednokierunkowosc() {
    let g = small();
    assert_eq!(g.route(4, 5, &none()).unwrap().secs, 51); // 700 m / 50 km/h = 50,4 s
    assert!(g.route(5, 4, &none()).is_none());
    assert!(g.route(4, 5, &HashSet::from([4])).is_none());
}

#[test]
fn macierz_zgodna_z_trasami() {
    let g = small();
    let nodes = [0, 3, 2, 5, 6];
    let m = g.matrix(&nodes, &none());
    for (i, &a) in nodes.iter().enumerate() {
        for (j, &b) in nodes.iter().enumerate() {
            let want = g.route(a, b, &none()).map_or(u32::MAX, |r| r.secs);
            assert_eq!(m[i][j], want, "{a}->{b}");
        }
    }
    let m = g.matrix(&[0, 3], &HashSet::from([1, 3]));
    assert_eq!(m[0][1], u32::MAX);
    let m = g.matrix(&[0, 3], &HashSet::from([1]));
    assert_eq!(m[0][1], 400);
}

#[test]
fn najblizszy_wezel_i_odcinek() {
    let g = small();
    assert_eq!(g.nearest_node(52.2331, 21.0049), 1);
    assert_eq!(g.nearest_node(53.0, 22.0), 7); // daleko poza bbox: nadal wynik
    // środek odcinka 0-2
    assert_eq!(g.nearest_edge(52.2285, 21.0025), 2);
    // środek odcinka 1-3 (most)
    assert_eq!(g.nearest_edge(52.2315, 21.0075), 1);
    assert!(g.edge_is_bridge(1) && !g.edge_is_bridge(0));
    assert_eq!(g.edge_line(0), [g.node_pos(0), g.node_pos(1)]);
    let p = g.route_between_points((52.2301, 21.0001), (52.2299, 21.0099), &none()).unwrap();
    assert_eq!(p.secs, 200);
}

#[test]
fn nearest_zgodne_z_przegladem_liniowym() {
    let g = grid_graph(60, 60);
    let mut s = 12345u64;
    for _ in 0..300 {
        let lat = 52.2 + rnd(&mut s) * 0.07;
        let lon = 20.95 + rnd(&mut s) * 0.1;
        let want = (0..g.node_count() as u32)
            .min_by(|&a, &b| {
                let d = |i: u32| {
                    let p = g.node_pos(i);
                    let (dy, dx) = (p.0 - lat, (p.1 - lon) * lat.to_radians().cos());
                    dy * dy + dx * dx
                };
                d(a).partial_cmp(&d(b)).unwrap().then(a.cmp(&b))
            })
            .unwrap();
        let got = g.nearest_node(lat, lon);
        // porównanie po odległości (remisy i zaokrąglenia e6)
        let d = |i: u32| {
            let p = g.node_pos(i);
            ((p.0 - lat).powi(2) + ((p.1 - lon) * lat.to_radians().cos()).powi(2)).sqrt()
        };
        assert!((d(got) - d(want)).abs() < 1e-5, "{got} vs {want}");
    }
}

#[test]
fn zapis_i_odczyt_oraz_walidacja() {
    let g = small();
    let bytes = g.to_bytes();
    assert_eq!(bytes.len(), 28 + 8 * 8 + 12 * 6);
    let g2 = Graph::load(&bytes).unwrap();
    assert_eq!(g2.to_bytes(), bytes);
    assert_eq!(g2.route(0, 3, &none()).unwrap().secs, 200);
    assert!(Graph::load(&bytes[..bytes.len() - 1]).is_err());
    assert!(Graph::load(&bytes[..10]).is_err());
    let mut bad = bytes.clone();
    bad[0] = b'X';
    assert!(Graph::load(&bad).is_err());
    let mut bad = bytes.clone();
    bad[28 + 64] = 200; // węzeł a odcinka 0 poza zakresem
    assert!(Graph::load(&bad).is_err());
}

fn rnd(s: &mut u64) -> f64 {
    *s = s.wrapping_mul(6364136223846793005).wrapping_add(1442695040888963407);
    ((*s >> 33) as f64) / (1u64 << 31) as f64
}

/// Siatka syntetyczna w okolicy centrum Warszawy (odstęp ok. 100 m).
fn grid_graph(w: usize, h: usize) -> Graph {
    let mut nodes = Vec::new();
    for y in 0..h {
        for x in 0..w {
            nodes.push(node(52.2 + y as f64 * 0.0009, 20.95 + x as f64 * 0.00146));
        }
    }
    let id = |x: usize, y: usize| (y * w + x) as u32;
    let mut edges = Vec::new();
    for y in 0..h {
        for x in 0..w {
            let speed = [30u8, 50, 50, 80][(x * 7 + y * 13) % 4];
            if x + 1 < w {
                edges.push(edge(id(x, y), id(x + 1, y), 100, speed, 0));
            }
            if y + 1 < h {
                edges.push(edge(id(x, y), id(x, y + 1), 100, speed, 0));
            }
        }
    }
    Graph::from_parts(nodes, edges).unwrap()
}

/// Pomiar celu wydajności: 40 lokalizacji, graf ok. 50 tys. węzłów, cel ≤ 300 ms (release).
/// `cargo test -p sz-routing --release -- --ignored --nocapture macierz_40`
#[test]
#[ignore = "pomiar wydajności; uruchamiać z --release"]
fn macierz_40_na_50_tys_wezlow() {
    let g = grid_graph(224, 224);
    let mut s = 7u64;
    let nodes: Vec<u32> = (0..40).map(|_| (rnd(&mut s) * g.node_count() as f64) as u32).collect();
    let t = Instant::now();
    let m = g.matrix(&nodes, &none());
    let el = t.elapsed();
    println!("graf: {} węzłów, {} odcinków; macierz 40x40: {:?}", g.node_count(), g.edge_count(), el);
    assert!(m.iter().flatten().all(|&v| v != u32::MAX));
    if !cfg!(debug_assertions) {
        assert!(el.as_millis() <= 300, "macierz zbyt wolna: {el:?}");
    }
}

fn repo_root() -> std::path::PathBuf {
    std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../..")
}

/// Generator wektora `testdata/vectors/routing_pairs.json` (20 par na prawdziwym grafie).
/// `cd server && cargo test -p sz-routing -- --ignored --nocapture generuj_wektor_routing_pairs`
#[test]
#[ignore = "wymaga data/graph/warszawa.szg"]
fn generuj_wektor_routing_pairs() {
    use serde_json::json;
    let root = repo_root();
    let bytes = std::fs::read(root.join("data/graph/warszawa.szg")).expect("brak data/graph/warszawa.szg");
    let g = Graph::load(&bytes).unwrap();
    let r6 = |v: f64| (v * 1e6).round() / 1e6;
    let mut s = 20260101u64;
    let mut pairs = Vec::new();
    for i in 0..20 {
        // 0..10: dowolne punkty w bbox; 10..20: zachodni brzeg → wschodni (przez Wisłę)
        let (lat1, lon1, lat2, lon2) = if i < 10 {
            (
                52.185 + rnd(&mut s) * 0.09,
                20.94 + rnd(&mut s) * 0.15,
                52.185 + rnd(&mut s) * 0.09,
                20.94 + rnd(&mut s) * 0.15,
            )
        } else {
            let (w_lat, w_lon) = (52.20 + rnd(&mut s) * 0.06, 20.96 + rnd(&mut s) * 0.05);
            let (e_lat, e_lon) = (52.20 + rnd(&mut s) * 0.06, 21.06 + rnd(&mut s) * 0.025);
            if i % 2 == 0 { (w_lat, w_lon, e_lat, e_lon) } else { (e_lat, e_lon, w_lat, w_lon) }
        };
        let (lat1, lon1, lat2, lon2) = (r6(lat1), r6(lon1), r6(lat2), r6(lon2));
        let (from, to) = (g.nearest_node(lat1, lon1), g.nearest_node(lat2, lon2));
        let mut blocked: Vec<u32> = Vec::new();
        if i >= 10 {
            // 10..15: blokada jednego mostu z trasy; 15..20: dwóch kolejnych mostów
            let rounds = if i < 15 { 1 } else { 2 };
            for _ in 0..rounds {
                let set: HashSet<u32> = blocked.iter().copied().collect();
                let Some(r) = g.route(from, to, &set) else { break };
                match r.edges.iter().find(|&&e| g.edge_is_bridge(e)) {
                    Some(&e) => blocked.push(e),
                    None => break,
                }
            }
        }
        let set: HashSet<u32> = blocked.iter().copied().collect();
        let r = g.route(from, to, &set);
        pairs.push(json!({
            "from": {"lat": lat1, "lon": lon1}, "to": {"lat": lat2, "lon": lon2},
            "from_node": from, "to_node": to,
            "blocked": blocked,
            "secs": r.as_ref().map(|r| r.secs), "meters": r.as_ref().map(|r| r.meters),
        }));
    }
    let doc = json!({
        "comment": "Wektor zgodności routingu Rust ↔ Dart na data/graph/warszawa.szg. Punkt → nearest_node → trasa z blokadami; secs/meters null = brak trasy.",
        "pairs": pairs,
    });
    let out = root.join("testdata/vectors/routing_pairs.json");
    std::fs::create_dir_all(out.parent().unwrap()).unwrap();
    std::fs::write(&out, serde_json::to_string_pretty(&doc).unwrap() + "\n").unwrap();
    println!("zapisano {}", out.display());
}
