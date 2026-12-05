// Harmonogram okien synchronizacji (docs/spec/07-mobile.md, sekcja 4). Bez zależności od rdzenia:
// steruje transportami i wywołuje zwrotnie kontakt z serwerem.

import 'dart:async';

import '../../contracts/peer_link.dart';

enum SyncMode { demo, normal, saver }

class ModeProfile {
  const ModeProfile({this.meshWindow, this.meshEvery, required this.serverEvery});

  /// null = mesh działa ciągle.
  final Duration? meshWindow;
  final Duration? meshEvery;
  final Duration serverEvery;
  bool get meshAlways => meshWindow == null;
}

const Map<SyncMode, ModeProfile> kSyncProfiles = {
  SyncMode.demo: ModeProfile(serverEvery: Duration(seconds: 3)),
  SyncMode.normal: ModeProfile(
      meshWindow: Duration(seconds: 15), meshEvery: Duration(seconds: 60), serverEvery: Duration(seconds: 30)),
  SyncMode.saver: ModeProfile(
      meshWindow: Duration(seconds: 10), meshEvery: Duration(minutes: 5), serverEvery: Duration(minutes: 2)),
};

class SchedulerState {
  const SchedulerState({
    required this.mode,
    required this.meshOpen,
    this.nextServerAt,
    this.nextMeshWindowAt,
  });
  final SyncMode mode;
  final bool meshOpen;
  final DateTime? nextServerAt;

  /// Kiedy otworzy się następne okno mesh (null, gdy otwarte teraz w trybie ciągłym).
  final DateTime? nextMeshWindowAt;
}

class SyncScheduler {
  SyncScheduler({
    required this.onServerTick,
    this.onMeshWindow,
    this.transports = const [],
    this.onError,
    SyncMode mode = SyncMode.normal,
    DateTime Function()? now,
  })  : _mode = mode,
        _now = now ?? DateTime.now;

  /// Kontakt z serwerem; nie nakłada się na poprzedni, jeszcze trwający.
  final Future<void> Function() onServerTick;
  final void Function(bool open)? onMeshWindow;
  final List<MeshTransport> transports;
  final void Function(Object error)? onError;
  final DateTime Function() _now;

  SyncMode _mode;
  bool _running = false;
  bool _open = false;
  bool _tickRunning = false;
  bool _rerun = false;
  Timer? _closeTimer;
  Timer? _openTimer;
  Timer? _serverTimer;
  DateTime? _nextServer;
  DateTime? _nextMesh;
  late final StreamController<SchedulerState> _states = StreamController<SchedulerState>.broadcast();

  SyncMode get mode => _mode;
  bool get meshOpen => _open;
  SchedulerState get state =>
      SchedulerState(mode: _mode, meshOpen: _open, nextServerAt: _nextServer, nextMeshWindowAt: _nextMesh);

  Stream<SchedulerState> get stateStream async* {
    yield state;
    yield* _states.stream;
  }

  ModeProfile get _p => kSyncProfiles[_mode]!;

  // ---------------------------------------------------------------- sterowanie

  void start() {
    if (_running) return;
    _running = true;
    _replan();
  }

  Future<void> stop() async {
    if (!_running) return;
    _running = false;
    _closeTimer?.cancel();
    _openTimer?.cancel();
    _serverTimer?.cancel();
    _nextServer = null;
    _nextMesh = null;
    await _setOpen(false);
  }

  void setMode(SyncMode m) {
    if (m == _mode) return;
    _mode = m;
    if (_running) _replan();
  }

  /// Lokalne zdarzenie klasy 0 albo 1: okno mesh i kontakt z serwerem NATYCHMIAST.
  void kick({required int priorityClass}) {
    if (!_running || priorityClass > 1) return;
    _planMeshFromNow();
    _planServer(immediate: true);
  }

  void _replan() {
    _planMeshFromNow();
    _planServer(immediate: true);
  }

  // ---------------------------------------------------------------- mesh

  void _planMeshFromNow() {
    _closeTimer?.cancel();
    _openTimer?.cancel();
    final p = _p;
    _setOpen(true);
    if (p.meshAlways) {
      _nextMesh = null;
    } else {
      _closeTimer = Timer(p.meshWindow!, () {
        _setOpen(false);
      });
      _scheduleOpen(p.meshEvery!);
    }
    _emit();
  }

  void _scheduleOpen(Duration after) {
    _nextMesh = _now().add(after);
    _openTimer = Timer(after, () {
      if (_running) _planMeshFromNow();
    });
  }

  Future<void> _setOpen(bool open) async {
    if (_open == open) {
      return;
    }
    _open = open;
    _emit();
    try {
      onMeshWindow?.call(open);
    } catch (e) {
      onError?.call(e);
    }
    for (final t in transports) {
      try {
        await (open ? t.start() : t.stop());
      } catch (e) {
        onError?.call(e);
      }
    }
  }

  // ---------------------------------------------------------------- serwer

  void _planServer({required bool immediate}) {
    _serverTimer?.cancel();
    if (!_running) return;
    if (immediate) {
      _runTick();
    }
    _scheduleServer();
  }

  void _scheduleServer() {
    final every = _p.serverEvery;
    _nextServer = _now().add(every);
    _serverTimer = Timer(every, () {
      if (!_running) return;
      _runTick();
      _scheduleServer();
    });
    _emit();
  }

  void _runTick() {
    if (_tickRunning) {
      _rerun = true; // nie nakładamy się; po zakończeniu poprzedniego wykonamy jeszcze jeden
      return;
    }
    _tickRunning = true;
    unawaited(() async {
      try {
        await onServerTick();
      } catch (e) {
        onError?.call(e);
      } finally {
        _tickRunning = false;
        if (_rerun && _running) {
          _rerun = false;
          _runTick();
        } else {
          _rerun = false;
        }
      }
    }());
  }

  void _emit() {
    if (!_states.isClosed) _states.add(state);
  }
}
