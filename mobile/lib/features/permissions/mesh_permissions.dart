// Uprawnienia potrzebne do łączności awaryjnej (docs/spec/07-mobile.md, sekcja 4).
// Lista zależy od wersji Androida; sama biblioteka permission_handler nie zawsze
// poprawnie ocenia uprawnienia, których dana wersja nie zna, więc listę budujemy sami.
// iOS ma własną listę: Nearby potrzebuje tam tylko Bluetooth.

import 'package:flutter/services.dart' show MissingPluginException, PlatformException;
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
    if (unknown || sdkInt >= 33) const MeshPermission(Permission.nearbyWifiDevices, 'Urządzenia w pobliżu (Wi-Fi)'),
  ];
}

/// Uprawnienia wymagane na iPhonie. Zgodę na sieć lokalną (Nearby po Wi-Fi) system pyta sam.
const iosMeshPermissions = [MeshPermission(Permission.bluetooth, 'Bluetooth (wymiana danych z telefonami w pobliżu)')];

/// Na iPhonie lokalizacja służy tylko GPS: prosimy o nią razem z Bluetooth, ale odmowa nie wyłącza Nearby.
const iosOptionalPermissions = [Permission.locationWhenInUse];

/// Opcjonalne na Androidzie (sdkInt = 0: nieznana wersja): zgoda na powiadomienia (Android 13+), żeby
/// komunikaty sztabu i propozycje docierały, gdy aplikacja działa w tle. Odmowa nie blokuje mesh.
List<Permission> androidOptionalPermissions(int sdkInt) => [if (sdkInt == 0 || sdkInt >= 33) Permission.notification];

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

Future<List<Permission>> _getOptionalPermissions() async {
  if (isIosPlatform) return iosOptionalPermissions;
  final snap = await RadioChannel.instance.read();

  return androidOptionalPermissions(snap.sdkInt);
}

/// Sprawdza bez pytania.
Future<MeshPermissionResult> checkMeshPermissions() async => _evaluate(await _getRequiredPermissions());

/// Prosi o wszystkie potrzebne uprawnienia naraz (razem z opcjonalnymi). Do użycia przez całą aplikację.
/// Wynik dotyczy tylko wymaganych: odmowa opcjonalnych (powiadomienia, lokalizacja na iPhonie) nie blokuje.
Future<MeshPermissionResult> ensureMeshPermissions() async {
  final list = await _getRequiredPermissions();
  final optional = await _getOptionalPermissions();

  await [...list.map((p) => p.permission), ...optional].request();

  return _evaluate(list);
}

/// Prosi o zgodę na powiadomienia (Android 13+) tylko wtedy, gdy jeszcze nigdy o nią nie pytano — np. gdy
/// uprawnienia mesh nadano wcześniej i ekran uprawnień przepuścił bez dotknięcia. Po odmowie nie pyta
/// ponownie (`shouldShowRequestRationale` jest wtedy prawdą albo status to `permanentlyDenied`).
Future<void> ensureNotificationPermissionOnce() async {
  if (!isPhonePlatform || isIosPlatform) return;
  final optional = await _getOptionalPermissions();
  if (!optional.contains(Permission.notification)) return;
  try {
    final status = await Permission.notification.status;
    if (!status.isDenied || await Permission.notification.shouldShowRequestRationale) return;

    await Permission.notification.request();
  } on PlatformException {
    // inne okno zgody jest właśnie otwarte — zapytamy przy następnym starcie
  } on MissingPluginException {
    // brak wtyczki (testy): nie ma o co pytać
  }
}

Future<bool> meshPermissionsGranted() async => (await checkMeshPermissions()).granted;

/// Ustawienia aplikacji w systemie (gdy użytkownik odmówił).
Future<void> openMeshAppSettings() => openAppSettings();
