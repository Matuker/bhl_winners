//! Testy „po oddaniu” sz-routing na małym grafie, liczone ręcznie wg spec 06 §2–3 i 10 §2 (R5).

use std::collections::HashSet;

use sz_routing::{Edge, Graph, Node, FLAG_BRIDGE, FLAG_ONEWAY};

fn node(lat: f64, lon: f64) -> Node {
    Node { lat_e6: (lat * 1e6).round() as i32, lon_e6: (lon * 1e6).round() as i32 }
}
fn edge(a: u32, b: u32, len_m: u16, speed_kmh: u8, flags: u8) -> Edge {
    Edge { a, b, len_m, speed_kmh, flags }
}
fn set(v: &[u32]) -> HashSet<u32> {
    v.iter().copied().collect()
}

/// Zachód {0,1,2} — Wisła — wschód {3,4}.
/// e0: 0-1 (1000 m, 36 km/h = 100 s)         e1: 1-3 MOST (1000 m, 36 km/h = 100 s)
/// e2: 0-2 (1000 m, 18 km/h = 200 s)         e3: 2-3 MOST (1000 m, 18 km/h = 200 s)
/// e4: 3-4 (500 m, 36 km/h = 50 s)
/// e5: 6→5 jednokierunkowa (a=6, b=5; 700 m, 50 km/h: 700*36/500 = 50,4 -> 51 s)
fn graf() -> Graph {
    let nodes = vec![
        node(52.2300, 21.0000), // 0
        node(52.2330, 21.0050), // 1
        node(52.2270, 21.0050), // 2
        node(52.2300, 21.0100), // 3
        node(52.2300, 21.0150), // 4
        node(52.2400, 21.0000), // 5
        node(52.2400, 21.0100), // 6
        node(52.2600, 21.0000), // 7 (wyspa)
        node(52.2600, 21.0100), // 8 (wyspa)
    ];
    let edges = vec![
        edge(0, 1, 1000, 36, 0),
        edge(1, 3, 1000, 36, FLAG_BRIDGE),
        edge(0, 2, 1000, 18, 0),
        edge(2, 3, 1000, 18, FLAG_BRIDGE),
        edge(3, 4, 500, 36, 0),
        edge(6, 5, 700, 50, FLAG_ONEWAY),
        edge(7, 8, 700, 50, 0),
    ];
    Graph::from_parts(nodes, edges).unwrap()
}

#[test]
fn trasa_zgodna_z_recznym_rachunkiem() {
    let g = graf();
    let r = g.route(0, 4, &HashSet::new()).expect("trasa 0->4");
    assert_eq!(r.secs, 250); // 100 + 100 + 50
    assert_eq!(r.meters, 2500);
    assert_eq!(r.edges, vec![0, 1, 4]);
    assert_eq!(r.line.len(), 4);
    assert_eq!(r.line[0], g.node_pos(0));
    assert_eq!(r.line[3], g.node_pos(4));
    let back = g.route(4, 0, &HashSet::new()).unwrap();
    assert_eq!((back.secs, back.edges), (250, vec![4, 1, 0]));
}

#[test]
fn trasa_z_wezla_do_siebie_ma_zero() {
    let g = graf();
    let r = g.route(2, 2, &HashSet::new()).unwrap();
    assert_eq!((r.secs, r.meters), (0, 0));
    assert!(r.edges.is_empty());
}

#[test]
fn czas_odcinka_to_sufit_calkowity() {
    let nodes = vec![node(52.2, 21.0), node(52.2, 21.001), node(52.2, 21.002)];
    let g = Graph::from_parts(nodes, vec![edge(0, 1, 100, 50, 0), edge(1, 2, 1, 255, 0)]).unwrap();
    assert_eq!(g.route(0, 1, &HashSet::new()).unwrap().secs, 8); // 7,2 s
    assert_eq!(g.route(1, 2, &HashSet::new()).unwrap().secs, 1); // 0,014 s
    assert_eq!(graf().route(6, 5, &HashSet::new()).unwrap().secs, 51);
}

