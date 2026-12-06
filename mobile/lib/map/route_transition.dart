// Linie nad podkładem i ruch „momentu objazdu” (docs/plan-ui-mobile.md §3.3, decyzja D5):
// 1. przychodzi propozycja: przerywany objazd rysuje się wzdłuż ulic przez `SzMotion.routeDraw`;
// 2. „Jadę objazdem”: stara trasa gaśnie, objazd przechodzi z przerywanej w ciągłą jasną;
// 3. „Zostaję”: objazd gaśnie.
// Ruch tylko przy zmianie: pierwsza klatka zawsze pokazuje stan końcowy (testy, zrzuty).

import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../contracts/models.dart';
import '../ui/tokens.dart';

/// Grubości i wzory linii tras i utrudnień (§3.3).
abstract final class MapLineStyle {
  /// Trasa bieżąca: gruba jasna linia z ciemnym obrysem.
  static const double currentWidth = 7;
  static const double currentBorder = 2;

  /// Proponowany objazd: przerywana linia akcentu.
  static const double proposedWidth = 6;
  static const double proposedBorder = 1.5;
  static const List<double> proposedDash = [14, 10];

  /// Utrudnienie: wzór według wiarygodności (ciągła = potwierdzone).
  static const double obstructionWidth = 8;
  static const double obstructionBorder = 1.5;
  static const List<double> probableDash = [16, 6];
  static const List<double> unconfirmedDash = [6, 8];
}

LatLng _ll(GeoPoint p) => LatLng(p.lat, p.lon);

/// Ta sama geometria trasy (punkt po punkcie).
bool sameRouteLine(RouteVM? a, RouteVM? b) {
  if (identical(a, b)) return true;
  if (a == null || b == null || a.line.length != b.line.length) return false;
  for (var i = 0; i < a.line.length; i++) {
    if (a.line[i].lat != b.line[i].lat || a.line[i].lon != b.line[i].lon) return false;
  }

  return true;
}

/// Linia z długościami skumulowanymi (w przybliżeniu płaskim, wystarczającym do animacji).
class MeasuredLine {
  MeasuredLine(List<GeoPoint> line) : points = [for (final p in line) _ll(p)], cumulative = _cumulative(line);

  final List<LatLng> points;
  final List<double> cumulative;

  static List<double> _cumulative(List<GeoPoint> line) {
    final out = <double>[];
    var total = 0.0;
    for (var i = 0; i < line.length; i++) {
      if (i > 0) {
        final a = line[i - 1], b = line[i];
        final dx = (b.lon - a.lon) * math.cos(a.lat * math.pi / 180);
        total += math.sqrt(dx * dx + (b.lat - a.lat) * (b.lat - a.lat));
      }
      out.add(total);
    }

    return out;
  }

  /// Początek linii o długości [fraction] całości: punkty do tej długości i interpolowany koniec.
  List<LatLng> leading(double fraction) {
    if (fraction >= 1 || points.length < 2) return points;
    final target = cumulative.last * fraction.clamp(0, 1);
    final out = <LatLng>[points.first];
    for (var i = 1; i < points.length; i++) {
      if (cumulative[i] < target) {
        out.add(points[i]);
        continue;
      }
      final span = cumulative[i] - cumulative[i - 1];
      final t = span <= 0 ? 1.0 : (target - cumulative[i - 1]) / span;
      final a = points[i - 1], b = points[i];
      out.add(LatLng(a.latitude + (b.latitude - a.latitude) * t, a.longitude + (b.longitude - a.longitude) * t));
      break;
    }

    return out;
  }
}

/// Linie nad podkładem w kolejności od dołu: trasa gasnąca, trasa bieżąca, utrudnienia,
/// proponowany objazd. Utrudnienia leżą nad trasą bieżącą, bo trasa (7 dp z obrysem) zakryłaby
/// czerwony odcinek (8 dp), a właśnie przez niego proponowany jest objazd.
class RouteOverlay extends StatefulWidget {
  const RouteOverlay({super.key, this.current, this.proposed, this.obstructionLines = const []});

  /// Trasa bieżąca.
  final RouteVM? current;

  /// Proponowany objazd.
  final RouteVM? proposed;

  /// Odcinki utrudnień (gotowe linie: geometria z grafu zna tylko mapa).
  final List<Polyline> obstructionLines;

  @override
  State<RouteOverlay> createState() => _RouteOverlayState();
}

class _RouteOverlayState extends State<RouteOverlay> with TickerProviderStateMixin {
  late final AnimationController _draw = AnimationController(vsync: this, duration: SzMotion.routeDraw, value: 1);
  late final AnimationController _accept = AnimationController(vsync: this, duration: SzMotion.slow, value: 1)
    ..addStatusListener(_onAcceptStatus);
  late final AnimationController _dismiss = AnimationController(vsync: this, duration: SzMotion.normal, value: 1)
    ..addStatusListener(_onDismissStatus);
  late final Listenable _ticks = Listenable.merge([_draw, _accept, _dismiss]);

  /// Trasa sprzed „Jadę objazdem”: gaśnie razem z przejściem objazdu w ciągłą.
  RouteVM? _previous;

  /// Objazd, który zniknął bez przyjęcia („Zostaję”): gaśnie.
  RouteVM? _dismissed;

  /// Rysowany objazd z długościami (liczone raz na propozycję).
  MeasuredLine? _drawn;
  RouteVM? _drawnRoute;

  @override
  void dispose() {
    _draw.dispose();
    _accept.dispose();
    _dismiss.dispose();
    super.dispose();
  }

