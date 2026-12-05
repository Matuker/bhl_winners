// M10: start aplikacji — stos produkcyjny na magazynie w pamięci i przełącznik MOCK.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sztafeta/app/app.dart';
import 'package:sztafeta/app/boot.dart';
import 'package:sztafeta/app/providers.dart';
import 'package:sztafeta/contracts/models.dart';
import 'package:sztafeta/domain/domain.dart';
import 'package:sztafeta/mock/mock_repository.dart';

import '../test_fonts.dart';

void main() {
  setUpAll(loadInterForTests);

  test('(f) MOCK=true daje MockRepository i mock tożsamości; bez niego LiveRepository', () async {
    final mock = await bootApp(mock: true, mockRole: Role.driver);
    expect(mock.stack, isNull);
    final c1 = ProviderContainer(overrides: mock.overrides);
    addTearDown(c1.dispose);
    expect(c1.read(appRepositoryProvider), isA<MockRepository>());
    expect(c1.read(identityServiceProvider), isA<MockIdentityService>());
    expect(c1.read(appStackProvider), isNull);

    final live = await bootApp(inMemory: true, loadGraph: false, useGps: false, startEngine: false, repositoryTick: null,
        transports: (d, l) => const []);
    addTearDown(live.dispose);
    final c2 = ProviderContainer(overrides: live.overrides);
    addTearDown(c2.dispose);
    expect(c2.read(appRepositoryProvider), isA<LiveRepository>());
    expect(c2.read(appRepositoryProvider), same(live.stack!.repository));
    expect(c2.read(identityServiceProvider), same(live.stack!.identity));
  });

  testWidgets('(e) aplikacja startuje z LiveRepository na magazynie w pamięci i pokazuje ekran aktywacji', (tester) async {
    final boot = await tester.runAsync(() => bootApp(
          inMemory: true,
          loadGraph: false,
          useGps: false,
          startEngine: false,
          repositoryTick: null,
          transports: (d, l) => const [],
        ));
    final stack = boot!.stack!;
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(ProviderScope(overrides: boot.overrides, child: const SztafetaApp()));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(stack.repository, isA<LiveRepository>());
    expect(find.text('Mieszkaniec · bez nadanej roli'), findsOneWidget);
    expect(find.textContaining('Serwer:'), findsOneWidget);

    await tester.tap(find.byTooltip('Aktywacja urządzenia'));
    await tester.pumpAndSettle();
    expect(find.text('Aktywacja urządzenia'), findsWidgets);
    expect(find.text(stack.identity.deviceCode), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(boot.dispose);
  });
}
