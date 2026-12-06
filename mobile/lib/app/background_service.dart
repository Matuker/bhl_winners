// Synchronizacja i powiadomienia w tle (Android): cienki most do kanału `pl.sztafeta/background`
// (MainActivity.kt → BackgroundBridge.kt, SyncForegroundService.kt) i spinający go [BackgroundSync].
// iOS nie ma tego kanału: poza Androidem wszystko jest no-op, a [BackgroundSync.start] zwraca `null`.

import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show debugPrint, kIsWeb, visibleForTesting;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../contracts/app_repository.dart';
import '../features/permissions/mesh_permissions.dart';
import 'background_notifier.dart';

/// Kanał `pl.sztafeta/background`: usługa pierwszoplanowa i powiadomienia. Poza Androidem nic nie robi.
class BackgroundService implements BackgroundSink {
  BackgroundService({@visibleForTesting bool? supported}) : supported = supported ?? (!kIsWeb && Platform.isAndroid);

  static const MethodChannel _channel = MethodChannel('pl.sztafeta/background');

  /// Android (na iOS kanału nie ma).
  final bool supported;

  /// Uruchamia usługę z treścią [text]; `false`, gdy system odmówił (aplikacja działa dalej bez niej).
  Future<bool> start(String text) async => await _invoke<bool>('start', {'text': text}) ?? false;

  Future<void> stop() => _invoke<void>('stop');

  /// Czy usługa działa (wiersz „Praca w tle” na ekranie Łączność).
  Future<bool> isRunning() async => await _invoke<bool>('isRunning') ?? false;

  @override
  void updateStatus(String text) => unawaited(_invoke<void>('update', {'text': text}));

  @override
  void notify(int id, String title, String body, {bool alarm = false}) =>
      unawaited(_invoke<bool>('notify', {'id': id, 'title': title, 'body': body, 'alarm': alarm}));

  @override
  void cancel(int id) => unawaited(_invoke<void>('cancel', {'id': id}));

  Future<T?> _invoke<T>(String method, [Map<String, Object?>? args]) async {
    if (!supported) return null;
    try {
      return await _channel.invokeMethod<T>(method, args);
    } on PlatformException catch (e) {
      debugPrint('Kanał pl.sztafeta/background, $method: ${e.code} ${e.message}');

      return null;
    } on MissingPluginException {
      return null;
    }
  }
}

/// Synchronizacja w tle po przejściu bramki uprawnień: usługa pierwszoplanowa (proces i silnik
/// Fluttera żyją przy wygaszonym ekranie), [BackgroundNotifier] na strumieniach repozytorium
/// i stan cyklu życia aplikacji (powiadomienia tylko poza pierwszym planem).
class BackgroundSync {
  BackgroundSync._(this._service, this._notifier);

  /// Co tyle Dart potwierdza usłudze, że żyje (przedłuża jej blokadę uśpienia, limit 30 min).
  static const Duration heartbeat = Duration(minutes: 10);

  final BackgroundService _service;
  final BackgroundNotifier _notifier;
  AppLifecycleListener? _lifecycle;
  Timer? _heartbeat;
  bool _disposed = false;

  /// Startuje wszystko na Androidzie (aplikacja musi być na pierwszym planie); poza nim zwraca `null`.
  static Future<BackgroundSync?> start(AppRepository repository, {BackgroundService? service}) async {
    final s = service ?? BackgroundService();
    if (!s.supported) return null;

    await ensureNotificationPermissionOnce();

    final state = WidgetsBinding.instance.lifecycleState;
    final notifier = BackgroundNotifier(
      repository: repository,
      sink: s,
      foreground: state == null || state == AppLifecycleState.resumed,
    );
    final sync = BackgroundSync._(s, notifier);
    sync._lifecycle = AppLifecycleListener(
      onStateChange: (state) => notifier.foreground = state == AppLifecycleState.resumed,
    );
    notifier.start();

    final started = await s.start(notifier.statusText ?? 'Łączenie…');
    if (!started) {
      debugPrint('Usługa synchronizacji w tle nie wystartowała; powiadomienia działają, dopóki żyje proces.');
    }

    sync._heartbeat = Timer.periodic(heartbeat, (_) => sync._beat());

    return sync;
  }

  void _beat() {
    if (_disposed) return;
    // Pusty tekst: usługa zostawia treść, tylko przedłuża blokadę.
    _service.updateStatus(_notifier.statusText ?? '');
  }

  /// Zatrzymuje usługę i notifier. Idempotentne.
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _heartbeat?.cancel();
    _lifecycle?.dispose();
    await _notifier.dispose();
    await _service.stop();
  }
}
