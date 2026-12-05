// M6 z perspektywy specyfikacji (06 §6 „Mapy offline”, §7 „Warstwy nad podkładem”, 07 §5):
// wygląd warstw mapy bez porównań z plikami wzorcowymi.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:sztafeta/contracts/models.dart';
import 'package:sztafeta/map/map.dart';
import 'package:sztafeta/map/sztafeta_map.dart' as mp show obstructionKindIcon;
import 'package:sztafeta/routing/routing.dart';
import 'package:sztafeta/ui/labels.dart';
import 'package:sztafeta/ui/tokens.dart';

import '../test_fonts.dart';

const _a = GeoPoint(52.2318, 21.0060);
const _b = GeoPoint(52.2520, 21.0550);

InfoVM _info({DateTime? at}) => InfoVM(at: at ?? DateTime.now().subtract(const Duration(minutes: 12)), authorLabel: 'sztab', via: Via.nearby);

ObstructionVM _obs(RoadGraph g, int e, CredibilityLevel level, double c) => ObstructionVM(
      edgeId: e,
      kind: ObstructionKind.flooded,
      pos: g.edgeLine(e).first,
      line: g.edgeLine(e),
      credibility: c,
      level: level,
      confirmations: 2,
      expiresAt: DateTime.now().add(const Duration(hours: 1)),
      blocksRouting: true,
      info: _info(),
    );

