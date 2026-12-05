import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/app.dart';
import 'app/boot.dart';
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
  final boot = await bootApp(mock: kMock || _gallery, mockRole: role);

  runApp(
    ProviderScope(
      overrides: boot.overrides,
      child: const SztafetaApp(gallery: _gallery),
    ),
  );
}
