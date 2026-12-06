// Narzędzie planu UI: zrzuty ekranów ról na danych wzorcowych (MOCK). Uruchamiać z katalogu mobile/:
//   flutter test ../docs/plan-ui-mobile/narzedzia/zrzuty_ekranow_test.dart --dart-define=OUT=<katalog>
// Leży poza mobile/test, więc nie wchodzi do zwykłego `flutter test`.

import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sztafeta/app/providers.dart';
import 'package:sztafeta/app/shell.dart';
import 'package:sztafeta/contracts/models.dart';
import 'package:sztafeta/features/activation/activation_screen.dart';
import 'package:sztafeta/features/activation/demo_activation_screen.dart';
import 'package:sztafeta/features/connectivity/connectivity_screen.dart';
import 'package:sztafeta/features/permissions/permissions_screen.dart';
import 'package:sztafeta/mock/mock_repository.dart';
import 'package:sztafeta/routing/routing.dart';
import 'package:sztafeta/ui/gallery_screen.dart';
import 'package:sztafeta/ui/theme.dart';
import 'package:sztafeta/ui/ui.dart';

const out = String.fromEnvironment('OUT', defaultValue: '/tmp');

Future<void> _font(String family, String path) async {
  final f = File(path);
  if (!f.existsSync()) return;
  final l = FontLoader(family)
    ..addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())));
  await l.load();
}

final _key = GlobalKey();

Future<void> _save(WidgetTester tester, String name) async {
  await tester.runAsync(() async {
    final b = _key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final img = await b.toImage(pixelRatio: 1.5);
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    await File('$out/$name.png').writeAsBytes(data!.buffer.asUint8List());
  });
}

late RoadGraph graph;

Future<void> _pump(
  WidgetTester tester,
  Widget home, {
  Role role = Role.resident,
  double h = 891,
}) async {
  tester.view.physicalSize = Size(411 * 2, h * 2);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  final ids = MockIdentityService.forRole(role);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        identityServiceProvider.overrideWithValue(ids),
        roadGraphProvider.overrideWithValue(graph),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildSztafetaTheme(),
        builder: (context, child) => RepaintBoundary(key: _key, child: child),
        home: home,
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

Future<void> _end(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 2));
}

/// Kilka klatek po 500 ms: animacje i komunikaty (SnackBar liczy czas od końca wejścia) dobiegają końca.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 500));
  }
}

