//! sz-core — zdarzenia, podpisy, zegar hybrydowy, zaufanie (spec 05 §7, spec 03).
//!
//! Szkielet S1: same sygnatury, ciała to `todo!()`. Logikę wypełnia paczka R1.
// Stuby: parametry są jeszcze nieużywane.
#![allow(unused_variables, dead_code)]

/// Typy wygenerowane z `proto/sztafeta.proto` (pakiet `sztafeta.v1`).
pub mod pb {
    include!(concat!(env!("OUT_DIR"), "/sztafeta.v1.rs"));
}

pub use pb::{Role, SignedEvent};

/// Ładunek zdarzenia (oneof `EventBody.payload`).
pub type Payload = pb::event_body::Payload;

/// 8 B = SHA-256(klucz publiczny)[0..8].
pub type AuthorId = [u8; 8];

/// Para kluczy Ed25519.
#[derive(Debug, Clone)]
pub struct Keypair;

impl Keypair {
    pub fn from_seed(seed: [u8; 32]) -> Keypair {
        todo!()
    }
    pub fn public(&self) -> [u8; 32] {
        todo!()
    }
    pub fn author_id(&self) -> AuthorId {
        todo!()
    }
}

/// Ziarno klucza demo: SHA-256("sztafeta-demo/" + demo_seed + "/" + rola + "/" + subject_id).
pub fn demo_seed(demo_seed: &str, role: Role, subject_id: u32) -> [u8; 32] {
    todo!()
}

/// Zegar hybrydowy: 48 bitów ms + 16 bitów licznika.
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct Hlc(pub u64);

impl Hlc {
    pub fn wall_ms(&self) -> u64 {
        todo!()
    }
    pub fn counter(&self) -> u16 {
        todo!()
    }
}

#[derive(Debug, Clone, Default)]
pub struct HlcClock;

impl HlcClock {
    pub fn now(&mut self, wall_ms: u64) -> Hlc {
        todo!()
    }
    pub fn observe(&mut self, remote: Hlc, wall_ms: u64) {
        todo!()
    }
}

/// Zakres zdarzenia. Direct: tylko autor → serwer (stany magazynów).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum Scope {
    Mesh,
    Direct,
    Server,
}

/// Skąd przyszło zdarzenie. Mesh odrzuca Direct i Server; Gateway (HTTP od telefonu) odrzuca Server.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum Origin {
    Local,
    Mesh,
    Gateway,
}

/// Przyczyny odrzucenia (kolejność weryfikacji: spec 03 §3).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, thiserror::Error)]
pub enum Reject {
    #[error("zdarzenie uszkodzone")]
    Malformed,
    #[error("nieznany autor")]
    UnknownAuthor,
    #[error("zły podpis")]
    BadSignature,
    #[error("klucz unieważniony")]
    Revoked,
    #[error("autor nie ma uprawnień")]
    Unauthorized,
    #[error("niewłaściwy zakres")]
    WrongScope,
    #[error("zdarzenie wygasło")]
    Expired,
}

/// Zdarzenie po pozytywnej weryfikacji.
#[derive(Debug, Clone)]
pub struct Verified {
    pub author: AuthorId,
    pub seq: u64,
    pub hlc: Hlc,
    pub ttl_s: u32,
    pub payload: Payload,
    pub class: u8,
    pub scope: Scope,
    pub raw: SignedEvent,
}

/// Buduje i podpisuje zdarzenie.
pub fn sign_event(kp: &Keypair, seq: u64, hlc: Hlc, ttl_s: u32, payload: Payload) -> SignedEvent {
    todo!()
}

/// Rejestr zaufania: klucz sztabu, nadania (`KeyGrant`), unieważnienia (`KeyRevoked`).
#[derive(Debug, Clone)]
pub struct Trust;

impl Trust {
    pub fn new(hq_pubkey: [u8; 32]) -> Trust {
        todo!()
    }
    pub fn verify(&self, ev: &SignedEvent, now_ms: u64, origin: Origin) -> Result<Verified, Reject> {
        todo!()
    }
    /// Przyjmuje `KeyGrant` i `KeyRevoked`; inne ładunki ignoruje.
    pub fn apply(&mut self, v: &Verified) {
        todo!()
    }
}

/// Klasa priorytetu transmisji (0 najpierw), spec 03 §2 i §6.
pub fn class_of(p: &Payload) -> u8 {
    todo!()
}

pub fn scope_of(p: &Payload) -> Scope {
    todo!()
}

pub fn default_ttl_s(p: &Payload, demo: bool) -> u32 {
    todo!()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn typy_proto_sa_dostepne() {
        let p: Payload = Payload::Announcement(pb::Announcement { text: "x".into(), alarm: false });
        assert!(matches!(p, Payload::Announcement(_)));
        assert_eq!(Role::Warehouse as i32, 5);
    }
}
