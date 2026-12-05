//! Generator wektorów zgodności Rust ↔ Dart (testdata/vectors/core_*.json).
//!
//! Uruchomienie: `cargo test -p sz-core -- --ignored gen_vectors` (z katalogu `server/`).
//! Generacja jest deterministyczna: stała fraza demo, stałe czasy, podpis Ed25519 bez losowości.
//!
//! FORMAT (wszystkie pliki: UTF-8 JSON; `*_hex` = małe litery hex; enumy w polach ładunku = liczby proto;
//! pola ładunku mają nazwy z `proto/sztafeta.proto`, `bytes` jako hex, `Why` jako obiekt albo null):
//!
//! `core_keys.json`
//!   { "demo_seed": "<fraza>",
//!     "keys": [ { "role": <liczba Role>, "role_name": "hq|dispatcher|driver|facility|warehouse",
//!                 "subject_id": u32, "seed_input": "sztafeta-demo/<fraza>/<rola>/<subject>",
//!                 "seed_hex": SHA-256(seed_input) 32 B, "pubkey_hex": 32 B, "author_id_hex": 8 B } ] }
//!
//! `core_events.json`
//!   { "demo_seed", "now_ms": czas weryfikacji, "origin": "local",
//!     "hq_pubkey_hex",
//!     "grants": [ {"body_hex","sig_hex"} ],   // KeyGrant-y sztabu; zastosuj je w Trust przed weryfikacją reszty
//!     "events": [ { "name", "type": nazwa pola oneof, "kind": numer pola oneof,
//!                   "author": {"role_name","subject_id","author_id_hex"},   // klucz = demo_seed(fraza, rola, subject)
//!                   "seq", "hlc" (u64), "hlc_ms", "hlc_counter", "ttl_s",
//!                   "payload": {pola wejściowe},
//!                   "body_hex": bajty EventBody, "sig_hex": podpis 64 B,
//!                   "class": 0..5 albo 9 (serwer), "scope": "mesh|direct|server" } ] }
//!   Dart: z pól wejściowych ma zbudować identyczne `body_hex` i `sig_hex`, a z `body_hex` odtworzyć kind/klasę/zakres.
//!
//! `core_rejects.json`
//!   { "demo_seed", "hq_pubkey_hex",
//!     "cases": [ { "name",
//!                  "setup": [ {"body_hex","sig_hex"} ],  // zdarzenia sztabu, kolejno: verify(Local) + apply
//!                  "event": {"body_hex","sig_hex"},
//!                  "origin": "local|mesh|gateway", "now_ms",
//!                  "expect": "ok" albo nazwa przyczyny: Malformed|UnknownAuthor|BadSignature|Revoked|Unauthorized|WrongScope|Expired } ] }
//!   Dart: nowy Trust(hq_pubkey), zastosuj `setup`, zweryfikuj `event` z podanym origin i now_ms, porównaj z `expect`.

use super::*;
use serde_json::{json, Value};
use std::path::PathBuf;

pub(crate) const PHRASE: &str = "sztafeta-bhl-2026";
pub(crate) const T0: u64 = 1_780_000_000_000;
pub(crate) const NOW: u64 = T0 + 60_000;

#[derive(Clone, Copy)]
pub(crate) struct Actor {
    pub role: Role,
    pub subject: u32,
}

impl Actor {
    pub fn kp(&self) -> Keypair {
        Keypair::from_seed(demo_seed(PHRASE, self.role, self.subject))
    }
}

pub(crate) const HQ: Actor = Actor { role: Role::Hq, subject: 0 };
pub(crate) const DISP: Actor = Actor { role: Role::Dispatcher, subject: 1 };
pub(crate) const DRV: Actor = Actor { role: Role::Driver, subject: 1 };
pub(crate) const FAC: Actor = Actor { role: Role::Facility, subject: 1 };
pub(crate) const WH: Actor = Actor { role: Role::Warehouse, subject: 1 };
pub(crate) const STRANGER: Actor = Actor { role: Role::Driver, subject: 99 };

pub(crate) fn roster() -> Vec<Actor> {
    vec![
        HQ,
        DISP,
        Actor { role: Role::Dispatcher, subject: 2 },
        DRV,
        Actor { role: Role::Driver, subject: 2 },
        FAC,
        Actor { role: Role::Facility, subject: 2 },
        WH,
        Actor { role: Role::Warehouse, subject: 2 },
    ]
}

