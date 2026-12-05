import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:sztafeta/contracts/models.dart';
import 'package:sztafeta/map/map.dart';
import 'package:sztafeta/routing/routing.dart';
import 'package:sztafeta/ui/tokens.dart';

import '../test_fonts.dart';

const _praga = GeoPoint(52.2487, 21.0540);
const _wola = GeoPoint(52.2300, 20.9840);

InfoVM _info() => InfoVM(at: DateTime(2026, 1, 1), authorLabel: 'sztab', via: Via.sim);

SiteVM _site(int id, SiteKind kind, Availability? a, GeoPoint pos) =>
    SiteVM(id: id, kind: kind, name: 'Punkt $id', pos: pos, avail: a, info: _info());

ObstructionVM _obstruction(RoadGraph g, int edgeId, CredibilityLevel level) {
  final line = g.edgeLine(edgeId);
  return ObstructionVM(
    edgeId: edgeId,
    kind: ObstructionKind.flooded,
    pos: GeoPoint((line[0].lat + line[1].lat) / 2, (line[0].lon + line[1].lon) / 2),
    line: line,
    credibility: 0.75,
    level: level,
    confirmations: 2,
    expiresAt: DateTime(2026, 1, 2),
    blocksRouting: true,
    info: _info(),
  );
}

Future<void> _savePng(WidgetTester tester, GlobalKey key, String path) async {
  await tester.runAsync(() async {
    final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    final f = File(path);
    await f.parent.create(recursive: true);
    await f.writeAsBytes(data!.buffer.asUint8List());
    // niepusty obraz: więcej niż jeden kolor
    final raw = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    final px = raw!.buffer.asUint32List();
    expect(px.toSet().length, greaterThan(5));
  });
}

void main() {
  late RoadGraph graph;

  setUpAll(() async {
    await loadInterForTests();
    // Ikony Material w testach: bez tego zrzut PNG pokazuje kwadraty zamiast piktogramów.
    final root = Platform.environment['FLUTTER_ROOT'];
    final icons = root == null ? null : File('$root/bin/cache/artifacts/material_fonts/materialicons-regular.otf');
    if (icons != null && icons.existsSync()) {
      final loader = FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync())));
      await loader.load();
    }
    graph = RoadGraph.load(await File('../data/graph/warszawa.szg').readAsBytes());
  });

  testWidgets('mapa schematyczna: punkty, utrudnienia, trasy; zrzut PNG', (tester) async {
    await tester.binding.setSurfaceSize(const Size(412, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final route = graph.routeBetween(_praga, _wola)!;
    final mid = route.edgeIds[route.edgeIds.length ~/ 2];
    final detour = graph.routeBetween(_praga, _wola, blocked: {mid})!;
    SiteVM at(int i, SiteKind k, Availability? a) {
      final p = route.line[(route.line.length - 1) * i ~/ 5];
      return _site(i, k, a, GeoPoint(p.lat + 0.001, p.lon + 0.001));
    }

    final sites = [
      at(0, SiteKind.hospital, Availability.open),
      at(1, SiteKind.aidPoint, Availability.limited),
      at(2, SiteKind.shelter, Availability.full),
      at(3, SiteKind.waterPoint, Availability.closed),
      at(4, SiteKind.warehouse, null),
    ];
    SiteVM? tapped;
    final key = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        home: RepaintBoundary(
          key: key,
          child: SztafetaMap(
            graph: graph,
            sites: sites,
            obstructions: [_obstruction(graph, mid, CredibilityLevel.probable)],
            currentRoute: route.toRouteVM(),
            proposedRoute: detour.toRouteVM(),
            myPosition: GeoPoint(route.line.first.lat - 0.003, route.line.first.lon - 0.003),
            onSiteTap: (s) => tapped = s,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.byType(SiteMarker), findsNWidgets(5));
    expect(find.byType(ObstructionMarker), findsOneWidget);
    expect(find.byType(MyPositionMarker), findsOneWidget);

    await tester.tap(find.byType(SiteMarker).first);
    await tester.pump(const Duration(milliseconds: 600));
    expect(tapped?.id, 0);

    await _savePng(tester, key, 'test/map/goldens/schematic_route.png');
  });

  testWidgets('mapa schematyczna bez treści: widok na bbox grafu, bez wyjątków', (tester) async {
    await tester.binding.setSurfaceSize(const Size(412, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final key = GlobalKey();
    GeoPoint? mapTap;
    await tester.pumpWidget(
      MaterialApp(
        home: RepaintBoundary(
          key: key,
          child: SztafetaMap(graph: graph, onMapTap: (p) => mapTap = p),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(tester.takeException(), isNull);
    await tester.tap(find.byType(SztafetaMap));
    await tester.pump(const Duration(milliseconds: 600)); // czekanie na rozstrzygnięcie podwójnego dotknięcia
    expect(mapTap, isNotNull);
    final bb = graph.bbox;
    expect(mapTap!.lat, inInclusiveRange(bb.minLat, bb.maxLat));
    await _savePng(tester, key, 'test/map/goldens/schematic_overview.png');
  });

  test('indeks schematyczny rysuje tylko widoczne odcinki i respektuje progi zoomu', () {
    final index = SchematicIndex.build(graph);
    int drawn(double zoom) {
      final rec = ui.PictureRecorder();
      final canvas = Canvas(rec);
      final world = 256.0 * (1 << zoom.toInt());
      final cx = SchematicIndex.mercatorX(21.0) * world, cy = SchematicIndex.mercatorY(52.23) * world;
      const size = Size(412, 800);
      final n = index.paint(canvas, size, zoom, Offset(cx - size.width / 2, cy - size.height / 2));
      rec.endRecording().dispose();
      return n;
    }

    final z13 = drawn(13), z15 = drawn(15), z17 = drawn(17);
    // ignore: avoid_print
    print('narysowane odcinki: z13=$z13 z15=$z15 z17=$z17 (z ${graph.edgeCount})');
    expect(z13, greaterThan(0));
    expect(z15, greaterThan(z13 ~/ 20)); // klasy 5-6 dochodzą od zoomu 15
    expect(z17, lessThan(graph.edgeCount ~/ 4)); // przycięte do widoku
  });

  test('stały kolor tła i akcent z tokenów', () {
    expect(SchematicColors.outside, SzColors.background);
  });
}
