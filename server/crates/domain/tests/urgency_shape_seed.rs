//! 10 §2: `urgency` wg 04 §1, kształt migawki wg `web/src/api/types.ts` oraz `seed_events`
//! na `data/scenario/warszawa.json` (z prawdziwymi podpisami kluczy demo).

mod common;

use std::collections::{BTreeMap, BTreeSet};
use std::path::Path;

use common::*;
use serde_json::Value;
use sz_core::pb::{self, Role};
use sz_core::{demo_seed, sign_event, Hlc, Keypair, Origin, Trust};
use sz_domain::dto::{self, Urgency};
use sz_domain::{seed_events, urgency, SnapshotExtras, World};
use sz_sync::{StoredEvent, Via};

// ------------------------------------------------------------------ urgency

#[test]
fn urgency_granice_klas_wg_04_par_1() {
    use Urgency::*;
    let cases = [
        (i64::MIN / 2, Critical),
        (-1, Critical),
        (0, Critical),
        (120, Critical),
        (121, High),
        (360, High),
        (361, Normal),
        (1440, Normal),
        (1441, Low),
        (100_000, Low),
    ];
    for (left, want) in cases {
        assert_eq!(urgency(left, false), want, "left_min = {left}");
    }
    for left in [-5, 0, 120, 121, 360, 361, 1440, 1441, 1_000_000] {
        assert_eq!(urgency(left, true), Critical, "life_threat: left_min = {left}");
    }
}

fn need_urgency(lasts_min: u32, life: bool, now_ms: u64) -> Urgency {
    let mut g = Gen::new();
    g.emit(Role::Facility, 1, T0, need(1, pb::Product::Water, 1, lasts_min, life, 0));
    g.world().needs(now_ms)[0].urgency
}

#[test]
fn urgency_potrzeby_z_granicami_minut_w_migawce() {
    use Urgency::*;
    // zgłoszenie w T0, „teraz” = T0 -> pozostało dokładnie lasts_min
    for (lasts, want) in [(120, Critical), (121, High), (360, High), (361, Normal), (1440, Normal), (1441, Low)] {
        assert_eq!(need_urgency(lasts, false, T0), want, "lasts_min = {lasts}");
    }
    assert_eq!(need_urgency(5_000, true, T0), Critical, "life_threat zawsze krytyczna");
    // ułamek minuty ponad granicą jest już klasą niżej (zostało > 120 min)
    assert_eq!(need_urgency(121, false, T0 + 1), High);
    assert_eq!(need_urgency(120, false, T0 + 1), Critical);
    assert_eq!(need_urgency(121, false, T0 + 60_000), Critical, "dokładnie 120 min do terminu");
    assert_eq!(need_urgency(121, false, T0 + 59_999), High, "120 min i 1 ms do terminu");
    // po terminie
    assert_eq!(need_urgency(10, false, T0 + 3_600_000), Critical);
}

#[test]
fn pilnosc_w_migawce_rosnie_z_uplywem_now_ms() {
    let mut g = Gen::new();
    g.emit(Role::Facility, 1, T0, need(1, pb::Product::Water, 1, 1500, false, 0)); // 25 h
    g.emit(Role::Hq, 0, T0 + 10, order_set(1, 1, false, 10, 1, 2, T0 / 1000 + 1500 * 60));
    let w = g.world();
    use Urgency::*;
    // pozostało 1500, 1440, 360, 300, 120, 60 min
    let want = [Low, Normal, High, High, Critical, Critical];
    for (m, u) in [0u64, 60, 1_140, 1_200, 1_380, 1_440].iter().zip(want) {
        let now = T0 + m * 60_000;
        assert_eq!(w.needs(now)[0].urgency, u, "potrzeba po {m} min");
        assert_eq!(w.orders(now)[0].urgency, u, "zlecenie po {m} min");
    }
    // ta sama funkcja w migawce JSON
    let j = snap(&w, T0 + 1_440 * 60_000);
    assert_eq!(j["needs"][0]["urgency"], "critical");
    assert_eq!(j["orders"][0]["urgency"], "critical");
}

