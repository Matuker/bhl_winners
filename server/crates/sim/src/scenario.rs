//! Scenariusz E2E „demo” (spec 10 §4, 14 kroków) na symulowanych telefonach i prawdziwym serwerze.
//!
//! Telefony to `SimDevice` (ten sam rdzeń i protokół co aplikacja); polecenia sztabu i firm idą
//! przez API panelu (`PanelClient`). Po każdym kroku sprawdzamy stan serwera (`GET /api/state`).

use std::collections::{BTreeMap, HashSet};
use std::path::PathBuf;
use std::time::{Duration, Instant};

use anyhow::{anyhow, bail, Context, Result};
use sz_core::pb;
use sz_core::{scope_of, Payload, Reject, Role, Scope};
use sz_domain::dto::{self, OfferState, Order, OrderState, Product, State};
use sz_domain::Scenario;
use sz_routing::Graph;
use sz_sync::Have;

use crate::checkstate;
use crate::device::{mesh_session, mesh_sync, now_ms, reject_codes, replay_through_gate, HttpEndpoint, MeshReport, ServerSyncReport, SimDevice};
use crate::fakes::{forged_events, FAKE_ORDER_ID, FAKE_QTY_BAD_SIG, FAKE_QTY_UNKNOWN};
use crate::panel::{NewOrder, PanelClient, PanelError};
use crate::ws::{HopListener, WsHop};

/// Liczba kroków scenariusza.
pub const STEPS: u8 = 14;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Pace {
    /// Bez odstępów między krokami (test).
    Fast,
    /// Odstępy 2 s między krokami (pokaz).
    Demo,
}

#[derive(Debug, Clone)]
pub struct Options {
    pub server: String,
    /// Niepowodzenie asercji kończy program kodem ≠ 0 (bez tego tylko ostrzeżenie).
    pub assert: bool,
    pub pace: Pace,
    pub r#loop: bool,
    /// Katalog `data/` (scenariusz i graf).
    pub data: PathBuf,
    /// Polecenie powłoki wykonujące restart serwera w kroku 11 (opcjonalne; bez niego krok jest
    /// delegowany do skryptu zewnętrznego i raportowany jako niesprawdzony).
    pub restart_cmd: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum StepStatus {
    Ok,
    /// Część asercji nie została sprawdzona (powód w opisie).
    Partial(String),
    /// Krok nie został wykonany w tym przebiegu (powód w opisie).
    Skipped(String),
    Failed(String),
}

#[derive(Debug, Clone)]
pub struct StepResult {
    pub n: u8,
    pub title: &'static str,
    pub status: StepStatus,
}

/// Wynik pomyślnego kroku.
enum Done {
    Ok(String),
    Partial(String, String),
    Skipped(String),
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
enum Who {
    Facility,
    Resident,
    Driver(u32),
}

macro_rules! check {
    ($cond:expr, $expected:expr, $actual:expr) => {
        if !($cond) {
            bail!("oczekiwano: {}; jest: {}", $expected, $actual);
        }
    };
}

fn product_name(p: Product) -> &'static str {
    match p {
        Product::Water => "water",
        Product::Food => "food",
        Product::Meds => "meds",
        Product::Fuel => "fuel",
        Product::Blankets => "blankets",
        Product::Generator => "generator",
    }
}

fn order_of(s: &State, id: u32) -> Option<&Order> {
    s.orders.iter().find(|o| o.id == id)
}

fn find_order<'a>(s: &'a State, to_site: u32, product: Product, skip: &[u32]) -> Option<&'a Order> {
    s.orders
        .iter()
        .filter(|o| o.to_site == to_site && o.product == product && o.state != OrderState::Cancelled && !skip.contains(&o.id))
        .max_by_key(|o| o.id)
}

fn stock_row(s: &State, site: u32, product: Product) -> Option<&dto::StockRow> {
    s.stock.iter().find(|r| r.site_id == site && r.product == product)
}

fn pending_offer(s: &State, order_id: u32) -> Option<&dto::Offer> {
    s.offers.iter().filter(|o| o.order_id == order_id && o.state == OfferState::Pending).max_by_key(|o| o.id)
}

fn rejected_sum(s: &State) -> u64 {
    let r = &s.stats.rejected;
    r.malformed + r.unknown_author + r.bad_signature + r.revoked + r.unauthorized + r.wrong_scope + r.expired
}

fn vehicle_name(s: &State, id: u32) -> String {
    s.vehicles.iter().find(|v| v.id == id).map(|v| v.name.clone()).unwrap_or_else(|| format!("pojazd {id}"))
}

fn carrier_name(s: &State, id: u32) -> String {
    s.carriers.iter().find(|c| c.id == id).map(|c| c.name.clone()).unwrap_or_else(|| format!("firma {id}"))
}

/// Czy którakolwiek trasa (lista punktów) przechodzi odcinkiem o danych końcach.
fn line_uses_edge(line: &[(f64, f64)], edge: [(f64, f64); 2]) -> bool {
    let close = |a: (f64, f64), b: (f64, f64)| (a.0 - b.0).abs() < 2e-5 && (a.1 - b.1).abs() < 2e-5;
    line.windows(2).any(|w| (close(w[0], edge[0]) && close(w[1], edge[1])) || (close(w[0], edge[1]) && close(w[1], edge[0])))
}

fn plan_routes_through(s: &State, edge: [(f64, f64); 2]) -> usize {
    s.plan.as_ref().map(|p| p.routes.iter().filter(|r| line_uses_edge(&r.line, edge)).count()).unwrap_or(0)
}

/// Stan przebiegu scenariusza.
struct Run {
    opts: Options,
    sc: Scenario,
    panel: PanelClient,
    ep: HttpEndpoint,
    ws: Option<HopListener>,
    ws_err: Option<String>,
    devs: BTreeMap<Who, SimDevice>,
    results: Vec<StepResult>,
    // dane przekazywane między krokami
    need_id: Option<String>,
    synced_at: Option<Instant>,
    order_a: Option<u32>,
    order_b: Option<(u32, u32)>,
    order_c: Option<(u32, u32)>,
    a_snapshot: Option<Order>,
    a_stock: Option<(u32, u32)>,
    bridge: Option<(u32, [(f64, f64); 2])>,
}

impl Run {
    fn new(opts: Options, sc: Scenario) -> Result<Run> {
        let panel = PanelClient::new(&opts.server)?;
        let ep = HttpEndpoint::new(&opts.server)?;
        Ok(Run {
            opts,
            sc,
            panel,
            ep,
            ws: None,
            ws_err: None,
            devs: BTreeMap::new(),
            results: Vec::new(),
            need_id: None,
            synced_at: None,
            order_a: None,
            order_b: None,
            order_c: None,
            a_snapshot: None,
            a_stock: None,
            bridge: None,
        })
    }

    // ---------- urządzenia ----------

    fn ensure_driver(&mut self, vehicle: u32, name: &str) {
        let sc = &self.sc;
        self.devs
            .entry(Who::Driver(vehicle))
            .or_insert_with(|| SimDevice::new(sc, &format!("Kierowca {name}"), Some((Role::Driver, vehicle)), true));
    }