/// HLC wektora: czas T0 + `i` s, licznik `i`.
pub(crate) fn hlc_at(i: u64) -> Hlc {
    Hlc(((T0 + i * 1000) << 16) | i)
}

pub(crate) fn grant_payload(a: &Actor) -> Payload {
    Payload::KeyGrant(pb::KeyGrant {
        pubkey: a.kp().public().to_vec(),
        role: a.role as i32,
        subject_id: a.subject,
        name: format!("{}-{}", role_name(a.role), a.subject),
    })
}

/// KeyGrant-y sztabu dla wszystkich z `roster()` poza sztabem; `hq_seq` rośnie od 1.
pub(crate) fn grants() -> Vec<SignedEvent> {
    let hq = HQ.kp();
    roster()
        .iter()
        .filter(|a| a.role != Role::Hq)
        .enumerate()
        .map(|(i, a)| sign_event(&hq, i as u64 + 1, hlc_at(i as u64), 0, grant_payload(a)))
        .collect()
}

pub(crate) fn trust_with(setup: &[SignedEvent]) -> Trust {
    let mut t = Trust::new(HQ.kp().public());
    for g in setup {
        let v = t.verify(g, NOW, Origin::Local).expect("setup musi być poprawny");
        t.apply(&v);
    }
    t
}

fn ev_json(e: &SignedEvent) -> Value {
    json!({"body_hex": hex::encode(&e.body), "sig_hex": hex::encode(&e.sig)})
}

fn scope_name(s: Scope) -> &'static str {
    match s {
        Scope::Mesh => "mesh",
        Scope::Direct => "direct",
        Scope::Server => "server",
    }
}

fn origin_name(o: Origin) -> &'static str {
    match o {
        Origin::Local => "local",
        Origin::Mesh => "mesh",
        Origin::Gateway => "gateway",
    }
}

fn write(name: &str, v: &Value) {
    let dir = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../../testdata/vectors");
    std::fs::create_dir_all(&dir).unwrap();
    let mut s = serde_json::to_string_pretty(v).unwrap();
    s.push('\n');
    std::fs::write(dir.join(name), s).unwrap();
}

// ───────────────────────── Zdarzenia ─────────────────────────

fn need(site: u32, life: bool, lasts: u32, note: &str) -> Payload {
    Payload::Need(pb::NeedReported {
        site_id: site,
        product: pb::Product::Water as i32,
        qty: 12,
        lasts_min: lasts,
        life_threat: life,
        rate_per_h: 3,
        note: note.into(),
        supersedes_seq: 0,
    })
}

fn order(critical: bool) -> Payload {
    Payload::Order(pb::OrderSet {
        order_id: 7,
        version: 2,
        status: pb::OrderStatus::Active as i32,
        need_author: vec![0xa1, 0xb2, 0xc3, 0xd4, 0xe5, 0xf6, 0x07, 0x18],
        need_seq: 42,
        product: pb::Product::Meds as i32,
        qty: 3,
        from_site: 4,
        to_site: 1,
        deadline_s: 1_780_003_600,
        critical,
    })
}