#[test]
fn lista_potrzeb_jest_posortowana_po_klasie_potem_po_czasie_pozostalym() {
    let mut g = Gen::new();
    g.emit(Role::Facility, 1, T0, need(1, pb::Product::Water, 1, 2000, false, 0)); // niska
    g.emit(Role::Facility, 2, T0, need(2, pb::Product::Water, 1, 300, false, 0)); // wysoka
    g.emit(Role::Facility, 3, T0, need(3, pb::Product::Water, 1, 500, true, 0)); // krytyczna (zagrożenie życia)
    g.emit(Role::Facility, 4, T0, need(4, pb::Product::Water, 1, 90, false, 0)); // krytyczna, wcześniejszy termin
    g.emit(Role::Facility, 5, T0, need(5, pb::Product::Water, 1, 1000, false, 0)); // normalna
    let sites: Vec<u32> = g.world().needs(T0).iter().map(|n| n.site_id).collect();
    assert_eq!(sites, vec![4, 3, 2, 5, 1]);
}

// ------------------------------------------------------------------ kształt migawki

fn repo(p: &str) -> std::path::PathBuf {
    Path::new(env!("CARGO_MANIFEST_DIR")).join("../../..").join(p)
}

fn keys(v: &Value) -> BTreeSet<String> {
    v.as_object().map(|o| o.keys().cloned().collect()).unwrap_or_default()
}

fn optional_names() -> BTreeSet<String> {
    // pola oznaczone `?:` w types.ts
    let ts = std::fs::read_to_string(repo("web/src/api/types.ts")).unwrap();
    let mut out = BTreeSet::new();
    for line in ts.lines() {
        let mut rest = line;
        while let Some(i) = rest.find("?:") {
            let before = &rest[..i];
            let name: String = before.chars().rev().take_while(|c| c.is_alphanumeric() || *c == '_').collect::<Vec<_>>().into_iter().rev().collect();
            out.insert(name);
            rest = &rest[i + 2..];
        }
    }
    out
}

fn all_infos(v: &Value, path: &str, out: &mut Vec<(String, Value)>) {
    match v {
        Value::Object(o) => {
            for (k, x) in o {
                if k == "info" {
                    out.push((path.to_string(), x.clone()));
                }
                all_infos(x, &format!("{path}.{k}"), out);
            }
        }
        Value::Array(a) => a.iter().enumerate().for_each(|(i, x)| all_infos(x, &format!("{path}[{i}]"), out)),
        _ => {}
    }
}

