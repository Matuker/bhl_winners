// Podkład B: mapa schematyczna rysowana z grafu drogowego (docs/spec/06, sekcja 6).
// Odcinki klas 0-4 jako linie, pozostałe (klasy 5-6) od zoomu 15. Wstępne pogrupowanie
// odcinków w siatkę (komórki ok. 1 km) pozwala rysować tylko to, co widać w kadrze.

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_map/flutter_map.dart';

import '../routing/road_graph.dart';
import '../ui/tokens.dart';

/// Zoom, od którego rysujemy drogi klas 5-6.
const double schematicLocalRoadsZoom = 15;

/// Kolory podkładu schematycznego (z palety motywu; bez nowych barw akcentowych).
abstract final class SchematicColors {
  static const Color land = SzColor(SzToken.schematicLand);
  static const Color outside = SzColors.background;
  static const Color water = SzColor(SzToken.schematicWater);
  static const Color major = SzColor(SzToken.schematicMajor);
  static const Color mid = SzColor(SzToken.schematicMid);
  static const Color minor = SzColor(SzToken.schematicMinor);
  static const Color local = SzColor(SzToken.schematicLocal);
}

/// Indeks przestrzenny odcinków grafu: siatka komórek, odcinek przypisany do komórki
/// swojego węzła `a`. Współrzędne węzłów trzymane jako jednostki Mercatora (0..1).
class SchematicIndex {
  final RoadGraph graph;
  final Float64List _mx, _my; // węzły w jednostkach Mercatora
  final int _cols, _rows;
  final double _cellLat, _cellLon;
  final double _lat0, _lon0;
  final Int32List _start;
  final Int32List _items;

  SchematicIndex._(
    this.graph,
    this._mx,
    this._my,
    this._cols,
    this._rows,
    this._cellLat,
    this._cellLon,
    this._lat0,
    this._lon0,
    this._start,
    this._items,
  );

  factory SchematicIndex.build(RoadGraph g, {double cellDeg = 0.01}) {
    final bb = g.bbox;
    final cellLon = cellDeg * 1.6;
    final cols = ((bb.maxLon - bb.minLon) / cellLon).floor() + 1;
    final rows = ((bb.maxLat - bb.minLat) / cellDeg).floor() + 1;
    final mx = Float64List(g.nodeCount), my = Float64List(g.nodeCount);
    for (var i = 0; i < g.nodeCount; i++) {
      mx[i] = mercatorX(g.nodeLon(i));
      my[i] = mercatorY(g.nodeLat(i));
    }
    int cellOf(int e) {
      final a = g.edgeA(e);
      final cx = ((g.nodeLon(a) - bb.minLon) / cellLon).floor().clamp(0, cols - 1);
      final cy = ((g.nodeLat(a) - bb.minLat) / cellDeg).floor().clamp(0, rows - 1);
      return cy * cols + cx;
    }

    final count = Int32List(cols * rows + 1);
    for (var e = 0; e < g.edgeCount; e++) {
      count[cellOf(e) + 1]++;
    }
    for (var i = 0; i < cols * rows; i++) {
      count[i + 1] += count[i];
    }
    final pos = Int32List.fromList(count);
    final items = Int32List(g.edgeCount);
    for (var e = 0; e < g.edgeCount; e++) {
      items[pos[cellOf(e)]++] = e;
    }
    return SchematicIndex._(g, mx, my, cols, rows, cellDeg, cellLon, bb.minLat, bb.minLon, count, items);
  }

  static double mercatorX(double lon) => (lon + 180) / 360;
  static double mercatorY(double lat) {
    final s = math.sin(lat * math.pi / 180).clamp(-0.9999, 0.9999);
    return 0.5 - math.log((1 + s) / (1 - s)) / (4 * math.pi);
  }

  static LatLngBoundsLite _visibleBounds(Size size, double zoom, Offset origin) {
    final world = 256.0 * math.pow(2, zoom);
    double lon(double px) => (px / world) * 360 - 180;
    double lat(double py) {
      final n = math.pi - 2 * math.pi * py / world;
      return 180 / math.pi * math.atan(0.5 * (math.exp(n) - math.exp(-n)));
    }

    return LatLngBoundsLite(lat(origin.dy + size.height), lon(origin.dx), lat(origin.dy), lon(origin.dx + size.width));
  }

