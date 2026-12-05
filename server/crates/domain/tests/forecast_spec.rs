//! Testy „po oddaniu” prognozy wyczerpania wg spec 04 §9, 05 §4 i 10 §2 (R5 / M6).

use sz_domain::dto::{Alert, ForecastSubject, Product};
use sz_domain::forecast::{
    forecast_facility, forecast_inputs, forecast_warehouse, Alternative, Delivery, FacilityInput, WarehouseInput,
};

const H: u64 = 3_600_000;
const MIN: u64 = 60_000;
const NOW: u64 = 1_800_000_000_000;

fn placowka(lasts_min: u32, rate: Option<f64>, deliveries: Vec<Delivery>) -> FacilityInput {
    FacilityInput {
        site_id: 4,
        product: Product::Water,
        reported_at_ms: NOW,
        lasts_min,
        rate_per_h: rate,
        deliveries,
    }
}

fn magazyn(qty: f64, reserved: f64, last60: f64) -> WarehouseInput {
    WarehouseInput {
        site_id: 2,
        name: "W2".into(),
        product: Product::Water,
        qty,
        reserved,
        pickups_last_60min: last60,
        planned_pickups: vec![],
        reserved_pickups: vec![],
        open_demand: 0.0,
        alternatives: vec![
            Alternative { site_id: 7, name: "W7".into(), available: 50.0, travel_s: 1500 },
            Alternative { site_id: 5, name: "W5".into(), available: 20.0, travel_s: 840 },
        ],
    }
}

// ---------- placówka ----------

#[test]
fn placowka_lasts_min_daje_termin() {
    let f = forecast_facility(&placowka(90, None, vec![]), NOW);
    assert_eq!(f.subject, ForecastSubject::Facility);
    assert_eq!(f.site_id, 4);
    assert_eq!(f.depletes_at_ms, Some(NOW + 90 * MIN));
}

#[test]
fn placowka_termin_liczony_od_czasu_zgloszenia_a_nie_od_teraz() {
    let mut p = placowka(60, None, vec![]);
    p.reported_at_ms = NOW - 30 * MIN;
    assert_eq!(forecast_facility(&p, NOW).depletes_at_ms, Some(NOW + 30 * MIN));
}

#[test]
fn placowka_dostawa_z_tempem_wydluza() {
    // wyczerpanie T+2h; dostawa 30 j.ł. o T+1h przy 10/h: max(teraz, poprzednie) + 3 h = T+5 h
    let p = placowka(120, Some(10.0), vec![Delivery { at_ms: NOW + H, qty: 30.0, lasts_min_override: None }]);
    assert_eq!(forecast_facility(&p, NOW).depletes_at_ms, Some(NOW + 5 * H));
    assert_eq!(forecast_facility(&p, NOW).rate_per_h, 10.0);
}

#[test]
fn placowka_dostawa_po_wyczerpaniu_liczy_od_dostawy() {
    // wyczerpanie T+1h, dostawa T+3h qty 20 przy 10/h: max(T+3h, T+1h) + 2h = T+5h
    let p = placowka(60, Some(10.0), vec![Delivery { at_ms: NOW + 3 * H, qty: 20.0, lasts_min_override: None }]);
    assert_eq!(forecast_facility(&p, NOW).depletes_at_ms, Some(NOW + 5 * H));
}

#[test]
fn placowka_dwie_dostawy_kumuluja_sie() {
    let p = placowka(
        60,
        Some(10.0),
        vec![
            Delivery { at_ms: NOW + 2 * H, qty: 10.0, lasts_min_override: None }, // po wyczerpaniu: T+2h+1h = T+3h
            Delivery { at_ms: NOW + 30 * MIN, qty: 5.0, lasts_min_override: None }, // wcześniej: T+1h+0,5h = T+1,5h
        ],
    );
    // kolejność wg czasu: najpierw T+30min (-> 1,5h), potem T+2h po wyczerpaniu (-> 3h)
    assert_eq!(forecast_facility(&p, NOW).depletes_at_ms, Some(NOW + 3 * H));
}

