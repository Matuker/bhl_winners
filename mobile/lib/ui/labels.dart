// Jedno miejsce na etykiety i ikony wyliczeń z kontraktu.
// Ikony: wyłącznie Material Icons, wariant outlined.

import 'package:flutter/material.dart';

import '../contracts/models.dart';
import 'tokens.dart';

// ── Produkty ──

String productLabel(Product p) => switch (p) {
      Product.water => 'Woda',
      Product.food => 'Żywność',
      Product.meds => 'Leki',
      Product.fuel => 'Paliwo',
      Product.blankets => 'Koce',
      Product.generator => 'Agregaty',
    };

/// Jednostka ładunkowa ze scenariusza (data/scenario/warszawa.json).
String productUnit(Product p) => switch (p) {
      Product.water => 'paleta 500 l',
      Product.food => 'skrzynia 100 porcji',
      Product.meds => 'zestaw',
      Product.fuel => 'beczka 200 l',
      Product.blankets => 'paczka 50 szt.',
      Product.generator => 'szt.',
    };

IconData productIcon(Product p) => switch (p) {
      Product.water => Icons.water_drop_outlined,
      Product.food => Icons.restaurant_outlined,
      Product.meds => Icons.medication_outlined,
      Product.fuel => Icons.local_gas_station_outlined,
      Product.blankets => Icons.bed_outlined,
      Product.generator => Icons.bolt_outlined,
    };

// ── Punkty ──

String siteKindLabel(SiteKind k) => switch (k) {
      SiteKind.hospital => 'Szpital',
      SiteKind.aidPoint => 'Punkt pomocy',
      SiteKind.shelter => 'Schronienie',
      SiteKind.waterPoint => 'Punkt wody',
      SiteKind.warehouse => 'Magazyn',
    };

IconData siteKindIcon(SiteKind k) => switch (k) {
      SiteKind.hospital => Icons.local_hospital_outlined,
      SiteKind.aidPoint => Icons.medical_services_outlined,
      SiteKind.shelter => Icons.home_outlined,
      SiteKind.waterPoint => Icons.opacity_outlined,
      SiteKind.warehouse => Icons.warehouse_outlined,
    };

// ── Dostępność ──

String availabilityLabel(Availability? a) => switch (a) {
      Availability.open => 'Otwarte',
      Availability.limited => 'Ograniczone',
      Availability.full => 'Brak miejsc',
      Availability.closed => 'Zamknięte',
      null => 'Brak danych',
    };

IconData availabilityIcon(Availability? a) => switch (a) {
      Availability.open => Icons.check_circle_outline,
      Availability.limited => Icons.timelapse_outlined,
      Availability.full => Icons.block_outlined,
      Availability.closed => Icons.lock_outline,
      null => Icons.help_outline,
    };

Color availabilityColor(Availability? a) => switch (a) {
      Availability.open => SzColors.positive,
      Availability.limited => SzColors.warning,
      Availability.full => SzColors.critical,
      Availability.closed => SzColors.critical,
      null => SzColors.textSecondary,
    };

// ── Pilność ──

String urgencyLabel(Urgency u) => switch (u) {
      Urgency.critical => 'Krytyczna',
      Urgency.high => 'Wysoka',
      Urgency.normal => 'Normalna',
      Urgency.low => 'Niska',
    };

IconData urgencyIcon(Urgency u) => switch (u) {
      Urgency.critical => Icons.report_outlined,
      Urgency.high => Icons.warning_amber_outlined,
      Urgency.normal => Icons.horizontal_rule,
      Urgency.low => Icons.arrow_downward_outlined,
    };

/// Kolor tylko dla krytycznej i wysokiej; normalna zwykłym tekstem, niska przygaszona.
Color urgencyColor(Urgency u) => switch (u) {
      Urgency.critical => SzColors.critical,
      Urgency.high => SzColors.warning,
      Urgency.normal => SzColors.text,
      Urgency.low => SzColors.textSecondary,
    };

// ── Utrudnienia i wiarygodność ──

String obstructionKindLabel(ObstructionKind k) => switch (k) {
      ObstructionKind.blocked => 'Droga zablokowana',
      ObstructionKind.flooded => 'Zalana droga',
      ObstructionKind.bridgeOut => 'Most nieprzejezdny',
      ObstructionKind.accident => 'Wypadek',
      ObstructionKind.debris => 'Gruz na jezdni',
    };

IconData obstructionKindIcon(ObstructionKind k) => switch (k) {
      ObstructionKind.blocked => Icons.block_outlined,
      ObstructionKind.flooded => Icons.flood_outlined,
      ObstructionKind.bridgeOut => Icons.dangerous_outlined,
      ObstructionKind.accident => Icons.car_crash_outlined,
      ObstructionKind.debris => Icons.construction_outlined,
    };

String credibilityLabel(CredibilityLevel l) => switch (l) {
      CredibilityLevel.unconfirmed => 'niepotwierdzone',
      CredibilityLevel.probable => 'prawdopodobne',
      CredibilityLevel.confirmed => 'potwierdzone',
    };

/// Liczba wypełnionych segmentów paska wiarygodności (1–3).
int credibilitySegments(CredibilityLevel l) => switch (l) {
      CredibilityLevel.unconfirmed => 1,
      CredibilityLevel.probable => 2,
      CredibilityLevel.confirmed => 3,
    };

// ── Źródło, rola, stany ──

String viaLabel(Via v) => switch (v) {
      Via.local => 'to urządzenie',
      Via.server => 'serwer',
      Via.nearby => 'mesh',
      Via.lan => 'LAN',
      Via.sim => 'symulacja',
    };

String roleLabel(Role r) => switch (r) {
      Role.resident => 'Mieszkaniec',
      Role.driver => 'Kierowca',
      Role.facility => 'Placówka',
      Role.warehouse => 'Magazynier',
    };

String needStateLabel(NeedState s) => switch (s) {
      NeedState.saved => 'Zapisane',
      NeedState.reachedHq => 'Dotarło do sztabu',
      NeedState.driverConfirmed => 'Kierowca potwierdził',
      NeedState.onTheWay => 'W drodze',
      NeedState.delivered => 'Dostarczone',
      NeedState.superseded => 'Zastąpione',
    };

String pickupStateLabel(PickupState s) => switch (s) {
      PickupState.reserved => 'Zarezerwowane',
      PickupState.enRoute => 'W drodze po odbiór',
      PickupState.pickedUp => 'Odebrane',
    };

String syncModeLabel(SyncMode m) => switch (m) {
      SyncMode.demo => 'Demo',
      SyncMode.normal => 'Normalny',
      SyncMode.saver => 'Oszczędny',
    };

// ── Czas i liczby ──

/// Polska odmiana: 1 zgłoszenie, 2–4 zgłoszenia, 5+ zgłoszeń.
String plural(int n, String one, String few, String many) {
  final abs = n.abs();
  if (abs == 1) return one;
  final last = abs % 10;
  final lastTwo = abs % 100;
  if (last >= 2 && last <= 4 && !(lastTwo >= 12 && lastTwo <= 14)) return few;
  return many;
}

/// Wiek: „teraz”, „2 min”, „3 h”, „2 d”.
String formatAge(Duration age) {
  if (age.isNegative) age = Duration.zero;
  if (age.inMinutes < 1) return 'teraz';
  if (age.inMinutes < 60) return '${age.inMinutes} min';
  if (age.inHours < 48) return '${age.inHours} h';
  return '${age.inDays} d';
}
