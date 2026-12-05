//! Testy „po oddaniu” sz-routing na prawdziwym grafie `data/graph/warszawa.szg` (spec 06 §2–3, 10 §2).

use std::collections::HashSet;
use std::path::{Path, PathBuf};
use std::time::Instant;

use serde_json::Value;
use sz_routing::Graph;

fn root() -> PathBuf {
    Path::new(env!("CARGO_MANIFEST_DIR")).join("../../..")
}
fn bytes() -> Vec<u8> {
    std::fs::read(root().join("data/graph/warszawa.szg")).expect("brak data/graph/warszawa.szg")
}
fn graph() -> Graph {
    Graph::load(&bytes()).expect("wczytanie warszawa.szg")
}
/// (id, nazwa, lat, lon) punktów scenariusza.
fn sites() -> Vec<(u64, String, f64, f64)> {
    let s: Value = serde_json::from_slice(&std::fs::read(root().join("data/scenario/warszawa.json")).unwrap()).unwrap();
    s["sites"]
        .as_array()
        .unwrap()
        .iter()
        .map(|x| {
            (
                x["id"].as_u64().unwrap(),
                x["name"].as_str().unwrap().to_string(),
                x["lat"].as_f64().unwrap(),
                x["lon"].as_f64().unwrap(),
            )
        })
        .collect()
}
fn site_node(g: &Graph, name_prefix: &str) -> u32 {
    let s = sites().into_iter().find(|s| s.1.starts_with(name_prefix)).unwrap();
    g.nearest_node(s.2, s.3)
}
fn none() -> HashSet<u32> {
    HashSet::new()
}

#[test]
fn wczytanie_i_parametry_grafu() {
    let b = bytes();
    let g = Graph::load(&b).unwrap();
    assert!(g.node_count() >= 10_000 && g.node_count() <= 100_000, "węzłów: {}", g.node_count());
    assert!(g.edge_count() >= g.node_count() / 2, "odcinków: {}", g.edge_count());
    let (min_lat, min_lon, max_lat, max_lon) = g.bbox();
    assert!(min_lat < max_lat && min_lon < max_lon);
    assert!((min_lat - 52.185).abs() < 0.01 && (max_lat - 52.275).abs() < 0.01);
    assert!((min_lon - 20.94).abs() < 0.01 && (max_lon - 21.09).abs() < 0.01);
    assert_eq!(g.to_bytes(), b, "zapis po wczytaniu ma być identyczny");
    assert!((0..g.edge_count() as u32).any(|e| g.edge_is_bridge(e)));
}

#[test]
fn jedna_skladowa_osiagalnosci_miedzy_punktami_scenariusza() {
    let g = graph();
    let nodes: Vec<u32> = sites().iter().map(|s| g.nearest_node(s.2, s.3)).collect();
    assert_eq!(nodes.len(), 11);
    let m = g.matrix(&nodes, &none());
    for (i, row) in m.iter().enumerate() {
        for (j, &v) in row.iter().enumerate() {
            assert_ne!(v, u32::MAX, "brak trasy {i}->{j} (punkty scenariusza)");
            if i == j {
                assert_eq!(v, 0);
            }
        }
    }
}

#[test]
fn caly_graf_jest_jedna_skladowa_przy_jezdzie_w_obie_strony() {
    // spec 06 §2: narzędzie zostawia największą spójną składową.
    let g = graph();
    let n = g.node_count() as u64;
    let mut s = 1u64;
    let mut rnd = || {
        s = s.wrapping_mul(6364136223846793005).wrapping_add(1442695040888963407);
        ((s >> 33) % n) as u32
    };
    let probes: Vec<u32> = (0..30).map(|_| rnd()).collect();
    let m = g.matrix(&probes, &none());
    let bad = m.iter().flatten().filter(|&&v| v == u32::MAX).count();
    assert_eq!(bad, 0, "{bad} z {} par losowych węzłów bez trasy", probes.len() * probes.len());
}

