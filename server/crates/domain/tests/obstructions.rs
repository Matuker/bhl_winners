//! 10 §2: wiarygodność utrudnień wg tabeli w 06 §4.

mod common;

use std::collections::BTreeMap;

use common::*;
use sz_core::pb::Role;
use sz_domain::dto::{Obstruction, ObstructionLevel};

fn obstructions(g: &Gen, now: u64) -> Vec<Obstruction> {
    // sprawdzamy też odwróconą kolejność dotarcia
    let mut r = g.events.clone();
    r.reverse();
    let a = g.world().obstructions(now, &BTreeMap::new());
    let b = world(&r).obstructions(now, &BTreeMap::new());
    assert_eq!(serde_json::to_value(&a).unwrap(), serde_json::to_value(&b).unwrap());
    a
}

fn cred(g: &Gen, now: u64) -> f64 {
    let o = obstructions(g, now);
    assert_eq!(o.len(), 1, "jeden odcinek");
    o[0].credibility
}

const TTL: u32 = 7200;

fn emit(g: &mut Gen, role: Role, subject: u32, ms: u64, passable: bool) {
    g.emit_ttl(role, subject, ms, TTL, obs(7, passable));
}

#[test]
fn jeden_kierowca_to_050_niepotwierdzone_i_blokuje() {
    let mut g = Gen::new();
    emit(&mut g, Role::Driver, 1, T0 + 1_000, false);
    assert!((cred(&g, NOW) - 0.5).abs() < 1e-9);
    let o = &obstructions(&g, NOW)[0];
    assert_eq!(o.level, ObstructionLevel::Unconfirmed);
    assert!(o.blocks_routing, "c >= 0,5 blokuje routing");
    assert!(g.world().blocked_edges(NOW).contains(&7));
}

#[test]
fn dwoch_kierowcow_to_075_prawdopodobne() {
    let mut g = Gen::new();
    emit(&mut g, Role::Driver, 1, T0 + 1_000, false);
    emit(&mut g, Role::Driver, 2, T0 + 1_100, false);
    assert!((cred(&g, NOW) - 0.75).abs() < 1e-9);
    let o = &obstructions(&g, NOW)[0];
    assert_eq!(o.level, ObstructionLevel::Probable);
    assert_eq!((o.confirmations, o.denials), (2, 0));
}

#[test]
fn trzech_kierowcow_to_co_najmniej_0875_potwierdzone() {
    let mut g = Gen::new();
    for k in 1..=3 {
        emit(&mut g, Role::Driver, k, T0 + 1_000 + u64::from(k), false);
    }
    let c = cred(&g, NOW);
    assert!(c >= 0.875 - 1e-9, "c = {c}");
    assert_eq!(obstructions(&g, NOW)[0].level, ObstructionLevel::Confirmed);
}

#[test]
fn sztab_to_10_potwierdzone() {
    let mut g = Gen::new();
    emit(&mut g, Role::Hq, 0, T0 + 1_000, false);
    assert!((cred(&g, NOW) - 1.0).abs() < 1e-9);
    assert_eq!(obstructions(&g, NOW)[0].level, ObstructionLevel::Confirmed);
}

#[test]
fn spedytor_ma_zaufanie_06() {
    let mut g = Gen::new();
    emit(&mut g, Role::Dispatcher, 1, T0 + 1_000, false);
    assert!((cred(&g, NOW) - 0.6).abs() < 1e-9);
}

#[test]
fn dwoch_kierowcow_i_jedno_przejezdne_to_0375_nie_blokuje() {
    let mut g = Gen::new();
    emit(&mut g, Role::Driver, 1, T0 + 1_000, false);
    emit(&mut g, Role::Driver, 2, T0 + 1_100, false);
    emit(&mut g, Role::Driver, 3, T0 + 1_200, true);
    let o = &obstructions(&g, NOW)[0];
    assert!((o.credibility - 0.375).abs() < 1e-9);
    assert_eq!(o.level, ObstructionLevel::Unconfirmed);
    assert!(!o.blocks_routing);
    assert_eq!((o.confirmations, o.denials), (2, 1));
    assert!(g.world().blocked_edges(NOW).is_empty());
}

#[test]
fn ten_sam_autor_dwa_razy_liczy_sie_raz_i_liczy_sie_ostatnia_obserwacja() {
    let mut g = Gen::new();
    emit(&mut g, Role::Driver, 1, T0 + 1_000, false);
    emit(&mut g, Role::Driver, 1, T0 + 2_000, false);
    emit(&mut g, Role::Driver, 1, T0 + 3_000, false);
    assert!((cred(&g, NOW) - 0.5).abs() < 1e-9, "trzy zgłoszenia jednego kierowcy to jeden głos");
    // ten sam kierowca zmienia zdanie: ostatnie (wg seq) to „przejezdne” -> nie ma nieprzejezdnych
    emit(&mut g, Role::Driver, 1, T0 + 4_000, true);
    assert!(obstructions(&g, NOW).is_empty(), "same obserwacje „przejezdne” nie tworzą utrudnienia");
    assert!(g.world().blocked_edges(NOW).is_empty());
    // i znowu zmienia: znów nieprzejezdne
    emit(&mut g, Role::Driver, 1, T0 + 5_000, false);
    assert!((cred(&g, NOW) - 0.5).abs() < 1e-9);
}

