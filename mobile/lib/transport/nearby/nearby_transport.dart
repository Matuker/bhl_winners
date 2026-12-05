// Transport Nearby Connections (docs/spec/07-mobile.md, sekcje 4 i 8).
//
// Strategia P2P_CLUSTER, usługa `pl.sztafeta.mesh`. Urządzenie jednocześnie rozgłasza
// i wykrywa; połączenia przyjmuje automatycznie (bezpieczeństwo zapewniają podpisy zdarzeń).
// Jedno połączenie = jedno PeerLink; jedna ramka = jedna wiadomość BYTES (do 32 KB).
//
// Para urządzeń A i B widzi się nawzajem, więc oba mogłyby poprosić o połączenie naraz.
// Reguła: o połączenie prosi urządzenie o MNIEJSZYM identyfikatorze ("kanoniczny" kierunek);
// drugie prosi dopiero po zwłoce, gdyby tamto nie zadziałało. Gdyby mimo to powstały dwa
// połączenia, zostaje kanoniczne — obie strony stosują tę samą regułę.

import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/services.dart' show PlatformException;
import 'package:nearby_connections/nearby_connections.dart';

import '../../contracts/peer_link.dart';
import 'radio_monitor.dart';

const String kNearbyServiceId = 'pl.sztafeta.mesh';
const int kNearbyMaxFrame = 32 * 1024;

typedef TransportLog = void Function(String message);

