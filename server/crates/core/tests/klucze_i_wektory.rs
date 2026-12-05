//! R1 — klucze demo i wektory zgodności Rust ↔ Dart (spec 03 §3, 10 §2 „Klucze demo”, 10 §3).
//!
//! Ziarno klucza demo = SHA-256("sztafeta-demo/" + demo_seed + "/" + rola + "/" + subject_id),
//! AuthorId = SHA-256(klucz publiczny)[0..8]. Wartości liczymy tu niezależnie (sha2, ed25519-dalek),
//! a bajty zdarzeń odtwarzamy z PÓL WEJŚCIOWYCH wektora, nie z zdekodowanego `body_hex`.

mod common;

use common::*;
use ed25519_dalek::SigningKey;
use serde_json::Value;
use sha2::{Digest, Sha256};
use std::cell::RefCell;
use std::collections::BTreeSet;
use sz_core::pb;
use sz_core::*;

fn sha(b: &[u8]) -> [u8; 32] {
    Sha256::digest(b).into()
}

fn role_str(r: Role) -> &'static str {
    match r {
        Role::Hq => "hq",
        Role::Dispatcher => "dispatcher",
        Role::Driver => "driver",
        Role::Facility => "facility",
        Role::Warehouse => "warehouse",
        Role::Unspecified => unreachable!(),
    }
}

fn expected_seed(phrase: &str, role: Role, subject: u32) -> [u8; 32] {
    sha(format!("sztafeta-demo/{phrase}/{}/{subject}", role_str(role)).as_bytes())
}

// ───────────────────────── Klucze demo ─────────────────────────

#[test]
fn ziarno_klucza_demo_zgodne_z_definicja_spec() {
    let scen = json_file("data/scenario/warszawa.json");
    let phrase = scen["demo_seed"].as_str().expect("scenariusz ma demo_seed");
    assert_eq!(phrase, PHRASE);
    // Sztab: rola hq, subject_id 0.
    let mut ids: Vec<(Role, u32)> = vec![(Role::Hq, 0)];
    for i in scen["identities"].as_array().unwrap() {
        ids.push((role_from_name(i["role"].as_str().unwrap()), i["subject_id"].as_u64().unwrap() as u32));
    }
    // Każda rola co najmniej raz (dyspozytor, kierowca, placówka, magazynier są w scenariuszu).
    for r in [Role::Dispatcher, Role::Driver, Role::Facility, Role::Warehouse] {
        assert!(ids.iter().any(|(x, _)| *x == r), "scenariusz bez roli {r:?}");
    }
    let mut authors = BTreeSet::new();
    for (role, subject) in ids {
        let seed = demo_seed(phrase, role, subject);
        assert_eq!(seed, expected_seed(phrase, role, subject), "{role:?}/{subject}");
        let kp = Keypair::from_seed(seed);
        let pk = SigningKey::from_bytes(&seed).verifying_key().to_bytes();
        assert_eq!(kp.public(), pk, "{role:?}/{subject}: klucz publiczny z ziarna (Ed25519, RFC 8032)");
        let mut aid = [0u8; 8];
        aid.copy_from_slice(&sha(&pk)[..8]);
        assert_eq!(kp.author_id(), aid, "{role:?}/{subject}: AuthorId = SHA-256(pubkey)[0..8]");
        assert_eq!(author_of(&pk), aid);
        assert!(authors.insert(aid), "powtórzony AuthorId");
    }
}

#[test]
fn ziarno_rozroznia_role_podmiot_i_fraze() {
    let a = demo_seed(PHRASE, Role::Driver, 1);
    assert_ne!(a, demo_seed(PHRASE, Role::Facility, 1));
    assert_ne!(a, demo_seed(PHRASE, Role::Driver, 2));
    assert_ne!(a, demo_seed("inna-fraza", Role::Driver, 1));
    // Podmiot zapisany dziesiętnie, bez zer wiodących.
    assert_eq!(demo_seed(PHRASE, Role::Warehouse, 10), sha(b"sztafeta-demo/sztafeta-bhl-2026/warehouse/10"));
    assert_eq!(demo_seed(PHRASE, Role::Hq, 0), sha(b"sztafeta-demo/sztafeta-bhl-2026/hq/0"));
}

