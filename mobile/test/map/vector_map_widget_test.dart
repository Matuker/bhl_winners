import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sztafeta/contracts/models.dart';
import 'package:sztafeta/map/map.dart';
import 'package:sztafeta/routing/routing.dart';
import 'package:vector_map_tiles_pmtiles/vector_map_tiles_pmtiles.dart';

void main() {
  late RoadGraph graph;
  setUpAll(() async {
    graph = RoadGraph.load(await File('../data/graph/warszawa.szg').readAsBytes());
    // path_provider nie ma implementacji w testach; pamięć podręczna kafli idzie do katalogu tymczasowego
    final tmp = Directory.systemTemp.createTempSync('sz_tiles').path;
    TestWidgetsFlutterBinding.ensureInitialized();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => tmp,
    );
  });

  testWidgets('SztafetaMap z podkładem wektorowym renderuje się bez wyjątków', (tester) async {
    await tester.binding.setSurfaceSize(const Size(412, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final provider = (await tester.runAsync(
      () => PmTilesVectorTileProvider.fromSource('assets/map/warszawa.pmtiles'),
    ))!;
    const center = GeoPoint(52.2297, 21.0122);
    await tester.pumpWidget(
      MaterialApp(
        home: RepaintBoundary(
          child: SztafetaMap(
            graph: graph,
            base: MapBase.vector,
            myPosition: center,
            vectorSource: () async => provider,
          ),
        ),
      ),
    );
    // kafle dekodowane są asynchronicznie (izolaty), więc czekamy w prawdziwym czasie
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 250)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(tester.takeException(), isNull);
    expect(find.textContaining('niedostępny'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
    await tester.pump(const Duration(seconds: 5));
  });
}
