// Narzędzie planu UI: ten sam kadr na podkładzie schematycznym i wektorowym w stylu SZTAFETY
// (produkcyjny `SztafetaMap` + `lib/map/map_style.dart`), zbliżenia na most i klatki ruchu objazdu.
// Uruchamiać z katalogu mobile/:
//   flutter test ../docs/plan-ui-mobile/narzedzia/zrzuty_mapy_test.dart --dart-define=OUT=<katalog>
// Wyjątki CancellationException po zapisie zrzutu to artefakt sztucznego czasu testu (kafle anulowane
// przy dopasowaniu kadru).

import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:sztafeta/contracts/models.dart';
import 'package:sztafeta/map/map.dart';
import 'package:sztafeta/routing/routing.dart';
import 'package:vector_map_tiles_pmtiles/vector_map_tiles_pmtiles.dart';

const out = String.fromEnvironment('OUT', defaultValue: '/tmp');

/// Most Śląsko-Dąbrowski w grafie (most pokazowy).
const _bridgeEdges = {41521, 41522, 41523, 41524, 41525, 41526};
const _bridgeView = GeoPoint(52.2440, 21.0250);

Future<void> _font(String family, String path) async {
  final f = File(path);
  if (!f.existsSync()) return;
  final l = FontLoader(family)
    ..addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())));
  await l.load();
}

Future<void> _save(WidgetTester tester, GlobalKey key, String name) async {
  await tester.runAsync(() async {
    final b = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final img = await b.toImage(pixelRatio: 2);
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    await File('$out/$name.png').writeAsBytes(data!.buffer.asUint8List());
  });
}

/// Czeka w prawdziwym czasie na kafle (dekodowanie w izolatach).
Future<void> _settleTiles(WidgetTester tester) async {
  for (var i = 0; i < 24; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 250)),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _teardown(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
  await tester.pump(const Duration(seconds: 5));
}

