//! Testy integracyjne symulatora BEZ serwera sz-server: serwerem jest `sz_sync::handle_sync`
//! (ten sam kod, który woła powłoka serwera), a telefony to `SimDevice`.

use std::io::{Read, Write};
use std::net::TcpListener;
use std::path::Path;
use std::sync::{Arc, Mutex};

use prost::Message;
use sz_core::pb;
use sz_core::{Payload, Reject, Role, Scope};
use sz_domain::Scenario;
use sz_sim::fakes::forged_events;
use sz_sim::panel::{NewOrder, PanelClient, PanelError};
use sz_sim::{measure, mesh_session, mesh_sync, HttpEndpoint, LocalServer, SimDevice, SyncEndpoint};

fn scenario() -> Scenario {
    Scenario::load(&Path::new(env!("CARGO_MANIFEST_DIR")).join("../../../data/scenario/warszawa.json")).expect("scenariusz")
}

fn need(qty: u32) -> Payload {
    Payload::Need(pb::NeedReported {
        site_id: 1,
        product: pb::Product::Water as i32,
        qty,
        lasts_min: 120,
        life_threat: true,
        rate_per_h: 0,
        note: String::new(),
        supersedes_seq: 0,
    })
}

/// Placówka, mieszkaniec i kierowca-brama z pełnym stanem startowym (od serwera w pamięci).
fn trio(sc: &Scenario, server: &mut LocalServer) -> (SimDevice, SimDevice, SimDevice) {
    let mut fac = SimDevice::new(sc, "Placówka", Some((Role::Facility, 1)), false);
    let mut res = SimDevice::new(sc, "Mieszkaniec", None, false);
    let mut drv = SimDevice::new(sc, "Kierowca K3", Some((Role::Driver, 3)), true);
    drv.server_sync(server).expect("brama synchronizuje się z serwerem");
    mesh_sync(&mut drv, &mut fac);
    mesh_sync(&mut drv, &mut res);
    (fac, res, drv)
}

#[test]
fn lancuch_placowka_mieszkaniec_kierowca_dochodzi_do_zbieznosci() {
    let sc = scenario();
    let mut server = LocalServer::seeded(&sc);
    let (mut fac, mut res, mut drv) = trio(&sc, &mut server);
    assert_eq!(fac.mesh_hash(), drv.mesh_hash(), "po zasileniu wszystkie telefony mają stan startowy");

    let v = fac.emit(need(6)).unwrap();
    let r1 = mesh_sync(&mut fac, &mut res);
    let r2 = mesh_sync(&mut res, &mut drv);
    assert_eq!(r1.accepted_b.len(), 1, "mieszkaniec przyjął potrzebę");
    assert_eq!(r2.accepted_b.len(), 1, "kierowca przyjął potrzebę od mieszkańca");
    // Dwa raporty przeskoków w kolejności, transport SIM.
    let sim = pb::Transport::Sim as i32;
    // Raporty niosą też wcześniejsze przeskoki (przekazywane w `Done`), więc szukamy po etykietach i liczbie zdarzeń.
    let h1 = r1.hops.iter().find(|h| h.events == 1 && h.from_label == "Placówka" && h.to_label == "Mieszkaniec").expect("przeskok 1");
    let h2 = r2.hops.iter().find(|h| h.events == 1 && h.from_label == "Mieszkaniec" && h.to_label == "Kierowca K3").expect("przeskok 2");
    assert_eq!((h1.transport, h2.transport), (sim, sim));
    assert!(h1.at_ms <= h2.at_ms);
    assert!(h1.bytes > 0 && h1.bytes <= h1.raw_bytes);

    // Brama wysyła do serwera, zdarzenie jest na serwerze (przez Origin::Gateway).
    let rep = drv.server_sync(&mut server).unwrap();
    assert!(rep.batch_up_bytes > 0);
    assert!(server.node.store.have().contains(&v.author, v.seq));
    // Każdy z trzech ma zdarzenie i ten sam skrót stanu.
    for d in [&fac, &res, &drv] {
        assert!(d.has_event(&v.author, v.seq), "{} ma zdarzenie", d.label);
    }
    assert_eq!(fac.mesh_hash(), res.mesh_hash());
    assert_eq!(res.mesh_hash(), drv.mesh_hash());
}

