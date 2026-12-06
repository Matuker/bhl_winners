import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sztafeta/app/app.dart';
import 'package:sztafeta/app/providers.dart';
import 'package:sztafeta/contracts/models.dart';
import 'package:sztafeta/features/driver/driver_home.dart';
import 'package:sztafeta/features/facility/facility_home.dart';
import 'package:sztafeta/features/resident/resident_home.dart';
import 'package:sztafeta/features/warehouse/warehouse_home.dart';
import 'package:sztafeta/mock/mock_repository.dart';
import 'package:sztafeta/ui/gallery_screen.dart';
import 'package:sztafeta/ui/theme.dart';
import 'test_fonts.dart';

Future<void> _pumpGallery(WidgetTester tester, {required double textScale}) async {
  tester.view.physicalSize = const Size(360, 780);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  // ProviderScope: wzornik ma przełącznik motywu (themeChoiceProvider).
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        theme: buildSztafetaTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: const GalleryScreen(),
      ),
    ),
  );
  await tester.pump();
}

/// Przewija listę wzornika do końca, żeby zbudować (i sprawdzić) każdy element.
Future<void> _scrollThrough(WidgetTester tester) async {
  final list = find.byType(Scrollable).first;
  for (var i = 0; i < 40; i++) {
    await tester.drag(list, const Offset(0, -500));
    await tester.pump();
  }
}

void main() {
  setUpAll(loadInterForTests);

  testWidgets('wzornik przy 360 dp i skali tekstu 1.0 nie ma przepełnień', (tester) async {
    await _pumpGallery(tester, textScale: 1.0);
    await _scrollThrough(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('wzornik przy 360 dp i skali tekstu 1.3 nie ma przepełnień', (tester) async {
    await _pumpGallery(tester, textScale: 1.3);
    await _scrollThrough(tester);
    expect(tester.takeException(), isNull);
  });

  for (final role in [Role.driver, Role.facility, Role.warehouse, Role.resident]) {
    testWidgets('powłoka pokazuje ekran startowy roli: ${role.name}', (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [identityServiceProvider.overrideWithValue(MockIdentityService.forRole(role))],
          child: const SztafetaApp(),
        ),
      );
      await tester.pump();
      await tester.pump();

      final title = switch (role) {
        Role.driver => 'Kolejka',
        Role.facility => 'Moja placówka',
        Role.warehouse => 'Mój magazyn',
        Role.resident => 'Mapa pomocy',
      };
      expect(find.text(title), findsWidgets);
      expect(find.byType(switch (role) {
        Role.driver => DriverHome,
        Role.facility => FacilityHome,
        Role.warehouse => WarehouseHome,
        Role.resident => ResidentHome,
      }), findsOneWidget);
      expect(find.textContaining('Serwer: 2 min temu'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
