//! `sz-sim measure`: pomiar transferu na trzech paczkach wzorcowych (spec 10 §4, spec 03 §9).
//!
//! * „na łączu” — rozmiar paczki zdarzeń po kompresji (`Batch.data`, bez nagłówków HTTP i ramek),
//! * „przed kompresją” — rozmiar `EventList` (protobuf) tych samych zdarzeń,
//! * „odpowiednik JSON” — suma `sz_core::json_equiv_len` po tych samych zdarzeniach.

use std::collections::BTreeSet;

use anyhow::{bail, Result};
use serde::Serialize;
use sz_core::pb;
use sz_core::{json_equiv_len, AuthorId, Origin, Payload, Role};
use sz_domain::Scenario;
use sz_sync::compress::event_list_bytes;
use sz_sync::Via;

use crate::device::{demo_keypair, mesh_sync, now_ms, HttpEndpoint, LocalServer, SimDevice};

/// Jeden wiersz tabeli pomiarów.
#[derive(Debug, Clone, Serialize)]
pub struct Row {
    pub name: String,
    pub description: String,
    pub source: String,
    pub events: usize,
    pub wire_bytes: usize,
    pub raw_bytes: usize,
    pub json_bytes: usize,
    pub saving_vs_json_pct: f64,
    pub saving_vs_raw_pct: f64,
}

fn pct(base: usize, wire: usize) -> f64 {
    if base == 0 {
        0.0
    } else {
        ((base as f64 - wire as f64) / base as f64 * 1000.0).round() / 10.0
    }
}

fn row(name: &str, description: &str, source: &str, events: usize, wire: usize, raw: usize, json: usize) -> Row {
    Row {
        name: name.into(),
        description: description.into(),
        source: source.into(),
        events,
        wire_bytes: wire,
        raw_bytes: raw,
        json_bytes: json,
        saving_vs_json_pct: pct(json, wire),
        saving_vs_raw_pct: pct(raw, wire),
    }
}

type Key = (AuthorId, u64);

fn keys(d: &SimDevice) -> BTreeSet<Key> {
    d.events().iter().map(|e| (e.v.author, e.v.seq)).collect()
}

/// Rozmiary „przed kompresją” i „JSON” dla zdarzeń, które pojawiły się w telefonie od `before`.
fn sizes_of_new(d: &SimDevice, before: &BTreeSet<Key>) -> (usize, usize, usize) {
    let new: Vec<_> = d.events().into_iter().filter(|e| !before.contains(&(e.v.author, e.v.seq))).collect();
    let raws: Vec<pb::SignedEvent> = new.iter().map(|e| e.v.raw.clone()).collect();
    (new.len(), event_list_bytes(&raws).len(), new.iter().map(|e| json_equiv_len(&e.v)).sum())
}

/// Paczka startowa: pierwsza synchronizacja pustego telefonu ze scenariuszem.
/// `server_url = Some` → przez HTTP z prawdziwym serwerem; inaczej serwer w pamięci (`handle_sync`).
pub fn startowa(sc: &Scenario, server_url: Option<&str>) -> Result<Row> {
    let mut phone = SimDevice::new(sc, "Telefon (pusty)", None, true);
    let before = keys(&phone);
    let (rep, source) = match server_url {
        Some(u) => (phone.server_sync(&mut HttpEndpoint::new(u)?)?, format!("serwer {u}")),
        None => (phone.server_sync(&mut LocalServer::seeded(sc))?, "serwer w pamięci (sz_sync::handle_sync)".to_string()),
    };
    let (n, raw, json) = sizes_of_new(&phone, &before);
    if n == 0 {
        bail!("paczka startowa: telefon nic nie dostał od serwera");
    }
    Ok(row("Startowa", "pierwsza synchronizacja pustego telefonu ze scenariuszem", &source, n, rep.batch_down_bytes, raw, json))
}

