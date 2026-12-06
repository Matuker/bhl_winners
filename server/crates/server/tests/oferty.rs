//! Testy integracyjne cyklu ofert i zatwierdzania planu (R7: `offers.rs`, `orchestrator.rs`, `commands.rs`).
//! Pisane ze specyfikacji (spec 05 §3, §5, §8; spec 10 §2 „R6 / R7 — serwer”), nie z kodu.
//! Czerwony test = zachowanie niezgodne ze specyfikacją.

mod common;

use std::time::{Duration, Instant};

use common::*;
use serde_json::{json, Value};
use sz_core::pb;
use sz_core::Role;

fn carrier_name(st: &Value, id: u64) -> String {
    arr(st, "carriers").iter().find(|c| c["id"] == id).map(|c| c["name"].as_str().unwrap().to_string()).unwrap_or_default()
}

// ───────────────────────── „Zleć przewóz”: magazyn ─────────────────────────

/// Spec 05 §3 (`POST /api/orders`): „bez `from_site` magazyn wybiera planista”, spec 10 §2: „z `from_site`
/// magazyn jest zamrożony”. Podpowiedź planu dla zlecenia ręcznego z `from_site` musi więc wskazywać
/// dokładnie ten magazyn, nawet gdy planista wolałby inny (tu: W1 jest za rzeką, a W2 tuż obok placówki).
#[test]
fn zlecenie_z_from_site_ma_w_podpowiedzi_planu_wskazany_magazyn() {
    let (dir, db) = tmp_db("fs-plan");
    let srv = Srv::start(&db);
    let a = srv.addr.clone();
    // Szpital Praski (1) leży obok W2 (11); W1 (10) jest daleko, po drugiej stronie Wisły.
    let r = post_ok(&a, "/api/orders", "hq", json!({"to_site": 1, "product": "food", "qty": 2, "deadline_min": 600, "critical": false, "from_site": 10}));
    let key = format!("order:{}", r["order_id"]);
    let (_, item) = wait_plan_item(&a, |k| k == key, 8);
    assert_eq!(item["from_site"], 10, "magazyn wskazany przez sztab ma być zamrożony w podpowiedzi planu: {item}");
    let _ = std::fs::remove_dir_all(&dir);
}

/// Spec 05 §3, §8 (droga 2): oferta dla zlecenia z `from_site` wskazuje magazyn podany przez sztab,
/// a zlecenie w stanie ma ten sam `from_site`.
#[test]
fn zlecenie_z_from_site_oferta_idzie_z_wskazanego_magazynu() {
    let (dir, db) = tmp_db("fs-oferta");
    let srv = Srv::start(&db);
    let a = srv.addr.clone();
    let r = post_ok(&a, "/api/orders", "hq", json!({"to_site": 1, "product": "food", "qty": 2, "deadline_min": 600, "critical": false, "from_site": 10}));
    let oid = r["order_id"].as_u64().unwrap();
    assert_eq!(r["from_site"], 10);
    let key = format!("order:{oid}");
    wait_plan_item(&a, |k| k == key, 8);
    post_ok(&a, "/api/plan/approve", "hq", json!({"keys": [key]}));
    let st = state(&a);
    let offers = pending_offers(&st);
    assert_eq!(offers.len(), 1, "{st}");
    assert_eq!(offers[0]["from_site"], 10, "punkt odbioru w ofercie");
    assert_eq!(order_json(&st, oid)["from_site"], 10);
    assert_eq!(stock_row(&st, 10, "food")["reserved"], 2, "rezerwacja w magazynie wskazanym przez sztab");
    let _ = std::fs::remove_dir_all(&dir);
}

