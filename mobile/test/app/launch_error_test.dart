import 'package:flutter_test/flutter_test.dart';
import 'package:sztafeta/main.dart';

import '../test_fonts.dart';

void main() {
  setUpAll(loadInterForTests);

  testWidgets('błąd startu pokazuje ekran z komunikatem zamiast białego ekranu', (tester) async {
    await launchApp(() async => throw StateError('baza uszkodzona'));
    await tester.pump();
    expect(find.text('Nie udało się uruchomić aplikacji'), findsOneWidget);
    expect(find.textContaining('baza uszkodzona'), findsOneWidget);
  });
}
