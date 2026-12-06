// Znaczniki nad podkładem mapy (docs/plan-ui-mobile.md §3.3, decyzje D7 i D11): cel trasy,
// punkty pomocy, utrudnienia i moja pozycja. Symbole punktów pomocy nie nachodzą na siebie ani na
// utrudnienia: przy bieżącym zoomie rozsuwają się o najmniejszą potrzebną odległość.
// Etykiety (wiek informacji) leżą na płytkach i też nie nachodzą na siebie: pod znacznikiem,
// przy kolizji nad nim, w ostateczności bez etykiety (wiek pokazuje wtedy karta po dotknięciu).
// Moja pozycja niczego nie przesuwa: kropka jest rysowana na wierzchu, a miejsca i ich etykiety
// stoją tam, gdzie stały, także gdy kierowca rusza spod punktu albo do niego dojeżdża.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../contracts/models.dart';
import '../ui/age_tag.dart';
import '../ui/labels.dart';
import '../ui/tokens.dart';

/// Miejsce etykiety znacznika.
enum MapLabelSlot { below, above, hidden }

/// Koniec trasy: odbiór albo cel.
enum RouteEnd { pickup, destination }

/// Zoom, od którego etykieta punktu pokazuje też słowo stanu (D11).
const double stateWordZoom = 15;

/// Etykieta do rozmieszczenia: punkt zaczepienia (px), promień symbolu i liczba linii płytki.
typedef MapLabelRequest = ({Offset anchor, double radius, int lines});

/// Symbol znacznika do rozsuwania: środek (px) i promień.
typedef MapSymbol = ({Offset center, double radius});

/// Odstęp między rozsuniętymi symbolami: zostawia miejsce na glif stanu wystający z rogu kręgu.
const double _symbolGap = SzSpace.s8;

/// Liczba przebiegów rozsuwania: wystarcza dla skupisk kilku punktów, a koszt zostaje znikomy.
const int _separationPasses = 4;

/// Rozsuwa nachodzące na siebie symbole [movable] (punkty pomocy) w pikselach bieżącego zoomu:
/// para odsuwa się wzdłuż osi łączącej środki, każdy o połowę brakującej odległości. Symbole
/// [fixed] (utrudnienia) zostają na miejscu, a ruchomy odsuwa się od nich sam.
/// Zwraca nowe środki w kolejności [movable]; symbole bez kolizji zostają tam, gdzie były.
List<Offset> separateMapSymbols(List<MapSymbol> movable, List<MapSymbol> fixed) {
  final centers = [for (final s in movable) s.center];
  for (var pass = 0; pass < _separationPasses; pass++) {
    var moved = false;
    for (var i = 0; i < centers.length; i++) {
      for (var j = i + 1; j < centers.length; j++) {
        final push = _separation(centers[i], movable[i].radius, centers[j], movable[j].radius);
        if (push == Offset.zero) continue;
        centers[i] -= push / 2;
        centers[j] += push / 2;
        moved = true;
      }
      for (final f in fixed) {
        final push = _separation(f.center, f.radius, centers[i], movable[i].radius);
        if (push == Offset.zero) continue;
        centers[i] += push;
        moved = true;
      }
    }
    if (!moved) break;
  }

  return centers;
}

/// O ile przesunąć symbol [b] od [a], żeby się nie stykały; zero, gdy już się nie stykają.
Offset _separation(Offset a, double radiusA, Offset b, double radiusB) {
  final delta = b - a;
  final distance = delta.distance;
  final needed = radiusA + radiusB + _symbolGap;
  if (distance >= needed) return Offset.zero;
  // Ten sam punkt: rozsuwamy w poziomie, żeby układ był powtarzalny.
  final direction = distance == 0 ? const Offset(1, 0) : delta / distance;

  return direction * (needed - distance);
}

/// Wymiary płytek etykiet. Szerokość do wykrywania kolizji jest szacunkiem typowego „12 min · mesh”.
abstract final class MapLabelSize {
  static const double maxWidth = 184;
  static const double estimatedWidth = 136;
  static const double lineHeight = 20;
  static const double gap = SzSpace.s4;