#[test]
fn wektor_core_keys() {
    let f = json_file("testdata/vectors/core_keys.json");
    let phrase = f["demo_seed"].as_str().unwrap();
    assert_eq!(phrase, PHRASE);
    let keys = f["keys"].as_array().unwrap();
    assert!(!keys.is_empty());
    let mut roles = BTreeSet::new();
    for k in keys {
        let role_name = k["role_name"].as_str().unwrap();
        let role = role_from_name(role_name);
        assert_eq!(k["role"].as_i64().unwrap(), role as i64, "numer roli zgodny z proto");
        roles.insert(role_name.to_string());
        let subject = k["subject_id"].as_u64().unwrap() as u32;
        let input = format!("sztafeta-demo/{phrase}/{role_name}/{subject}");
        assert_eq!(k["seed_input"].as_str().unwrap(), input);
        let seed = sha(input.as_bytes());
        assert_eq!(k["seed_hex"].as_str().unwrap(), hex::encode(seed), "{input}: seed");
        assert_eq!(demo_seed(phrase, role, subject), seed);
        let pk = SigningKey::from_bytes(&seed).verifying_key().to_bytes();
        assert_eq!(k["pubkey_hex"].as_str().unwrap(), hex::encode(pk), "{input}: pubkey");
        assert_eq!(Keypair::from_seed(seed).public(), pk);
        assert_eq!(k["author_id_hex"].as_str().unwrap(), hex::encode(&sha(&pk)[..8]), "{input}: author_id");
        assert_eq!(Keypair::from_seed(seed).author_id().to_vec(), sha(&pk)[..8].to_vec());
    }
    let want: BTreeSet<String> = ["hq", "dispatcher", "driver", "facility", "warehouse"].iter().map(|s| s.to_string()).collect();
    assert_eq!(roles, want, "wektor kluczy ma obejmować wszystkie role");
}

// ───────────────────────── Wektory zdarzeń ─────────────────────────

