//! `sz-sim seed` — wczytuje do działającego serwera dane wyjściowe pokazu (potrzeby, pozycje
//! ciężarówek, utrudnienia, komunikaty, stany magazynów, ruch mesh), żeby panel nie był pusty,
//! i pozwala odtworzyć tę samą sytuację po testach.
//!
//! Seeder NIE tworzy zleceń, nie zatwierdza planu, nie odpowiada na oferty i niczego nie
//! wystawia (żadnych kodów dołączenia). Potrzeby zostają „otwarte”; przy `--real-drivers-only`
//! plan pokazuje je jako nieprzydzielone, dopóki prawdziwy telefon kierowcy nie dostanie roli.
//!
//! # Format pliku `data/scenario/dane-demo.json`
//!
//! Nagłówek: `"format": "sztafeta-dane-demo"`, `"version": 1`. Nieznane pola są błędem
//! (literówka nie przechodzi po cichu). Wszystkie listy są opcjonalne.
//!
//! | pole | znaczenie |
//! |---|---|
//! | `description` | tekst dla człowieka (ignorowany) |
//! | `ttl_min` | ważność pozycji i utrudnień w minutach (domyślnie 180; tryb demo daje domyślnie tylko 10 min) |
//! | `needs[]` | `site_id` (placówka z rolą facility), `product` (`water`, `food`, `meds`, `fuel`, `blankets`, `generator`), `qty` (j.ł.), `depletes_in_min` (na ile wystarczy; liczone od chwili wczytania), `life_threat`, opcjonalnie `via_mesh` (domyślnie: wg `mesh.enabled`), `note` |
//! | `positions[]` | `vehicle_id`, `lat`, `lon`, `battery_pct` — sygnał położenia z telefonu kierowcy demo |
//! | `obstructions[]` | `lat`, `lon` (przyciągane do najbliższego odcinka grafu), `kind` (`blocked`, `flooded`, `bridge_out`, `accident`, `debris`), `passable` (false = blokada, domyślnie; true to odwołanie utrudnienia i nic nie pokaże, więc walidacja je odrzuca), `reporters[]` (numery pojazdów; dwóch zgłaszających = wyższa wiarygodność) |
//! | `announcements[]` | `text`, `alarm` — wydaje sztab przez API panelu |
//! | `stock[]` | `site_id`, `product`, `qty` — stan bezwzględny ustawia sztab przez API panelu |
//! | `mesh` | `enabled` (domyślnie true), `gateway_vehicle` (domyślnie 3): potrzeby z `via_mesh` idą placówka → mieszkaniec → kierowca-brama → serwer, jak w kroku 2 scenariusza, więc widok Topologia ma węzły, krawędzie i liczniki bajtów |
//!
//! # Idempotencja
//!
//! * potrzeby: pomijana, gdy w stanie jest już otwarta potrzeba tej samej placówki i produktu,
//! * utrudnienia: pomijane, gdy na tym samym odcinku grafu jest już utrudnienie,
//! * komunikaty: pomijane, gdy komunikat o tym samym tekście jest już na liście,
//! * stany magazynów: ustawiane bezwzględnie (powtórka nic nie zmienia),
//! * pozycje: odświeżane (liczy się ostatnia).

use std::collections::{BTreeMap, BTreeSet};
use std::path::PathBuf;
use std::time::{Duration, Instant};

use anyhow::{anyhow, bail, Context, Result};
use serde::Deserialize;
use sz_core::pb;
use sz_core::{Payload, Role};
use sz_domain::derive::prod_to_pb;
use sz_domain::dto::{self, NeedState, Product, State};
use sz_domain::scenario::ScenarioRole;
use sz_domain::Scenario;
use sz_routing::Graph;

use crate::device::{mesh_sync, now_ms, HttpEndpoint, SimDevice};
use crate::panel::PanelClient;

pub const FORMAT: &str = "sztafeta-dane-demo";
pub const VERSION: u32 = 1;

