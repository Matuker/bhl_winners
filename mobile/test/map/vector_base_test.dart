import 'dart:io';
import 'dart:math' as m;

import 'package:flutter_test/flutter_test.dart';
import 'package:sztafeta/map/map.dart' show pmtilesAsset;
import 'package:sztafeta/routing/routing.dart';
import 'package:vector_map_tiles/vector_map_tiles.dart';
import 'package:vector_map_tiles_pmtiles/vector_map_tiles_pmtiles.dart';

/// x/y kafla Web Mercator dla punktu.
(int, int) _tileOf(double lat, double lon, int z) {
  final n = 1 << z;
  final x = ((lon + 180) / 360 * n).floor();
  final s = m.sin(lat * m.pi / 180);
  final y = ((0.5 - m.log((1 + s) / (1 - s)) / (4 * m.pi)) * n).floor();
  return (x, y);
}

void main() {
  late RoadGraph graph;
  late PmTilesVectorTileProvider provider;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    graph = RoadGraph.load(await File('../data/graph/warszawa.szg').readAsBytes());
    // plik z data/tiles/region.pmtiles (ten sam, który jest zasobem aplikacji); otwarcie bez sieci
    provider = await PmTilesVectorTileProvider.fromSource(pmtilesAsset);
  });

  test('PMTiles otwiera się i zwraca kafel dla środka bbox grafu', () async {
    final bb = graph.bbox;
    final lat = (bb.minLat + bb.maxLat) / 2, lon = (bb.minLon + bb.maxLon) / 2;
    final z = provider.maximumZoom.clamp(0, 14);
    final (x, y) = _tileOf(lat, lon, z);
    final bytes = await provider.provide(TileIdentity(z, x, y));
    // ignore: avoid_print
    print('PMTiles: zoom ${provider.minimumZoom}..${provider.maximumZoom}, kafel $z/$x/$y = ${bytes.length} B');
    expect(bytes.length, greaterThan(100));
  });
}