#[test]
fn mieszkaniec_nie_ma_metody_zapisu() {
    let sc = scenario();
    let mut res = SimDevice::new(&sc, "Mieszkaniec", None, false);
    assert!(res.emit(need(1)).is_err());
}

#[test]
fn falszywki_sa_odrzucane_i_nie_ida_dalej() {
    let sc = scenario();
    let mut server = LocalServer::seeded(&sc);
    let (fac, mut attacker, mut k3) = trio(&sc, &mut server);
    let mut k2 = SimDevice::new(&sc, "Kierowca K2", Some((Role::Driver, 2)), true);
    k2.server_sync(&mut server).unwrap();
    drop(fac);

    let forged = forged_events(&sc, 1, 5000);
    for (_, v) in &forged {
        attacker.inject_unverified(v).unwrap();
    }
    let rep = mesh_session(&mut attacker, &mut k3);
    let mut got: Vec<_> = rep.rejected_b.iter().map(|r| r.code()).collect();
    got.sort_unstable();
    assert_eq!(got, ["bad_signature", "unauthorized", "unknown_author"]);
    assert!(rep.accepted_b.is_empty());
    for (_, v) in &forged {
        assert!(!k3.has_event(&v.author, v.seq), "sąsiad nie zapisał fałszywki");
    }
    // Sąsiad nie przekazuje dalej: ani innemu telefonowi, ani serwerowi.
    let onward = mesh_sync(&mut k3, &mut k2);
    assert!(onward.rejected_a.is_empty() && onward.rejected_b.is_empty());
    for (_, v) in &forged {
        assert!(!k2.has_event(&v.author, v.seq));
    }
    let before = server.node.store.have().hash();
    k3.server_sync(&mut server).unwrap();
    assert!(server.rejects.is_empty(), "serwer nie widział żadnej fałszywki: {:?}", server.rejects);
    assert_eq!(server.node.store.have().hash(), before);
    // Kontrola: kody odrzuceń to dokładnie te z `forged_events`.
    assert_eq!(forged.iter().map(|(r, _)| *r).collect::<Vec<Reject>>(), [Reject::BadSignature, Reject::UnknownAuthor, Reject::Unauthorized]);
}

#[test]
fn kontakt_bez_zmian_kosztuje_najwyzej_100_bajtow() {
    let sc = scenario();
    let mut server = LocalServer::seeded(&sc);
    let (mut fac, _res, mut drv) = trio(&sc, &mut server);
    fac.emit(need(3)).unwrap();
    mesh_sync(&mut fac, &mut drv);
    mesh_sync(&mut drv, &mut fac); // dopływ raportów przeskoków
    let rep = mesh_session(&mut fac, &mut drv);
    assert!(rep.accepted_a.is_empty() && rep.accepted_b.is_empty());
    assert!(rep.hops.is_empty(), "bez paczki nie ma raportu przeskoku z danymi");
    assert!(rep.bytes <= 100, "ponowny kontakt: {} B", rep.bytes);
}

#[test]
fn ta_sama_paczka_przez_trzy_bramy_nie_zmienia_stanu_serwera() {
    let sc = scenario();
    let mut server = LocalServer::seeded(&sc);
    let (mut fac, _res, mut k3) = trio(&sc, &mut server);
    fac.emit(need(2)).unwrap();
    mesh_sync(&mut fac, &mut k3);
    k3.server_sync(&mut server).unwrap();
    let mut gates: Vec<SimDevice> = (1..=3).map(|k| SimDevice::new(&sc, &format!("Brama K{k}"), Some((Role::Driver, k)), true)).collect();
    let events = k3.node.store.missing_for(&sz_sync::Have::default(), sz_sim::now_ms(), 0);
    let before = server.node.store.have().hash();
    let total_before = server.node.store.have();
    for g in gates.iter_mut() {
        let (rejected, bytes) = sz_sim::device::replay_through_gate(&mut server, g, &events).unwrap();
        assert_eq!(rejected, 0);
        assert!(bytes > 0);
    }
    assert_eq!(server.node.store.have().hash(), before, "stan serwera bez zmian");
    assert_eq!(server.node.store.have().to_proto(), total_before.to_proto());
}

