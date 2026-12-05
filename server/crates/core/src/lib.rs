//! sz-core — zdarzenia, podpisy, zegar hybrydowy, zaufanie (spec 05 §7, spec 03).
//!
//! Podpis obejmuje bajty `SignedEvent.body` dokładnie w takiej postaci, w jakiej zostały
//! podpisane lub odebrane. Weryfikacja nigdy nie serializuje `EventBody` ponownie.

mod json;
pub use json::{base64, kind_name, kind_of, payload_to_json};

use ed25519_dalek::{Signature, Signer, SigningKey, VerifyingKey};
use prost::Message;
use sha2::{Digest, Sha256};
use std::collections::HashMap;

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
pub struct Keypair {
    sk: SigningKey,
}

impl Keypair {
    pub fn from_seed(seed: [u8; 32]) -> Keypair {
        Keypair { sk: SigningKey::from_bytes(&seed) }
    }
    pub fn public(&self) -> [u8; 32] {
        self.sk.verifying_key().to_bytes()
    }
    pub fn author_id(&self) -> AuthorId {
        author_of(&self.public())
    }
}

/// `AuthorId` klucza publicznego: SHA-256(klucz)[0..8].
pub fn author_of(pubkey: &[u8]) -> AuthorId {
    let h = Sha256::digest(pubkey);
    let mut a = [0u8; 8];
    a.copy_from_slice(&h[..8]);
    a
}

/// Nazwa roli w ziarnie klucza demo (`hq`, `dispatcher`, `driver`, `facility`, `warehouse`).
pub fn role_name(role: Role) -> &'static str {
    match role {
        Role::Hq => "hq",
        Role::Dispatcher => "dispatcher",
        Role::Driver => "driver",
        Role::Facility => "facility",
        Role::Warehouse => "warehouse",
        Role::Unspecified => "unspecified",
    }
}

/// Ziarno klucza demo: SHA-256("sztafeta-demo/" + demo_seed + "/" + rola + "/" + subject_id).
/// Sztab: rola `hq`, `subject_id` 0.
pub fn demo_seed(demo_seed: &str, role: Role, subject_id: u32) -> [u8; 32] {
    let s = format!("sztafeta-demo/{}/{}/{}", demo_seed, role_name(role), subject_id);
    Sha256::digest(s.as_bytes()).into()
}

/// Zegar hybrydowy: 48 bitów ms + 16 bitów licznika.
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct Hlc(pub u64);

impl Hlc {
    pub fn wall_ms(&self) -> u64 {
        self.0 >> 16
    }
    pub fn counter(&self) -> u16 {
        (self.0 & 0xFFFF) as u16
    }
}

/// Największe dopuszczalne wyprzedzenie zdalnego znacznika względem lokalnego zegara (5 min).
pub const HLC_MAX_AHEAD_MS: u64 = 5 * 60 * 1000;

#[derive(Debug, Clone, Default)]
pub struct HlcClock {
    last: u64,
}