/// 60 zdarzeń różnych typów podpisanych przez właściwe role (każdy typ, który wolno napisać w mesh).
pub fn sixty_events(sc: &Scenario) -> Vec<(Role, u32, Payload)> {
    use pb::Product as P;
    let products = [P::Water, P::Food, P::Meds, P::Fuel, P::Blankets, P::Generator];
    let mut out: Vec<(Role, u32, Payload)> = Vec::new();
    for i in 0..6u32 {
        out.push((
            Role::Facility,
            i + 1,
            Payload::Need(pb::NeedReported {
                site_id: i + 1,
                product: products[i as usize] as i32,
                qty: 2 + i,
                lasts_min: 90 + 30 * i,
                life_threat: i == 0,
                rate_per_h: 1,
                note: String::new(),
                supersedes_seq: 0,
            }),
        ));
    }
    for i in 0..8u32 {
        out.push((
            Role::Facility,
            i % 6 + 1,
            Payload::SiteStatus(pb::SiteStatusSet {
                site_id: i % 6 + 1,
                avail: [pb::Availability::Open, pb::Availability::Limited, pb::Availability::Full][(i % 3) as usize] as i32,
                lacking: vec![products[(i % 6) as usize] as i32],
                note: String::new(),
                free_places: None,
            }),
        ));
    }
    let hq = |p: Payload| (Role::Hq, 0u32, p);
    for i in 0..6u32 {
        let fac = demo_keypair(sc, Role::Facility, i + 1).author_id();
        out.push(hq(Payload::Order(pb::OrderSet {
            order_id: i + 1,
            version: 1,
            status: pb::OrderStatus::Active as i32,
            need_author: fac.to_vec(),
            need_seq: 1,
            product: products[i as usize] as i32,
            qty: 2 + i,
            from_site: 10 + i % 3,
            to_site: i + 1,
            deadline_s: 7200,
            critical: i % 2 == 0,
        })));
    }
    for i in 0..6u32 {
        out.push(hq(Payload::Proposal(pb::Proposal {
            proposal_id: i + 1,
            kind: pb::ProposalKind::Add as i32,
            order_id: i + 1,
            vehicle_id: i + 1,
            position: 1,
            why: Some(pb::Why {
                code: pb::WhyCode::Fastest as i32,
                alt_vehicle_id: (i + 1) % 6 + 1,
                delta_min: 12,
                free_units: 3,
                source_site: 10 + i % 3,
                critical: i % 2 == 0,
                ..Default::default()
            }),
        })));
    }
    for i in 0..6u32 {
        out.push((Role::Driver, i + 1, Payload::ProposalAnswer(pb::ProposalAnswer { proposal_id: i + 1, accept: true })));
    }
    for i in 0..6u32 {
        out.push((
            Role::Driver,
            i + 1,
            Payload::OrderProgress(pb::OrderProgress { order_id: i + 1, stage: pb::Stage::PickedUp as i32 }),
        ));
    }
    for i in 0..2u32 {
        out.push((
            Role::Facility,
            i + 1,
            Payload::DeliveryConfirmed(pb::DeliveryConfirmed { order_id: i + 1, qty_received: 2 + i, lasts_min: 240 }),
        ));
    }
    for i in 0..8u32 {
        let (role, subj) = [(Role::Driver, 1), (Role::Driver, 2), (Role::Driver, 3), (Role::Dispatcher, 1), (Role::Hq, 0)][(i % 5) as usize];
        out.push((
            role,
            subj,
            Payload::Obstruction(pb::ObstructionObs {
                edge_id: 1200 + 37 * i,
                kind: pb::ObstructionKind::BridgeOut as i32,
                passable: i % 4 == 3,
                lat_e5: 5_225_190 + 11 * i as i32,
                lon_e5: 2_103_260 + 7 * i as i32,
            }),
        ));
    }
    for i in 0..4u32 {
        out.push(hq(Payload::Announcement(pb::Announcement {
            text: format!("Komunikat sztabu {}: dostawy wody kierowane przez Most Gdański.", i + 1),
            alarm: i == 0,
        })));
    }
    for i in 0..4u32 {
        out.push((
            Role::Driver,
            i + 1,
            Payload::Chat(pb::ChatMessage { to: vec![], text: format!("K{} jestem na trasie, za 10 minut na miejscu", i + 1) }),
        ));
    }
    for i in 0..4u32 {
        out.push((
            Role::Driver,
            i + 1,
            Payload::Beacon(pb::PositionBeacon { vehicle_id: i + 1, lat_e5: 5_222_000 + 90 * i as i32, lon_e5: 2_100_000 + 120 * i as i32, battery_pct: 80 - i }),
        ));
    }
    out
}