#[test]
fn placowka_delivery_confirmed_lasts_min_nadpisuje() {
    let p = placowka(
        60,
        Some(10.0),
        vec![Delivery { at_ms: NOW + H, qty: 1000.0, lasts_min_override: Some(300) }],
    );
    // 5 h od dostawy, niezależnie od qty i tempa
    assert_eq!(forecast_facility(&p, NOW).depletes_at_ms, Some(NOW + H + 5 * H));
    // także bez znanego tempa
    let p = placowka(60, None, vec![Delivery { at_ms: NOW + H, qty: 1.0, lasts_min_override: Some(300) }]);
    assert_eq!(forecast_facility(&p, NOW).depletes_at_ms, Some(NOW + 6 * H));
}

#[test]
fn placowka_dostawa_bez_tempa_zamyka_potrzebe() {
    let p = placowka(60, None, vec![Delivery { at_ms: NOW + H / 2, qty: 10.0, lasts_min_override: None }]);
    let f = forecast_facility(&p, NOW);
    assert_eq!(f.depletes_at_ms, None);
    assert_eq!(f.alert, Alert::None);
    // tempo zerowe lub ujemne = nieznane
    for r in [Some(0.0), Some(-3.0)] {
        let p = placowka(60, r, vec![Delivery { at_ms: NOW + H / 2, qty: 10.0, lasts_min_override: None }]);
        assert_eq!(forecast_facility(&p, NOW).depletes_at_ms, None, "tempo {r:?}");
    }
}

#[test]
fn placowka_seria_ma_12_punktow_co_godzine_w_godzinach_do_wyczerpania() {
    let f = forecast_facility(&placowka(300, Some(10.0), vec![]), NOW);
    assert_eq!(f.series.len(), 12);
    for (i, (t, _)) in f.series.iter().enumerate() {
        assert_eq!(*t, (NOW + i as u64 * H) as f64, "czas punktu {i}");
    }
    // 5 h do wyczerpania: 5,4,3,2,1,0,0...
    for (i, expect) in [5.0, 4.0, 3.0, 2.0, 1.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0].iter().enumerate() {
        assert!((f.series[i].1 - expect).abs() < 1e-9, "wartość punktu {i}: {}", f.series[i].1);
    }
}

#[test]
fn placowka_wyczerpana_nie_ma_ujemnych_wartosci_i_jest_krytyczna() {
    let mut p = placowka(30, Some(10.0), vec![]);
    p.reported_at_ms = NOW - 5 * H;
    let f = forecast_facility(&p, NOW);
    assert_eq!(f.depletes_at_ms, Some(NOW - 5 * H + 30 * MIN));
    assert!(f.series.iter().all(|s| s.1 >= 0.0));
    assert_eq!(f.alert, Alert::Critical);
}

// ---------- magazyn ----------

#[test]
fn magazyn_stale_tempo_daje_liniowy_czas_do_zera() {
    // dostępne 90, tempo 10/h -> 9 h
    let f = forecast_warehouse(&magazyn(100.0, 10.0, 10.0), NOW);
    assert_eq!(f.subject, ForecastSubject::Warehouse);
    assert_eq!(f.depletes_at_ms, Some(NOW + 9 * H));
    assert_eq!(f.rate_per_h, 10.0);
    assert_eq!(f.series.len(), 12);
    for (i, (t, v)) in f.series.iter().enumerate() {
        assert_eq!(*t, (NOW + i as u64 * H) as f64);
        let expect = (90.0 - 10.0 * i as f64).max(0.0);
        assert!((v - expect).abs() < 1e-9, "punkt {i}: {v} != {expect}");
    }
}

