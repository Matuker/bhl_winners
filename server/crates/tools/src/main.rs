//! sz-tools: osm2graph, inspect, snap.

mod osm;
mod route;
mod scc;
mod szg;

use std::path::{Path, PathBuf};
use std::process::Command;
use szg::Graph;

fn main() {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let res = match args.first().map(|s| s.as_str()) {
        Some("osm2graph") => osm2graph(&args[1..]),
        Some("inspect") => inspect(&args[1..]),
        Some("snap") => snap(&args[1..]),
        _ => Err(USAGE.to_string()),
    };
    if let Err(e) = res {
        eprintln!("{e}");
        std::process::exit(1);
    }
}

const USAGE: &str = "użycie:
  sz-tools osm2graph --bbox MIN_LAT,MIN_LON,MAX_LAT,MAX_LON --out PLIK.szg [--overpass URL] [--cache KATALOG] [--refresh]
  sz-tools inspect PLIK.szg
  sz-tools snap --scenario SCENARIUSZ.json --graph PLIK.szg";

fn opt(args: &[String], name: &str) -> Option<String> {
    args.iter().position(|a| a == name).and_then(|i| args.get(i + 1)).cloned()
}

fn osm2graph(args: &[String]) -> Result<(), String> {
    let bbox_s = opt(args, "--bbox").ok_or("brak --bbox")?;
    let out = opt(args, "--out").ok_or("brak --out")?;
    let url = opt(args, "--overpass").unwrap_or_else(|| "https://overpass-api.de/api/interpreter".into());
    let cache_dir = opt(args, "--cache")
        .map(PathBuf::from)
        .unwrap_or_else(|| std::env::temp_dir().join("sztafeta-overpass"));
    let refresh = args.iter().any(|a| a == "--refresh");

    let b: Vec<f64> = bbox_s
        .split(',')
        .map(|s| s.trim().parse::<f64>().map_err(|e| format!("zły bbox: {e}")))
        .collect::<Result<_, _>>()?;
    if b.len() != 4 {
        return Err("bbox wymaga 4 liczb".into());
    }
    let bbox = [b[0], b[1], b[2], b[3]];

    std::fs::create_dir_all(&cache_dir).map_err(|e| e.to_string())?;
    let name = format!("overpass-{}.json", bbox_s.replace([',', '.'], "_"));
    let cache = cache_dir.join(name);
    if refresh || !cache.exists() || std::fs::metadata(&cache).map(|m| m.len()).unwrap_or(0) == 0 {
        let qfile = cache_dir.join("query.txt");
        std::fs::write(&qfile, osm::query(bbox)).map_err(|e| e.to_string())?;
        let tmp = cache.with_extension("part");
        eprintln!("pobieram z Overpass: {url}");
        let st = Command::new("curl")
            .args(["-sS", "-f", "--max-time", "600", "-A", "sz-tools/0.1 (hackathon SZTAFETA)"])
            .arg("--data-urlencode")
            .arg(format!("data@{}", qfile.display()))
            .arg("-o")
            .arg(&tmp)
            .arg(&url)
            .status()
            .map_err(|e| format!("nie uruchomiono curl: {e}"))?;
        if !st.success() {
            let _ = std::fs::remove_file(&tmp);
            return Err(format!("Overpass zwrócił błąd (curl: {st}); nic nie zapisano"));
        }
        std::fs::rename(&tmp, &cache).map_err(|e| e.to_string())?;
    } else {
        eprintln!("używam zapisanej odpowiedzi: {}", cache.display());
    }
    eprintln!("surowa odpowiedź: {} ({} B)", cache.display(), std::fs::metadata(&cache).map(|m| m.len()).unwrap_or(0));

    let raw = std::fs::read(&cache).map_err(|e| e.to_string())?;
    let data: osm::Overpass =
        serde_json::from_slice(&raw).map_err(|e| format!("odpowiedź Overpass nie jest poprawnym JSON (usuń {} lub użyj --refresh): {e}", cache.display()))?;
    let (g, st) = osm::build_graph(&data, bbox);
    eprintln!(
        "drogi: {}, przed wyborem składowej: {} węzłów, {} odcinków",
        st.ways, st.nodes_before, st.edges_before
    );
    if g.nodes.is_empty() {
        return Err("pusty graf".into());
    }
    if let Some(parent) = Path::new(&out).parent() {
        std::fs::create_dir_all(parent).map_err(|e| e.to_string())?;
    }
    std::fs::write(&out, g.to_bytes()).map_err(|e| e.to_string())?;
    print_inspect(&g, std::fs::metadata(&out).map(|m| m.len()).unwrap_or(0));
    Ok(())
}

fn load(path: &str) -> Result<(Graph, u64), String> {
    let bytes = std::fs::read(path).map_err(|e| format!("{path}: {e}"))?;
    let size = bytes.len() as u64;
    Ok((Graph::from_bytes(&bytes).map_err(|e| format!("{path}: {e}"))?, size))
}