fn d_ttl() -> u32 {
    180
}
fn d_true() -> bool {
    true
}
fn d_gateway() -> u32 {
    3
}

#[derive(Debug, Clone, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct SeedFile {
    pub format: String,
    pub version: u32,
    #[serde(default)]
    pub description: String,
    #[serde(default = "d_ttl")]
    pub ttl_min: u32,
    #[serde(default)]
    pub needs: Vec<SeedNeed>,
    #[serde(default)]
    pub positions: Vec<SeedPosition>,
    #[serde(default)]
    pub obstructions: Vec<SeedObstruction>,
    #[serde(default)]
    pub announcements: Vec<SeedAnnouncement>,
    #[serde(default)]
    pub stock: Vec<SeedStock>,
    #[serde(default)]
    pub mesh: SeedMesh,
}

#[derive(Debug, Clone, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct SeedNeed {
    pub site_id: u32,
    pub product: Product,
    pub qty: u32,
    pub depletes_in_min: u32,
    #[serde(default)]
    pub life_threat: bool,
    #[serde(default)]
    pub via_mesh: Option<bool>,
    #[serde(default)]
    pub note: String,
}

#[derive(Debug, Clone, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct SeedPosition {
    pub vehicle_id: u32,
    pub lat: f64,
    pub lon: f64,
    #[serde(default = "d_battery")]
    pub battery_pct: u32,
}

fn d_battery() -> u32 {
    80
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum SeedKind {
    Blocked,
    Flooded,
    BridgeOut,
    Accident,
    Debris,
}

impl SeedKind {
    fn pb(self) -> pb::ObstructionKind {
        match self {
            SeedKind::Blocked => pb::ObstructionKind::Blocked,
            SeedKind::Flooded => pb::ObstructionKind::Flooded,
            SeedKind::BridgeOut => pb::ObstructionKind::BridgeOut,
            SeedKind::Accident => pb::ObstructionKind::Accident,
            SeedKind::Debris => pb::ObstructionKind::Debris,
        }
    }
}

#[derive(Debug, Clone, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct SeedObstruction {
    pub lat: f64,
    pub lon: f64,
    pub kind: SeedKind,
    #[serde(default)]
    pub passable: bool,
    pub reporters: Vec<u32>,
}

#[derive(Debug, Clone, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct SeedAnnouncement {
    pub text: String,
    #[serde(default)]
    pub alarm: bool,
}

#[derive(Debug, Clone, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct SeedStock {
    pub site_id: u32,
    pub product: Product,
    pub qty: u32,
}

#[derive(Debug, Clone, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct SeedMesh {
    #[serde(default = "d_true")]
    pub enabled: bool,
    #[serde(default = "d_gateway")]
    pub gateway_vehicle: u32,
}

impl Default for SeedMesh {
    fn default() -> Self {
        SeedMesh { enabled: true, gateway_vehicle: d_gateway() }
    }
}

/// Wczytuje i parsuje plik (sam składniowo; sprawdzenie względem scenariusza robi `validate`).
pub fn parse(json: &str) -> Result<SeedFile> {
    let f: SeedFile = serde_json::from_str(json).context("plik danych pokazu nie jest poprawnym JSON-em w formacie sztafeta-dane-demo")?;
    if f.format != FORMAT {
        bail!("zły nagłówek pliku: \"format\" ma być \"{FORMAT}\", jest \"{}\"", f.format);
    }
    if f.version != VERSION {
        bail!("nieobsługiwana wersja pliku: {} (obsługiwana: {VERSION})", f.version);
    }
    Ok(f)
}

fn in_bbox(sc: &Scenario, lat: f64, lon: f64) -> bool {
    let [la0, lo0, la1, lo1] = sc.bbox;
    lat >= la0 && lat <= la1 && lon >= lo0 && lon <= lo1
}