#[test]
fn ksztalt_migawki_zgodny_z_types_ts_i_mockiem() {
    let g = duzy_scenariusz();
    let w = g.world();
    let mut extras = SnapshotExtras::default();
    extras.route_lines.insert(3, vec![(52.22, 21.0), (52.23, 21.01)]);
    let state = serde_json::to_value(w.snapshot(T0 + 60_000, None, &extras)).unwrap();
    let mock: Value = serde_json::from_str(&std::fs::read_to_string(repo("web/src/mocks/state.json")).unwrap()).unwrap();
    let opt = optional_names();
    assert!(opt.contains("via_label") && opt.contains("route"), "parser types.ts działa: {opt:?}");

    // obiekt główny: dokładnie te same klucze
    assert_eq!(keys(&state), keys(&mock), "klucze obiektu głównego");
    // plan bez planu to null (nie brak klucza)
    assert!(state["plan"].is_null());
    assert!(state["forecasts"].is_array());

    let mut checked = Vec::new();
    for (k, mv) in mock.as_object().unwrap() {
        let (Some(ml), Some(sl)) = (mv.as_array(), state[k].as_array()) else { continue };
        let (Some(m0), false) = (ml.first(), sl.is_empty()) else { continue };
        if !m0.is_object() {
            continue;
        }
        let mock_union: BTreeSet<String> = ml.iter().flat_map(|x| keys(x)).collect();
        let required: BTreeSet<String> = keys(m0).difference(&opt).cloned().collect();
        for (i, el) in sl.iter().enumerate() {
            let sk = keys(el);
            let missing: Vec<_> = required.difference(&sk).collect();
            assert!(missing.is_empty(), "{k}[{i}] brakuje kluczy {missing:?}");
            let extra: Vec<_> = sk.difference(&mock_union).filter(|x| !opt.contains(*x)).collect();
            assert!(extra.is_empty(), "{k}[{i}] nadmiarowe klucze {extra:?} (nie ma ich w types.ts/mocku)");
        }
        checked.push(k.clone());
    }
    for k in ["sites", "needs", "orders", "offers", "vehicles", "stock", "obstructions", "products", "carriers"] {
        assert!(checked.iter().any(|c| c == k), "lista {k} musi być niepusta w teście i sprawdzona: {checked:?}");
    }

    // współrzędne: [lat, lon] (szerokość pierwsza), Warszawa ~ 52.2 N, 21.0 E
    let is_pair = |p: &Value| p.as_array().is_some_and(|a| a.len() == 2 && a[0].is_f64() && a[1].is_f64());
    let veh3 = &state["vehicles"][2];
    assert!(veh3["route"].as_array().unwrap().iter().all(is_pair));
    assert_eq!(veh3["route"][0], serde_json::json!([52.22, 21.0]));
    assert_eq!(veh3["pos"]["lat"].as_f64().unwrap().floor(), 52.0);
    let obs = state["obstructions"].as_array().unwrap();
    assert!(!obs.is_empty());
    for o in obs {
        let line = o["line"].as_array().unwrap();
        assert!(!line.is_empty() && line.iter().all(is_pair));
        let first = line[0].as_array().unwrap();
        assert!((52.0..53.0).contains(&first[0].as_f64().unwrap()), "pierwsza współrzędna to szerokość: {first:?}");
        assert!((20.0..22.0).contains(&first[1].as_f64().unwrap()));
    }
    for s in state["sites"].as_array().unwrap() {
        assert!((52.0..53.0).contains(&s["lat"].as_f64().unwrap()) && (20.0..22.0).contains(&s["lon"].as_f64().unwrap()));
    }
    assert!(state["scenario"]["bbox"].as_array().unwrap().len() == 4);

    // każde pole `info` ma at_ms, author, author_label i via
    let mut infos = Vec::new();
    all_infos(&state, "$", &mut infos);
    assert!(infos.len() > 15, "dużo pól info w migawce: {}", infos.len());
    for (path, i) in infos {
        let ks = keys(&i);
        for k in ["at_ms", "author", "author_label", "via"] {
            assert!(ks.contains(k), "{path}.info bez `{k}`: {i}");
        }
        assert!(i["at_ms"].is_u64() && i["via"].is_string());
        assert!(["local", "server", "nearby", "lan", "sim", "http"].contains(&i["via"].as_str().unwrap()), "{path}");
    }
}

#[test]
fn migawka_enumy_serializuja_sie_jak_w_typescript() {
    let g = duzy_scenariusz();
    let state = snap(&g.world(), T0 + 60_000);
    let states: BTreeSet<&str> = ["unassigned", "offered", "awaiting_driver", "confirmed", "picked_up", "delivered", "closed", "cancelled"].into();
    for o in state["orders"].as_array().unwrap() {
        assert!(states.contains(o["state"].as_str().unwrap()), "{o}");
        assert!(["delivery", "transfer"].contains(&o["kind"].as_str().unwrap()));
        assert!(["critical", "high", "normal", "low"].contains(&o["urgency"].as_str().unwrap()));
    }
    for o in state["offers"].as_array().unwrap() {
        assert!(["pending", "accepted", "rejected", "expired"].contains(&o["state"].as_str().unwrap()), "{o}");
    }
    for n in state["needs"].as_array().unwrap() {
        assert!(["open", "ordered", "delivered", "superseded"].contains(&n["state"].as_str().unwrap()), "{n}");
    }
    for o in state["obstructions"].as_array().unwrap() {
        assert!(["unconfirmed", "probable", "confirmed"].contains(&o["level"].as_str().unwrap()), "{o}");
    }
}

// ------------------------------------------------------------------ seed_events (prawdziwe podpisy)

