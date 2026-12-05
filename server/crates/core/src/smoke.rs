//! Testy dymne R1 (samokontrola implementatora). Pełne testy pisze osobna paczka.

use super::gen_vectors::*;
use super::*;
use serde_json::Value;
use std::path::PathBuf;

fn vec_file(name: &str) -> Value {
    let p = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../../testdata/vectors").join(name);
    let s = std::fs::read_to_string(&p).unwrap_or_else(|e| panic!("brak {}: {e}", p.display()));
    serde_json::from_str(&s).unwrap()
}

fn se(v: &Value) -> SignedEvent {
    SignedEvent { body: hex::decode(v["body_hex"].as_str().unwrap()).unwrap(), sig: hex::decode(v["sig_hex"].as_str().unwrap()).unwrap() }
}

#[test]
fn podpis_i_weryfikacja() {
    let t = trust_with(&grants());
    let ev = sign_event(&FAC.kp(), 1, hlc_at(1), 0, Payload::Announcement(pb::Announcement { text: "x".into(), alarm: false }));
    // facility nie może pisać komunikatów
    assert_eq!(t.verify(&ev, NOW, Origin::Mesh).unwrap_err(), Reject::Unauthorized);
    let ev = sign_event(&HQ.kp(), 99, hlc_at(1), 0, Payload::Announcement(pb::Announcement { text: "x".into(), alarm: true }));
    let v = t.verify(&ev, NOW, Origin::Mesh).unwrap();
    assert_eq!((v.class, v.scope, v.seq), (0, Scope::Mesh, 99));
    assert!(json_equiv_len(&v) > ev.body.len() + ev.sig.len());
}


#[test]
fn zegar() {
    let mut c = HlcClock::default();
    let a = c.now(1_000);
    let b = c.now(500); // zegar ścienny cofnięty
    assert!(b > a);
    assert_eq!(a.wall_ms(), 1_000);
    c.observe(Hlc((1_000 + 400_000) << 16), 1_000); // > 5 min w przód: ignorowane
    assert!(c.now(1_000).wall_ms() < 2_000);
    c.observe(Hlc((1_000 + 60_000) << 16), 1_000); // 1 min w przód: przyjęte
    assert!(c.now(1_000).wall_ms() >= 61_000);
}

#[test]
fn wektory_keys_events_rejects() {
    // keys
    for k in vec_file("core_keys.json")["keys"].as_array().unwrap() {
        let role = Role::try_from(k["role"].as_i64().unwrap() as i32).unwrap();
        let seed = demo_seed(PHRASE, role, k["subject_id"].as_u64().unwrap() as u32);
        assert_eq!(hex::encode(seed), k["seed_hex"].as_str().unwrap());
        let kp = Keypair::from_seed(seed);
        assert_eq!(hex::encode(kp.public()), k["pubkey_hex"].as_str().unwrap());
        assert_eq!(hex::encode(kp.author_id()), k["author_id_hex"].as_str().unwrap());
    }
    // events: weryfikacja, klasa, zakres, kind oraz odtworzenie bajtów z pól
    let f = vec_file("core_events.json");
    let setup: Vec<_> = f["grants"].as_array().unwrap().iter().map(se).collect();
    let t = trust_with(&setup);
    let mut n = 0;
    for e in f["events"].as_array().unwrap() {
        let ev = se(e);
        let v = t.verify(&ev, f["now_ms"].as_u64().unwrap(), Origin::Local).unwrap();
        assert_eq!(v.class as u64, e["class"].as_u64().unwrap(), "{}", e["name"]);
        assert_eq!(kind_of(&v.payload) as u64, e["kind"].as_u64().unwrap());
        let actor = roster().into_iter().find(|a| role_name(a.role) == e["author"]["role_name"].as_str().unwrap() && a.subject as u64 == e["author"]["subject_id"].as_u64().unwrap());
        let kp = actor.map(|a| a.kp()).unwrap_or_else(|| HQ.kp());
        let again = sign_event(&kp, v.seq, v.hlc, v.ttl_s, v.payload.clone());
        assert_eq!(again, ev, "bajty różne dla {}", e["name"]);
        assert_eq!(payload_to_json(&v.payload), e["payload"]);
        n += 1;
    }
    assert!(n >= 25);
    // rejects
    for c in vec_file("core_rejects.json")["cases"].as_array().unwrap() {
        let setup: Vec<_> = c["setup"].as_array().unwrap().iter().map(se).collect();
        let t = trust_with(&setup);
        let origin = match c["origin"].as_str().unwrap() {
            "local" => Origin::Local,
            "mesh" => Origin::Mesh,
            _ => Origin::Gateway,
        };
        let got = match t.verify(&se(&c["event"]), c["now_ms"].as_u64().unwrap(), origin) {
            Ok(_) => "ok".to_string(),
            Err(r) => format!("{r:?}"),
        };
        assert_eq!(got, c["expect"].as_str().unwrap(), "{}", c["name"]);
    }
}