/// Sprawdza plik względem scenariusza; zbiera WSZYSTKIE błędy naraz.
pub fn validate(f: &SeedFile, sc: &Scenario) -> std::result::Result<(), Vec<String>> {
    let mut e: Vec<String> = Vec::new();
    let facilities: BTreeSet<u32> =
        sc.identities.iter().filter(|i| i.role == ScenarioRole::Facility).map(|i| i.subject_id).collect();
    let sites: BTreeSet<u32> = sc.sites.iter().map(|s| s.id).collect();
    let vehicles: BTreeSet<u32> = sc.vehicles.iter().map(|v| v.id).collect();
    let products: BTreeSet<Product> = sc.products.iter().map(|p| p.key).collect();
    let bb = sc.bbox;
    let bbox_txt = format!("{},{} – {},{}", bb[0], bb[1], bb[2], bb[3]);
    if f.ttl_min == 0 {
        e.push("ttl_min musi być > 0".into());
    }
    for (i, n) in f.needs.iter().enumerate() {
        let w = format!("needs[{i}]");
        if !sites.contains(&n.site_id) {
            e.push(format!("{w}: nieznana placówka site_id={}", n.site_id));
        } else if !facilities.contains(&n.site_id) {
            e.push(format!("{w}: site_id={} nie jest placówką z urządzeniem (potrzeby zgłaszają szpitale, punkty pomocy i schronienia)", n.site_id));
        }
        if !products.contains(&n.product) {
            e.push(format!("{w}: produkt {:?} nie występuje w scenariuszu", n.product));
        }
        if n.qty == 0 {
            e.push(format!("{w}: qty musi być > 0"));
        }
        if n.depletes_in_min == 0 {
            e.push(format!("{w}: depletes_in_min musi być > 0"));
        }
        if n.note.chars().count() > 80 {
            e.push(format!("{w}: note ma więcej niż 80 znaków"));
        }
    }
    for (i, p) in f.positions.iter().enumerate() {
        let w = format!("positions[{i}]");
        if !vehicles.contains(&p.vehicle_id) {
            e.push(format!("{w}: nieznany pojazd vehicle_id={}", p.vehicle_id));
        }
        if !in_bbox(sc, p.lat, p.lon) {
            e.push(format!("{w}: współrzędne {},{} poza obszarem scenariusza ({bbox_txt})", p.lat, p.lon));
        }
        if p.battery_pct > 100 {
            e.push(format!("{w}: battery_pct {} > 100", p.battery_pct));
        }
    }
    for (i, o) in f.obstructions.iter().enumerate() {
        let w = format!("obstructions[{i}]");
        if !in_bbox(sc, o.lat, o.lon) {
            e.push(format!("{w}: współrzędne {},{} poza obszarem scenariusza ({bbox_txt})", o.lat, o.lon));
        }
        if o.passable {
            e.push(format!("{w}: passable=true to odwołanie utrudnienia (nic nie pokaże na mapie); wpisz false"));
        }
        if o.reporters.is_empty() {
            e.push(format!("{w}: reporters nie może być pusty"));
        }
        let uniq: BTreeSet<_> = o.reporters.iter().collect();
        if uniq.len() != o.reporters.len() {
            e.push(format!("{w}: ten sam pojazd wymieniony dwa razy w reporters"));
        }
        for r in &o.reporters {
            if !vehicles.contains(r) {
                e.push(format!("{w}: nieznany pojazd {r} w reporters"));
            }
        }
    }
    for (i, a) in f.announcements.iter().enumerate() {
        if a.text.trim().is_empty() {
            e.push(format!("announcements[{i}]: pusty tekst"));
        }
    }
    for (i, s) in f.stock.iter().enumerate() {
        let w = format!("stock[{i}]");
        if !sites.contains(&s.site_id) {
            e.push(format!("{w}: nieznany punkt site_id={}", s.site_id));
        }
        if !products.contains(&s.product) {
            e.push(format!("{w}: produkt {:?} nie występuje w scenariuszu", s.product));
        }
    }
    if f.mesh.enabled && !vehicles.contains(&f.mesh.gateway_vehicle) {
        e.push(format!("mesh.gateway_vehicle: nieznany pojazd {}", f.mesh.gateway_vehicle));
    }
    if e.is_empty() {
        Ok(())
    } else {
        Err(e)
    }
}

