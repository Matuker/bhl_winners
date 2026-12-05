//! Budowa grafu z odpowiedzi Overpass API (JSON).

use crate::szg::{haversine_m, Edge, Graph, Node};
use serde::Deserialize;
use std::collections::HashMap;

#[derive(Deserialize)]
pub struct Overpass {
    pub elements: Vec<Element>,
}

#[derive(Deserialize)]
pub struct Element {
    #[serde(rename = "type")]
    pub kind: String,
    pub id: i64,
    #[serde(default)]
    pub lat: f64,
    #[serde(default)]
    pub lon: f64,
    #[serde(default)]
    pub nodes: Vec<i64>,
    #[serde(default)]
    pub tags: HashMap<String, String>,
}

/// Zapytanie Overpass dla bbox `min_lat,min_lon,max_lat,max_lon`.
pub fn query(bbox: [f64; 4]) -> String {
    format!(
        "[out:json][timeout:300];\n\
         way[\"highway\"~\"^(motorway|trunk|primary|secondary|tertiary|unclassified|residential)(_link)?$\"]({},{},{},{});\n\
         out body;\n>;\nout skel qt;\n",
        bbox[0], bbox[1], bbox[2], bbox[3]
    )
}

/// (klasa 0..6, domyślna prędkość km/h) dla wartości `highway`.
pub fn class_of(highway: &str) -> Option<(u8, u8)> {
    let base = highway.strip_suffix("_link").unwrap_or(highway);
    Some(match base {
        "motorway" => (0, 80),
        "trunk" => (1, 80),
        "primary" => (2, 50),
        "secondary" => (3, 50),
        "tertiary" => (4, 50),
        "unclassified" => (5, 30),
        "residential" => (6, 30),
        _ => return None,
    })
}

fn parse_maxspeed(v: &str) -> Option<u8> {
    let digits: String = v.trim().chars().take_while(|c| c.is_ascii_digit()).collect();
    let n: u32 = digits.parse().ok()?;
    if v.contains("mph") {
        return Some(((n as f64 * 1.609).round() as u32).clamp(5, 130) as u8);
    }
    if (5..=130).contains(&n) {
        Some(n as u8)
    } else {
        None
    }
}

/// Zwraca: None = dwukierunkowa, Some(true) = zgodnie z kolejnością węzłów, Some(false) = odwrotnie.
fn oneway_dir(tags: &HashMap<String, String>, highway: &str) -> Option<bool> {
    match tags.get("oneway").map(|s| s.as_str()) {
        Some("yes") | Some("true") | Some("1") => return Some(true),
        Some("-1") | Some("reverse") => return Some(false),
        Some("no") | Some("false") | Some("0") => return None,
        _ => {}
    }
    let junction = tags.get("junction").map(|s| s.as_str());
    if junction == Some("roundabout") || junction == Some("circular") || highway == "motorway" {
        return Some(true);
    }
    None
}

pub struct BuildStats {
    pub ways: usize,
    pub nodes_before: usize,
    pub edges_before: usize,
}

