// Bramka uprawnień (PermissionGate + PermissionsScreen + mesh_permissions).
// Spec 07 §6 „Start i aktywacja”: ekran „Uprawnienia”, lista braków po odmowie,
// przycisk „Włącz łączność awaryjną”, 1 dotknięcie. Źródło uprawnień podstawiamy
// przez kanały platformy (permission_handler i pl.sztafeta/radio), bez zmian w kodzie.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:sztafeta/app/app.dart';
import 'package:sztafeta/app/shell.dart';
import 'package:sztafeta/features/permissions/permissions_screen.dart';
import 'package:sztafeta/transport/nearby/radio_channel.dart';
import 'package:sztafeta/ui/ui.dart';

import '../features/support.dart';
import '../test_fonts.dart';

const _permChannel = MethodChannel('flutter.baseflow.com/permissions/methods');
const _radioChannel = MethodChannel('pl.sztafeta/radio');

const _denied = 0, _granted = 1, _permanent = 4;

/// Atrapa systemu uprawnień: stan per uprawnienie i wynik okna zgody.
class FakeOs {
  final Map<int, int> status = {};
  int defaultStatus = _denied;
  int sdkInt = 0; // 0: nieznana, prosimy o wszystkie
  /// Co system ustawia po „oknie zgody” (null: nic nie zmienia).
  int? onRequest;
  int requestCalls = 0;
  int settingsOpened = 0;

  int of(int p) => status[p] ?? defaultStatus;
  void grantAll() {
    status.clear();
    defaultStatus = _granted;
  }

  Future<Object?> perm(MethodCall c) async {
    switch (c.method) {
      case 'checkPermissionStatus':
        return of(c.arguments as int);
      case 'requestPermissions':
        requestCalls++;
        final list = (c.arguments as List).cast<int>();
        if (onRequest != null) {
          for (final p in list) {
            status[p] = onRequest!;
          }
        }
        return {for (final p in list) p: of(p)};
      case 'openAppSettings':
        settingsOpened++;
        return true;
      case 'shouldShowRequestPermissionRationale':
        return false;
    }
    return null;
  }

  Future<Object?> radio(MethodCall c) async {
    if (c.method == 'getState') {
      return {'airplane': false, 'bluetooth': true, 'location': true, 'sdkInt': sdkInt};
    }
    return null;
  }
}

Future<void> _pumpGate(WidgetTester tester) async {
  tester.view.physicalSize = const Size(360, 780);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final env = Env();
  await tester.pumpWidget(ProviderScope(overrides: env.overrides, child: const SztafetaApp(permissionGate: true)));
  await tester.pump();
  await tester.pump();
}

Future<void> _tapRequest(WidgetTester tester) async {
  await tester.tap(_button);
  await tester.pump();
  await tester.pump();
}

final _button = find.text('Włącz łączność awaryjną');
final _settings = find.text('Otwórz ustawienia systemu');