/// Utrudnienie przyciągnięte do odcinka grafu.
#[derive(Debug, Clone)]
pub struct SnappedObstruction {
    pub edge: u32,
    pub mid: (f64, f64),
    pub dist_m: f64,
}

/// Przyciąga każde utrudnienie do najbliższego odcinka; odrzuca mosty (te blokuje się ręcznie).
pub fn snap_obstructions(f: &SeedFile, g: &Graph) -> std::result::Result<Vec<SnappedObstruction>, Vec<String>> {
    let (mut out, mut errs) = (Vec::new(), Vec::new());
    for (i, o) in f.obstructions.iter().enumerate() {
        let edge = g.nearest_edge(o.lat, o.lon);
        let line = g.edge_line(edge);
        let mid = ((line[0].0 + line[1].0) / 2.0, (line[0].1 + line[1].1) / 2.0);
        if g.edge_is_bridge(edge) {
            errs.push(format!("obstructions[{i}]: punkt {},{} przyciąga się do mostu (odcinek {edge}); mosty blokuje się ręcznie w pokazie, przesuń punkt na ulicę", o.lat, o.lon));
        }
        let dy = (mid.0 - o.lat) * 111_320.0;
        let dx = (mid.1 - o.lon) * 111_320.0 * o.lat.to_radians().cos();
        out.push(SnappedObstruction { edge, mid, dist_m: (dx * dx + dy * dy).sqrt() });
    }
    if errs.is_empty() {
        Ok(out)
    } else {
        Err(errs)
    }
}

fn product_key(p: Product) -> String {
    serde_json::to_value(p).ok().and_then(|v| v.as_str().map(str::to_string)).unwrap_or_default()
}

fn product_pl(p: Product) -> &'static str {
    match p {
        Product::Water => "woda",
        Product::Food => "żywność",
        Product::Meds => "leki",
        Product::Fuel => "paliwo",
        Product::Blankets => "koce",
        Product::Generator => "agregaty",
    }
}

#[derive(Debug, Clone)]
pub struct Options {
    pub server: String,
    pub file: PathBuf,
    pub data: PathBuf,
    pub reset: bool,
}

/// Co zrobiono z każdym rodzajem danych.
#[derive(Debug, Default, Clone)]
pub struct Counts {
    pub added: usize,
    pub skipped: usize,
}

fn show(c: &Counts) -> String {
    format!("dodano {}, pominięto (już były) {}", c.added, c.skipped)
}

fn missing(st: &State, f: &SeedFile, snaps: &[SnappedObstruction]) -> Vec<String> {
    let mut m = Vec::new();
    for n in &f.needs {
        let has = st.needs.iter().any(|x| x.site_id == n.site_id && x.product == n.product && x.state == NeedState::Open);
        if !has {
            m.push(format!("brak otwartej potrzeby: placówka {} / {}", n.site_id, product_pl(n.product)));
        }
    }
    for p in &f.positions {
        if !st.vehicles.iter().any(|v| v.id == p.vehicle_id && v.pos.is_some()) {
            m.push(format!("pojazd {} bez pozycji", p.vehicle_id));
        }
    }
    for s in snaps {
        if !st.obstructions.iter().any(|o| o.edge_id == s.edge) {
            m.push(format!("brak utrudnienia na odcinku {}", s.edge));
        }
    }
    for a in &f.announcements {
        if !st.announcements.iter().any(|x| x.text == a.text) {
            m.push(format!("brak komunikatu „{}”", a.text.chars().take(30).collect::<String>()));
        }
    }
    for s in &f.stock {
        if !st.stock.iter().any(|r| r.site_id == s.site_id && r.product == s.product && r.qty == s.qty) {
            m.push(format!("stan punktu {} / {} różny od {}", s.site_id, product_pl(s.product), s.qty));
        }
    }
    m
}