/// Spec 05 §3: bez `from_site` magazyn wybiera planista (tu W2: najbliżej Szpitala Praskiego, ma żywność),
/// a oferta musi iść z tego samego magazynu, który pokazała podpowiedź (to, co sztab zatwierdza).
#[test]
fn zlecenie_bez_from_site_oferta_zgodna_z_magazynem_z_podpowiedzi() {
    let (dir, db) = tmp_db("nofs");
    let srv = Srv::start(&db);
    let a = srv.addr.clone();
    let r = post_ok(&a, "/api/orders", "hq", json!({"to_site": 1, "product": "food", "qty": 2, "deadline_min": 600, "critical": false}));
    assert!(r["from_site"].is_null(), "dla celu niebędącego magazynem źródło wybiera planista: {r}");
    let oid = r["order_id"].as_u64().unwrap();
    let key = format!("order:{oid}");
    let (_, item) = wait_plan_item(&a, |k| k == key, 8);
    assert_eq!(item["from_site"], 11, "najbliższy magazyn z żywnością to W2: {item}");
    post_ok(&a, "/api/plan/approve", "hq", json!({"keys": [key]}));
    let st = state(&a);
    let o = &pending_offers(&st)[0];
    assert_eq!(o["from_site"], item["from_site"], "oferta musi iść z magazynu pokazanego w podpowiedzi");
    assert_eq!(order_json(&st, oid)["from_site"], item["from_site"]);
    let _ = std::fs::remove_dir_all(&dir);
}

// ───────────────────────── zatwierdzanie nieaktualnego planu ─────────────────────────

/// Spec 04 / 05 §5: pojazd niedostępny jest wykluczony z planowania. Zatwierdzenie pozycji planu zaraz po
/// zmianie dostępności (zanim minie 300 ms ciszy i plan się przeliczy) nie może wystawić oferty dla pojazdu,
/// który właśnie przestał być dostępny.
#[test]
fn zatwierdzenie_nieaktualnej_pozycji_nie_wystawia_oferty_niedostepnemu_pojazdowi() {
    let (dir, db) = tmp_db("stale-veh");
    let srv = Srv::start(&db);
    let a = srv.addr.clone();
    let (_fac, key) = critical_water_need(&a, hq_pub_of(&a));
    let it = plan_item(&state(&a), &key).unwrap();
    let (v, c) = (it["vehicle_id"].as_u64().unwrap(), it["carrier_id"].as_u64().unwrap());
    post_ok(&a, &format!("/api/vehicles/{v}/availability"), &format!("carrier:{c}"), json!({"available": false}));
    // Zatwierdzenie od razu, na starej podpowiedzi (wynik może być 200 albo 409: liczy się skutek).
    let (code, resp) = json_req(&a, "POST", "/api/plan/approve", "hq", json!({"keys": [key]}));
    let st = state(&a);
    let bad: Vec<_> = arr(&st, "offers").iter().filter(|o| o["vehicle_id"] == v).collect();
    assert!(bad.is_empty(), "oferta dla niedostępnego pojazdu {v} (approve -> {code} {resp}): {bad:?}");
    assert!(arr(&st, "orders").iter().all(|o| o["vehicle_id"] != v));
    let _ = std::fs::remove_dir_all(&dir);
}

/// Spec 04 §8 (rezerwacje) i 05 §5: zatwierdzenie nie może zarezerwować towaru, którego już nie ma.
/// Po wyzerowaniu magazynu źródłowego stara pozycja planu jest odrzucona, a zlecenie nie powstaje.
#[test]
fn zatwierdzenie_po_wyzerowaniu_magazynu_zrodlowego_jest_odrzucone() {
    let (dir, db) = tmp_db("stale-stock");
    let srv = Srv::start(&db);
    let a = srv.addr.clone();
    let (_fac, key) = critical_water_need(&a, hq_pub_of(&a));
    let it = plan_item(&state(&a), &key).unwrap();
    let src = it["from_site"].as_u64().unwrap();
    post_ok(&a, "/api/stock", "hq", json!({"site_id": src, "product": "water", "qty": 0}));
    let (code, v) = json_req(&a, "POST", "/api/plan/approve", "hq", json!({"keys": [key]}));
    assert_eq!(code, 409, "{v}");
    assert_eq!(v["ok"], false);
    let st = state(&a);
    assert!(arr(&st, "orders").is_empty() && arr(&st, "offers").is_empty(), "nie powinno powstać zlecenie ani oferta");
    assert_eq!(stock_row(&st, src, "water")["reserved"], 0);
    let _ = std::fs::remove_dir_all(&dir);
}