pub fn build_graph(data: &Overpass, bbox: [f64; 4]) -> (Graph, BuildStats) {
    let mut coords: HashMap<i64, (f64, f64)> = HashMap::new();
    for e in &data.elements {
        if e.kind == "node" {
            coords.insert(e.id, (e.lat, e.lon));
        }
    }
    let mut index: HashMap<i64, u32> = HashMap::new();
    let mut nodes: Vec<Node> = Vec::new();
    let mut edges: Vec<Edge> = Vec::new();
    let mut ways = 0;

    for w in data.elements.iter().filter(|e| e.kind == "way") {
        let Some(hw) = w.tags.get("highway") else { continue };
        let Some((class, default_speed)) = class_of(hw) else { continue };
        if matches!(w.tags.get("access").map(|s| s.as_str()), Some("no") | Some("private")) {
            continue;
        }
        ways += 1;
        let speed = w.tags.get("maxspeed").and_then(|v| parse_maxspeed(v)).unwrap_or(default_speed);
        let base = hw.strip_suffix("_link").unwrap_or(hw);
        let dir = oneway_dir(&w.tags, base);
        let bridge = w.tags.get("bridge").map(|b| b != "no").unwrap_or(false);
        let flags = Edge::make_flags(dir.is_some(), class, bridge);

        let mut idx_of = |id: i64, nodes: &mut Vec<Node>| -> Option<u32> {
            let (lat, lon) = *coords.get(&id)?;
            Some(*index.entry(id).or_insert_with(|| {
                nodes.push(Node {
                    lat_e6: (lat * 1e6).round() as i32,
                    lon_e6: (lon * 1e6).round() as i32,
                });
                (nodes.len() - 1) as u32
            }))
        };

        for pair in w.nodes.windows(2) {
            if pair[0] == pair[1] {
                continue;
            }
            let (Some(&(la, lo)), Some(&(lb, lob))) = (coords.get(&pair[0]), coords.get(&pair[1])) else {
                continue;
            };
            let len = haversine_m(la, lo, lb, lob).round().clamp(1.0, u16::MAX as f64) as u16;
            let a = idx_of(pair[0], &mut nodes).unwrap();
            let b = idx_of(pair[1], &mut nodes).unwrap();
            let (a, b) = if dir == Some(false) { (b, a) } else { (a, b) };
            edges.push(Edge { a, b, len_m: len, speed_kmh: speed, flags });
        }
    }

    let stats = BuildStats { ways, nodes_before: nodes.len(), edges_before: edges.len() };
    let g = largest_component(nodes, edges, bbox);
    (g, stats)
}

