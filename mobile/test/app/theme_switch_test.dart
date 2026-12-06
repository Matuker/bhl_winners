// Przełącznik motywu: wybór zmienia WIDOCZNY kolor (także w widżetach `const`), nie pokazuje ponownie
// ekranu uprawnień i jest zapamiętywany w ustawieniach.
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:sztafeta/app/app.dart';
import 'package:sztafeta/app/app_stack.dart';
import 'package:sztafeta/app/providers.dart';
import 'package:sztafeta/app/settings_store.dart';
import 'package:sztafeta/app/shell.dart';
import 'package:sztafeta/app/theme_choice.dart';
import 'package:sztafeta/features/connectivity/connectivity_screen.dart';
import 'package:sztafeta/features/permissions/permissions_screen.dart';
import 'package:sztafeta/transport/nearby/radio_channel.dart';
import 'package:sztafeta/ui/ui.dart';

import '../features/support.dart';
import '../test_fonts.dart';

/// Kolor piksela (1, 1) w powłoce: pasek nagłówka na powierzchni (surface) obu palet.
const _shellDark = 0xFF161A1F, _shellLight = 0xFFFFFFFF;

const _permChannel = MethodChannel('flutter.baseflow.com/permissions/methods');
const _radioChannel = MethodChannel('pl.sztafeta/radio');

/// Atrapa systemu uprawnień: dopóki nie dotkniemy „Włącz łączność awaryjną”, uprawnień brak.
class _Os {
  bool granted = false;

  Future<Object?> perm(MethodCall c) async {
    switch (c.method) {
      case 'checkPermissionStatus':
        return granted ? 1 : 0;
      case 'requestPermissions':
        granted = true;
        return {for (final p in (c.arguments as List).cast<int>()) p: 1};
      case 'shouldShowRequestPermissionRationale':
        return false;
    }
    return null;
  }

  Future<Object?> radio(MethodCall c) async =>
      c.method == 'getState' ? {'airplane': false, 'bluetooth': true, 'location': true, 'sdkInt': 0} : null;
}

/// Kolor piksela (1, 1) z korzenia drawingu: sprawdza to, co faktycznie namalowano, a nie wartość tokena.
Future<int> _pixel(WidgetTester tester) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byType(RepaintBoundary).first);
  late int argb;
  await tester.runAsync(() async {
    final image = await boundary.toImage();
    final data = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    argb = (data.getUint8(3) << 24) | (data.getUint8(0) << 16) | (data.getUint8(1) << 8) | data.getUint8(2);
  });
  return argb;
}

Future<void> _pumpApp(WidgetTester tester, {List<Override> extra = const [], bool gate = false}) async {
  tester.view.physicalSize = const Size(360, 3000);
  tester.view.devicePixelRatio = 1.0;
  tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [...Env().overrides, ...extra],
      child: SztafetaApp(permissionGate: gate),
    ),
  );
  await tester.pump();
  await tester.pump();
}

