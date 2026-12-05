import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sztafeta/app/shell.dart';
import 'package:sztafeta/contracts/models.dart';
import 'package:sztafeta/features/resident/announcements_screen.dart';
import 'package:sztafeta/features/resident/my_phone_screen.dart';
import 'package:sztafeta/features/resident/resident_home.dart';
import 'package:sztafeta/features/resident/resident_sites.dart';
import 'package:sztafeta/ui/ui.dart';

import '../../test_fonts.dart';
import '../support.dart';

SiteVM _s(int id, String name, {SiteKind kind = SiteKind.hospital, double? d}) =>
    SiteVM(id: id, kind: kind, name: name, pos: const GeoPoint(52, 21), distanceM: d);

void main() {
  setUpAll(loadInterForTests);

  group('lista punktów (logika)', () {
    test('bez magazynów, najbliższe pierwsze', () {
      final r = visibleSites([
        _s(1, 'B', d: 500),
        _s(2, 'A', d: 900),
        _s(3, 'W', kind: SiteKind.warehouse, d: 10),
      ], null, {});
      expect(r.map((e) => e.site.id), [1, 2]);
    });

    test('bez pozycji: alfabetycznie', () {
      final r = visibleSites([_s(1, 'Zeta'), _s(2, 'alfa')], null, {});
      expect(r.map((e) => e.site.id), [2, 1]);
      expect(sortedByDistance(r), isFalse);
    });

    test('filtr rodzaju', () {
      final r = visibleSites([_s(1, 'A'), _s(2, 'B', kind: SiteKind.shelter)], null, {SiteKind.shelter});
      expect(r.map((e) => e.site.id), [2]);
    });

    test('odległość liczona z pozycji, gdy brak w modelu', () {
      final r = visibleSites([_s(1, 'A')], const GeoPoint(52, 21.001), {});
      expect(r.single.distanceM, closeTo(68, 5));
    });
  });

  testWidgets('mapa i lista przy 360 dp i skali 1.3 bez przepełnień', (tester) async {
    final env = Env();
    await pumpScreen(tester, const ResidentHome(), env);
    expect(find.text('Mapa pomocy'), findsOneWidget);
    await tester.tap(find.text('Lista'));
    await tester.pump();
    expect(find.textContaining('od najbliższego'), findsOneWidget);
    final list = find.byType(Scrollable).last;
    for (var i = 0; i < 12; i++) {
      await tester.drag(list, const Offset(0, -300));
      await tester.pump();
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('każdy punkt na liście ma AgeTag; magazynów nie widać', (tester) async {
    final env = Env();
    await pumpScreen(tester, const ResidentHome(), env, height: 4000);
    await tester.tap(find.text('Lista'));
    await tester.pump();
    final pub = (await env.repo.sites.first).where((s) => s.kind != SiteKind.warehouse).toList();
    expect(pub, isNotEmpty);
    for (final s in pub) {
      expect(find.text(s.name), findsOneWidget);
    }
    expect(find.textContaining('Odolany'), findsNothing);
    expect(find.byType(AgeTag), findsNWidgets(pub.where((s) => s.info != null).length));
    // Punkt bez żadnych danych (brak wieku do pokazania) mówi o tym wprost.
    expect(find.text('Brak informacji o stanie'), findsNWidgets(pub.where((s) => s.info == null).length));
  });

  testWidgets('filtr rodzaju zawęża listę; szczegóły punktu', (tester) async {
    final env = Env();
    await pumpScreen(tester, const ResidentHome(), env);
    await tester.tap(find.text('Lista'));
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Filtr: Szpital'));
    await tester.pump();
    expect(find.text('Szpital Praski'), findsOneWidget);
    expect(find.text('Schronienie Torwar'), findsNothing);

    await tester.tap(find.text('Szpital Praski'));
    await tester.pumpAndSettle();
    expect(find.text('Czego brakuje'), findsOneWidget);
    expect(find.text('Woda, Leki'), findsOneWidget);
    expect(find.text('Kontakt'), findsOneWidget);
    expect(find.text('Odległość'), findsOneWidget);
    expect(find.byType(AgeTag), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('komunikaty: alarm wyróżniony, z wiekiem', (tester) async {
    await pumpScreen(tester, const AnnouncementsScreen(), Env());
    expect(find.text('Alarm'), findsOneWidget);
    expect(find.byType(AgeTag), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Twój telefon pomaga: liczby i wyjaśnienie', (tester) async {
    await pumpScreen(tester, const MyPhoneScreen(), Env(), height: 2000);
    expect(find.text('17'), findsOneWidget);
    expect(find.textContaining('Nie ujawnia Twojej tożsamości ani lokalizacji'), findsOneWidget);
    expect(find.textContaining('nieważny podpis'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('rola mieszkańca: przeklikanie ekranów nie wywołuje żadnego zapisu', (tester) async {
    final env = Env();
    await pumpScreen(tester, const Shell(), env, scaffold: false);

    await tester.tap(find.text('Lista'));
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Filtr: Szpital'));
    await tester.pump();
    await tester.tap(find.text('Szpital Praski'));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Komunikaty'));
    await tester.pumpAndSettle();
    expect(find.text('Komunikaty sztabu'), findsOneWidget);
    await tester.tap(find.text('Mój telefon'));
    await tester.pumpAndSettle();
    expect(find.text('Twój telefon pomaga'), findsOneWidget);
    await tester.tap(find.text('Mapa').last);
    await tester.pumpAndSettle();

    expect(env.repo.writes, isEmpty);
    expect(tester.takeException(), isNull);
  });
}
