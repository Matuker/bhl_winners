// M11 z perspektywy specyfikacji (06 §5.3-5.4, 07 §6 „Mapa”): baner objazdu u kierowcy,
// jedno dotknięcie na decyzję, czytelność przy 360 dp.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:sztafeta/app/providers.dart';
import 'package:sztafeta/contracts/models.dart';
import 'package:sztafeta/features/driver/driver_map_screen.dart';
import 'package:sztafeta/features/driver/driver_widgets.dart' show ChoiceButton;
import 'package:sztafeta/features/driver/reroute/reroute_decision.dart';
import 'package:sztafeta/map/sztafeta_map.dart';
import 'package:sztafeta/mock/mock_repository.dart';
import 'package:sztafeta/routing/road_graph.dart';
import 'package:sztafeta/ui/theme.dart';

import '../../test_fonts.dart';
import '../support.dart';

RerouteVM _reroute({int minutes = 4, int n = 2, String avoids = 'zablokowany most'}) => RerouteVM(
      addedMinutes: minutes,
      avoids: avoids,
      obstruction: ObstructionVM(
        edgeId: 1,
        kind: ObstructionKind.bridgeOut,
        pos: const GeoPoint(52.24, 21.03),
        credibility: 0.75,
        level: CredibilityLevel.probable,
        confirmations: n,
        expiresAt: DateTime.utc(2030),
        blocksRouting: true,
        info: InfoVM(at: DateTime.utc(2026, 12, 5, 10, 0), authorLabel: 'K3', via: Via.nearby),
      ),
      newRoute: const RouteVM(line: [GeoPoint(52.23, 21.0), GeoPoint(52.25, 21.05)], seconds: 600, meters: 5000),
      oldRoute: const RouteVM(line: [GeoPoint(52.23, 21.0), GeoPoint(52.25, 21.05)], seconds: 360, meters: 4000),
    );

Future<void> _pump(WidgetTester tester, Widget child,
    {double scale = 1.0, Size size = const Size(360, 640), List<Override> overrides = const []}) async {
  tester.view.physicalSize = size;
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

  group('baner objazdu: treść ze specyfikacji (06 §5.3)', () {
    testWidgets('„Objazd: +N min”, co omija, ilu zgłaszających, wiek, dwa przyciski', (tester) async {
      await _pump(
        tester,
        RerouteDecision(reroute: _reroute(minutes: 4, n: 2), now: DateTime.utc(2026, 12, 5, 10, 3), onAnswer: (_) {}),
      );
      expect(find.text('Objazd: +4 min'), findsOneWidget);
      expect(find.textContaining('zablokowany most'), findsOneWidget);
      expect(find.textContaining('2 osoby'), findsOneWidget);
      expect(find.textContaining('sprzed 3 min'), findsOneWidget);
      expect(find.text('Jadę objazdem'), findsOneWidget);
      expect(find.text('Zostaję'), findsOneWidget);
    });
  });

  group('baner objazdu: dotknięcia i czytelność', () {
    for (final scale in [1.0, 1.3, 2.0]) {
      testWidgets('360 dp, skala $scale: bez przepełnień, oba przyciski w całości na ekranie i ≥ 48 dp', (tester) async {
        await _pump(
          tester,
          SingleChildScrollView(
            child: RerouteDecision(
              reroute: _reroute(minutes: 12, n: 5, avoids: 'zablokowane odcinki (3)'),
              now: DateTime.utc(2026, 12, 5, 12, 30),
              onAnswer: (_) {},
            ),
          ),
          scale: scale,
        );
        expect(tester.takeException(), isNull);
        for (final label in ['Jadę objazdem', 'Zostaję']) {
          final r = tester.getRect(find.ancestor(of: find.text(label), matching: find.byType(ChoiceButton)).first);
          expect(r.height, greaterThanOrEqualTo(48), reason: '$label: zbyt niski cel dotyku');
          expect(r.width, greaterThanOrEqualTo(48));
          expect(r.left, greaterThanOrEqualTo(0));
          expect(r.right, lessThanOrEqualTo(360));
        }
      });
    }

    testWidgets('jedno dotknięcie = dokładnie jedna odpowiedź, każdy przycisk niesie właściwą wartość', (tester) async {
      final answers = <bool>[];
      await _pump(tester, RerouteDecision(reroute: _reroute(), onAnswer: answers.add));
      await tester.tap(find.text('Jadę objazdem'));
      expect(answers, [true]);
      await tester.tap(find.text('Zostaję'));
      expect(answers, [true, false]);
    });

    testWidgets('baner nie wymaga przewijania ani trzeciego dotknięcia: brak dodatkowych przycisków', (tester) async {
      await _pump(tester, RerouteDecision(reroute: _reroute(), onAnswer: (_) {}));
      expect(find.byType(ChoiceButton), findsNWidgets(2));
    });
  });

  group('ekran mapy kierowcy', () {
    late RoadGraph graph;
    setUpAll(() async {
      graph = RoadGraph.load(await File('assets/map/warszawa.szg').readAsBytes());
    });

    List<Override> overrides(RecordingRepository repo) => [
          appRepositoryProvider.overrideWithValue(repo),
          roadGraphProvider.overrideWithValue(graph),
        ];

    testWidgets('proponowany objazd trafia na mapę jako osobna trasa, obok trasy bieżącej', (tester) async {
      final repo = RecordingRepository(MockRepository());
      await _pump(tester, const DriverMapScreen(), scale: 1.3, overrides: overrides(repo));
      final map = tester.widget<SztafetaMap>(find.byType(SztafetaMap));
      expect(map.proposedRoute, isNotNull);
      expect(map.currentRoute, isNotNull);
      expect(identical(map.proposedRoute, map.currentRoute), isFalse);
    });

    testWidgets('baner jest widoczny bez przewijania na 360x640 (skala 1,3), a przyciski w obszarze ekranu', (tester) async {
      final repo = RecordingRepository(MockRepository());
      await _pump(tester, const DriverMapScreen(), scale: 1.3, overrides: overrides(repo));
      for (final label in ['Jadę objazdem', 'Zostaję']) {
        final r = tester.getRect(find.text(label));
        expect(r.top, greaterThanOrEqualTo(0));
        expect(r.bottom, lessThanOrEqualTo(640));
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('„Zostaję” wysyła do repozytorium dokładnie jedną odpowiedź', (tester) async {
      final repo = RecordingRepository(MockRepository());
      await _pump(tester, const DriverMapScreen(), overrides: overrides(repo));
      await tester.tap(find.text('Zostaję'));
      await tester.pump();
      expect(repo.writes.where((w) => w == 'answerReroute'), hasLength(1));
    });
  });
}