#[test]
fn stockset_magazyniera_nie_przechodzi_meshem_ale_dochodzi_do_serwera() {
    let sc = scenario();
    let mut server = LocalServer::seeded(&sc);
    let mut wh = SimDevice::new(&sc, "Magazynier W2", Some((Role::Warehouse, 11)), true);
    let mut drv = SimDevice::new(&sc, "Kierowca K3", Some((Role::Driver, 3)), true);
    wh.server_sync(&mut server).unwrap();
    drv.server_sync(&mut server).unwrap();
    let v = wh.emit(Payload::StockSet(pb::StockSet { site_id: 11, product: pb::Product::Water as i32, qty: 17 })).unwrap();
    assert_eq!(v.scope, Scope::Direct);
    let rep = mesh_sync(&mut wh, &mut drv);
    assert!(rep.accepted_b.is_empty() && rep.rejected_b.is_empty(), "mesh nie niesie zakresu bezpośredniego");
    assert!(!drv.has_event(&v.author, v.seq));
    // Do serwera idzie przez bramę magazyniera (Origin::Gateway)…
    wh.server_sync(&mut server).unwrap();
    assert!(server.node.store.have().contains(&v.author, v.seq));
    // …a serwer nie odsyła go innym telefonom.
    drv.server_sync(&mut server).unwrap();
    assert!(!drv.has_event(&v.author, v.seq));
}

#[test]
fn zdarzenie_przez_mesh_nie_zmienia_zakresu_serwer() {
    // Zdarzenie zakresu „serwer” (np. oferta) wstrzyknięte do magazynu telefonu: sąsiad go nie dostaje.
    let sc = scenario();
    let mut server = LocalServer::seeded(&sc);
    let (_fac, mut res, mut drv) = trio(&sc, &mut server);
    let hq = sz_sim::device::demo_keypair(&sc, Role::Hq, 0);
    let offer = Payload::OfferIssued(pb::OfferIssued { offer_id: 1, order_id: 1, carrier_id: 1, vehicle_id: 1, from_site: 10, timeout_s: 30 });
    let v = server.node.emit(&hq, offer, sz_sim::now_ms());
    assert_eq!(v.scope, Scope::Server);
    drv.server_sync(&mut server).unwrap();
    mesh_sync(&mut drv, &mut res);
    assert!(!drv.has_event(&v.author, v.seq) && !res.has_event(&v.author, v.seq));
}