    fn dev(&mut self, w: Who) -> Result<&mut SimDevice> {
        self.devs.get_mut(&w).ok_or_else(|| anyhow!("brak urządzenia {w:?} (poprzedni krok się nie powiódł)"))
    }

    fn sync(&mut self, w: Who) -> Result<ServerSyncReport> {
        let d = self.devs.get_mut(&w).ok_or_else(|| anyhow!("brak urządzenia {w:?}"))?;
        d.server_sync(&mut self.ep)
    }

    fn mesh(&mut self, a: Who, b: Who) -> Result<MeshReport> {
        let mut da = self.devs.remove(&a).ok_or_else(|| anyhow!("brak urządzenia {a:?}"))?;
        let Some(mut db) = self.devs.remove(&b) else {
            self.devs.insert(a, da);
            bail!("brak urządzenia {b:?}");
        };
        let rep = mesh_sync(&mut da, &mut db);
        self.devs.insert(a, da);
        self.devs.insert(b, db);
        Ok(rep)
    }

    fn mesh_once(&mut self, a: Who, b: Who) -> Result<MeshReport> {
        let mut da = self.devs.remove(&a).ok_or_else(|| anyhow!("brak urządzenia {a:?}"))?;
        let Some(mut db) = self.devs.remove(&b) else {
            self.devs.insert(a, da);
            bail!("brak urządzenia {b:?}");
        };
        let rep = mesh_session(&mut da, &mut db);
        self.devs.insert(a, da);
        self.devs.insert(b, db);
        Ok(rep)
    }

    fn wait<T>(&self, what: &str, secs: u64, f: impl FnMut(&State) -> Option<T>) -> Result<(T, State, Duration)> {
        self.panel.wait_for(what, Duration::from_secs(secs), f)
    }

    /// Identyfikator propozycji `ADD` dla pojazdu i zlecenia, widoczny w magazynie telefonu.
    fn find_proposal(&self, who: Who, vehicle: u32, order: u32) -> Option<u32> {
        self.devs.get(&who)?.events().iter().find_map(|e| match &e.v.payload {
            Payload::Proposal(p) if p.vehicle_id == vehicle && p.order_id == order && p.kind == pb::ProposalKind::Add as i32 => {
                Some(p.proposal_id)
            }
            _ => None,
        })
    }

    /// Kierowca łączy się z serwerem, widzi propozycję i ją przyjmuje (dwie synchronizacje).
    fn driver_accepts(&mut self, vehicle: u32, order: u32) -> Result<u32> {
        self.sync(Who::Driver(vehicle))?;
        let pid = self
            .find_proposal(Who::Driver(vehicle), vehicle, order)
            .ok_or_else(|| anyhow!("kierowca pojazdu {vehicle} po synchronizacji nie widzi propozycji dla zlecenia {order}"))?;
        self.dev(Who::Driver(vehicle))?.emit(Payload::ProposalAnswer(pb::ProposalAnswer { proposal_id: pid, accept: true }))?;
        self.sync(Who::Driver(vehicle))?;
        Ok(pid)
    }

    fn driver_progress(&mut self, vehicle: u32, order: u32, stage: pb::Stage) -> Result<()> {
        self.dev(Who::Driver(vehicle))?.emit(Payload::OrderProgress(pb::OrderProgress { order_id: order, stage: stage as i32 }))?;
        self.sync(Who::Driver(vehicle))?;
        Ok(())
    }

    // ---------- wykonanie kroku ----------

    fn exec(&mut self, n: u8, title: &'static str, f: fn(&mut Run) -> Result<Done>) -> Result<()> {
        let t0 = Instant::now();
        let r = f(self);
        let dt = t0.elapsed().as_secs_f64();
        let status = match r {
            Ok(Done::Ok(d)) => {
                println!("[{n}/{STEPS}] {title} … OK — {d} [{dt:.1} s]");
                StepStatus::Ok
            }
            Ok(Done::Partial(d, why)) => {
                println!("[{n}/{STEPS}] {title} … CZĘŚCIOWO — {d}; NIESPRAWDZONE: {why} [{dt:.1} s]");
                StepStatus::Partial(why)
            }
            Ok(Done::Skipped(why)) => {
                println!("[{n}/{STEPS}] {title} … NIESPRAWDZONY — {why} [{dt:.1} s]");
                StepStatus::Skipped(why)
            }
            Err(e) => {
                let msg = format!("{e:#}");
                println!("[{n}/{STEPS}] {title} … BŁĄD: {msg} [{dt:.1} s]");
                StepStatus::Failed(msg)
            }
        };
        let failed = matches!(status, StepStatus::Failed(_));
        self.results.push(StepResult { n, title, status });
        if failed && self.opts.assert {
            bail!("asercja kroku {n} nie przeszła — przerywam (tryb --assert)");
        }
        if failed {
            println!("      (bez --assert: tylko ostrzeżenie, idę dalej)");
        }
        if self.opts.pace == Pace::Demo {
            std::thread::sleep(Duration::from_secs(2));
        }
        Ok(())
    }

    // ---------- kroki ----------

    fn s1(&mut self) -> Result<Done> {
        self.panel.demo_reset().context("demo/reset przed scenariuszem")?;
        let sc = self.sc.clone();
        let (_, st, _) = self.wait("scenariusz załadowany po resecie", 10, |s| {
            (s.sites.len() == sc.sites.len() && s.vehicles.len() == sc.vehicles.len()).then_some(())
        })?;
        check!(st.carriers.len() == sc.carriers.len(), format!("{} przewoźników", sc.carriers.len()), st.carriers.len());
        for s in &sc.stock {
            if s.qty == 0 {
                continue;
            }
            let row = stock_row(&st, s.site_id, s.product);
            check!(row.map(|r| r.qty) == Some(s.qty), format!("magazyn {} {:?}: {}", s.site_id, s.product, s.qty), format!("{:?}", row.map(|r| r.qty)));
        }
        self.devs.clear();
        self.devs.insert(Who::Facility, SimDevice::new(&sc, "Placówka: Szpital Praski", Some((Role::Facility, 1)), false));
        self.devs.insert(Who::Resident, SimDevice::new(&sc, "Mieszkaniec (Telefon B)", None, false));
        for k in 1..=3 {
            self.ensure_driver(k, &format!("K{k} (brama)"));
        }
        for k in 1..=3 {
            self.sync(Who::Driver(k))?;
        }
        // Placówka i mieszkaniec dostają stan od bramy K3 po mesh (są w trybie samolotowym).
        self.mesh(Who::Driver(3), Who::Facility)?;
        self.mesh(Who::Driver(3), Who::Resident)?;
        let expected = sz_domain::seed_events(&sc).iter().filter(|(_, _, p)| scope_of(p) == Scope::Mesh).count();
        let hash = self.dev(Who::Driver(3))?.mesh_hash();
        let mut names = Vec::new();
        for (w, d) in &self.devs {
            check!(d.mesh_event_count() >= expected, format!("{} ma ≥ {expected} zdarzeń mesh", d.label), d.mesh_event_count());
            check!(d.mesh_hash() == hash, format!("{} ma ten sam skrót stanu mesh co brama K3", d.label), format!("{w:?} różni się"));
            names.push(d.label.clone());
        }
        // Websocket do raportów przeskoków (krok 2); brak = jawnie niesprawdzone.
        match HopListener::start(&self.panel.http) {
            Ok(l) => self.ws = Some(l),
            Err(e) => self.ws_err = Some(format!("{e:#}")),
        }
        Ok(Done::Ok(format!(
            "{} punktów, {} pojazdów, {} przewoźników w stanie; {} telefonów ma wszystkie {expected} zdarzeń mesh",
            st.sites.len(),
            st.vehicles.len(),
            st.carriers.len(),
            names.len()
        )))
    }

