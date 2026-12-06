import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sztafeta/app/providers.dart';
import 'package:sztafeta/app/shell.dart';
import 'package:sztafeta/contracts/models.dart';
import 'package:sztafeta/features/connectivity/connectivity_screen.dart';
import 'package:sztafeta/features/connectivity/rejection_labels.dart';

import '../../test_fonts.dart';
import '../support.dart';

void main() {
  setUpAll(loadInterForTests);

  test('etykiety przyczyn odrzucenia', () {
    expect(rejectionLabel('BadSignature'), 'nieważny podpis');
    expect(rejectionLabel('unknown_author'), 'nieznany autor');
    expect(rejectionLabel('nieważny podpis'), 'nieważny podpis');
  });

  test('formatBytes', () {
    expect(formatBytes(512), '512 B');
    expect(formatBytes(18420), '18,0 KB');
  });

  testWidgets('ekran łączności przy 360 dp i skali 1.3 bez przepełnień', (tester) async {
    final env = Env();
    await pumpScreen(tester, const ConnectivityScreen(), env, scaffold: false);
    expect(find.text('Ostatni kontakt z serwerem'), findsOneWidget);
    final list = find.byType(Scrollable).first;
    for (var i = 0; i < 14; i++) {
      await tester.drag(list, const Offset(0, -300));
      await tester.pump();
    }
    expect(find.text('Demo'), findsOneWidget);
    expect(find.text('Adres serwera'), findsOneWidget);
    expect(find.text('Ręczny adres sąsiada (LAN)'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('trzy liczniki, odrzucone i tryb energii', (tester) async {
    final env = Env();
    await pumpScreen(tester, const ConnectivityScreen(), env, scaffold: false, height: 3000);
    expect(find.text('Przed kompresją'), findsOneWidget);
    expect(find.text('Odpowiednik JSON'), findsOneWidget);
    expect(find.text('nieważny podpis: 1'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Tryb energii: Oszczędny'));
    await tester.pump();
    expect(env.repo.writes, contains('setSyncMode'));
  });

  testWidgets('sekcja demo wywołuje metody kontraktu', (tester) async {
    final env = Env();
    await pumpScreen(tester, const ConnectivityScreen(), env, scaffold: false, height: 3000);
    await tester.tap(find.text('Odetnij serwer'));
    await tester.pump();
    await tester.tap(find.text('Zły podpis'));
    await tester.pump();
    await tester.tap(find.text('Symulacja jazdy po trasie (×20)'));
    await tester.pump();
    expect(env.repo.writes, ['setServerCut', 'injectFake', 'setDriveSimulation']);
    expect(find.text('Odrzucono: nieważny podpis: 2'), findsNothing);
    expect(find.text('nieważny podpis: 2'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('przełącznik symulacji jazdy pokazuje stan faktyczny także po ponownym otwarciu ekranu', (tester) async {
    final env = Env();
    await env.repo.setDriveSimulation(true); // włączona wcześniej, ekran otwierany od nowa
    await pumpScreen(tester, const ConnectivityScreen(), env, scaffold: false, height: 3000);

    final row = find.ancestor(of: find.text('Symulacja jazdy po trasie (×20)'), matching: find.byType(InkWell));
    final toggle = tester.widget<Switch>(find.descendant(of: row.first, matching: find.byType(Switch)));
    expect(toggle.value, isTrue);
  });

  testWidgets('baner radia pojawia się, gdy brakuje Bluetooth', (tester) async {
    var opened = <RadioSetting>[];
    await pumpScreen(
      tester,
      const ConnectivityScreen(),
      Env(),
      scaffold: false,
      height: 3000,
      extra: [
        syncStatusProvider.overrideWith(
          (ref) => Stream.value(const SyncStatus(airplaneMode: true, bluetoothOn: false, locationOn: false)),
        ),
        radioSettingsOpenerProvider.overrideWithValue((s) async => opened.add(s)),
      ],
    );
    expect(find.text('Włącz Bluetooth, żeby przekazywać dane'), findsOneWidget);
    await tester.tap(find.text('Włącz lokalizację'));
    expect(opened, [RadioSetting.location]);
  });

  testWidgets('Aktywacja demo zmienia ekran startowy na ekran roli', (tester) async {
    final env = Env();
    await pumpScreen(tester, const Shell(), env, scaffold: false, height: 3000);
    expect(find.text('Mieszkaniec · bez nadanej roli'), findsOneWidget);

    await tester.tap(find.textContaining('Serwer:'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Aktywacja demo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('K3 · Marek Wójcik'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Kierowca K3'), findsWidgets);
    expect(find.text('Mieszkaniec · bez nadanej roli'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Reset urządzenia wraca do mieszkańca po potwierdzeniu', (tester) async {
    final env = Env();
    await env.identityService.activateDemo(env.identityService.demoIdentities.first);
    await pumpScreen(tester, const Shell(), env, scaffold: false, height: 3000);
    expect(find.textContaining('rola nadana przez sztab'), findsOneWidget);

    await tester.tap(find.textContaining('Serwer:'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reset urządzenia'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Resetuj'));
    await tester.pumpAndSettle();
    expect(find.text('Mieszkaniec · bez nadanej roli'), findsOneWidget);
  });
}
