import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sztafeta/contracts/models.dart';
import 'package:sztafeta/routing/routing.dart';

/// Buduje bajty SZG1 z węzłów (lat_e6, lon_e6) i odcinków (a, b, len_m, speed, flags).
Uint8List szg(List<(int, int)> nodes, List<(int, int, int, int, int)> edges) {
  final b = BytesBuilder();
  void u32(int v) => b.add((ByteData(4)..setUint32(0, v, Endian.little)).buffer.asUint8List());
  void i32(int v) => b.add((ByteData(4)..setInt32(0, v, Endian.little)).buffer.asUint8List());
  b.add('SZG1'.codeUnits);
  u32(nodes.length);
  u32(edges.length);
  final lats = nodes.map((n) => n.$1), lons = nodes.map((n) => n.$2);
  i32(lats.reduce((a, c) => a < c ? a : c));
  i32(lons.reduce((a, c) => a < c ? a : c));
  i32(lats.reduce((a, c) => a > c ? a : c));
  i32(lons.reduce((a, c) => a > c ? a : c));
  for (final n in nodes) {
    i32(n.$1);
    i32(n.$2);
  }
  for (final e in edges) {
    u32(e.$1);
    u32(e.$2);
    b.add([e.$3 & 0xff, e.$3 >> 8, e.$4, e.$5]);
  }
  return b.toBytes();
}