impl HlcClock {
    /// Nadanie: `max(ostatni + 1, czas_ścienny_ms << 16)`.
    pub fn now(&mut self, wall_ms: u64) -> Hlc {
        let wall = (wall_ms & 0xFFFF_FFFF_FFFF) << 16;
        self.last = (self.last + 1).max(wall);
        Hlc(self.last)
    }
    /// Odbiór: `ostatni = max(ostatni, zdalny)`, o ile część czasowa zdalnego nie wyprzedza
    /// `wall_ms` o więcej niż 5 minut (HLC_MAX_AHEAD_MS); inaczej zegar się nie zmienia.
    pub fn observe(&mut self, remote: Hlc, wall_ms: u64) {
        if remote.wall_ms() <= wall_ms.saturating_add(HLC_MAX_AHEAD_MS) {
            self.last = self.last.max(remote.0);
        }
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

impl Reject {
    /// Krótki kod tekstowy, zgodny z polami `Stats.rejected` w `web/src/api/types.ts`.
    pub fn code(&self) -> &'static str {
        match self {
            Reject::Malformed => "malformed",
            Reject::UnknownAuthor => "unknown_author",
            Reject::BadSignature => "bad_signature",
            Reject::Revoked => "revoked",
            Reject::Unauthorized => "unauthorized",
            Reject::WrongScope => "wrong_scope",
            Reject::Expired => "expired",
        }
    }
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

/// Buduje i podpisuje zdarzenie. Podpis jest liczony nad dokładnie tymi bajtami, które trafiają do `body`.
pub fn sign_event(kp: &Keypair, seq: u64, hlc: Hlc, ttl_s: u32, payload: Payload) -> SignedEvent {
    let body = pb::EventBody {
        author: kp.author_id().to_vec(),
        seq,
        hlc: hlc.0,
        ttl_s,
        payload: Some(payload),
    }
    .encode_to_vec();
    let sig = kp.sk.sign(&body).to_bytes().to_vec();
    SignedEvent { body, sig }
}

/// Znany autor: klucz, rola i podmiot z nadania (albo sztab).
#[derive(Debug, Clone)]
struct Known {
    key: VerifyingKey,
    role: Role,
    subject: u32,
    /// `seq` sztabu nadania (0 dla korzenia); przy kilku nadaniach tego samego klucza wygrywa najniższy.
    grant_seq: u64,
}

/// Rejestr zaufania: klucz sztabu, nadania (`KeyGrant`), unieważnienia (`KeyRevoked`).
#[derive(Debug, Clone)]
pub struct Trust {
    known: HashMap<AuthorId, Known>,
    /// autor → ostatni ważny `seq` (przy kilku unieważnieniach obowiązuje najmniejszy).
    revoked: HashMap<AuthorId, u64>,
    hq: AuthorId,
}

impl Trust {
    /// `hq_pubkey` musi być poprawnym kluczem Ed25519 (panikuje przy błędnym: to błąd konfiguracji).
    pub fn new(hq_pubkey: [u8; 32]) -> Trust {
        let key = VerifyingKey::from_bytes(&hq_pubkey).expect("klucz sztabu: niepoprawny punkt Ed25519");
        let hq = author_of(&hq_pubkey);
        let mut known = HashMap::new();
        known.insert(hq, Known { key, role: Role::Hq, subject: 0, grant_seq: 0 });
        Trust { known, revoked: HashMap::new(), hq }
    }

    /// `AuthorId` sztabu (korzenia zaufania).
    pub fn hq_author(&self) -> AuthorId {
        self.hq
    }

    /// Rola i podmiot znanego autora.
    pub fn role_of(&self, author: &AuthorId) -> Option<(Role, u32)> {
        self.known.get(author).map(|k| (k.role, k.subject))
    }

    pub fn verify(&self, ev: &SignedEvent, now_ms: u64, origin: Origin) -> Result<Verified, Reject> {
        // 1. Dekodowanie.
        let body = pb::EventBody::decode(ev.body.as_slice()).map_err(|_| Reject::Malformed)?;
        let author: AuthorId = body.author.as_slice().try_into().map_err(|_| Reject::Malformed)?;
        let sig: [u8; 64] = ev.sig.as_slice().try_into().map_err(|_| Reject::Malformed)?;
        if body.seq == 0 {
            return Err(Reject::Malformed); // dziennik autora zaczyna się od 1
        }
        let payload = body.payload.clone().ok_or(Reject::Malformed)?;
        if let Payload::KeyGrant(g) = &payload {
            // Nadanie z błędnym kluczem albo bez roli nie ma sensu; to uszkodzone zdarzenie.
            let pk: [u8; 32] = g.pubkey.as_slice().try_into().map_err(|_| Reject::Malformed)?;
            VerifyingKey::from_bytes(&pk).map_err(|_| Reject::Malformed)?;
            match Role::try_from(g.role) {
                // Rola HQ nie jest nadawalna: jedynym korzeniem jest klucz sztabu z konfiguracji.
                Ok(Role::Unspecified) | Err(_) => return Err(Reject::Malformed),
                // Od sztabu: Malformed. Od kogokolwiek innego grant i tak skończy jako Unauthorized.
                Ok(Role::Hq) if author == self.hq => return Err(Reject::Malformed),
                Ok(_) => {}
            }
        }
        // 2. Autor znany.
        let known = self.known.get(&author).ok_or(Reject::UnknownAuthor)?;
        // 3. Podpis nad bajtami `body` w postaci otrzymanej.
        known
            .key
            .verify_strict(&ev.body, &Signature::from_bytes(&sig))
            .map_err(|_| Reject::BadSignature)?;
        // 4. Unieważnienie.
        if let Some(&last) = self.revoked.get(&author) {
            if body.seq > last {
                return Err(Reject::Revoked);
            }
        }
        // 5. Rola.
        let root_only = matches!(payload, Payload::KeyGrant(_) | Payload::KeyRevoked(_));
        if (root_only && author != self.hq) || !authorized(known.role, known.subject, &payload) {
            return Err(Reject::Unauthorized);
        }
        // 6. Zakres.
        let scope = scope_of(&payload);
        let scope_ok = match origin {
            Origin::Local => true,
            Origin::Mesh => scope == Scope::Mesh,
            Origin::Gateway => scope != Scope::Server,
        };
        if !scope_ok {
            return Err(Reject::WrongScope);
        }
        // 7. Ważność: `now_ms >= wall_ms(hlc) + ttl_s * 1000` oznacza wygaśnięcie.
        let hlc = Hlc(body.hlc);
        if is_expired(hlc, body.ttl_s, now_ms) {
            return Err(Reject::Expired);
        }
        Ok(Verified {
            author,
            seq: body.seq,
            hlc,
            ttl_s: body.ttl_s,
            class: class_of(&payload),
            scope,
            payload,
            raw: ev.clone(),
        })
    }

    /// Przyjmuje `KeyGrant` i `KeyRevoked` wyłącznie od autora = sztab (sprawdzane po tożsamości,
    /// także gdy `v` nie pochodzi z `verify`); inne ładunki i innych autorów ignoruje. Operacja jest
    /// idempotentna i niezależna od kolejności: przy kilku nadaniach tego samego klucza obowiązuje
    /// nadanie o najniższym `seq` sztabu; przy kilku unieważnieniach najmniejszy `last_valid_seq`.
    /// Sztabu (korzenia) nie można ani nadać ponownie, ani unieważnić.
    pub fn apply(&mut self, v: &Verified) {
        if v.author != self.hq {
            return;
        }
        match &v.payload {
            Payload::KeyGrant(g) => {
                let Ok(pk) = <[u8; 32]>::try_from(g.pubkey.as_slice()) else { return };
                let Ok(key) = VerifyingKey::from_bytes(&pk) else { return };
                let role = match Role::try_from(g.role) {
                    Ok(Role::Unspecified) | Ok(Role::Hq) | Err(_) => return,
                    Ok(r) => r,
                };
                let id = author_of(&pk);
                if id == self.hq {
                    return;
                }
                let new = Known { key, role, subject: g.subject_id, grant_seq: v.seq };
                match self.known.get(&id) {
                    Some(old) if old.grant_seq <= v.seq => {}
                    _ => {
                        self.known.insert(id, new);
                    }
                }
            }
            Payload::KeyRevoked(r) => {
                let Ok(a) = AuthorId::try_from(r.author.as_slice()) else { return };
                if a == self.hq {
                    return;
                }
                self.revoked
                    .entry(a)
                    .and_modify(|l| *l = (*l).min(r.last_valid_seq))
                    .or_insert(r.last_valid_seq);
            }
            _ => {}
        }
    }
}

/// Czy zdarzenie wygasło: `ttl_s > 0` i `now_ms >= wall_ms(hlc) + ttl_s * 1000`.
pub fn is_expired(hlc: Hlc, ttl_s: u32, now_ms: u64) -> bool {
    ttl_s > 0 && now_ms >= hlc.wall_ms().saturating_add(ttl_s as u64 * 1000)
}

/// Tabela „Kto może co napisać” (spec 03 §2), tylko warunki bezstanowe.
/// Warunków zależnych od stanu (kolejka, propozycje, `to_site` zlecenia, firma oferty/pojazdu) nie sprawdza.
fn authorized(role: Role, subject: u32, p: &Payload) -> bool {
    use crate::pb::event_body::Payload::*;
    match p {
        KeyGrant(_) | KeyRevoked(_) | SiteUpsert(_) | Order(_) | Proposal(_) | Announcement(_) | OfferIssued(_) => {
            role == Role::Hq
        }
        SiteStatus(m) => role == Role::Hq || (role == Role::Facility && m.site_id == subject),
        Need(m) => role == Role::Facility && m.site_id == subject,
        ProposalAnswer(_) | OrderProgress(_) => role == Role::Driver,
        DeliveryConfirmed(_) => role == Role::Facility,
        Obstruction(_) => matches!(role, Role::Driver | Role::Dispatcher | Role::Hq),
        Chat(_) => true,
        Beacon(m) => role == Role::Driver && m.vehicle_id == subject,
        StockSet(m) => role == Role::Hq || (role == Role::Warehouse && m.site_id == subject),
        OfferAnswered(m) => match pb::OfferAnswer::try_from(m.answer) {
            Ok(pb::OfferAnswer::Accept) | Ok(pb::OfferAnswer::Reject) => role == Role::Dispatcher,
            Ok(pb::OfferAnswer::Expired) => role == Role::Hq,
            _ => false,
        },
        VehicleAvail(_) => role == Role::Dispatcher,
    }
}

/// Klasa priorytetu transmisji (0 najpierw), spec 03 §2 i §6.
/// Zdarzenia zakresu „serwer” dostają 9 (jak w kolumnie `class` magazynu, spec 03 §8).
pub fn class_of(p: &Payload) -> u8 {
    use crate::pb::event_body::Payload::*;
    match p {
        KeyGrant(_) | KeyRevoked(_) => 0,
        SiteUpsert(_) | SiteStatus(_) => 3,
        Need(m) => {
            if m.life_threat || m.lasts_min <= 120 {
                0
            } else {
                1
            }
        }
        Order(m) => {
            if m.critical {
                0
            } else {
                1
            }
        }
        Proposal(_) | ProposalAnswer(_) | OrderProgress(_) | DeliveryConfirmed(_) => 1,
        Obstruction(_) => 2,
        Announcement(m) => {
            if m.alarm {
                0
            } else {
                3
            }
        }
        Chat(_) => 4,
        Beacon(_) => 5,
        StockSet(_) => 1,
        OfferIssued(_) | OfferAnswered(_) | VehicleAvail(_) => 9,
    }
}

pub fn scope_of(p: &Payload) -> Scope {
    use crate::pb::event_body::Payload::*;
    match p {
        StockSet(_) => Scope::Direct,
        OfferIssued(_) | OfferAnswered(_) | VehicleAvail(_) => Scope::Server,
        _ => Scope::Mesh,
    }
}

/// Domyślny TTL w sekundach (0 = bez wygasania). `demo`: krótsze utrudnienia.
pub fn default_ttl_s(p: &Payload, demo: bool) -> u32 {
    use crate::pb::event_body::Payload::*;
    match p {
        Obstruction(_) => {
            if demo {
                600
            } else {
                7200
            }
        }
        Announcement(_) | Chat(_) => 86400,
        Beacon(_) => 600,
        _ => 0,
    }
}

/// Długość (w bajtach UTF-8) rozsądnej reprezentacji JSON zdarzenia z podpisem — do licznika
/// „odpowiednik JSON”. Liczymy zwarty JSON (bez spacji) obiektu
/// `{"author":"<hex 16>","seq":N,"hlc":N,"ttl_s":N,"type":"<nazwa pola oneof>","payload":{pola},"sig":"<base64 podpisu>"}`,
/// gdzie `payload` ma zapis z [`payload_to_json`] (nazwy pól jak w proto, enumy liczbowo, pola domyślne też jawnie).
pub fn json_equiv_len(v: &Verified) -> usize {
    let doc = serde_json::json!({
        "author": hex::encode(v.author),
        "seq": v.seq,
        "hlc": v.hlc.0,
        "ttl_s": v.ttl_s,
        "type": kind_name(&v.payload),
        "payload": payload_to_json(&v.payload),
        "sig": base64(&v.raw.sig),
    });
    doc.to_string().len()
}

#[cfg(test)]
impl Keypair {
    /// Podpis dowolnych bajtów (tylko do budowania zepsutych zdarzeń w testach).
    fn sk_sign(&self, data: &[u8]) -> Vec<u8> {
        self.sk.sign(data).to_bytes().to_vec()
    }
}

#[cfg(test)]
mod gen_vectors;
#[cfg(test)]
mod smoke;