/// Buduje ładunek z pól wejściowych wektora i pilnuje, by użyto WSZYSTKICH pól (i tylko ich).
fn payload_from_json(ty: &str, p: &Value) -> Payload {
    let used = RefCell::new(BTreeSet::<String>::new());
    let get = |k: &str| -> &Value {
        used.borrow_mut().insert(k.to_string());
        p.get(k).unwrap_or_else(|| panic!("{ty}: brak pola {k}"))
    };
    let u = |k: &str| get(k).as_u64().unwrap_or_else(|| panic!("{ty}.{k}")) as u32;
    let u64f = |k: &str| get(k).as_u64().unwrap_or_else(|| panic!("{ty}.{k}"));
    let i = |k: &str| get(k).as_i64().unwrap_or_else(|| panic!("{ty}.{k}")) as i32;
    let b = |k: &str| get(k).as_bool().unwrap_or_else(|| panic!("{ty}.{k}"));
    let s = |k: &str| get(k).as_str().unwrap_or_else(|| panic!("{ty}.{k}")).to_string();
    let h = |k: &str| hex::decode(get(k).as_str().unwrap_or_else(|| panic!("{ty}.{k}"))).unwrap();
    let out = match ty {
        "key_grant" => Payload::KeyGrant(pb::KeyGrant { pubkey: h("pubkey"), role: i("role"), subject_id: u("subject_id"), name: s("name") }),
        "key_revoked" => Payload::KeyRevoked(pb::KeyRevoked { author: h("author"), last_valid_seq: u64f("last_valid_seq") }),
        "site_upsert" => Payload::SiteUpsert(pb::SiteUpsert {
            site_id: u("site_id"),
            kind: i("kind"),
            name: s("name"),
            lat_e5: i("lat_e5"),
            lon_e5: i("lon_e5"),
            contact: s("contact"),
        }),
        "site_status" => Payload::SiteStatus(pb::SiteStatusSet {
            site_id: u("site_id"),
            avail: i("avail"),
            lacking: get("lacking").as_array().unwrap().iter().map(|x| x.as_i64().unwrap() as i32).collect(),
            note: s("note"),
            free_places: None,
        }),
        "need" => Payload::Need(pb::NeedReported {
            site_id: u("site_id"),
            product: i("product"),
            qty: u("qty"),
            lasts_min: u("lasts_min"),
            life_threat: b("life_threat"),
            rate_per_h: u("rate_per_h"),
            note: s("note"),
            supersedes_seq: u64f("supersedes_seq"),
        }),
        "order" => Payload::Order(pb::OrderSet {
            order_id: u("order_id"),
            version: u("version"),
            status: i("status"),
            need_author: h("need_author"),
            need_seq: u64f("need_seq"),
            product: i("product"),
            qty: u("qty"),
            from_site: u("from_site"),
            to_site: u("to_site"),
            deadline_s: u64f("deadline_s"),
            critical: b("critical"),
        }),
        "proposal" => {
            let w = get("why");
            let why = if w.is_null() {
                None
            } else {
                let wu = |k: &str| w[k].as_u64().unwrap_or_else(|| panic!("why.{k}")) as u32;
                let wb = |k: &str| w[k].as_bool().unwrap_or_else(|| panic!("why.{k}"));
                assert_eq!(w.as_object().unwrap().len(), 8, "Why ma 8 pól");
                Some(pb::Why {
                    code: wu("code") as i32,
                    alt_vehicle_id: wu("alt_vehicle_id"),
                    delta_min: wu("delta_min"),
                    free_units: wu("free_units"),
                    refused_carrier_id: wu("refused_carrier_id"),
                    source_site: wu("source_site"),
                    far_source: wb("far_source"),
                    critical: wb("critical"),
                })
            };
            Payload::Proposal(pb::Proposal {
                proposal_id: u("proposal_id"),
                kind: i("kind"),
                order_id: u("order_id"),
                vehicle_id: u("vehicle_id"),
                position: u("position"),
                why,
            })
        }
        "proposal_answer" => Payload::ProposalAnswer(pb::ProposalAnswer { proposal_id: u("proposal_id"), accept: b("accept") }),
        "order_progress" => Payload::OrderProgress(pb::OrderProgress { order_id: u("order_id"), stage: i("stage") }),
        "delivery_confirmed" => Payload::DeliveryConfirmed(pb::DeliveryConfirmed {
            order_id: u("order_id"),
            qty_received: u("qty_received"),
            lasts_min: u("lasts_min"),
        }),
        "obstruction" => Payload::Obstruction(pb::ObstructionObs {
            edge_id: u("edge_id"),
            kind: i("kind"),
            passable: b("passable"),
            lat_e5: i("lat_e5"),
            lon_e5: i("lon_e5"),
        }),
        "chat" => Payload::Chat(pb::ChatMessage { to: h("to"), text: s("text") }),
        "announcement" => Payload::Announcement(pb::Announcement { text: s("text"), alarm: b("alarm") }),
        "beacon" => Payload::Beacon(pb::PositionBeacon {
            vehicle_id: u("vehicle_id"),
            lat_e5: i("lat_e5"),
            lon_e5: i("lon_e5"),
            battery_pct: u("battery_pct"),
        }),
        "stock_set" => Payload::StockSet(pb::StockSet { site_id: u("site_id"), product: i("product"), qty: u("qty") }),
        "offer_issued" => Payload::OfferIssued(pb::OfferIssued {
            offer_id: u("offer_id"),
            order_id: u("order_id"),
            carrier_id: u("carrier_id"),
            vehicle_id: u("vehicle_id"),
            from_site: u("from_site"),
            timeout_s: u("timeout_s"),
        }),
        "offer_answered" => Payload::OfferAnswered(pb::OfferAnswered { offer_id: u("offer_id"), answer: i("answer") }),
        "vehicle_avail" => Payload::VehicleAvail(pb::VehicleAvailability { vehicle_id: u("vehicle_id"), available: b("available") }),
        other => panic!("nieznany typ zdarzenia w wektorze: {other}"),
    };
    let keys: BTreeSet<String> = p.as_object().unwrap().keys().cloned().collect();
    assert_eq!(keys, *used.borrow(), "{ty}: pola wektora ≠ pola użyte do zbudowania ładunku");
    out
}