fn print_inspect(g: &Graph, size: u64) {
    let bridges = g.edges.iter().filter(|e| e.bridge()).count();
    let oneway = g.edges.iter().filter(|e| e.oneway()).count();
    let mut by_class = [0usize; 8];
    for e in &g.edges {
        by_class[e.class() as usize] += 1;
    }
    println!("węzły: {}", g.nodes.len());
    println!("odcinki: {}", g.edges.len());
    println!("rozmiar: {} B ({:.2} MB)", size, size as f64 / 1e6);
    println!("odcinki-mosty: {bridges}");
    println!("odcinki jednokierunkowe: {oneway}");
    println!("odcinki wg klasy 0..6: {:?}", &by_class[..7]);
    println!("składowe (słabo spójne): {}", g.components());
    println!("składowe silnie spójne: {}", g.scc_count());
    let (no_out, no_in) = g.dead_ends();
    println!("węzły bez wyjścia: {no_out}, bez wejścia: {no_in}");
}

fn inspect(args: &[String]) -> Result<(), String> {
    let path = args.first().ok_or("brak pliku")?;
    let (g, size) = load(path)?;
    print_inspect(&g, size);
    Ok(())
}

fn snap(args: &[String]) -> Result<(), String> {
    let sc_path = opt(args, "--scenario").ok_or("brak --scenario")?;
    let gp = opt(args, "--graph").ok_or("brak --graph")?;
    let (g, _) = load(&gp)?;
    let sc: serde_json::Value =
        serde_json::from_slice(&std::fs::read(&sc_path).map_err(|e| format!("{sc_path}: {e}"))?)
            .map_err(|e| e.to_string())?;
    let sites = sc["sites"].as_array().ok_or("scenariusz bez sites")?;

    println!("punkt;id;odległość do najbliższego węzła [m];najbliższy węzeł (lat, lon)");
    let mut far = Vec::new();
    let mut snapped = std::collections::HashMap::new();
    for s in sites {
        let (name, id) = (s["name"].as_str().unwrap_or("?"), s["id"].as_i64().unwrap_or(0));
        let (lat, lon) = (s["lat"].as_f64().ok_or("brak lat")?, s["lon"].as_f64().ok_or("brak lon")?);
        let (ni, d) = route::nearest_node(&g, lat, lon).ok_or("pusty graf")?;
        let n = g.nodes[ni];
        let (nlat, nlon) = (n.lat_e6 as f64 / 1e6, n.lon_e6 as f64 / 1e6);
        println!("{name};{id};{d:.0};{nlat:.6}, {nlon:.6}");
        snapped.insert(id, ni);
        if d > 150.0 {
            far.push((name.to_string(), id, d, nlat, nlon));
        }
    }
    println!();
    if far.is_empty() {
        println!("Wszystkie punkty w promieniu 150 m od drogi.");
    } else {
        println!("Punkty dalej niż 150 m od drogi (propozycja poprawionych współrzędnych = najbliższy węzeł grafu):");
        for (name, id, d, la, lo) in &far {
            println!("  {name} (id {id}): {d:.0} m -> lat {la:.4}, lon {lo:.4}");
        }
    }

    // Kontrola trasy W1 Odolany -> Szpital Praski.
    let find = |name: &str| sites.iter().find(|s| s["name"].as_str() == Some(name)).and_then(|s| s["id"].as_i64());
    let (w1, hp) = (find("W1 Odolany").ok_or("brak W1")?, find("Szpital Praski").ok_or("brak szpitala")?);
    let r = route::dijkstra(&g, snapped[&w1], snapped[&hp], &[]);
    println!();
    match r {
        None => println!("Trasa W1 Odolany -> Szpital Praski: BRAK PRZEJAZDU"),
        Some(r) => {
            println!(
                "Trasa W1 Odolany -> Szpital Praski: {:.1} min ({:.0} s), {:.2} km, {} odcinków",
                r.seconds / 60.0,
                r.seconds,
                r.length_m as f64 / 1000.0,
                r.edges.len()
            );
            // serie kolejnych odcinków-mostów
            let mut runs: Vec<(usize, usize, u32)> = Vec::new(); // (pierwszy idx w trasie, ostatni, długość)
            for (k, &ei) in r.edges.iter().enumerate() {
                let e = g.edges[ei as usize];
                if e.bridge() {
                    match runs.last_mut() {
                        Some(last) if last.1 + 1 == k => {
                            last.1 = k;
                            last.2 += e.len_m as u32;
                        }
                        _ => runs.push((k, k, e.len_m as u32)),
                    }
                }
            }
            if runs.is_empty() {
                println!("Trasa NIE prowadzi przez odcinek-most.");
            }
            for (a, b, len) in runs {
                let ea = g.edges[r.edges[a] as usize];
                let eb = g.edges[r.edges[b] as usize];
                let (na, nb) = (g.nodes[ea.a as usize], g.nodes[eb.b as usize]);
                println!(
                    "Most: odcinki {}..{} (edge_id {}..{}), {} m, od {:.5},{:.5} do {:.5},{:.5}",
                    a,
                    b,
                    r.edges[a],
                    r.edges[b],
                    len,
                    na.lat_e6 as f64 / 1e6,
                    na.lon_e6 as f64 / 1e6,
                    nb.lat_e6 as f64 / 1e6,
                    nb.lon_e6 as f64 / 1e6
                );
            }
        }
    }
    Ok(())
}