#[test]
fn magazyn_podpowiedz_zgodna_z_przykladem_ze_specyfikacji() {
    let f = forecast_warehouse(&magazyn(100.0, 10.0, 10.0), NOW);
    assert_eq!(f.alert, Alert::Warn);
    assert_eq!(
        f.hint.as_deref(),
        Some("W2: woda skończy się za ok. 9 h przy obecnym tempie. Najbliższy zapas: W5 (14 min)")
    );
}

#[test]
fn magazyn_progi_alertow() {
    let alert = |qty: f64| forecast_warehouse(&magazyn(qty, 0.0, 10.0), NOW).alert;
    assert_eq!(alert(500.0), Alert::None); // 50 h
    assert_eq!(alert(121.0), Alert::None); // 12,1 h
    assert_eq!(alert(119.0), Alert::Warn); // 11,9 h
    assert_eq!(alert(31.0), Alert::Warn); // 3,1 h
    assert_eq!(alert(29.0), Alert::Critical); // 2,9 h
    assert_eq!(alert(0.0), Alert::Critical); // pusty
}

#[test]
fn magazyn_potrzeby_ponad_dostepne_to_krytyczne() {
    let mut m = magazyn(500.0, 0.0, 1.0); // 500 h do zera
    m.open_demand = 501.0;
    assert_eq!(forecast_warehouse(&m, NOW).alert, Alert::Critical);
    m.open_demand = 500.0;
    assert_eq!(forecast_warehouse(&m, NOW).alert, Alert::None);
    // rezerwacje pomniejszają dostępne
    let mut m = magazyn(500.0, 400.0, 1.0);
    m.open_demand = 150.0;
    assert_eq!(forecast_warehouse(&m, NOW).alert, Alert::Critical);
}

#[test]
fn magazyn_planowane_odbiory_widoczne_w_krzywej() {
    // brak odbiorów z 60 min; plan: 10 j.ł. o +30 min, 30 j.ł. o +2 h
    let mut m = magazyn(100.0, 0.0, 0.0);
    m.planned_pickups = vec![(NOW + 2 * H, 30.0), (NOW + 30 * MIN, 10.0)];
    let f = forecast_warehouse(&m, NOW);
    assert_eq!(f.series.len(), 12);
    assert!((f.series[0].1 - 100.0).abs() < 1e-9);
    assert!((f.series[1].1 - 90.0).abs() < 1e-9, "po odbiorze 10: {}", f.series[1].1);
    assert!((f.series[2].1 - 60.0).abs() < 1e-9, "po odbiorze 30: {}", f.series[2].1);
    assert!(f.series.windows(2).all(|w| w[1].1 <= w[0].1), "krzywa nie może rosnąć");
    // odbiór w ciągu 60 min wchodzi do tempa
    assert_eq!(f.rate_per_h, 10.0);
}

#[test]
fn magazyn_tempo_to_odbiory_z_ostatniej_godziny_plus_planowane_w_najblizszej() {
    let mut m = magazyn(1000.0, 0.0, 6.0);
    m.planned_pickups = vec![(NOW + 59 * MIN, 4.0), (NOW + 3 * H, 100.0)];
    let f = forecast_warehouse(&m, NOW);
    assert_eq!(f.rate_per_h, 10.0); // 6 + 4; odbiór za 3 h nie liczy się do tempa
    assert_eq!(f.depletes_at_ms, Some(NOW + 100 * H));
}

#[test]
fn magazyn_bez_ruchu_nie_ma_terminu_i_alertu() {
    let f = forecast_warehouse(&magazyn(100.0, 0.0, 0.0), NOW);
    assert_eq!(f.depletes_at_ms, None);
    assert_eq!(f.alert, Alert::None);
    assert_eq!(f.rate_per_h, 0.0);
    assert_eq!(f.series.len(), 12);
    assert!(f.series.iter().all(|s| (s.1 - 100.0).abs() < 1e-9));
}