void main() {
  late RoadGraph g;
  late RouteResult route;

  setUpAll(() async {
    await loadInterForTests();
    g = RoadGraph.load(await File('assets/map/warszawa.szg').readAsBytes());
    route = g.routeBetween(_a, _b)!;
  });

  Future<void> pump(WidgetTester tester, SztafetaMap map) async {
    await tester.binding.setSurfaceSize(const Size(412, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SizedBox(width: 412, height: 800, child: map))));
    await tester.pump();
    await tester.pump();
  }

  List<Polyline> allPolylines(WidgetTester tester) =>
      [for (final l in tester.widgetList<PolylineLayer>(find.byType(PolylineLayer))) ...l.polylines];

  group('trasy (06 §7)', () {
    testWidgets('trasa bieżąca: gruba linia ciągła; proponowany objazd: linia PRZERYWANA w kolorze akcentu', (tester) async {
      final current = route.toRouteVM();
      final blocked = route.edgeIds[route.edgeIds.length ~/ 2];
      final detour = g.routeBetween(_a, _b, blocked: {blocked})!.toRouteVM();
      await pump(tester, SztafetaMap(graph: g, currentRoute: current, proposedRoute: detour));
      final lines = allPolylines(tester);
      final cur = lines.firstWhere((p) => p.points.length == current.line.length && p.pattern == const StrokePattern.solid());
      final prop = lines.firstWhere((p) => p.points.length == detour.line.length && p.pattern.segments != null);
      expect(prop.color, SzColors.accent);
      expect(cur.color, isNot(SzColors.accent));
      expect(cur.strokeWidth, greaterThanOrEqualTo(prop.strokeWidth), reason: 'bieżąca jest „gruba”');
      expect(cur.strokeWidth, greaterThanOrEqualTo(5));
    });

    testWidgets('bez proponowanego objazdu nie ma linii przerywanej trasy', (tester) async {
      await pump(tester, SztafetaMap(graph: g, currentRoute: route.toRouteVM()));
      expect(allPolylines(tester).where((p) => p.pattern.segments != null), isEmpty);
    });
  });

  group('utrudnienia: wiarygodność w linii (06 §4: niepotwierdzone = przerywana, potwierdzone = ciągła)', () {
    testWidgets('potwierdzone rysowane linią ciągłą, niepotwierdzone przerywaną', (tester) async {
      final e1 = route.edgeIds[3], e2 = route.edgeIds[route.edgeIds.length - 4];
      await pump(tester, SztafetaMap(graph: g, obstructions: [
        _obs(g, e1, CredibilityLevel.confirmed, 0.9),
        _obs(g, e2, CredibilityLevel.unconfirmed, 0.5),
      ]));
      final lines = allPolylines(tester);
      expect(lines, hasLength(2));
      final byLevel = {for (final p in lines) p.pattern.segments == null: p};
      expect(byLevel.containsKey(true), isTrue, reason: 'potwierdzone: linia ciągła');
      expect(byLevel.containsKey(false), isTrue, reason: 'niepotwierdzone: linia przerywana');
    });

    testWidgets('każdy rodzaj utrudnienia ma inną ikonę (kształt, nie tylko kolor)', (tester) async {
      final icons = {for (final k in ObstructionKind.values) mp.obstructionKindIcon(k).codePoint};
      expect(icons.length, ObstructionKind.values.length);
    });
  });

  group('punkty pomocy (06 §7)', () {
    test('kształt ikony różny dla każdego rodzaju punktu', () {
      final icons = {for (final k in SiteKind.values) siteKindIcon(k).codePoint};
      expect(icons.length, SiteKind.values.length);
    });

    testWidgets('znacznik punktu niesie nazwę dostępności w opisie dla czytnika ekranu (nie tylko kolor)', (tester) async {
      final site = SiteVM(
          id: 1, kind: SiteKind.hospital, name: 'Szpital Praski', pos: _a, avail: Availability.full, info: _info());
      await pump(tester, SztafetaMap(graph: g, sites: [site]));
      expect(find.bySemanticsLabel(RegExp('Szpital Praski.*${availabilityLabel(Availability.full)}')), findsOneWidget);
    });

    testWidgets('znacznik punktu ma etykietę wieku informacji (ikona rodzaju + kolor dostępności + etykieta wieku)', (tester) async {
      final site = SiteVM(
          id: 1,
          kind: SiteKind.hospital,
          name: 'Szpital Praski',
          pos: _a,
          avail: Availability.open,
          info: _info(at: DateTime.now().subtract(const Duration(minutes: 12))));
      await pump(tester, SztafetaMap(graph: g, sites: [site]));
      expect(find.textContaining('12 min'), findsWidgets,
          reason: 'spec 06 §7: punkty pomocy na mapie mają etykietę wieku; znacznik jej nie rysuje');
    });
  });

  group('offline (06 §6)', () {
    testWidgets('podkład schematyczny nie używa kafli sieciowych (brak TileLayer)', (tester) async {
      await pump(tester, SztafetaMap(graph: g));
      expect(find.byType(TileLayer), findsNothing);
    });

    test('kod mapy nie odwołuje się do żadnego adresu w internecie', () {
      for (final f in Directory('lib/map').listSync().whereType<File>().where((f) => f.path.endsWith('.dart'))) {
        for (final line in f.readAsLinesSync()) {
          final code = line.split('//').first;
          expect(code.contains('http://') || code.contains('https://'), isFalse, reason: '${f.path}: $line');
        }
      }
    });

    test('wbudowany plik kafli istnieje, a źródło to zasób aplikacji', () {
      expect(File('assets/map/warszawa.pmtiles').existsSync(), isTrue);
      expect(File('assets/map/warszawa.szg').existsSync(), isTrue);
    });
  });

  group('kadr początkowy', () {
    testWidgets('bez treści mapa pokazuje cały bbox grafu bez wyjątków; z trasą mieści jej oba końce', (tester) async {
      await pump(tester, SztafetaMap(graph: g));
      expect(tester.takeException(), isNull);
      final c = MapController();
      await pump(tester, SztafetaMap(graph: g, currentRoute: route.toRouteVM(), controller: c));
      final cam = c.camera;
      for (final p in [route.line.first, route.line.last]) {
        expect(cam.visibleBounds.contains(LatLng(p.lat, p.lon)), isTrue);
      }
    });
  });
}
