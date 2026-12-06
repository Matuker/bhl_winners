//! Węzeł: zaufanie, magazyn, zegar, tożsamość urządzenia.

use sz_core::pb::SignedEvent;
use sz_core::{
    class_of, default_ttl_s, scope_of, sign_event, AuthorId, HlcClock, Keypair, Origin, Payload, Reject,
    Trust, Verified,
};

use crate::store::{EventStore, Via};

/// Węzeł: zaufanie, magazyn, zegar, tożsamość urządzenia.
pub struct Node {
    pub trust: Trust,
    pub store: Box<dyn EventStore>,
    pub clock: HlcClock,
    pub device: [u8; 8],
    pub label: String,
    /// Dolna granica numeru własnych zdarzeń (0 = brak). Nie wpływa na `Have`: numery poniżej
    /// pozostają dziurą. Symulator startuje tak nad granicami numeracji serwera po `demo/reset`.
    pub seq_base: u64,
    /// Autorzy, których klucze ma wyłącznie ten węzeł (serwer: sztab i spedytorzy). Ich zdarzenie
    /// przychodzące z zewnątrz, którego nie ma w magazynie, pochodzi z innego serwera albo sprzed
    /// wyczyszczenia dziennika: nie przyjmujemy go, a numerację autora podnosimy ponad jego numer.
    pub own_authors: std::collections::BTreeSet<AuthorId>,
    /// Ile takich obcych zdarzeń własnych autorów pominięto (licznik rośnie).
    pub foreign_own: u64,
}

impl Node {
    pub fn new(trust: Trust, store: Box<dyn EventStore>, device: [u8; 8], label: &str) -> Node {
        Node {
            trust,
            store,
            clock: HlcClock::default(),
            device,
            label: label.to_string(),
            seq_base: 0,
            own_authors: Default::default(),
            foreign_own: 0,
        }
    }

    /// Włącza tryb demo: `emit` używa wtedy `default_ttl_s(.., true)`. (Flaga leży w magazynie,
    /// żeby nie zmieniać pól `Node`.)
    pub fn set_demo(&mut self, demo: bool) {
        self.store.set_demo(demo);
    }

    /// Weryfikuje i zapisuje zdarzenie. `Ok(None)` = duplikat albo zdarzenie z numerem w granicy
    /// numeracji autora (po `demo/reset`: stare zdarzenie, które telefon ma jeszcze u siebie;
    /// pomijamy je po cichu, bez weryfikacji i bez zmiany stanu).
    /// Zapis nowego `KeyGrant`/`KeyRevoked` aktualizuje zaufanie; `KeyRevoked` usuwa z magazynu
    /// zdarzenia autora o `seq > last_valid_seq` (spec 03 §3). Błąd zapisu do magazynu to
    /// błąd krytyczny (panika), nie odrzucenie zdarzenia.
    pub fn ingest(
        &mut self,
        ev: SignedEvent,
        via: Via,
        origin: Origin,
        now_ms: u64,
    ) -> Result<Option<Verified>, Reject> {
        if let Some((author, seq)) = crate::event_key(&ev) {
            if seq <= self.store.seq_floor(author) {
                return Ok(None);
            }
        }
        let v = self.trust.verify(&ev, now_ms, origin)?;
        // Własny autor (klucz ma tylko ten węzeł), a zdarzenia nie ma u nas: historia innego serwera albo
        // sprzed wyczyszczenia. Poprawnie podpisane, ale nie nasze: pomijamy po cichu i podnosimy numerację,
        // żeby nasze następne zdarzenia miały numery wyższe niż wszystko, co ten telefon już „ma”.
        if self.own_authors.contains(&v.author) {
            if !self.store.have().contains(&v.author, v.seq) {
                self.store.raise_seq_floor(v.author, v.seq).expect("błąd zapisu granicy numeracji");
                self.foreign_own += 1;
            }
            return Ok(None);
        }
        let is_new = self.store.insert(&v, via, now_ms).expect("błąd zapisu zdarzenia do magazynu");
        if !is_new {
            return Ok(None);
        }
        self.trust.apply(&v);
        self.clock.observe(v.hlc, now_ms);
        self.purge_if_revoked(&v);
        Ok(Some(v))
    }

    /// Po unieważnieniu klucza usuwa z magazynu zdarzenia autora z `seq > last_valid_seq`.
    /// Wspólne dla przyjęcia z zewnątrz (`ingest`) i własnego wystawienia (`emit`).
    fn purge_if_revoked(&mut self, v: &Verified) {
        if let Payload::KeyRevoked(r) = &v.payload {
            if let Ok(author) = AuthorId::try_from(r.author.as_slice()) {
                self.store
                    .purge_author_after(author, r.last_valid_seq)
                    .expect("błąd czyszczenia magazynu po unieważnieniu klucza");
            }
        }
    }

    /// Tworzy, podpisuje i zapisuje własne zdarzenie (`Via::Local`) z domyślnym TTL (tryb normalny).
    pub fn emit(&mut self, kp: &Keypair, payload: Payload, now_ms: u64) -> Verified {
        let ttl = default_ttl_s(&payload, self.store.is_demo());
        self.emit_with_ttl(kp, payload, ttl, now_ms)
    }

    /// Jak `emit`, z jawnym TTL (np. tryb demo: `default_ttl_s(&payload, true)`).
    pub fn emit_with_ttl(&mut self, kp: &Keypair, payload: Payload, ttl_s: u32, now_ms: u64) -> Verified {
        let author = kp.author_id();
        let seq = self.store.next_seq(author).max(self.seq_base);
        let hlc = self.clock.now(now_ms);
        let raw = sign_event(kp, seq, hlc, ttl_s, payload.clone());
        let v = Verified {
            author,
            seq,
            hlc,
            ttl_s,
            class: class_of(&payload),
            scope: scope_of(&payload),
            payload,
            raw,
        };
        self.store.insert(&v, Via::Local, now_ms).expect("błąd zapisu zdarzenia do magazynu");
        self.trust.apply(&v);
        self.purge_if_revoked(&v);
        v
    }
}
