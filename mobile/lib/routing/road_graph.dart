// Graf drogowy na urządzeniu (docs/spec/06-trasy-i-mapy.md, sekcje 2 i 3).
// Zachowanie zgodne z `server/crates/routing/src/lib.rs` (sz-routing): ten sam format SZG1,
// ten sam wzór czasu odcinka, ta sama siatka ~200 m i te same reguły remisów.

import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;

import '../contracts/models.dart';

const int _headerLen = 28;
const int _nodeLen = 8;
const int _edgeLen = 12;
const double _mPerDeg = 111194.9;
const int _maxCells = 4000000;

/// Flaga odcinka: jednokierunkowy (a -> b).
const int flagOneway = 1;

/// Flaga odcinka: most (bit 4).
const int flagBridge = 1 << 4;

/// Wynik wyznaczania trasy.
class RouteResult {
  final int seconds;
  final int meters;

  /// Identyfikatory odcinków w kolejności jazdy.
  final List<int> edgeIds;

  /// Linia trasy (węzły geometrii).
  final List<GeoPoint> line;
  const RouteResult({required this.seconds, required this.meters, required this.edgeIds, required this.line});

  RouteVM toRouteVM() => RouteVM(line: line, seconds: seconds, meters: meters);
}

/// Błąd formatu pliku grafu.
class GraphFormatException implements Exception {
  final String message;
  const GraphFormatException(this.message);
  @override
  String toString() => 'GraphFormatException: $message';
}

/// Siatka przestrzenna (CSR): komórka -> lista identyfikatorów.
class _Grid {
  final int lat0, lon0, dlat, dlon, nx, ny;
  final double cellM;
  late final Int32List start;
  late final Int32List items;

  _Grid._(this.lat0, this.lon0, this.dlat, this.dlon, this.nx, this.ny, this.cellM);

  factory _Grid.forNodes(Int32List lat, Int32List lon) {
    var latMin = 1 << 40, latMax = -(1 << 40), lonMin = 1 << 40, lonMax = -(1 << 40);
    for (var i = 0; i < lat.length; i++) {
      latMin = math.min(latMin, lat[i]);
      latMax = math.max(latMax, lat[i]);
      lonMin = math.min(lonMin, lon[i]);
      lonMax = math.max(lonMax, lon[i]);
    }
    final midLat = ((latMin + latMax) / 2.0) / 1e6;
    final cosV = math.max(math.cos(midLat * math.pi / 180), 0.05);
    var dlat = 1800;
    var dlon = (1800.0 / cosV).round();
    while (true) {
      final nx = (lonMax - lonMin) ~/ dlon + 1;
      final ny = (latMax - latMin) ~/ dlat + 1;
      if (nx * ny <= _maxCells) {
        final cellM = math.min(dlat / 1e6 * _mPerDeg, dlon / 1e6 * _mPerDeg * cosV);
        return _Grid._(latMin, lonMin, dlat, dlon, nx, ny, cellM);
      }
      dlat *= 2;
      dlon *= 2;
    }
  }

  int cx(int lonE6) => ((lonE6 - lon0) ~/ dlon).clamp(0, nx - 1);
  int cy(int latE6) => ((latE6 - lat0) ~/ dlat).clamp(0, ny - 1);

  /// Wypełnia siatkę parami (komórka, id); id w kolejności rosnącej.
  void fill(List<(int cell, int id)> pairs) {
    final cells = nx * ny;
    final count = Int32List(cells + 1);
    for (final p in pairs) {
      count[p.$1 + 1]++;
    }
    for (var i = 0; i < cells; i++) {
      count[i + 1] += count[i];
    }
    final pos = Int32List.fromList(count);
    final it = Int32List(pairs.length);
    for (final p in pairs) {
      it[pos[p.$1]++] = p.$2;
    }
    start = count;
    items = it;
  }

  /// Przegląda pierścienie komórek aż najlepszy wynik jest pewny; remis: mniejszy id.
  int search(int latE6, int lonE6, double Function(int id) visit) {
    final x0 = cx(lonE6), y0 = cy(latE6);
    final maxR = math.max(nx, ny);
    var bestD = double.infinity;
    var bestId = -1;
    void scan(int x, int y) {
      if (x < 0 || y < 0 || x >= nx || y >= ny) return;
      final c = y * nx + x;
      for (var k = start[c]; k < start[c + 1]; k++) {
        final id = items[k];
        final d = visit(id);
        if (bestId < 0 || d < bestD || (d == bestD && id < bestId)) {
          bestD = d;
          bestId = id;
        }
      }
    }

    for (var r = 0; r <= maxR; r++) {
      if (r == 0) {
        scan(x0, y0);
      } else {
        for (var x = x0 - r; x <= x0 + r; x++) {
          scan(x, y0 - r);
          scan(x, y0 + r);
        }
        for (var y = y0 - r + 1; y <= y0 + r - 1; y++) {
          scan(x0 - r, y);
          scan(x0 + r, y);
        }
      }
      if (bestId >= 0) {
        final safe = r * cellM;
        if (bestD <= safe * safe) break;
      }
    }
    return bestId;
  }
}