fn kind_number(ty: &str) -> u64 {
    match ty {
        "key_grant" => 10,
        "key_revoked" => 11,
        "site_upsert" => 12,
        "site_status" => 13,
        "need" => 14,
        "order" => 15,
        "proposal" => 17,
        "proposal_answer" => 18,
        "order_progress" => 19,
        "delivery_confirmed" => 20,
        "obstruction" => 21,
        "chat" => 23,
        "announcement" => 24,
        "beacon" => 25,
        "stock_set" => 40,
        "offer_issued" => 41,
        "offer_answered" => 42,
        "vehicle_avail" => 43,
        other => panic!("{other}"),
    }
}

fn se(v: &Value) -> SignedEvent {
    SignedEvent {
        body: hex::decode(v["body_hex"].as_str().unwrap()).unwrap(),
        sig: hex::decode(v["sig_hex"].as_str().unwrap()).unwrap(),
    }
}

fn hq_trust(f: &Value) -> Trust {
    let pk: [u8; 32] = hex::decode(f["hq_pubkey_hex"].as_str().unwrap()).unwrap().try_into().unwrap();
    assert_eq!(pk, HQ.kp().public(), "klucz sztabu w wektorze = klucz demo sztabu");
    Trust::new(pk)
}

#[test]
fn wektor_core_events_bajty_odtworzone_z_pol_wejsciowych() {
    let f = json_file("testdata/vectors/core_events.json");
    let phrase = f["demo_seed"].as_str().unwrap();
    assert_eq!(f["origin"].as_str().unwrap(), "local");
    let now = f["now_ms"].as_u64().unwrap();
    let mut t = hq_trust(&f);
    for g in f["grants"].as_array().unwrap() {
        let v = t.verify(&se(g), now, Origin::Local).expect("nadanie z wektora");
        t.apply(&v);
    }
    let events = f["events"].as_array().unwrap();
    let mut types = BTreeSet::new();
    let mut bledy = vec![];
    for e in events {
        let name = e["name"].as_str().unwrap();
        let ty = e["type"].as_str().unwrap();
        types.insert(ty.to_string());
        let role = role_from_name(e["author"]["role_name"].as_str().unwrap());
        let subject = e["author"]["subject_id"].as_u64().unwrap() as u32;
        let kp = Keypair::from_seed(expected_seed(phrase, role, subject));
        if hex::encode(kp.author_id()) != e["author"]["author_id_hex"].as_str().unwrap() {
            bledy.push(format!("{name}: author_id"));
        }
        let hlc = e["hlc"].as_u64().unwrap();
        assert_eq!(hlc, (e["hlc_ms"].as_u64().unwrap() << 16) | e["hlc_counter"].as_u64().unwrap(), "{name}: hlc");
        let payload = payload_from_json(ty, &e["payload"]);
        let seq = e["seq"].as_u64().unwrap();
        let ttl = e["ttl_s"].as_u64().unwrap() as u32;
        let built = sign_event(&kp, seq, Hlc(hlc), ttl, payload.clone());
        if hex::encode(&built.body) != e["body_hex"].as_str().unwrap() {
            bledy.push(format!("{name}: body\n  jest      {}\n  oczekiwano {}", hex::encode(&built.body), e["body_hex"].as_str().unwrap()));
        }
        if hex::encode(&built.sig) != e["sig_hex"].as_str().unwrap() {
            bledy.push(format!("{name}: sig"));
        }
        if kind_number(ty) != e["kind"].as_u64().unwrap() {
            bledy.push(format!("{name}: kind"));
        }
        if class_of(&payload) as u64 != e["class"].as_u64().unwrap() {
            bledy.push(format!("{name}: klasa {} ≠ {}", class_of(&payload), e["class"]));
        }
        let scope = match scope_of(&payload) {
            Scope::Mesh => "mesh",
            Scope::Direct => "direct",
            Scope::Server => "server",
        };
        if scope != e["scope"].as_str().unwrap() {
            bledy.push(format!("{name}: zakres"));
        }
        // Zdarzenie z wektora przechodzi weryfikację tak, jak podano (origin local, now_ms).
        match t.verify(&se(e), now, Origin::Local) {
            Ok(v) => {
                if v.payload != payload || v.seq != seq || v.hlc.0 != hlc || v.ttl_s != ttl {
                    bledy.push(format!("{name}: Verified ≠ pola wejściowe"));
                }
            }
            Err(r) => bledy.push(format!("{name}: odrzucone {r:?}")),
        }
    }
    assert!(bledy.is_empty(), "{}", bledy.join("\n"));
    // 10 §3: „dla każdego typu” — wszystkie 18 typów z 03 §1.
    assert_eq!(types.len(), 18, "wektor nie obejmuje każdego typu: {types:?}");
}