/// Spec 04 §8: wolne = stan − rezerwacje. Gdy towaru wystarcza tylko na jedno zlecenie, zatwierdzenie
/// obu pozycji naraz daje jedną ofertę, a drugie zlecenie nie powstaje (magazyn nie zejdzie poniżej zera).
#[test]
fn zatwierdzenie_dwoch_pozycji_na_ten_sam_towar_rezerwuje_tylko_raz() {
    let (dir, db) = tmp_db("scarce");
    let srv = Srv::start(&db);
    let a = srv.addr.clone();
    let hq = hq_pub_of(&a);
    // Wody na jedno zlecenie (6): W1 = 6, W3 = 0.
    post_ok(&a, "/api/stock", "hq", json!({"site_id": 10, "product": "water", "qty": 6}));
    post_ok(&a, "/api/stock", "hq", json!({"site_id": 12, "product": "water", "qty": 0}));
    let mut f1 = Dev::new(Role::Facility, 1, hq, "P1");
    let mut f3 = Dev::new(Role::Facility, 3, hq, "P3");
    f1.sync(&a);
    f3.sync(&a);
    report_need(&mut f1, &a, 1, pb::Product::Water, 6, 90, true);
    report_need(&mut f3, &a, 3, pb::Product::Water, 6, 90, true);
    poll("dwie potrzeby w stanie", 6, || (arr(&state(&a), "needs").len() == 2).then_some(()));
    poll("plan po obu potrzebach", 8, || {
        let s = state(&a);
        let n = s["plan"]["items"].as_array().map_or(0, |i| i.len()) + s["plan"]["unassigned"].as_array().map_or(0, |i| i.len());
        (n >= 2).then_some(())
    });
    let (code, v) = json_req(&a, "POST", "/api/plan/approve", "hq", json!({"all": true}));
    assert!(code == 200 || code == 409, "{code} {v}");
    let st = state(&a);
    assert!(arr(&st, "orders").len() <= 1, "tylko jedno zlecenie może dostać towar: {:?}", arr(&st, "orders"));
    let reserved: u64 = arr(&st, "stock").iter().filter(|r| r["product"] == "water").map(|r| r["reserved"].as_u64().unwrap()).sum();
    assert!(reserved <= 6, "zarezerwowano {reserved} przy 6 dostępnych");
    for r in arr(&st, "stock") {
        assert!(r["available"].as_i64().unwrap() >= 0);
    }
    let _ = std::fs::remove_dir_all(&dir);
}

// ───────────────────────── idempotencja zatwierdzania ─────────────────────────

/// Spec 10 §2: „Zatwierdzenie tej samej pozycji planu dwa razy tworzy jedno zlecenie” — także gdy ten sam klucz
/// jest dwa razy w jednym żądaniu, dla zlecenia ręcznego i dla potrzeby; jedna oferta, jedna rezerwacja.
#[test]
fn podwojne_zatwierdzenie_tej_samej_pozycji_daje_jedno_zlecenie_jedna_oferte() {
    let (dir, db) = tmp_db("approve2");
    let srv = Srv::start(&db);
    let a = srv.addr.clone();
    let (_fac, nkey) = critical_water_need(&a, hq_pub_of(&a));
    let r = post_ok(&a, "/api/orders", "hq", json!({"to_site": 3, "product": "food", "qty": 2, "deadline_min": 600, "critical": false}));
    let okey = format!("order:{}", r["order_id"]);
    wait_plan_item(&a, |k| k == okey, 8);
    // Ten sam klucz dwa razy w jednym żądaniu, potem jeszcze raz osobno.
    post_ok(&a, "/api/plan/approve", "hq", json!({"keys": [nkey, nkey, okey, okey]}));
    let (c1, v1) = json_req(&a, "POST", "/api/plan/approve", "hq", json!({"keys": [nkey, okey]}));
    assert!(c1 == 200 || c1 == 409, "{c1} {v1}");
    let st = state(&a);
    assert_eq!(arr(&st, "orders").len(), 2, "dwa zlecenia (potrzeba + ręczne), nie cztery: {:?}", arr(&st, "orders"));
    assert_eq!(arr(&st, "offers").len(), 2, "po jednej ofercie na zlecenie: {:?}", arr(&st, "offers"));
    let wody: u64 = arr(&st, "stock").iter().filter(|r| r["product"] == "water").map(|r| r["reserved"].as_u64().unwrap()).sum();
    assert_eq!(wody, 6, "jedna rezerwacja wody");
    let _ = std::fs::remove_dir_all(&dir);
}

