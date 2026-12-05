// Źródło pozycji (docs/spec/07 §4): GPS (geolocator, jeśli podano strumień) albo symulacja jazdy
// po trasie bieżącego celu ×20. Mieszkaniec nie używa GPS w tle: strumień GPS podłącza się tylko
// na żądanie ([useGps]).

import 'dart:async';
import 'dart:math' as math;

import '../contracts/models.dart';
import '../domain/ports.dart';

/// Punkt startowy symulacji, gdy telefon nie ma żadnej pozycji (Warszawa, Pałac Kultury).
const GeoPoint kDemoStart = GeoPoint(52.2318, 21.0060);

/// Prędkość jazdy w symulacji (m/s, ok. 30 km/h) i przyspieszenie z ekranu łączności.
const double kDriveSpeedMps = 30 / 3.6;
const int kDriveFactor = 20;

const double _mPerDegLat = 111320.0;

class PositionHub implements PositionSource {
  PositionHub({
    this.start = kDemoStart,
    this.speedMps = kDriveSpeedMps,
    this.factor = kDriveFactor,
    this.tick = const Duration(seconds: 1),
  });

  final GeoPoint start;
  final double speedMps;
  final int factor;
  final Duration tick;

  GeoPoint? _gps;
  GeoPoint? _sim;
  RouteVM? _route;
  bool _simulating = false;
  bool _disposed = false;
  Timer? _timer;
  StreamSubscription<RouteVM?>? _routeSub;
  StreamSubscription<GeoPoint>? _gpsSub;
  final StreamController<GeoPoint?> _changes = StreamController<GeoPoint?>.broadcast(sync: true);

  bool get simulating => _simulating;

  @override
  GeoPoint? get current => _simulating ? (_sim ?? _gps) : _gps;

  @override
  Stream<GeoPoint?> get changes => _changes.stream;

  /// Trasa bieżącego celu (z `LiveRepository.currentRoute`); symulacja jedzie po jej linii.
  void attachRoute(Stream<RouteVM?> routes) {
    _routeSub?.cancel();
    _routeSub = routes.listen((r) => _route = r);
  }

  /// Podłącza strumień pozycji z GPS (np. `Geolocator.getPositionStream`).
  void useGps(Stream<GeoPoint> positions) {
    _gpsSub?.cancel();
    _gpsSub = positions.listen(_onGps, onError: (Object _) {});
  }

  void _onGps(GeoPoint p) {
    _gps = p;
    if (!_simulating && !_disposed) _changes.add(p);
  }

  /// Włącza albo wyłącza symulację jazdy. Wyłączona: wraca ostatnia pozycja z GPS (albo brak).
  void setSimulation(bool on) {
    if (_disposed || on == _simulating) return;
    _simulating = on;
    _timer?.cancel();
    _timer = null;
    if (on) {
      _sim ??= _gps ?? start;
      _timer = Timer.periodic(tick, (_) => step(tick));
    }
    _changes.add(current);
  }

  /// Jeden krok symulacji: o `speed × factor × dt` wzdłuż trasy od bieżącej pozycji.
  void step(Duration dt) {
    if (!_simulating || _disposed) return;
    final here = _sim ?? start;
    final r = _route;
    if (r == null || r.line.length < 2) return;
    final meters = speedMps * factor * dt.inMicroseconds / 1e6;
    final next = advanceAlong(r.line, here, meters);
    if (next.lat == here.lat && next.lon == here.lon) return;
    _sim = next;
    _changes.add(next);
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _timer?.cancel();
    await _routeSub?.cancel();
    await _gpsSub?.cancel();
    await _changes.close();
  }
}

/// Punkt oddalony o [meters] wzdłuż łamanej [line] od rzutu punktu [from] na tę łamaną
/// (na końcu łamanej zatrzymuje się).
GeoPoint advanceAlong(List<GeoPoint> line, GeoPoint from, double meters) {
  if (line.length < 2) return from;
  final cosLat = math.cos(from.lat * math.pi / 180);
  final mPerDegLon = _mPerDegLat * cosLat;
  // Współrzędne lokalne w metrach względem [from].
  double x(GeoPoint p) => (p.lon - from.lon) * mPerDegLon;
  double y(GeoPoint p) => (p.lat - from.lat) * _mPerDegLat;

  // Najbliższy rzut na łamaną: segment i odległość wzdłuż segmentu.
  var bestSeg = 0;
  var bestT = 0.0;
  var bestD = double.infinity;
  for (var i = 0; i + 1 < line.length; i++) {
    final ax = x(line[i]), ay = y(line[i]);
    final bx = x(line[i + 1]), by = y(line[i + 1]);
    final dx = bx - ax, dy = by - ay;
    final len2 = dx * dx + dy * dy;
    final t = len2 == 0 ? 0.0 : ((-ax * dx - ay * dy) / len2).clamp(0.0, 1.0);
    final px = ax + t * dx, py = ay + t * dy;
    final d = px * px + py * py;
    if (d < bestD) {
      bestD = d;
      bestSeg = i;
      bestT = t;
    }
  }

  var seg = bestSeg;
  var t = bestT;
  var left = meters;
  while (true) {
    final a = line[seg], b = line[seg + 1];
    final segLen = math.sqrt(math.pow(x(b) - x(a), 2) + math.pow(y(b) - y(a), 2));
    final rest = segLen * (1 - t);
    if (segLen > 0 && left <= rest) {
      final tt = t + left / segLen;
      return GeoPoint(a.lat + (b.lat - a.lat) * tt, a.lon + (b.lon - a.lon) * tt);
    }
    left -= rest;
    seg++;
    t = 0;
    if (seg + 1 >= line.length) return line.last;
  }
}