/// Mały serwer HTTP w wątku: `POST /v1/sync` obsługuje `handle_sync`, `POST /api/offers/1/answer` odpowiada 403.
fn spawn_http(server: Arc<Mutex<LocalServer>>) -> String {
    let listener = TcpListener::bind("127.0.0.1:0").unwrap();
    let addr = listener.local_addr().unwrap();
    std::thread::spawn(move || {
        for stream in listener.incoming() {
            let Ok(mut s) = stream else { continue };
            let mut buf = Vec::new();
            let mut chunk = [0u8; 4096];
            let (head_end, len) = loop {
                let n = s.read(&mut chunk).unwrap_or(0);
                if n == 0 {
                    break (0, 0);
                }
                buf.extend_from_slice(&chunk[..n]);
                if let Some(p) = buf.windows(4).position(|w| w == b"\r\n\r\n") {
                    let head = String::from_utf8_lossy(&buf[..p]).to_ascii_lowercase();
                    let len = head.lines().find_map(|l| l.strip_prefix("content-length:")).and_then(|v| v.trim().parse().ok()).unwrap_or(0usize);
                    break (p + 4, len);
                }
            };
            if head_end == 0 {
                continue;
            }
            while buf.len() < head_end + len {
                let n = s.read(&mut chunk).unwrap_or(0);
                if n == 0 {
                    break;
                }
                buf.extend_from_slice(&chunk[..n]);
            }
            let first = String::from_utf8_lossy(&buf).lines().next().unwrap_or_default().to_string();
            let (status, ctype, body): (&str, &str, Vec<u8>) = if first.starts_with("POST /v1/sync") {
                let req = pb::SyncRequest::decode(&buf[head_end..head_end + len]).unwrap();
                let resp = server.lock().unwrap().exchange(&req).unwrap();
                ("200 OK", "application/x-protobuf", resp.encode_to_vec())
            } else if first.starts_with("POST /api/offers/1/answer") {
                ("403 Forbidden", "application/json", br#"{"ok":false,"error":"forbidden","message":"to nie Twoja oferta"}"#.to_vec())
            } else {
                ("404 Not Found", "application/json", b"{}".to_vec())
            };
            let head = format!("HTTP/1.1 {status}\r\nContent-Type: {ctype}\r\nContent-Length: {}\r\nConnection: close\r\n\r\n", body.len());
            let _ = s.write_all(head.as_bytes());
            let _ = s.write_all(&body);
        }
    });
    format!("http://{addr}")
}

#[test]
fn synchronizacja_z_serwerem_przez_prawdziwe_http() {
    let sc = scenario();
    let server = Arc::new(Mutex::new(LocalServer::seeded(&sc)));
    let url = spawn_http(server.clone());
    let mut fac = SimDevice::new(&sc, "Placówka", Some((Role::Facility, 1)), true);
    let rep = fac.server_sync_url(&url).expect("sync po HTTP");
    assert!(rep.new_events > 0 && rep.rounds >= 1);
    let v = fac.emit(need(5)).unwrap();
    fac.server_sync_url(&url).unwrap();
    assert!(server.lock().unwrap().node.store.have().contains(&v.author, v.seq));
    // Kolejna synchronizacja bez zmian: serwer nic nowego nie przyjmuje.
    let before = server.lock().unwrap().node.store.have().hash();
    fac.server_sync_url(&url).unwrap();
    assert_eq!(server.lock().unwrap().node.store.have().hash(), before);
    // Klient HTTP czyta też błędy panelu jako PanelError.
    let panel = PanelClient::new(&url).unwrap();
    let e = panel.offer_answer(1, 2, true).unwrap_err();
    let pe = e.downcast_ref::<PanelError>().expect("PanelError");
    assert_eq!((pe.status, pe.code.as_str()), (403, "forbidden"));
    assert!(panel.order(&NewOrder { to_site: 1, product: "water".into(), qty: 1, deadline_min: 60, critical: false, from_site: None }).is_err());
    // Urządzenie w „trybie samolotowym” nie wysyła żądań.
    let mut off = SimDevice::new(&sc, "Offline", None, false);
    assert!(off.server_sync(&mut HttpEndpoint::new(&url).unwrap()).is_err());
}

#[test]
fn pomiar_transferu_trzech_paczek_i_progi_regresji() {
    let sc = scenario();
    assert_eq!(measure::sixty_events(&sc).len(), 60);
    let rows = measure::measure_all(&sc, None).unwrap();
    let by = |n: &str| rows.iter().find(|r| r.name == n).unwrap().clone();
    let (start, catch, single) = (by("Startowa"), by("Nadrabianie"), by("Pojedyncze zgłoszenie"));
    assert_eq!((start.events, catch.events, single.events), (29, 60, 1));
    // Progi ustawione po pierwszym pomiarze (z niewielkim zapasem), żeby pilnowały regresji.
    assert!(start.wire_bytes <= 3300, "startowa: {} B", start.wire_bytes);
    assert!(catch.wire_bytes <= 5700, "nadrabianie: {} B", catch.wire_bytes);
    assert!(single.wire_bytes <= 115, "pojedyncze zgłoszenie: {} B", single.wire_bytes);
    for r in &rows {
        assert!(r.wire_bytes <= r.raw_bytes, "{}: kompresja nie może pogarszać wyniku", r.name);
        assert!(r.wire_bytes * 2 < r.json_bytes, "{}: oszczędność względem JSON poniżej 50%", r.name);
    }
}