  /// Odstęp płytki od krawędzi widoku mapy.
  static const double edgeMargin = SzSpace.s4;

  static double height(int lines) => lines * lineHeight + 2 * SzSpace.s4;
}

/// Rozmieszcza etykiety w kolejności priorytetu: pod znacznikiem, a gdy płytka zachodzi na inną
/// płytkę albo znacznik — nad nim; gdy i tam koliduje — bez etykiety. [obstacles] to symbole
/// wszystkich znaczników (także tych z etykietami). [textScaler] powiększa szacowaną płytkę
/// razem z tekstem (skala czcionki systemu). Etykieta bez linii nie zajmuje miejsca.
/// [viewport] (px bieżącego zoomu) dosuwa płytki przy krawędzi do środka ([mapLabelShift]).
List<MapLabelSlot> placeMapLabels(
  List<MapLabelRequest> labels,
  List<Rect> obstacles, {
  TextScaler textScaler = TextScaler.noScaling,
  Rect? viewport,
}) {
  final taken = [...obstacles];

  return [for (final label in labels) _placeLabel(label, taken, textScaler, viewport)];
}

/// Poziome przesunięcie płytki etykiety (px), żeby nie wychodziła poza [viewport]. Liczone dla
/// największej szerokości płytki, więc obejmuje też etykiety szersze od szacunku.
double mapLabelShift(Offset anchor, Rect? viewport) {
  if (viewport == null) return 0;

  final half = MapLabelSize.maxWidth / 2;
  final left = viewport.left + MapLabelSize.edgeMargin;
  final right = viewport.right - MapLabelSize.edgeMargin;
  if (right - left < MapLabelSize.maxWidth) return 0;
  if (anchor.dx - half < left) return left - (anchor.dx - half);
  if (anchor.dx + half > right) return right - (anchor.dx + half);

  return 0;
}

MapLabelSlot _placeLabel(MapLabelRequest label, List<Rect> taken, TextScaler textScaler, Rect? viewport) {
  if (label.lines <= 0) return MapLabelSlot.hidden;

  for (final slot in const [MapLabelSlot.below, MapLabelSlot.above]) {
    final rect = _labelRect(label, slot, textScaler).translate(mapLabelShift(label.anchor, viewport), 0);
    if (!taken.any(rect.overlaps)) {
      taken.add(rect);

      return slot;
    }
  }

  return MapLabelSlot.hidden;
}

Rect _labelRect(MapLabelRequest label, MapLabelSlot slot, TextScaler textScaler) {
  final height = textScaler.scale(label.lines * MapLabelSize.lineHeight) + 2 * SzSpace.s4;
  final width = math.min(textScaler.scale(MapLabelSize.estimatedWidth), MapLabelSize.maxWidth);
  final offset = label.radius + MapLabelSize.gap;
  final top = slot == MapLabelSlot.below ? label.anchor.dy + offset : label.anchor.dy - offset - height;

  return Rect.fromLTWH(label.anchor.dx - width / 2, top, width, height);
}

LatLng _ll(GeoPoint p) => LatLng(p.lat, p.lon);

/// Warstwa znaczników nad trasami: cel trasy, punkty pomocy, utrudnienia, moja pozycja.
/// Rozsuwanie symboli i rozmieszczenie etykiet liczy w pikselach bieżącego zoomu (przesuwanie
/// mapy go nie zmienia, zmiana zoomu tak) i tylko z tego, co stoi w miejscu: moja pozycja do
/// niego nie wchodzi, więc jej ruch nie przestawia punktów ani etykiet.
class MapMarkersLayer extends StatelessWidget {
  const MapMarkersLayer({
    super.key,
    this.sites = const [],
    this.obstructions = const [],
    this.route,
    this.myPosition,
    this.onSiteTap,
    this.onObstructionTap,
  });

  final List<SiteVM> sites;
  final List<ObstructionVM> obstructions;

  /// Trasa od mojej pozycji do bieżącego celu: oznaczamy jej koniec (początek to moja pozycja).
  final RouteVM? route;
  final GeoPoint? myPosition;
  final ValueChanged<SiteVM>? onSiteTap;
  final ValueChanged<ObstructionVM>? onObstructionTap;