/// (nazwa, autor, ttl_s, ładunek) — każdy typ zdarzenia co najmniej raz, plus warianty klasy.
fn event_defs() -> Vec<(&'static str, Actor, u32, Payload)> {
    let driver_obs = Payload::Obstruction(pb::ObstructionObs {
        edge_id: 1234,
        kind: pb::ObstructionKind::Flooded as i32,
        passable: false,
        lat_e5: 5_222_970,
        lon_e5: 2_101_220,
    });
    vec![
        ("key_grant", HQ, 0, grant_payload(&Actor { role: Role::Facility, subject: 3 })),
        ("key_revoked", HQ, 0, Payload::KeyRevoked(pb::KeyRevoked { author: vec![1, 2, 3, 4, 5, 6, 7, 8], last_valid_seq: 5 })),
        ("site_upsert", HQ, 0, Payload::SiteUpsert(pb::SiteUpsert {
            site_id: 1,
            kind: pb::SiteKind::Hospital as i32,
            name: "Szpital Wolski".into(),
            lat_e5: 5_225_000,
            lon_e5: 2_093_000,
            contact: "+48 22 000 00 00".into(),
        })),
        ("site_status_facility", FAC, 0, Payload::SiteStatus(pb::SiteStatusSet {
            site_id: 1,
            avail: pb::Availability::Limited as i32,
            lacking: vec![pb::Product::Water as i32, pb::Product::Meds as i32],
            note: "brak miejsc na OIOM".into(),
            free_places: None,
        })),
        ("site_status_hq", HQ, 0, Payload::SiteStatus(pb::SiteStatusSet {
            site_id: 2,
            avail: pb::Availability::Closed as i32,
            lacking: vec![],
            note: String::new(),
            free_places: None,
        })),
        ("need_life_threat", FAC, 0, need(1, true, 600, "")),
        ("need_lasts_120", FAC, 0, need(1, false, 120, "zostało na 2 h")),
        ("need_lasts_121", FAC, 0, need(1, false, 121, "")),
        ("order_critical", HQ, 0, order(true)),
        ("order_normal", HQ, 0, order(false)),
        ("proposal", HQ, 0, Payload::Proposal(pb::Proposal {
            proposal_id: 11,
            kind: pb::ProposalKind::Add as i32,
            order_id: 7,
            vehicle_id: 1,
            position: 0,
            why: Some(pb::Why {
                code: pb::WhyCode::Fastest as i32,
                alt_vehicle_id: 2,
                delta_min: 9,
                free_units: 4,
                refused_carrier_id: 0,
                source_site: 4,
                far_source: false,
                critical: true,
            }),
        })),
        ("proposal_answer", DRV, 0, Payload::ProposalAnswer(pb::ProposalAnswer { proposal_id: 11, accept: true })),
        ("order_progress", DRV, 0, Payload::OrderProgress(pb::OrderProgress { order_id: 7, stage: pb::Stage::PickedUp as i32 })),
        ("delivery_confirmed", FAC, 0, Payload::DeliveryConfirmed(pb::DeliveryConfirmed { order_id: 7, qty_received: 3, lasts_min: 480 })),
        ("obstruction_driver", DRV, 7200, driver_obs.clone()),
        ("obstruction_dispatcher_demo_ttl", DISP, 600, driver_obs),
        ("chat", FAC, 86400, Payload::Chat(pb::ChatMessage { to: vec![], text: "Czy dojedziecie przed 18?".into() })),
        ("announcement_alarm", HQ, 86400, Payload::Announcement(pb::Announcement { text: "Alarm powodziowy".into(), alarm: true })),
        ("announcement_plain", HQ, 86400, Payload::Announcement(pb::Announcement { text: "Zbiórka o 16:00".into(), alarm: false })),
        ("beacon", DRV, 600, Payload::Beacon(pb::PositionBeacon {
            vehicle_id: 1,
            lat_e5: 5_223_456,
            lon_e5: -1_234,
            battery_pct: 71,
        })),
        ("stock_set_warehouse", WH, 0, Payload::StockSet(pb::StockSet { site_id: 1, product: pb::Product::Food as i32, qty: 250 })),
        ("stock_set_hq", HQ, 0, Payload::StockSet(pb::StockSet { site_id: 2, product: pb::Product::Fuel as i32, qty: 0 })),
        ("offer_issued", HQ, 0, Payload::OfferIssued(pb::OfferIssued {
            offer_id: 5,
            order_id: 7,
            carrier_id: 1,
            vehicle_id: 1,
            from_site: 4,
            timeout_s: 120,
        })),
        ("offer_answered_accept", DISP, 0, Payload::OfferAnswered(pb::OfferAnswered { offer_id: 5, answer: pb::OfferAnswer::Accept as i32 })),
        ("offer_answered_expired", HQ, 0, Payload::OfferAnswered(pb::OfferAnswered { offer_id: 5, answer: pb::OfferAnswer::Expired as i32 })),
        ("vehicle_avail", DISP, 0, Payload::VehicleAvail(pb::VehicleAvailability { vehicle_id: 1, available: true })),
    ]
}

fn gen_keys() -> Value {
    let keys: Vec<Value> = roster()
        .iter()
        .map(|a| {
            let kp = a.kp();
            json!({
                "role": a.role as i32,
                "role_name": role_name(a.role),
                "subject_id": a.subject,
                "seed_input": format!("sztafeta-demo/{}/{}/{}", PHRASE, role_name(a.role), a.subject),
                "seed_hex": hex::encode(demo_seed(PHRASE, a.role, a.subject)),
                "pubkey_hex": hex::encode(kp.public()),
                "author_id_hex": hex::encode(kp.author_id()),
            })
        })
        .collect();
    json!({"demo_seed": PHRASE, "keys": keys})
}

