//! Ręcznie budowane zdarzenia do testów, pomiarów i wektorów: NIE są podpisane kluczem
//! (podpis to deterministyczne bajty pseudolosowe), więc nie przejdą `Trust::verify`.
//! Pozwalają testować zakresy, magazyny, wybór brakujących i kompresję bez logiki `sz-core`.

use prost::Message;
use sha2::{Digest, Sha256};
use sz_core::pb::{self, EventBody, SignedEvent};
use sz_core::{AuthorId, Hlc, Payload, Scope, Verified};

use crate::store::{kind_of, scope_of_kind};

/// Deterministyczne 64 bajty „podpisu” z ziarna.
pub fn fake_sig(author: AuthorId, seq: u64) -> Vec<u8> {
    let mut out = Vec::with_capacity(64);
    let mut block = 0u8;
    while out.len() < 64 {
        let mut h = Sha256::new();
        h.update(b"sztafeta-fake-sig");
        h.update(author);
        h.update(seq.to_le_bytes());
        h.update([block]);
        out.extend_from_slice(&h.finalize());
        block += 1;
    }
    out.truncate(64);
    out
}

/// Zdarzenie o podanych polach. `wall_ms` to czas w `hlc` (licznik 0); zakres wynika z typu
/// ładunku, a klasę podaje wołający (normalnie `sz_core::class_of`).
pub fn fake_event(author: AuthorId, seq: u64, wall_ms: u64, ttl_s: u32, class: u8, payload: Payload) -> Verified {
    let hlc = Hlc(wall_ms << 16);
    let body = EventBody {
        author: author.to_vec(),
        seq,
        hlc: hlc.0,
        ttl_s,
        payload: Some(payload.clone()),
    }
    .encode_to_vec();
    let scope: Scope = scope_of_kind(kind_of(&payload));
    Verified {
        author,
        seq,
        hlc,
        ttl_s,
        payload,
        class,
        scope,
        raw: SignedEvent { body, sig: fake_sig(author, seq) },
    }
}

/// Typowa potrzeba (`NeedReported`) do pomiarów.
pub fn need_payload(site_id: u32, product: pb::Product, qty: u32, lasts_min: u32, note: &str) -> Payload {
    Payload::Need(pb::NeedReported {
        site_id,
        product: product as i32,
        qty,
        lasts_min,
        life_threat: false,
        rate_per_h: 0,
        note: note.to_string(),
        supersedes_seq: 0,
    })
}
