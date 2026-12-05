import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/permissions/permissions_screen.dart';
import '../ui/gallery_screen.dart';
import '../ui/theme.dart';
import 'gps_source.dart';
import 'providers.dart';
import 'shell.dart';

/// Korzeń aplikacji: jeden, ciemny motyw. `gallery` otwiera wzornik zamiast powłoki.
/// `permissionGate` (prawdziwy start na Androidzie) pokazuje najpierw ekran uprawnień:
/// bez uprawnień Bluetooth i lokalizacji nie ruszy ani mesh (Nearby), ani GPS.
class SztafetaApp extends StatelessWidget {
  const SztafetaApp({super.key, this.gallery = false, this.permissionGate = false});

  final bool gallery;
  final bool permissionGate;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'SZTAFETA',
      debugShowCheckedModeBanner: false,
      theme: buildSztafetaTheme(),
      darkTheme: buildSztafetaTheme(),
      themeMode: ThemeMode.dark,
      home: gallery ? const GalleryScreen() : (permissionGate ? const PermissionGate() : const Shell()),
    );
  }
}

/// Ekran uprawnień przed powłoką (spec 07 §6: jedno dotknięcie). Po nadaniu uprawnień
/// źródło GPS jest podpinane ponownie — strumień założony przy starcie, bez uprawnienia, jest pusty.
class PermissionGate extends ConsumerStatefulWidget {
  const PermissionGate({super.key});

  @override
  ConsumerState<PermissionGate> createState() => _PermissionGateState();
}

class _PermissionGateState extends ConsumerState<PermissionGate> {
  bool _granted = false;

  void _onGranted() {
    if (!mounted || _granted) return;
    ref.read(appStackProvider)?.position.useGps(geolocatorPositions());
    setState(() => _granted = true);
  }

  @override
  Widget build(BuildContext context) {
    if (_granted) return const Shell();
    return PermissionsScreen(onGranted: _onGranted);
  }
}
