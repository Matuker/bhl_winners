import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sztafeta/contracts/models.dart';
import 'package:sztafeta/ui/age_tag.dart';
import 'package:sztafeta/ui/labels.dart';
import 'package:sztafeta/ui/theme.dart';
import 'package:sztafeta/ui/tokens.dart';

void main() {
  group('ageBandFor', () {
    test('progi wieku', () {
      expect(ageBandFor(Duration.zero), AgeBand.fresh);
      expect(ageBandFor(const Duration(minutes: 4, seconds: 59)), AgeBand.fresh);
      expect(ageBandFor(const Duration(minutes: 5)), AgeBand.recent);
      expect(ageBandFor(const Duration(minutes: 29, seconds: 59)), AgeBand.recent);
      expect(ageBandFor(const Duration(minutes: 30)), AgeBand.aging);
      expect(ageBandFor(const Duration(hours: 2)), AgeBand.aging);
      expect(ageBandFor(const Duration(hours: 2, seconds: 1)), AgeBand.stale);
    });

    test('ujemny wiek (zegar do przodu) traktowany jak świeży', () {
      expect(ageBandFor(const Duration(minutes: -3)), AgeBand.fresh);
    });
  });

  group('formatAge', () {
    test('formaty', () {
      expect(formatAge(const Duration(seconds: 20)), 'teraz');
      expect(formatAge(const Duration(minutes: 12)), '12 min');
      expect(formatAge(const Duration(hours: 3, minutes: 10)), '3 h');
      expect(formatAge(const Duration(days: 3)), '3 d');
    });
  });

  group('AgeTag', () {
    final now = DateTime(2026, 1, 1, 12);

    Future<void> pump(WidgetTester t, Duration age, Via via) => t.pumpWidget(
          MaterialApp(
            theme: buildSztafetaTheme(),
            home: Scaffold(body: AgeTag(at: now.subtract(age), via: via, now: now)),
          ),
        );

    testWidgets('< 5 min: zielona kropka, tekst zwykły', (t) async {
      await pump(t, const Duration(minutes: 2), Via.server);
      expect(find.text('2 min · serwer'), findsOneWidget);
      final dot = t.widgetList<Container>(find.byType(Container)).where(
            (c) => c.decoration is BoxDecoration && (c.decoration as BoxDecoration).shape == BoxShape.circle,
          );
      expect(dot, hasLength(1));
      expect(((dot.first.decoration as BoxDecoration).color), SzColors.positive);
    });

    testWidgets('5–30 min: bez kropki i bez ikony', (t) async {
      await pump(t, const Duration(minutes: 12), Via.nearby);
      expect(find.text('12 min · mesh'), findsOneWidget);
      expect(find.byType(Icon), findsNothing);
      expect(find.byType(Container), findsNothing);
    });

    testWidgets('30 min – 2 h: bursztynowy z ikoną zegara', (t) async {
      await pump(t, const Duration(minutes: 50), Via.nearby);
      final text = t.widget<Text>(find.text('50 min · mesh'));
      expect(text.style?.color, SzColors.warning);
      expect(find.byIcon(Icons.schedule_outlined), findsOneWidget);
    });

    testWidgets('> 2 h: szary z dopiskiem „może być nieaktualne”', (t) async {
      await pump(t, const Duration(hours: 3), Via.nearby);
      final text = t.widget<Text>(find.text('3 h · mesh'));
      expect(text.style?.color, SzColors.textDim);
      expect(find.text('może być nieaktualne'), findsOneWidget);
    });
  });
}
