// M6 z perspektywy specyfikacji (06 §2, §3; 10-testy „R5 / M6 — routing”): routing na prawdziwym
// grafie Warszawy sprawdzany niezależnie od implementacji (wzorcowy Dijkstra w teście).

import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:sztafeta/contracts/models.dart';
import 'package:sztafeta/routing/routing.dart';

/// Wzorcowy Dijkstra (czasy z odcinków grafu), niezależny od A* w aplikacji.
int? _dijkstra(RoadGraph g, int from, int to, Set<int> blocked, List<List<(int, int, int)>> adj) {
  if (from == to) return 0;
  final dist = List<int>.filled(g.nodeCount, 1 << 30);
  dist[from] = 0;
  final open = <(int, int)>{(0, from)};
  // prosty kopiec przez posortowany zbiór: wystarczy na kilkanaście zapytań
  final heap = <(int, int)>[(0, from)];
  void push(int d, int v) {
    heap.add((d, v));
    var i = heap.length - 1;
    while (i > 0) {
      final p = (i - 1) ~/ 2;
      if (heap[p].$1 <= heap[i].$1) break;
      final t = heap[p];
      heap[p] = heap[i];
      heap[i] = t;
      i = p;
    }
  }

  (int, int) pop() {
    final top = heap.first;
    final last = heap.removeLast();
    if (heap.isNotEmpty) {
      heap[0] = last;
      var i = 0;
      while (true) {
        final l = 2 * i + 1, r = l + 1;
        var m = i;
        if (l < heap.length && heap[l].$1 < heap[m].$1) m = l;
        if (r < heap.length && heap[r].$1 < heap[m].$1) m = r;
        if (m == i) break;
        final t = heap[m];
        heap[m] = heap[i];
        heap[i] = t;
        i = m;
      }
    }
    return top;
  }

  open.clear();
  heap
    ..clear()
    ..add((0, from));
  while (heap.isNotEmpty) {
    final (d, u) = pop();
    if (d > dist[u]) continue;
    if (u == to) return d;
    for (final (v, e, s) in adj[u]) {
      if (blocked.contains(e)) continue;
      if (d + s < dist[v]) {
        dist[v] = d + s;
        push(dist[v], v);
      }
    }
  }
  return null;
}

List<List<(int, int, int)>> _adjacency(RoadGraph g) {
  final adj = List.generate(g.nodeCount, (_) => <(int, int, int)>[]);
  for (var e = 0; e < g.edgeCount; e++) {
    final s = (g.edgeLenM(e) * 36 + g.edgeSpeedKmh(e) * 10 - 1) ~/ (g.edgeSpeedKmh(e) * 10);
    adj[g.edgeA(e)].add((g.edgeB(e), e, s));
    if (!g.edgeIsOneway(e)) adj[g.edgeB(e)].add((g.edgeA(e), e, s));
  }
  return adj;
}

double _distToSegmentM(RoadGraph g, GeoPoint p, int e) {
  final a = g.nodePos(g.edgeA(e)), b = g.nodePos(g.edgeB(e));
  final cosV = math.cos(p.lat * math.pi / 180);
  const m = 111320.0;
  final ax = (a.lon - p.lon) * m * cosV, ay = (a.lat - p.lat) * m;
  final bx = (b.lon - p.lon) * m * cosV, by = (b.lat - p.lat) * m;
  final vx = bx - ax, vy = by - ay;
  final l2 = vx * vx + vy * vy;
  final t = l2 == 0 ? 0.0 : (-(ax * vx + ay * vy) / l2).clamp(0.0, 1.0);
  final px = ax + t * vx, py = ay + t * vy;
  return math.sqrt(px * px + py * py);
}

