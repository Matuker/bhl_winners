import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/app.dart';
import 'app/boot.dart';
import 'app/boot_error.dart';
import 'contracts/models.dart';

/// `--dart-define=GALLERY=true`: wzornik komponentów zamiast powłoki.
const bool _gallery = bool.fromEnvironment('GALLERY');

/// `--dart-define=DEMO_ROLE=driver|facility|warehouse|resident`: tożsamość mocka przy
/// starcie, tylko do podglądu ekranów (działa z `MOCK=true`).
const String _demoRole = String.fromEnvironment('DEMO_ROLE');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final role = Role.values.where((r) => r.name == _demoRole).firstOrNull;
  // Wzornik nie potrzebuje węzła ani sieci: zawsze dane wzorcowe.
  await launchApp(() => bootApp(mock: kMock || _gallery, mockRole: role), gallery: _gallery);
}

/// Uruchamia aplikację po starcie [boot]; gdy start rzuci wyjątek (uszkodzona baza,
/// `path_provider`), pokazuje ekran z komunikatem zamiast białego ekranu.
Future<void> launchApp(Future<AppBoot> Function() boot, {bool gallery = false}) async {
  final AppBoot started;
  try {
    started = await boot();
  } catch (e) {
    runApp(BootErrorApp(error: e));
    return;
  }
  runApp(
    ProviderScope(
      overrides: started.overrides,
      child: SztafetaApp(
        gallery: gallery,
        // Ekran uprawnień tylko przy prawdziwym starcie na Androidzie (nie we wzorniku, nie na danych wzorcowych).
        permissionGate: !gallery && !kMock && !kIsWeb && Platform.isAndroid,
      ),
    ),
  );
}