// ───────────────────────── odmowa i kolejne oferty ─────────────────────────

/// Spec 05 §5, spec 10 §2: odmowa → w ≤ 3 s nowa oferta do innego przewoźnika bez kliknięcia; zaakceptowane
/// oferty bez zmian; wpis w `feed` z nazwami obu firm.
#[test]
fn odmowa_daje_nowa_oferte_innej_firmie_w_3_s_a_zaakceptowane_bez_zmian() {
    let (dir, db) = tmp_db("reject");
    let srv = Srv::start(&db);
    let a = srv.addr.clone();
    let hq = hq_pub_of(&a);
    let mut f1 = Dev::new(Role::Facility, 1, hq, "P1");
    let mut f3 = Dev::new(Role::Facility, 3, hq, "P3");
    f1.sync(&a);
    f3.sync(&a);
    report_need(&mut f1, &a, 1, pb::Product::Water, 6, 90, true);
    report_need(&mut f3, &a, 3, pb::Product::Water, 4, 90, true);
    poll("plan z dwiema pozycjami", 8, || {
        let s = state(&a);
        (s["plan"]["items"].as_array().is_some_and(|i| i.len() >= 2)).then_some(())
    });
    post_ok(&a, "/api/plan/approve", "hq", json!({"all": true}));
    let st = state(&a);
    let offers = pending_offers(&st);
    assert_eq!(offers.len(), 2, "{st}");
    let (acc, rej) = (offers[0].clone(), offers[1].clone());
    let (ca, cr) = (acc["carrier_id"].as_u64().unwrap(), rej["carrier_id"].as_u64().unwrap());
    let (code, v) = answer(&a, acc["id"].as_u64().unwrap(), ca, true);
    assert_eq!(code, 200, "{v}");
    let (code, v) = answer(&a, rej["id"].as_u64().unwrap(), cr, false);
    assert_eq!(code, 200, "{v}");
    let t = Instant::now();
    let (st, novel) = poll("nowa oferta po odmowie", 8, || {
        let s = state(&a);
        let o = pending_offers(&s).into_iter().find(|o| o["order_id"] == rej["order_id"] && o["id"] != rej["id"])?;
        Some((s, o))
    });
    assert!(t.elapsed() < Duration::from_secs(3), "nowa oferta po {:?}", t.elapsed());
    let cn = novel["carrier_id"].as_u64().unwrap();
    assert_ne!(cn, cr, "nowa oferta nie może wrócić do firmy, która odmówiła");
    let acc_now = arr(&st, "offers").iter().find(|o| o["id"] == acc["id"]).unwrap();
    assert_eq!(acc_now["state"], "accepted", "zaakceptowana oferta bez zmian");
    assert_eq!(arr(&st, "offers").iter().find(|o| o["id"] == rej["id"]).unwrap()["state"], "rejected");
    let (nr, nn) = (carrier_name(&st, cr), carrier_name(&st, cn));
    assert!(feed_texts(&st).iter().any(|t| t.contains(&nr) && t.contains(&nn)), "wpis w feed z nazwami firm {nr} → {nn}: {:?}", feed_texts(&st));
    // Wyjaśnienie nowej oferty po rzeczywistej odmowie mówi „odmówił”.
    assert!(
        feed_texts(&st).iter().any(|t| t.contains(&nr) && t.contains(&nn) && t.contains(&format!("{nr} odmówił; zaakceptowane trasy bez zmian"))),
        "wyjaśnienie po odmowie: {:?}",
        feed_texts(&st)
    );
    let _ = std::fs::remove_dir_all(&dir);
}

