import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/app.dart';
import 'app/providers.dart';
import 'contracts/models.dart';
import 'mock/mock_repository.dart';

/// `--dart-define=GALLERY=true`: wzornik komponentów zamiast powłoki.
const bool _gallery = bool.fromEnvironment('GALLERY');

/// `--dart-define=DEMO_ROLE=driver|facility|warehouse|resident`: tożsamość mocka przy
/// starcie, tylko do podglądu ekranów.
const String _demoRole = String.fromEnvironment('DEMO_ROLE');

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  final role = Role.values.where((r) => r.name == _demoRole).firstOrNull;
  final identityService = MockIdentityService.forRole(role ?? Role.resident);

  runApp(
    ProviderScope(
      overrides: [identityServiceProvider.overrideWithValue(identityService)],
      child: const SztafetaApp(gallery: _gallery),
    ),
  );
}