/// Wczytany graf drogowy (format `SZG1`).
class RoadGraph {
  final int nodeCount;
  final int edgeCount;

  /// bbox w e6: min_lat, min_lon, max_lat, max_lon.
  final List<int> bboxE6;

  final Int32List _lat, _lon;
  final Uint32List _ea, _eb;
  final Uint16List _len;
  final Uint8List _speed, _flags;
  final Int32List _secs;
  final Int32List _adjStart, _adjTo, _adjEdge;
  final _Grid _nodeGrid, _edgeGrid;
  final int _maxSpeed;

  RoadGraph._(
    this.nodeCount,
    this.edgeCount,
    this.bboxE6,
    this._lat,
    this._lon,
    this._ea,
    this._eb,
    this._len,
    this._speed,
    this._flags,
    this._secs,
    this._adjStart,
    this._adjTo,
    this._adjEdge,
    this._nodeGrid,
    this._edgeGrid,
    this._maxSpeed,
  );

  /// Wczytuje plik `SZG1` (synchronicznie). Waliduje nagłówek, długość i indeksy węzłów.
  /// Błąd formatu: [GraphFormatException].
  factory RoadGraph.load(Uint8List bytes) {
    if (bytes.length < _headerLen) throw const GraphFormatException('plik grafu krótszy niż nagłówek');
    if (bytes[0] != 0x53 || bytes[1] != 0x5A || bytes[2] != 0x47 || bytes[3] != 0x31) {
      throw const GraphFormatException('zły nagłówek pliku grafu (oczekiwano SZG1)');
    }
    final bd = ByteData.sublistView(bytes);
    final n = bd.getUint32(4, Endian.little);
    final m = bd.getUint32(8, Endian.little);
    final bbox = [for (var i = 0; i < 4; i++) bd.getInt32(12 + 4 * i, Endian.little)];
    final expected = _headerLen + n * _nodeLen + m * _edgeLen;
    if (bytes.length != expected) {
      throw GraphFormatException('zła długość pliku grafu: ${bytes.length} B, oczekiwano $expected B');
    }
    if (n == 0) throw const GraphFormatException('graf bez węzłów');
    if (m == 0) throw const GraphFormatException('graf bez odcinków');
    final lat = Int32List(n), lon = Int32List(n);
    for (var i = 0; i < n; i++) {
      final at = _headerLen + i * _nodeLen;
      lat[i] = bd.getInt32(at, Endian.little);
      lon[i] = bd.getInt32(at + 4, Endian.little);
    }
    final base = _headerLen + n * _nodeLen;
    final ea = Uint32List(m), eb = Uint32List(m);
    final len = Uint16List(m);
    final speed = Uint8List(m), flags = Uint8List(m);
    final secs = Int32List(m);
    var maxSpeed = 80;
    for (var i = 0; i < m; i++) {
      final at = base + i * _edgeLen;
      ea[i] = bd.getUint32(at, Endian.little);
      eb[i] = bd.getUint32(at + 4, Endian.little);
      len[i] = bd.getUint16(at + 8, Endian.little);
      speed[i] = bytes[at + 10];
      flags[i] = bytes[at + 11];
      if (ea[i] >= n || eb[i] >= n) throw GraphFormatException('odcinek $i: węzeł poza zakresem');
      if (speed[i] == 0) throw GraphFormatException('odcinek $i: prędkość 0');
      // ceil(len_m * 36 / (speed_kmh * 10)) w arytmetyce całkowitej
      final num = len[i] * 36, den = speed[i] * 10;
      secs[i] = (num + den - 1) ~/ den;
      if (speed[i] > maxSpeed) maxSpeed = speed[i];
    }
    // lista sąsiedztwa (CSR)
    final deg = Int32List(n + 1);
    for (var i = 0; i < m; i++) {
      deg[ea[i] + 1]++;
      if (flags[i] & flagOneway == 0) deg[eb[i] + 1]++;
    }
    for (var i = 0; i < n; i++) {
      deg[i + 1] += deg[i];
    }
    final adjTo = Int32List(deg[n]), adjEdge = Int32List(deg[n]);
    final pos = Int32List.fromList(deg);
    for (var i = 0; i < m; i++) {
      var p = pos[ea[i]]++;
      adjTo[p] = eb[i];
      adjEdge[p] = i;
      if (flags[i] & flagOneway == 0) {
        p = pos[eb[i]]++;
        adjTo[p] = ea[i];
        adjEdge[p] = i;
      }
    }
    // siatki przestrzenne
    final ng = _Grid.forNodes(lat, lon);
    ng.fill([for (var i = 0; i < n; i++) (ng.cy(lat[i]) * ng.nx + ng.cx(lon[i]), i)]);
    final eg = _Grid.forNodes(lat, lon);
    final pairs = <(int, int)>[];
    for (var i = 0; i < m; i++) {
      final a = ea[i], b = eb[i];
      final xa = eg.cx(lon[a]), ya = eg.cy(lat[a]);
      final xb = eg.cx(lon[b]), yb = eg.cy(lat[b]);
      for (var y = math.min(ya, yb); y <= math.max(ya, yb); y++) {
        for (var x = math.min(xa, xb); x <= math.max(xa, xb); x++) {
          pairs.add((y * eg.nx + x, i));
        }
      }
    }
    eg.fill(pairs);
    return RoadGraph._(n, m, bbox, lat, lon, ea, eb, len, speed, flags, secs, deg, adjTo, adjEdge, ng, eg, maxSpeed);
  }