    fn s2(&mut self) -> Result<Done> {
        let t0 = now_ms();
        let fac_label = self.dev(Who::Facility)?.label.clone();
        let res_label = self.dev(Who::Resident)?.label.clone();
        let k3_label = self.dev(Who::Driver(3))?.label.clone();
        self.dev(Who::Facility)?.emit(Payload::Need(pb::NeedReported {
            site_id: 1,
            product: pb::Product::Water as i32,
            qty: 6,
            lasts_min: 120,
            life_threat: true,
            rate_per_h: 0,
            note: String::new(),
            supersedes_seq: 0,
        }))?;
        check!(!self.dev(Who::Facility)?.online, "placówka bez serwera", "placówka widzi serwer");
        let r1 = self.mesh(Who::Facility, Who::Resident)?;
        let r2 = self.mesh(Who::Resident, Who::Driver(3))?;
        let sr = self.sync(Who::Driver(3))?;
        self.synced_at = Some(Instant::now());
        let sim = pb::Transport::Sim as i32;
        let h1 = r1.hops.iter().find(|h| h.events == 1 && h.from_label == fac_label && h.to_label == res_label);
        let h2 = r2.hops.iter().find(|h| h.events == 1 && h.from_label == res_label && h.to_label == k3_label);
        let (Some(h1), Some(h2)) = (h1, h2) else {
            bail!("oczekiwano raportów przeskoków placówka→mieszkaniec i mieszkaniec→kierowca po 1 zdarzeniu; jest: {} + {} raportów", r1.hops.len(), r2.hops.len());
        };
        check!(h1.transport == sim && h2.transport == sim, "transport SIM na obu przeskokach mesh", format!("{} i {}", h1.transport, h2.transport));
        check!(h1.at_ms <= h2.at_ms, "przeskok 1 przed przeskokiem 2", format!("{} > {}", h1.at_ms, h2.at_ms));
        let (b1, b2) = (h1.bytes, h2.bytes);

        let (need, _, _) = self.wait("potrzeba w stanie serwera", 5, |s| {
            s.needs.iter().find(|n| n.site_id == 1 && n.product == Product::Water && n.qty == 6 && n.life_threat).cloned()
        })?;
        check!(need.info.via == dto::Via::Http, "potrzeba z via: http (od bramy)", format!("{:?}", need.info.via));
        self.need_id = Some(need.id.clone());

        // Trzeci przeskok (kierowca → serwer) widzi tylko serwer: telemetria przychodzi WebSocketem.
        let Some(ws) = &self.ws else {
            return Ok(Done::Partial(
                format!("potrzeba {} w stanie z via: http, 2 przeskoki mesh ({b1} B, {b2} B) sprawdzone lokalnie", need.id),
                format!("trzeci raport przeskoku (kierowca→serwer) i ich kolejność u serwera — WebSocket niedostępny: {}", self.ws_err.clone().unwrap_or_default()),
            ));
        };
        let t_ws = Instant::now();
        let hops: Vec<WsHop> = loop {
            let all: Vec<WsHop> = ws.hops().into_iter().filter(|h| h.at_ms + 1000 >= t0).collect();
            let a = all.iter().position(|h| h.from_label == fac_label && h.to_label == res_label);
            let b = all.iter().position(|h| h.from_label == res_label && h.to_label == k3_label);
            let c = all.iter().position(|h| h.from_label == k3_label && h.transport == "http");
            if let (Some(a), Some(b), Some(c)) = (a, b, c) {
                break vec![all[a].clone(), all[b].clone(), all[c].clone()];
            }
            if t_ws.elapsed() > Duration::from_secs(5) {
                bail!(
                    "oczekiwano 3 raportów przeskoków przez WebSocket (placówka→mieszkaniec, mieszkaniec→kierowca, kierowca→serwer); jest: {} raportów, etykiety: {:?}",
                    all.len(),
                    all.iter().map(|h| format!("{}→{}", h.from_label, h.to_label)).collect::<Vec<_>>()
                );
            }
            std::thread::sleep(Duration::from_millis(100));
        };
        check!(
            hops[0].at_ms <= hops[1].at_ms && hops[1].at_ms <= hops[2].at_ms,
            "raporty w kolejności placówka→mieszkaniec→kierowca→serwer (rosnące at_ms)",
            format!("{} / {} / {}", hops[0].at_ms, hops[1].at_ms, hops[2].at_ms)
        );
        check!(hops[0].transport == "sim" && hops[1].transport == "sim", "transport sim na przeskokach mesh", format!("{} / {}", hops[0].transport, hops[1].transport));
        Ok(Done::Ok(format!(
            "potrzeba {} w stanie z via: http; 3 raporty przeskoków w kolejności: {} B → {} B → {} B na łączu (wysyłka bramy: {} B)",
            need.id, hops[0].bytes, hops[1].bytes, hops[2].bytes, sr.request_bytes
        )))
    }

    fn s3(&mut self) -> Result<Done> {
        let need_id = self.need_id.clone().ok_or_else(|| anyhow!("brak potrzeby z kroku 2"))?;
        let t_sync = self.synced_at.ok_or_else(|| anyhow!("brak czasu synchronizacji z kroku 2"))?;
        let (item, _, _) = self.wait("podpowiedź planu dla potrzeby krytycznej", 4, |s| {
            s.plan.as_ref()?.items.iter().find(|i| i.need_id.as_deref() == Some(need_id.as_str())).cloned()
        })?;
        let el = t_sync.elapsed();
        check!(el <= Duration::from_secs(3), "podpowiedź w ≤ 3 s od synchronizacji", format!("{:.2} s", el.as_secs_f64()));
        check!(!item.why.trim().is_empty(), "niepuste wyjaśnienie podpowiedzi", "puste");
        Ok(Done::Ok(format!("podpowiedź po {:.2} s: „{}”", el.as_secs_f64(), item.why)))
    }

