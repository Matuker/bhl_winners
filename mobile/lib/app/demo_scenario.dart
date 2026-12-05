// Dane scenariusza demo potrzebne telefonowi (data/scenario/warszawa.json): fraza kluczy,
// lista tożsamości do aktywacji demo i tabela pojazd → przewoźnik (z nadań jej nie da się odczytać).

import '../contracts/models.dart';

/// Fraza scenariusza; z niej wyprowadzamy klucze demo (spec 03 §3) i klucz sztabu.
/// Podmieniana przez `--dart-define=DEMO_SEED=...`.
const String kDemoPhrase = String.fromEnvironment('DEMO_SEED', defaultValue: 'sztafeta-bhl-2026');

/// Tożsamości ze scenariusza, które da się aktywować na telefonie (bez sztabu i spedytorów).
const List<DemoIdentity> kDemoIdentities = <DemoIdentity>[
  DemoIdentity(role: Role.facility, subjectId: 1, name: 'Szpital Praski'),
  DemoIdentity(role: Role.facility, subjectId: 2, name: 'Szpital Dzieciątka Jezus'),
  DemoIdentity(role: Role.facility, subjectId: 3, name: 'Szpital Czerniakowski'),
  DemoIdentity(role: Role.facility, subjectId: 4, name: 'Punkt pomocy Plac Defilad'),
  DemoIdentity(role: Role.facility, subjectId: 5, name: 'Punkt pomocy Politechnika'),
  DemoIdentity(role: Role.facility, subjectId: 6, name: 'Schronienie Torwar'),
  DemoIdentity(role: Role.driver, subjectId: 1, name: 'K1 · Anna Nowak'),
  DemoIdentity(role: Role.driver, subjectId: 2, name: 'K2 · Piotr Zieliński'),
  DemoIdentity(role: Role.driver, subjectId: 3, name: 'K3 · Marek Wójcik'),
  DemoIdentity(role: Role.driver, subjectId: 4, name: 'K4 · Ewa Kamińska'),
  DemoIdentity(role: Role.driver, subjectId: 5, name: 'K5 · Tomasz Lewandowski'),
  DemoIdentity(role: Role.driver, subjectId: 6, name: 'K6 · Julia Dąbrowska'),
  DemoIdentity(role: Role.warehouse, subjectId: 10, name: 'Magazynier W1 Odolany'),
  DemoIdentity(role: Role.warehouse, subjectId: 11, name: 'Magazynier W2 Port Praski'),
  DemoIdentity(role: Role.warehouse, subjectId: 12, name: 'Magazynier W3 Siekierki'),
];

/// Pojazd → przewoźnik (`vehicles[].carrier_id` ze scenariusza).
const Map<int, int> kVehicleCarrier = <int, int>{1: 1, 2: 1, 3: 2, 4: 2, 5: 3, 6: 3};