#[test]
fn trasa_w1_odolany_do_szpitala_praskiego_przez_most() {
    let g = graph();
    let (from, to) = (site_node(&g, "W1 Odolany"), site_node(&g, "Szpital Praski"));
    let r = g.route(from, to, &none()).expect("trasa W1 -> Szpital Praski");
    assert!(r.edges.iter().any(|&e| g.edge_is_bridge(e)), "trasa nie przechodzi przez odcinek z flagą mostu");
    assert!(r.secs >= 8 * 60 && r.secs <= 15 * 60, "czas {} s poza 8–15 min", r.secs);
    let sum: u32 = r.edges.iter().map(|&e| g.edge(e).secs()).sum();
    assert_eq!(sum, r.secs);
    assert_eq!(r.line.len(), r.edges.len() + 1);
    assert_eq!(r.line[0], g.node_pos(from));
    assert_eq!(*r.line.last().unwrap(), g.node_pos(to));
    let meters: u32 = r.edges.iter().map(|&e| g.edge(e).len_m as u32).sum();
    assert_eq!(meters, r.meters);
    let mut cur = from;
    for &e in &r.edges {
        let ed = g.edge(e);
        assert!(ed.a == cur || ed.b == cur, "nieciągła trasa przy odcinku {e}");
        if ed.flags & 1 != 0 {
            assert_eq!(ed.a, cur, "odcinek jednokierunkowy {e} przejechany pod prąd");
        }
        cur = if ed.a == cur { ed.b } else { ed.a };
    }
    assert_eq!(cur, to);
}

#[test]
fn zablokowanie_mostow_trasy_daje_inna_dluzsza_trase() {
    let g = graph();
    let (from, to) = (site_node(&g, "W1 Odolany"), site_node(&g, "Szpital Praski"));
    let base = g.route(from, to, &none()).unwrap();
    let mosty: HashSet<u32> = base.edges.iter().copied().filter(|&e| g.edge_is_bridge(e)).collect();
    assert!(!mosty.is_empty());
    let alt = g.route(from, to, &mosty).expect("po zablokowaniu mostów trasy powinien istnieć objazd (inny most)");
    assert!(alt.secs > base.secs, "objazd {} s nie jest dłuższy niż {} s", alt.secs, base.secs);
    assert!(alt.edges.iter().all(|e| !mosty.contains(e)));
    assert_ne!(alt.edges, base.edges);
}

#[test]
fn zablokowanie_wszystkich_mostow_nie_panikuje() {
    let g = graph();
    let all: HashSet<u32> = (0..g.edge_count() as u32).filter(|&e| g.edge_is_bridge(e)).collect();
    let (from, to) = (site_node(&g, "W1 Odolany"), site_node(&g, "Szpital Praski"));
    // Wynik to None albo Some (jeśli graf ma przeprawy bez flagi mostu); nie może być paniki,
    // a macierz musi być spójna z trasą.
    let r = g.route(from, to, &all);
    let m = g.matrix(&[from, to], &all);
    assert_eq!(m[0][1], r.map_or(u32::MAX, |r| r.secs));
}

#[test]
fn zgodnosc_z_wektorem_routing_pairs() {
    let g = graph();
    let v: Value =
        serde_json::from_slice(&std::fs::read(root().join("testdata/vectors/routing_pairs.json")).unwrap()).unwrap();
    let pairs = v["pairs"].as_array().unwrap();
    assert_eq!(pairs.len(), 20);
    for (i, p) in pairs.iter().enumerate() {
        let (fl, fo) = (p["from"]["lat"].as_f64().unwrap(), p["from"]["lon"].as_f64().unwrap());
        let (tl, to_) = (p["to"]["lat"].as_f64().unwrap(), p["to"]["lon"].as_f64().unwrap());
        let from = g.nearest_node(fl, fo);
        let to = g.nearest_node(tl, to_);
        assert_eq!(from as u64, p["from_node"].as_u64().unwrap(), "para {i}: from_node");
        assert_eq!(to as u64, p["to_node"].as_u64().unwrap(), "para {i}: to_node");
        let blocked: HashSet<u32> =
            p["blocked"].as_array().unwrap().iter().map(|x| x.as_u64().unwrap() as u32).collect();
        let r = g.route(from, to, &blocked);
        match p["secs"].as_u64() {
            Some(secs) => {
                let r = r.unwrap_or_else(|| panic!("para {i}: wektor ma trasę, kod nie"));
                assert_eq!(r.secs as u64, secs, "para {i}: secs");
                assert_eq!(r.meters as u64, p["meters"].as_u64().unwrap(), "para {i}: meters");
            }
            None => assert!(r.is_none(), "para {i}: wektor bez trasy, kod ma"),
        }
    }
}

