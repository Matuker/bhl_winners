// Własność: powłoka serwera. Migawka i przywracanie całego stanu (`GET /api/demo/snapshot`,
// `POST /api/demo/restore`): po testach serwer wraca do stanu z chwili zapisu, a telefony
// zachowują role. Zdarzenia leżą w migawce dosłownie (podpisane bajty), więc po przywróceniu
// mają ten sam autor, numer, czas i TTL.

use prost::Message;
use serde_json::{json, Value};
use sz_core::{Origin, Payload, SignedEvent, Trust, Verified};
use sz_domain::dto;
use sz_sync::Via as SyncVia;

use crate::enroll::{EnrollStore, EnrollmentRow};
use crate::error::{ApiError, ApiResult};
use crate::state::{reject_name, Core};
use crate::orchestrator;

pub const FORMAT: &str = "sztafeta-snapshot";
pub const VERSION: u64 = 1;

const B64: &[u8; 64] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";

pub fn b64_encode(data: &[u8]) -> String {
    let mut out = String::with_capacity(data.len().div_ceil(3) * 4);
    for c in data.chunks(3) {
        let n = (u32::from(c[0]) << 16) | (u32::from(*c.get(1).unwrap_or(&0)) << 8) | u32::from(*c.get(2).unwrap_or(&0));
        out.push(B64[(n >> 18) as usize & 63] as char);
        out.push(B64[(n >> 12) as usize & 63] as char);
        out.push(if c.len() > 1 { B64[(n >> 6) as usize & 63] as char } else { '=' });
        out.push(if c.len() > 2 { B64[n as usize & 63] as char } else { '=' });
    }
    out
}

pub fn b64_decode(s: &str) -> Option<Vec<u8>> {
    let b = s.trim().as_bytes();
    if b.len() % 4 != 0 {
        return None;
    }
    let val = |c: u8| B64.iter().position(|x| *x == c).map(|p| p as u32);
    let mut out = Vec::with_capacity(b.len() / 4 * 3);
    for (i, q) in b.chunks(4).enumerate() {
        let last = i == b.len() / 4 - 1;
        let pad = q.iter().rev().take_while(|c| **c == b'=').count();
        if pad > 2 || (pad > 0 && !last) {
            return None;
        }
        let mut n = 0u32;
        for (k, c) in q.iter().enumerate() {
            n = (n << 6) | if k >= 4 - pad { 0 } else { val(*c)? };
        }
        out.push((n >> 16) as u8);
        if pad < 2 {
            out.push((n >> 8) as u8);
        }
        if pad < 1 {
            out.push(n as u8);
        }
    }
    Some(out)
}

fn via_name(v: SyncVia) -> &'static str {
    match v {
        SyncVia::Local => "local",
        SyncVia::Server => "server",
        SyncVia::Nearby => "nearby",
        SyncVia::Lan => "lan",
        SyncVia::Sim => "sim",
        SyncVia::Http => "http",
    }
}

fn via_parse(s: &str) -> Option<SyncVia> {
    Some(match s {
        "local" => SyncVia::Local,
        "server" => SyncVia::Server,
        "nearby" => SyncVia::Nearby,
        "lan" => SyncVia::Lan,
        "sim" => SyncVia::Sim,
        "http" => SyncVia::Http,
        _ => return None,
    })
}

fn bad(msg: impl Into<String>) -> ApiError {
    ApiError::bad_request("zla_migawka", msg)
}

/// Dokument migawki (format w spec 05, punkt `GET /api/demo/snapshot`).
pub fn snapshot(core: &Core) -> ApiResult<Value> {
    let mut events = Vec::new();
    core.node.store.replay(&mut |e| {
        events.push(json!({
            "event_b64": b64_encode(&e.v.raw.encode_to_vec()),
            "via": via_name(e.via),
            "received_ms": e.received_ms,
        }));
    });
    let floors: serde_json::Map<String, Value> =
        core.node.store.seq_floors().iter().map(|(a, f)| (hex::encode(a), json!(f))).collect();
    let ids = core.max_ids();
    let rows = core.enrollments.list().map_err(|e| {
        tracing::error!("migawka: nie można odczytać próśb o rolę: {e}");
        ApiError::internal("Nie udało się odczytać próśb o rolę.")
    })?;
    let enrollments: Vec<Value> = rows
        .iter()
        .map(|r| json!({"code": r.code, "pubkey": hex::encode(r.pubkey), "label": r.label, "requested_at_ms": r.requested_at_ms}))
        .collect();
    let demo = core.demo_authors();
    let mut real = std::collections::HashSet::new();
    core.node.store.replay(&mut |e| {
        if let Payload::KeyGrant(g) = &e.v.payload {
            let a = sz_core::author_of(&g.pubkey);
            if !demo.contains(&a) {
                real.insert(a);
            }
        }
    });
    let st = core.snapshot();
    Ok(json!({
        "format": FORMAT,
        "version": VERSION,
        "saved_at_ms": core.now(),
        "scenario": core.scenario.name,
        "events": events,
        "seq_floors": floors,
        "id_floors": {"order": ids.order, "offer": ids.offer, "proposal": ids.proposal},
        "enrollments": enrollments,
        "summary": {
            "events": events.len(),
            "orders": st.orders.len(),
            "needs_open": st.needs.iter().filter(|n| n.state == dto::NeedState::Open).count(),
            "real_devices": real.len(),
        },
    }))
}

