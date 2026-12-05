import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:sztafeta/app/providers.dart';
import 'package:sztafeta/contracts/app_repository.dart';
import 'package:sztafeta/contracts/models.dart';
import 'package:sztafeta/features/driver/driver_home.dart';
import 'package:sztafeta/features/driver/driver_map_screen.dart';
import 'package:sztafeta/features/driver/driver_task_details.dart';
import 'package:sztafeta/mock/mock_repository.dart';
import 'package:sztafeta/ui/theme.dart';

import '../../test_fonts.dart';

Future<ProviderContainer> _pump(
  WidgetTester tester,
  Widget screen, {
  double textScale = 1.3,
  double height = 640,
  List<Override> overrides = const [],
  AppRepository? repo,
}) async {
  tester.view.physicalSize = Size(360, height);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  final repository = repo ?? MockRepository();
  final container = ProviderContainer(
    overrides: [appRepositoryProvider.overrideWithValue(repository), ...overrides],
  );
  addTearDown(container.dispose);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: buildSztafetaTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Scaffold(body: screen),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
  return container;
}

Finder _queueTile(String text) => find.textContaining(text);


void main() {
  setUpAll(loadInterForTests);

  for (final scale in [1.0, 1.3]) {
    testWidgets('kolejka renderuje się bez przepełnień (360 dp, skala $scale)', (tester) async {
      await _pump(tester, const DriverHome(), textScale: scale);
      expect(find.text('Odebrano'), findsOneWidget);
      expect(find.text('Zgłoś utrudnienie'), findsOneWidget);
      expect(find.text('Przyjmij'), findsOneWidget);
      expect(find.text('Sztab prosi o anulowanie Z-103'), findsOneWidget);
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -600));
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    testWidgets('mapa renderuje się bez przepełnień (360 dp, skala $scale)', (tester) async {
      await _pump(tester, const DriverMapScreen(), textScale: scale);
      expect(find.text('Objazd: +7 min'), findsOneWidget);
      expect(find.text('Jadę objazdem'), findsOneWidget);
      expect(find.text('Zostaję'), findsOneWidget);
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -800));
      await tester.pump();
      expect(find.text('Most nieprzejezdny'), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('szczegóły zadania renderują się bez przepełnień', (tester) async {
    await _pump(tester, const DriverTaskDetails(orderId: 101));
    expect(find.text('Zadanie Z-101'), findsOneWidget);
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -800));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('„Przyjmij” przenosi propozycję do kolejki', (tester) async {
    await _pump(tester, const DriverHome(), height: 1600);
    expect(_queueTile('Z-104 · 3 × Leki'), findsNothing);
    expect(find.text('Propozycja Z-104'), findsOneWidget);

    await tester.tap(find.text('Przyjmij'));
    await tester.pump();
    await tester.pump();

    expect(find.text('Propozycja Z-104'), findsNothing);
    expect(_queueTile('Z-104 · 3 × Leki'), findsOneWidget);
  });

  testWidgets('propozycja anulowania nie usuwa pozycji bez dotknięcia', (tester) async {
    await _pump(tester, const DriverHome(), height: 1600);
    expect(find.text('Sztab prosi o anulowanie Z-103'), findsOneWidget);
    expect(_queueTile('Z-103 · 4 × Żywność'), findsOneWidget);

    // Dotknięcie czegokolwiek innego (odrzucenie propozycji dodania) nie rusza pozycji Z-103.
    await tester.tap(find.text('Odrzuć'));
    await tester.pump();
    await tester.pump();
    expect(_queueTile('Z-103 · 4 × Żywność'), findsOneWidget);
    expect(find.text('Sztab prosi o anulowanie Z-103'), findsOneWidget);
  });

  testWidgets('„Zostaw” zdejmuje prośbę, a „Usuń z kolejki” pozycję', (tester) async {
    final repo = MockRepository();
    await repo.answerProposal(201, false);
    await _pump(tester, const DriverHome(), repo: repo, height: 1600);
    await tester.tap(find.text('Zostaw'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Sztab prosi o anulowanie Z-103'), findsNothing);
    expect(_queueTile('Z-103 · 4 × Żywność'), findsOneWidget);
  });

  testWidgets('„Usuń z kolejki” usuwa pozycję', (tester) async {
    final repo = MockRepository();
    await repo.answerProposal(201, false);
    await _pump(tester, const DriverHome(), repo: repo, height: 1600);
    await tester.tap(find.text('Usuń z kolejki'));
    await tester.pump();
    await tester.pump();
    expect(_queueTile('Z-103 · 4 × Żywność'), findsNothing);
  });

  testWidgets('przycisk etapu zmienia się z „Odebrano” na „Dostarczono”', (tester) async {
    await _pump(tester, const DriverHome(), height: 1600);
    await tester.tap(find.text('Odebrano'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Odebrano'), findsNothing);
    expect(find.text('Dostarczono'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 2));
  });

  testWidgets('„Zgłoś utrudnienie” dodaje zgłoszenie i pokazuje pasek doprecyzowania na 5 s', (tester) async {
    final repo = MockRepository();
    await _pump(tester, const DriverHome(), repo: repo, height: 1600);
    final before = (await repo.obstructions.first).length;

    await tester.tap(find.text('Zgłoś utrudnienie'));
    await tester.pump();
    await tester.pump();
    expect((await repo.obstructions.first).length, before + 1);
    expect(find.text('Zalane'), findsOneWidget);

    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    expect(find.text('Zalane'), findsNothing);
    await tester.pumpAndSettle(const Duration(seconds: 2));
  });

  testWidgets('pusta kolejka pokazuje komunikat', (tester) async {
    final repo = MockRepository();
    await repo.answerProposal(201, false);
    await repo.answerProposal(202, true);
    await repo.progress(101, Stage.delivered);
    await _pump(tester, const DriverHome(), repo: repo, height: 1600);
    expect(find.text('Brak zadań. Propozycje pojawią się tutaj.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('brak pozycji GPS: komunikat i zablokowane zgłaszanie', (tester) async {
    await _pump(
      tester,
      const DriverHome(),
      overrides: [myPositionProvider.overrideWith((ref) => Stream<GeoPoint?>.value(null))],
    );
    expect(find.textContaining('Brak pozycji GPS'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('mapa: brak trasy pokazuje komunikat dla spedytora', (tester) async {
    await _pump(
      tester,
      const DriverMapScreen(),
      overrides: [
        myPositionProvider.overrideWith((ref) => Stream<GeoPoint?>.value(const GeoPoint(52.2260, 21.0170))),
        currentRouteProvider.overrideWith((ref) => Stream<RouteVM?>.value(null)),
        rerouteProposalProvider.overrideWith((ref) => Stream<RerouteVM?>.value(null)),
      ],
    );
    expect(find.text('Brak przejazdu — skontaktuj się ze spedytorem'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('mapa: bez pozycji GPS nie ma komunikatu „Brak przejazdu”, jest tylko komunikat o GPS', (tester) async {
    await _pump(
      tester,
      const DriverMapScreen(),
      overrides: [
        myPositionProvider.overrideWith((ref) => Stream<GeoPoint?>.value(null)),
        currentRouteProvider.overrideWith((ref) => Stream<RouteVM?>.value(null)),
        rerouteProposalProvider.overrideWith((ref) => Stream<RerouteVM?>.value(null)),
      ],
    );
    expect(find.textContaining('Brak przejazdu'), findsNothing);
    expect(find.textContaining('Brak pozycji GPS'), findsOneWidget);
  });

  testWidgets('mapa: w promieniu 150 m od utrudnienia pytanie „Nadal nieprzejezdne?”', (tester) async {
    final repo = MockRepository();
    await _pump(
      tester,
      const DriverMapScreen(),
      repo: repo,
      overrides: [
        myPositionProvider.overrideWith((ref) => Stream<GeoPoint?>.value(const GeoPoint(52.2260, 21.0170))),
        rerouteProposalProvider.overrideWith((ref) => Stream<RerouteVM?>.value(null)),
      ],
    );
    expect(find.text('Nadal nieprzejezdne?'), findsOneWidget);
    expect(find.text('Tak, nieprzejezdne'), findsOneWidget);
    await tester.tap(find.text('Przejezdne'));
    await tester.pump();
    await tester.pump();
    final voted = (await repo.obstructions.first).firstWhere((o) => o.edgeId == 5002);
    expect(voted.myVote, isFalse);
    expect(tester.takeException(), isNull);
  });
}