Future<void> _tab(WidgetTester tester, String label) async {
  await tester.tap(
    find.descendant(of: find.byType(SzBottomNav), matching: find.text(label)),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      await _font('Inter', 'assets/fonts/Inter-$w.ttf');
    }
    final root = Platform.environment['FLUTTER_ROOT'];
    await _font(
      'MaterialIcons',
      '$root/bin/cache/artifacts/material_fonts/materialicons-regular.otf',
    );
    graph = RoadGraph.load(await File('assets/map/warszawa.szg').readAsBytes());
  });

  testWidgets('kierowca', (t) async {
    await _pump(t, const Shell(), role: Role.driver);
    await _save(t, 'driver_1_kolejka');
    await t.drag(find.byType(ListView).first, const Offset(0, -500));
    await t.pump(const Duration(milliseconds: 300));
    await _save(t, 'driver_2_kolejka_przewiniete');
    await _tab(t, 'Mapa');
    // Kadr dopasowuje się po wczytaniu trasy, a objazd rysuje się 700 ms: zrzut po ustaleniu.
    await _settle(t);
    await _save(t, 'driver_3_mapa');
    // Arkusz utrudnień z płytki „Utrudnienia: N”.
    await t.tap(find.textContaining('Utrudnienia:'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    await _save(t, 'driver_4_mapa_utrudnienia');
    await t.tapAt(const Offset(200, 120));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    // „Jadę objazdem”: dok zjeżdża, stara trasa gaśnie, objazd przechodzi w ciągłą linię.
    await t.tap(find.text('Jadę objazdem'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    await _save(t, 'driver_5_mapa_po_objezdzie');
    await _settle(t);
    await _save(t, 'driver_5b_mapa_po_objezdzie_bez_komunikatu');
    // Kolejka bez propozycji: przycisk etapu znowu jest główną akcją (D8).
    await _tab(t, 'Kolejka');
    await t.tap(find.text('Przyjmij'));
    await t.pump();
    await t.pump();
    await t.tap(find.text('Zostaw'));
    await _settle(t);
    await _save(t, 'driver_6_kolejka_bez_propozycji');
    await t.tap(find.textContaining('Bieżące ·'));
    await _settle(t);
    await _save(t, 'driver_7_szczegoly');
    await _end(t);
  });

  testWidgets('placówka', (t) async {
    await _pump(t, const Shell(), role: Role.facility);
    await _save(t, 'facility_1_home');
    await _tab(t, 'Zgłoś');
    await _save(t, 'facility_2_zglos');
    // 3 dotknięcia bez przewijania: Woda → 2 h → Wyślij.
    await t.tap(find.text('Woda').first);
    await t.pump(const Duration(milliseconds: 300));
    await _save(t, 'facility_3_zglos_po_produkcie');
    await t.tap(find.text('2 h'));
    await t.pump(const Duration(milliseconds: 300));
    expect(
      find.text('Wyślij').hitTestable(),
      findsOneWidget,
      reason: '„Wyślij” widoczny bez przewijania',
    );
    await _save(t, 'facility_4_zglos_gotowe');
    await t.tap(find.text('Wyślij'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    await _save(t, 'facility_5_zapisane');
    await _tab(t, 'Zgłoszenia');
    await _save(t, 'facility_6_zgloszenia');
    await t.drag(find.byType(ListView).first, const Offset(0, -700));
    await t.pump(const Duration(milliseconds: 300));
    await _save(t, 'facility_6b_zgloszenia_przewiniete');
    await _tab(t, 'Placówka');
    await t.drag(find.byType(ListView).first, const Offset(0, -500));
    await t.pump(const Duration(milliseconds: 300));
    await _save(t, 'facility_1b_home_przewiniete');
    await _tab(t, 'Mapa');
    await _save(t, 'facility_7_mapa');
    await _end(t);
  });

  testWidgets('mieszkaniec', (t) async {
    await _pump(t, const Shell(), role: Role.resident);
    await _save(t, 'resident_1_mapa');
    // Zaznaczony filtr na płytce nad mapą (potem odznaczony, żeby lista pokazała wszystko).
    await t.tap(find.bySemanticsLabel('Filtr: Szpital'));
    await t.pump(const Duration(milliseconds: 300));
    await _save(t, 'resident_6_mapa_filtr');
    await t.tap(find.bySemanticsLabel('Filtr: Szpital'));
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.text('Lista'));
    await t.pump(const Duration(milliseconds: 300));
    await _save(t, 'resident_2_lista');
    await t.dragUntilVisible(
      find.text('Szpital Praski'),
      find.byType(ListView).first,
      const Offset(0, -300),
    );
    await t.tap(find.text('Szpital Praski'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    await _save(t, 'resident_5_szczegoly');
    await t.pageBack();
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    await t.pump(const Duration(milliseconds: 400));
    await _tab(t, 'Komunikaty');
    await _save(t, 'resident_3_komunikaty');
    await _tab(t, 'Mój telefon');
    await _save(t, 'resident_4_moj_telefon');
    await _end(t);
  });

  testWidgets('magazynier', (t) async {
    await _pump(t, const Shell(), role: Role.warehouse);
    await _save(t, 'warehouse_1_magazyn');
    await _tab(t, 'Inwentaryzacja');
    await _save(t, 'warehouse_2_inwentaryzacja');
    // Wpis stanu: produkt → cyfry (klawiatura i odczyt).
    await t.tap(find.text('Woda'));
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.text('7'));
    await t.tap(find.text('5'));
    await t.pump(const Duration(milliseconds: 300));
    await _save(t, 'warehouse_2b_inwentaryzacja_wpis');
    await _tab(t, 'Do wydania');
    await _save(t, 'warehouse_3_do_wydania');
    await _end(t);
  });

  testWidgets('wspólne', (t) async {
    // Ekrany wewnętrzne otwiera powłoka (Navigator.push), więc mają przycisk „Wstecz”.
    Future<void> push(Widget screen) async {
      await _pump(t, const Scaffold());
      t
          .state<NavigatorState>(find.byType(Navigator))
          .push(MaterialPageRoute<void>(builder: (_) => screen));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
    }

    await push(const ConnectivityScreen());
    await _save(t, 'common_1_lacznosc');
    for (var i = 2; i <= 4; i++) {
      await t.drag(find.byType(Scrollable).first, const Offset(0, -760));
      await t.pump(const Duration(milliseconds: 300));
      await _save(t, 'common_1_lacznosc_$i');
    }
    await _end(t);
    await push(const ActivationScreen());
    await _save(t, 'common_2_aktywacja');
    await _end(t);
    await push(const DemoActivationScreen());
    await _save(t, 'common_2b_aktywacja_demo');
    await _end(t);
    // Wtyczka uprawnień poza telefonem: każde uprawnienie odmówione (stan i prośba), bez trwałej odmowy.
    const permissions = MethodChannel(
      'flutter.baseflow.com/permissions/methods',
    );
    const denied = 0;
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(permissions, (
      call,
    ) async {
      return switch (call.method) {
        'checkPermissionStatus' => denied,
        'requestPermissions' => {
          for (final p in call.arguments as List<Object?>) p: denied,
        },
        'shouldShowRequestRationale' => true,
        _ => null,
      };
    });
    addTearDown(
      () => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        permissions,
        null,
      ),
    );
    await _pump(t, PermissionsScreen(onGranted: () {}));
    await _save(t, 'common_3_uprawnienia');
    await t.tap(find.text('Włącz łączność awaryjną'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    await _save(t, 'common_3b_uprawnienia_braki');
    await _end(t);
    await _pump(
      t,
      const Scaffold(
        body: SafeArea(
          child: FullScreenConfirmation(
            title: 'Rola nadana przez sztab',
            detail: 'Kierowca K3 · SpedPol',
            onContinue: null,
          ),
        ),
      ),
    );
    await _save(t, 'common_4_potwierdzenie');
    await _end(t);
    // Wzornik w kadrach telefonu: przewijanie o prawie cały ekran, aż lista przestanie się ruszać.
    await _pump(t, const GalleryScreen());
    final list = find.byType(Scrollable).first;
    for (var i = 1; i <= 20; i++) {
      await _save(t, 'common_5_wzornik_${i.toString().padLeft(2, '0')}');
      final before = t.state<ScrollableState>(list).position.pixels;
      await t.drag(list, const Offset(0, -760));
      await t.pump(const Duration(milliseconds: 300));
      if (t.state<ScrollableState>(list).position.pixels == before) break;
    }
    await _end(t);
  });

  testWidgets('pasek łączności: tryb samolotowy i brak Bluetooth', (t) async {
    await _pump(
      t,
      Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              ConnectivityBarView(
                status: const SyncStatus(
                  airplaneMode: true,
                  bluetoothOn: true,
                  peersInRange: 2,
                ),
              ),
              const SizedBox(height: 24),
              ConnectivityBarView(
                status: const SyncStatus(
                  airplaneMode: true,
                  bluetoothOn: false,
                ),
              ),
            ],
          ),
        ),
      ),
      h: 600,
    );
    await _save(t, 'common_6_pasek_samolot');
    await _end(t);
  });

  testWidgets('baner odrzuconej fałszywki pod paskiem łączności', (t) async {
    await _pump(t, const Shell(), role: Role.facility);
    final repo = ProviderScope.containerOf(
      t.element(find.byType(Shell)),
    ).read(appRepositoryProvider);
    await repo.injectFake(FakeVariant.badSignature);
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    await _save(t, 'common_7_odrzucono');
    // Baner znika po 4 s.
    await t.pump(const Duration(seconds: 5));
    await _end(t);
  });
}