fn gen_events() -> Value {
    let setup = grants();
    let trust = trust_with(&setup);
    let mut seqs: HashMap<AuthorId, u64> = HashMap::new();
    // sztab ma już seq 1..n na nadania
    seqs.insert(HQ.kp().author_id(), setup.len() as u64);
    let mut events = vec![];
    for (i, (name, actor, ttl, payload)) in event_defs().into_iter().enumerate() {
        let kp = actor.kp();
        let seq = {
            let s = seqs.entry(kp.author_id()).or_insert(0);
            *s += 1;
            *s
        };
        let hlc = hlc_at(100 + i as u64);
        let ev = sign_event(&kp, seq, hlc, ttl, payload.clone());
        let v = trust
            .verify(&ev, NOW, Origin::Local)
            .unwrap_or_else(|e| panic!("zdarzenie {name} nie przechodzi weryfikacji: {e}"));
        assert_eq!(v.class, class_of(&payload));
        events.push(json!({
            "name": name,
            "type": kind_name(&payload),
            "kind": kind_of(&payload),
            "author": {"role_name": role_name(actor.role), "subject_id": actor.subject,
                       "author_id_hex": hex::encode(kp.author_id())},
            "seq": seq,
            "hlc": hlc.0,
            "hlc_ms": hlc.wall_ms(),
            "hlc_counter": hlc.counter(),
            "ttl_s": ttl,
            "payload": payload_to_json(&payload),
            "body_hex": hex::encode(&ev.body),
            "sig_hex": hex::encode(&ev.sig),
            "class": v.class,
            "scope": scope_name(v.scope),
        }));
    }
    json!({
        "demo_seed": PHRASE,
        "now_ms": NOW,
        "origin": "local",
        "hq_pubkey_hex": hex::encode(HQ.kp().public()),
        "grants": setup.iter().map(ev_json).collect::<Vec<_>>(),
        "events": events,
    })
}

// ───────────────────────── Odrzucenia ─────────────────────────

struct Case {
    name: &'static str,
    setup: Vec<SignedEvent>,
    event: SignedEvent,
    origin: Origin,
    now_ms: u64,
    expect: Option<Reject>,
}

fn rej_name(r: Option<Reject>) -> String {
    match r {
        None => "ok".into(),
        Some(r) => format!("{r:?}"),
    }
}

fn at(actor: Actor, seq: u64, ttl: u32, p: Payload) -> SignedEvent {
    sign_event(&actor.kp(), seq, hlc_at(200 + seq), ttl, p)
}

fn revoke_for_seq0() -> SignedEvent {
    sign_event(&HQ.kp(), 105, hlc_at(405), 0, Payload::KeyRevoked(pb::KeyRevoked { author: FAC.kp().author_id().to_vec(), last_valid_seq: 5 }))
}

/// Pierwsze 32 bajty o wzorcu [i, 0, ..., 0], które nie są poprawnym punktem krzywej Ed25519.
fn off_curve_key() -> [u8; 32] {
    for i in 2u8..=255 {
        let mut k = [0u8; 32];
        k[0] = i;
        if VerifyingKey::from_bytes(&k).is_err() {
            return k;
        }
    }
    panic!("brak punktu spoza krzywej");
}

/// Dodaje rząd grupy L = 2^252 + 27742317777372353535851937790883648493 do S (bajty 32..64, little endian).
fn add_l_to_s(sig: &mut [u8]) {
    const L: [u8; 32] = [
        0xed, 0xd3, 0xf5, 0x5c, 0x1a, 0x63, 0x12, 0x58, 0xd6, 0x9c, 0xf7, 0xa2, 0xde, 0xf9, 0xde, 0x14, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
        0, 0, 0, 0x10,
    ];
    let mut carry = 0u16;
    for i in 0..32 {
        let s = sig[32 + i] as u16 + L[i] as u16 + carry;
        sig[32 + i] = s as u8;
        carry = s >> 8;
    }
    assert_eq!(carry, 0);
}

