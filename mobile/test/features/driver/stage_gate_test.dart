// „Odebrano” i „Dostarczono” przy włączonej symulacji jazdy (×20) działają dopiero na miejscu:
// przy magazynie (odbiór) albo przy placówce (dostawa). Bez symulacji przycisk działa jak dotąd.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:sztafeta/app/position.dart';
import 'package:sztafeta/app/providers.dart';
import 'package:sztafeta/contracts/models.dart';
import 'package:sztafeta/features/driver/driver_home.dart';
import 'package:sztafeta/features/driver/stage_gate.dart';
import 'package:sztafeta/mock/mock_repository.dart';
import 'package:sztafeta/routing/routing.dart';
import 'package:sztafeta/ui/ui.dart';

import '../../test_fonts.dart';

const _warehouse = SiteRef(id: 10, name: 'W1 Odolany', pos: GeoPoint(52.2200, 20.9600));
const _hospital = SiteRef(id: 1, name: 'Szpital Praski', pos: GeoPoint(52.2540, 21.0350));
const _farAway = GeoPoint(52.2318, 21.0060);

/// Koniec trasy do magazynu: najbliższy węzeł drogi, kilkadziesiąt metrów od bramy.
const _roadByWarehouse = GeoPoint(52.2212, 20.9606);

QueueItemVM _item(QueueStage stage) => QueueItemVM(
  orderId: 31,
  product: Product.water,
  qty: 1,
  from: _warehouse,
  to: _hospital,
  deadline: DateTime(2026, 12, 6, 12),
  urgency: Urgency.high,
  stage: stage,
  info: InfoVM(at: DateTime(2026, 12, 6, 6), authorLabel: 'sztab', via: Via.server),
);

RouteVM _routeTo(GeoPoint end) => RouteVM(line: [_farAway, end], seconds: 600, meters: 4000);