    fn s4(&mut self) -> Result<Done> {
        let need_id = self.need_id.clone().ok_or_else(|| anyhow!("brak potrzeby z kroku 2"))?;
        // Dwa zlecenia ręczne („Zleć przewóz”): osobne oferty do kroku 5 (odmowa, milczenie).
        let mk = |to_site, product: Product| NewOrder { to_site, product: product_name(product).into(), qty: 2, deadline_min: 240, critical: false, from_site: None };
        self.panel.order(&mk(4, Product::Food))?;
        self.panel.order(&mk(6, Product::Blankets))?;
        let targets = [(4u32, Product::Food), (6, Product::Blankets)];
        // „Zatwierdź wszystko” działa na bieżącej podpowiedzi: zlecenie ręczne istnieje od razu, ale
        // w podpowiedzi pojawia się dopiero po przeliczeniu planu — czekamy na pozycje planu, nie na zlecenia.
        self.wait("podpowiedź planu dla trzech celów", 6, |s| {
            let have = |to: u32, p: Product| {
                s.plan.as_ref().map(|pl| pl.items.iter().any(|i| i.to_site == to && i.product == p)).unwrap_or(false)
            };
            (s.plan.as_ref()?.items.iter().any(|i| i.need_id.as_deref() == Some(need_id.as_str())) && targets.iter().all(|(t, p)| have(*t, *p))).then_some(())
        })?;
        self.panel.approve_all()?;
        let nid = need_id.clone();
        let (ids, st, _) = self.wait("trzy zlecenia w stanie „offered” z ofertami", 8, |s| {
            let a = s.orders.iter().filter(|o| o.need_id.as_deref() == Some(nid.as_str())).max_by_key(|o| o.id)?;
            let b = find_order(s, 4, Product::Food, &[a.id])?;
            let c = find_order(s, 6, Product::Blankets, &[a.id])?;
            let all = [a, b, c];
            all.iter().all(|o| o.state == OrderState::Offered && pending_offer(s, o.id).is_some()).then(|| (a.id, b.id, c.id))
        })?;
        let (a, b, c) = ids;
        for id in [a, b, c] {
            let o = order_of(&st, id).expect("zlecenie jest w stanie");
            let from = o.from_site.ok_or_else(|| anyhow!("zlecenie {id} nie ma magazynu źródłowego"))?;
            let row = stock_row(&st, from, o.product);
            check!(
                row.map(|r| r.reserved >= o.qty && r.available + r.reserved == r.qty).unwrap_or(false),
                format!("rezerwacja ≥ {} j.ł. w magazynie {from} ({:?})", o.qty, o.product),
                format!("{:?}", row.map(|r| (r.qty, r.reserved, r.available)))
            );
        }
        let oa = order_of(&st, a).expect("zlecenie A");
        let from_a = oa.from_site.expect("magazyn A");
        self.a_stock = Some((from_a, stock_row(&st, from_a, Product::Water).map(|r| r.qty).unwrap_or(0)));
        self.order_a = Some(a);
        self.order_b = Some((b, pending_offer(&st, b).expect("oferta B").id));
        self.order_c = Some((c, pending_offer(&st, c).expect("oferta C").id));
        Ok(Done::Ok(format!(
            "3 zlecenia „offered” (Z-{a} woda → Szpital Praski z magazynu {from_a}, Z-{b}, Z-{c}); rezerwacje w magazynach OK",
        )))
    }

    fn s5(&mut self) -> Result<Done> {
        let a = self.order_a.ok_or_else(|| anyhow!("brak zlecenia z kroku 4"))?;
        let (b, ob) = self.order_b.ok_or_else(|| anyhow!("brak zlecenia B"))?;
        let st = self.panel.state()?;
        let offer = pending_offer(&st, a).ok_or_else(|| anyhow!("zlecenie {a} nie ma oferty w stanie pending"))?.clone();
        let c1 = offer.carrier_id;
        // Obca firma nie może odpowiedzieć na cudzą ofertę (spec 10 R6/R7: 403).
        let intruder = st.carriers.iter().map(|c| c.id).find(|id| *id != c1).ok_or_else(|| anyhow!("brak drugiej firmy"))?;
        match self.panel.offer_answer(offer.id, intruder, true) {
            Err(e) if e.downcast_ref::<PanelError>().map(|p| p.status) == Some(403) => {}
            Err(e) => bail!("oczekiwano: 403 dla odpowiedzi obcej firmy; jest: {e:#}"),
            Ok(()) => bail!("oczekiwano: 403 dla odpowiedzi obcej firmy; jest: serwer przyjął odpowiedź"),
        }
        // Pierwsza firma odrzuca → w ≤ 3 s nowa oferta dla innej firmy.
        self.panel.offer_answer(offer.id, c1, false)?;
        let (new_offer, st2, el) = self.wait("nowa oferta po odmowie", 3, |s| {
            pending_offer(s, a).filter(|o| o.id != offer.id).cloned()
        })?;
        check!(new_offer.carrier_id != c1, "nowa oferta dla innej firmy niż odmawiająca", format!("ta sama firma {c1}"));
        let old = st2.offers.iter().find(|o| o.id == offer.id).map(|o| o.state);
        check!(old == Some(OfferState::Rejected), "stara oferta w stanie rejected", format!("{old:?}"));
        let c2 = new_offer.carrier_id;
        let (c1n, c2n) = (carrier_name(&st2, c1), carrier_name(&st2, c2));
        // Druga firma akceptuje.
        self.panel.offer_answer(new_offer.id, c2, true)?;
        let (snap, st3, _) = self.wait("zlecenie czeka na kierowcę po akceptacji firmy", 5, |s| {
            order_of(s, a).filter(|o| o.state == OrderState::AwaitingDriver).cloned()
        })?;
        self.a_snapshot = Some(snap.clone());
        // Trzecia milczy: oferta B wygasa, powstaje nowa.
        let carrier_b = st3.offers.iter().find(|o| o.id == ob).map(|o| o.carrier_id);
        let t = Instant::now();
        let (_, _, _) = self.wait("wygaśnięcie milczącej oferty", 240, |s| {
            s.offers.iter().find(|o| o.id == ob).filter(|o| o.state == OfferState::Expired).map(|_| ())
        })?;
        let waited = t.elapsed();
        let (nb, st4, _) = self.wait("nowa oferta po wygaśnięciu", 3, |s| pending_offer(s, b).filter(|o| o.id != ob).cloned())?;
        if let Some(cb) = carrier_b {
            check!(nb.carrier_id != cb, "nowa oferta dla innej firmy niż milcząca", format!("ta sama firma {cb}"));
        }
        let after = order_of(&st4, a).ok_or_else(|| anyhow!("zlecenie {a} zniknęło"))?;
        check!(
            (after.state, after.vehicle_id, after.carrier_id, after.offer_id) == (snap.state, snap.vehicle_id, snap.carrier_id, snap.offer_id),
            format!("zaakceptowane zlecenie bez zmian: {:?}", (snap.state, snap.vehicle_id, snap.carrier_id, snap.offer_id)),
            format!("{:?}", (after.state, after.vehicle_id, after.carrier_id, after.offer_id))
        );
        self.order_b = Some((b, nb.id));
        Ok(Done::Ok(format!(
            "{c1n} odrzuca → oferta dla {c2n} po {:.1} s (obca firma dostaje 403); {c2n} akceptuje → Z-{a} „awaiting_driver”; milcząca oferta wygasła po {:.0} s i poszła dalej; Z-{a} bez zmian",
            el.as_secs_f64(),
            waited.as_secs_f64()
        )))
    }

