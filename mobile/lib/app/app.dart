import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../contracts/app_repository.dart';
import '../features/permissions/permissions_screen.dart';
import '../ui/gallery_screen.dart';
import '../ui/theme.dart';
import '../ui/tokens.dart';
import 'background_relay.dart';
import 'background_service.dart';
import 'gps_source.dart';
import 'providers.dart';
import 'shell.dart';
import 'theme_choice.dart';

/// Korzeń aplikacji: motyw ciemny albo jasny (wybór w ustawieniach, domyślnie wg systemu).
/// `gallery` otwiera wzornik zamiast powłoki.
/// `permissionGate` (prawdziwy start na Androidzie) pokazuje najpierw ekran uprawnień:
/// bez uprawnień Bluetooth i lokalizacji nie ruszy ani mesh (Nearby), ani GPS.
///
/// Tokeny kolorów to stałe czytane w chwili malowania ([SzTheme]), więc zmiana motywu nie przebuduje
/// widżetów `const`. Dlatego `MaterialApp` dostaje klucz zależny od jasności i po zmianie jest montowany
/// od nowa (zamykają się też ekrany wypchnięte na Navigator, np. „Łączność”). Bramka uprawnień
/// stoi PONAD `MaterialApp`, więc jej stan i usługa w tle przeżywają zmianę motywu.
class SztafetaApp extends ConsumerStatefulWidget {
  const SztafetaApp({super.key, this.gallery = false, this.permissionGate = false});

  final bool gallery;
  final bool permissionGate;

  @override
  ConsumerState<SztafetaApp> createState() => _SztafetaAppState();
}

class _SztafetaAppState extends ConsumerState<SztafetaApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    SzTheme.apply(Brightness.dark);
    super.dispose();
  }

  /// Motyw systemu zmienił się w locie (liczy się tylko przy wyborze „Systemowy”).
  @override
  void didChangePlatformBrightness() => setState(() {});

  @override
  Widget build(BuildContext context) {
    final choice = ref.watch(themeChoiceProvider);
    final brightness = choice.resolve(WidgetsBinding.instance.platformDispatcher.platformBrightness);
    // Przed zbudowaniem drzewa: wszystkie tokeny czytają już nową paletę.
    SzTheme.apply(brightness);

    Widget app(Widget home) {
      final icons = brightness == Brightness.light ? Brightness.dark : Brightness.light;
      final overlay = SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: icons,
        statusBarBrightness: brightness,
        systemNavigationBarColor: SzTheme.palette.background,
        systemNavigationBarIconBrightness: icons,
        systemNavigationBarDividerColor: Colors.transparent,
      );
      return MaterialApp(
        key: ValueKey(brightness),
        title: 'SZTAFETA',
        debugShowCheckedModeBanner: false,
        theme: buildSztafetaTheme(),
        darkTheme: buildSztafetaTheme(),
        themeMode: brightness == Brightness.light ? ThemeMode.light : ThemeMode.dark,
        builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(value: overlay, child: child!),
        home: home,
      );
    }

    if (widget.gallery) return app(const GalleryScreen());
    if (widget.permissionGate) return PermissionGate(appBuilder: app);
    return app(const Shell());
  }
}

/// Ekran uprawnień przed powłoką (spec 07 §6: jedno dotknięcie). Po nadaniu uprawnień
/// źródło GPS jest podpinane ponownie — strumień założony przy starcie, bez uprawnienia, jest pusty —
/// a na Androidzie startuje synchronizacja w tle ([BackgroundSync]: usługa pierwszoplanowa
/// i powiadomienia), dopóki aplikacja jest jeszcze na pierwszym planie.
///
/// Bramka jest ponad `MaterialApp` ([appBuilder] dostaje ekran startowy i zwraca aplikację), żeby
/// ponowny montaż aplikacji po zmianie motywu nie wyzerował `_granted` ani nie zatrzymał usługi w tle.
class PermissionGate extends ConsumerStatefulWidget {
  const PermissionGate({super.key, required this.appBuilder});

  final Widget Function(Widget home) appBuilder;

  @override
  ConsumerState<PermissionGate> createState() => _PermissionGateState();
}

class _PermissionGateState extends ConsumerState<PermissionGate> {
  bool _granted = false;
  BackgroundSync? _background;
  BatteryGovernor? _battery;

  void _onGranted() {
    if (!mounted || _granted) return;
    final stack = ref.read(appStackProvider);
    stack?.position.useGps(geolocatorPositions());
    // Tylko prawdziwy stos (nie dane wzorcowe); poza Androidem BackgroundSync.start zwraca null,
    // a regulator baterii nie dostaje odczytów i nic nie robi.
    if (stack != null) {
      unawaited(_startBackground(ref.read(appRepositoryProvider)));
      _battery ??= BatteryGovernor(getMode: () => stack.sync.mode, setMode: stack.sync.setSyncMode)..start();
    }
    setState(() => _granted = true);
  }

  Future<void> _startBackground(AppRepository repository) async {
    final background = await BackgroundSync.start(repository);
    if (!mounted) {
      await background?.dispose();
      return;
    }
    _background = background;
  }

  @override
  void dispose() {
    unawaited(_background?.dispose());
    _battery?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return widget.appBuilder(_granted ? const Shell() : PermissionsScreen(onGranted: _onGranted));
  }
}