  /// Cel trasy bliżej niż tyle pikseli od punktu pomocy nie dostaje osobnego znacznika
  /// (punkt na końcu trasy już go oznacza).
  static const double _endClearance = SzSize.marker;

  @override
  Widget build(BuildContext context) {
    final camera = MapCamera.of(context);
    final showStateWord = camera.zoom >= stateWordZoom;
    final me = myPosition;
    final truePx = [for (final s in sites) camera.projectAtZoom(_ll(s.pos))];
    final obstructionPx = [for (final o in obstructions) camera.projectAtZoom(_ll(o.pos))];
    final sitePx = separateMapSymbols(
      [for (final px in truePx) (center: px, radius: SzSize.marker / 2)],
      [for (final px in obstructionPx) (center: px, radius: ObstructionMarker.size / 2)],
    );
    final ends = _visibleEnds(camera, truePx);

    // Priorytet etykiet: utrudnienia (bezpieczeństwo), potem punkty pomocy.
    final slots = placeMapLabels(
      [
        for (final px in obstructionPx) (anchor: px, radius: ObstructionMarker.size / 2, lines: 1),
        for (var i = 0; i < sites.length; i++)
          (anchor: sitePx[i], radius: SzSize.marker / 2, lines: SiteMarker.labelLines(sites[i], showStateWord)),
      ],
      [
        for (final px in obstructionPx) Rect.fromCircle(center: px, radius: ObstructionMarker.size / 2),
        for (final px in sitePx) Rect.fromCircle(center: px, radius: SzSize.marker / 2),
        for (final end in ends) Rect.fromCircle(center: camera.projectAtZoom(end.$2), radius: RouteEndMarker.size / 2),
      ],
      textScaler: MediaQuery.textScalerOf(context),
      viewport: camera.pixelBounds,
    );

    return MarkerLayer(
      markers: [
        for (final (end, point) in ends)
          Marker(
            point: point,
            width: RouteEndMarker.size,
            height: RouteEndMarker.size,
            child: RouteEndMarker(end: end),
          ),
        for (var i = 0; i < sites.length; i++)
          Marker(
            key: ValueKey('site-${sites[i].id}'),
            point: sitePx[i] == truePx[i] ? _ll(sites[i].pos) : camera.unprojectAtZoom(sitePx[i]),
            width: SzSize.touch,
            height: SzSize.touch,
            child: SiteMarker(
              site: sites[i],
              onTap: _siteTap(sites[i]),
              labelSlot: slots[obstructions.length + i],
              labelShift: mapLabelShift(sitePx[i], camera.pixelBounds),
              showStateWord: showStateWord,
            ),
          ),
        for (var i = 0; i < obstructions.length; i++)
          Marker(
            key: ValueKey('obstruction-${obstructions[i].edgeId}'),
            point: _ll(obstructions[i].pos),
            width: SzSize.touch,
            height: SzSize.touch,
            child: ObstructionMarker(
              obstruction: obstructions[i],
              onTap: _obstructionTap(obstructions[i]),
              labelSlot: slots[i],
              labelShift: mapLabelShift(obstructionPx[i], camera.pixelBounds),
            ),
          ),
        if (me != null)
          Marker(
            point: _ll(me),
            width: MyPositionMarker.size,
            height: MyPositionMarker.size,
            child: const MyPositionMarker(),
          ),
      ],
    );
  }

  /// Cel trasy, o ile nie pokrywa się z punktem pomocy. Początek trasy to moja pozycja: oznacza
  /// go kropka, a osobny znacznik przeskakiwałby za nią przy każdym przeliczeniu trasy.
  List<(RouteEnd, LatLng)> _visibleEnds(MapCamera camera, List<Offset> sitePx) {
    final line = route?.line ?? const <GeoPoint>[];
    if (line.length < 2) return const [];

    final end = line.last;
    final endPx = camera.projectAtZoom(_ll(end));
    if (sitePx.any((s) => (s - endPx).distance < _endClearance)) return const [];

    return [(RouteEnd.destination, _ll(end))];
  }

  VoidCallback? _siteTap(SiteVM site) {
    final tap = onSiteTap;

    return tap == null ? null : () => tap(site);
  }

