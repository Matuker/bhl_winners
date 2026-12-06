// Komponent mapy offline dla ekranów ról (docs/spec/06, sekcje 6-7; docs/spec/07, sekcja 5;
// docs/plan-ui-mobile.md §3). Warstwy nad podkładem są niezależne od podkładu: trasy i utrudnienia
// (route_transition.dart), znaczniki (map_markers.dart).

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:vector_map_tiles_pmtiles/vector_map_tiles_pmtiles.dart';

import '../contracts/models.dart';
import '../routing/road_graph.dart';
import '../ui/tokens.dart';
import 'map_markers.dart';
import 'route_transition.dart';
import 'schematic_layer.dart';
import 'vector_base.dart';

/// Podkład mapy. Domyślnie wektorowy w stylu SZTAFETY (decyzja D1); schematyczny zostaje jako
/// zaślepka ładowania i tryb oszczędny.
enum MapBase { vector, schematic }

LatLng _ll(GeoPoint p) => LatLng(p.lat, p.lon);

/// Mapa offline: podkład, trasy, utrudnienia, punkty pomocy i moja pozycja.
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

  /// Źródło kafli podkładu `vector`; domyślnie wbudowany plik z zasobów (jeden na proces).
  final Future<PmTilesVectorTileProvider> Function()? vectorSource;

  /// Padding początkowego kadru (px).
  final EdgeInsets fitPadding;

  const SztafetaMap({
    super.key,
    required this.graph,
    this.base = MapBase.vector,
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
    this.fitPadding = const EdgeInsets.all(SzSpace.s48),
  });

  @override
  State<SztafetaMap> createState() => _SztafetaMapState();
}

class _SztafetaMapState extends State<SztafetaMap> {
  static const double _minZoom = 10;
  static const double _maxZoom = 18;
  static const double _fitMaxZoom = 15;
  static const double _initialZoom = 12;

  late SchematicIndex _index = SchematicIndex.build(widget.graph);
  Future<PmTilesVectorTileProvider>? _vector;
  MapController? _ownController;

  /// Użytkownik przesunął mapę po ostatnim automatycznym dopasowaniu kadru.
  bool _userMoved = false;

  MapController get _controller => widget.controller ?? (_ownController ??= MapController());

  @override
  void initState() {
    super.initState();
    _prepareVector();
  }

  @override
  void dispose() {
    _ownController?.dispose();
    super.dispose();
  }