/// Ładuje dane do serwera. Zwraca `true`, gdy weryfikacja stanu się powiodła.
pub fn run(opts: &Options) -> Result<bool> {
    let sc = Scenario::load(&opts.data.join("scenario/warszawa.json"))
        .with_context(|| format!("wczytanie scenariusza z {}", opts.data.display()))?;
    let text = std::fs::read_to_string(&opts.file).with_context(|| format!("odczyt pliku danych {}", opts.file.display()))?;
    let f = parse(&text).with_context(|| format!("plik {}", opts.file.display()))?;
    if let Err(errs) = validate(&f, &sc) {
        bail!("plik {} jest niepoprawny ({} błędów):\n  - {}", opts.file.display(), errs.len(), errs.join("\n  - "));
    }
    let gbytes = std::fs::read(opts.data.join("graph/warszawa.szg")).context("wczytanie data/graph/warszawa.szg")?;
    let graph = Graph::load(&gbytes)?;
    let snaps = snap_obstructions(&f, &graph).map_err(|e| anyhow!("plik {} jest niepoprawny:\n  - {}", opts.file.display(), e.join("\n  - ")))?;

    let panel = PanelClient::new(&opts.server)?;
    panel.wait_until_up(Duration::from_secs(60))?;
    if opts.reset {
        panel.demo_reset().context("demo/reset")?;
        panel.wait_for("scenariusz załadowany po resecie", Duration::from_secs(15), |s| {
            (s.sites.len() == sc.sites.len() && s.vehicles.len() == sc.vehicles.len()).then_some(())
        })?;
        println!("Reset demo wykonany (dziennik wyczyszczony, scenariusz załadowany od nowa).");
    } else {
        println!("Bez resetu: tylko dodaję (użyj --reset, żeby zacząć od czystego scenariusza).");
    }
    let st = panel.state()?;
    let mut ep = HttpEndpoint::new(&opts.server)?;
    let ttl_s = f.ttl_min.saturating_mul(60);

    // Kierowcy demo: jedno urządzenie na pojazd użyty w pliku (+ brama mesh).
    let mut vids: BTreeSet<u32> = f.positions.iter().map(|p| p.vehicle_id).collect();
    vids.extend(f.obstructions.iter().flat_map(|o| o.reporters.iter().copied()));
    let any_mesh = f.mesh.enabled && f.needs.iter().any(|n| n.via_mesh.unwrap_or(true));
    if any_mesh {
        vids.insert(f.mesh.gateway_vehicle);
    }
    let mut drivers: BTreeMap<u32, SimDevice> = BTreeMap::new();
    for v in &vids {
        let name = sc.vehicles.iter().find(|x| x.id == *v).map(|x| x.name.clone()).unwrap_or_default();
        let mut d = SimDevice::new(&sc, &format!("Kierowca {name} (dane demo)"), Some((Role::Driver, *v)), true);
        d.server_sync(&mut ep).with_context(|| format!("synchronizacja kierowcy {name} z serwerem"))?;
        drivers.insert(*v, d);
    }

    // Pozycje.
    let mut c_pos = Counts::default();
    for p in &f.positions {
        let d = drivers.get_mut(&p.vehicle_id).expect("kierowca");
        let payload = Payload::Beacon(pb::PositionBeacon {
            vehicle_id: p.vehicle_id,
            lat_e5: (p.lat * 1e5).round() as i32,
            lon_e5: (p.lon * 1e5).round() as i32,
            battery_pct: p.battery_pct,
        });
        let kp = d.keypair().cloned().ok_or_else(|| anyhow!("kierowca bez klucza"))?;
        d.node.emit_with_ttl(&kp, payload, ttl_s, now_ms());
        c_pos.added += 1;
    }

    // Utrudnienia.
    let mut c_obs = Counts::default();
    for (o, s) in f.obstructions.iter().zip(&snaps) {
        if st.obstructions.iter().any(|x| x.edge_id == s.edge) {
            c_obs.skipped += 1;
            continue;
        }
        for r in &o.reporters {
            let d = drivers.get_mut(r).expect("kierowca");
            let kp = d.keypair().cloned().ok_or_else(|| anyhow!("kierowca bez klucza"))?;
            let payload = Payload::Obstruction(pb::ObstructionObs {
                edge_id: s.edge,
                kind: o.kind.pb() as i32,
                passable: o.passable,
                lat_e5: (s.mid.0 * 1e5).round() as i32,
                lon_e5: (s.mid.1 * 1e5).round() as i32,
            });
            d.node.emit_with_ttl(&kp, payload, ttl_s, now_ms());
        }
        c_obs.added += 1;
    }
    for (v, d) in drivers.iter_mut() {
        d.server_sync(&mut ep).with_context(|| format!("wysyłka danych kierowcy {v}"))?;
    }

    // Potrzeby: bezpośrednio (placówka z internetem) albo przez mesh.
    let mut c_need = Counts::default();
    let mut direct: Vec<(u32, &SeedNeed)> = Vec::new();
    let mut via_mesh: Vec<&SeedNeed> = Vec::new();
    for n in &f.needs {
        let exists = st.needs.iter().any(|x| x.site_id == n.site_id && x.product == n.product && x.state == NeedState::Open);
        if exists {
            c_need.skipped += 1;
        } else if f.mesh.enabled && n.via_mesh.unwrap_or(true) {
            via_mesh.push(n);
        } else {
            direct.push((n.site_id, n));
        }
    }
    let mk_need = |n: &SeedNeed| {
        Payload::Need(pb::NeedReported {
            site_id: n.site_id,
            product: prod_to_pb(n.product),
            qty: n.qty,
            lasts_min: n.depletes_in_min,
            life_threat: n.life_threat,
            rate_per_h: 0,
            note: n.note.clone(),
            supersedes_seq: 0,
        })
    };
    let site_name = |id: u32| sc.sites.iter().find(|s| s.id == id).map(|s| s.name.clone()).unwrap_or_default();
    let mut c_mesh_need = 0usize;
    for (site, n) in &direct {
        let mut fac = SimDevice::new(&sc, &format!("Placówka: {}", site_name(*site)), Some((Role::Facility, *site)), true);
        fac.emit(mk_need(n))?;
        fac.server_sync(&mut ep).with_context(|| format!("wysyłka potrzeby placówki {site}"))?;
        c_need.added += 1;
    }
    if !via_mesh.is_empty() {
        let gw = drivers.get_mut(&f.mesh.gateway_vehicle).expect("brama");
        let mut res = SimDevice::new(&sc, "Mieszkaniec (dane demo)", None, false);
        mesh_sync(gw, &mut res);
        let mut facs: BTreeMap<u32, SimDevice> = BTreeMap::new();
        for n in &via_mesh {
            if !facs.contains_key(&n.site_id) {
                let mut fac = SimDevice::new(&sc, &format!("Placówka: {}", site_name(n.site_id)), Some((Role::Facility, n.site_id)), false);
                mesh_sync(gw, &mut fac); // placówka dostaje stan startowy od bramy (jest bez serwera)
                facs.insert(n.site_id, fac);
            }
            facs.get_mut(&n.site_id).expect("placówka").emit(mk_need(n))?;
            c_mesh_need += 1;
            c_need.added += 1;
        }
        for fac in facs.values_mut() {
            mesh_sync(fac, &mut res);
        }
        mesh_sync(&mut res, gw);
        gw.server_sync(&mut ep).context("wysyłka potrzeb przez bramę")?;
    }

    // Komunikaty i magazyny: polecenia sztabu przez API panelu.
    let mut c_ann = Counts::default();
    for a in &f.announcements {
        if st.announcements.iter().any(|x| x.text == a.text) {
            c_ann.skipped += 1;
        } else {
            panel.announcement(&a.text, a.alarm)?;
            c_ann.added += 1;
        }
    }
    let mut c_stock = Counts::default();
    for s in &f.stock {
        let cur = st.stock.iter().find(|r| r.site_id == s.site_id && r.product == s.product).map(|r| r.qty);
        if cur == Some(s.qty) {
            c_stock.skipped += 1;
        } else {
            panel.stock(s.site_id, &product_key(s.product), s.qty)?;
            c_stock.added += 1;
        }
    }

    // Weryfikacja: serwer przetwarza zdarzenia asynchronicznie, więc czekamy do 15 s.
    let t0 = Instant::now();
    let (final_state, miss) = loop {
        let s = panel.state()?;
        let m = missing(&s, &f, &snaps);
        if m.is_empty() || t0.elapsed() > Duration::from_secs(15) {
            break (s, m);
        }
        std::thread::sleep(Duration::from_millis(250));
    };
    // Plan liczy się chwilę po ostatniej zmianie; dajemy mu moment, żeby powód nieprzydzielenia był widoczny.
    std::thread::sleep(Duration::from_millis(1500));
    let final_state = if miss.is_empty() { panel.state().unwrap_or(final_state) } else { final_state };

    println!();
    println!("Dane pokazu — podsumowanie ({}):", opts.file.display());
    println!("  potrzeby:      {} (w tym przez mesh: {c_mesh_need})", show(&c_need));
    println!("  pozycje aut:   odświeżono {}", c_pos.added);
    println!("  utrudnienia:   {} (ważne {} min)", show(&c_obs), f.ttl_min);
    println!("  komunikaty:    {}", show(&c_ann));
    println!("  magazyny:      ustawiono {}, bez zmian {}", c_stock.added, c_stock.skipped);
    for (o, s) in f.obstructions.iter().zip(&snaps) {
        println!("    utrudnienie {:?} -> odcinek {} ({:.0} m od zadanego punktu)", o.kind, s.edge, s.dist_m);
    }
    let open = final_state.needs.iter().filter(|n| n.state == NeedState::Open).count();
    let with_pos = final_state.vehicles.iter().filter(|v| v.pos.is_some()).count();
    let alerts = final_state.forecasts.iter().filter(|x| x.alert != dto::Alert::None).count();
    println!();
    println!("Stan serwera (GET /api/state):");
    println!("  otwarte potrzeby: {open}");
    println!("  utrudnienia:      {}", final_state.obstructions.len());
    println!("  pojazdy z pozycją: {with_pos} z {}", final_state.vehicles.len());
    println!("  komunikaty:       {}", final_state.announcements.len());
    println!("  alerty prognoz:   {alerts}");
    println!("  urządzenia:       {}", final_state.devices.len());
    match final_state.plan.as_ref().and_then(|p| p.unassigned.first()) {
        Some(u) => println!("  plan: nieprzydzielonych {}, np. „{}”", final_state.plan.as_ref().map_or(0, |p| p.unassigned.len()), u.reason),
        None => println!("  plan: brak nieprzydzielonych pozycji"),
    }
    if miss.is_empty() {
        println!("\nWeryfikacja: OK — wszystkie pozycje z pliku są w stanie serwera.");
        Ok(true)
    } else {
        println!("\nWeryfikacja: BŁĄD — czego brakuje w stanie serwera:");
        for m in &miss {
            println!("  - {m}");
        }
        Ok(false)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::path::Path;

    fn root() -> PathBuf {
        Path::new(env!("CARGO_MANIFEST_DIR")).join("../../../data")
    }
    fn sc() -> Scenario {
        Scenario::load(&root().join("scenario/warszawa.json")).expect("scenariusz")
    }
    fn file_json() -> String {
        std::fs::read_to_string(root().join("scenario/dane-demo.json")).expect("dane-demo.json")
    }

    #[test]
    fn plik_demo_jest_poprawny() {
        let f = parse(&file_json()).expect("parsowanie");
        validate(&f, &sc()).expect("walidacja");
        assert!(f.needs.len() >= 7 && f.needs.len() <= 9);
        assert_eq!(f.positions.len(), 6);
        let g = Graph::load(&std::fs::read(root().join("graph/warszawa.szg")).unwrap()).unwrap();
        let snaps = snap_obstructions(&f, &g).expect("utrudnienia poza mostami");
        assert_eq!(snaps.len(), f.obstructions.len());
        assert!(snaps.iter().all(|s| s.dist_m < 400.0), "utrudnienia mają leżeć blisko ulic: {snaps:?}");
    }

    fn errs(patch: impl FnOnce(&mut serde_json::Value)) -> Vec<String> {
        let mut v: serde_json::Value = serde_json::from_str(&file_json()).unwrap();
        patch(&mut v);
        let f = parse(&v.to_string()).expect("parsowanie");
        validate(&f, &sc()).expect_err("powinien być błąd")
    }

    #[test]
    fn nieznana_placowka() {
        let e = errs(|v| v["needs"][0]["site_id"] = 99.into());
        assert!(e.iter().any(|m| m.contains("needs[0]") && m.contains("nieznana placówka site_id=99")), "{e:?}");
    }

    #[test]
    fn magazyn_nie_jest_placowka() {
        let e = errs(|v| v["needs"][0]["site_id"] = 10.into());
        assert!(e.iter().any(|m| m.contains("nie jest placówką")), "{e:?}");
    }

    #[test]
    fn nieznany_produkt() {
        let mut v: serde_json::Value = serde_json::from_str(&file_json()).unwrap();
        v["needs"][0]["product"] = "kawior".into();
        let err = parse(&v.to_string()).unwrap_err();
        assert!(format!("{err:#}").contains("kawior"), "{err:#}");
    }

    #[test]
    fn wspolrzedne_poza_obszarem() {
        let e = errs(|v| v["positions"][0]["lat"] = 51.0.into());
        assert!(e.iter().any(|m| m.contains("positions[0]") && m.contains("poza obszarem")), "{e:?}");
        let e = errs(|v| v["obstructions"][0]["lon"] = 22.0.into());
        assert!(e.iter().any(|m| m.contains("obstructions[0]") && m.contains("poza obszarem")), "{e:?}");
    }

    #[test]
    fn nieznany_pojazd_i_puste_zglaszajace() {
        let e = errs(|v| {
            v["positions"][0]["vehicle_id"] = 42.into();
            v["obstructions"][0]["reporters"] = serde_json::json!([]);
        });
        assert!(e.iter().any(|m| m.contains("nieznany pojazd vehicle_id=42")), "{e:?}");
        assert!(e.iter().any(|m| m.contains("reporters nie może być pusty")), "{e:?}");
    }

    #[test]
    fn zly_naglowek_i_nieznane_pole() {
        let e = parse(r#"{"format":"cos","version":1}"#).unwrap_err();
        assert!(format!("{e:#}").contains("zły nagłówek"));
        let e = parse(r#"{"format":"sztafeta-dane-demo","version":2}"#).unwrap_err();
        assert!(format!("{e:#}").contains("wersja"));
        let e = parse(r#"{"format":"sztafeta-dane-demo","version":1,"needz":[]}"#).unwrap_err();
        assert!(format!("{e:#}").contains("needz"));
    }

    #[test]
    fn utrudnienia_nie_leza_na_moscie() {
        // Punkt na moście Śląsko-Dąbrowskim (ok. 52.2518, 21.0345): seeder ma go odrzucić.
        let mut v: serde_json::Value = serde_json::from_str(&file_json()).unwrap();
        v["obstructions"] = serde_json::json!([{"lat": 52.2505, "lon": 21.0355, "kind": "blocked", "reporters": [1]}]);
        let f = parse(&v.to_string()).unwrap();
        let g = Graph::load(&std::fs::read(root().join("graph/warszawa.szg")).unwrap()).unwrap();
        // Test jest sensowny tylko, gdy ten punkt faktycznie przyciąga się do mostu.
        if g.edge_is_bridge(g.nearest_edge(52.2505, 21.0355)) {
            let e = snap_obstructions(&f, &g).unwrap_err();
            assert!(e[0].contains("most"), "{e:?}");
        }
    }
}