  VoidCallback? _obstructionTap(ObstructionVM obstruction) {
    final tap = onObstructionTap;

    return tap == null ? null : () => tap(obstruction);
  }
}

/// Znacznik punktu pomocy (D11): krąg z ikoną rodzaju, pierścień w kolorze stanu i glif stanu
/// w rogu (inny kształt dla każdego stanu, więc kolor nie jest jedynym nośnikiem). Pod spodem
/// wiek informacji na płytce, od zoomu [stateWordZoom] także słowo stanu. Zmiana stanu (D7):
/// przejście [SzMotion.normal] i jednorazowy pierścień akcentu przez [SzMotion.highlight].
class SiteMarker extends StatefulWidget {
  const SiteMarker({
    super.key,
    required this.site,
    this.onTap,
    this.labelSlot = MapLabelSlot.below,
    this.labelShift = 0,
    this.showStateWord = false,
  });

  final SiteVM site;
  final VoidCallback? onTap;
  final MapLabelSlot labelSlot;

  /// Poziome przesunięcie płytki etykiety przy krawędzi mapy ([mapLabelShift]).
  final double labelShift;

  /// Słowo stanu w etykiecie (od zoomu [stateWordZoom]).
  final bool showStateWord;

  /// Grubość pierścienia stanu.
  static const double ring = 3;

  /// Liczba linii płytki etykiety (do rozmieszczania).
  static int labelLines(SiteVM site, bool showStateWord) {
    final info = site.info;
    if (info == null) return showStateWord ? 1 : 0;
    final stale = ageBandFor(DateTime.now().difference(info.at)) == AgeBand.stale;

    return 1 + (showStateWord ? 1 : 0) + (stale ? 1 : 0);
  }

  @override
  State<SiteMarker> createState() => _SiteMarkerState();
}

class _SiteMarkerState extends State<SiteMarker> with SingleTickerProviderStateMixin {
  static const double _kindIcon = 22;
  static const double _highlightInset = 6;
  static const double _highlightHold = 0.6;

  /// Pierścień akcentu po zmianie stanu: w spoczynku wygaszony (wartość 1).
  late final AnimationController _highlight = AnimationController(vsync: this, duration: SzMotion.highlight, value: 1);
  late final Animation<double> _highlightOpacity = ReverseAnimation(
    CurvedAnimation(
      parent: _highlight,
      curve: const Interval(_highlightHold, 1, curve: SzMotion.exit),
    ),
  );

  @override
  void didUpdateWidget(SiteMarker old) {
    super.didUpdateWidget(old);
    if (old.site.id == widget.site.id && old.site.avail != widget.site.avail) _highlight.forward(from: 0);
  }

  @override
  void dispose() {
    _highlight.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final site = widget.site;
    final color = availabilityColor(site.avail);
    final info = site.info;
    final showLabel = info != null || widget.showStateWord;
    final onTap = widget.onTap;

    final marker = Semantics(
      label: '${site.name}, ${availabilityLabel(site.avail)}',
      button: onTap != null,
      child: _MarkerFrame(
        symbolSize: SzSize.marker,
        labelSlot: showLabel ? widget.labelSlot : MapLabelSlot.hidden,
        labelShift: widget.labelShift,
        label: _LabelPlate(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.showStateWord)
                Text(availabilityLabel(site.avail), style: SzText.labelStrong.copyWith(color: color)),
              if (info != null) AgeTag.fromInfo(info),
            ],
          ),
        ),
        symbol: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              child: TweenAnimationBuilder<Color?>(
                tween: ColorTween(end: color),
                duration: SzMotion.normal,
                curve: SzMotion.enter,
                builder: _buildRing,
                child: Icon(siteKindIcon(site.kind), size: _kindIcon, color: SzColors.text),
              ),
            ),
            Positioned.fill(
              left: -_highlightInset,
              top: -_highlightInset,
              right: -_highlightInset,
              bottom: -_highlightInset,
              child: FadeTransition(
                opacity: _highlightOpacity,
                child: const DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.fromBorderSide(BorderSide(color: SzColors.accent, width: SiteMarker.ring)),
                  ),
                ),
              ),
            ),
            Positioned(
              right: -_StateBadge.overhang,
              bottom: -_StateBadge.overhang,
              child: AnimatedSwitcher(
                duration: SzMotion.normal,
                child: _StateBadge(key: ValueKey(site.avail), avail: site.avail),
              ),
            ),
          ],
        ),
      ),
    );

    return onTap == null ? marker : GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTap, child: marker);
  }

  Widget _buildRing(BuildContext context, Color? ring, Widget? child) => DecoratedBox(
    decoration: BoxDecoration(
      color: SzColors.surfaceRaised,
      shape: BoxShape.circle,
      border: Border.all(color: ring ?? SzColors.textSecondary, width: SiteMarker.ring),
    ),
    child: Center(child: child),
  );
}

