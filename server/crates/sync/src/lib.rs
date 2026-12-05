//! sz-sync — zakresy, magazyn zdarzeń, węzeł, sesja uzgadniania, kompresja (spec 05 §7, spec 03 §5).

pub mod compress;
#[cfg(test)]
mod dict_gen;
pub mod fixtures;
mod gateway;
mod node;
mod ranges;
mod session;
mod store;
#[cfg(test)]
mod tests;
#[cfg(test)]
mod real_tests;
#[cfg(test)]
mod real_order;

pub use compress::{
    decode_batch, encode_batch, pack_all, pack_first, DICT_V1, DICT_VERSION, MAX_BATCH_BYTES,
};
pub use gateway::{handle_sync, handle_sync_detailed, SyncClient, SyncOutcome};
pub use node::Node;
pub use ranges::{Have, RangeSet};
pub use session::{Frame, Session, SessionOut};
pub use store::{
    expires_ms, is_expired, kind_of, scope_of_kind, wire_cost, EventStore, MemStore, SqliteStore,
    StoredEvent, Via, HOP_RING, PEER_MEMORY,
};

use sz_core::pb::{EventBody, SignedEvent};
use sz_core::AuthorId;
use prost::Message;

/// `(autor, seq)` zdarzenia z jego bajtów (dekoduje tylko `EventBody`, bez weryfikacji podpisu).
pub fn event_key(ev: &SignedEvent) -> Option<(AuthorId, u64)> {
    let b = EventBody::decode(ev.body.as_slice()).ok()?;
    Some((AuthorId::try_from(b.author.as_slice()).ok()?, b.seq))
}