  /// Wczytuje graf w osobnym izolacie (nie blokuje interfejsu).
  static Future<RoadGraph> loadInIsolate(Uint8List bytes) => Isolate.run(() => RoadGraph.load(bytes));

  /// Wczytuje graf z zasobu aplikacji, parsowanie w izolacie.
  static Future<RoadGraph> loadAsset([String asset = 'assets/map/warszawa.szg']) async {
    final data = await rootBundle.load(asset);
    final bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    return loadInIsolate(bytes);
  }

  // ── Dostęp do danych ──

  /// bbox w stopniach.
  ({double minLat, double minLon, double maxLat, double maxLon}) get bbox =>
      (minLat: bboxE6[0] / 1e6, minLon: bboxE6[1] / 1e6, maxLat: bboxE6[2] / 1e6, maxLon: bboxE6[3] / 1e6);

  double nodeLat(int node) => _lat[node] / 1e6;
  double nodeLon(int node) => _lon[node] / 1e6;
  GeoPoint nodePos(int node) => GeoPoint(_lat[node] / 1e6, _lon[node] / 1e6);

  /// Węzły końcowe odcinka.
  int edgeA(int edgeId) => _ea[edgeId];
  int edgeB(int edgeId) => _eb[edgeId];

  /// Długość odcinka w metrach.
  int edgeLenM(int edgeId) => _len[edgeId];

  /// Prędkość odcinka w km/h.
  int edgeSpeedKmh(int edgeId) => _speed[edgeId];

  /// Czas przejazdu odcinka w sekundach.
  int edgeSeconds(int edgeId) => _secs[edgeId];

  /// Klasa drogi 0 (autostrada) … 6 (lokalna): bity 1-3 flag.
  int edgeClass(int edgeId) => (_flags[edgeId] >> 1) & 7;

  bool edgeIsOneway(int edgeId) => _flags[edgeId] & flagOneway != 0;

  /// Czy odcinek jest mostem (flaga bit 4).
  bool edgeIsBridge(int edgeId) => _flags[edgeId] & flagBridge != 0;

  /// Końce odcinka jako linia (2 punkty).
  List<GeoPoint> edgeLine(int edgeId) => [nodePos(_ea[edgeId]), nodePos(_eb[edgeId])];

  // ── Najbliższy węzeł i odcinek ──

  /// Indeks najbliższego węzła (remis: mniejszy indeks).
  int nearestNode(GeoPoint p) {
    final latE6 = (p.lat * 1e6).round(), lonE6 = (p.lon * 1e6).round();
    final cosV = math.cos(p.lat * math.pi / 180);
    return _nodeGrid.search(latE6, lonE6, (id) {
      final dy = (_lat[id] - latE6) / 1e6 * _mPerDeg;
      final dx = (_lon[id] - lonE6) / 1e6 * _mPerDeg * cosV;
      return dx * dx + dy * dy;
    });
  }