fn largest_component(nodes: Vec<Node>, edges: Vec<Edge>, bbox: [f64; 4]) -> Graph {
    // Największa SILNIE spójna składowa (z uwzględnieniem jednokierunkowości):
    // odcinki z węzłem poza nią odpadają, węzły i odcinki są przenumerowane.
    let full = Graph { bbox: [0; 4], nodes, edges };
    let comp = full.scc_ids();
    let (nodes, edges) = (full.nodes, full.edges);
    let mut size: HashMap<usize, usize> = HashMap::new();
    for &c in &comp {
        *size.entry(c).or_default() += 1;
    }
    let best = size.iter().max_by_key(|(c, s)| (**s, std::cmp::Reverse(**c))).map(|(c, _)| *c);
    let mut remap = vec![u32::MAX; nodes.len()];
    let mut out_nodes = Vec::new();
    for (i, n) in nodes.iter().enumerate() {
        if Some(comp[i]) == best {
            remap[i] = out_nodes.len() as u32;
            out_nodes.push(*n);
        }
    }
    let out_edges = edges
        .iter()
        .filter(|e| remap[e.a as usize] != u32::MAX && remap[e.b as usize] != u32::MAX)
        .map(|e| Edge { a: remap[e.a as usize], b: remap[e.b as usize], ..*e })
        .collect();
    Graph {
        bbox: [
            (bbox[0] * 1e6).round() as i32,
            (bbox[1] * 1e6).round() as i32,
            (bbox[2] * 1e6).round() as i32,
            (bbox[3] * 1e6).round() as i32,
        ],
        nodes: out_nodes,
        edges: out_edges,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn parse(s: &str) -> Overpass {
        serde_json::from_str(s).unwrap()
    }

    const BOX: [f64; 4] = [52.0, 21.0, 52.1, 21.1];

    #[test]
    fn jednokierunkowosc_i_most_i_odwrocenie() {
        let d = parse(
            r#"{"elements":[
            {"type":"node","id":1,"lat":52.0,"lon":21.0},
            {"type":"node","id":2,"lat":52.001,"lon":21.0},
            {"type":"node","id":3,"lat":52.002,"lon":21.0},
            {"type":"way","id":10,"nodes":[1,2],"tags":{"highway":"primary","oneway":"yes","bridge":"viaduct"}},
            {"type":"way","id":11,"nodes":[2,3],"tags":{"highway":"residential","oneway":"-1","maxspeed":"20"}},
            {"type":"way","id":12,"nodes":[2,1],"tags":{"highway":"residential"}},
            {"type":"way","id":13,"nodes":[2,3],"tags":{"highway":"residential"}}
            ]}"#,
        );
        let (g, _) = build_graph(&d, BOX);
        assert_eq!(g.nodes.len(), 3);
        assert_eq!(g.edges.len(), 4);
        let e0 = g.edges[0];
        assert!(e0.oneway() && e0.bridge());
        assert_eq!((e0.a, e0.b), (0, 1));
        assert_eq!(e0.class(), 2);
        assert_eq!(e0.speed_kmh, 50);
        assert!((110..=112).contains(&e0.len_m));
        let e1 = g.edges[1];
        assert!(e1.oneway() && !e1.bridge());
        assert_eq!((e1.a, e1.b), (2, 1)); // oneway=-1 odwraca kierunek
        assert_eq!(e1.speed_kmh, 20);
        assert_eq!(e1.class(), 6);
    }

    #[test]
    fn rondo_i_autostrada_domyslnie_jednokierunkowe_a_link_dziedziczy_klase() {
        let d = parse(
            r#"{"elements":[
            {"type":"node","id":1,"lat":52.0,"lon":21.0},
            {"type":"node","id":2,"lat":52.001,"lon":21.0},
            {"type":"node","id":3,"lat":52.002,"lon":21.0},
            {"type":"way","id":10,"nodes":[1,2],"tags":{"highway":"tertiary","junction":"roundabout"}},
            {"type":"way","id":11,"nodes":[2,3],"tags":{"highway":"trunk_link"}},
            {"type":"way","id":12,"nodes":[2,1],"tags":{"highway":"residential"}}
            ]}"#,
        );
        let (g, _) = build_graph(&d, BOX);
        assert!(g.edges[0].oneway());
        assert!(!g.edges[1].oneway());
        assert_eq!(g.edges[1].class(), 1);
        assert_eq!(g.edges[1].speed_kmh, 80);
    }

    #[test]
    fn zostaje_najwieksza_skladowa() {
        let d = parse(
            r#"{"elements":[
            {"type":"node","id":1,"lat":52.0,"lon":21.0},
            {"type":"node","id":2,"lat":52.001,"lon":21.0},
            {"type":"node","id":3,"lat":52.002,"lon":21.0},
            {"type":"node","id":7,"lat":52.05,"lon":21.05},
            {"type":"node","id":8,"lat":52.051,"lon":21.05},
            {"type":"way","id":10,"nodes":[1,2,3],"tags":{"highway":"residential"}},
            {"type":"way","id":11,"nodes":[7,8],"tags":{"highway":"residential"}}
            ]}"#,
        );
        let (g, st) = build_graph(&d, BOX);
        assert_eq!(st.nodes_before, 5);
        assert_eq!(g.nodes.len(), 3);
        assert_eq!(g.edges.len(), 2);
        assert_eq!(g.components(), 1);
    }

    #[test]
    fn pomija_dostep_prywatny_i_nieznane_klasy() {
        let d = parse(
            r#"{"elements":[
            {"type":"node","id":1,"lat":52.0,"lon":21.0},
            {"type":"node","id":2,"lat":52.001,"lon":21.0},
            {"type":"way","id":10,"nodes":[1,2],"tags":{"highway":"service"}},
            {"type":"way","id":11,"nodes":[1,2],"tags":{"highway":"residential","access":"private"}}
            ]}"#,
        );
        let (g, _) = build_graph(&d, BOX);
        assert!(g.edges.is_empty());
    }

    #[test]
    fn maxspeed() {
        assert_eq!(parse_maxspeed("40"), Some(40));
        assert_eq!(parse_maxspeed("30 mph"), Some(48));
        assert_eq!(parse_maxspeed("walk"), None);
    }
}
