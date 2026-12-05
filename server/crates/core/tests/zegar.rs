//! R1 — zegar hybrydowy (spec 03 §4; 05 §7; 10 §2 „Zegar”).
//!
//! Nadanie: `hlc = max(ostatni + 1, czas_ścienny_ms << 16)`.
//! Odbiór: `ostatni = max(ostatni, zdalny)`, o ile część czasowa zdalnego nie wyprzedza lokalnego
//! zegara o więcej niż 5 minut.

use sz_core::{Hlc, HlcClock};

const W: u64 = 1_780_000_000_000;
const MIN5: u64 = 5 * 60 * 1000;

#[test]
fn hlc_sklada_sie_z_48_bitow_ms_i_16_bitow_licznika() {
    let h = Hlc((W << 16) | 0x1234);
    assert_eq!(h.wall_ms(), W);
    assert_eq!(h.counter(), 0x1234);
    let max = Hlc(u64::MAX);
    assert_eq!(max.wall_ms(), (1u64 << 48) - 1);
    assert_eq!(max.counter(), 0xFFFF);
}

#[test]
fn pierwsze_nadanie_to_czas_scienny_przesuniety_o_16_bitow() {
    let mut c = HlcClock::default();
    let h = c.now(W);
    assert_eq!(h, Hlc(W << 16));
    assert_eq!((h.wall_ms(), h.counter()), (W, 0));
}

#[test]
fn monotoniczny_przy_cofnieciu_czasu_sciennego() {
    let mut c = HlcClock::default();
    let mut prev = c.now(W);
    for wall in [W - 1, W - 60_000, W - 86_400_000, 0, W, W - 5] {
        let h = c.now(wall);
        assert!(h > prev, "cofnięcie zegara ściennego do {wall}: {h:?} ≤ {prev:?}");
        assert_eq!(h.wall_ms(), W, "przy cofniętym zegarze część czasowa zostaje na najwyższej widzianej");
        prev = h;
    }
    // Gdy czas ścienny znów rośnie, zegar dogania czas ścienny.
    let h = c.now(W + 10);
    assert_eq!(h, Hlc((W + 10) << 16));
}

#[test]
fn wiele_znacznikow_w_tej_samej_milisekundzie_rosnie_scisle() {
    let mut c = HlcClock::default();
    let mut prev = c.now(W);
    for i in 1..=1000u16 {
        let h = c.now(W);
        assert!(h > prev);
        assert_eq!((h.wall_ms(), h.counter()), (W, i));
        prev = h;
    }
}

#[test]
fn przepelnienie_licznika_w_jednej_ms_nie_lamie_monotonicznosci() {
    let mut c = HlcClock::default();
    let mut prev = c.now(W);
    for _ in 0..70_000 {
        let h = c.now(W);
        assert!(h > prev);
        prev = h;
    }
}

#[test]
fn zdalny_z_przyszlosci_powyzej_5_min_nie_przestawia_zegara() {
    let mut c = HlcClock::default();
    let before = c.now(W);
    c.observe(Hlc((W + MIN5 + 1) << 16), W);
    c.observe(Hlc((W + 3_600_000) << 16), W);
    c.observe(Hlc(u64::MAX), W);
    let h = c.now(W);
    assert_eq!(h, Hlc(before.0 + 1), "zegar przestawiony przez znacznik z dalekiej przyszłości");
}

#[test]
fn zdalny_z_przyszlosci_do_5_min_przestawia_zegar() {
    for ahead in [1u64, 60_000, MIN5] {
        let mut c = HlcClock::default();
        c.now(W);
        let remote = Hlc(((W + ahead) << 16) | 7);
        c.observe(remote, W);
        let h = c.now(W);
        assert!(h > remote, "wyprzedzenie {ahead} ms: {h:?} ≤ {remote:?}");
        assert_eq!(h, Hlc(remote.0 + 1));
    }
}

#[test]
fn zdalny_z_przeszlosci_nie_cofa_zegara() {
    let mut c = HlcClock::default();
    let a = c.now(W);
    c.observe(Hlc((W - 10_000) << 16), W);
    let b = c.now(W);
    assert_eq!(b, Hlc(a.0 + 1));
}

#[test]
fn obserwacja_rowna_ostatniemu_daje_nastepny_wiekszy() {
    let mut c = HlcClock::default();
    let a = c.now(W);
    c.observe(a, W);
    assert!(c.now(W) > a);
}

#[test]
fn granica_5_min_liczona_od_zegara_sciennego_odbiorcy() {
    // Ten sam zdalny znacznik: odrzucony przy starym czasie ściennym, przyjęty przy nowszym.
    let remote = Hlc((W + 10 * 60_000) << 16);
    let mut c = HlcClock::default();
    c.observe(remote, W);
    assert!(c.now(W) < remote);
    c.observe(remote, W + 6 * 60_000);
    assert!(c.now(W) > remote);
}