#[test]
fn wektor_core_rejects_te_same_przyczyny() {
    let f = json_file("testdata/vectors/core_rejects.json");
    let cases = f["cases"].as_array().unwrap();
    assert!(!cases.is_empty());
    let mut names = BTreeSet::new();
    let mut seen = BTreeSet::new();
    let mut bledy = vec![];
    for c in cases {
        let name = c["name"].as_str().unwrap();
        assert!(names.insert(name.to_string()), "powtórzona nazwa przypadku {name}");
        let now = c["now_ms"].as_u64().unwrap();
        let mut t = hq_trust(&f);
        for s in c["setup"].as_array().unwrap() {
            let v = t.verify(&se(s), now, Origin::Local).unwrap_or_else(|r| panic!("{name}: setup odrzucony {r:?}"));
            t.apply(&v);
        }
        let origin = match c["origin"].as_str().unwrap() {
            "local" => Origin::Local,
            "mesh" => Origin::Mesh,
            "gateway" => Origin::Gateway,
            o => panic!("{name}: nieznane origin {o}"),
        };
        let expect = c["expect"].as_str().unwrap();
        seen.insert(expect.to_string());
        let got = match t.verify(&se(&c["event"]), now, origin) {
            Ok(_) => "ok".to_string(),
            Err(Reject::Malformed) => "Malformed".into(),
            Err(Reject::UnknownAuthor) => "UnknownAuthor".into(),
            Err(Reject::BadSignature) => "BadSignature".into(),
            Err(Reject::Revoked) => "Revoked".into(),
            Err(Reject::Unauthorized) => "Unauthorized".into(),
            Err(Reject::WrongScope) => "WrongScope".into(),
            Err(Reject::Expired) => "Expired".into(),
        };
        if got != expect {
            bledy.push(format!("{name}: jest {got}, wektor mówi {expect}"));
        }
    }
    assert!(bledy.is_empty(), "{}", bledy.join("\n"));
    for r in ["ok", "Malformed", "UnknownAuthor", "BadSignature", "Revoked", "Unauthorized", "WrongScope", "Expired"] {
        assert!(seen.contains(r), "wektor odrzuceń nie ma przypadku {r}");
    }
}

#[test]
fn kody_przyczyn_odrzucen() {
    // Krótkie kody używane w licznikach (Stats.rejected w panelu).
    let all = [
        (Reject::Malformed, "malformed"),
        (Reject::UnknownAuthor, "unknown_author"),
        (Reject::BadSignature, "bad_signature"),
        (Reject::Revoked, "revoked"),
        (Reject::Unauthorized, "unauthorized"),
        (Reject::WrongScope, "wrong_scope"),
        (Reject::Expired, "expired"),
    ];
    for (r, c) in all {
        assert_eq!(r.code(), c);
    }
}
