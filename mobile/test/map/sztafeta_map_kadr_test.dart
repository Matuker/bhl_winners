import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sztafeta/contracts/models.dart';
import 'package:sztafeta/map/map.dart';
import 'package:sztafeta/routing/routing.dart';

const _praga = GeoPoint(52.2487, 21.0540);
const _wola = GeoPoint(52.2300, 20.9840);
const _ursynow = GeoPoint(52.1500, 21.0500);

void main() {
  late RoadGraph graph;
  late RouteVM a;
  late RouteVM b;

  setUpAll(() async {
    graph = RoadGraph.load(await File('../data/graph/warszawa.szg').readAsBytes());
    a = graph.routeBetween(_praga, _wola)!.toRouteVM();
    b = graph.routeBetween(_praga, _ursynow)!.toRouteVM();
  });

  Future<MapController> pump(WidgetTester t, {RouteVM? route, GeoPoint? pos, MapController? c}) async {
    final ctrl = c ?? MapController();
    await t.pumpWidget(
      MaterialApp(home: SztafetaMap(graph: graph, controller: ctrl, currentRoute: route, myPosition: pos)),
    );
    await t.pump();
    await t.pump();
    return ctrl;
  }

  testWidgets('zmiana trasy przesuwa kadr na nową trasę', (t) async {
    await t.binding.setSurfaceSize(const Size(412, 800));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final c = await pump(t, route: a);
    final before = c.camera.center;
    await pump(t, route: b, c: c);
    await t.pump();
    expect(c.camera.center, isNot(before));
  });

  testWidgets('zmiana samej pozycji nie rusza kadru', (t) async {
    await t.binding.setSurfaceSize(const Size(412, 800));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final c = await pump(t, route: a, pos: _praga);
    final before = c.camera.center;
    await pump(t, route: a, pos: _wola, c: c);
    await t.pump();
    expect(c.camera.center, before);
  });

  testWidgets('kadr przesunięty przez użytkownika zostaje po zmianie trasy', (t) async {
    await t.binding.setSurfaceSize(const Size(412, 800));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final c = await pump(t, route: a);
    await t.drag(find.byType(FlutterMap), const Offset(60, 40));
    await t.pump();
    final moved = c.camera.center;
    await pump(t, route: b, c: c);
    await t.pump();
    expect(c.camera.center, moved);
  });
}