  /// Rysuje widoczne odcinki. [origin] = `camera.pixelOrigin`. Zwraca liczbę narysowanych odcinków.
  int paint(Canvas canvas, Size size, double zoom, Offset origin) {
    final visible = _visibleBounds(size, zoom, origin);
    final world = 256.0 * math.pow(2, zoom);
    final maxClass = zoom >= schematicLocalRoadsZoom ? 6 : 4;
    final c0 = ((visible.minLon - _lon0) / _cellLon).floor() - 1;
    final c1 = ((visible.maxLon - _lon0) / _cellLon).floor() + 1;
    final r0 = ((visible.minLat - _lat0) / _cellLat).floor() - 1;
    final r1 = ((visible.maxLat - _lat0) / _cellLat).floor() + 1;
    // jedna ścieżka na klasę (0-1, 2, 3, 4, 5-6) = tanie rysowanie
    final paths = List.generate(5, (_) => Path());
    var drawn = 0;
    final margin = 8.0;
    for (var r = math.max(r0, 0); r <= math.min(r1, _rows - 1); r++) {
      for (var c = math.max(c0, 0); c <= math.min(c1, _cols - 1); c++) {
        final cell = r * _cols + c;
        for (var k = _start[cell]; k < _start[cell + 1]; k++) {
          final e = _items[k];
          final cls = graph.edgeClass(e);
          if (cls > maxClass) continue;
          final a = graph.edgeA(e), b = graph.edgeB(e);
          final ax = _mx[a] * world - origin.dx, ay = _my[a] * world - origin.dy;
          final bx = _mx[b] * world - origin.dx, by = _my[b] * world - origin.dy;
          if ((ax < -margin && bx < -margin) ||
              (ay < -margin && by < -margin) ||
              (ax > size.width + margin && bx > size.width + margin) ||
              (ay > size.height + margin && by > size.height + margin)) {
            continue;
          }
          final p = paths[cls <= 1 ? 0 : (cls >= 5 ? 4 : cls - 1)];
          p.moveTo(ax, ay);
          p.lineTo(bx, by);
          drawn++;
        }
      }
    }
    final scale = (zoom - 10).clamp(0.0, 8.0);
    final widths = [2.2 + 0.35 * scale, 1.8 + 0.3 * scale, 1.3 + 0.25 * scale, 1.0 + 0.2 * scale, 0.8 + 0.2 * scale];
    const colors = [
      SchematicColors.major,
      SchematicColors.major,
      SchematicColors.mid,
      SchematicColors.minor,
      SchematicColors.local,
    ];
    // od najmniejszych do największych, żeby główne drogi były na wierzchu
    for (var i = 4; i >= 0; i--) {
      canvas.drawPath(
        paths[i],
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = widths[i]
          ..color = colors[i],
      );
    }
    return drawn;
  }
}

/// Minimalny prostokąt geograficzny widoku.
class LatLngBoundsLite {
  final double minLat, minLon, maxLat, maxLon;
  const LatLngBoundsLite(this.minLat, this.minLon, this.maxLat, this.maxLon);
}

/// Warstwa flutter_map rysująca podkład schematyczny. Wstaw jako pierwsze dziecko `FlutterMap`.
class SchematicBaseLayer extends StatelessWidget {
  final SchematicIndex index;
  const SchematicBaseLayer({super.key, required this.index});

  @override
  Widget build(BuildContext context) {
    final camera = MapCamera.of(context);
    return SizedBox.expand(
      child: CustomPaint(painter: _SchematicPainter(index, camera), isComplex: true, willChange: false),
    );
  }
}

class _SchematicPainter extends CustomPainter {
  final SchematicIndex index;
  final MapCamera camera;
  _SchematicPainter(this.index, this.camera);

  @override
  void paint(Canvas canvas, Size size) {
    final g = index.graph;
    final bb = g.bbox;
    final world = 256.0 * math.pow(2, camera.zoom);
    final origin = camera.pixelOrigin;
    // tło poza obszarem grafu jest ciemniejsze, obszar grafu to „ląd”
    Offset at(double lat, double lon) =>
        Offset(SchematicIndex.mercatorX(lon) * world - origin.dx, SchematicIndex.mercatorY(lat) * world - origin.dy);
    final tl = at(bb.maxLat, bb.minLon), br = at(bb.minLat, bb.maxLon);
    canvas.drawRect(Offset.zero & size, Paint()..color = SchematicColors.outside);
    canvas.drawRect(Rect.fromPoints(tl, br), Paint()..color = SchematicColors.land);
    index.paint(canvas, size, camera.zoom, origin);
    canvas.drawRect(
      Rect.fromPoints(tl, br),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = SzColors.border,
    );
  }

  @override
  bool shouldRepaint(_SchematicPainter old) =>
      old.camera.zoom != camera.zoom ||
      old.camera.center != camera.center ||
      old.camera.size != camera.size ||
      old.index != index;
}
