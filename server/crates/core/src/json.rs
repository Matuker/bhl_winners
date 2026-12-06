//! Zapis JSON ładunków (do wektorów zgodności i licznika „odpowiednik JSON”).
//!
//! Reguły zapisu (wiążące dla Darta czytającego wektory): nazwy pól jak w `proto`,
//! enumy jako liczby całkowite, `bytes` jako małe litery hex, liczby jako liczby JSON,
//! pole `Why` jako obiekt zagnieżdżony (albo `null`, gdy brak).

use crate::{pb, Payload};
use serde_json::{json, Value};

fn hexs(b: &[u8]) -> String {
    hex::encode(b)
}

/// Numer pola oneof `EventBody.payload`.
pub fn kind_of(p: &Payload) -> u32 {
    use crate::pb::event_body::Payload::*;
    match p {
        KeyGrant(_) => 10,
        KeyRevoked(_) => 11,
        SiteUpsert(_) => 12,
        SiteStatus(_) => 13,
        Need(_) => 14,
        Order(_) => 15,
        Proposal(_) => 17,
        ProposalAnswer(_) => 18,
        OrderProgress(_) => 19,
        DeliveryConfirmed(_) => 20,
        Obstruction(_) => 21,
        Chat(_) => 23,
        Announcement(_) => 24,
        Beacon(_) => 25,
        StockSet(_) => 40,
        OfferIssued(_) => 41,
        OfferAnswered(_) => 42,
        VehicleAvail(_) => 43,
    }
}

/// Nazwa pola oneof (jak w `proto`), np. `"need"`.
pub fn kind_name(p: &Payload) -> &'static str {
    use crate::pb::event_body::Payload::*;
    match p {
        KeyGrant(_) => "key_grant",
        KeyRevoked(_) => "key_revoked",
        SiteUpsert(_) => "site_upsert",
        SiteStatus(_) => "site_status",
        Need(_) => "need",
        Order(_) => "order",
        Proposal(_) => "proposal",
        ProposalAnswer(_) => "proposal_answer",
        OrderProgress(_) => "order_progress",
        DeliveryConfirmed(_) => "delivery_confirmed",
        Obstruction(_) => "obstruction",
        Chat(_) => "chat",
        Announcement(_) => "announcement",
        Beacon(_) => "beacon",
        StockSet(_) => "stock_set",
        OfferIssued(_) => "offer_issued",
        OfferAnswered(_) => "offer_answered",
        VehicleAvail(_) => "vehicle_avail",
    }
}

fn why_json(w: &pb::Why) -> Value {
    json!({
        "code": w.code, "alt_vehicle_id": w.alt_vehicle_id, "delta_min": w.delta_min,
        "free_units": w.free_units, "refused_carrier_id": w.refused_carrier_id,
        "source_site": w.source_site, "far_source": w.far_source, "critical": w.critical,
    })
}

/// Pola ładunku jako JSON (patrz reguły zapisu w nagłówku modułu).
pub fn payload_to_json(p: &Payload) -> Value {
    use crate::pb::event_body::Payload::*;
    match p {
        KeyGrant(m) => json!({"pubkey": hexs(&m.pubkey), "role": m.role, "subject_id": m.subject_id, "name": m.name}),
        KeyRevoked(m) => json!({"author": hexs(&m.author), "last_valid_seq": m.last_valid_seq}),
        SiteUpsert(m) => json!({"site_id": m.site_id, "kind": m.kind, "name": m.name,
            "lat_e5": m.lat_e5, "lon_e5": m.lon_e5, "contact": m.contact}),
        SiteStatus(m) => {
            let mut v = json!({"site_id": m.site_id, "avail": m.avail, "lacking": m.lacking, "note": m.note});
            // Pole opcjonalne: w JSON tylko wtedy, gdy zostało podane.
            if let Some(n) = m.free_places {
                v["free_places"] = json!(n);
            }
            v
        }
        Need(m) => json!({"site_id": m.site_id, "product": m.product, "qty": m.qty, "lasts_min": m.lasts_min,
            "life_threat": m.life_threat, "rate_per_h": m.rate_per_h, "note": m.note, "supersedes_seq": m.supersedes_seq}),
        Order(m) => json!({"order_id": m.order_id, "version": m.version, "status": m.status,
            "need_author": hexs(&m.need_author), "need_seq": m.need_seq, "product": m.product, "qty": m.qty,
            "from_site": m.from_site, "to_site": m.to_site, "deadline_s": m.deadline_s, "critical": m.critical}),
        Proposal(m) => json!({"proposal_id": m.proposal_id, "kind": m.kind, "order_id": m.order_id,
            "vehicle_id": m.vehicle_id, "position": m.position,
            "why": m.why.as_ref().map(why_json).unwrap_or(Value::Null)}),
        ProposalAnswer(m) => json!({"proposal_id": m.proposal_id, "accept": m.accept}),
        OrderProgress(m) => json!({"order_id": m.order_id, "stage": m.stage}),
        DeliveryConfirmed(m) => json!({"order_id": m.order_id, "qty_received": m.qty_received, "lasts_min": m.lasts_min}),
        Obstruction(m) => json!({"edge_id": m.edge_id, "kind": m.kind, "passable": m.passable,
            "lat_e5": m.lat_e5, "lon_e5": m.lon_e5}),
        Chat(m) => json!({"to": hexs(&m.to), "text": m.text}),
        Announcement(m) => json!({"text": m.text, "alarm": m.alarm}),
        Beacon(m) => json!({"vehicle_id": m.vehicle_id, "lat_e5": m.lat_e5, "lon_e5": m.lon_e5, "battery_pct": m.battery_pct}),
        StockSet(m) => json!({"site_id": m.site_id, "product": m.product, "qty": m.qty}),
        OfferIssued(m) => json!({"offer_id": m.offer_id, "order_id": m.order_id, "carrier_id": m.carrier_id,
            "vehicle_id": m.vehicle_id, "from_site": m.from_site, "timeout_s": m.timeout_s}),
        OfferAnswered(m) => json!({"offer_id": m.offer_id, "answer": m.answer}),
        VehicleAvail(m) => json!({"vehicle_id": m.vehicle_id, "available": m.available}),
    }
}

/// Base64 standardowe z dopełnieniem `=` (RFC 4648).
pub fn base64(data: &[u8]) -> String {
    const T: &[u8; 64] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    let mut out = String::with_capacity(data.len().div_ceil(3) * 4);
    for c in data.chunks(3) {
        let n = (c[0] as u32) << 16 | (*c.get(1).unwrap_or(&0) as u32) << 8 | *c.get(2).unwrap_or(&0) as u32;
        out.push(T[(n >> 18) as usize & 63] as char);
        out.push(T[(n >> 12) as usize & 63] as char);
        out.push(if c.len() > 1 { T[(n >> 6) as usize & 63] as char } else { '=' });
        out.push(if c.len() > 2 { T[n as usize & 63] as char } else { '=' });
    }
    out
}