  /// Zmiana geometrii trasy przesuwa kadr na nową trasę, o ile użytkownik nie ruszył mapy.
  void _refitToRoutes() {
    final pts = _routePoints();
    if (pts.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _userMoved) return;
      _controller.fitCamera(CameraFit.coordinates(coordinates: pts, padding: widget.fitPadding, maxZoom: _fitMaxZoom));
    });
  }

  @override
  void didUpdateWidget(SztafetaMap old) {
    super.didUpdateWidget(old);
    if (old.graph != widget.graph) _index = SchematicIndex.build(widget.graph);
    if (old.base != widget.base) _prepareVector();
    final current = widget.currentRoute;
    final routesChanged =
        !sameRouteLine(old.currentRoute, current) || !sameRouteLine(old.proposedRoute, widget.proposedRoute);
    // „Jadę objazdem” i „Zostaję” nie ruszają kadru (obie trasy już w nim są): przejście widać w miejscu.
    final accepted = current != null && sameRouteLine(current, old.proposedRoute);
    final dismissed = widget.proposedRoute == null && sameRouteLine(old.currentRoute, current);
    if (routesChanged && !accepted && !dismissed) _refitToRoutes();
  }

  void _prepareVector() {
    if (widget.base != MapBase.vector) return;
    _vector ??= (widget.vectorSource ?? VectorBaseSource.sharedProvider)();
  }

  LatLngBounds get _maxBounds {
    final b = widget.graph.bbox;

    return LatLngBounds(LatLng(b.minLat, b.minLon), LatLng(b.maxLat, b.maxLon));
  }

  List<LatLng> _routePoints() => [...?widget.currentRoute?.line.map(_ll), ...?widget.proposedRoute?.line.map(_ll)];

  /// Początkowy widok dopasowany do treści; bez treści: cały bbox grafu.
  CameraFit _initialFit() {
    final me = widget.myPosition;
    final pts = <LatLng>[
      for (final s in widget.sites) _ll(s.pos),
      for (final o in widget.obstructions) _ll(o.pos),
      if (me != null) _ll(me),
      ..._routePoints(),
    ];
    if (pts.isEmpty) return CameraFit.bounds(bounds: _maxBounds);

    return CameraFit.coordinates(coordinates: pts, padding: widget.fitPadding, maxZoom: _fitMaxZoom);
  }

  @override
  Widget build(BuildContext context) {
    final onMapTap = widget.onMapTap;
    final options = MapOptions(
      initialCenter: _maxBounds.center,
      initialZoom: _initialZoom,
      initialCameraFit: _initialFit(),
      minZoom: _minZoom,
      maxZoom: _maxZoom,
      cameraConstraint: CameraConstraint.containCenter(bounds: _maxBounds),
      backgroundColor: SzColors.background,
      interactionOptions: const InteractionOptions(flags: InteractiveFlag.all & ~InteractiveFlag.rotate),
      onPositionChanged: _onPositionChanged,
      onTap: onMapTap == null ? null : (_, p) => onMapTap(GeoPoint(p.latitude, p.longitude)),
    );

    return FlutterMap(
      key: ValueKey(_controller), // zmiana kontrolera tworzy mapę od nowa (flutter_map nie przepina go sam)
      mapController: _controller,
      options: options,
      children: [
        _baseLayer(),
        RouteOverlay(
          current: widget.currentRoute,
          proposed: widget.proposedRoute,
          obstructionLines: _obstructionLines(),
        ),
        MapMarkersLayer(
          sites: widget.sites,
          obstructions: widget.obstructions,
          route: widget.currentRoute ?? widget.proposedRoute,
          myPosition: widget.myPosition,
          onSiteTap: widget.onSiteTap,
          onObstructionTap: widget.onObstructionTap,
        ),
      ],
    );
  }

  void _onPositionChanged(MapCamera _, bool hasGesture) {
    if (hasGesture) _userMoved = true;
  }

  Widget _baseLayer() {
    final schematic = SchematicBaseLayer(index: _index);
    final vector = _vector;
    if (widget.base == MapBase.schematic || vector == null) return schematic;

    return VectorBaseLayer(
      provider: vector,
      initialProvider: widget.vectorSource == null ? VectorBaseSource.opened : null,
      fallback: schematic,
    );
  }

  /// Odcinki utrudnień: ciągła = potwierdzone, długie kreski = prawdopodobne, krótkie = niepotwierdzone.
  /// Utrudnienie bez geometrii i z odcinkiem spoza grafu (inna wersja grafu) zostaje samym znacznikiem.
  List<Polyline> _obstructionLines() => [
    for (final o in widget.obstructions)
      if (o.line.isNotEmpty || _hasEdge(o.edgeId)) _obstructionLine(o),
  ];

  bool _hasEdge(int edgeId) => edgeId >= 0 && edgeId < widget.graph.edgeCount;

  Polyline _obstructionLine(ObstructionVM o) => Polyline(
    points: (o.line.isNotEmpty ? o.line : widget.graph.edgeLine(o.edgeId)).map(_ll).toList(),
    strokeWidth: MapLineStyle.obstructionWidth,
    color: SzColors.critical,
    borderStrokeWidth: MapLineStyle.obstructionBorder,
    borderColor: SzColors.background,
    pattern: switch (o.level) {
      CredibilityLevel.confirmed => const StrokePattern.solid(),
      CredibilityLevel.probable => StrokePattern.dashed(segments: MapLineStyle.probableDash),
      CredibilityLevel.unconfirmed => StrokePattern.dashed(segments: MapLineStyle.unconfirmedDash),
    },
    strokeCap: StrokeCap.butt,
  );
}