void main() {
  late RoadGraph g;
  late List<List<(int, int, int)>> adj;
  late math.Random rnd;

  setUpAll(() async {
    g = RoadGraph.load(await File('assets/map/warszawa.szg').readAsBytes());
    adj = _adjacency(g);
  });

  setUp(() => rnd = math.Random(20261205));

  GeoPoint randomPoint() {
    final bb = g.bbox;
    return GeoPoint(bb.minLat + rnd.nextDouble() * (bb.maxLat - bb.minLat),
        bb.minLon + rnd.nextDouble() * (bb.maxLon - bb.minLon));
  }

  group('plik grafu (06 §2)', () {
    test('zasób w aplikacji to ten sam plik co data/graph/warszawa.szg', () async {
      final a = await File('assets/map/warszawa.szg').readAsBytes();
      final b = await File('../data/graph/warszawa.szg').readAsBytes();
      expect(a.length, b.length);
      expect(a, b);
    });

    test('rozmiar rzędu 1 MB, 30-50 tys. węzłów, bbox z nagłówka zgodny z budową', () {
      expect(g.nodeCount, inInclusiveRange(30000, 50000));
      final bb = g.bbox;
      // Budowa: --bbox 52.185,20.94,52.275,21.09 (węzły dróg przecinających granicę mogą wystawać poza nagłówek).
      expect(bb.minLat, greaterThanOrEqualTo(52.185 - 0.005));
      expect(bb.maxLat, lessThanOrEqualTo(52.275 + 0.005));
      expect(bb.minLon, greaterThanOrEqualTo(20.94 - 0.005));
      expect(bb.maxLon, lessThanOrEqualTo(21.09 + 0.005));
    });

    test('czas odcinka to ceil(len_m·36/(speed·10)) dla KAŻDEGO odcinka; klasy 0-6', () {
      for (var e = 0; e < g.edgeCount; e++) {
        final len = g.edgeLenM(e), v = g.edgeSpeedKmh(e);
        expect(g.edgeSeconds(e), (len * 36 + v * 10 - 1) ~/ (v * 10), reason: 'odcinek $e');
        expect(g.edgeClass(e), inInclusiveRange(0, 6));
      }
    });

    test('graf jest spójny: losowe pary węzłów mają trasę (największa spójna składowa)', () {
      // Jednokierunkowe odcinki mogą dawać asymetrię, więc sprawdzamy, że zdecydowana większość par jest osiągalna.
      var ok = 0;
      for (var i = 0; i < 60; i++) {
        final r = g.routeBetween(randomPoint(), randomPoint());
        if (r != null) ok++;
      }
      expect(ok, greaterThanOrEqualTo(57));
    });
  });

  group('optymalność A* względem wzorcowego Dijkstry (06 §3)', () {
    test('60 losowych par bez blokad: te same sekundy', () {
      for (var i = 0; i < 60; i++) {
        final f = g.nearestNode(randomPoint()), t = g.nearestNode(randomPoint());
        final r = g.route(f, t);
        expect(r?.seconds, _dijkstra(g, f, t, const {}, adj), reason: 'para $i: $f -> $t');
      }
    });

    test('40 losowych par z 1-3 blokadami na trasie: te same sekundy, trasa omija blokady', () {
      for (var i = 0; i < 40; i++) {
        final f = g.nearestNode(randomPoint()), t = g.nearestNode(randomPoint());
        final base = g.route(f, t);
        if (base == null || base.edgeIds.length < 6) continue;
        final blocked = <int>{
          for (var k = 0; k < 1 + rnd.nextInt(3); k++) base.edgeIds[rnd.nextInt(base.edgeIds.length)],
        };
        final r = g.route(f, t, blocked: blocked);
        expect(r?.seconds, _dijkstra(g, f, t, blocked, adj), reason: 'para $i blokady $blocked');
        if (r != null) {
          expect(r.edgeIds.toSet().intersection(blocked), isEmpty);
          expect(r.seconds, greaterThanOrEqualTo(base.seconds));
        }
      }
    });
  });

  group('spójność wyniku trasy', () {
    test('suma sekund i metrów odcinków = wynik; linia = węzły kolejnych odcinków; jednokierunkowość', () {
      for (var i = 0; i < 40; i++) {
        final f = g.nearestNode(randomPoint()), t = g.nearestNode(randomPoint());
        final r = g.route(f, t);
        if (r == null) continue;
        var secs = 0, meters = 0;
        var cur = f;
        expect(r.line.length, r.edgeIds.length + 1);
        for (var k = 0; k < r.edgeIds.length; k++) {
          final e = r.edgeIds[k];
          secs += g.edgeSeconds(e);
          meters += g.edgeLenM(e);
          final a = g.edgeA(e), b = g.edgeB(e);
          if (g.edgeIsOneway(e)) {
            expect(cur, a, reason: 'jednokierunkowy odcinek $e przejechany pod prąd');
            cur = b;
          } else {
            expect(cur == a || cur == b, isTrue, reason: 'trasa nieciągła na odcinku $e');
            cur = cur == a ? b : a;
          }
          final p = g.nodePos(cur);
          expect(r.line[k + 1].lat, p.lat);
          expect(r.line[k + 1].lon, p.lon);
        }
        expect(cur, t);
        expect(r.seconds, secs);
        expect(r.meters, meters);
      }
    });

    test('trasa z węzła do siebie jest pusta i trwa 0 s', () {
      final n = g.nearestNode(randomPoint());
      final r = g.route(n, n);
      expect(r, isNotNull);
      expect(r!.seconds, 0);
      expect(r.edgeIds, isEmpty);
    });

    test('blokada dotyczy obu kierunków: trasa tam i z powrotem omija ten sam odcinek', () {
      final a = g.nearestNode(const GeoPoint(52.2318, 21.0060)), b = g.nearestNode(const GeoPoint(52.2520, 21.0550));
      final there = g.route(a, b)!;
      final e = there.edgeIds[there.edgeIds.length ~/ 2];
      final back = g.route(b, a)!;
      final blocked = g.route(a, b, blocked: {e})!;
      final blockedBack = g.route(b, a, blocked: {e})!;
      expect(blocked.edgeIds, isNot(contains(e)));
      expect(blockedBack.edgeIds, isNot(contains(e)));
      expect(blockedBack.seconds, greaterThanOrEqualTo(back.seconds));
    });
  });

  group('brak trasy to wynik, nie wyjątek (06 §3, 10-testy)', () {
    const praga = GeoPoint(52.2487, 21.0540), wola = GeoPoint(52.2300, 20.9840);

    test('zablokowanie wszystkich odcinków oznaczonych jako most: brak trasy przez Wisłę, bez wyjątku', () {
      final bridges = {for (var e = 0; e < g.edgeCount; e++) if (g.edgeIsBridge(e)) e};
      expect(bridges, isNotEmpty);
      expect(g.routeBetween(praga, wola), isNotNull, reason: 'bez blokad trasa istnieje');
      expect(g.routeBetween(praga, wola, blocked: bridges), isNull);
    });

    test('blokada niepowiązana z trasą przez Wisłę (po tej samej stronie) nie psuje tras tam, gdzie mosty nie są potrzebne', () {
      final bridges = {for (var e = 0; e < g.edgeCount; e++) if (g.edgeIsBridge(e)) e};
      const a = GeoPoint(52.2318, 21.0060), b = GeoPoint(52.2200, 21.0100); // oba po lewym brzegu
      expect(g.routeBetween(a, b, blocked: bridges), isNotNull);
    });

    test('wszystkie odcinki zablokowane i nieistniejące identyfikatory w zbiorze blokad: null / ignorowane', () {
      final all = {for (var e = 0; e < g.edgeCount; e++) e};
      expect(g.routeBetween(praga, wola, blocked: all), isNull);
      final r = g.routeBetween(praga, wola, blocked: {-1, g.edgeCount, g.edgeCount + 1000});
      expect(r?.seconds, g.routeBetween(praga, wola)?.seconds);
    });

    test('nieistniejące indeksy węzłów: null', () {
      expect(g.route(-1, 0), isNull);
      expect(g.route(0, g.nodeCount), isNull);
    });
  });

  group('najbliższy węzeł i odcinek (06 §3: siatka ok. 200 m)', () {
    test('punkt na środku odcinka zwraca ten odcinek (300 losowych odcinków)', () {
      for (var i = 0; i < 300; i++) {
        final e = rnd.nextInt(g.edgeCount);
        final l = g.edgeLine(e);
        final mid = GeoPoint((l[0].lat + l[1].lat) / 2, (l[0].lon + l[1].lon) / 2);
        final got = g.nearestEdge(mid);
        if (got != e) {
          // dopuszczalne tylko przy odcinkach nakładających się (równoległa geometria w tym samym miejscu)
          expect(_distToSegmentM(g, mid, got), lessThan(0.5), reason: 'odcinek $e: zwrócono $got');
        }
      }
    });

    test('nearestEdge zgodny z liniowym wyszukiwaniem (odległość) dla 200 losowych punktów', () {
      for (var i = 0; i < 200; i++) {
        final p = randomPoint();
        final got = g.nearestEdge(p);
        var best = double.infinity;
        for (var e = 0; e < g.edgeCount; e++) {
          best = math.min(best, _distToSegmentM(g, p, e));
        }
        expect(_distToSegmentM(g, p, got), lessThanOrEqualTo(best + 1.0), reason: 'punkt $i');
      }
    });

    test('nearestNode zgodny z liniowym wyszukiwaniem także dla punktów poza bbox grafu', () {
      final bb = g.bbox;
      final pts = <GeoPoint>[
        for (var i = 0; i < 100; i++) randomPoint(),
        GeoPoint(bb.maxLat + 0.02, bb.maxLon + 0.02), // za rogiem
        GeoPoint(bb.minLat - 0.03, bb.minLon + 0.05),
        GeoPoint(52.2297, 21.0122 + 0.5), // 35 km na wschód
      ];
      for (final p in pts) {
        final got = g.nearestNode(p);
        final cosV = math.cos(p.lat * math.pi / 180);
        double d(int n) {
          final dy = (g.nodeLat(n) - p.lat) * 111320.0, dx = (g.nodeLon(n) - p.lon) * 111320.0 * cosV;
          return math.sqrt(dx * dx + dy * dy);
        }

        var best = double.infinity;
        for (var n = 0; n < g.nodeCount; n++) {
          best = math.min(best, d(n));
        }
        expect(d(got), lessThanOrEqualTo(best + 1.0), reason: 'punkt ${p.lat},${p.lon}');
      }
    });

    test('wyszukiwanie przez siatkę, nie liniowo: 3000 zapytań każdego rodzaju w < 1,5 s', () {
      final pts = [for (var i = 0; i < 3000; i++) randomPoint()];
      final sw = Stopwatch()..start();
      for (final p in pts) {
        g.nearestNode(p);
        g.nearestEdge(p);
      }
      sw.stop();
      // ignore: avoid_print
      print('M6: 3000 x (nearestNode + nearestEdge): ${sw.elapsedMilliseconds} ms');
      expect(sw.elapsedMilliseconds, lessThan(1500));
    });
  });

  group('wydajność trasy', () {
    test('trasa przez całe miasto z kilkoma blokadami w czasie poniżej 500 ms', () {
      final a = g.nearestNode(const GeoPoint(52.19, 20.95)), b = g.nearestNode(const GeoPoint(52.27, 21.08));
      final base = g.route(a, b)!;
      final blocked = {for (var k = 1; k <= 4; k++) base.edgeIds[base.edgeIds.length * k ~/ 5]};
      final sw = Stopwatch()..start();
      final r = g.route(a, b, blocked: blocked);
      sw.stop();
      // ignore: avoid_print
      print('M6: trasa NW-SE z blokadami: ${sw.elapsedMilliseconds} ms, ${r?.seconds} s');
      expect(sw.elapsedMilliseconds, lessThan(500));
    });
  });
}
