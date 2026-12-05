// Uprawnienia potrzebne do łączności awaryjnej (docs/spec/07-mobile.md, sekcja 4).
// Lista zależy od wersji Androida; sama biblioteka permission_handler nie zawsze
// poprawnie ocenia uprawnienia, których dana wersja nie zna, więc listę budujemy sami.

import 'package:permission_handler/permission_handler.dart';

import '../../transport/nearby/radio_channel.dart';

class MeshPermission {
  final Permission permission;
  final String label;
  const MeshPermission(this.permission, this.label);
}

/// Uprawnienia wymagane na danej wersji Androida (sdkInt = 0: nieznana, prosimy o wszystkie).
List<MeshPermission> requiredMeshPermissions(int sdkInt) {
  final unknown = sdkInt == 0;
  return [
    const MeshPermission(Permission.locationWhenInUse, 'Lokalizacja (wykrywanie urządzeń w pobliżu)'),
    if (unknown || sdkInt >= 31) ...const [
      MeshPermission(Permission.bluetoothScan, 'Bluetooth: wyszukiwanie urządzeń'),
      MeshPermission(Permission.bluetoothAdvertise, 'Bluetooth: bycie widocznym dla innych'),
      MeshPermission(Permission.bluetoothConnect, 'Bluetooth: łączenie z urządzeniami'),
    ],
    if (unknown || sdkInt >= 33)
      const MeshPermission(Permission.nearbyWifiDevices, 'Urządzenia w pobliżu (Wi-Fi)'),
  ];
}

class MeshPermissionResult {
  final List<String> missing; // czytelne nazwy braków
  final bool permanentlyDenied; // system nie pokaże już okna zgody
  const MeshPermissionResult(this.missing, this.permanentlyDenied);
  bool get granted => missing.isEmpty;
}

Future<MeshPermissionResult> _evaluate(List<MeshPermission> list) async {
  final missing = <String>[];
  var permanent = false;
  for (final p in list) {
    final s = await p.permission.status;
    if (!s.isGranted && !s.isLimited) {
      missing.add(p.label);
      if (s.isPermanentlyDenied) permanent = true;
    }
  }
  return MeshPermissionResult(missing, permanent);
}

/// Sprawdza bez pytania.
Future<MeshPermissionResult> checkMeshPermissions() async {
  final snap = await RadioChannel.instance.read();
  return _evaluate(requiredMeshPermissions(snap.sdkInt));
}

/// Prosi o wszystkie potrzebne uprawnienia naraz. Do użycia przez całą aplikację.
Future<MeshPermissionResult> ensureMeshPermissions() async {
  final snap = await RadioChannel.instance.read();
  final list = requiredMeshPermissions(snap.sdkInt);
  await [for (final p in list) p.permission].request();
  // Powiadomienie (Android 13+) nie jest wymagane: odmowa nie blokuje aplikacji ani usługi.
  if (snap.sdkInt >= 33) {
    try {
      await Permission.notification.request();
    } catch (_) {}
  }
  return _evaluate(list);
}

Future<bool> meshPermissionsGranted() async => (await checkMeshPermissions()).granted;

/// Ustawienia aplikacji w systemie (gdy użytkownik odmówił).
Future<void> openMeshAppSettings() => openAppSettings();