void main() {
  group('mały graf ręczny', () {
    // Kwadrat 0-1-2-3 (ok. 100 m bok) + długi objazd przez węzeł 4 + węzeł 5 odcięty.
    //   3 --- 2
    //   |     |
    //   0 --- 1       4 nad 0-1 (objazd 0-4-1)
    const base = 52000000, lon0 = 21000000;
    final nodes = [
      (base, lon0), // 0
      (base, lon0 + 1500), // 1
      (base + 900, lon0 + 1500), // 2
      (base + 900, lon0), // 3
      (base - 2000, lon0 + 750), // 4
      (base + 50000, lon0 + 50000), // 5 (bez odcinków)
    ];
    final edges = [
      (0, 1, 100, 36, 0), // 0: 10 s
      (1, 2, 100, 36, 0), // 1: 10 s
      (2, 3, 100, 36, 0), // 2: 10 s
      (3, 0, 100, 36, 0), // 3: 10 s
      (0, 4, 300, 36, 0), // 4: 30 s
      (4, 1, 300, 36, 0), // 5: 30 s
      (3, 2, 50, 36, 1), // 6: jednokierunkowa 3->2 (równoległa do 2)
    ];
    late RoadGraph g;
    setUp(() => g = RoadGraph.load(szg(nodes, edges)));

    test('czas odcinka to ceil(len*36/(v*10)) w arytmetyce całkowitej', () {
      final g2 = RoadGraph.load(szg([(base, lon0), (base, lon0 + 100)], [(0, 1, 101, 50, 0)]));
      expect(g2.edgeSeconds(0), (101 * 36 / 500).ceil()); // 8
      expect(g2.edgeSeconds(0), 8);
    });

    test('najkrótsza trasa i długość w metrach', () {
      final r = g.route(0, 1)!;
      expect(r.seconds, 10);
      expect(r.meters, 100);
      expect(r.edgeIds, [0]);
      expect(r.line.length, 2);
    });

    test('blokada odcinka daje objazd, w obu kierunkach', () {
      expect(
        g.route(0, 1, blocked: {0})!.seconds,
        25,
      ); // 0-3 (10), 3->2 jednokierunkowo (5), 2-1 (10); przez 4 byłoby 60
      expect(g.route(1, 0, blocked: {0})!.seconds, 30);
      final obj = g.route(0, 1, blocked: {0})!;
      expect(obj.edgeIds, isNot(contains(0)));
    });

    test('jednokierunkowość', () {
      // 3->2 po odcinku 6 (50 m = 5 s) wolno, 2->3 tylko odcinkiem 2 (10 s)
      expect(g.route(3, 2)!.seconds, 5);
      expect(g.route(2, 3)!.seconds, 10);
      expect(g.route(2, 3)!.edgeIds, [2]);
    });

    test('brak trasy to null, nie wyjątek', () {
      expect(g.route(0, 5), isNull);
      expect(g.route(0, 99), isNull);
      expect(g.route(-1, 0), isNull);
      // odcięcie wszystkich wyjść z węzła 0
      expect(g.route(0, 2, blocked: {0, 3, 4}), isNull);
    });

    test('trasa z węzła do siebie', () {
      final r = g.route(2, 2)!;
      expect(r.seconds, 0);
      expect(r.edgeIds, isEmpty);
    });

    test('nearestNode i nearestEdge', () {
      expect(g.nearestNode(const GeoPoint(52.0000005, 21.0014)), 1);
      // punkt tuż nad środkiem odcinka 0 (a nie nad węzłem 4)
      expect(g.nearestEdge(const GeoPoint(52.00001, 21.00075)), 0);
      expect(g.nearestEdge(const GeoPoint(52.00045, 21.0015)), 1);
    });

    test('routeBetween przyciąga punkty do węzłów', () {
      final r = g.routeBetween(const GeoPoint(52.0, 21.0), const GeoPoint(52.0, 21.0015))!;
      expect(r.seconds, 10);
    });

    test('edgeLine, edgeIsBridge, edgeClass', () {
      final g2 = RoadGraph.load(szg([(base, lon0), (base, lon0 + 100)], [(0, 1, 10, 50, 1 << 4 | 2 << 1)]));
      expect(g2.edgeIsBridge(0), isTrue);
      expect(g2.edgeClass(0), 2);
      expect(g.edgeIsBridge(0), isFalse);
      expect(g.edgeLine(0).length, 2);
      expect(g.edgeLine(0).first.lat, 52.0);
    });

    test('walidacja pliku', () {
      expect(() => RoadGraph.load(Uint8List(10)), throwsA(isA<GraphFormatException>()));
      final bad = szg(nodes, edges)..[0] = 0x58;
      expect(() => RoadGraph.load(bad), throwsA(isA<GraphFormatException>()));
      final truncated = szg(nodes, edges).sublist(0, 60);
      expect(() => RoadGraph.load(truncated), throwsA(isA<GraphFormatException>()));
      expect(() => RoadGraph.load(szg(nodes, [(0, 9, 10, 50, 0)])), throwsA(isA<GraphFormatException>()));
      expect(() => RoadGraph.load(szg(nodes, [(0, 1, 10, 0, 0)])), throwsA(isA<GraphFormatException>()));
    });
  });

  group('zgodność z Rust (data/graph/warszawa.szg, testdata/vectors/routing_pairs.json)', () {
    test('wszystkie pary dają te same sekundy co Rust', () async {
      final bytes = await File('../data/graph/warszawa.szg').readAsBytes();
      final sw = Stopwatch()..start();
      final g = RoadGraph.load(bytes);
      final loadMs = sw.elapsedMilliseconds;
      final vec =
          jsonDecode(await File('../testdata/vectors/routing_pairs.json').readAsString()) as Map<String, dynamic>;
      final pairs = (vec['pairs'] as List).cast<Map<String, dynamic>>();
      expect(pairs, isNotEmpty);

      GeoPoint pt(Map<String, dynamic> m) => GeoPoint((m['lat'] as num).toDouble(), (m['lon'] as num).toDouble());
      var ok = 0, nulls = 0, withBlocked = 0, maxRouteMs = 0;
      final failures = <String>[];
      for (var i = 0; i < pairs.length; i++) {
        final p = pairs[i];
        final blocked = {for (final b in (p['blocked'] as List)) (b as num).toInt()};
        final from = pt(p['from'] as Map<String, dynamic>), to = pt(p['to'] as Map<String, dynamic>);
        final fn = g.nearestNode(from), tn = g.nearestNode(to);
        if (p['from_node'] != null && fn != p['from_node']) {
          failures.add('#$i nearestNode(from) $fn != ${p['from_node']}');
        }
        if (p['to_node'] != null && tn != p['to_node']) failures.add('#$i nearestNode(to) $tn != ${p['to_node']}');
        final t = Stopwatch()..start();
        final r = g.routeBetween(from, to, blocked: blocked);
        if (t.elapsedMilliseconds > maxRouteMs) maxRouteMs = t.elapsedMilliseconds;
        final expSecs = p['secs'] as int?;
        final expMeters = p['meters'] as int?;
        if (r?.seconds != expSecs) {
          failures.add('#$i sekundy ${r?.seconds} != $expSecs');
        } else if (expSecs != null && expMeters != null && r!.meters != expMeters) {
          // remis czasowy może dać inną drogę o innej długości; zgłaszamy jako uwagę, nie błąd
          // ignore: avoid_print
          print('uwaga #$i: metry ${r.meters} != $expMeters przy zgodnych sekundach');
        } else {
          ok++;
        }
        if (expSecs == null) nulls++;
        if (blocked.isNotEmpty) withBlocked++;
        if (r != null) {
          for (final e in r.edgeIds) {
            if (blocked.contains(e)) failures.add('#$i trasa przechodzi przez zablokowany odcinek $e');
          }
        }
      }
      // ignore: avoid_print
      print(
        'graf: ${g.nodeCount} węzłów, ${g.edgeCount} odcinków; wczytanie $loadMs ms; '
        'pary: ${pairs.length}, zgodne: $ok, brak trasy: $nulls, z blokadami: $withBlocked, '
        'najdłuższa trasa: $maxRouteMs ms',
      );
      expect(failures, isEmpty);
    });

    test('czas wczytania i trasy przez Wisłę (pomiar)', () async {
      final bytes = await File('../data/graph/warszawa.szg').readAsBytes();
      final sw = Stopwatch()..start();
      final g = await RoadGraph.loadInIsolate(bytes);
      final isoMs = sw.elapsedMilliseconds;
      // Rondo Waszyngtona (Praga) -> Rondo Daszyńskiego (lewy brzeg): trasa przez Wisłę
      const praga = GeoPoint(52.2487, 21.0540), wola = GeoPoint(52.2300, 20.9840);
      g.routeBetween(praga, wola); // rozgrzewka
      sw.reset();
      final r = g.routeBetween(praga, wola);
      final routeMs = sw.elapsedMicroseconds / 1000;
      // ignore: avoid_print
      print(
        'wczytanie w izolacie: $isoMs ms; trasa przez Wisłę: ${routeMs.toStringAsFixed(1)} ms, '
        '${r?.seconds} s, ${r?.meters} m',
      );
      expect(r, isNotNull);
      expect(r!.line.length, greaterThan(10));
    });
  });
}