void main() {
  setUpAll(loadInterForTests);

  group('stageGate', () {
    test('bez symulacji przycisk jest zawsze dostępny', () {
      final gate = stageGate(item: _item(QueueStage.confirmed), simulation: false, position: _farAway, route: null);

      expect(gate.open, isTrue);
    });

    test('symulacja, kierowca daleko od magazynu: „Odebrano” zamknięte, cel i odległość znane', () {
      final gate = stageGate(
        item: _item(QueueStage.confirmed),
        simulation: true,
        position: _farAway,
        route: _routeTo(_roadByWarehouse),
      );

      expect(gate.open, isFalse);
      expect(gate.target.id, _warehouse.id);
      expect(gate.metersLeft, greaterThan(3000));
    });

    test('symulacja, kierowca przy magazynie: „Odebrano” otwarte', () {
      final gate = stageGate(
        item: _item(QueueStage.confirmed),
        simulation: true,
        position: GeoPoint(_warehouse.pos.lat + 0.0003, _warehouse.pos.lon),
        route: null,
      );

      expect(gate.open, isTrue);
    });

    test('symulacja, kierowca na końcu trasy do magazynu (droga obok bramy): „Odebrano” otwarte', () {
      final gate = stageGate(
        item: _item(QueueStage.confirmed),
        simulation: true,
        position: _roadByWarehouse,
        route: _routeTo(_roadByWarehouse),
      );

      expect(gate.open, isTrue);
    });

    test('po odbiorze celem jest placówka: stojąc pod magazynem „Dostarczono” jest zamknięte', () {
      // Tuż po „Odebrano” trasa bywa jeszcze stara (do magazynu): jej koniec nie liczy się jako cel dostawy.
      final gate = stageGate(
        item: _item(QueueStage.pickedUp),
        simulation: true,
        position: _roadByWarehouse,
        route: _routeTo(_roadByWarehouse),
      );

      expect(gate.open, isFalse);
      expect(gate.target.id, _hospital.id);
    });

    test('symulowana jazda po prawdziwej trasie: brama otwiera się dopiero na końcu trasy', () async {
      final graph = RoadGraph.load(await File('../data/graph/warszawa.szg').readAsBytes());
      final route = graph.routeBetween(_farAway, _warehouse.pos)!.toRouteVM();
      final hub = PositionHub(start: _farAway);
      addTearDown(hub.dispose);
      hub.attachRoute(Stream.value(route));
      await Future<void>.delayed(Duration.zero);
      hub.setSimulation(true);

      StageGate gateNow() =>
          stageGate(item: _item(QueueStage.confirmed), simulation: true, position: hub.current, route: route);

      var steps = 0;
      var closedOnTheWay = 0;
      while (steps < 500) {
        final before = hub.current;
        hub.step(const Duration(seconds: 1));
        if (hub.current == before) break; // dojechał: symulacja stoi na końcu trasy
        steps++;
        if (!gateNow().open) closedOnTheWay++;
      }

      expect(steps, greaterThan(5), reason: 'trasa ma kilka kilometrów');
      // W drodze zamknięte (poza ostatnimi krokami tuż przy celu), na końcu otwarte.
      expect(closedOnTheWay, greaterThanOrEqualTo(steps - 2));
      expect(gateNow().open, isTrue);
    });

    test('symulacja bez trasy i daleko od celu: zamknięte', () {
      final gate = stageGate(item: _item(QueueStage.confirmed), simulation: true, position: _farAway, route: null);

      expect(gate.open, isFalse);
    });
  });

  group('kolejka kierowcy', () {
    Future<_Taps> pump(
      WidgetTester tester, {
      required QueueStage stage,
      required bool simulation,
      required GeoPoint position,
      RouteVM? route,
    }) async {
      tester.view.physicalSize = const Size(360, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final repo = _Taps();
      final overrides = <Override>[
        appRepositoryProvider.overrideWithValue(repo),
        queueProvider.overrideWith((ref) => Stream.value([_item(stage)])),
        proposalsProvider.overrideWith((ref) => Stream.value(const <ProposalVM>[])),
        syncStatusProvider.overrideWith((ref) => Stream.value(SyncStatus(driveSimulation: simulation))),
        myPositionProvider.overrideWith((ref) => Stream.value(position)),
        currentRouteProvider.overrideWith((ref) => Stream.value(route)),
      ];
      await tester.pumpWidget(
        ProviderScope(
          overrides: overrides,
          child: MaterialApp(
            theme: buildSztafetaTheme(),
            home: const Scaffold(body: DriverHome()),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      return repo;
    }

    BigActionButton stageButton(WidgetTester tester, String label) =>
        tester.widget<BigActionButton>(find.widgetWithText(BigActionButton, label));

    testWidgets('symulacja, daleko od magazynu: „Odebrano” wyłączone, podpowiedź mówi dokąd dojechać', (tester) async {
      final repo = await pump(
        tester,
        stage: QueueStage.confirmed,
        simulation: true,
        position: _farAway,
        route: _routeTo(_roadByWarehouse),
      );

      expect(stageButton(tester, 'Odebrano').onPressed, isNull);
      expect(find.textContaining('po dojechaniu'), findsOneWidget);
      expect(find.textContaining('W1 Odolany'), findsWidgets);

      // Dwadzieścia dotknięć nic nie zmienia.
      for (var i = 0; i < 20; i++) {
        await tester.tap(find.text('Odebrano'), warnIfMissed: false);
      }
      await tester.pump();
      expect(repo.progressCalls, isEmpty);
    });

    testWidgets('symulacja, na miejscu: „Odebrano” działa', (tester) async {
      final repo = await pump(
        tester,
        stage: QueueStage.confirmed,
        simulation: true,
        position: _roadByWarehouse,
        route: _routeTo(_roadByWarehouse),
      );

      expect(find.textContaining('po dojechaniu'), findsNothing);
      await tester.tap(find.text('Odebrano'));
      await tester.pump();

      expect(repo.progressCalls, [(31, Stage.pickedUp)]);
      await tester.pumpAndSettle(const Duration(seconds: 3));
    });

    testWidgets('symulacja, po odbiorze daleko od placówki: „Dostarczono” wyłączone', (tester) async {
      final repo = await pump(
        tester,
        stage: QueueStage.pickedUp,
        simulation: true,
        position: _roadByWarehouse,
        route: _routeTo(_hospital.pos),
      );

      expect(stageButton(tester, 'Dostarczono').onPressed, isNull);
      expect(find.textContaining('Szpital Praski'), findsWidgets);
      await tester.tap(find.text('Dostarczono'), warnIfMissed: false);
      await tester.pump();
      expect(repo.progressCalls, isEmpty);
    });

    testWidgets('bez symulacji: „Odebrano” działa z dowolnego miejsca (jak dotąd)', (tester) async {
      final repo = await pump(
        tester,
        stage: QueueStage.confirmed,
        simulation: false,
        position: _farAway,
        route: _routeTo(_roadByWarehouse),
      );

      expect(find.textContaining('po dojechaniu'), findsNothing);
      await tester.tap(find.text('Odebrano'));
      await tester.pump();

      expect(repo.progressCalls, [(31, Stage.pickedUp)]);
      await tester.pumpAndSettle(const Duration(seconds: 3));
    });
  });
}

/// Repozytorium wzorcowe, które zapisuje wywołania `progress`.
class _Taps extends MockRepository {
  final List<(int, Stage)> progressCalls = [];

  @override
  Future<void> progress(int orderId, Stage stage) async => progressCalls.add((orderId, stage));
}
