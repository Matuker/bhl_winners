// Cienki most do MainActivity.kt i ios/Runner/RadioBridge.swift (kanał pl.sztafeta/radio): tryb
// samolotowy, Bluetooth, usługi lokalizacji, wersja Androida. iOS zgłasza tylko Bluetooth (samolotu
// nie da się odczytać, lokalizacja nie jest potrzebna do Nearby). Poza telefonami: wartości domyślne.

import 'dart:async';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart';

import '../../app/platform.dart';

/// Surowy odczyt stanu systemu z telefonu.
class RadioSnapshot {
  final bool airplaneMode;
  final bool bluetoothOn;
  final bool locationOn;
  final int sdkInt;
  const RadioSnapshot({
    required this.airplaneMode,
    required this.bluetoothOn,
    required this.locationOn,
    required this.sdkInt,
  });

  static const unknown = RadioSnapshot(
    airplaneMode: false,
    bluetoothOn: true,
    locationOn: true,
    sdkInt: 0,
  );
}

class RadioChannel {
  RadioChannel._();
  static final RadioChannel instance = RadioChannel._();

  static const MethodChannel _channel = MethodChannel('pl.sztafeta/radio');
  final StreamController<void> _changes = StreamController<void>.broadcast();
  bool _handlerSet = false;

  /// Tylko dla testów: wymusza obsługę kanału poza telefonem.
  @visibleForTesting
  bool? supportedOverride;

  bool get supported => supportedOverride ?? isPhonePlatform;

  /// Sygnał z systemu: coś się zmieniło (samolot, Bluetooth, lokalizacja).
  Stream<void> get changes {
    if (supported && !_handlerSet) {
      _handlerSet = true;
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'changed') _changes.add(null);
      });
    }
    return _changes.stream;
  }

  Future<RadioSnapshot> read() async {
    if (!supported) return RadioSnapshot.unknown;
    try {
      final m = await _channel.invokeMapMethod<String, dynamic>('getState');
      if (m == null) return RadioSnapshot.unknown;
      return RadioSnapshot(
        airplaneMode: m['airplane'] == true,
        bluetoothOn: m['bluetooth'] == true,
        locationOn: m['location'] == true,
        sdkInt: (m['sdkInt'] as num?)?.toInt() ?? 0,
      );
    } on PlatformException {
      return RadioSnapshot.unknown;
    } on MissingPluginException {
      return RadioSnapshot.unknown;
    }
  }

  /// kind: 'bluetooth' | 'location' | 'airplane' | 'app'.
  Future<void> openSettings(String kind) async {
    if (!supported) return;
    try {
      await _channel.invokeMethod<void>('openSettings', {'kind': kind});
    } on PlatformException {
      // brak ekranu ustawień na tym urządzeniu — nic więcej nie da się zrobić
    }
  }
}
