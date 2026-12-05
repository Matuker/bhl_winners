// Uprawnienia potrzebne do łączności awaryjnej (docs/spec/07-mobile.md, sekcja 4).
// Lista zależy od wersji Androida; sama biblioteka permission_handler nie zawsze
// poprawnie ocenia uprawnienia, których dana wersja nie zna, więc listę budujemy sami.
// iOS ma własną listę: Nearby potrzebuje tam tylko Bluetooth.

import 'package:permission_handler/permission_handler.dart';

import '../../app/platform.dart';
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

/// Uprawnienia wymagane na iPhonie. Zgodę na sieć lokalną (Nearby po Wi-Fi) system pyta sam.
const iosMeshPermissions = [
  MeshPermission(Permission.bluetooth, 'Bluetooth (wymiana danych z telefonami w pobliżu)'),
];

/// Na iPhonie lokalizacja służy tylko GPS: prosimy o nią razem z Bluetooth, ale odmowa nie wyłącza Nearby.
const iosOptionalPermissions = [Permission.locationWhenInUse];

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

Future<List<MeshPermission>> _getRequiredPermissions() async {
  if (isIosPlatform) return iosMeshPermissions;
  final snap = await RadioChannel.instance.read();

  return requiredMeshPermissions(snap.sdkInt);
}

/// Sprawdza bez pytania.
Future<MeshPermissionResult> checkMeshPermissions() async => _evaluate(await _getRequiredPermissions());

/// Prosi o wszystkie potrzebne uprawnienia naraz. Do użycia przez całą aplikację.
Future<MeshPermissionResult> ensureMeshPermissions() async {
  final list = await _getRequiredPermissions();
  final optional = isIosPlatform ? iosOptionalPermissions : const <Permission>[];

  await [...list.map((p) => p.permission), ...optional].request();

  // Powiadomienie usługi pracy w tle (Android 13+) nie jest wymagane: odmowa nie blokuje aplikacji ani usługi.
  if (!isIosPlatform && (await RadioChannel.instance.read()).sdkInt >= 33) {
    try {
      await Permission.notification.request();
    } catch (_) {}
  }

  return _evaluate(list);
}

Future<bool> meshPermissionsGranted() async => (await checkMeshPermissions()).granted;

/// Ustawienia aplikacji w systemie (gdy użytkownik odmówił).
Future<void> openMeshAppSettings() => openAppSettings();