#[test]
fn wektor_bez_blokad_nie_ma_par_bez_trasy() {
    // W grafie o jednej składowej trasa bez blokad zawsze istnieje; `secs = null` przy
    // `blocked = []` oznaczałoby niespójny graf albo zły wektor (Dart nie sprawdzi wtedy nic).
    let v: Value =
        serde_json::from_slice(&std::fs::read(root().join("testdata/vectors/routing_pairs.json")).unwrap()).unwrap();
    for (i, p) in v["pairs"].as_array().unwrap().iter().enumerate() {
        if p["blocked"].as_array().unwrap().is_empty() {
            assert!(!p["secs"].is_null(), "para {i} bez blokad ma secs = null");
        }
    }
}

#[test]
fn macierz_11_punktow_w_rozsadnym_czasie() {
    let g = graph();
    let nodes: Vec<u32> = sites().iter().map(|s| g.nearest_node(s.2, s.3)).collect();
    let t = Instant::now();
    let m = g.matrix(&nodes, &none());
    let el = t.elapsed();
    println!("macierz 11x11 na warszawa.szg: {el:?}");
    assert!(el.as_secs_f64() < 5.0, "macierz 11x11 zajęła {el:?}");
    for (i, &s) in nodes.iter().enumerate() {
        for (j, &t) in nodes.iter().enumerate() {
            assert_eq!(m[i][j], g.route(s, t, &none()).map_or(u32::MAX, |r| r.secs), "{i}->{j}");
        }
    }
}

#[test]
fn nearest_edge_na_prawdziwym_grafie_srodek_odcinka() {
    let g = graph();
    let mut zle = Vec::new();
    let mut total = 0;
    for e in (0..g.edge_count() as u32).step_by(53) {
        total += 1;
        let [a, b] = g.edge_line(e);
        let (lat, lon) = ((a.0 + b.0) / 2.0, (a.1 + b.1) / 2.0);
        let got = g.nearest_edge(lat, lon);
        // dopuszczalny inny odcinek, na którym środek też leży (nakładające się odcinki)
        let [c, d] = g.edge_line(got);
        let cos = lat.to_radians().cos();
        let (ax, ay) = ((c.1 - lon) * 111_194.9 * cos, (c.0 - lat) * 111_194.9);
        let (bx, by) = ((d.1 - lon) * 111_194.9 * cos, (d.0 - lat) * 111_194.9);
        let (vx, vy) = (bx - ax, by - ay);
        let l2 = vx * vx + vy * vy;
        let t = if l2 == 0.0 { 0.0 } else { (-(ax * vx + ay * vy) / l2).clamp(0.0, 1.0) };
        let dist = ((ax + t * vx).powi(2) + (ay + t * vy).powi(2)).sqrt();
        if got != e && dist >= 1.0 {
            zle.push((e, got));
        }
    }
    assert!(zle.is_empty(), "{} z {total} środków dało inny, odległy odcinek: {:?}", zle.len(), &zle[..zle.len().min(5)]);
}

#[test]
fn load_prawdziwego_pliku_obcietego_i_zepsutego_to_blad() {
    let b = bytes();
    for len in [0usize, 1, 3, 4, 27, 28, 29, 35, 36, 1000, b.len() / 2, b.len() - 12, b.len() - 1] {
        assert!(Graph::load(&b[..len]).is_err(), "obcięcie do {len} B nie dało błędu");
    }
    let mut d = b.clone();
    d.push(7);
    assert!(Graph::load(&d).is_err());
    let mut x = b.clone();
    x[0] = b'Z';
    assert!(Graph::load(&x).is_err());
    let mut x = b.clone();
    let at = b.len() - 12;
    x[at..at + 4].copy_from_slice(&u32::MAX.to_le_bytes());
    assert!(Graph::load(&x).is_err());
    let mut x = b.clone();
    let n = u32::from_le_bytes(x[4..8].try_into().unwrap()) + 1;
    x[4..8].copy_from_slice(&n.to_le_bytes());
    assert!(Graph::load(&x).is_err());
}