/// Nadrabianie: telefon po godzinie offline; serwer ma 60 nowych zdarzeń różnych typów.
pub fn nadrabianie(sc: &Scenario) -> Result<Row> {
    let mut server = LocalServer::seeded(sc);
    let mut phone = SimDevice::new(sc, "Telefon (po godzinie offline)", None, true);
    phone.server_sync(&mut server)?;
    let before = keys(&phone);
    let mut scratch: std::collections::BTreeMap<(i32, u32), SimDevice> = Default::default();
    let events = sixty_events(sc);
    if events.len() != 60 {
        bail!("paczka wzorcowa ma {} zdarzeń zamiast 60", events.len());
    }
    for (role, subj, payload) in events {
        // Sztab ma już na serwerze zdarzenia startowe: kolejne numery nadaje sam serwer.
        let v = if role == Role::Hq {
            let hq = server.hq.clone();
            server.node.emit(&hq, payload, now_ms())
        } else {
            let dev = scratch
                .entry((role as i32, subj))
                .or_insert_with(|| SimDevice::new(sc, &format!("autor-{role:?}-{subj}"), Some((role, subj)), false));
            dev.emit(payload)?
        };
        if role == Role::Hq {
            continue;
        }
        // Zdarzenie od telefonu wchodzi na serwer tak jak z bramy (pełna weryfikacja).
        if let Err(r) = server.node.ingest(v.raw.clone(), Via::Http, Origin::Gateway, now_ms()) {
            bail!("serwer w pamięci odrzucił zdarzenie wzorcowe ({r}): paczka pomiarowa jest nieprawidłowa");
        }
    }
    let rep = phone.server_sync(&mut server)?;
    let (n, raw, json) = sizes_of_new(&phone, &before);
    if n != 60 {
        bail!("telefon dostał {n} zdarzeń zamiast 60");
    }
    Ok(row(
        "Nadrabianie",
        "telefon po godzinie offline, 60 zdarzeń różnych typów",
        "serwer w pamięci (sz_sync::handle_sync)",
        n,
        rep.batch_down_bytes,
        raw,
        json,
    ))
}

/// Pojedyncze zgłoszenie: jedna potrzeba krytyczna placówki, przeskok placówka → mieszkaniec (mesh).
pub fn pojedyncze(sc: &Scenario) -> Result<Row> {
    let mut server = LocalServer::seeded(sc);
    let mut fac = SimDevice::new(sc, "Placówka", Some((Role::Facility, 1)), true);
    let mut res = SimDevice::new(sc, "Mieszkaniec", None, true);
    fac.server_sync(&mut server)?;
    res.server_sync(&mut server)?;
    let v = fac.emit(Payload::Need(pb::NeedReported {
        site_id: 1,
        product: pb::Product::Water as i32,
        qty: 4,
        lasts_min: 120,
        life_threat: true,
        rate_per_h: 0,
        note: String::new(),
        supersedes_seq: 0,
    }))?;
    let rep = mesh_sync(&mut fac, &mut res);
    let Some(hop) = rep.hops.iter().find(|h| h.events == 1) else { bail!("brak raportu przeskoku dla pojedynczego zgłoszenia") };
    Ok(row(
        "Pojedyncze zgłoszenie",
        "jedna potrzeba krytyczna, przeskok placówka → mieszkaniec",
        "mesh w pamięci (transport SIM)",
        1,
        hop.bytes as usize,
        hop.raw_bytes as usize,
        json_equiv_len(&v),
    ))
}

/// Wszystkie trzy paczki. `server_url` dotyczy tylko paczki startowej (pozostałe wymagałyby
/// zapisywania zdarzeń pomiarowych na prawdziwym serwerze).
pub fn measure_all(sc: &Scenario, server_url: Option<&str>) -> Result<Vec<Row>> {
    Ok(vec![startowa(sc, server_url)?, nadrabianie(sc)?, pojedyncze(sc)?])
}

/// Tabela tekstowa po polsku.
pub fn table(rows: &[Row]) -> String {
    let mut s = String::new();
    s.push_str(&format!(
        "{:<22} {:>8} {:>10} {:>14} {:>12} {:>10} {:>10}\n",
        "Paczka", "zdarzeń", "na łączu B", "przed kompr. B", "JSON B", "vs JSON", "vs surowe"
    ));
    for r in rows {
        s.push_str(&format!(
            "{:<22} {:>8} {:>10} {:>14} {:>12} {:>9.1}% {:>9.1}%\n",
            r.name, r.events, r.wire_bytes, r.raw_bytes, r.json_bytes, r.saving_vs_json_pct, r.saving_vs_raw_pct
        ));
    }
    for r in rows {
        s.push_str(&format!("  {} — {} [{}]\n", r.name, r.description, r.source));
    }
    s
}