fn signed_world() -> (World, BTreeMap<(Role, u32), Keypair>) {
    let scn = scenario();
    let hq = Keypair::from_seed(demo_seed(&scn.demo_seed, Role::Hq, 0));
    let trust = Trust::new(hq.public());
    let mut w = World::new(&scn);
    let mut seq = 0u64;
    let mut keys = BTreeMap::new();
    keys.insert((Role::Hq, 0), Keypair::from_seed(demo_seed(&scn.demo_seed, Role::Hq, 0)));
    for (role, subject, payload) in seed_events(&scn) {
        assert_eq!((role, subject), (Role::Hq, 0), "zdarzenia startowe podpisuje sztab");
        if let sz_core::Payload::KeyGrant(g) = &payload {
            let r = Role::try_from(g.role).unwrap();
            keys.insert((r, g.subject_id), Keypair::from_seed(demo_seed(&scn.demo_seed, r, g.subject_id)));
            assert_eq!(g.pubkey, keys[&(r, g.subject_id)].public().to_vec(), "klucz w KeyGrant = klucz wyprowadzony z ziarna demo");
        }
        seq += 1;
        let ev = sign_event(&hq, seq, Hlc((T0 + seq) << 16), 0, payload);
        let v = trust.verify(&ev, T0 + 10_000, Origin::Local).expect("zdarzenie startowe przechodzi weryfikację");
        w.apply(&StoredEvent { v, via: Via::Local, received_ms: T0 + seq });
    }
    (w, keys)
}

#[test]
fn seed_events_po_zastosowaniu_daje_punkty_tozsamosci_i_stany_ze_scenariusza() {
    let scn = scenario();
    let (w, keys) = signed_world();

    // punkty
    let sites = w.sites();
    assert_eq!(sites.len(), scn.sites.len());
    for s in &scn.sites {
        let got = sites.iter().find(|x| x.id == s.id).unwrap_or_else(|| panic!("brak punktu {}", s.id));
        assert_eq!((got.kind, got.name.as_str()), (s.kind, s.name.as_str()));
        assert!((got.lat - s.lat).abs() < 1e-5 && (got.lon - s.lon).abs() < 1e-5, "{}: {} {}", s.name, got.lat, got.lon);
        assert_eq!(got.contact.clone().unwrap_or_default(), s.contact);
    }

    // tożsamości: rola, podmiot i nazwa z KeyGrant
    let non_hq: Vec<_> = scn.identities.iter().filter(|i| i.role != sz_domain::scenario::ScenarioRole::Hq).collect();
    assert_eq!(non_hq.len(), 18);
    for id in &scn.identities {
        let role = sz_domain::seed::role_of_scenario(id.role);
        if role == Role::Hq {
            continue;
        }
        let author = keys[&(role, id.subject_id)].author_id();
        let (r, subj, name) = w.identity(&author).unwrap_or_else(|| panic!("brak tożsamości {:?} {}", id.role, id.subject_id));
        assert_eq!((r, subj, name.as_str()), (role, id.subject_id, id.name.as_str()));
    }
    // sztab nie ma nadania
    assert!(w.identity(&keys[&(Role::Hq, 0)].author_id()).is_none());

    // stany magazynów
    let rows = w.stock_rows();
    assert_eq!(rows.len(), scn.stock.len());
    for st in &scn.stock {
        let r = rows.iter().find(|r| r.site_id == st.site_id && r.product == st.product).unwrap();
        assert_eq!((r.qty, r.reserved, r.available), (st.qty, 0, st.qty), "{:?} {}", st.product, st.site_id);
    }
    // migawka ze startu: produkty, przewoźnicy i pojazdy ze scenariusza
    let j = snap(&w, T0 + 20_000);
    assert_eq!(j["carriers"].as_array().unwrap().len(), scn.carriers.len());
    assert_eq!(j["vehicles"].as_array().unwrap().len(), scn.vehicles.len());
    assert_eq!(j["products"].as_array().unwrap().len(), scn.products.len());
    assert!(j["needs"].as_array().unwrap().is_empty() && j["orders"].as_array().unwrap().is_empty());
}

#[test]
fn seed_events_dwa_razy_i_w_odwrotnej_kolejnosci_daje_to_samo() {
    let scn = scenario();
    let ev: Vec<StoredEvent> = {
        let mut g = Gen::default();
        for (r, s, p) in seed_events(&scn) {
            g.emit(r, s, T0, p);
        }
        g.events
    };
    // w świecie bez kluczy demo autor nadań to „sztab” bez grantu — liczy się tylko to, że projekcja jest stabilna
    assert_order_independent(&ev, T0 + 1_000);
    let _ = dto::Product::Water;
}
