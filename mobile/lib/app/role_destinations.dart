// Dolna nawigacja per rola (docs/spec/07-mobile.md, sekcja 6).
// Każda paczka ekranów podmienia WYŁĄCZNIE builder swoich pozycji w funkcji swojej roli.
// Pozycje bez ekranu pokazują `PlannedScreen` (jawna informacja, nie atrapa danych).
// Ekran łączności otwiera się z paska łączności, a aktywacja z ikony w nagłówku roli.

import 'package:flutter/material.dart';

import '../contracts/models.dart';
import '../features/driver/driver_home.dart';
import '../features/driver/driver_map_screen.dart';
import '../features/facility/facility_home.dart';
import '../features/facility/my_needs_screen.dart';
import '../features/facility/report_need_screen.dart';
import '../features/resident/announcements_screen.dart';
import '../features/resident/my_phone_screen.dart';
import '../features/resident/resident_home.dart';
import '../features/warehouse/inventory_screen.dart';
import '../features/warehouse/pickups_screen.dart';
import '../features/warehouse/warehouse_home.dart';

class RoleDestination {
  const RoleDestination({required this.label, required this.icon, required this.builder});

  final String label;
  final IconData icon;
  final WidgetBuilder builder;
}

List<RoleDestination> destinationsFor(Role role) => switch (role) {
      Role.driver => driverDestinations(),
      Role.facility => facilityDestinations(),
      Role.warehouse => warehouseDestinations(),
      Role.resident => residentDestinations(),
    };

/// Etykiety, po których powłoka rozpoznaje zakładki (znaczniki, przełączanie z paska powiadomień).
const kTabQueue = 'Kolejka';
const kTabMap = 'Mapa';
const kTabAnnouncements = 'Komunikaty';

final _announcements = RoleDestination(
  label: kTabAnnouncements,
  icon: Icons.campaign_outlined,
  builder: (_) => const AnnouncementsScreen(),
);

List<RoleDestination> driverDestinations() => [
      RoleDestination(label: 'Kolejka', icon: Icons.checklist_outlined, builder: (_) => const DriverHome()),
      RoleDestination(
        label: 'Mapa',
        icon: Icons.map_outlined,
        builder: (_) => const DriverMapScreen(),
      ),
      _announcements,
    ];

List<RoleDestination> facilityDestinations() => [
      RoleDestination(
        label: 'Placówka',
        icon: Icons.local_hospital_outlined,
        builder: (_) => const FacilityHome(),
      ),
      RoleDestination(
        label: 'Zgłoś',
        icon: Icons.add_circle_outline,
        builder: (_) => const ReportNeedScreen(),
      ),
      RoleDestination(
        label: 'Zgłoszenia',
        icon: Icons.timeline_outlined,
        builder: (_) => const MyNeedsScreen(),
      ),
      RoleDestination(
        label: 'Mapa',
        icon: Icons.map_outlined,
        builder: (_) => const ResidentHome(),
      ),
      _announcements,
    ];

List<RoleDestination> warehouseDestinations() => [
      RoleDestination(
        label: 'Magazyn',
        icon: Icons.warehouse_outlined,
        builder: (_) => const WarehouseHome(),
      ),
      RoleDestination(
        label: 'Inwentaryzacja',
        icon: Icons.fact_check_outlined,
        builder: (_) => const InventoryScreen(),
      ),
      RoleDestination(
        label: 'Do wydania',
        icon: Icons.outbox_outlined,
        builder: (_) => const PickupsScreen(),
      ),
      _announcements,
    ];

List<RoleDestination> residentDestinations() => [
      RoleDestination(label: 'Mapa', icon: Icons.map_outlined, builder: (_) => const ResidentHome()),
      RoleDestination(
        label: 'Komunikaty',
        icon: Icons.campaign_outlined,
        builder: (_) => const AnnouncementsScreen(),
      ),
      RoleDestination(
        label: 'Mój telefon',
        icon: Icons.phone_android_outlined,
        builder: (_) => const MyPhoneScreen(),
      ),
    ];