void main() {
  late FakeOs os;

  setUpAll(loadInterForTests);

  setUp(() {
    os = FakeOs();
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
  });

  testWidgets('bez uprawnień widać ekran uprawnień zamiast aplikacji, z jednym przyciskiem', (tester) async {
    await _pumpGate(tester);

    expect(find.byType(PermissionsScreen), findsOneWidget);
    expect(find.byType(Shell), findsNothing);
    expect(_button, findsOneWidget);
    expect(find.byType(BigActionButton), findsOneWidget);
    // Przed pierwszym dotknięciem nie ma jeszcze listy braków ani drogi do ustawień.
    expect(find.text('Brakuje:'), findsNothing);
    expect(_settings, findsNothing);
    expect(os.requestCalls, 0, reason: 'sprawdzenie przy starcie nie może pytać użytkownika');
  });

  testWidgets('wszystkie uprawnienia nadane: od razu aplikacja, bez ekranu uprawnień', (tester) async {
    os.grantAll();
    await _pumpGate(tester);

    expect(find.byType(Shell), findsOneWidget);
    expect(find.byType(PermissionsScreen), findsNothing);
    expect(_button, findsNothing);
    expect(os.requestCalls, 0);
  });

  testWidgets('nadanie uprawnień z ekranu przechodzi do aplikacji bez restartu (1 dotknięcie)', (tester) async {
    os.onRequest = _granted;
    await _pumpGate(tester);
    expect(find.byType(PermissionsScreen), findsOneWidget);

    await _tapRequest(tester);

    expect(os.requestCalls, 1);
    expect(find.byType(Shell), findsOneWidget);
    expect(find.byType(PermissionsScreen), findsNothing);
  });

  testWidgets('odmowa: zostaje ekran uprawnień z listą braków, ponowną próbą i drogą do ustawień', (tester) async {
    os.onRequest = _denied;
    await _pumpGate(tester);

    await _tapRequest(tester);

    expect(find.byType(Shell), findsNothing);
    expect(find.text('Brakuje:'), findsOneWidget);
    expect(find.textContaining('Lokalizacja (wykrywanie'), findsOneWidget);
    expect(find.textContaining('Bluetooth: wyszukiwanie'), findsOneWidget);
    expect(find.textContaining('Bluetooth: bycie widocznym'), findsOneWidget);
    expect(find.textContaining('Bluetooth: łączenie'), findsOneWidget);
    expect(find.textContaining('(Wi-Fi)'), findsOneWidget);
    expect(_button, findsOneWidget, reason: 'można poprosić ponownie');
    expect(_settings, findsOneWidget);
  });

  testWidgets('odmowa trwała: lista braków i przycisk otwierający ustawienia systemu', (tester) async {
    os.onRequest = _permanent;
    await _pumpGate(tester);

    await _tapRequest(tester);

    expect(find.byType(Shell), findsNothing);
    expect(find.text('Brakuje:'), findsOneWidget);
    expect(_settings, findsOneWidget);

    await tester.tap(_settings);
    await tester.pump();
    expect(os.settingsOpened, 1);
    expect(find.byType(PermissionsScreen), findsOneWidget);
  });

  testWidgets('lista braków zawiera tylko to, czego naprawdę brakuje', (tester) async {
    os.defaultStatus = _denied;
    os.status[Permission.locationWhenInUse.value] = _granted;
    os.status[Permission.bluetoothScan.value] = _granted;
    await _pumpGate(tester);

    await _tapRequest(tester);

    expect(find.byType(Shell), findsNothing);
    expect(find.textContaining('Lokalizacja (wykrywanie'), findsNothing);
    expect(find.textContaining('Bluetooth: wyszukiwanie'), findsNothing);
    expect(find.textContaining('Bluetooth: bycie widocznym'), findsOneWidget);
    expect(find.textContaining('Bluetooth: łączenie'), findsOneWidget);
  });

  testWidgets('powrót z ustawień systemu z nadanymi uprawnieniami wpuszcza do aplikacji', (tester) async {
    os.onRequest = _permanent;
    await _pumpGate(tester);
    await _tapRequest(tester);
    expect(find.byType(PermissionsScreen), findsOneWidget);

    // Użytkownik nadaje uprawnienia w ustawieniach i wraca do aplikacji.
    os.grantAll();
    final b = tester.binding;
    b.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    b.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    b.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    b.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    b.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    b.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await tester.pump();

    expect(find.byType(Shell), findsOneWidget);
    expect(find.byType(PermissionsScreen), findsNothing);
  });

  testWidgets('Android 11 (sdk 30): wymagana jest tylko lokalizacja, bez uprawnień Bluetooth', (tester) async {
    os.sdkInt = 30;
    os.defaultStatus = _denied;
    os.status[Permission.locationWhenInUse.value] = _granted;
    await _pumpGate(tester);

    expect(find.byType(Shell), findsOneWidget);
    expect(find.byType(PermissionsScreen), findsNothing);
  });

  testWidgets('bez bramki (host testowy, Windows): aplikacja startuje bez ekranu uprawnień', (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final env = Env();
    await tester.pumpWidget(ProviderScope(overrides: env.overrides, child: const SztafetaApp()));
    await tester.pump();
    await tester.pump();

    expect(find.byType(Shell), findsOneWidget);
    expect(find.byType(PermissionsScreen), findsNothing);
    expect(os.requestCalls, 0);
  });

  testWidgets('poza Androidem (kanał radia niewspierany) obowiązuje pełna lista uprawnień', (tester) async {
    // Wersja nieznana (sdk 0): prosimy o wszystko, także o Bluetooth i Wi-Fi w pobliżu.
    RadioChannel.instance.supportedOverride = false;
    os.onRequest = _denied;
    await _pumpGate(tester);

    expect(find.byType(PermissionsScreen), findsOneWidget);
    await _tapRequest(tester);
    expect(find.textContaining('(Wi-Fi)'), findsOneWidget);
    expect(find.textContaining('Bluetooth: łączenie'), findsOneWidget);
  });
}