    fn s6(&mut self) -> Result<Done> {
        let a = self.order_a.ok_or_else(|| anyhow!("brak zlecenia A"))?;
        let st = self.panel.state()?;
        let o = order_of(&st, a).ok_or_else(|| anyhow!("zlecenie {a} zniknęło"))?;
        check!(o.state == OrderState::AwaitingDriver, "zlecenie awaiting_driver", format!("{:?}", o.state));
        let v = o.vehicle_id.ok_or_else(|| anyhow!("zlecenie {a} nie ma pojazdu"))?;
        let vname = vehicle_name(&st, v);
        let veh = st.vehicles.iter().find(|x| x.id == v).ok_or_else(|| anyhow!("brak pojazdu {v} w stanie"))?;
        check!(veh.queue.is_empty(), format!("pusta kolejka {vname} na serwerze"), format!("{:?}", veh.queue));
        check!(!veh.pending.is_empty(), format!("propozycja czeka na {vname} (pending niepuste)"), "pending puste");
        self.ensure_driver(v, &vname);
        // Kierowca jest offline: jego telefon nie widział propozycji, kolejka z jego własnych zdarzeń jest pusta.
        check!(self.find_proposal(Who::Driver(v), v, a).is_none(), format!("{vname} (offline) nie zna propozycji"), "telefon już ją ma");
        let sc = self.sc.clone();
        let w = self.dev(Who::Driver(v))?.world(&sc);
        let q = w.vehicles(now_ms()).iter().find(|x| x.id == v).map(|x| x.queue.len()).unwrap_or(0);
        check!(q == 0, format!("pusta kolejka {vname} na telefonie"), q);
        Ok(Done::Ok(format!("Z-{a} „awaiting_driver”, kolejka {vname} pusta na serwerze i na telefonie, propozycja czeka")))
    }

    fn s7(&mut self) -> Result<Done> {
        let a = self.order_a.ok_or_else(|| anyhow!("brak zlecenia A"))?;
        let v = self.a_snapshot.as_ref().and_then(|o| o.vehicle_id).ok_or_else(|| anyhow!("brak pojazdu zlecenia A"))?;
        self.driver_accepts(v, a)?;
        let (st, _, el) = self.wait("zlecenie potwierdzone, kolejka z 1 pozycją", 3, |s| {
            let o = order_of(s, a)?;
            let ve = s.vehicles.iter().find(|x| x.id == v)?;
            (o.state == OrderState::Confirmed && ve.queue.len() == 1 && ve.queue[0] == a).then(|| s.clone())
        })?;
        let sc = self.sc.clone();
        let q = self.dev(Who::Driver(v))?.world(&sc).vehicles(now_ms()).iter().find(|x| x.id == v).map(|x| x.queue.clone()).unwrap_or_default();
        check!(q == vec![a], format!("kolejka telefonu [Z-{a}]"), format!("{q:?}"));
        Ok(Done::Ok(format!("{} przyjmuje propozycję → Z-{a} „confirmed” po {:.2} s, kolejka ma 1 pozycję", vehicle_name(&st, v), el.as_secs_f64())))
    }

    fn s8(&mut self) -> Result<Done> {
        let bytes = std::fs::read(self.opts.data.join("graph/warszawa.szg")).context("wczytanie data/graph/warszawa.szg")?;
        let g = Graph::load(&bytes)?;
        // Odcinek wybieramy z FAKTYCZNEJ trasy planu pojazdu wiozącego zlecenie A (po kroku 5 to
        // nie musi być trasa z W1): najlepiej most, w razie braku — odcinek z objazdem.
        let a_vehicle = self.a_snapshot.as_ref().and_then(|o| o.vehicle_id).ok_or_else(|| anyhow!("brak pojazdu zlecenia A"))?;
        let none = HashSet::new();
        let before = self.panel.state()?;
        let route = before
            .plan
            .as_ref()
            .and_then(|p| p.routes.iter().find(|r| r.vehicle_id == a_vehicle))
            .cloned()
            .ok_or_else(|| anyhow!("oczekiwano: trasy planu pojazdu {a_vehicle} (zlecenie A); jest: brak"))?;
        check!(route.line.len() >= 2, "trasa planu o ≥ 2 punktach", route.line.len());
        // Odcinki grafu na trasie planu (dopasowanie punktów trasy do odcinków przez sz-routing).
        let mut route_edges: Vec<u32> = Vec::new();
        for w in route.line.windows(2) {
            let e = g.nearest_edge((w[0].0 + w[1].0) / 2.0, (w[0].1 + w[1].1) / 2.0);
            if line_uses_edge(&w[..], g.edge_line(e)) && !route_edges.contains(&e) {
                route_edges.push(e);
            }
        }
        let (r_from, r_to) = (route.line[0], route.line[route.line.len() - 1]);
        let base = g.route_between_points(r_from, r_to, &none).ok_or_else(|| anyhow!("brak trasy po grafie dla trasy planu pojazdu {a_vehicle}"))?;
        let has_detour = |e: u32| g.route_between_points(r_from, r_to, &HashSet::from([e])).map(|d| !d.edges.contains(&e)).unwrap_or(false);
        let bridge_edge = route_edges.iter().copied().find(|e| g.edge_is_bridge(*e) && has_detour(*e));
        let is_bridge = bridge_edge.is_some();
        let edge = bridge_edge
            .or_else(|| route_edges.iter().copied().filter(|e| has_detour(*e)).max_by_key(|e| g.edge(*e).len_m))
            .ok_or_else(|| anyhow!("oczekiwano: odcinka trasy planu pojazdu {a_vehicle} z objazdem; jest: brak ({} odcinków)", route_edges.len()))?;
        let line = g.edge_line(edge);
        self.bridge = Some((edge, line));
        let detour = g.route_between_points(r_from, r_to, &HashSet::from([edge])).ok_or_else(|| anyhow!("brak objazdu odcinka {edge}"))?;
        check!(!detour.edges.contains(&edge), "objazd (sz-routing) omija zablokowany odcinek", "objazd go zawiera");
        let plus_min = (detour.secs as i64 - base.secs as i64).max(0) as f64 / 60.0;
        let kind = if is_bridge { "most" } else { "odcinek (bez mostu na trasie)" };

        let plan_before = before.plan.as_ref().map(|p| p.id).unwrap_or(0);
        let through_before = plan_routes_through(&before, line);
        let mid = ((line[0].0 + line[1].0) / 2.0, (line[0].1 + line[1].1) / 2.0);
        let obs = |passable| {
            Payload::Obstruction(pb::ObstructionObs {
                edge_id: edge,
                kind: pb::ObstructionKind::BridgeOut as i32,
                passable,
                lat_e5: (mid.0 * 1e5).round() as i32,
                lon_e5: (mid.1 * 1e5).round() as i32,
            })
        };
        // Pierwszy kierowca: wiarygodność 0,50; drugi: 0,75.
        self.dev(Who::Driver(1))?.emit(obs(false))?;
        self.sync(Who::Driver(1))?;
        let near = |x: f64, y: f64| (x - y).abs() < 0.01;
        let (o1, _, _) = self.wait("pierwsze zgłoszenie mostu", 3, |s| s.obstructions.iter().find(|o| o.edge_id == edge).cloned())?;
        check!(near(o1.credibility, 0.5), "wiarygodność 0,50 po jednym kierowcy", o1.credibility);
        self.dev(Who::Driver(2))?.emit(obs(false))?;
        self.sync(Who::Driver(2))?;
        let (o2, _, _) = self.wait("drugie zgłoszenie mostu", 3, |s| {
            s.obstructions.iter().find(|o| o.edge_id == edge && o.confirmations >= 2).cloned()
        })?;
        check!(near(o2.credibility, 0.75), "wiarygodność 0,75 po dwóch kierowcach", o2.credibility);
        check!(o2.blocks_routing, "utrudnienie blokuje trasy", "nie blokuje");
        let (st, _, _) = self.wait("nowy plan bez trasy przez zablokowany odcinek", 6, |s| {
            let p = s.plan.as_ref()?;
            (p.id > plan_before && plan_routes_through(s, line) == 0 && p.routes.iter().any(|r| r.vehicle_id == a_vehicle)).then(|| s.clone())
        })?;
        let plan_after = st.plan.as_ref().map(|p| p.id).unwrap_or(0);
        let new_route = st.plan.as_ref().and_then(|p| p.routes.iter().find(|r| r.vehicle_id == a_vehicle)).ok_or_else(|| anyhow!("brak nowej trasy pojazdu {a_vehicle}"))?;
        check!(!line_uses_edge(&new_route.line, line), "nowa trasa pojazdu omija zablokowany odcinek", "przechodzi przez niego");
        check!(new_route.line != route.line, "nowa trasa pojazdu inna niż przed blokadą", "taka sama");
        let vname = vehicle_name(&st, a_vehicle);
        let through_after = plan_routes_through(&st, line);
        check!(through_before >= 1, "przed blokadą ≥ 1 trasa planu przez odcinek", through_before);
        let a = self.order_a.unwrap_or(0);
        Ok(Done::Ok(format!(
            "{kind} {edge}: wiarygodność 0,50 → {:.2}, blokuje; plan #{plan_before} → #{plan_after}; trasa {vname} (Z-{a}) zmieniona na omijającą odcinek (tras planu przez niego: {through_before} → {through_after}); objazd +{plus_min:.0} min, omija odcinek {edge} (sz-routing jak na telefonie)",
            o2.credibility
        )))
    }

