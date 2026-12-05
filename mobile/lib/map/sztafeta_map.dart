// Komponent mapy offline dla ekranów ról (docs/spec/06, sekcje 6-7; docs/spec/07, sekcja 5).
// Warstwy nad podkładem są niezależne od podkładu: utrudnienia, trasa bieżąca, trasa
// proponowana, punkty pomocy, moja pozycja.

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:vector_map_tiles/vector_map_tiles.dart';
import 'package:vector_map_tiles_pmtiles/vector_map_tiles_pmtiles.dart';

import '../contracts/models.dart';
import '../routing/road_graph.dart';
import '../ui/age_tag.dart';
import '../ui/labels.dart';
import '../ui/tokens.dart';
import 'schematic_layer.dart';
import 'vector_base.dart';

/// Podkład mapy. Domyślnie `schematic` do czasu decyzji człowieka (spec 09, sekcja 9).
enum MapBase { vector, schematic }

LatLng _ll(GeoPoint p) => LatLng(p.lat, p.lon);

class SztafetaMap extends StatefulWidget {
  /// Graf drogowy: źródło podkładu schematycznego i `maxBounds` (bbox grafu).
  final RoadGraph graph;
  final MapBase base;
  final List<SiteVM> sites;
  final List<ObstructionVM> obstructions;

  /// Trasa bieżąca: gruba jasna linia.
  final RouteVM? currentRoute;

  /// Trasa proponowana (objazd): linia przerywana w kolorze akcentu.
  final RouteVM? proposedRoute;
  final GeoPoint? myPosition;
  final ValueChanged<SiteVM>? onSiteTap;
  final ValueChanged<GeoPoint>? onMapTap;

  /// Dotknięcie utrudnienia (np. otwarcie karty z `CredibilityBar`).
  final ValueChanged<ObstructionVM>? onObstructionTap;
  final MapController? controller;

  /// Źródło kafli podkładu `vector`; domyślnie wbudowany plik z zasobów.
  final Future<PmTilesVectorTileProvider> Function()? vectorSource;

  /// Padding początkowego kadru (px).
  final EdgeInsets fitPadding;

  const SztafetaMap({
    super.key,
    required this.graph,
    this.base = MapBase.schematic,
    this.sites = const [],
    this.obstructions = const [],
    this.currentRoute,
    this.proposedRoute,
    this.myPosition,
    this.onSiteTap,
    this.onMapTap,
    this.onObstructionTap,
    this.controller,
    this.vectorSource,
    this.fitPadding = const EdgeInsets.all(48),
  });

  @override
  State<SztafetaMap> createState() => _SztafetaMapState();
}

class _SztafetaMapState extends State<SztafetaMap> {
  SchematicIndex? _index;
  Future<PmTilesVectorTileProvider>? _vector;
  MapController? _ownController;

  /// Użytkownik przesunął mapę po ostatnim automatycznym dopasowaniu kadru.
  bool _userMoved = false;

  MapController get _controller => widget.controller ?? (_ownController ??= MapController());

  @override
  void initState() {
    super.initState();
    _prepare();
  }

  @override
  void dispose() {
    _ownController?.dispose();
    super.dispose();
  }

  static bool _sameLine(RouteVM? a, RouteVM? b) {
    if (identical(a, b)) return true;
    if (a == null || b == null) return false;
    if (a.line.length != b.line.length) return false;
    for (var i = 0; i < a.line.length; i++) {
      if (a.line[i].lat != b.line[i].lat || a.line[i].lon != b.line[i].lon) return false;
    }
    return true;
  }