#[test]
fn magazyn_pusty_i_nadmiar_rezerwacji_bez_paniki() {
    let f = forecast_warehouse(&magazyn(0.0, 0.0, 5.0), NOW);
    assert_eq!(f.depletes_at_ms, Some(NOW));
    assert_eq!(f.alert, Alert::Critical);
    let f = forecast_warehouse(&magazyn(10.0, 50.0, 5.0), NOW); // rezerwacje > stan
    assert!(f.series.iter().all(|s| s.1 >= 0.0 && s.1.is_finite()));
    assert_eq!(f.alert, Alert::Critical);
    // bez żadnych alternatyw
    let mut m = magazyn(10.0, 0.0, 5.0);
    m.alternatives.clear();
    let f = forecast_warehouse(&m, NOW);
    assert!(f.hint.is_some());
}

#[test]
fn podpowiedz_wskazuje_najblizszy_czasem_magazyn_z_towarem() {
    let mut m = magazyn(30.0, 0.0, 10.0); // 3 h -> warn
    m.alternatives = vec![
        Alternative { site_id: 9, name: "W9".into(), available: 0.0, travel_s: 60 }, // brak towaru
        Alternative { site_id: 8, name: "W8".into(), available: 99.0, travel_s: u32::MAX }, // brak przejazdu
        Alternative { site_id: 7, name: "W7".into(), available: 50.0, travel_s: 1500 },
        Alternative { site_id: 5, name: "W5".into(), available: 20.0, travel_s: 840 },
        Alternative { site_id: 2, name: "W2".into(), available: 20.0, travel_s: 1 }, // ten sam magazyn
    ];
    let h = forecast_warehouse(&m, NOW).hint.expect("jest alert, więc jest podpowiedź");
    assert!(h.contains("W5 (14 min)"), "{h}");
    assert!(!h.contains("W9") && !h.contains("W8") && !h.contains("W7"), "{h}");
    // blokada mostu zmienia kolejność: W7 staje się bliższy
    m.alternatives[3].travel_s = 3000;
    let h = forecast_warehouse(&m, NOW).hint.unwrap();
    assert!(h.contains("W7 (25 min)"), "{h}");
}

#[test]
fn forecast_inputs_najpierw_placowki_potem_magazyny() {
    let f = forecast_inputs(
        &[placowka(60, None, vec![]), placowka(90, None, vec![])],
        &[magazyn(100.0, 0.0, 10.0)],
        NOW,
    );
    assert_eq!(f.len(), 3);
    assert_eq!(f[0].subject, ForecastSubject::Facility);
    assert_eq!(f[1].subject, ForecastSubject::Facility);
    assert_eq!(f[2].subject, ForecastSubject::Warehouse);
    assert!(forecast_inputs(&[], &[], NOW).is_empty());
}

#[test]
fn json_zgodny_z_typem_forecast_ze_spec_05() {
    let f = forecast_warehouse(&magazyn(100.0, 10.0, 10.0), NOW);
    let v = serde_json::to_value(&f).unwrap();
    assert_eq!(v["subject"], "warehouse");
    assert_eq!(v["alert"], "warn");
    assert_eq!(v["series"].as_array().unwrap().len(), 12);
    assert!(v["series"][0].as_array().unwrap().len() == 2);
    assert!(v["series"][0][0].is_number() && v["series"][0][1].is_number());
    assert!(v["depletes_at_ms"].is_number());
    let g = forecast_warehouse(&magazyn(100.0, 0.0, 0.0), NOW);
    let v = serde_json::to_value(&g).unwrap();
    assert!(v["depletes_at_ms"].is_null(), "depletes_at_ms ma być null, nie brakować");
    assert!(v.get("hint").is_none() || v["hint"].is_string());
}

// ---------- usterki R5/R7: seria placówki, odbiory z przeszłości, rezerwacje ----------

#[test]
fn placowka_bez_terminu_nie_ma_serii_zer() {
    // dostawa bez tempa zamyka potrzebę: brak terminu, więc brak serii (a nie 12 zer = „wyczerpane”)
    let p = placowka(60, None, vec![Delivery { at_ms: NOW + H / 2, qty: 10.0, lasts_min_override: None }]);
    let f = forecast_facility(&p, NOW);
    assert_eq!(f.depletes_at_ms, None);
    assert!(f.series.is_empty(), "seria bez terminu ma być pusta, jest: {:?}", f.series);
}