/// Spec 05 §5: kolejne odmowy wykluczają kolejnych przewoźników; po wyczerpaniu firm nie ma nowej oferty,
/// a w `feed` pojawia się wpis (nie ma kogo poprosić).
#[test]
fn kolejne_odmowy_nie_wracaja_do_firmy_ktora_odmowila_a_na_koncu_wpis_w_feed() {
    let (dir, db) = tmp_db("reject3");
    let srv = Srv::start(&db);
    let a = srv.addr.clone();
    let (_fac, key) = critical_water_need(&a, hq_pub_of(&a));
    post_ok(&a, "/api/plan/approve", "hq", json!({"keys": [key]}));
    let mut seen: Vec<u64> = vec![];
    let mut last_id = 0;
    for round in 0..3 {
        let o = poll("oferta oczekująca", 8, || pending_offers(&state(&a)).into_iter().find(|o| o["id"].as_u64().unwrap() > last_id)).clone();
        let c = o["carrier_id"].as_u64().unwrap();
        assert!(!seen.contains(&c), "runda {round}: firma {c} dostała ofertę ponownie po odmowie (wcześniej: {seen:?})");
        seen.push(c);
        last_id = o["id"].as_u64().unwrap();
        let (code, v) = answer(&a, last_id, c, false);
        assert_eq!(code, 200, "{v}");
    }
    let feed_before = arr(&state(&a), "feed").len();
    // Trzy firmy odmówiły: brak nowej oferty, wpis w feed.
    std::thread::sleep(Duration::from_millis(2500));
    let st = state(&a);
    assert!(pending_offers(&st).is_empty(), "po odmowie wszystkich firm nie ma komu zaoferować: {:?}", pending_offers(&st));
    assert!(arr(&st, "feed").len() > feed_before || feed_texts(&st).iter().any(|t| t.contains("nie ma kogo")), "brak wpisu o wyczerpaniu firm: {:?}", feed_texts(&st));
    let _ = std::fs::remove_dir_all(&dir);
}

/// Spec 05 §1, §5: bez `auto_reoffer` odmowa nie wystawia nowej oferty sama; wpis w `feed` jest, a sztab może
/// ręcznie zatwierdzić zlecenie ponownie — oferta idzie do innej firmy niż ta, która odmówiła.
#[test]
fn bez_auto_reoffer_odmowa_czeka_na_reczne_zatwierdzenie() {
    let (dir, db) = tmp_db("noauto");
    let srv = Srv::start_with(&db, &["--auto-reoffer", "false"]);
    let a = srv.addr.clone();
    let (_fac, key) = critical_water_need(&a, hq_pub_of(&a));
    post_ok(&a, "/api/plan/approve", "hq", json!({"keys": [key]}));
    let st = state(&a);
    let o1 = pending_offers(&st)[0].clone();
    let (c1, oid) = (o1["carrier_id"].as_u64().unwrap(), o1["order_id"].as_u64().unwrap());
    answer(&a, o1["id"].as_u64().unwrap(), c1, false);
    let name1 = carrier_name(&st, c1);
    poll("wpis o odmowie", 6, || feed_texts(&state(&a)).iter().any(|t| t.contains(&name1)).then_some(()));
    std::thread::sleep(Duration::from_millis(1500));
    let st = state(&a);
    assert!(pending_offers(&st).is_empty(), "bez auto_reoffer nie wolno wystawić oferty bez kliknięcia");
    // Ręczne zatwierdzenie zlecenia (pozycja order:<id> w nowym planie).
    let okey = format!("order:{oid}");
    wait_plan_item(&a, |k| k == okey, 8);
    post_ok(&a, "/api/plan/approve", "hq", json!({"keys": [okey]}));
    let st = state(&a);
    let o2 = pending_offers(&st).into_iter().next().expect("nowa oferta po ręcznym zatwierdzeniu");
    assert_ne!(o2["carrier_id"].as_u64().unwrap(), c1, "wykluczenie przewoźnika, który odmówił");
    let _ = std::fs::remove_dir_all(&dir);
}

