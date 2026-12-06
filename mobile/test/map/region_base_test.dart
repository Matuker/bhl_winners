// Podkład wektorowy obejmuje całą Warszawę z okolicami (region.pmtiles), nie tylko obszar grafu:
// kamera wyjeżdża poza bbox grafu, a kopia pliku w katalogu aplikacji nie jest czytana z zasobów
// przy każdym starcie.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:path/path.dart' as p;
import 'package:sztafeta/map/map.dart';
import 'package:sztafeta/routing/routing.dart';
import 'package:vector_map_tiles_pmtiles/vector_map_tiles_pmtiles.dart';

/// Punkt poza grafem (Legionowo), ale w zasięgu szerokiego podkładu.
const _legionowo = LatLng(52.39, 20.93);

void main() {
  late RoadGraph graph;
  late PmTilesVectorTileProvider provider;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    graph = RoadGraph.load(await File('../data/graph/warszawa.szg').readAsBytes());
    provider = await PmTilesVectorTileProvider.fromSource(pmtilesAsset);
    // path_provider nie ma implementacji w testach; pamięć podręczna kafli idzie do katalogu tymczasowego
    final tmp = Directory.systemTemp.createTempSync('sz_tiles').path;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => tmp,
    );
  });

  test('zasób kafli to szeroki podkład: rozmiar zgodny ze stałą, zasięg dużo większy niż graf', () {
    final file = File(pmtilesAsset);
    expect(file.existsSync(), isTrue);
    expect(file.lengthSync(), pmtilesAssetBytes, reason: 'po wymianie pliku kafli zaktualizuj pmtilesAssetBytes');

    final tiles = VectorBaseSource.boundsOf(provider);
    final bb = graph.bbox;
    const margin = 0.05; // stopnie: kilka kilometrów zapasu z każdej strony
    expect(tiles.south, lessThan(bb.minLat - margin));
    expect(tiles.north, greaterThan(bb.maxLat + margin));
    expect(tiles.west, lessThan(bb.minLon - margin));
    expect(tiles.east, greaterThan(bb.maxLon + margin));
  });

  test('gotowa kopia pliku o właściwym rozmiarze nie jest czytana z zasobów ponownie', () async {
    final dir = Directory.systemTemp.createTempSync('sz_region');
    addTearDown(() => dir.deleteSync(recursive: true));
    final copy = File(p.join(dir.path, p.basename(pmtilesAsset)));
    final raf = copy.openSync(mode: FileMode.write);
    raf.truncateSync(pmtilesAssetBytes);
    raf.closeSync();
    // Stara kopia wąskiego podkładu z poprzedniej wersji aplikacji: do usunięcia.
    final old = File(p.join(dir.path, 'warszawa.pmtiles'))..writeAsBytesSync([1, 2, 3]);

    var assetReads = 0;
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMessageHandler('flutter/assets', (_) async {
      assetReads++;
      return null;
    });
    addTearDown(() => messenger.setMockMessageHandler('flutter/assets', null));

    final path = await VectorBaseSource.ensureLocalCopy(targetDir: dir);

    expect(path, copy.path);
    expect(assetReads, 0);
    expect(old.existsSync(), isFalse);
  });

  group('granice kamery', () {
    /// Kafle dekodują izolaty, a plik otwiera się asynchronicznie: czekamy w prawdziwym czasie.
    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 12; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 250)));
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    LatLngBounds cameraLimit(WidgetTester tester) {
      final constraint = tester.widget<FlutterMap>(find.byType(FlutterMap)).options.cameraConstraint;

      return (constraint as ContainCameraCenter).bounds;
    }

    Future<MapController> pump(WidgetTester tester, {required MapBase base}) async {
      await tester.binding.setSurfaceSize(const Size(412, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final controller = MapController();
      await tester.pumpWidget(
        MaterialApp(
          home: SztafetaMap(graph: graph, base: base, controller: controller, vectorSource: () async => provider),
        ),
      );
      await settle(tester);

      return controller;
    }

    // Jeden montaż podkładu wektorowego na plik testów: drugi w tym samym procesie trafia na
    // zamykaną pulę izolatów pakietu kafli.
    testWidgets('podkład wektorowy: start na obszarze grafu, a granica kamery to zasięg kafli', (
      tester,
    ) async {
      final controller = await pump(tester, base: MapBase.vector);
      final bb = graph.bbox;

      // Bez treści w kadrze jest cały obszar grafu (rogi z drobnym zapasem na zaokrąglenia dopasowania).
      const inset = 0.001;
      final view = controller.camera.visibleBounds;
      expect(view.contains(LatLng(bb.minLat + inset, bb.minLon + inset)), isTrue);
      expect(view.contains(LatLng(bb.maxLat - inset, bb.maxLon - inset)), isTrue);
      expect(controller.camera.center.latitude, closeTo((bb.minLat + bb.maxLat) / 2, 0.01));

      // Granica środka kamery to zasięg pliku kafli. (Samej kamery tu nie przesuwamy: pakiet kafli
      // anuluje wtedy wczytywane kafle i zgłasza to w testach jako nieobsłużony wyjątek.)
      final limit = cameraLimit(tester);
      expect(limit.contains(_legionowo), isTrue);
      expect(limit.containsBounds(VectorBaseSource.boundsOf(provider)), isTrue);

      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('podkład schematyczny: kamera zostaje w obszarze grafu', (tester) async {
      final controller = await pump(tester, base: MapBase.schematic);

      expect(cameraLimit(tester).contains(_legionowo), isFalse);
      controller.move(_legionowo, 13);
      await tester.pump();

      final bb = graph.bbox;
      expect(controller.camera.center.latitude, lessThanOrEqualTo(bb.maxLat + 1e-6));
    });
  });
}