    fn s9(&mut self) -> Result<Done> {
        // Stan wyjściowy: wszyscy zsynchronizowani, żeby sesja z fałszywkami niosła tylko fałszywki.
        for k in [2, 3] {
            self.sync(Who::Driver(k))?;
        }
        self.mesh(Who::Resident, Who::Driver(3))?;
        self.mesh(Who::Driver(3), Who::Driver(2))?;
        let fac_author = self.dev(Who::Facility)?.author().ok_or_else(|| anyhow!("placówka bez klucza"))?;
        let base_seq = self.dev(Who::Facility)?.node.store.next_seq(fac_author) + 1000;
        let sc = self.sc.clone();
        let forged = forged_events(&sc, 1, base_seq);
        for (_, v) in &forged {
            self.dev(Who::Resident)?.inject_unverified(v)?;
        }
        let before = self.panel.state()?;
        // Złośliwy telefon B wysyła fałszywki do kierowcy K3 (jedna sesja mesh).
        let rep = self.mesh_once(Who::Resident, Who::Driver(3))?;
        let mut want: Vec<Reject> = forged.iter().map(|(r, _)| *r).collect();
        want.sort_by_key(|r| r.code());
        check!(
            reject_codes(&rep.rejected_b) == want.iter().map(|r| r.code()).collect::<Vec<_>>(),
            format!("3 odrzucenia po stronie K3: {:?}", want.iter().map(|r| r.code()).collect::<Vec<_>>()),
            format!("{:?}", reject_codes(&rep.rejected_b))
        );
        check!(rep.accepted_b.is_empty(), "K3 nie przyjmuje żadnej fałszywki", format!("przyjął {}", rep.accepted_b.len()));
        // Sąsiedzi nie przekazali dalej: K3 → K2, K3 → serwer.
        self.sync(Who::Driver(3))?;
        let onward = self.mesh_once(Who::Driver(3), Who::Driver(2))?;
        check!(onward.rejected_b.is_empty() && onward.accepted_b.is_empty(), "K2 niczego nie dostaje od K3 (brak przekazania fałszywek)", format!("{} przyjętych, {} odrzuconych", onward.accepted_b.len(), onward.rejected_b.len()));
        for (_, v) in &forged {
            for w in [Who::Driver(3), Who::Driver(2)] {
                check!(!self.dev(w)?.has_event(&v.author, v.seq), format!("{w:?} nie ma fałszywki od {:02x?}", v.author), "ma ją w magazynie");
            }
        }
        let after = self.panel.state()?;
        check!(after.stats.events_total == before.stats.events_total, format!("events_total bez zmian ({})", before.stats.events_total), after.stats.events_total);
        check!(rejected_sum(&after) == rejected_sum(&before), format!("serwer nie widział fałszywek (odrzucenia: {})", rejected_sum(&before)), rejected_sum(&after));
        check!(
            !after.needs.iter().any(|n| n.qty == FAKE_QTY_BAD_SIG || n.qty == FAKE_QTY_UNKNOWN) && !after.orders.iter().any(|o| o.id == FAKE_ORDER_ID),
            "żadna fałszywka nie ma wpisu w stanie",
            "w stanie jest wpis z fałszywki"
        );
        Ok(Done::Ok("K3 odrzucił 3 fałszywki (zły podpis, nieznany autor, brak uprawnień); K2 i serwer ich nie dostały, stanu nie zmieniły".to_string()))
    }

    fn s10(&mut self) -> Result<Done> {
        let a = self.order_a.ok_or_else(|| anyhow!("brak zlecenia A"))?;
        let v = self.a_snapshot.as_ref().and_then(|o| o.vehicle_id).ok_or_else(|| anyhow!("brak pojazdu zlecenia A"))?;
        self.a_stock.ok_or_else(|| anyhow!("brak stanu magazynu z kroku 4"))?;
        // Magazyn źródłowy mógł się zmienić po odmowie i ponownej ofercie (krok 5), więc magazyn
        // i stan wyjściowy czytamy tuż przed odbiorem, a nie z kroku 4.
        let st0 = self.panel.state()?;
        let from = order_of(&st0, a).and_then(|o| o.from_site).ok_or_else(|| anyhow!("zlecenie {a} nie ma magazynu źródłowego"))?;
        let q0 = stock_row(&st0, from, Product::Water).map(|r| r.qty).ok_or_else(|| anyhow!("brak wiersza magazynu {from} woda"))?;
        let qty = self.a_snapshot.as_ref().map(|o| o.qty).unwrap_or(0);
        self.driver_progress(v, a, pb::Stage::PickedUp)?;
        let (_, _, _) = self.wait("odebrano: stan magazynu zmniejszony", 3, |s| {
            let o = order_of(s, a)?;
            let r = stock_row(s, from, Product::Water)?;
            (o.state == OrderState::PickedUp && r.qty == q0 - qty).then_some(())
        })?;
        self.driver_progress(v, a, pb::Stage::Delivered)?;
        self.wait("dostarczono", 3, |s| order_of(s, a).filter(|o| o.state == OrderState::Delivered).map(|_| ()))?;
        // Placówka (offline) potwierdza odbiór; zdarzenie idzie przez bramę K3.
        self.dev(Who::Facility)?.emit(Payload::DeliveryConfirmed(pb::DeliveryConfirmed { order_id: a, qty_received: qty, lasts_min: 240 }))?;
        self.mesh(Who::Facility, Who::Driver(3))?;
        self.sync(Who::Driver(3))?;
        let need_id = self.need_id.clone().ok_or_else(|| anyhow!("brak potrzeby"))?;
        let (st, _, _) = self.wait("zlecenie zamknięte, potrzeba dostarczona", 3, |s| {
            let o = order_of(s, a)?;
            let n = s.needs.iter().find(|n| n.id == need_id)?;
            (o.state == OrderState::Closed && n.state == dto::NeedState::Delivered).then(|| s.clone())
        })?;
        let row = stock_row(&st, from, Product::Water).ok_or_else(|| anyhow!("brak wiersza magazynu {from} woda"))?;
        check!(row.qty == q0 - qty && row.reserved == 0, format!("magazyn {from}: stan {} i rezerwacja 0", q0 - qty), format!("stan {}, rezerwacja {}", row.qty, row.reserved));
        // Sprzątanie: zlecenia pomocnicze B i C są anulowane, żeby stan był stabilny przed restartem.
        let (b, c) = (self.order_b.map(|x| x.0), self.order_c.map(|x| x.0));
        for id in [b, c].into_iter().flatten() {
            self.panel.cancel_order(id)?;
        }
        self.wait("zlecenia pomocnicze anulowane", 5, |s| {
            [b, c].into_iter().flatten().all(|id| order_of(s, id).map(|o| o.state == OrderState::Cancelled).unwrap_or(false)).then_some(())
        })?;
        Ok(Done::Ok(format!("Z-{a} „closed”, potrzeba „delivered”, magazyn {from}: {q0} → {} j.ł., rezerwacja 0", row.qty)))
    }

