// Monitor stanu radia: odświeża po zmianie z systemu, po powrocie aplikacji na pierwszy plan
// i co kilka sekund. Emituje tylko zmiany.

import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../contracts/peer_link.dart';
import '../../features/permissions/mesh_permissions.dart';
import 'radio_channel.dart';

bool sameRadioState(RadioState a, RadioState b) =>
    a.airplaneMode == b.airplaneMode &&
    a.bluetoothOn == b.bluetoothOn &&
    a.locationOn == b.locationOn &&
    a.permissionsGranted == b.permissionsGranted;

class RadioMonitor with WidgetsBindingObserver {
  RadioMonitor({this.interval = const Duration(seconds: 4)});

  final Duration interval;
  final StreamController<RadioState> _controller = StreamController<RadioState>.broadcast();
  StreamSubscription<void>? _sub;
  Timer? _timer;
  RadioState? _last;
  bool _running = false;
  bool _refreshing = false;

  /// Zmiany stanu (bez powtórzeń).
  Stream<RadioState> get states => _controller.stream;

  /// Ostatni znany stan (null przed pierwszym odczytem).
  RadioState? get last => _last;

  Future<void> start() async {
    if (_running) return;
    _running = true;
    WidgetsBinding.instance.addObserver(this);
    _sub = RadioChannel.instance.changes.listen((_) => refresh());
    _timer = Timer.periodic(interval, (_) => refresh());
    await refresh();
  }

  Future<void> stop() async {
    if (!_running) return;
    _running = false;
    WidgetsBinding.instance.removeObserver(this);
    await _sub?.cancel();
    _sub = null;
    _timer?.cancel();
    _timer = null;
  }

  Future<void> dispose() async {
    await stop();
    await _controller.close();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) refresh();
  }

  /// Odczytuje stan teraz; zwraca go i emituje, jeśli się zmienił.
  Future<RadioState> refresh() async {
    if (_refreshing && _last != null) return _last!;
    _refreshing = true;
    try {
      final snap = await RadioChannel.instance.read();
      final perms = await checkMeshPermissions();
      final s = RadioState(
        airplaneMode: snap.airplaneMode,
        bluetoothOn: snap.bluetoothOn,
        locationOn: snap.locationOn,
        permissionsGranted: perms.granted,
      );
      final prev = _last;
      _last = s;
      if ((prev == null || !sameRadioState(prev, s)) && !_controller.isClosed) {
        _controller.add(s);
      }
      return s;
    } finally {
      _refreshing = false;
    }
  }
}