#[test]
fn ostatnia_obserwacja_autora_liczy_sie_wg_seq_a_nie_hlc() {
    let mut g = Gen::new();
    g.emit_at(Role::Driver, 1, 1, (T0 + 9_000) << 16, obs(7, false));
    g.emit_at(Role::Driver, 1, 2, (T0 + 3_000) << 16, obs(7, true)); // seq 2, ale starszy zegar
    for e in &mut g.events {
        if matches!(e.v.payload, sz_core::Payload::Obstruction(_)) {
            e.v.ttl_s = TTL;
        }
    }
    assert!(obstructions(&g, NOW).is_empty());
}

#[test]
fn wygasniecie_obserwacji_obniza_wynik() {
    let mut g = Gen::new();
    g.emit_ttl(Role::Driver, 1, T0 + 1_000, 600, obs(7, false));
    g.emit_ttl(Role::Driver, 2, T0 + 1_100, 7200, obs(7, false));
    assert!((cred(&g, T0 + 500_000) - 0.75).abs() < 1e-9);
    // po 600 s pierwsza wygasa: zostaje jeden kierowca
    assert!((cred(&g, T0 + 1_000 + 600_000) - 0.5).abs() < 1e-9);
    // po 7200 s znika całe utrudnienie i odcinek wraca do grafu
    assert!(obstructions(&g, T0 + 1_100 + 7_200_000).is_empty());
    assert!(g.world().blocked_edges(T0 + 1_100 + 7_200_000).is_empty());
}

#[test]
fn wygasniecie_przejezdnego_podnosi_wynik() {
    let mut g = Gen::new();
    g.emit_ttl(Role::Driver, 1, T0 + 1_000, 7200, obs(7, false));
    g.emit_ttl(Role::Driver, 2, T0 + 1_100, 7200, obs(7, false));
    g.emit_ttl(Role::Driver, 3, T0 + 1_200, 300, obs(7, true));
    assert!((cred(&g, T0 + 100_000) - 0.375).abs() < 1e-9);
    assert!((cred(&g, T0 + 1_200 + 300_000) - 0.75).abs() < 1e-9);
}

#[test]
fn kazde_potwierdzenie_ma_wlasny_czas_wpis_zyje_tak_dlugo_jak_ktos_potwierdza() {
    let mut g = Gen::new();
    g.emit_ttl(Role::Driver, 1, T0 + 1_000, 600, obs(7, false));
    g.emit_ttl(Role::Driver, 2, T0 + 500_000, 600, obs(7, false)); // odświeżenie przed wygaśnięciem
    let later = T0 + 1_000 + 650_000; // pierwsze wygasło, drugie żyje
    let o = obstructions(&g, later);
    assert_eq!(o.len(), 1);
    assert!((o[0].credibility - 0.5).abs() < 1e-9);
    assert_eq!(o[0].expires_at_ms, T0 + 500_000 + 600_000);
}

#[test]
fn niezalezne_odcinki_nie_mieszaja_sie_i_blocked_edges_stosuje_prog_05() {
    let mut g = Gen::new();
    g.emit_ttl(Role::Driver, 1, T0 + 1_000, TTL, obs(7, false));
    g.emit_ttl(Role::Driver, 2, T0 + 1_100, TTL, obs(8, false));
    g.emit_ttl(Role::Driver, 3, T0 + 1_200, TTL, obs(8, false));
    g.emit_ttl(Role::Driver, 4, T0 + 1_300, TTL, obs(8, true)); // 0,75 * 0,5 = 0,375
    g.emit_ttl(Role::Driver, 5, T0 + 1_400, TTL, obs(9, true)); // same „przejezdne”
    let w = g.world();
    let b = w.blocked_edges(NOW);
    assert!(b.contains(&7) && !b.contains(&8) && !b.contains(&9));
    let all = w.obstructions(NOW, &BTreeMap::new());
    assert_eq!(all.iter().map(|o| o.edge_id).collect::<Vec<_>>(), vec![7, 8]);
}

#[test]
fn utrudnienie_ma_linie_z_geometrii_albo_punkt_zgloszenia() {
    let mut g = Gen::new();
    emit(&mut g, Role::Driver, 1, T0 + 1_000, false);
    let w = g.world();
    let o = &w.obstructions(NOW, &BTreeMap::new())[0];
    assert_eq!(o.line, vec![(o.lat, o.lon)]);
    let mut lines = BTreeMap::new();
    lines.insert(7u32, vec![(52.0, 21.0), (52.1, 21.1)]);
    assert_eq!(w.obstructions(NOW, &lines)[0].line.len(), 2);
}