struct Parsed {
    events: Vec<(Verified, SyncVia, u64)>,
    floors: Vec<([u8; 8], u64)>,
    ids: (u32, u32, u32),
    enrollments: Vec<EnrollmentRow>,
}

fn field_u64(v: &Value, k: &str) -> ApiResult<u64> {
    v.get(k).and_then(Value::as_u64).ok_or_else(|| bad(format!("W migawce brakuje liczby „{k}”.")))
}

/// Sprawdza cały dokument, niczego nie zmieniając. Każde zdarzenie przechodzi tę samą weryfikację
/// co przy zwykłym przyjęciu (podpis, rola, unieważnienia) względem korzenia zaufania sztabu.
fn parse(core: &Core, doc: &Value) -> ApiResult<Parsed> {
    if doc.get("format").and_then(Value::as_str) != Some(FORMAT) {
        return Err(bad(format!("To nie jest migawka SZTAFETY (pole „format” musi mieć wartość „{FORMAT}”).")));
    }
    if doc.get("version").and_then(Value::as_u64) != Some(VERSION) {
        return Err(bad(format!("Nieobsługiwana wersja migawki (obsługuję wersję {VERSION}).")));
    }
    let sc = doc.get("scenario").and_then(Value::as_str).unwrap_or("");
    if sc != core.scenario.name {
        return Err(bad(format!("Migawka pochodzi ze scenariusza „{sc}”, a serwer ma „{}”.", core.scenario.name)));
    }
    let list = doc.get("events").and_then(Value::as_array).ok_or_else(|| bad("W migawce brakuje tablicy „events”."))?;
    let mut raws: Vec<(SignedEvent, SyncVia, u64)> = Vec::with_capacity(list.len());
    for (i, e) in list.iter().enumerate() {
        let n = i + 1;
        let bytes = e
            .get("event_b64")
            .and_then(Value::as_str)
            .and_then(b64_decode)
            .ok_or_else(|| bad(format!("Zdarzenie nr {n} w migawce nie jest poprawnym base64.")))?;
        let ev = SignedEvent::decode(bytes.as_slice()).map_err(|_| bad(format!("Zdarzenie nr {n} w migawce jest uszkodzone (nie da się go odczytać).")))?;
        let via = e
            .get("via")
            .and_then(Value::as_str)
            .and_then(via_parse)
            .ok_or_else(|| bad(format!("Zdarzenie nr {n} w migawce ma nieznane „via”.")))?;
        let received = e.get("received_ms").and_then(Value::as_u64).ok_or_else(|| bad(format!("Zdarzenie nr {n} w migawce nie ma „received_ms”.")))?;
        raws.push((ev, via, received));
    }
    // Zaufanie od korzenia: najpierw nadania i unieważnienia sztabu (w kolejności numerów), bo zdarzenia
    // urządzeń mogą w dzienniku poprzedzać nadanie wystawione po resecie demo. Weryfikacja bez zegara
    // (zdarzenia z TTL mogły już wygasnąć, ale należą do stanu migawki).
    let mut trust = Trust::new(core.hq.public());
    let hq = core.hq.author_id();
    let mut roots: Vec<(u64, usize)> = Vec::new();
    for (i, (ev, _, _)) in raws.iter().enumerate() {
        if let Ok(b) = sz_core::pb::EventBody::decode(ev.body.as_slice()) {
            if b.author.as_slice() == hq.as_slice() && matches!(b.payload, Some(Payload::KeyGrant(_) | Payload::KeyRevoked(_))) {
                roots.push((b.seq, i));
            }
        }
    }
    roots.sort();
    let fail = |i: usize, r: sz_core::Reject| bad(format!("Zdarzenie nr {} w migawce nie przeszło weryfikacji ({}).", i + 1, reject_name(r)));
    for (_, i) in &roots {
        let v = trust.verify(&raws[*i].0, 0, Origin::Local).map_err(|r| fail(*i, r))?;
        trust.apply(&v);
    }
    let mut events = Vec::with_capacity(raws.len());
    for (i, (ev, via, received)) in raws.iter().enumerate() {
        let v = trust.verify(ev, 0, Origin::Local).map_err(|r| fail(i, r))?;
        events.push((v, *via, *received));
    }

    let mut floors = Vec::new();
    if let Some(m) = doc.get("seq_floors").and_then(Value::as_object) {
        for (k, v) in m {
            let a: [u8; 8] = hex::decode(k).ok().and_then(|b| b.try_into().ok()).ok_or_else(|| bad(format!("Zły autor „{k}” w granicach numeracji.")))?;
            floors.push((a, v.as_u64().ok_or_else(|| bad("Granica numeracji musi być liczbą."))?));
        }
    }
    let idv = doc.get("id_floors").ok_or_else(|| bad("W migawce brakuje „id_floors”."))?;
    let to32 = |k: &str| -> ApiResult<u32> { u32::try_from(field_u64(idv, k)?).map_err(|_| bad(format!("Za duży numer „{k}”."))) };
    let ids = (to32("order")?, to32("offer")?, to32("proposal")?);
    let mut enrollments = Vec::new();
    for r in doc.get("enrollments").and_then(Value::as_array).ok_or_else(|| bad("W migawce brakuje tablicy „enrollments”."))? {
        let pubkey: [u8; 32] = r
            .get("pubkey")
            .and_then(Value::as_str)
            .and_then(|s| hex::decode(s).ok())
            .and_then(|b| b.try_into().ok())
            .ok_or_else(|| bad("Zły klucz w prośbie o rolę."))?;
        enrollments.push(EnrollmentRow {
            code: r.get("code").and_then(Value::as_str).ok_or_else(|| bad("Prośba o rolę bez kodu."))?.to_string(),
            pubkey,
            label: r.get("label").and_then(Value::as_str).unwrap_or("").to_string(),
            requested_at_ms: field_u64(r, "requested_at_ms")?,
        });
    }
    Ok(Parsed { events, floors, ids, enrollments })
}

