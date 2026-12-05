import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sztafeta/app/providers.dart';
import 'package:sztafeta/contracts/models.dart';
import 'package:sztafeta/features/warehouse/inventory_screen.dart';
import 'package:sztafeta/features/warehouse/pickups_screen.dart';
import 'package:sztafeta/features/warehouse/warehouse_home.dart';
import 'package:sztafeta/mock/mock_repository.dart';
import 'package:sztafeta/ui/theme.dart';

import '../../test_fonts.dart';

class _SpyRepo extends MockRepository {
  final writes = <(Product, int)>[];

  @override
  Future<void> setStock(Product product, int qty) {
    writes.add((product, qty));
    return super.setStock(product, qty);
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

  testWidgets('Mój magazyn: render, baner sztabu i jeden zapis po serii „+”', (tester) async {
    final repo = _SpyRepo();
    await _pump(tester, repo, const WarehouseHome());
    expect(find.text('Mój magazyn'), findsOneWidget);
    expect(find.text('Czeka na łączność ze sztabem'), findsWidgets);
    final plus = find.byIcon(Icons.add).first;
    for (var i = 0; i < 3; i++) {
      await tester.tap(plus);
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(repo.writes, isEmpty);
    expect(find.text('43'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    expect(repo.writes, [(Product.water, 43)]);
    expect(tester.takeException(), isNull);
    await _unmount(tester);
  });

  testWidgets('Inwentaryzacja: produkt, wartość, Zapisz', (tester) async {
    final repo = _SpyRepo();
    await _pump(tester, repo, const InventoryScreen());
    await tester.tap(find.text('Leki'));
    await tester.pump();
    await tester.tap(find.text('7'));
    await tester.tap(find.text('5'));
    await tester.pump();
    await tester.tap(find.text('Zapisz'));
    await tester.pump();
    await tester.pump();
    expect(repo.writes, [(Product.meds, 75)]);
    expect(find.text('Zapisane.'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _unmount(tester);
  });

  testWidgets('Do wydania: lista zleceń bez przepełnień', (tester) async {
    await _pump(tester, _SpyRepo(), const PickupsScreen());
    expect(find.text('Do wydania'), findsOneWidget);
    expect(find.text('W drodze po odbiór'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _unmount(tester);
  });
}