    fn s11(&mut self) -> Result<Done> {
        let Some(cmd) = self.opts.restart_cmd.clone() else {
            return Ok(Done::Skipped(
                "restart serwera wykonuje skrypt zewnętrzny (tests/e2e/run.sh: check-state --save → restart → check-state --compare); w tym przebiegu nie sprawdzony"
                    .into(),
            ));
        };
        let file = std::env::temp_dir().join(format!("sz-sim-state-{}.json", std::process::id()));
        // Chwila ciszy: ostatnie zdarzenia muszą zdążyć się rozpropagować w stanie.
        self.wait("stabilny stan przed restartem", 5, |s| s.orders.iter().all(|o| o.state != OrderState::Unassigned).then_some(()))?;
        let size = checkstate::save(&self.panel, &file)?;
        let status = if cfg!(windows) {
            std::process::Command::new("cmd").args(["/C", &cmd]).status()
        } else {
            std::process::Command::new("sh").args(["-c", &cmd]).status()
        }
        .with_context(|| format!("uruchomienie polecenia restartu: {cmd}"))?;
        check!(status.success(), "polecenie restartu zakończone kodem 0", status);
        let up = self.panel.wait_until_up(Duration::from_secs(90))?;
        let diffs = checkstate::compare(&self.panel, &file, false, &[])?;
        let _ = std::fs::remove_file(&file);
        check!(diffs.is_empty(), "stan po restarcie identyczny", format!("{} różnic: {}", diffs.len(), diffs.iter().take(5).cloned().collect::<Vec<_>>().join("; ")));
        Ok(Done::Ok(format!(
            "stan ({size} B) po restarcie identyczny (bez rev, now_ms; pominięte: {}); serwer wrócił po {:.1} s",
            checkstate::EXTRA_IGNORED.join(", "),
            up.as_secs_f64()
        )))
    }

    fn s12(&mut self) -> Result<Done> {
        let before = self.panel.state()?;
        let events = {
            let k3 = self.dev(Who::Driver(3))?;
            k3.node.store.missing_for(&Have::default(), now_ms(), 0)
        };
        check!(!events.is_empty(), "paczka zdarzeń do ponownej wysyłki", "pusta");
        let mut server_rejected = 0u32;
        let mut sent = 0usize;
        for gate in 1..=3u32 {
            let gate_dev = self.devs.get(&Who::Driver(gate)).ok_or_else(|| anyhow!("brak bramy K{gate}"))?;
            let (rej, bytes) = replay_through_gate(&mut self.ep, gate_dev, &events)?;
            server_rejected += rej;
            sent += bytes;
        }
        let after = self.panel.state()?;
        check!(after.stats.events_total == before.stats.events_total, format!("events_total bez zmian ({})", before.stats.events_total), after.stats.events_total);
        Ok(Done::Ok(format!(
            "{} zdarzeń × 3 bramy ({} B żądań), events_total bez zmian: {}; odrzuceń zgłoszonych przez serwer: {server_rejected} (wygasłe, jeśli były)",
            events.len(),
            sent,
            after.stats.events_total
        )))
    }

    fn s13(&mut self) -> Result<Done> {
        let st = self.panel.state()?;
        let alert = st
            .forecasts
            .iter()
            .filter(|f| f.subject == dto::ForecastSubject::Warehouse && f.alert != dto::Alert::None)
            .max_by_key(|f| (f.alert == dto::Alert::Critical, f.site_id))
            .cloned()
            .ok_or_else(|| anyhow!("oczekiwano: alertu prognozy dla magazynu (np. W2 woda); jest: brak alertów w forecasts"))?;
        let (target, product) = (alert.site_id, alert.product);
        let qty = 2u32;
        let sources = self.panel.stock_sources(product_name(product), target, qty)?;
        let src = sources
            .iter()
            .find(|s| s.suggested && s.site_id != target)
            .or_else(|| sources.iter().find(|s| s.site_id != target))
            .ok_or_else(|| anyhow!("oczekiwano: magazynu z towarem do przesunięcia; jest: pusta lista stock/sources"))?
            .clone();
        let before = stock_row(&st, target, product).map(|r| r.qty).unwrap_or(0);
        self.panel.order(&NewOrder { to_site: target, product: product_name(product).into(), qty, deadline_min: 480, critical: false, from_site: Some(src.site_id) })?;
        self.wait("podpowiedź dla przesunięcia", 6, |s| {
            s.plan.as_ref()?.items.iter().any(|i| i.to_site == target && i.product == product && i.from_site == src.site_id).then_some(())
        })?;
        self.panel.approve_all()?;
        let (oid, st2, _) = self.wait("oferta dla przesunięcia", 8, |s| {
            let o = s.orders.iter().filter(|o| o.to_site == target && o.product == product && o.kind == dto::OrderKind::Transfer && o.state == OrderState::Offered).max_by_key(|o| o.id)?;
            pending_offer(s, o.id).map(|_| o.id)
        })?;
        let offer = pending_offer(&st2, oid).expect("oferta").clone();
        check!(order_of(&st2, oid).and_then(|o| o.from_site) == Some(src.site_id), format!("przesunięcie z magazynu {}", src.site_id), format!("{:?}", order_of(&st2, oid).and_then(|o| o.from_site)));
        let carrier = offer.carrier_id;
        let vehicle = offer.vehicle_id;
        let vname = vehicle_name(&st2, vehicle);
        self.panel.offer_answer(offer.id, carrier, true)?;
        self.wait("przesunięcie czeka na kierowcę", 5, |s| order_of(s, oid).filter(|o| o.state == OrderState::AwaitingDriver).map(|_| ()))?;
        self.ensure_driver(vehicle, &vname);
        self.driver_accepts(vehicle, oid)?;
        self.wait("przesunięcie potwierdzone", 3, |s| order_of(s, oid).filter(|o| o.state == OrderState::Confirmed).map(|_| ()))?;
        self.driver_progress(vehicle, oid, pb::Stage::PickedUp)?;
        self.driver_progress(vehicle, oid, pb::Stage::Delivered)?;
        let (st3, _, _) = self.wait("przesunięcie dostarczone, stan magazynu docelowego wzrósł", 5, |s| {
            let o = order_of(s, oid)?;
            let r = stock_row(s, target, product)?;
            (o.state == OrderState::Closed && r.qty == before + qty).then(|| s.clone())
        })?;
        let site_name = |id: u32| st3.sites.iter().find(|s| s.id == id).map(|s| s.name.clone()).unwrap_or_default();
        Ok(Done::Ok(format!(
            "alert „{}” → przesunięcie {qty} j.ł. {:?} z {} do {} ({} dla {}), po dostawie stan {before} → {} j.ł., zlecenie „closed” bez potwierdzenia placówki",
            alert.hint.clone().unwrap_or_else(|| format!("{:?}", alert.alert)),
            product,
            site_name(src.site_id),
            site_name(target),
            vname,
            carrier_name(&st3, carrier),
            before + qty
        )))
    }

