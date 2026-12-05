import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sztafeta/app/providers.dart';
import 'package:sztafeta/contracts/models.dart';
import 'package:sztafeta/features/facility/facility_home.dart';
import 'package:sztafeta/features/facility/my_needs_screen.dart';
import 'package:sztafeta/features/facility/report_need_screen.dart';
import 'package:sztafeta/mock/mock_repository.dart';
import 'package:sztafeta/ui/theme.dart';

import '../../test_fonts.dart';

class _SpyRepo extends MockRepository {
  final needs = <({Product product, int qty, int lastsMin, bool lifeThreat})>[];
  final statuses = <Availability>[];
  final confirmations = <int>[];

  @override
  Future<void> reportNeed({
    required Product product,
    required int qty,
    required int lastsMin,
    bool lifeThreat = false,
    int ratePerH = 0,
    String note = '',
  }) {
    needs.add((product: product, qty: qty, lastsMin: lastsMin, lifeThreat: lifeThreat));
    return super.reportNeed(product: product, qty: qty, lastsMin: lastsMin, lifeThreat: lifeThreat, note: note);
  }

  @override
  Future<void> setMyStatus(Availability avail, List<Product> lacking, String note, {int? freePlaces}) {
    statuses.add(avail);
    return super.setMyStatus(avail, lacking, note, freePlaces: freePlaces);
  }

  @override
  Future<void> confirmDelivery(int orderId, {required int qtyReceived, int lastsMin = 0}) {
    confirmations.add(orderId);
    return super.confirmDelivery(orderId, qtyReceived: qtyReceived, lastsMin: lastsMin);
  }
}

Future<void> _pump(WidgetTester tester, _SpyRepo repo, Widget screen) async {
  tester.view.physicalSize = const Size(360, 780);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [appRepositoryProvider.overrideWithValue(repo)],
      child: MaterialApp(
        theme: buildSztafetaTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.3)),
          child: child!,
        ),
        home: Scaffold(body: screen),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}

Future<void> _unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
}

void main() {
  setUpAll(loadInterForTests);

  testWidgets('Moja placówka: render bez przepełnień i zmiana stanu jednym dotknięciem', (tester) async {
    final repo = _SpyRepo();
    await _pump(tester, repo, const FacilityHome());
    expect(find.text('Moja placówka'), findsOneWidget);
    expect(find.text('Aktualny stan'), findsOneWidget);
    await tester.tap(find.text('Zamknięte'));
    await tester.pump();
    expect(repo.statuses, [Availability.closed]);
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -600));
    await tester.pump();
    expect(tester.takeException(), isNull);
    await _unmount(tester);
  });

  testWidgets('Zgłoś potrzebę: 3 dotknięcia wywołują reportNeed z wartościami domyślnymi', (tester) async {
    final repo = _SpyRepo();
    await _pump(tester, repo, const ReportNeedScreen());
    await tester.tap(find.text('Woda'));
    await tester.pump();
    await tester.tap(find.text('6 h'));
    await tester.pump();
    await tester.scrollUntilVisible(find.text('Wysoka'), 200, scrollable: find.byType(Scrollable).first); // 360 min = wysoka
    await tester.tap(find.text('Wyślij'));
    await tester.pump();
    await tester.pump();
    expect(repo.needs, [(product: Product.water, qty: 4, lastsMin: 360, lifeThreat: false)]);
    expect(find.text('Zapisane.'), findsOneWidget);
    expect(find.text('Wyślemy, gdy pojawi się łączność.'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _unmount(tester);
  });

  testWidgets('Zgłoś potrzebę: Wyślij nieaktywne bez „na ile wystarczy”', (tester) async {
    final repo = _SpyRepo();
    await _pump(tester, repo, const ReportNeedScreen());
    await tester.tap(find.text('Leki'));
    await tester.pump();
    await tester.tap(find.text('Wyślij'));
    await tester.pump();
    expect(repo.needs, isEmpty);
    await _unmount(tester);
  });

  testWidgets('Moje zgłoszenia: oś stanu, odliczanie i potwierdzenie odbioru', (tester) async {
    final repo = _SpyRepo();
    await _pump(tester, repo, const MyNeedsScreen());
    expect(find.text('Moje zgłoszenia'), findsOneWidget);
    expect(find.text('Dotarło do sztabu'), findsWidgets);
    await tester.ensureVisible(find.text('Potwierdź odbiór'));
    await tester.pump();
    await tester.tap(find.text('Potwierdź odbiór'));
    await tester.pump();
    expect(repo.confirmations, [101]);
    expect(tester.takeException(), isNull);
    await _unmount(tester);
  });
}