/// Spec 05 §5 i spec 10 §2: podwójna akceptacja tej samej oferty daje jedną propozycję `ADD` (idempotencja).
#[test]
fn podwojna_akceptacja_oferty_daje_jedna_propozycje_dla_kierowcy() {
    let (dir, db) = tmp_db("acc2");
    let srv = Srv::start(&db);
    let a = srv.addr.clone();
    let hq = hq_pub_of(&a);
    let (_fac, key) = critical_water_need(&a, hq);
    post_ok(&a, "/api/plan/approve", "hq", json!({"keys": [key]}));
    let o = pending_offers(&state(&a))[0].clone();
    let (c, vid, oid) = (o["carrier_id"].as_u64().unwrap(), o["vehicle_id"].as_u64().unwrap(), o["order_id"].as_u64().unwrap());
    let (c1, _) = answer(&a, o["id"].as_u64().unwrap(), c, true);
    let (c2, v2) = answer(&a, o["id"].as_u64().unwrap(), c, true);
    assert_eq!(c1, 200);
    assert!(c2 == 200 || c2 == 409, "{c2} {v2}");
    let mut drv = Dev::new(Role::Driver, vid as u32, hq, "K");
    drv.sync(&a);
    let adds = drv.proposals().into_iter().filter(|p| p.order_id as u64 == oid && p.kind == pb::ProposalKind::Add as i32).count();
    assert_eq!(adds, 1, "dokładnie jedna propozycja ADD");
    let _ = std::fs::remove_dir_all(&dir);
}

/// Spec 05 §3: `offers/:id/answer` „wymaga `carrier:<id>` właściciela oferty”. Odpowiedź sztabu, cudzej firmy
/// i firmy nieistniejącej to 403, a oferta zostaje oczekująca; brak oferty to 404; spóźniona odpowiedź na
/// rozstrzygniętą ofertę nie zmienia stanu.
#[test]
fn odpowiedz_na_oferte_tylko_przez_wlasciciela() {
    let (dir, db) = tmp_db("answer-perm");
    let srv = Srv::start(&db);
    let a = srv.addr.clone();
    let (_fac, key) = critical_water_need(&a, hq_pub_of(&a));
    post_ok(&a, "/api/plan/approve", "hq", json!({"keys": [key]}));
    let o = pending_offers(&state(&a))[0].clone();
    let (id, c) = (o["id"].as_u64().unwrap(), o["carrier_id"].as_u64().unwrap());
    let path = format!("/api/offers/{id}/answer");
    for who in ["hq".to_string(), format!("carrier:{}", if c == 1 { 2 } else { 1 }), "carrier:99".to_string()] {
        let (code, v) = json_req(&a, "POST", &path, &who, json!({"accept": true}));
        assert_eq!(code, 403, "{who}: {v}");
        assert_eq!(v["ok"], false);
    }
    assert_eq!(pending_offers(&state(&a)).len(), 1, "oferta nadal oczekuje");
    let (code, _) = json_req(&a, "POST", "/api/offers/9999/answer", &format!("carrier:{c}"), json!({"accept": true}));
    assert_eq!(code, 404);
    let (code, _) = json_req(&a, "POST", &path, &format!("carrier:{c}"), json!({"accept": "tak"}));
    assert_eq!(code, 400, "accept musi być wartością logiczną");
    answer(&a, id, c, false);
    let (code, _) = answer(&a, id, c, true);
    assert!((400..500).contains(&code), "akceptacja po odmowie nie może przejść: {code}");
    let st = state(&a);
    assert_eq!(arr(&st, "offers").iter().find(|x| x["id"] == o["id"]).unwrap()["state"], "rejected");
    let _ = std::fs::remove_dir_all(&dir);
}

// ───────────────────────── wygaśnięcie oferty (czas demo: 45 s dla krytycznej) ─────────────────────────

