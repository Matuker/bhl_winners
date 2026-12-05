// Praca w tle (Android): usługa pierwszoplanowa utrzymuje proces przy zgaszonym ekranie,
// a regulator baterii przełącza tryb synchronizacji na oszczędny przy niskim poziomie.
// Poza Androidem (Windows, testy na hoście) wszystko jest bezczynne i nie rzuca wyjątków.

import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../contracts/models.dart';

const MethodChannel _channel = MethodChannel('pl.sztafeta/radio');

bool get _android {
  try {
    return Platform.isAndroid;
  } catch (_) {
    return false;
  }
}

/// Start/stop natywnej usługi pierwszoplanowej (`RelayService.kt`).
class BackgroundRelay {
  const BackgroundRelay._();

  static Future<bool> start() async {
    if (!_android) return false;
    try {
      return await _channel.invokeMethod<bool>('startRelay') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> stop() async {
    if (!_android) return;
    try {
      await _channel.invokeMethod<void>('stopRelay');
    } catch (_) {}
  }

  static Future<bool> isRunning() async {
    if (!_android) return false;
    try {
      return await _channel.invokeMethod<bool>('isRelayRunning') ?? false;
    } catch (_) {
      return false;
    }
  }
}

/// Czy usługa pracy w tle działa (linia stanu na ekranie Łączność).
final relayRunningProvider = FutureProvider.autoDispose<bool>((ref) => BackgroundRelay.isRunning());

/// Odczyt baterii: procent (−1 = nieznany) i ładowanie; `null` = brak odczytu.
typedef BatteryReader = Future<({int percent, bool charging})?> Function();

Future<({int percent, bool charging})?> _readBattery() async {
  if (!_android) return null;
  try {
    final m = await _channel.invokeMapMethod<String, dynamic>('getBattery');
    if (m == null) return null;
    return (percent: (m['percent'] as num?)?.toInt() ?? -1, charging: m['charging'] == true);
  } catch (_) {
    return null;
  }
}

/// Automatyczny tryb oszczędny: < 20 % bez ładowania → `saver`; powrót przy ≥ 25 % albo ładowaniu.
/// Działa tylko z trybu `normal`; `demo` nigdy nie jest zmieniany, a ręczna zmiana trybu
/// w trakcie oszczędzania ma pierwszeństwo (do powrotu baterii).
class BatteryGovernor {
  BatteryGovernor({
    required this.getMode,
    required this.setMode,
    BatteryReader? read,
    this.every = const Duration(minutes: 1),
  }) : _read = read ?? _readBattery;

  final SyncMode Function() getMode;
  final Future<void> Function(SyncMode) setMode;
  final BatteryReader _read;
  final Duration every;

  Timer? _timer;
  bool _auto = false; // my przełączyliśmy na saver
  bool _manual = false; // użytkownik zmienił tryb w trakcie oszczędzania

  void start() {
    _timer ??= Timer.periodic(every, (_) => check());
    unawaited(check());
  }

  Future<void> check() async {
    final b = await _read();
    if (b == null || b.percent < 0) return;
    final mode = getMode();
    final recovered = b.charging || b.percent >= 25;
    if (_auto) {
      if (mode != SyncMode.saver) {
        // Ręczny wybór (np. z powrotem normal) wygrywa; nie ruszamy już trybu.
        _auto = false;
        _manual = true;
      } else if (recovered) {
        _auto = false;
        await setMode(SyncMode.normal);
      }
      return;
    }
    if (recovered) {
      _manual = false;
    } else if (b.percent < 20 && !_manual && mode == SyncMode.normal) {
      _auto = true;
      await setMode(SyncMode.saver);
    }
  }

  void dispose() {
    _timer?.cancel();
    _timer = null;
  }
}
