import 'package:flutter_test/flutter_test.dart';
import 'package:sztafeta/contracts/models.dart';
import 'package:sztafeta/features/activation/activation_screen.dart';

import '../../test_fonts.dart';
import '../support.dart';

void main() {
  setUpAll(loadInterForTests);

  testWidgets('kod urządzenia, instrukcja i prośba o rolę przy 360 dp, skali 1.3', (tester) async {
    final env = Env();
    await pumpScreen(tester, const ActivationScreen(), env, scaffold: false);
    expect(find.text('7F3A-91C2'), findsOneWidget);
    expect(find.text('Podaj ten kod sztabowi. Rola pojawi się sama.'), findsOneWidget);
    expect(find.text('Bez roli'), findsOneWidget);

    await tester.tap(find.text('Poproś o rolę'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Czeka na sztab'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('nadanie roli pokazuje pełnoekranowe potwierdzenie', (tester) async {
    final env = Env();
    await pumpScreen(tester, const ActivationScreen(), env, scaffold: false);
    final driver = env.identityService.demoIdentities.firstWhere((d) => d.role == Role.driver && d.subjectId == 3);
    await env.identityService.activateDemo(driver);
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('Rola nadana przez sztab: Kierowca K3'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('urządzenie z rolą pokazuje stan „Nadano” bez przycisku prośby', (tester) async {
    final env = Env();
    await env.identityService.activateDemo(env.identityService.demoIdentities.first);
    await pumpScreen(tester, const ActivationScreen(), env, scaffold: false);
    expect(find.text('Nadano'), findsOneWidget);
    expect(find.text('Poproś o rolę'), findsNothing);
  });
}