String randomDeviceId([Random? rnd]) {
  final r = rnd ?? Random.secure();
  return List.generate(3, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
}

/// Limit czasu od prośby o połączenie do jego rozpoczęcia. Zmierzone zestawienie po samym
/// Bluetooth (tryb samolotowy): ok. 6,5 s. Po limicie próba liczy się jako nieudana i jest ponawiana.
const Duration kNearbyRequestTimeout = Duration(seconds: 12);

/// Limit czasu od rozpoczęcia połączenia do jego wyniku (zmierzone: poniżej 1 s).
const Duration kNearbyAcceptTimeout = Duration(seconds: 10);

/// Przerwa przed kolejną próbą połączenia po [fails] nieudanych: 2 s, 4 s, 8 s i dalej 8 s.
/// Pierwsza próba po wykryciu ([initial]) idzie od razu. Krótko, bo na granicy zasięgu wykrycie
/// bywa chwilowe, a długie przerwy wyglądały w terenie jak „telefony nie mogą się znaleźć”.
Duration nearbyRetryBackoff({required bool initial, required int fails}) =>
    Duration(seconds: initial ? 0 : min(8, 2 << min(fails, 4)));

class _Pending {
  _Pending(this.name, this.incoming, this.canonical);
  final String name;
  final bool incoming;
  final bool canonical;
  bool rejectedByUs = false;
}

class _NearbyLink implements PeerLink {
  _NearbyLink(this._owner, this.endpointId, this.peerId, this.canonical);

  final NearbyTransport _owner;
  final String endpointId;
  final bool canonical;
  final StreamController<Uint8List> _frames = StreamController<Uint8List>();
  bool _closed = false;

  @override
  final String peerId;

  @override
  TransportKind get kind => TransportKind.nearby;

  @override
  Stream<Uint8List> get frames => _frames.stream;

  bool get isClosed => _closed;

  @override
  Future<void> send(Uint8List frame) async {
    if (_closed) throw StateError('Połączenie z $peerId jest zamknięte');
    if (frame.length > kNearbyMaxFrame) {
      throw ArgumentError('Ramka ${frame.length} B przekracza limit $kNearbyMaxFrame B');
    }
    try {
      await Nearby().sendBytesPayload(endpointId, frame);
    } on PlatformException catch (e) {
      _owner._log('BŁĄD wysyłania do $peerId (${frame.length} B): ${e.code} ${e.message}');
      rethrow;
    }
  }

  @override
  Future<void> close() => _owner._closeLink(this, 'zamknięte lokalnie', disconnect: true);

  void _finish() {
    if (_closed) return;
    _closed = true;
    if (!_frames.isClosed) _frames.close();
  }
}

class NearbyTransport implements MeshTransport {
  NearbyTransport({String? deviceId, RadioMonitor? radioMonitor, TransportLog? onLog})
      : deviceId = deviceId ?? randomDeviceId(),
        _radio = radioMonitor ?? RadioMonitor(),
        _onLog = onLog;

  /// Krótki identyfikator urządzenia — jest zarazem nazwą rozgłaszaną i peerId po drugiej stronie.
  final String deviceId;

  final RadioMonitor _radio;
  final TransportLog? _onLog;
  final Random _rnd = Random();

  final StreamController<PeerLink> _links = StreamController<PeerLink>.broadcast();
  final StreamController<int> _peers = StreamController<int>.broadcast();

  final Map<String, String> _endpoints = {}; // endpointId -> nazwa (wykryte)
  final Map<String, _NearbyLink> _linkByName = {};
  final Map<String, _Pending> _pending = {}; // endpointId -> trwające zestawianie
  final Map<String, Timer> _attempts = {}; // nazwa -> próba w toku (limit czasu)
  final Map<String, Timer> _connectTimers = {}; // endpointId -> zaplanowane łączenie
  final Map<String, int> _failures = {}; // nazwa -> liczba nieudanych prób z rzędu
  final Map<String, List<Uint8List>> _early = {}; // ramki sprzed rejestracji połączenia

  StreamSubscription<RadioState>? _radioSub;
  Timer? _watchdog;
  Future<void> _chain = Future.value();
  bool _running = false;
  bool _active = false; // rozgłaszanie i wykrywanie uruchomione
  DateTime _lastRestart = DateTime.fromMillisecondsSinceEpoch(0);
  int _lastPeerCount = -1;

  @override
  TransportKind get kind => TransportKind.nearby;

  @override
  Stream<PeerLink> get links => _links.stream;

  @override
  Stream<int> get peersInRange async* {
    yield _peerCount();
    yield* _peers.stream;
  }

  @override
  Stream<RadioState> get radio async* {
    final l = _radio.last;
    if (l != null) yield l;
    yield* _radio.states;
  }

  /// Aktualne połączenia (do podglądu w ekranie diagnostycznym).
  List<PeerLink> get activeLinks => List.unmodifiable(_linkByName.values);

  void _log(String m) => _onLog?.call(m);

  // ---------------------------------------------------------------- start / stop

  @override
  Future<void> start() async {
    if (_running) return;
    _running = true;
    _log('Start transportu Nearby, urządzenie $deviceId, usługa $kNearbyServiceId');
    _radioSub = _radio.states.listen((_) => _enqueue(_sync));
    await _radio.start();
    _watchdog = Timer.periodic(const Duration(seconds: 15), (_) => _enqueue(_watch));
    await _enqueue(_sync);
  }

  @override
  Future<void> stop() async {
    if (!_running) return;
    _running = false;
    _log('Stop transportu Nearby');
    _watchdog?.cancel();
    _watchdog = null;
    await _radioSub?.cancel();
    _radioSub = null;
    await _radio.stop();
    for (final t in _connectTimers.values) {
      t.cancel();
    }
    _connectTimers.clear();
    for (final t in _attempts.values) {
      t.cancel();
    }
    _attempts.clear();
    await _enqueue(() async {
      await _stopRadios();
      _active = false;
      for (final l in _linkByName.values.toList()) {
        l._finish();
      }
      _linkByName.clear();
      _pending.clear();
      _endpoints.clear();
      _failures.clear();
      _emitPeers();
    });
  }

  Future<void> _enqueue(Future<void> Function() job) {
    final next = _chain.then((_) => job()).catchError((Object e) {
      _log('BŁĄD wewnętrzny: $e');
    });
    _chain = next;
    return next;
  }

  bool _ready() {
    final s = _radio.last;
    if (s == null) return false;
    return s.permissionsGranted && s.bluetoothOn && s.locationOn;
  }

  /// Dopasowuje rozgłaszanie/wykrywanie do stanu radia.
  Future<void> _sync() async {
    if (!_running) return;
    final s = _radio.last;
    if (s != null) {
      _log('Radio: samolot=${s.airplaneMode ? "TAK" : "nie"}, Bluetooth=${s.bluetoothOn ? "wł." : "WYŁ."}, '
          'lokalizacja=${s.locationOn ? "wł." : "WYŁ."}, uprawnienia=${s.permissionsGranted ? "OK" : "BRAK"}');
    }
    if (_ready()) {
      if (!_active) await _startRadios();
    } else if (_active) {
      _log('Radio niegotowe — wstrzymuję rozgłaszanie i wykrywanie');
      await _stopRadios();
      _active = false;
      _endpoints.clear();
      for (final t in _connectTimers.values) {
        t.cancel();
      }
      _connectTimers.clear();
      _emitPeers();
    }
  }

  Future<void> _watch() async {
    if (!_running) return;
    await _radio.refresh();
    if (_ready() && !_active) {
      await _startRadios();
    } else if (_active &&
        _endpoints.isEmpty &&
        _linkByName.isEmpty &&
        DateTime.now().difference(_lastRestart) > const Duration(seconds: 40)) {
      _log('Nikogo nie widać od dłuższego czasu — restartuję rozgłaszanie i wykrywanie');
      await _startRadios();
    }
  }

  Future<void> _stopRadios() async {
    await _swallow(() => Nearby().stopAdvertising());
    await _swallow(() => Nearby().stopDiscovery());
  }

  Future<void> _swallow(Future<void> Function() f) async {
    try {
      await f();
    } catch (_) {}
  }

  Future<void> _startRadios() async {
    _lastRestart = DateTime.now();
    await _stopRadios();
    var ok = true;
    try {
      final a = await Nearby().startAdvertising(
        deviceId,
        Strategy.P2P_CLUSTER,
        onConnectionInitiated: _onInitiated,
        onConnectionResult: _onResult,
        onDisconnected: _onDisconnected,
        serviceId: kNearbyServiceId,
      );
      _log(a ? 'Rozgłaszanie uruchomione' : 'BŁĄD: rozgłaszanie nie wystartowało (zwrócono false)');
      ok = ok && a;
    } on PlatformException catch (e) {
      final already = '${e.message}'.contains('ALREADY');
      _log(already ? 'Rozgłaszanie już działa' : 'BŁĄD rozgłaszania: ${e.code} ${e.message}');
      ok = ok && already;
    }
    try {
      final d = await Nearby().startDiscovery(
        deviceId,
        Strategy.P2P_CLUSTER,
        onEndpointFound: _onFound,
        onEndpointLost: _onLost,
        serviceId: kNearbyServiceId,
      );
      _log(d ? 'Wykrywanie uruchomione' : 'BŁĄD: wykrywanie nie wystartowało (zwrócono false)');
      ok = ok && d;
    } on PlatformException catch (e) {
      final already = '${e.message}'.contains('ALREADY');
      _log(already ? 'Wykrywanie już działa' : 'BŁĄD wykrywania: ${e.code} ${e.message}');
      ok = ok && already;
    }
    // Gdy coś się nie udało, _active zostaje false i watchdog spróbuje za 15 s.
    _active = ok;
  }

  // ---------------------------------------------------------------- wykrywanie

  int _peerCount() {
    final names = <String>{..._endpoints.values, ..._linkByName.keys};
    return names.length;
  }

  void _emitPeers() {
    final n = _peerCount();
    if (n != _lastPeerCount) {
      _lastPeerCount = n;
      if (!_peers.isClosed) _peers.add(n);
    }
  }

  void _onFound(String id, String name, String serviceId) {
    if (!_running) return;
    if (name == deviceId) {
      _log('Wykryto własne rozgłaszanie ($id) — pomijam');
      return;
    }
    // Ten sam telefon mógł wrócić pod nowym endpointId — stary wpis jest nieaktualny.
    final stale = _endpoints.entries.where((e) => e.value == name && e.key != id).map((e) => e.key).toList();
    for (final s in stale) {
      _endpoints.remove(s);
      _connectTimers.remove(s)?.cancel();
    }
    _endpoints[id] = name;
    _log('Wykryto $name ($id)');
    _emitPeers();
    _scheduleConnect(id, initial: true);
  }

  void _onLost(String? id) {
    if (id == null) return;
    final name = _endpoints.remove(id);
    _connectTimers.remove(id)?.cancel();
    if (name != null) _log('Utracono z zasięgu $name ($id)');
    _emitPeers();
  }

  // ---------------------------------------------------------------- łączenie

  bool _canonicalOutgoing(String name) => deviceId.compareTo(name) < 0;

  bool _inProgress(String name) =>
      _linkByName.containsKey(name) || _attempts.containsKey(name) || _pending.values.any((p) => p.name == name);

  void _scheduleConnect(String id, {bool initial = false}) {
    final name = _endpoints[id];
    if (name == null || !_running) return;
    _connectTimers.remove(id)?.cancel();
    final fails = _failures[name] ?? 0;
    final backoff = nearbyRetryBackoff(initial: initial, fails: fails);
    // Nie-kanoniczna strona czeka, żeby nie prosić równocześnie z drugą.
    final extra = _canonicalOutgoing(name) ? Duration.zero : Duration(milliseconds: 6000 + _rnd.nextInt(3000));
    _connectTimers[id] = Timer(backoff + extra, () {
      _connectTimers.remove(id);
      _enqueue(() => _connect(id));
    });
  }

  Future<void> _connect(String id) async {
    final name = _endpoints[id];
    if (name == null || !_running || !_active) return;
    if (_inProgress(name)) return;
    _attempts[name] = Timer(kNearbyRequestTimeout, () {
      if (_attempts.remove(name) != null) {
        _log('Przekroczono czas zestawiania połączenia z $name');
        _failures[name] = (_failures[name] ?? 0) + 1;
        _scheduleConnect(id);
      }
    });
    _log('Proszę o połączenie z $name');
    try {
      final sent = await Nearby().requestConnection(
        deviceId,
        id,
        onConnectionInitiated: _onInitiated,
        onConnectionResult: _onResult,
        onDisconnected: _onDisconnected,
      );
      if (!sent) throw PlatformException(code: 'false', message: 'requestConnection zwróciło false');
    } on PlatformException catch (e) {
      _attempts.remove(name)?.cancel();
      _failures[name] = (_failures[name] ?? 0) + 1;
      _log('BŁĄD prośby o połączenie z $name: ${e.code} ${e.message}');
      if (!'${e.message}'.contains('ALREADY_CONNECTED')) _scheduleConnect(id);
    }
  }

  void _onInitiated(String id, ConnectionInfo info) {
    final name = info.endpointName;
    final incoming = info.isIncomingConnection;
    final canonical = incoming == (name.compareTo(deviceId) < 0);
    _log('Połączenie ${incoming ? "przychodzące od" : "wychodzące do"} $name ($id)'
        '${canonical ? "" : " [niekanoniczne]"}');
    _enqueue(() async {
      if (!_running) {
        await _swallow(() => Nearby().rejectConnection(id));
        return;
      }
      final existing = _linkByName[name];
      final otherPending = _pending.entries.any((e) => e.key != id && e.value.name == name);
      var reject = false;
      if (existing != null && !existing.isClosed) {
        reject = existing.canonical || !canonical;
      } else if (otherPending) {
        // dwa zestawiania naraz: zostaje kanoniczne
        final other = _pending.entries.firstWhere((e) => e.key != id && e.value.name == name).value;
        reject = other.canonical || !canonical;
      }
      final p = _Pending(name, incoming, canonical);
      if (reject) {
        p.rejectedByUs = true;
        _pending[id] = p;
        _log('Odrzucam duplikat połączenia z $name ($id)');
        await _swallow(() => Nearby().rejectConnection(id));
        return;
      }
      _pending[id] = p;
      _attempts[name]?.cancel();
      _attempts[name] = Timer(kNearbyAcceptTimeout, () {
        if (_attempts.remove(name) != null) {
          _log('Przekroczono czas zestawiania połączenia z $name');
          _pending.remove(id);
        }
      });
      try {
        await Nearby().acceptConnection(id, onPayLoadRecieved: _onPayload);
      } on PlatformException catch (e) {
        _log('BŁĄD przyjmowania połączenia z $name: ${e.code} ${e.message}');
      }
    });
  }

  void _onResult(String id, Status status) {
    _enqueue(() async {
      final p = _pending.remove(id);
      final name = p?.name ?? _endpoints[id] ?? id;
      if (p == null || !p.rejectedByUs) _attempts.remove(name)?.cancel();
      if (status != Status.CONNECTED) {
        _log('Połączenie z $name nieudane: ${status.name}');
        if (p != null && p.rejectedByUs) return;
        _failures[name] = (_failures[name] ?? 0) + 1;
        if (_endpoints.containsKey(id) && !_linkByName.containsKey(name)) _scheduleConnect(id);
        return;
      }
      if (!_running) {
        await _swallow(() => Nearby().disconnectFromEndpoint(id));
        return;
      }
      final link = _NearbyLink(this, id, name, p?.canonical ?? true);
      final old = _linkByName[name];
      _linkByName[name] = link;
      _failures.remove(name);
      if (old != null) {
        _log('Zastępuję starsze połączenie z $name kanonicznym');
        old._finish();
        await _swallow(() => Nearby().disconnectFromEndpoint(old.endpointId));
      }
      _log('POŁĄCZONO z $name ($id)');
      _emitPeers();
      if (!_links.isClosed) _links.add(link);
      final early = _early.remove(id);
      if (early != null) {
        for (final b in early) {
          link._frames.add(b);
        }
      }
    });
  }

  void _onDisconnected(String id) {
    _enqueue(() async {
      _pending.remove(id);
      _NearbyLink? link;
      for (final l in _linkByName.values) {
        if (l.endpointId == id) link = l;
      }
      if (link == null) {
        _log('Rozłączono ($id) — bez aktywnego połączenia');
        return;
      }
      await _closeLink(link, 'rozłączone przez system lub drugą stronę', disconnect: false);
    });
  }

  Future<void> _closeLink(_NearbyLink link, String reason, {required bool disconnect}) async {
    if (link.isClosed && _linkByName[link.peerId] != link) return;
    link._finish();
    final wasCurrent = _linkByName[link.peerId] == link;
    if (wasCurrent) _linkByName.remove(link.peerId);
    _attempts.remove(link.peerId)?.cancel();
    _log('ROZŁĄCZONO z ${link.peerId}: $reason');
    if (disconnect) await _swallow(() => Nearby().disconnectFromEndpoint(link.endpointId));
    _emitPeers();
    if (wasCurrent && _running && _endpoints.containsKey(link.endpointId)) {
      _scheduleConnect(link.endpointId);
    }
  }

  // ---------------------------------------------------------------- dane

  void _onPayload(String id, Payload payload) {
    if (payload.type != PayloadType.BYTES) {
      _log('Pominięto ładunek typu ${payload.type.name} od $id');
      return;
    }
    final bytes = payload.bytes;
    if (bytes == null) return;
    for (final l in _linkByName.values) {
      if (l.endpointId == id) {
        if (!l._frames.isClosed) l._frames.add(bytes);
        return;
      }
    }
    (_early[id] ??= <Uint8List>[]).add(bytes); // połączenie jeszcze się rejestruje
  }
}