/// Przywraca stan z migawki. Najpierw pełna walidacja (błąd = nic się nie zmienia), potem czyszczenie dziennika
/// jak w `demo/reset`, wstawienie zdarzeń dosłownie i podniesienie granic numeracji.
///
/// Granice: dla każdego autora znanego przed przywróceniem (sztab, klucze demo, urządzenia prawdziwe) numery
/// z okresu testów nie mogą wrócić ani kolidować, więc granica = max(najwyższy numer w dzienniku przed
/// przywróceniem, dotychczasowa granica, granica z migawki). Numery zleceń, ofert i propozycji rosną dalej tak samo.
pub fn restore(core: &mut Core, doc: &Value) -> ApiResult<Value> {
    let p = parse(core, doc)?;
    let internal = |e: anyhow::Error| {
        tracing::error!("przywracanie migawki: {e}");
        ApiError::internal("Przywracanie migawki nie powiodło się; szczegóły są w dzienniku serwera.")
    };
    let ids = core.max_ids();
    // `have()` zawiera też dotychczasowe granice.
    let mut floors: std::collections::BTreeMap<[u8; 8], u64> =
        core.node.store.have().0.iter().filter_map(|(a, r)| r.max().map(|m| (*a, m))).collect();
    for (a, f) in &p.floors {
        let e = floors.entry(*a).or_insert(0);
        *e = (*e).max(*f);
    }
    core.wipe_storage().map_err(internal)?;
    for (a, f) in &floors {
        core.node.store.raise_seq_floor(*a, *f).map_err(|e| internal(e))?;
    }
    core.node.clock = Default::default();
    core.enrollments = EnrollStore::open(&core.cfg.db).map_err(internal)?;
    core.enrollments.clear().map_err(internal)?;
    let id_floor = (ids.order.max(p.ids.0), ids.offer.max(p.ids.1), ids.proposal.max(p.ids.2));
    core.id_floor = id_floor;
    core.enrollments.set_id_floors(id_floor.0, id_floor.1, id_floor.2).map_err(internal)?;
    for row in &p.enrollments {
        core.enrollments.restore(row).map_err(internal)?;
    }
    core.plan = None;
    core.plan_approved.clear();
    core.feed.clear();
    core.stats = dto::Stats::default();
    core.orch = orchestrator::Orch::default();
    for (v, via, received) in &p.events {
        core.node.store.insert(v, *via, *received).map_err(internal)?;
    }
    core.load_journal().map_err(internal)?;
    let demo = core.demo_authors();
    let n_real = p
        .events
        .iter()
        .filter_map(|(v, _, _)| if let Payload::KeyGrant(g) = &v.payload { Some(sz_core::author_of(&g.pubkey)) } else { None })
        .filter(|a| !demo.contains(a))
        .collect::<std::collections::HashSet<_>>()
        .len();
    tracing::info!("migawka przywrócona: {} zdarzeń, {} nadań dla urządzeń prawdziwych", p.events.len(), n_real);
    Ok(json!({"events": p.events.len(), "real_devices": n_real, "pending_enrollments": p.enrollments.len()}))
}