#[test]
fn skrajne_wartosci_nie_przepelniaja() {
    // 65535 m przy 1 km/h = 235926 s; łańcuch 1000 takich odcinków mieści się w u32.
    let mut nodes = Vec::new();
    let mut edges = Vec::new();
    for i in 0..=1000u32 {
        nodes.push(node(52.2, 21.0 + i as f64 * 1e-5));
        if i > 0 {
            edges.push(edge(i - 1, i, u16::MAX, 1, 0));
        }
    }
    let g = Graph::from_parts(nodes, edges).unwrap();
    let r = g.route(0, 1000, &HashSet::new()).unwrap();
    assert_eq!(r.secs, 235_926 * 1000);
    assert_eq!(r.meters, 65_535 * 1000);
}

#[test]
fn objazd_po_blokadzie_jedynej_najkrotszej() {
    let g = graf();
    let r = g.route(0, 4, &set(&[1])).expect("objazd istnieje");
    assert_eq!(r.secs, 450); // 200 + 200 + 50
    assert_eq!(r.edges, vec![2, 3, 4]);
}

#[test]
fn blokada_dziala_w_obu_kierunkach() {
    let g = graf();
    // odcinek 1 zapisany jako 1→3; blokada ma zadziałać także dla jazdy 3→1
    let w = g.route(4, 0, &set(&[1])).unwrap();
    assert_eq!(w.secs, 450);
    assert_eq!(w.edges, vec![4, 3, 2]);
    let e = g.route(0, 4, &set(&[0])).unwrap();
    assert!(!e.edges.contains(&0));
    assert_eq!(e.secs, 450);
}

#[test]
fn zablokowanie_wszystkich_mostow_to_brak_trasy_nie_panika() {
    let g = graf();
    let mosty: Vec<u32> = (0..g.edge_count() as u32).filter(|&e| g.edge_is_bridge(e)).collect();
    assert_eq!(mosty, vec![1, 3]);
    let b = set(&mosty);
    assert!(g.route(0, 4, &b).is_none());
    assert!(g.route(4, 2, &b).is_none());
    assert!(g.route_between_points((52.2300, 21.0), (52.2300, 21.015), &b).is_none());
    assert_eq!(g.route(0, 2, &b).unwrap().secs, 200);
    let m = g.matrix(&[0, 2, 3, 4], &b);
    assert_eq!(m[0][2], u32::MAX);
    assert_eq!(m[3][1], u32::MAX);
    assert_eq!(m[0][1], 200);
    assert_eq!(m[2][3], 50);
}

#[test]
fn jednokierunkowosc_a_do_b() {
    let g = graf();
    assert_eq!(g.route(6, 5, &HashSet::new()).unwrap().edges, vec![5]);
    assert!(g.route(5, 6, &HashSet::new()).is_none());
    let m = g.matrix(&[5, 6], &HashSet::new());
    assert_eq!(m[1][0], 51);
    assert_eq!(m[0][1], u32::MAX);
}

#[test]
fn jednokierunkowa_w_lancuchu() {
    let nodes = vec![node(52.20, 21.00), node(52.20, 21.01), node(52.20, 21.02)];
    let g = Graph::from_parts(nodes, vec![edge(0, 1, 500, 36, FLAG_ONEWAY), edge(1, 2, 500, 36, 0)]).unwrap();
    assert_eq!(g.route(0, 2, &HashSet::new()).unwrap().secs, 100);
    assert!(g.route(2, 0, &HashSet::new()).is_none());
    assert_eq!(g.route(2, 1, &HashSet::new()).unwrap().secs, 50);
}

#[test]
fn zle_indeksy_i_wyspa_to_brak_trasy() {
    let g = graf();
    assert!(g.route(0, 7, &HashSet::new()).is_none());
    assert!(g.route(0, 999, &HashSet::new()).is_none());
    assert!(g.route(999, 0, &HashSet::new()).is_none());
    assert_eq!(g.route(0, 4, &set(&[12345])).unwrap().secs, 250);
}