/// Glif stanu w rogu znacznika: kształt i ikona różne dla każdego stanu.
class _StateBadge extends StatelessWidget {
  const _StateBadge({super.key, required this.avail});

  final Availability? avail;

  static const double size = 18;
  static const double overhang = 3;
  static const double _icon = 12;
  static const double _outline = 1.5;
  static const Radius _corner = Radius.circular(SzSpace.s4);

  OutlinedBorder _shape() {
    const side = BorderSide(color: SzColors.background, width: _outline);

    return switch (avail) {
      Availability.open => const CircleBorder(side: side),
      Availability.limited => const RoundedRectangleBorder(borderRadius: BorderRadius.all(_corner), side: side),
      Availability.full => const BeveledRectangleBorder(borderRadius: BorderRadius.all(_corner), side: side),
      Availability.closed => const RoundedRectangleBorder(side: side),
      null => const CircleBorder(
        side: BorderSide(color: SzColors.textSecondary, width: _outline),
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final known = avail != null;

    return SizedBox.square(
      dimension: size,
      child: DecoratedBox(
        decoration: ShapeDecoration(color: known ? availabilityColor(avail) : SzColors.background, shape: _shape()),
        child: Icon(availabilityIcon(avail), size: _icon, color: known ? SzColors.background : SzColors.textSecondary),
      ),
    );
  }
}

/// Znacznik utrudnienia: kwadrat z ikoną rodzaju w czerwonej ramce, pod nim płytka z trzema
/// mini-segmentami wiarygodności i wiekiem informacji.
class ObstructionMarker extends StatelessWidget {
  const ObstructionMarker({
    super.key,
    required this.obstruction,
    this.onTap,
    this.labelSlot = MapLabelSlot.below,
    this.labelShift = 0,
  });

  final ObstructionVM obstruction;
  final VoidCallback? onTap;
  final MapLabelSlot labelSlot;

  /// Poziome przesunięcie płytki etykiety przy krawędzi mapy ([mapLabelShift]).
  final double labelShift;

  /// Bok kwadratu znacznika.
  static const double size = 36;
  static const double _frame = 2;

  @override
  Widget build(BuildContext context) {
    final o = obstruction;
    final onTap = this.onTap;
    final marker = Semantics(
      label: '${obstructionKindLabel(o.kind)}, ${credibilityLabel(o.level)}',
      button: onTap != null,
      child: _MarkerFrame(
        symbolSize: size,
        labelSlot: labelSlot,
        labelShift: labelShift,
        label: _LabelPlate(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _CredibilitySegments(level: o.level),
              const SizedBox(width: SzSpace.s8),
              Flexible(child: AgeTag.fromInfo(o.info)),
            ],
          ),
        ),
        symbol: DecoratedBox(
          decoration: BoxDecoration(
            color: SzColors.surfaceRaised,
            borderRadius: SzRadius.smallAll,
            border: Border.all(color: SzColors.critical, width: _frame),
          ),
          child: Icon(obstructionKindIcon(o.kind), size: SzSize.iconSmall, color: SzColors.critical),
        ),
      ),
    );

    return onTap == null ? marker : GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTap, child: marker);
  }
}

/// Trzy mini-segmenty wiarygodności (jak `CredibilityBar`, bez słowa).
class _CredibilitySegments extends StatelessWidget {
  const _CredibilitySegments({required this.level});

  final CredibilityLevel level;