  /// Identyfikator najbliższego odcinka (odległość punktu od odcinka).
  int nearestEdge(GeoPoint p) {
    final latE6 = (p.lat * 1e6).round(), lonE6 = (p.lon * 1e6).round();
    final cosV = math.cos(p.lat * math.pi / 180);
    return _edgeGrid.search(latE6, lonE6, (id) {
      final a = _ea[id], b = _eb[id];
      final ax = (_lon[a] - lonE6) / 1e6 * _mPerDeg * cosV;
      final ay = (_lat[a] - latE6) / 1e6 * _mPerDeg;
      final bx = (_lon[b] - lonE6) / 1e6 * _mPerDeg * cosV;
      final by = (_lat[b] - latE6) / 1e6 * _mPerDeg;
      final vx = bx - ax, vy = by - ay;
      final l2 = vx * vx + vy * vy;
      final t = l2 == 0.0 ? 0.0 : (-(ax * vx + ay * vy) / l2).clamp(0.0, 1.0);
      final px = ax + t * vx, py = ay + t * vy;
      return px * px + py * py;
    });
  }

  // ── Trasa ──

  /// Najkrótsza czasowo trasa (A*; heurystyka: odległość / prędkość maks. grafu, min. 80 km/h)
  /// z pominięciem odcinków z [blocked] w obu kierunkach. Brak trasy (także zły indeks węzła)
  /// to `null`, nie wyjątek.
  RouteResult? route(int from, int to, {Set<int> blocked = const {}}) {
    if (from < 0 || to < 0 || from >= nodeCount || to >= nodeCount) return null;
    Uint8List? mask;
    if (blocked.isNotEmpty) {
      mask = Uint8List(edgeCount);
      for (final b in blocked) {
        if (b >= 0 && b < edgeCount) mask[b] = 1;
      }
    }
    final n = nodeCount;
    const inf = 0x7fffffff;
    final dist = Int32List(n)..fillRange(0, n, inf);
    final pred = Int32List(n)..fillRange(0, n, -1);
    // Heurystyka dopuszczalna: 0,95 · odległość / prędkość maks.
    final tLat = _lat[to], tLon = _lon[to];
    final cosV = math.cos(tLat / 1e6 * math.pi / 180);
    final secPerM = 0.95 * 3.6 / _maxSpeed;
    int h(int v) {
      final dy = (_lat[v] - tLat) / 1e6 * _mPerDeg;
      final dx = (_lon[v] - tLon) / 1e6 * _mPerDeg * cosV;
      return (math.sqrt(dx * dx + dy * dy) * secPerM).floor();
    }

    final heap = _MinHeap();
    dist[from] = 0;
    heap.push(h(from), from);
    var found = false;
    while (heap.isNotEmpty) {
      final u = heap.popNode();
      if (u == to) {
        found = true;
        break;
      }
      final du = dist[u];
      final end = _adjStart[u + 1];
      for (var k = _adjStart[u]; k < end; k++) {
        final eid = _adjEdge[k];
        if (mask != null && mask[eid] != 0) continue;
        final v = _adjTo[k];
        final nd = du + _secs[eid];
        if (nd < dist[v]) {
          dist[v] = nd;
          pred[v] = eid;
          heap.push(nd + h(v), v);
        }
      }
    }
    if (!found || dist[to] == inf) return null;
    final edges = <int>[];
    final path = <int>[to];
    var cur = to;
    while (cur != from) {
      final eid = pred[cur];
      cur = _eb[eid] == cur ? _ea[eid] : _eb[eid];
      edges.add(eid);
      path.add(cur);
    }
    final eIds = edges.reversed.toList(growable: false);
    var meters = 0;
    for (final e in eIds) {
      meters += _len[e];
    }
    return RouteResult(
      seconds: dist[to],
      meters: meters,
      edgeIds: eIds,
      line: [for (final v in path.reversed) nodePos(v)],
    );
  }

  /// Trasa między punktami: przyciąga oba do najbliższych węzłów.
  RouteResult? routeBetween(GeoPoint from, GeoPoint to, {Set<int> blocked = const {}}) =>
      route(nearestNode(from), nearestNode(to), blocked: blocked);
}

/// Kopiec minimalny par (klucz, węzeł) zakodowanych w jednym `int` (klucz << 32 | węzeł).
class _MinHeap {
  final List<int> _a = [];
  bool get isNotEmpty => _a.isNotEmpty;

  void push(int key, int node) {
    var i = _a.length;
    final v = (key << 32) | node;
    _a.add(v);
    while (i > 0) {
      final p = (i - 1) >> 1;
      if (_a[p] <= v) break;
      _a[i] = _a[p];
      i = p;
    }
    _a[i] = v;
  }

  int popNode() {
    final top = _a[0];
    final last = _a.removeLast();
    if (_a.isNotEmpty) {
      var i = 0;
      final n = _a.length;
      while (true) {
        var c = 2 * i + 1;
        if (c >= n) break;
        if (c + 1 < n && _a[c + 1] < _a[c]) c++;
        if (_a[c] >= last) break;
        _a[i] = _a[c];
        i = c;
      }
      _a[i] = last;
    }
    return top & 0xFFFFFFFF;
  }
}