#[test]
fn macierz_zgodna_z_trasami_i_odporna_na_dziwne_wejscie() {
    let g = graf();
    let ids = [0u32, 3, 4, 2, 3, 999]; // duplikat i indeks spoza grafu
    for b in [HashSet::new(), set(&[1]), set(&[0, 3])] {
        let m = g.matrix(&ids, &b);
        assert_eq!(m.len(), ids.len());
        for (i, &s) in ids.iter().enumerate() {
            assert_eq!(m[i].len(), ids.len());
            for (j, &t) in ids.iter().enumerate() {
                let expect = g.route(s, t, &b).map_or(u32::MAX, |r| r.secs);
                assert_eq!(m[i][j], expect, "{s}->{t} blokady {b:?}");
            }
        }
    }
    assert!(g.matrix(&[], &HashSet::new()).is_empty());
    assert_eq!(g.matrix(&[1], &HashSet::new()), vec![vec![0]]);
}

#[test]
fn nearest_edge_srodek_odcinka_zwraca_ten_odcinek() {
    let g = graf();
    for id in 0..g.edge_count() as u32 {
        let [a, b] = g.edge_line(id);
        let (lat, lon) = ((a.0 + b.0) / 2.0, (a.1 + b.1) / 2.0);
        assert_eq!(g.nearest_edge(lat, lon), id, "środek odcinka {id}");
    }
}

#[test]
fn nearest_edge_dlugi_odcinek_przez_wiele_komorek() {
    // Odcinek 0-1 ma ok. 4,5 km (wiele komórek 200 m); krótki odcinek 2-3 leży przy jego początku.
    let nodes = vec![
        node(52.2000, 21.000),
        node(52.2000, 21.066),
        node(52.2010, 21.0001),
        node(52.2010, 21.0004),
    ];
    let g = Graph::from_parts(nodes, vec![edge(0, 1, 4500, 50, 0), edge(2, 3, 30, 50, 0)]).unwrap();
    assert_eq!(g.nearest_edge(52.2000, 21.033), 0);
    assert_eq!(g.nearest_edge(52.2001, 21.050), 0);
    assert_eq!(g.nearest_edge(52.2010, 21.0002), 1);
    for i in 0..400 {
        let lon = 21.0 + i as f64 * 0.00016;
        assert_eq!(g.nearest_edge(52.2000, lon), 0, "lon={lon}");
    }
}

fn dist_pt_seg(g: &Graph, id: u32, lat: f64, lon: f64) -> f64 {
    let cos = lat.to_radians().cos();
    let [a, b] = g.edge_line(id);
    let rel = |p: (f64, f64)| ((p.1 - lon) * 111_194.9 * cos, (p.0 - lat) * 111_194.9);
    let (ax, ay) = rel(a);
    let (bx, by) = rel(b);
    let (vx, vy) = (bx - ax, by - ay);
    let l2 = vx * vx + vy * vy;
    let t = if l2 == 0.0 { 0.0 } else { (-(ax * vx + ay * vy) / l2).clamp(0.0, 1.0) };
    ((ax + t * vx).powi(2) + (ay + t * vy).powi(2)).sqrt()
}

#[test]
fn nearest_zgodne_z_przegladem_liniowym_takze_poza_bbox() {
    let mut s = 12345u64;
    let mut rnd = move || {
        s = s.wrapping_mul(6364136223846793005).wrapping_add(1442695040888963407);
        ((s >> 33) as f64) / (1u64 << 31) as f64
    };
    let mut nodes = Vec::new();
    for _ in 0..300 {
        nodes.push(node(52.20 + rnd() * 0.03, 20.98 + rnd() * 0.06));
    }
    let mut edges = Vec::new();
    for _ in 0..400 {
        let a = (rnd() * 300.0) as u32;
        let b = (rnd() * 300.0) as u32;
        edges.push(edge(a, b, 100, 50, 0));
    }
    let g = Graph::from_parts(nodes, edges).unwrap();
    for _ in 0..600 {
        let (lat, lon) = (52.19 + rnd() * 0.05, 20.96 + rnd() * 0.10); // część poza bbox
        let got = g.nearest_edge(lat, lon);
        let best = (0..g.edge_count() as u32).map(|e| dist_pt_seg(&g, e, lat, lon)).fold(f64::MAX, f64::min);
        let d = dist_pt_seg(&g, got, lat, lon);
        assert!(d <= best + 0.5, "nearest_edge({lat},{lon}) = {got}: {d:.2} m, optimum {best:.2} m");

        let n = g.nearest_node(lat, lon);
        let cos = lat.to_radians().cos();
        let dn = |i: u32| {
            let p = g.node_pos(i);
            (((p.1 - lon) * 111_194.9 * cos).powi(2) + ((p.0 - lat) * 111_194.9).powi(2)).sqrt()
        };
        let bestn = (0..g.node_count() as u32).map(dn).fold(f64::MAX, f64::min);
        assert!(dn(n) <= bestn + 0.5, "nearest_node({lat},{lon})");
    }
}