void main() {
  late _Os os;

  setUpAll(loadInterForTests);

  setUp(() {
    os = _Os();
    final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    m.setMockMethodCallHandler(_permChannel, os.perm);
    m.setMockMethodCallHandler(_radioChannel, os.radio);
    RadioChannel.instance.supportedOverride = true;
  });

  tearDown(() {
    final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    m.setMockMethodCallHandler(_permChannel, null);
    m.setMockMethodCallHandler(_radioChannel, null);
    RadioChannel.instance.supportedOverride = null;
    SzTheme.apply(Brightness.dark);
  });

  Future<void> openConnectivity(WidgetTester tester) async {
    Navigator.of(tester.element(find.byType(Shell))).push(
      MaterialPageRoute<void>(builder: (_) => const ConnectivityScreen()),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('systemowy: ciemny system daje ciemny interfejs, zmiana systemu przełącza w locie', (tester) async {
    await _pumpApp(tester);
    expect(SzTheme.brightness, Brightness.dark);
    expect(await _pixel(tester), _shellDark);

    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    await tester.pump();
    expect(SzTheme.brightness, Brightness.light);
    expect(await _pixel(tester), _shellLight);
  });

  testWidgets('wybór „Jasny” przemalowuje ekran (także widżety const) i nie wraca do uprawnień', (tester) async {
    await _pumpApp(tester, gate: true);
    // Bramka: najpierw ekran uprawnień (też w ciemnym motywie).
    expect(find.byType(PermissionsScreen), findsOneWidget);
    expect(await _pixel(tester), 0xFF0B0D10);
    await tester.tap(find.text('Włącz łączność awaryjną'));
    await tester.pump();
    await tester.pump();
    expect(find.byType(Shell), findsOneWidget);
    expect(find.byType(PermissionsScreen), findsNothing);
    expect(await _pixel(tester), _shellDark);

    // Przełącznik leży na ekranie wypchniętym przez Navigator.push.
    await openConnectivity(tester);
    expect(find.text('WYGLĄD'), findsOneWidget);
    await tester.tap(find.text('Jasny'));
    await tester.pumpAndSettle();

    expect(SzTheme.brightness, Brightness.light);
    expect(find.byType(PermissionsScreen), findsNothing, reason: 'stan bramki musi przeżyć ponowny montaż');
    expect(find.byType(Shell), findsOneWidget);
    expect(await _pixel(tester), _shellLight, reason: 'tło namalowane od nowa w jasnym motywie');
    expect(Theme.of(tester.element(find.byType(Shell))).brightness, Brightness.light);
    expect(Theme.of(tester.element(find.byType(Shell))).scaffoldBackgroundColor.toARGB32(), 0xFFF4F5F7);

    // I z powrotem.
    await openConnectivity(tester);
    await tester.tap(find.text('Ciemny'));
    await tester.pumpAndSettle();
    expect(find.byType(PermissionsScreen), findsNothing);
    expect(await _pixel(tester), _shellDark);
  });

  testWidgets('kolor tekstu const w już wyświetlonym ekranie zmienia się po przełączeniu', (tester) async {
    await _pumpApp(tester);
    await openConnectivity(tester);
    final before = find.text('WYGLĄD');
    expect(tester.widget<Text>(before).style!.color!.toARGB32(), 0xFFA8B0BA);

    await tester.tap(find.text('Jasny'));
    await tester.pumpAndSettle();
    await openConnectivity(tester);
    expect(tester.widget<Text>(find.text('WYGLĄD')).style!.color!.toARGB32(), 0xFF565E69);
  });

  group('zapamiętywanie', () {
    test('wartość z ustawień i domyślny „Systemowy”', () {
      expect(ThemeChoice.parse(null), ThemeChoice.system);
      expect(ThemeChoice.parse('śmieć'), ThemeChoice.system);
      expect(ThemeChoice.parse('light'), ThemeChoice.light);
      expect(ThemeChoice.parse('dark'), ThemeChoice.dark);
    });

    test('wybór trafia do KeyValueStore (ui.theme) i jest odczytany przy następnym starcie', () {
      final store = MemoryKeyValueStore();
      final stack = _StackWithSettings(store);

      final first = ProviderContainer(overrides: [appStackProvider.overrideWithValue(stack)]);
      addTearDown(first.dispose);
      expect(first.read(themeChoiceProvider), ThemeChoice.system);
      expect(store.get('ui.theme'), isNull);
      first.read(themeChoiceProvider.notifier).choose(ThemeChoice.light);
      expect(first.read(themeChoiceProvider), ThemeChoice.light);
      expect(store.get('ui.theme'), 'light');

      // „Nowy start”: nowy kontener, ten sam magazyn.
      final second = ProviderContainer(overrides: [appStackProvider.overrideWithValue(stack)]);
      addTearDown(second.dispose);
      expect(second.read(themeChoiceProvider), ThemeChoice.light);

      second.read(themeChoiceProvider.notifier).choose(ThemeChoice.system);
      expect(store.get('ui.theme'), 'system');
    });

    test('bez stosu (dane wzorcowe, wzornik) wybór działa w pamięci, bez zapisu', () {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      c.read(themeChoiceProvider.notifier).choose(ThemeChoice.dark);
      expect(c.read(themeChoiceProvider), ThemeChoice.dark);
    });

    testWidgets('wybór z ekranu „Łączność” ląduje w ustawieniach urządzenia', (tester) async {
      final store = MemoryKeyValueStore()..set('ui.theme', 'dark');
      await _pumpApp(tester, extra: [appStackProvider.overrideWithValue(_StackWithSettings(store))]);
      await openConnectivity(tester);
      await tester.tap(find.text('Jasny'));
      await tester.pumpAndSettle();
      expect(store.get('ui.theme'), 'light');
      expect(SzTheme.brightness, Brightness.light);
    });
  });
}

/// Stos z samym magazynem ustawień (reszta niepotrzebna: czytamy tylko `settings`).
class _StackWithSettings implements AppStack {
  _StackWithSettings(this.settings);

  @override
  final KeyValueStore settings;

  @override
  String? get settingsProblem => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