  /// Zmiana geometrii trasy przesuwa kadr na nową trasę, o ile użytkownik nie ruszył mapy.
  void _refitToRoutes() {
    final pts = <LatLng>[
      if (widget.currentRoute != null) ...widget.currentRoute!.line.map(_ll),
      if (widget.proposedRoute != null) ...widget.proposedRoute!.line.map(_ll),
    ];
    if (pts.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _userMoved) return;
      _controller.fitCamera(CameraFit.coordinates(coordinates: pts, padding: widget.fitPadding, maxZoom: 15));
    });
  }

  @override
  void didUpdateWidget(SztafetaMap old) {
    super.didUpdateWidget(old);
    if (old.graph != widget.graph || old.base != widget.base) _prepare();
    if (!_sameLine(old.currentRoute, widget.currentRoute) || !_sameLine(old.proposedRoute, widget.proposedRoute)) {
      _refitToRoutes();
    }
  }

  void _prepare() {
    if (widget.base == MapBase.schematic) {
      if (_index?.graph != widget.graph) _index = SchematicIndex.build(widget.graph);
    } else {
      _vector ??= (widget.vectorSource ?? VectorBaseSource.openProvider)();
    }
  }

  LatLngBounds get _maxBounds {
    final b = widget.graph.bbox;
    return LatLngBounds(LatLng(b.minLat, b.minLon), LatLng(b.maxLat, b.maxLon));
  }

  /// Początkowy widok dopasowany do treści; bez treści: cały bbox grafu.
  CameraFit _initialFit() {
    final pts = <LatLng>[
      for (final s in widget.sites) _ll(s.pos),
      for (final o in widget.obstructions) _ll(o.pos),
      if (widget.myPosition != null) _ll(widget.myPosition!),
      if (widget.currentRoute != null) ...widget.currentRoute!.line.map(_ll),
      if (widget.proposedRoute != null) ...widget.proposedRoute!.line.map(_ll),
    ];
    if (pts.isEmpty) return CameraFit.bounds(bounds: _maxBounds);
    return CameraFit.coordinates(coordinates: pts, padding: widget.fitPadding, maxZoom: 15);
  }

  @override
  Widget build(BuildContext context) {
    final options = MapOptions(
      initialCenter: _maxBounds.center,
      initialZoom: 12,
      initialCameraFit: _initialFit(),
      minZoom: 10,
      maxZoom: 18,
      cameraConstraint: CameraConstraint.containCenter(bounds: _maxBounds),
      backgroundColor: SzColors.background,
      interactionOptions: const InteractionOptions(flags: InteractiveFlag.all & ~InteractiveFlag.rotate),
      onPositionChanged: (_, hasGesture) {
        if (hasGesture) _userMoved = true;
      },
      onTap: widget.onMapTap == null ? null : (_, p) => widget.onMapTap!(GeoPoint(p.latitude, p.longitude)),
    );
    return FlutterMap(
      key: ValueKey(_controller), // zmiana kontrolera tworzy mapę od nowa (flutter_map nie przepina go sam)
      mapController: _controller,
      options: options,
      children: [
        _baseLayer(),
        ..._routeLayers(),
        ..._obstructionLayers(),
        MarkerLayer(
          markers: [
            for (final s in widget.sites)
              Marker(
                point: _ll(s.pos),
                width: SzSize.touch,
                height: SzSize.touch,
                child: SiteMarker(site: s, onTap: widget.onSiteTap == null ? null : () => widget.onSiteTap!(s)),
              ),
            if (widget.myPosition != null)
              Marker(point: _ll(widget.myPosition!), width: 28, height: 28, child: const MyPositionMarker()),
          ],
        ),
      ],
    );
  }

  Widget _baseLayer() {
    if (widget.base == MapBase.schematic) return SchematicBaseLayer(index: _index!);
    return FutureBuilder<PmTilesVectorTileProvider>(
      future: _vector,
      builder: (context, snap) {
        if (snap.hasError) {
          // bez cichego zamiennika: widoczny komunikat o błędzie podkładu
          return Container(
            color: SzColors.background,
            alignment: Alignment.center,
            padding: const EdgeInsets.all(SzSpace.s24),
            child: Text(
              'Podkład wektorowy niedostępny: ${snap.error}',
              style: SzText.body,
              textAlign: TextAlign.center,
            ),
          );
        }
        if (!snap.hasData) return const ColoredBox(color: SzColors.background, child: SizedBox.expand());
        return VectorTileLayer(
          theme: ProtomapsThemes.darkV4(),
          tileProviders: TileProviders({'protomaps': snap.data!}),
          fileCacheTtl: Duration.zero,
          maximumZoom: 18,
        );
      },
    );
  }

  List<Widget> _routeLayers() => [
    if (widget.currentRoute != null)
      PolylineLayer(
        polylines: [
          Polyline(
            points: widget.currentRoute!.line.map(_ll).toList(),
            strokeWidth: 7,
            color: SzColors.primaryButton,
            borderStrokeWidth: 1.5,
            borderColor: SzColors.background,
            strokeCap: StrokeCap.round,
            strokeJoin: StrokeJoin.round,
          ),
        ],
      ),
    if (widget.proposedRoute != null)
      PolylineLayer(
        polylines: [
          Polyline(
            points: widget.proposedRoute!.line.map(_ll).toList(),
            strokeWidth: 6,
            color: SzColors.accent,
            borderStrokeWidth: 1.5,
            borderColor: SzColors.background,
            pattern: StrokePattern.dashed(segments: [14, 10]),
            strokeCap: StrokeCap.butt,
            strokeJoin: StrokeJoin.round,
          ),
        ],
      ),
  ];

  List<Widget> _obstructionLayers() {
    if (widget.obstructions.isEmpty) return const [];
    return [
      PolylineLayer(
        polylines: [
          for (final o in widget.obstructions)
            Polyline(
              points: (o.line.isNotEmpty ? o.line : widget.graph.edgeLine(o.edgeId)).map(_ll).toList(),
              strokeWidth: 8,
              color: SzColors.critical,
              borderStrokeWidth: 1.5,
              borderColor: SzColors.background,
              // ciągła = potwierdzone; przerywana (krótkie kreski = niepotwierdzone, długie = prawdopodobne)
              pattern: switch (o.level) {
                CredibilityLevel.confirmed => const StrokePattern.solid(),
                CredibilityLevel.probable => StrokePattern.dashed(segments: [16, 6]),
                CredibilityLevel.unconfirmed => StrokePattern.dashed(segments: [6, 8]),
              },
              strokeCap: StrokeCap.butt,
            ),
        ],
      ),
      MarkerLayer(
        markers: [
          for (final o in widget.obstructions)
            Marker(
              point: _ll(o.pos),
              width: SzSize.touch,
              height: SzSize.touch,
              child: ObstructionMarker(
                obstruction: o,
                onTap: widget.onObstructionTap == null ? null : () => widget.onObstructionTap!(o),
              ),
            ),
        ],
      ),
    ];
  }
}