#[test]
fn zdegenerowane_grafy_nie_panikuja() {
    let n = vec![node(52.2, 21.0), node(52.2, 21.0)];
    let g = Graph::from_parts(n, vec![edge(0, 1, 0, 50, 0), edge(1, 1, 10, 50, 0)]).unwrap();
    assert_eq!(g.route(0, 1, &HashSet::new()).unwrap().secs, 0);
    let _ = g.nearest_edge(52.2, 21.0);
    let _ = g.nearest_node(0.0, 0.0);
    let _ = g.nearest_edge(-33.0, 151.0);
    assert!(Graph::from_parts(vec![], vec![]).is_err());
    assert!(Graph::from_parts(vec![node(52.2, 21.0)], vec![]).is_err());
    assert!(Graph::from_parts(vec![node(52.2, 21.0)], vec![edge(0, 5, 1, 1, 0)]).is_err());
    assert!(Graph::from_parts(vec![node(52.2, 21.0), node(52.2, 21.1)], vec![edge(0, 1, 1, 0, 0)]).is_err());
}

#[test]
fn zapis_odczyt_zgodny_z_formatem_szg1() {
    let g = graf();
    let bytes = g.to_bytes();
    assert_eq!(&bytes[0..4], b"SZG1");
    assert_eq!(u32::from_le_bytes(bytes[4..8].try_into().unwrap()), 9);
    assert_eq!(u32::from_le_bytes(bytes[8..12].try_into().unwrap()), 7);
    assert_eq!(bytes.len(), 28 + 9 * 8 + 7 * 12);
    let at = 28 + 9 * 8;
    assert_eq!(&bytes[at..at + 12], &[0, 0, 0, 0, 1, 0, 0, 0, 0xE8, 0x03, 36, 0]);
    assert_eq!(bytes[at + 12 + 11], 16); // bit 4 = most
    assert_eq!(bytes[at + 5 * 12 + 11], 1); // bit 0 = jednokierunkowa
    let g2 = Graph::load(&bytes).unwrap();
    assert_eq!(g2.to_bytes(), bytes);
    assert_eq!(g2.route(0, 4, &set(&[1])).unwrap().secs, 450);
}

#[test]
fn load_odrzuca_zepsute_dane_bez_paniki() {
    let bytes = graf().to_bytes();
    for len in 0..bytes.len() {
        assert!(Graph::load(&bytes[..len]).is_err(), "obcięcie do {len} B");
    }
    let mut dluzszy = bytes.clone();
    dluzszy.push(0);
    assert!(Graph::load(&dluzszy).is_err());
    let mut b = bytes.clone();
    b[3] = b'2';
    assert!(Graph::load(&b).is_err());
    let mut b = bytes.clone();
    b[4..8].copy_from_slice(&u32::MAX.to_le_bytes());
    assert!(Graph::load(&b).is_err());
    let mut b = bytes.clone();
    b[8..12].copy_from_slice(&u32::MAX.to_le_bytes());
    assert!(Graph::load(&b).is_err());
    let mut b = vec![0u8; 28];
    b[0..4].copy_from_slice(b"SZG1");
    assert!(Graph::load(&b).is_err());
    let at = 28 + 9 * 8;
    let mut b = bytes.clone();
    b[at + 4..at + 8].copy_from_slice(&u32::MAX.to_le_bytes());
    assert!(Graph::load(&b).is_err());
    let mut b = bytes.clone();
    b[at + 10] = 0; // prędkość 0
    assert!(Graph::load(&b).is_err());
    let mut s = 99u64;
    for _ in 0..50 {
        let junk: Vec<u8> = (0..500)
            .map(|_| {
                s = s.wrapping_mul(6364136223846793005).wrapping_add(1);
                (s >> 56) as u8
            })
            .collect();
        assert!(Graph::load(&junk).is_err());
    }
}
