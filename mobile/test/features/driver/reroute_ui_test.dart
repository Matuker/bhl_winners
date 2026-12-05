// M11: interfejs propozycji objazdu u kierowcy (spec 06 §5, 07 §6).

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:sztafeta/app/providers.dart';
import 'package:sztafeta/contracts/models.dart';
import 'package:sztafeta/features/driver/driver_map_screen.dart';
import 'package:sztafeta/features/driver/reroute/reroute_decision.dart';
import 'package:sztafeta/map/sztafeta_map.dart';
import 'package:sztafeta/mock/mock_repository.dart';
import 'package:sztafeta/routing/road_graph.dart';
import 'package:sztafeta/ui/theme.dart';

import '../../test_fonts.dart';
import '../support.dart';

RerouteVM _reroute({int confirmations = 2}) => RerouteVM(
      addedMinutes: 4,
      avoids: 'zablokowany most',
      obstruction: ObstructionVM(
        edgeId: 1,
        kind: ObstructionKind.bridgeOut,
        pos: const GeoPoint(52.24, 21.03),
        credibility: 0.75,
        level: CredibilityLevel.probable,
        confirmations: confirmations,
        expiresAt: DateTime.utc(2030),
        blocksRouting: true,
        info: InfoVM(at: DateTime.utc(2026, 12, 5, 10, 0), authorLabel: 'K3', via: Via.nearby),
      ),
      newRoute: const RouteVM(line: [GeoPoint(52.23, 21.0), GeoPoint(52.25, 21.05)], seconds: 600, meters: 5000),
      oldRoute: const RouteVM(line: [GeoPoint(52.23, 21.0), GeoPoint(52.25, 21.05)], seconds: 360, meters: 4000),
    );

Future<void> _pumpApp(WidgetTester tester, Widget child, {double scale = 1.3, List<Override> overrides = const []}) async {
  tester.view.physicalSize = const Size(360, 640);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        theme: buildSztafetaTheme(),
        builder: (context, c) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
          child: c!,
        ),
        home: Scaffold(body: child),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}

void main() {
  setUpAll(loadInterForTests);

  group('baner objazdu', () {
    testWidgets('pokazuje różnicę czasu, co omija, wiarygodność i wiek zgłoszenia', (tester) async {
      await _pumpApp(
        tester,
        RerouteDecision(reroute: _reroute(), now: DateTime.utc(2026, 12, 5, 10, 3), onAnswer: (_) {}),
      );
      expect(find.text('Objazd: +4 min'), findsOneWidget);
      expect(find.textContaining('Omija: zablokowany most.'), findsOneWidget);
      expect(find.textContaining('2 osoby'), findsOneWidget);
      expect(find.textContaining('sprzed 3 min'), findsOneWidget);
    });

    test('szczegóły: liczba mnoga zgłoszeń', () {
      final now = DateTime.utc(2026, 12, 5, 10, 3);
      expect(RerouteDecision.detailText(_reroute(confirmations: 1), now), contains('1 osoba'));
      expect(RerouteDecision.detailText(_reroute(confirmations: 5), now), contains('5 osób'));
    });

    for (final scale in [1.0, 1.3]) {
      testWidgets('jedno dotknięcie na odpowiedź, bez przepełnień (360 dp, skala $scale)', (tester) async {
        final answers = <bool>[];
        await _pumpApp(tester, RerouteDecision(reroute: _reroute(), onAnswer: answers.add), scale: scale);
        expect(tester.takeException(), isNull);
        await tester.tap(find.text('Jadę objazdem'));
        await tester.tap(find.text('Zostaję'));
        expect(answers, [true, false]);
      });
    }
  });

  group('ekran mapy kierowcy z komponentem SztafetaMap', () {
    late RoadGraph graph;
    setUpAll(() async {
      graph = RoadGraph.load(await File('assets/map/warszawa.szg').readAsBytes());
    });

    testWidgets('rysuje SztafetaMap, a „Jadę objazdem” wysyła odpowiedź do repozytorium', (tester) async {
      final repo = RecordingRepository(MockRepository());
      await _pumpApp(tester, const DriverMapScreen(), overrides: [
        appRepositoryProvider.overrideWithValue(repo),
        roadGraphProvider.overrideWithValue(graph),
      ]);
      expect(find.byType(SztafetaMap), findsOneWidget);
      expect(find.text('Objazd: +7 min'), findsOneWidget);
      await tester.tap(find.text('Jadę objazdem'));
      await tester.pump();
      expect(repo.writes, contains('answerReroute'));
      expect(tester.takeException(), isNull);
    });

    testWidgets('bez grafu: komunikat zamiast mapy, decyzja o objeździe nadal dostępna', (tester) async {
      await _pumpApp(tester, const DriverMapScreen(), overrides: [
        appRepositoryProvider.overrideWithValue(MockRepository()),
      ]);
      expect(find.byType(SztafetaMap), findsNothing);
      expect(find.textContaining('Mapa offline niedostępna'), findsOneWidget);
      expect(find.text('Jadę objazdem'), findsOneWidget);
    });
  });
}