/// Spec 05 §5, spec 10 §2: oferta bez odpowiedzi wygasa po `timeout_s` (demo, krytyczna: 45 s);
/// powstaje `OfferAnswered{EXPIRED}` dokładnie raz, zlecenie wraca do planu z wykluczeniem przewoźnika
/// i dostaje ofertę dla innej firmy; spóźniona odpowiedź pierwszej firmy nie zmienia stanu.
#[test]
fn oferta_bez_odpowiedzi_wygasa_po_timeout_i_idzie_do_innej_firmy() {
    let (dir, db) = tmp_db("expire");
    let srv = Srv::start(&db);
    let a = srv.addr.clone();
    let (_fac, key) = critical_water_need(&a, hq_pub_of(&a));
    post_ok(&a, "/api/plan/approve", "hq", json!({"keys": [key]}));
    let st = state(&a);
    let o1 = pending_offers(&st)[0].clone();
    let (c1, oid) = (o1["carrier_id"].as_u64().unwrap(), o1["order_id"].as_u64().unwrap());
    let ttl = o1["expires_at_ms"].as_u64().unwrap() - o1["issued_at_ms"].as_u64().unwrap();
    assert_eq!(ttl, 45_000, "timeout_s dla pilności krytycznej w trybie demo (spec 01 §3): 45 s");
    let st = poll("wygaśnięcie i nowa oferta", 75, || {
        let s = state(&a);
        let exp = arr(&s, "offers").iter().any(|o| o["id"] == o1["id"] && o["state"] == "expired");
        let newp = pending_offers(&s).into_iter().find(|o| o["id"] != o1["id"]);
        (exp && newp.is_some()).then_some(s)
    });
    let o2 = pending_offers(&st)[0].clone();
    assert_ne!(o2["carrier_id"].as_u64().unwrap(), c1, "wykluczenie przewoźnika, który nie odpowiedział");
    assert_eq!(o2["order_id"], o1["order_id"]);
    let (n1, n2) = (carrier_name(&st, c1), carrier_name(&st, o2["carrier_id"].as_u64().unwrap()));
    assert!(feed_texts(&st).iter().any(|t| t.contains(&n1) && t.contains(&n2)), "wpis w feed {n1} → {n2}: {:?}", feed_texts(&st));
    // Wygaśnięcie to nie odmowa: wyjaśnienie nowej oferty nie może twierdzić, że firma odmówiła.
    let wpis = feed_texts(&st).into_iter().find(|t| t.contains(&n1) && t.contains(&n2)).unwrap();
    assert!(wpis.contains(&format!("{n1} nie odpowiedział w terminie; zaakceptowane trasy bez zmian")), "wyjaśnienie po wygaśnięciu: {wpis}");
    assert!(!wpis.contains("odmówił"), "wygaśnięcie opisane jako odmowa: {wpis}");
    // Spóźniona akceptacja wygasłej oferty: odrzucona, zlecenie czeka na drugą firmę.
    let (code, _) = answer(&a, o1["id"].as_u64().unwrap(), c1, true);
    assert!((400..500).contains(&code), "akceptacja wygasłej oferty: {code}");
    // EXPIRED zapisane raz: po kilku sekundach nadal jedna wygasła oferta tego zlecenia.
    std::thread::sleep(Duration::from_secs(3));
    let st = state(&a);
    assert_eq!(arr(&st, "offers").iter().filter(|o| o["state"] == "expired" && o["order_id"] == o1["order_id"]).count(), 1);
    assert_eq!(order_json(&st, oid)["state"], "offered");
    let _ = std::fs::remove_dir_all(&dir);
}

/// Spec 10 §2: „Licznik oferty przeżywa restart (wygasa o tym samym czasie)”; spec 02 §6: restart wznawia
/// liczniki ofert z czasów zapisanych w zdarzeniach. Po restarcie w połowie czasu oferta ma ten sam
/// `expires_at_ms` i wygasa wtedy, a nie 45 s po restarcie.
#[test]
fn licznik_oferty_przezywa_restart() {
    let (dir, db) = tmp_db("expire-restart");
    let srv = Srv::start(&db);
    let a = srv.addr.clone();
    let (_fac, key) = critical_water_need(&a, hq_pub_of(&a));
    post_ok(&a, "/api/plan/approve", "hq", json!({"keys": [key]}));
    let o1 = pending_offers(&state(&a))[0].clone();
    let expires = o1["expires_at_ms"].as_u64().unwrap();
    std::thread::sleep(Duration::from_secs(4));
    srv.stop();
    let srv2 = Srv::start(&db);
    let a2 = srv2.addr.clone();
    let st = state(&a2);
    let same = arr(&st, "offers").iter().find(|o| o["id"] == o1["id"]).cloned().expect("oferta po restarcie");
    assert_eq!(same["expires_at_ms"].as_u64().unwrap(), expires, "ten sam moment wygaśnięcia po restarcie");
    assert_eq!(same["state"], "pending");
    // Wygasa nie później niż ~8 s po pierwotnym terminie (przy zgubionym liczniku byłoby ok. 45 s po restarcie).
    poll("wygaśnięcie po restarcie", 75, || arr(&state(&a2), "offers").iter().any(|o| o["id"] == o1["id"] && o["state"] == "expired").then_some(()));
    let late = now_ms().saturating_sub(expires);
    assert!(late < 8_000, "oferta wygasła {late} ms po pierwotnym terminie");
    let _ = std::fs::remove_dir_all(&dir);
}