#[test]
fn magazyn_odbiory_z_przeszlosci_nie_obnizaja_krzywej_ani_tempa() {
    // odbiór planowany 30 min temu jest już ujęty w stanie i w odbiorach z 60 min
    let mut m = magazyn(100.0, 0.0, 0.0);
    m.planned_pickups = vec![(NOW - 30 * MIN, 40.0)];
    let f = forecast_warehouse(&m, NOW);
    assert_eq!(f.rate_per_h, 0.0);
    assert_eq!(f.depletes_at_ms, None);
    assert!(f.series.iter().all(|s| (s.1 - 100.0).abs() < 1e-9), "krzywa: {:?}", f.series);
    // odbiór przyszły obok przeszłego: liczy się tylko przyszły
    m.planned_pickups = vec![(NOW - 30 * MIN, 40.0), (NOW + 90 * MIN, 10.0)];
    let f = forecast_warehouse(&m, NOW);
    assert!((f.series[0].1 - 100.0).abs() < 1e-9, "punkt 0: {}", f.series[0].1);
    assert!((f.series[1].1 - 100.0).abs() < 1e-9, "punkt 1: {}", f.series[1].1);
    assert!((f.series[2].1 - 90.0).abs() < 1e-9, "punkt 2 (po odbiorze 10 o +90 min): {}", f.series[2].1);
}

#[test]
fn magazyn_rezerwacja_z_planu_nie_jest_odejmowana_drugi_raz() {
    // stan 100, zarezerwowane 30 (dostępne 70); plan: ta rezerwacja (30 o +30 min) i 20 o +2 h
    let mut m = magazyn(100.0, 30.0, 0.0);
    m.reserved_pickups = vec![(NOW + 30 * MIN, 30.0)];
    m.planned_pickups = vec![(NOW + 2 * H, 20.0)];
    let f = forecast_warehouse(&m, NOW);
    assert!((f.series[0].1 - 70.0).abs() < 1e-9, "punkt 0: {}", f.series[0].1);
    // odbiór zarezerwowanych 30 nie zmienia „dostępne” (rezerwacja zwalnia się razem z odbiorem)
    assert!((f.series[1].1 - 70.0).abs() < 1e-9, "punkt 1: {}", f.series[1].1);
    // dopiero odbiór ponad rezerwację obniża dostępne
    assert!((f.series[2].1 - 50.0).abs() < 1e-9, "punkt 2: {}", f.series[2].1);
    // rezerwacja z odbiorem w ciągu 60 min wchodzi do tempa (spec 04 §9)
    assert_eq!(f.rate_per_h, 30.0);
}

#[test]
fn magazyn_rezerwacja_spoznionego_zlecenia_nie_chowa_przyszlej_potrzeby() {
    // stan 100, zarezerwowane 50 przez spóźnione zlecenie (ETA w przeszłości, poza `reserved_pickups`
    // po filtrze albo w ogóle poza planem); przyszła niezarezerwowana potrzeba 30 o +90 min
    let mut m = magazyn(100.0, 50.0, 0.0);
    m.planned_pickups = vec![(NOW + 90 * MIN, 30.0)];
    for spoznione in [vec![], vec![(NOW - 20 * MIN, 50.0)]] {
        m.reserved_pickups = spoznione;
        let f = forecast_warehouse(&m, NOW);
        assert!((f.series[0].1 - 50.0).abs() < 1e-9, "punkt 0: {}", f.series[0].1);
        assert!((f.series[1].1 - 50.0).abs() < 1e-9, "punkt 1: {}", f.series[1].1);
        assert!((f.series[2].1 - 20.0).abs() < 1e-9, "punkt 2 po odbiorze 30: {}", f.series[2].1);
    }
}