fn cases() -> Vec<Case> {
    let g = grants();
    let mut v: Vec<Case> = vec![];
    let mut add = |name, setup: &[SignedEvent], event: SignedEvent, origin, now_ms, expect| {
        v.push(Case { name, setup: setup.to_vec(), event, origin, now_ms, expect });
    };
    let obs = |kind_passable: bool| {
        Payload::Obstruction(pb::ObstructionObs {
            edge_id: 9,
            kind: pb::ObstructionKind::Blocked as i32,
            passable: kind_passable,
            lat_e5: 1,
            lon_e5: 2,
        })
    };
    let stock = |site| Payload::StockSet(pb::StockSet { site_id: site, product: pb::Product::Water as i32, qty: 5 });
    let status = |site| {
        Payload::SiteStatus(pb::SiteStatusSet { site_id: site, avail: pb::Availability::Open as i32, lacking: vec![], note: String::new(), free_places: None })
    };
    let answered = |a: pb::OfferAnswer| Payload::OfferAnswered(pb::OfferAnswered { offer_id: 5, answer: a as i32 });
    let offer = Payload::OfferIssued(pb::OfferIssued { offer_id: 5, order_id: 7, carrier_id: 1, vehicle_id: 1, from_site: 4, timeout_s: 120 });
    let good = at(FAC, 1, 0, need(1, true, 60, ""));
    let m = Origin::Mesh;
    let l = Origin::Local;
    let gw = Origin::Gateway;

    add("ok_need_facility", &g, good.clone(), m, NOW, None);

    // Malformed
    add("malformed_garbage_body", &g, SignedEvent { body: vec![0xff, 0xff, 0xff], sig: vec![0; 64] }, m, NOW, Some(Reject::Malformed));
    add("malformed_empty_body", &g, SignedEvent { body: vec![], sig: vec![0; 64] }, m, NOW, Some(Reject::Malformed));
    let mut short = good.clone();
    short.sig.pop();
    add("malformed_short_sig", &g, short, m, NOW, Some(Reject::Malformed));
    let nopay = pb::EventBody { author: FAC.kp().author_id().to_vec(), seq: 2, hlc: hlc_at(1).0, ttl_s: 0, payload: None }.encode_to_vec();
    let nopay_sig = FAC.kp().sk_sign(&nopay);
    add("malformed_no_payload", &g, SignedEvent { body: nopay, sig: nopay_sig }, m, NOW, Some(Reject::Malformed));
    let shortauthor = pb::EventBody {
        author: FAC.kp().author_id()[..7].to_vec(),
        seq: 2,
        hlc: hlc_at(1).0,
        ttl_s: 0,
        payload: Some(need(1, true, 60, "")),
    }
    .encode_to_vec();
    let shortauthor_sig = FAC.kp().sk_sign(&shortauthor);
    add("malformed_author_7_bytes", &g, SignedEvent { body: shortauthor, sig: shortauthor_sig }, m, NOW, Some(Reject::Malformed));

    // UnknownAuthor
    add("unknown_author_no_grant", &[], good.clone(), m, NOW, Some(Reject::UnknownAuthor));
    add("unknown_author_stranger", &g, at(STRANGER, 1, 0, Payload::Beacon(pb::PositionBeacon { vehicle_id: 99, lat_e5: 0, lon_e5: 0, battery_pct: 1 })), m, NOW, Some(Reject::UnknownAuthor));

    // BadSignature
    let mut f = at(DRV, 1, 0, Payload::ProposalAnswer(pb::ProposalAnswer { proposal_id: 11, accept: true }));
    add("ok_proposal_answer", &g, f.clone(), m, NOW, None);
    *f.body.last_mut().unwrap() ^= 1;
    add("bad_signature_body_flipped", &g, f, m, NOW, Some(Reject::BadSignature));
    let mut f = good.clone();
    f.sig[10] ^= 0x80;
    add("bad_signature_sig_flipped", &g, f, m, NOW, Some(Reject::BadSignature));
    let forged = pb::EventBody { author: FAC.kp().author_id().to_vec(), seq: 3, hlc: hlc_at(1).0, ttl_s: 0, payload: Some(need(1, true, 60, "")) }.encode_to_vec();
    let forged_sig = DRV.kp().sk_sign(&forged);
    add("bad_signature_foreign_key", &g, SignedEvent { body: forged, sig: forged_sig }, m, NOW, Some(Reject::BadSignature));

    // Revoked
    let revoke = sign_event(&HQ.kp(), 100, hlc_at(300), 0, Payload::KeyRevoked(pb::KeyRevoked { author: FAC.kp().author_id().to_vec(), last_valid_seq: 5 }));
    let mut gr = g.clone();
    gr.push(revoke);
    add("revoked_last_valid_seq_passes", &gr, at(FAC, 5, 0, need(1, true, 60, "")), m, NOW, None);
    add("revoked_seq_after_last_valid", &gr, at(FAC, 6, 0, need(1, true, 60, "")), m, NOW, Some(Reject::Revoked));
    add("revoked_before_unauthorized", &gr, at(FAC, 7, 0, obs(false)), m, NOW, Some(Reject::Revoked));
    add("revoked_other_author_unaffected", &gr, at(Actor { role: Role::Facility, subject: 2 }, 6, 0, need(2, false, 500, "")), m, NOW, None);

    // Unauthorized
    add("unauthorized_facility_obstruction", &g, at(FAC, 2, 0, obs(false)), m, NOW, Some(Reject::Unauthorized));
    add("unauthorized_facility_foreign_site_status", &g, at(FAC, 2, 0, status(2)), m, NOW, Some(Reject::Unauthorized));
    add("ok_facility_own_site_status", &g, at(FAC, 2, 0, status(1)), m, NOW, None);
    add("unauthorized_facility_foreign_need", &g, at(FAC, 2, 0, need(2, true, 10, "")), m, NOW, Some(Reject::Unauthorized));
    add("unauthorized_warehouse_foreign_stock", &g, at(WH, 1, 0, stock(2)), gw, NOW, Some(Reject::Unauthorized));
    add("ok_warehouse_own_stock_gateway", &g, at(WH, 1, 0, stock(1)), gw, NOW, None);
    add("ok_hq_stock_gateway", &g, at(HQ, 50, 0, stock(2)), gw, NOW, None);
    add("unauthorized_driver_foreign_beacon", &g, at(DRV, 2, 600, Payload::Beacon(pb::PositionBeacon { vehicle_id: 2, lat_e5: 0, lon_e5: 0, battery_pct: 1 })), m, NOW, Some(Reject::Unauthorized));
    add("unauthorized_driver_announcement", &g, at(DRV, 2, 0, Payload::Announcement(pb::Announcement { text: "x".into(), alarm: true })), m, NOW, Some(Reject::Unauthorized));
    add("unauthorized_dispatcher_key_grant", &g, at(DISP, 1, 0, grant_payload(&STRANGER)), m, NOW, Some(Reject::Unauthorized));
    add("unauthorized_hq_offer_accept", &g, at(HQ, 51, 0, answered(pb::OfferAnswer::Accept)), l, NOW, Some(Reject::Unauthorized));
    add("unauthorized_dispatcher_offer_expired", &g, at(DISP, 1, 0, answered(pb::OfferAnswer::Expired)), l, NOW, Some(Reject::Unauthorized));
    add("ok_dispatcher_offer_reject_local", &g, at(DISP, 1, 0, answered(pb::OfferAnswer::Reject)), l, NOW, None);
    add("ok_hq_offer_expired_local", &g, at(HQ, 52, 0, answered(pb::OfferAnswer::Expired)), l, NOW, None);
    add("ok_chat_any_role", &g, at(WH, 1, 86400, Payload::Chat(pb::ChatMessage { to: vec![], text: "hej".into() })), m, NOW, None);

    // Zakres
    add("wrong_scope_offer_mesh", &g, at(HQ, 53, 0, offer.clone()), m, NOW, Some(Reject::WrongScope));
    add("wrong_scope_offer_gateway", &g, at(HQ, 53, 0, offer.clone()), gw, NOW, Some(Reject::WrongScope));
    add("ok_offer_local", &g, at(HQ, 53, 0, offer.clone()), l, NOW, None);
    add("wrong_scope_stock_mesh", &g, at(WH, 1, 0, stock(1)), m, NOW, Some(Reject::WrongScope));
    add("wrong_scope_vehicle_avail_gateway", &g, at(DISP, 1, 0, Payload::VehicleAvail(pb::VehicleAvailability { vehicle_id: 1, available: false })), gw, NOW, Some(Reject::WrongScope));
    add("unauthorized_before_wrong_scope", &g, at(FAC, 2, 0, offer), m, NOW, Some(Reject::Unauthorized));

    // Wygasanie (granica: now == hlc_ms + ttl_s*1000 oznacza wygaśnięcie)
    let exp = sign_event(&DRV.kp(), 3, Hlc(T0 << 16), 600, obs(false));
    add("ok_ttl_one_ms_before_expiry", &g, exp.clone(), m, T0 + 599_999, None);
    add("expired_at_boundary", &g, exp.clone(), m, T0 + 600_000, Some(Reject::Expired));
    add("expired_long_after", &g, exp, m, T0 + 10_000_000, Some(Reject::Expired));
    let forever = sign_event(&DRV.kp(), 4, Hlc(T0 << 16), 0, obs(false));
    add("ok_ttl_zero_never_expires", &g, forever, m, T0 + 10_000_000_000, None);

    // ── Runda 1 recenzji: przypadki, w których Dart mógłby odrzucać inaczej ──
    let raw_grant = |role: i32, pubkey: Vec<u8>| {
        Payload::KeyGrant(pb::KeyGrant { pubkey, role, subject_id: 7, name: "x".into() })
    };
    add("malformed_seq_zero", &g, at(FAC, 0, 0, need(1, true, 60, "")), m, NOW, Some(Reject::Malformed));
    let mut gr0 = g.clone();
    gr0.push(revoke_for_seq0());
    add("malformed_seq_zero_does_not_bypass_revocation", &gr0, at(FAC, 0, 0, need(1, true, 60, "")), m, NOW, Some(Reject::Malformed));
    add("malformed_key_grant_role_hq", &g, at(HQ, 60, 0, raw_grant(Role::Hq as i32, Actor { role: Role::Hq, subject: 7 }.kp().public().to_vec())), m, NOW, Some(Reject::Malformed));
    add("malformed_key_grant_role_unspecified", &g, at(HQ, 61, 0, raw_grant(0, STRANGER.kp().public().to_vec())), m, NOW, Some(Reject::Malformed));
    add("malformed_key_grant_role_unknown_value", &g, at(HQ, 62, 0, raw_grant(77, STRANGER.kp().public().to_vec())), m, NOW, Some(Reject::Malformed));
    add("malformed_key_grant_pubkey_31_bytes", &g, at(HQ, 63, 0, raw_grant(Role::Driver as i32, STRANGER.kp().public()[..31].to_vec())), m, NOW, Some(Reject::Malformed));
    add("malformed_key_grant_pubkey_33_bytes", &g, at(HQ, 64, 0, raw_grant(Role::Driver as i32, [STRANGER.kp().public().to_vec(), vec![0]].concat())), m, NOW, Some(Reject::Malformed));
    add("malformed_key_grant_pubkey_not_on_curve", &g, at(HQ, 65, 0, raw_grant(Role::Driver as i32, off_curve_key().to_vec())), m, NOW, Some(Reject::Malformed));
    add("unauthorized_key_grant_from_dispatcher", &g, at(DISP, 2, 0, raw_grant(Role::Driver as i32, STRANGER.kp().public().to_vec())), m, NOW, Some(Reject::Unauthorized));
    add("unauthorized_key_grant_role_hq_from_dispatcher", &g, at(DISP, 4, 0, raw_grant(Role::Hq as i32, DISP.kp().public().to_vec())), m, NOW, Some(Reject::Unauthorized));
    add("unauthorized_key_revoked_from_dispatcher", &g, at(DISP, 3, 0, Payload::KeyRevoked(pb::KeyRevoked { author: DRV.kp().author_id().to_vec(), last_valid_seq: 0 })), m, NOW, Some(Reject::Unauthorized));
    add("unauthorized_key_revoked_from_driver", &g, at(DRV, 3, 0, Payload::KeyRevoked(pb::KeyRevoked { author: FAC.kp().author_id().to_vec(), last_valid_seq: 0 })), m, NOW, Some(Reject::Unauthorized));

    // Dwa nadania tego samego klucza w obu kolejnościach: obowiązuje nadanie o najniższym seq sztabu.
    let k = Actor { role: Role::Driver, subject: 5 };
    let g_low = sign_event(&HQ.kp(), 100, hlc_at(400), 0, grant_payload(&k));
    let g_high = sign_event(
        &HQ.kp(),
        101,
        hlc_at(401),
        0,
        raw_grant(Role::Facility as i32, k.kp().public().to_vec()),
    );
    let k_answer = at(k, 1, 0, Payload::ProposalAnswer(pb::ProposalAnswer { proposal_id: 11, accept: true }));
    let k_need = at(k, 2, 0, need(7, true, 10, ""));
    let k_beacon = at(k, 3, 600, Payload::Beacon(pb::PositionBeacon { vehicle_id: 5, lat_e5: 0, lon_e5: 0, battery_pct: 1 }));
    for (suffix, setup) in [("low_first", vec![g_low.clone(), g_high.clone()]), ("high_first", vec![g_high.clone(), g_low.clone()])] {
        // wynikowa rola: DRIVER, podmiot 5 (nadanie o seq 100)
        add(if suffix == "low_first" { "grant_twice_low_first_driver_answer_ok" } else { "grant_twice_high_first_driver_answer_ok" }, &setup, k_answer.clone(), m, NOW, None);
        add(if suffix == "low_first" { "grant_twice_low_first_driver_beacon_own_vehicle_ok" } else { "grant_twice_high_first_driver_beacon_own_vehicle_ok" }, &setup, k_beacon.clone(), m, NOW, None);
        add(if suffix == "low_first" { "grant_twice_low_first_facility_need_unauthorized" } else { "grant_twice_high_first_facility_need_unauthorized" }, &setup, k_need.clone(), m, NOW, Some(Reject::Unauthorized));
    }

    // Samounieważnienie sztabu nie wyłącza korzenia zaufania.
    let self_revoke = sign_event(&HQ.kp(), 110, hlc_at(410), 0, Payload::KeyRevoked(pb::KeyRevoked { author: HQ.kp().author_id().to_vec(), last_valid_seq: 1 }));
    add("hq_self_revocation_ignored", &[self_revoke.clone()], at(HQ, 120, 0, Payload::Announcement(pb::Announcement { text: "x".into(), alarm: true })), m, NOW, None);
    add("hq_self_revocation_ignored_grant_still_works", &[self_revoke], at(HQ, 121, 0, grant_payload(&STRANGER)), m, NOW, None);

    // Podpis niekanoniczny: S' = S + L (ta sama równość krzywej, ale S' >= L).
    let mut nc = good.clone();
    add_l_to_s(&mut nc.sig);
    add("bad_signature_non_canonical_s_plus_l", &g, nc, m, NOW, Some(Reject::BadSignature));

    // Niepoprawny UTF-8 w polu tekstowym: dekodowanie protobufu się nie udaje.
    let chat = pb::EventBody {
        author: FAC.kp().author_id().to_vec(),
        seq: 9,
        hlc: hlc_at(1).0,
        ttl_s: 86400,
        payload: Some(Payload::Chat(pb::ChatMessage { to: vec![], text: "AAAA".into() })),
    }
    .encode_to_vec();
    let pos = chat.windows(4).position(|w| w == b"AAAA").unwrap();
    let mut bad = chat;
    bad[pos..pos + 4].copy_from_slice(&[0xff, 0xfe, 0xfd, 0xfc]);
    let bad_sig = FAC.kp().sk_sign(&bad);
    add("malformed_invalid_utf8_in_text", &g, SignedEvent { body: bad, sig: bad_sig }, m, NOW, Some(Reject::Malformed));

    v
}

fn gen_rejects() -> Value {
    let mut out = vec![];
    for c in cases() {
        let t = trust_with(&c.setup);
        let got = t.verify(&c.event, c.now_ms, c.origin).err();
        assert_eq!(got, c.expect, "przypadek {}: oczekiwano {:?}, jest {:?}", c.name, c.expect, got);
        out.push(json!({
            "name": c.name,
            "setup": c.setup.iter().map(ev_json).collect::<Vec<_>>(),
            "event": ev_json(&c.event),
            "origin": origin_name(c.origin),
            "now_ms": c.now_ms,
            "expect": rej_name(c.expect),
        }));
    }
    json!({"demo_seed": PHRASE, "hq_pubkey_hex": hex::encode(HQ.kp().public()), "cases": out})
}

#[test]
#[ignore]
fn gen_vectors() {
    write("core_keys.json", &gen_keys());
    write("core_events.json", &gen_events());
    write("core_rejects.json", &gen_rejects());
}
