// STAN PRZEJŚCIOWY: schematyczna powierzchnia mapy mieszkańca.
// Komponent mapy (`lib/map/`) powstaje w innej paczce; przy scalaniu wystarczy podmienić
// ciało `ResidentMapSurface` (ten sam konstruktor), reszta ekranu się nie zmienia.
// Tu: punkty rysowane wg współrzędnych na płaskim schemacie, bez podkładu mapy.

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../contracts/models.dart';
import '../../ui/ui.dart';

class ResidentMapSurface extends StatelessWidget {
  const ResidentMapSurface({
    super.key,
    required this.sites,
    required this.myPosition,
    required this.onSelect,
  });

  final List<SiteVM> sites;
  final GeoPoint? myPosition;
  final ValueChanged<SiteVM> onSelect;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final size = Size(box.maxWidth, box.maxHeight.isFinite ? box.maxHeight : 360);
        final layout = _SchemeLayout(sites, myPosition, size);
        return Semantics(
          label: 'Schemat punktów pomocy. Pełna lista jest w widoku „Lista”.',
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (d) {
              final hit = layout.hit(d.localPosition);
              if (hit != null) onSelect(hit);
            },
            child: SizedBox(
              width: size.width,
              height: size.height,
              child: CustomPaint(painter: _SchemePainter(layout)),
            ),
          ),
        );
      },
    );
  }
}

class _SchemeLayout {
  _SchemeLayout(this.sites, this.me, this.size) {
    final pts = [for (final s in sites) s.pos, if (me != null) me!];
    if (pts.isEmpty) {
      minLat = maxLat = minLon = maxLon = 0;
    } else {
      minLat = pts.map((p) => p.lat).reduce(math.min);
      maxLat = pts.map((p) => p.lat).reduce(math.max);
      minLon = pts.map((p) => p.lon).reduce(math.min);
      maxLon = pts.map((p) => p.lon).reduce(math.max);
    }
  }

  static const margin = 36.0;
  final List<SiteVM> sites;
  final GeoPoint? me;
  final Size size;
  late final double minLat, maxLat, minLon, maxLon;

  Offset project(GeoPoint p) {
    final w = size.width - 2 * margin;
    final h = size.height - 2 * margin;
    final dx = maxLon - minLon;
    final dy = maxLat - minLat;
    final fx = dx == 0 ? 0.5 : (p.lon - minLon) / dx;
    final fy = dy == 0 ? 0.5 : (p.lat - minLat) / dy;
    return Offset(margin + fx * w, margin + (1 - fy) * h);
  }

  SiteVM? hit(Offset at) {
    SiteVM? best;
    var bestD = SzSize.touch / 2;
    for (final s in sites) {
      final d = (project(s.pos) - at).distance;
      if (d <= bestD) {
        bestD = d;
        best = s;
      }
    }
    return best;
  }
}

class _SchemePainter extends CustomPainter {
  _SchemePainter(this.layout);
  final _SchemeLayout layout;

  void _glyph(Canvas canvas, IconData icon, Offset c, double size, Color color) {
    final tp = TextPainter(
      text: TextSpan(
        text: String.fromCharCode(icon.codePoint),
        style: TextStyle(
          fontFamily: icon.fontFamily,
          package: icon.fontPackage,
          fontSize: size,
          color: color,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, c - Offset(tp.width / 2, tp.height / 2));
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = SzSize.border
        ..color = SzColors.border,
    );

    for (final s in layout.sites) {
      final c = layout.project(s.pos);
      final color = availabilityColor(s.avail);
      canvas.drawCircle(c, 20, Paint()..color = SzColors.surface);
      canvas.drawCircle(
        c,
        20,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = color,
      );
      _glyph(canvas, siteKindIcon(s.kind), c, 22, SzColors.text);
      // Stan: mała ikona w rogu (kolor nie jest jedynym nośnikiem znaczenia).
      _glyph(canvas, availabilityIcon(s.avail), c + const Offset(16, -16), 14, color);
    }

    final me = layout.me;
    if (me != null) {
      final c = layout.project(me);
      canvas.drawCircle(
        c,
        8,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = SzColors.accent,
      );
      canvas.drawCircle(c, 3, Paint()..color = SzColors.accent);
    }
  }

  @override
  bool shouldRepaint(_SchemePainter old) => true;
}
