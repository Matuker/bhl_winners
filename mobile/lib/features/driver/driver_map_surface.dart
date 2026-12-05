// Podkład mapy kierowcy: JEDEN wymienny widżet. STAN PRZEJŚCIOWY: do scalenia paczki mapy
// (lib/map/) rysuje trasę, pozycję i punkty schematycznie (CustomPaint), bez kafelków.
// Po scaleniu wystarczy podmienić ciało `DriverMapSurface` na komponent mapy; wejścia zostają.

import 'package:flutter/material.dart';

import '../../contracts/models.dart';
import '../../ui/ui.dart';

class DriverMapSurface extends StatelessWidget {
  const DriverMapSurface({
    super.key,
    this.route,
    this.detour,
    this.position,
    this.obstructions = const [],
    this.points = const [],
  });

  /// Trasa bieżąca (jasna, gruba linia).
  final RouteVM? route;

  /// Proponowany objazd (przerywana linia w kolorze akcentu).
  final RouteVM? detour;
  final GeoPoint? position;
  final List<ObstructionVM> obstructions;

  /// Punkty zadania: pierwszy to odbiór (kwadrat), drugi to dostawa (koło).
  final List<SiteRef> points;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Schemat trasy',
      child: ClipRRect(
        borderRadius: SzRadius.normalAll,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: SzColors.surface,
            border: Border.all(color: SzColors.border, width: SzSize.border),
            borderRadius: SzRadius.normalAll,
          ),
          child: CustomPaint(
            painter: _SchemePainter(
              route: route,
              detour: detour,
              position: position,
              obstructions: obstructions,
              points: points,
            ),
            child: const SizedBox.expand(),
          ),
        ),
      ),
    );
  }
}

class _SchemePainter extends CustomPainter {
  _SchemePainter({
    required this.route,
    required this.detour,
    required this.position,
    required this.obstructions,
    required this.points,
  });

  final RouteVM? route;
  final RouteVM? detour;
  final GeoPoint? position;
  final List<ObstructionVM> obstructions;
  final List<SiteRef> points;

  @override
  void paint(Canvas canvas, Size size) {
    final all = <GeoPoint>[
      ...?route?.line,
      ...?detour?.line,
      if (position != null) position!,
      for (final o in obstructions) o.pos,
      for (final p in points) p.pos,
    ];
    if (all.isEmpty) return;

    var minLat = all.first.lat, maxLat = all.first.lat, minLon = all.first.lon, maxLon = all.first.lon;
    for (final p in all) {
      if (p.lat < minLat) minLat = p.lat;
      if (p.lat > maxLat) maxLat = p.lat;
      if (p.lon < minLon) minLon = p.lon;
      if (p.lon > maxLon) maxLon = p.lon;
    }
    const pad = 24.0;
    final w = size.width - 2 * pad;
    final h = size.height - 2 * pad;
    if (w <= 0 || h <= 0) return;
    final spanLat = (maxLat - minLat) < 1e-6 ? 1e-3 : maxLat - minLat;
    final spanLon = (maxLon - minLon) < 1e-6 ? 1e-3 : maxLon - minLon;
    // Przybliżenie równoodległościowe: stopień długości jest krótszy o cos(szerokość), ok. 52 N.
    const cosLat = 0.61;
    final scale = (w / (spanLon * cosLat)) < (h / spanLat) ? w / (spanLon * cosLat) : h / spanLat;
    final offX = pad + (w - spanLon * cosLat * scale) / 2;
    final offY = pad + (h - spanLat * scale) / 2;

    Offset at(GeoPoint p) => Offset(
          offX + (p.lon - minLon) * cosLat * scale,
          offY + (maxLat - p.lat) * scale,
        );

    Path pathOf(List<GeoPoint> line) {
      final path = Path();
      for (var i = 0; i < line.length; i++) {
        final o = at(line[i]);
        i == 0 ? path.moveTo(o.dx, o.dy) : path.lineTo(o.dx, o.dy);
      }
      return path;
    }

    if (route != null && route!.line.length > 1) {
      canvas.drawPath(
        pathOf(route!.line),
        Paint()
          ..color = detour != null ? SzColors.textDim : SzColors.primaryButton
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }
    if (detour != null && detour!.line.length > 1) {
      final dashPaint = Paint()
        ..color = SzColors.accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4;
      for (final metric in pathOf(detour!.line).computeMetrics()) {
        var d = 0.0;
        while (d < metric.length) {
          final end = d + 12 > metric.length ? metric.length : d + 12;
          canvas.drawPath(metric.extractPath(d, end), dashPaint);
          d += 20;
        }
      }
    }

    // Utrudnienia: odcinek i znacznik X w okręgu (kształt, nie tylko kolor).
    for (final o in obstructions) {
      final color = o.blocksRouting ? SzColors.critical : SzColors.warning;
      if (o.line.length > 1) {
        canvas.drawPath(
          pathOf(o.line),
          Paint()
            ..color = color
            ..style = PaintingStyle.stroke
            ..strokeWidth = 6
            ..strokeCap = StrokeCap.round,
        );
      }
      final c = at(o.pos);
      canvas.drawCircle(c, 10, Paint()..color = SzColors.background);
      canvas.drawCircle(
        c,
        10,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
      final x = Paint()
        ..color = color
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(c + const Offset(-4, -4), c + const Offset(4, 4), x);
      canvas.drawLine(c + const Offset(-4, 4), c + const Offset(4, -4), x);
    }

    // Punkty zadania: odbiór = kwadrat, dostawa = koło.
    final fill = Paint()..color = SzColors.text;
    final ring = Paint()
      ..color = SzColors.background
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    for (var i = 0; i < points.length; i++) {
      final c = at(points[i].pos);
      if (i == 0) {
        final r = Rect.fromCenter(center: c, width: 14, height: 14);
        canvas.drawRect(r, fill);
        canvas.drawRect(r, ring);
      } else {
        canvas.drawCircle(c, 8, fill);
        canvas.drawCircle(c, 8, ring);
      }
    }

    // Pozycja kierowcy: akcent z obrysem.
    if (position != null) {
      final c = at(position!);
      canvas.drawCircle(c, 9, Paint()..color = SzColors.background);
      canvas.drawCircle(c, 6, Paint()..color = SzColors.accent);
    }
  }

  @override
  bool shouldRepaint(_SchemePainter old) =>
      old.route != route ||
      old.detour != detour ||
      old.position != position ||
      old.obstructions != obstructions ||
      old.points != points;
}