  static const double _width = 10;
  static const double _height = 4;
  static const Radius _corner = Radius.circular(1);

  @override
  Widget build(BuildContext context) {
    final filled = credibilitySegments(level);

    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: SzSpace.s4 / 2,
      children: [
        for (var i = 0; i < 3; i++)
          Container(
            width: _width,
            height: _height,
            decoration: BoxDecoration(
              color: i < filled ? SzColors.text : null,
              borderRadius: const BorderRadius.all(_corner),
              border: Border.all(color: i < filled ? SzColors.text : SzColors.textDim),
            ),
          ),
      ],
    );
  }
}

/// Moja pozycja: kropka akcentu z jasnym pierścieniem i statyczną aureolą (bez pulsowania).
class MyPositionMarker extends StatelessWidget {
  const MyPositionMarker({super.key});

  /// Średnica aureoli.
  static const double size = 40;
  static const double _dot = 18;
  static const double _ring = 3;
  static const double _haloOpacity = 0.16;
  static final Color _halo = SzColors.accent.withValues(alpha: _haloOpacity);

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Moja pozycja',
      child: Center(
        child: Container(
          width: size,
          height: size,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: _halo, shape: BoxShape.circle),
          child: Container(
            width: _dot + 2 * _ring,
            height: _dot + 2 * _ring,
            decoration: BoxDecoration(
              color: SzColors.accent,
              shape: BoxShape.circle,
              border: Border.all(color: SzColors.text, width: _ring),
            ),
          ),
        ),
      ),
    );
  }
}

/// Koniec trasy: jasny kwadrat z ikoną odbioru albo celu.
class RouteEndMarker extends StatelessWidget {
  const RouteEndMarker({super.key, required this.end});

  final RouteEnd end;

  static const double size = 24;
  static const double _icon = 16;
  static const double _outline = 2;

  @override
  Widget build(BuildContext context) {
    final pickup = end == RouteEnd.pickup;

    return Semantics(
      label: pickup ? 'Odbiór' : 'Cel',
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: SzColors.primaryButton,
          borderRadius: SzRadius.smallAll,
          border: Border.all(color: SzColors.background, width: _outline),
        ),
        child: Icon(
          pickup ? Icons.inventory_2_outlined : Icons.flag_outlined,
          size: _icon,
          color: SzColors.onPrimaryButton,
        ),
      ),
    );
  }
}

/// Ramka znacznika: symbol na środku celu dotyku [SzSize.touch], etykieta pod nim albo nad nim
/// (poza ramką, bez przycinania).
class _MarkerFrame extends StatelessWidget {
  const _MarkerFrame({
    required this.symbolSize,
    required this.symbol,
    required this.label,
    required this.labelSlot,
    this.labelShift = 0,
  });

  final double symbolSize;
  final Widget symbol;
  final Widget label;
  final MapLabelSlot labelSlot;
  final double labelShift;

  @override
  Widget build(BuildContext context) {
    final edge = SzSize.touch / 2 + symbolSize / 2 + MapLabelSize.gap;
    final below = labelSlot == MapLabelSlot.below;

    return Stack(
      clipBehavior: Clip.none,
      children: [
        Center(
          child: SizedBox.square(dimension: symbolSize, child: symbol),
        ),
        if (labelSlot != MapLabelSlot.hidden)
          Positioned(
            left: (SzSize.touch - MapLabelSize.maxWidth) / 2 + labelShift,
            width: MapLabelSize.maxWidth,
            top: below ? edge : null,
            bottom: below ? null : edge,
            child: Align(alignment: below ? Alignment.topCenter : Alignment.bottomCenter, child: label),
          ),
      ],
    );
  }
}

/// Płytka pod etykietą znacznika: nieprzezroczysta w 88% ([SzColors.scrim]), bez ramki.
/// Inna niż `MapPlate` z ui/ (płytki sterowania nad mapą: odcień raised i ramka).
class _LabelPlate extends StatelessWidget {
  const _LabelPlate({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(color: SzColors.scrim, borderRadius: SzRadius.smallAll),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: SzSpace.s8, vertical: SzSpace.s4),
        child: child,
      ),
    );
  }
}