void main() {
  late RoadGraph graph;
  late PmTilesVectorTileProvider provider;
  late RouteResult route;
  late RouteResult detour;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      await _font('Inter', 'assets/fonts/Inter-$w.ttf');
    }
    final root = Platform.environment['FLUTTER_ROOT'];
    await _font(
      'MaterialIcons',
      '$root/bin/cache/artifacts/material_fonts/materialicons-regular.otf',
    );
    graph = RoadGraph.load(await File('assets/map/warszawa.szg').readAsBytes());
    final tmp = Directory.systemTemp.createTempSync('sz_tiles').path;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => tmp,
        );
    // W1 Odolany → Szpital Praski; objazd bez mostu pokazowego
    const w1 = GeoPoint(52.2215, 20.9560);
    const praski = GeoPoint(52.2519, 21.0326);
    route = graph.routeBetween(w1, praski)!;
    detour = graph.routeBetween(w1, praski, blocked: _bridgeEdges)!;
  });

  final now = DateTime.now();
  InfoVM info(int min) => InfoVM(
    at: now.subtract(Duration(minutes: min)),
    authorLabel: 'sztab',
    via: Via.nearby,
  );

  List<SiteVM> sites({Availability praski = Availability.limited}) => [
    SiteVM(
      id: 1,
      kind: SiteKind.hospital,
      name: 'Szpital Praski',
      pos: const GeoPoint(52.2519, 21.0326),
      avail: praski,
      info: info(2),
    ),
    SiteVM(
      id: 4,
      kind: SiteKind.aidPoint,
      name: 'Plac Defilad',
      pos: const GeoPoint(52.2318, 21.0067),
      avail: Availability.open,
      info: info(12),
    ),
    SiteVM(
      id: 7,
      kind: SiteKind.waterPoint,
      name: 'Plac Wileński',
      pos: const GeoPoint(52.2553, 21.0345),
      avail: Availability.full,
      info: info(50),
    ),
    SiteVM(
      id: 6,
      kind: SiteKind.shelter,
      name: 'Torwar',
      pos: const GeoPoint(52.2226, 21.0447),
      avail: Availability.closed,
      info: info(200),
    ),
    SiteVM(
      id: 9,
      kind: SiteKind.warehouse,
      name: 'Magazyn W1',
      pos: const GeoPoint(52.2215, 20.9560),
      avail: null,
      info: info(4),
    ),
  ];

  ObstructionVM bridgeObs() {
    final line = graph.edgeLine(41523);
    return ObstructionVM(
      edgeId: 41523,
      kind: ObstructionKind.bridgeOut,
      pos: GeoPoint(
        (line.first.lat + line.last.lat) / 2,
        (line.first.lon + line.last.lon) / 2,
      ),
      line: [for (final e in _bridgeEdges) ...graph.edgeLine(e)],
      credibility: 0.75,
      level: CredibilityLevel.probable,
      confirmations: 2,
      expiresAt: now.add(const Duration(hours: 1)),
      blocksRouting: true,
      info: info(3),
    );
  }

  Widget map(
    MapBase base,
    MapController ctrl, {
    bool layers = true,
    bool proposal = true,
    RouteVM? current,
    List<SiteVM>? siteList,
  }) => SztafetaMap(
    graph: graph,
    base: base,
    vectorSource: () async => provider,
    sites: layers ? (siteList ?? sites()) : const [],
    obstructions: layers ? [bridgeObs()] : const [],
    currentRoute: layers ? (current ?? route.toRouteVM()) : null,
    proposedRoute: layers && proposal ? detour.toRouteVM() : null,
    myPosition: layers ? const GeoPoint(52.2230, 20.9600) : null,
    controller: ctrl,
  );

  Future<GlobalKey> start(WidgetTester tester, Widget child) async {
    tester.view.physicalSize = const Size(411 * 2, 600 * 2);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    provider = (await tester.runAsync(
      () => PmTilesVectorTileProvider.fromSource('assets/map/warszawa.pmtiles'),
    ))!;
    final key = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        home: RepaintBoundary(key: key, child: child),
      ),
    );

    return key;
  }

  Future<void> render(
    WidgetTester tester,
    String name,
    MapBase base, {
    bool layers = true,
    double? zoom,
    GeoPoint center = _bridgeView,
  }) async {
    final ctrl = MapController();
    final key = await start(tester, map(base, ctrl, layers: layers));
    if (zoom != null) ctrl.move(LatLng(center.lat, center.lon), zoom);
    await _settleTiles(tester);
    await _save(tester, key, name);
    await _teardown(tester);
  }

  testWidgets(
    'A schematyczny z warstwami',
    (t) => render(t, 'A_schematic', MapBase.schematic),
  );
  testWidgets(
    'D wektorowy SZTAFETA z warstwami (ten sam kadr co A)',
    (t) => render(t, 'D_vector', MapBase.vector),
  );
  testWidgets(
    'E wektorowy z15 most',
    (t) =>
        render(t, 'E_vector_z15_most', MapBase.vector, layers: false, zoom: 15),
  );
  testWidgets(
    'F schematyczny z15 most',
    (t) => render(
      t,
      'F_schematic_z15_most',
      MapBase.schematic,
      layers: false,
      zoom: 15,
    ),
  );
  testWidgets(
    'G wektorowy z12 przegląd',
    (t) => render(
      t,
      'G_vector_z12',
      MapBase.vector,
      layers: false,
      zoom: 12,
      center: const GeoPoint(52.2300, 21.0150),
    ),
  );
  testWidgets(
    'H wektorowy z16 ulice',
    (t) => render(
      t,
      'H_vector_z16',
      MapBase.vector,
      layers: false,
      zoom: 16,
      center: const GeoPoint(52.2480, 21.0300),
    ),
  );
  testWidgets(
    'I znaczniki z15 (bliscy sąsiedzi, słowo stanu)',
    (t) => render(
      t,
      'I_vector_z15_znaczniki',
      MapBase.vector,
      zoom: 15,
      center: const GeoPoint(52.2500, 21.0300),
    ),
  );

  testWidgets('J objazd w trakcie rysowania (ok. 40% z 700 ms)', (t) async {
    final ctrl = MapController();
    final key = await start(t, map(MapBase.vector, ctrl, proposal: false));
    await _settleTiles(t);
    await t.pumpWidget(
      MaterialApp(
        home: RepaintBoundary(key: key, child: map(MapBase.vector, ctrl)),
      ),
    );
    await t.pump(const Duration(milliseconds: 150));
    await _save(t, key, 'J_objazd_rysowanie');
    await _teardown(t);
  });

  testWidgets('K „Jadę objazdem” w połowie przejścia (125 z 250 ms)', (
    t,
  ) async {
    final ctrl = MapController();
    final key = await start(t, map(MapBase.vector, ctrl));
    await _settleTiles(t);
    await t.pumpWidget(
      MaterialApp(
        home: RepaintBoundary(
          key: key,
          child: map(
            MapBase.vector,
            ctrl,
            proposal: false,
            current: detour.toRouteVM(),
          ),
        ),
      ),
    );
    await t.pump(const Duration(milliseconds: 125));
    await _save(t, key, 'K_jade_objazdem_przejscie');
    await _teardown(t);
  });

  testWidgets('L zmiana stanu punktu: pierścień akcentu (D7)', (t) async {
    final ctrl = MapController();
    final key = await start(t, map(MapBase.vector, ctrl));
    ctrl.move(const LatLng(52.2500, 21.0300), 15);
    await _settleTiles(t);
    await t.pumpWidget(
      MaterialApp(
        home: RepaintBoundary(
          key: key,
          child: map(
            MapBase.vector,
            ctrl,
            siteList: sites(praski: Availability.full),
          ),
        ),
      ),
    );
    await t.pump(const Duration(milliseconds: 600));
    await _save(t, key, 'L_zmiana_stanu_pierscien');
    await _teardown(t);
  });
}