  void _onAcceptStatus(AnimationStatus status) {
    if (status.isCompleted) setState(() => _previous = null);
  }

  void _onDismissStatus(AnimationStatus status) {
    if (status.isCompleted) setState(() => _dismissed = null);
  }

  @override
  void didUpdateWidget(RouteOverlay old) {
    super.didUpdateWidget(old);
    final current = widget.current;
    final proposed = widget.proposed;
    final currentChanged = !sameRouteLine(old.current, current);
    final proposalChanged = !sameRouteLine(old.proposed, proposed);

    // „Jadę objazdem”: trasa bieżąca przejmuje geometrię objazdu (obecnego, poprzedniego albo gasnącego).
    // Strumienie trasy i propozycji mogą przyjść w osobnych klatkach, stąd trzy przypadki.
    final accepted =
        currentChanged &&
        current != null &&
        (sameRouteLine(current, old.proposed) ||
            sameRouteLine(current, proposed) ||
            sameRouteLine(current, _dismissed));
    if (accepted) {
      _previous = old.current;
      _dismissed = null;
      _dismiss.value = 1;
      _draw.value = 1;
      _accept.forward(from: 0);

      return;
    }
    if (!proposalChanged) return;

    final oldProposed = old.proposed;
    if (proposed == null) {
      // „Zostaję” (albo objazd wycofany). Objazd już przyjęty nie gaśnie: to teraz trasa bieżąca.
      if (oldProposed != null && !sameRouteLine(oldProposed, current)) {
        _dismissed = oldProposed;
        _dismiss.forward(from: 0);
      }

      return;
    }
    if (sameRouteLine(proposed, current)) return;
    _dismissed = null;
    _dismiss.value = 1;
    _draw.forward(from: 0);
  }

  MeasuredLine _measured(RouteVM route) {
    final cached = _drawn;
    if (cached != null && identical(_drawnRoute, route)) return cached;
    _drawnRoute = route;

    return _drawn = MeasuredLine(route.line);
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(animation: _ticks, builder: _buildLines);

  Widget _buildLines(BuildContext context, Widget? child) {
    final current = widget.current;
    final proposed = widget.proposed;
    final previous = _previous;
    final dismissed = _dismissed;
    final accepting = _accept.value < 1;
    final acceptT = SzMotion.enter.transform(_accept.value);
    final dismissT = SzMotion.exit.transform(_dismiss.value);
    final showProposal = proposed != null && !sameRouteLine(proposed, current);

    final lines = [
      if (previous != null && accepting) _fadingRoute(previous, acceptT),
      if (current != null) _currentLine(current, accepting ? acceptT : 1),
      // objazd przyjęty: przerywana linia akcentu przechodzi w ciągłą jasną (przenikanie)
      if (current != null && accepting) _proposedLine(current.line.map(_ll).toList(), 1 - acceptT),
      ...widget.obstructionLines,
      if (showProposal) _proposedLine(_proposalPoints(proposed), 1),
      if (dismissed != null && _dismiss.value < 1) _proposedLine(dismissed.line.map(_ll).toList(), 1 - dismissT),
    ];

    // Trasa bez punktów (np. ucięta do zera) wywróciłaby warstwę linii: pomijamy ją.
    return PolylineLayer(polylines: lines.where((line) => line.points.isNotEmpty).toList());
  }

  List<LatLng> _proposalPoints(RouteVM proposed) {
    if (_draw.value >= 1) return proposed.line.map(_ll).toList();

    return _measured(proposed).leading(SzMotion.enter.transform(_draw.value));
  }

  /// Trasa bieżąca; [opacity] < 1 tylko w trakcie przejścia „Jadę objazdem”.
  Polyline _currentLine(RouteVM route, double opacity) => Polyline(
    points: route.line.map(_ll).toList(),
    strokeWidth: MapLineStyle.currentWidth,
    color: _withOpacity(SzColors.primaryButton, opacity),
    borderStrokeWidth: MapLineStyle.currentBorder,
    borderColor: _withOpacity(SzColors.background, opacity),
    strokeCap: StrokeCap.round,
    strokeJoin: StrokeJoin.round,
  );

  /// Stara trasa: krycie 1→0, kolor → `textDim`.
  Polyline _fadingRoute(RouteVM route, double t) => Polyline(
    points: route.line.map(_ll).toList(),
    strokeWidth: MapLineStyle.currentWidth,
    color: _withOpacity(Color.lerp(SzColors.primaryButton, SzColors.textDim, t) ?? SzColors.textDim, 1 - t),
    borderStrokeWidth: MapLineStyle.currentBorder,
    borderColor: _withOpacity(SzColors.background, 1 - t),
    strokeCap: StrokeCap.round,
    strokeJoin: StrokeJoin.round,
  );

  Polyline _proposedLine(List<LatLng> points, double opacity) => Polyline(
    points: points,
    strokeWidth: MapLineStyle.proposedWidth,
    color: _withOpacity(SzColors.accent, opacity),
    borderStrokeWidth: MapLineStyle.proposedBorder,
    borderColor: _withOpacity(SzColors.background, opacity),
    pattern: StrokePattern.dashed(segments: MapLineStyle.proposedDash),
    strokeCap: StrokeCap.butt,
    strokeJoin: StrokeJoin.round,
  );

  /// Kolor z kryciem; przy pełnym kryciu dokładnie token (testy porównują kolory wprost).
  static Color _withOpacity(Color c, double opacity) => opacity >= 1 ? c : c.withValues(alpha: c.a * opacity);
}