// ───────────────────────── Proposal.position ─────────────────────────

/// Spec 04 (kolejka kierowcy wynika z planu): `Proposal.position` ma odpowiadać miejscu zlecenia na trasie
/// pojazdu z planu, a nie kolejności akceptacji ofert. Dwa zlecenia na tym samym pojeździe, akceptowane
/// w odwrotnej kolejności niż w planie: wcześniejsze w planie ma mniejszą `position`.
#[test]
fn proposal_position_odpowiada_kolejnosci_z_planu_a_nie_akceptacji() {
    let (dir, db) = tmp_db("position");
    let srv = Srv::start(&db);
    let a = srv.addr.clone();
    let hq = hq_pub_of(&a);
    // Dwa zlecenia na wodę (Plac Defilad, Szpital Dzieciątka Jezus) obsługiwane przez ten sam pojazd K1 z W1.
    let mut keys = vec![];
    for (to, qty) in [(4u32, 2u32), (2u32, 2u32)] {
        let r = post_ok(&a, "/api/orders", "hq", json!({"to_site": to, "product": "water", "qty": qty, "deadline_min": 600, "critical": false}));
        keys.push(format!("order:{}", r["order_id"]));
    }
    let st = poll("plan z oboma zleceniami na jednym pojeździe", 10, || {
        let s = state(&a);
        let items: Vec<Value> = keys.iter().filter_map(|k| plan_item(&s, k)).collect();
        (items.len() == 2 && items[0]["vehicle_id"] == items[1]["vehicle_id"]).then_some(s)
    });
    let vid = plan_item(&st, &keys[0]).unwrap()["vehicle_id"].as_u64().unwrap();
    let route = st["plan"]["routes"].as_array().unwrap().iter().find(|r| r["vehicle_id"] == vid).unwrap().clone();
    // Kolejność dostaw na trasie pojazdu w planie.
    let drop_order: Vec<String> = route["stops"].as_array().unwrap().iter().filter(|s| s["kind"] == "dropoff").map(|s| s["key"].as_str().unwrap().to_string()).collect();
    assert_eq!(drop_order.len(), 2, "{route}");
    let (first_in_plan, second_in_plan) = (drop_order[0].clone(), drop_order[1].clone());
    // Zatwierdzenie i akceptacja ofert w odwrotnej kolejności niż plan.
    post_ok(&a, "/api/plan/approve", "hq", json!({"keys": [second_in_plan.clone(), first_in_plan.clone()]}));
    let st = state(&a);
    for k in [&second_in_plan, &first_in_plan] {
        let oid: u64 = k.trim_start_matches("order:").parse().unwrap();
        let o = pending_offers(&st).into_iter().find(|o| o["order_id"] == oid).expect("oferta");
        let (code, v) = answer(&a, o["id"].as_u64().unwrap(), o["carrier_id"].as_u64().unwrap(), true);
        assert_eq!(code, 200, "{v}");
    }
    let mut drv = Dev::new(Role::Driver, vid as u32, hq, "K");
    drv.sync(&a);
    let pos = |k: &str| {
        let oid: u32 = k.trim_start_matches("order:").parse().unwrap();
        drv.proposals().into_iter().find(|p| p.order_id == oid && p.kind == pb::ProposalKind::Add as i32).map(|p| p.position).expect("propozycja ADD")
    };
    assert!(pos(&first_in_plan) < pos(&second_in_plan), "position: pierwsze w planie {} nie jest przed drugim {}", pos(&first_in_plan), pos(&second_in_plan));
    let _ = std::fs::remove_dir_all(&dir);
}
