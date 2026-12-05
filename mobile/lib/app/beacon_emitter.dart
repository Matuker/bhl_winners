// Sygnał pozycji kierowcy (`PositionBeacon`, klasa 5): pozycja z GPS albo symulacji trafia do dziennika
// jako zdarzenie podpisane kluczem urządzenia, żeby sztab widział pojazd. Częstość zależy od trybu
// energii (docs/spec/07 §4); tylko rola kierowcy (inni autorzy byliby odrzuceni).

import 'dart:async';

import '../contracts/models.dart';
import '../domain/convert.dart' show toE5;
import '../domain/domain.dart';
import '../domain/views.dart' show distanceM;
import '../gen/sztafeta.pb.dart' as pb;
import 'device_identity.dart';

class BeaconEmitter {
  BeaconEmitter({
    required this.node,
    required this.keys,
    required this.identity,
    required this.position,
    required this.mode,
    int Function()? nowMs,
    this.minMoveM,
  }) : _nowMs = nowMs ?? (() => DateTime.now().millisecondsSinceEpoch) {
    _sub = position.changes.listen((p) {
      if (p != null) unawaited(_maybeEmit(p));
    });
  }

  final ObservableNode node;
  final DeviceKeySource keys;
  final DeviceIdentityService identity;
  final PositionSource position;
  final SyncMode Function() mode;
  /// Próg ruchu w metrach; `null` = wg trybu: 25 m (demo, normalny), 100 m (oszczędny), spec 07 §4.
  final double? minMoveM;
  final int Function() _nowMs;

  StreamSubscription<GeoPoint?>? _sub;
  GeoPoint? _last;
  int _lastMs = 0;
  bool _busy = false;

  static Duration _every(SyncMode m) => switch (m) {
        SyncMode.demo => const Duration(seconds: 5),
        SyncMode.normal => const Duration(seconds: 30),
        SyncMode.saver => const Duration(minutes: 2),
      };

  static double _minMove(SyncMode m) => m == SyncMode.saver ? 100 : 25;

  Future<void> _maybeEmit(GeoPoint p) async {
    final id = identity.current;
    if (_busy || id.role != Role.driver || id.subjectId <= 0) return;
    final now = _nowMs();
    if (now - _lastMs < _every(mode()).inMilliseconds) return;
    final last = _last;
    if (last != null && distanceM(last, p) < (minMoveM ?? _minMove(mode()))) return;
    _busy = true;
    try {
      await node.emit(
        keys.keypair,
        (b) => b.beacon = pb.PositionBeacon(vehicleId: id.subjectId, latE5: toE5(p.lat), lonE5: toE5(p.lon)),
        now,
      );
      _last = p;
      _lastMs = now;
    } catch (_) {
      // brak ważnego nadania albo klucz właśnie się zmienił: spróbujemy przy następnej pozycji
    } finally {
      _busy = false;
    }
  }

  Future<void> dispose() async => _sub?.cancel();
}