    fn s14(&mut self) -> Result<Done> {
        // Zbieżność, potem kolejny kontakt bez zmian.
        self.mesh(Who::Driver(3), Who::Driver(2))?;
        self.mesh(Who::Driver(2), Who::Driver(3))?;
        let rep = self.mesh_once(Who::Driver(3), Who::Driver(2))?;
        let new = rep.accepted_a.len() + rep.accepted_b.len();
        check!(new == 0, "0 zdarzeń przy ponownym kontakcie", new);
        check!(rep.hops.is_empty(), "brak raportu przeskoku z danymi (0 zdarzeń)", format!("{} raportów", rep.hops.len()));
        // Spec 10: ≤ 120 B z nazwami opisowymi urządzeń („Kierowca K3”); ≤ 100 B dotyczy nazw do 2 znaków.
        check!(rep.bytes <= 120, "ponowny kontakt ≤ 120 B łącznie", format!("{} B", rep.bytes));
        Ok(Done::Ok(format!("ponowny kontakt K3 ↔ K2: 0 zdarzeń, {} B łącznie w obie strony (Hello + Done)", rep.bytes)))
    }

    fn all_steps(&mut self) -> Result<()> {
        self.exec(1, "Start serwera ze scenariuszem; bramy się synchronizują", Run::s1)?;
        self.exec(2, "Placówka offline zgłasza potrzebę krytyczną: placówka → mieszkaniec → kierowca-brama → serwer", Run::s2)?;
        self.exec(3, "Planista podpowiada przydział z wyjaśnieniem (≤ 3 s)", Run::s3)?;
        self.exec(4, "Sztab zatwierdza wszystko", Run::s4)?;
        self.exec(5, "Jedna firma odrzuca, druga akceptuje, trzecia milczy", Run::s5)?;
        self.exec(6, "Kierowca offline: propozycja czeka", Run::s6)?;
        self.exec(7, "Kierowca łączy się i przyjmuje propozycję", Run::s7)?;
        self.exec(8, "Dwóch kierowców zgłasza ten sam most", Run::s8)?;
        self.exec(9, "Trzy fałszywki w sesji mesh", Run::s9)?;
        self.exec(10, "Odebrano, dostarczono, placówka potwierdza", Run::s10)?;
        self.exec(11, "Restart serwera", Run::s11)?;
        self.exec(12, "Ta sama paczka wysłana ponownie przez trzy bramy", Run::s12)?;
        self.exec(13, "Sztab zleca przesunięcie z alertu prognozy", Run::s13)?;
        self.exec(14, "Dwa węzły bez nowych zdarzeń spotykają się ponownie", Run::s14)?;
        Ok(())
    }
}

/// Wynik przebiegu: kroki i czy wszystkie przeszły (niesprawdzone nie liczą się jako błąd, ale są wypisane).
#[derive(Debug, Clone)]
pub struct Summary {
    pub results: Vec<StepResult>,
}

impl Summary {
    pub fn failed(&self) -> usize {
        self.results.iter().filter(|r| matches!(r.status, StepStatus::Failed(_))).count()
    }

    pub fn print(&self) {
        let ok = self.results.iter().filter(|r| r.status == StepStatus::Ok).count();
        let partial: Vec<_> = self.results.iter().filter(|r| matches!(r.status, StepStatus::Partial(_))).collect();
        let skipped: Vec<_> = self.results.iter().filter(|r| matches!(r.status, StepStatus::Skipped(_))).collect();
        println!("\nPodsumowanie: {ok}/{STEPS} kroków w pełni sprawdzonych, {} częściowo, {} niesprawdzonych, {} z błędem",
            partial.len(), skipped.len(), self.failed());
        for r in &partial {
            if let StepStatus::Partial(w) = &r.status {
                println!("  krok {} CZĘŚCIOWO: {w}", r.n);
            }
        }
        for r in &skipped {
            if let StepStatus::Skipped(w) = &r.status {
                println!("  krok {} NIESPRAWDZONY: {w}", r.n);
            }
        }
        for r in self.results.iter().filter(|r| matches!(r.status, StepStatus::Failed(_))) {
            if let StepStatus::Failed(w) = &r.status {
                println!("  krok {} BŁĄD: {w}", r.n);
            }
        }
    }
}

/// Jeden przebieg scenariusza.
pub fn run_once(opts: &Options, sc: &Scenario) -> Result<Summary> {
    let mut run = Run::new(opts.clone(), sc.clone())?;
    let r = run.all_steps();
    let summary = Summary { results: run.results.clone() };
    r.map(|_| summary).map_err(|e| {
        Summary { results: run.results.clone() }.print();
        e
    })
}

/// Punkt wejścia `sz-sim scenario demo`. Zwraca `Ok(true)`, gdy nie było błędów asercji.
pub fn run(opts: &Options) -> Result<bool> {
    let sc = Scenario::load(&opts.data.join("scenario/warszawa.json")).with_context(|| format!("wczytanie scenariusza z {}", opts.data.display()))?;
    PanelClient::new(&opts.server)?
        .wait_until_up(Duration::from_secs(60))
        .with_context(|| format!("serwer {} nie odpowiada", opts.server))?;
    loop {
        println!("=== Scenariusz demo ({} kroków), serwer {} ===", STEPS, opts.server);
        let summary = run_once(opts, &sc)?;
        summary.print();
        if !opts.r#loop {
            return Ok(summary.failed() == 0);
        }
        println!("--- pętla: demo/reset i od nowa ---");
        PanelClient::new(&opts.server)?.demo_reset().context("demo/reset po zakończeniu przebiegu")?;
        std::thread::sleep(Duration::from_secs(3));
    }
}