/// Znacznik punktu pomocy: ikona rodzaju w kształcie zależnym od dostępności, kolorowa obwódka
/// i znaczek dostępności w rogu (kolor nigdy nie jest jedynym nośnikiem znaczenia).
class SiteMarker extends StatelessWidget {
  final SiteVM site;
  final VoidCallback? onTap;
  const SiteMarker({super.key, required this.site, this.onTap});

  ShapeBorder _shape(Color c) {
    final side = BorderSide(color: c, width: 2.5);
    return switch (site.avail) {
      Availability.open || null => CircleBorder(side: side),
      Availability.limited => RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: side),
      Availability.full ||
      Availability.closed => BeveledRectangleBorder(borderRadius: BorderRadius.circular(12), side: side),
    };
  }

  @override
  Widget build(BuildContext context) {
    final c = availabilityColor(site.avail);
    return Semantics(
      label: '${site.name}, ${availabilityLabel(site.avail)}',
      button: onTap != null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Center(
          child: SizedBox(
            width: 44,
            height: 44,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: ShapeDecoration(color: SzColors.surface, shape: _shape(c)),
                    child: Icon(siteKindIcon(site.kind), size: 24, color: SzColors.text),
                  ),
                ),
                Positioned(
                  right: -4,
                  bottom: -4,
                  child: Container(
                    width: 20,
                    height: 20,
                    decoration: BoxDecoration(
                      color: SzColors.background,
                      shape: BoxShape.circle,
                      border: Border.all(color: c, width: 1.5),
                    ),
                    child: Icon(availabilityIcon(site.avail), size: 13, color: c),
                  ),
                ),
                // Wiek informacji pod ikoną (nie zasłania jej); szerszy niż znacznik, bez przepełnienia.
                if (site.info != null)
                  Positioned(
                    top: 46,
                    left: -58,
                    width: 160,
                    child: Center(child: AgeTag.fromInfo(site.info!)),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Znacznik utrudnienia: ikona rodzaju w czerwonej obwódce.
class ObstructionMarker extends StatelessWidget {
  final ObstructionVM obstruction;
  final VoidCallback? onTap;
  const ObstructionMarker({super.key, required this.obstruction, this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Center(
        child: Semantics(
          label: 'Wiarygodność: ${credibilityLabel(obstruction.level)}',
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: SzColors.surface,
                  borderRadius: BorderRadius.circular(SzRadius.small),
                  border: Border.all(color: SzColors.critical, width: 2),
                ),
                child: Icon(obstructionKindIcon(obstruction.kind), size: 20, color: SzColors.critical),
              ),
              const SizedBox(height: 3),
              // Segmenty jak w CredibilityBar: wypełnione = poziom wiarygodności (bez tekstu, bo znacznik jest mały).
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < 3; i++) ...[
                    if (i > 0) const SizedBox(width: 2),
                    Container(
                      width: 9,
                      height: 5,
                      decoration: BoxDecoration(
                        color: i < credibilitySegments(obstruction.level) ? SzColors.text : SzColors.surface,
                        borderRadius: BorderRadius.circular(1.5),
                        border: Border.all(color: SzColors.text, width: 1),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Moja pozycja: pełne koło akcentu z jasną obwódką.
class MyPositionMarker extends StatelessWidget {
  const MyPositionMarker({super.key});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Moja pozycja',
      child: Container(
        decoration: BoxDecoration(
          color: SzColors.accent,
          shape: BoxShape.circle,
          border: Border.all(color: SzColors.text, width: 3),
        ),
      ),
    );
  }
}
