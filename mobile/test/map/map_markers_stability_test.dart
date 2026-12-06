// Znaczniki miejsc stoją w miejscu: moja pozycja (kropka) jadąca obok punktu ani po trasie nie
// przesuwa punktów, ich etykiet ani znaczników trasy.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:sztafeta/contracts/models.dart';
import 'package:sztafeta/map/map.dart';
import 'package:sztafeta/routing/routing.dart';

import '../test_fonts.dart';

const _praga = GeoPoint(52.2487, 21.0540);
const _wola = GeoPoint(52.2300, 20.9840);

SiteVM _site(int id, GeoPoint pos) => SiteVM(
  id: id,
  kind: SiteKind.warehouse,
  name: 'Punkt $id',
  pos: pos,
  avail: Availability.open,
  info: InfoVM(at: DateTime(2026, 1, 1), authorLabel: 'sztab', via: Via.sim),
);

List<Marker> _markers(WidgetTester tester) => tester.widget<MarkerLayer>(find.byType(MarkerLayer)).markers;

Marker _siteMarker(WidgetTester tester, int id) => _markers(tester).firstWhere((m) => m.key == ValueKey('site-$id'));

MapLabelSlot _siteLabel(WidgetTester tester, int id) =>
    tester.widget<SiteMarker>(find.byWidgetPredicate((w) => w is SiteMarker && w.site.id == id)).labelSlot;

void main() {
  late RoadGraph graph;

  setUpAll(() async {
    await loadInterForTests();
    graph = RoadGraph.load(await File('../data/graph/warszawa.szg').readAsBytes());
  });

  Future<void> pumpMap(WidgetTester tester, {required List<SiteVM> sites, RouteVM? route, GeoPoint? me}) async {
    await tester.pumpWidget(
      MaterialApp(
        home: SztafetaMap(
          graph: graph,
          base: MapBase.schematic,
          sites: sites,
          currentRoute: route,
          myPosition: me,
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('kropka mojej pozycji na punkcie i obok niego nie przesuwa znacznika punktu', (tester) async {
    await tester.binding.setSurfaceSize(const Size(412, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final route = graph.routeBetween(_praga, _wola)!.toRouteVM();
    final target = _site(1, route.line.last);
    final truePoint = LatLng(target.pos.lat, target.pos.lon);

    // Kierowca dojeżdża do celu: kolejne pozycje coraz bliżej, na końcu dokładnie na punkcie.
    final n = route.line.length;
    for (final me in [route.line[n - 4], route.line[n - 3], route.line[n - 2], route.line.last]) {
      await pumpMap(tester, sites: [target], route: route, me: me);

      expect(_siteMarker(tester, 1).point, truePoint, reason: 'pozycja kierowcy: ${me.lat}, ${me.lon}');
    }
  });

  testWidgets('etykieta punktu zostaje na miejscu, gdy kropka przejeżdża pod znacznikiem', (tester) async {
    await tester.binding.setSurfaceSize(const Size(412, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final site = _site(1, _praga);
    await pumpMap(tester, sites: [site]);
    final alone = _siteLabel(tester, 1);
    expect(alone, MapLabelSlot.below);

    // Kropka tuż pod znacznikiem, w miejscu płytki etykiety (kilkanaście metrów na południe).
    for (final dLat in [0.0, -0.0001, -0.0002, -0.0004]) {
      await pumpMap(tester, sites: [site], me: GeoPoint(_praga.lat + dLat, _praga.lon));

      expect(_siteLabel(tester, 1), alone, reason: 'przesunięcie kropki: $dLat');
    }
  });

  testWidgets('początek trasy (moja pozycja) nie ma osobnego znacznika, cel ma', (tester) async {
    await tester.binding.setSurfaceSize(const Size(412, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final route = graph.routeBetween(_praga, _wola)!.toRouteVM();
    await pumpMap(tester, sites: const [], route: route, me: route.line.first);

    final ends = tester.widgetList<RouteEndMarker>(find.byType(RouteEndMarker)).toList();
    expect(ends.map((e) => e.end), [RouteEnd.destination]);
    final endMarker = _markers(tester).firstWhere((m) => m.child is RouteEndMarker);
    expect(endMarker.point, LatLng(route.line.last.lat, route.line.last.lon));
  });
}
