// Transport LAN telefon<->telefon (docs/spec/07-mobile.md, sekcja 4).
//
// Rozgłoszenie UDP `SZ1|<device hex>|<port tcp>` co 2 s na porcie 47474, serwer TCP na porcie
// efemerycznym. Połączenie TCP inicjuje urządzenie o NIŻSZYM identyfikatorze; drugie tylko
// nasłuchuje, więc na parę urządzeń powstaje jedno PeerLink.
//
// Uzgodnienie (nie wychodzi poza transport): inicjator wysyła pierwszą ramką `SZ1|<id>|<port>`,
// przyjmujący odpowiada tym samym. Dopiero potem połączenie staje się PeerLink. Połączenie
// z ręcznego adresu może wyjść od urządzenia o WYŻSZYM identyfikatorze (nie zna ono id sąsiada
// przed uzgodnieniem) — wtedy niższe urządzenie zrywa je i samo łączy się z powrotem na port
// z uzgodnienia, więc kierunek jest zawsze kanoniczny.

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import '../../contracts/peer_link.dart';
import 'framing.dart';

const int kLanDiscoveryPort = 47474;
const Duration kLanBeaconEvery = Duration(seconds: 2);
typedef LanLog = void Function(String message);

class _LanLink implements PeerLink {
  _LanLink(this._owner, this._socket, this.peerId, this.remoteHost, this.remotePort);

  final LanTransport _owner;
  final Socket _socket;
  final String remoteHost;
  final int remotePort;
  final StreamController<Uint8List> _frames = StreamController<Uint8List>();
  bool _closed = false;

  @override
  final String peerId;

  @override
  TransportKind get kind => TransportKind.lan;

  @override
  Stream<Uint8List> get frames => _frames.stream;

  bool get isClosed => _closed;

  @override
  Future<void> send(Uint8List frame) async {
    if (_closed) throw StateError('Połączenie z $peerId jest zamknięte');
    final bytes = encodeFrame(frame); // FrameTooLarge przed zapisem
    _socket.add(bytes);
    await _socket.flush();
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _finish();
    try {
      await _socket.close();
    } catch (_) {}
    _socket.destroy();
  }

  void _finish() {
    if (_closed) return;
    _closed = true;
    _owner._linkEnded(this);
    if (!_frames.isClosed) _frames.close();
  }
}

class _Manual {
  _Manual(this.host, this.port);
  final String host;
  final int port;
  bool dialing = false;
  String? peerId; // po uzgodnieniu
}

class LanTransport implements MeshTransport {
  LanTransport({
    required this.deviceId,
    required this.label,
    this.discoveryPort = kLanDiscoveryPort,
    List<InternetAddress>? broadcastTargets,
    this.beaconEvery = kLanBeaconEvery,
    this.bindAddress,
    LanLog? onLog,
  })  : broadcastTargets = broadcastTargets ?? [InternetAddress('255.255.255.255')],
        _log = onLog ?? ((_) {});

  /// 8 bajtów, 16 znaków hex.
  final String deviceId;
  final String label;
  final int discoveryPort;
  final List<InternetAddress> broadcastTargets;
  final Duration beaconEvery;
  final InternetAddress? bindAddress;
  final LanLog _log;

  final StreamController<PeerLink> _links = StreamController<PeerLink>.broadcast();
  final StreamController<int> _peers = StreamController<int>.broadcast();

  ServerSocket? _server;
  RawDatagramSocket? _udp;
  Timer? _timer;
  bool _running = false;
  int _lastCount = -1;

  final Map<String, _LanLink> _byPeer = {};
  int _startGen = 0; // numer próby startu; `stop()` w trakcie `start()` unieważnia próbę
  final Set<String> _dialing = {}; // peerId z trwającym łączeniem
  final Map<String, ({DateTime seen, String host, int port})> _seen = {};
  final List<_Manual> _manual = [];

  @override
  TransportKind get kind => TransportKind.lan;

  @override
  Stream<PeerLink> get links => _links.stream;

  @override
  Stream<int> get peersInRange async* {
    yield _count();
    yield* _peers.stream;
  }

  @override
  Stream<RadioState> get radio => Stream<RadioState>.value(const RadioState());

  /// Port TCP po starcie (do ręcznego łączenia w testach).
  int? get tcpPort => _server?.port;

  List<PeerLink> get activeLinks => List.unmodifiable(_byPeer.values);

  // ---------------------------------------------------------------- start / stop

  @override
  Future<void> start() async {
    if (_running) return;
    _running = true;
    final gen = ++_startGen;
    // `stop()` (a nawet `stop()` i ponowny `start()`) w trakcie oczekiwania przerywa ten start.
    bool aborted() => !_running || gen != _startGen;
    final server = await ServerSocket.bind(bindAddress ?? InternetAddress.anyIPv4, 0);
    if (aborted()) {
      await server.close();
      return;
    }
    _server = server;
    server.listen(_onIncoming, onError: (Object e) => _log('BŁĄD serwera TCP: $e'));
    RawDatagramSocket? udp;
    try {
      udp = await RawDatagramSocket.bind(InternetAddress.anyIPv4, discoveryPort, reuseAddress: true);
    } on SocketException catch (e) {
      _log('BŁĄD: nie można nasłuchiwać rozgłoszeń UDP na porcie $discoveryPort: $e '
          '(zostaje ręczny adres sąsiada)');
    }
    if (aborted()) {
      udp?.close();
      return;
    }
    if (udp != null) {
      _udp = udp;
      udp.broadcastEnabled = true;
      udp.listen(_onUdp, onError: (Object e) => _log('BŁĄD UDP: $e'));
    }
    _log('LAN: start, urządzenie $deviceId ($label), TCP ${server.port}');
    _tick();
    _timer = Timer.periodic(beaconEvery, (_) => _tick());
  }

  @override
  Future<void> stop() async {
    if (!_running) return;
    _running = false;
    _timer?.cancel();
    _timer = null;
    _udp?.close();
    _udp = null;
    await _server?.close();
    _server = null;
    for (final l in _byPeer.values.toList()) {
      await l.close();
    }
    _byPeer.clear();
    _dialing.clear();
    _seen.clear();
    for (final m in _manual) {
      m.dialing = false;
      m.peerId = null;
    }
    _emitCount();
  }

  /// Ręczny adres sąsiada, gdy sieć blokuje rozgłoszenia. Łączenie ponawiane przy każdym takcie.
  void addManualPeer(String host, int port) {
    if (_manual.any((m) => m.host == host && m.port == port)) return;
    _manual.add(_Manual(host, port));
    if (_running) _tick();
  }

  // ---------------------------------------------------------------- takt

  void _tick() {
    if (!_running) return;
    final now = DateTime.now();
    _seen.removeWhere((_, v) => now.difference(v.seen) > beaconEvery * 3);
    _beacon();
    for (final m in _manual) {
      final linked = m.peerId != null && _byPeer.containsKey(m.peerId);
      if (!linked && !m.dialing) {
        m.dialing = true;
        _dial(m.host, m.port, manual: m).whenComplete(() => m.dialing = false);
      }
    }
    _emitCount();
  }

  void _beacon() {
    final udp = _udp;
    final port = _server?.port;
    if (udp == null || port == null) return;
    final data = 'SZ1|$deviceId|$port'.codeUnits;
    for (final t in broadcastTargets) {
      try {
        udp.send(data, t, discoveryPort);
      } on SocketException catch (e) {
        _log('BŁĄD rozgłaszania do ${t.address}: $e');
      }
    }
  }

  void _onUdp(RawSocketEvent ev) {
    if (ev != RawSocketEvent.read) return;
    final d = _udp?.receive();
    if (d == null) return;
    final p = _parseHello(String.fromCharCodes(d.data));
    if (p == null || p.$1 == deviceId) return; // własne i cudze pakiety
    final id = p.$1;
    final host = d.address.address;
    final fresh = !_seen.containsKey(id);
    _seen[id] = (seen: DateTime.now(), host: host, port: p.$2);
    if (fresh) _log('LAN: wykryto $id ($host:${p.$2})');
    if (deviceId.compareTo(id) < 0 && !_byPeer.containsKey(id) && _dialing.add(id)) {
      _dial(host, p.$2, expectId: id).whenComplete(() => _dialing.remove(id));
    }
    _emitCount();
  }

  (String, int)? _parseHello(String s) {
    final parts = s.split('|');
    if (parts.length != 3 || parts[0] != 'SZ1') return null;
    final port = int.tryParse(parts[2]);
    if (!RegExp(r'^[0-9a-f]{16}$').hasMatch(parts[1]) || port == null) return null;
    return (parts[1], port);
  }

  // ---------------------------------------------------------------- połączenia

  Future<void> _dial(String host, int port, {String? expectId, _Manual? manual}) async {
    Socket? sock;
    try {
      sock = await Socket.connect(host, port, timeout: const Duration(seconds: 3));
      if (!_running) {
        sock.destroy();
        return;
      }
      sock.setOption(SocketOption.tcpNoDelay, true);
      final myPort = _server?.port ?? 0;
      final reader = _FrameReader(sock);
      sock.add(encodeFrame(Uint8List.fromList('SZ1|$deviceId|$myPort'.codeUnits)));
      final hello = await reader.next(const Duration(seconds: 3));
      final p = hello == null ? null : _parseHello(String.fromCharCodes(hello));
      if (p == null) {
        // Brak odpowiedzi: sąsiad wyższy zerwał połączenie (sam oddzwoni) albo to nie SZTAFETA.
        sock.destroy();
        return;
      }
      final peer = p.$1;
      if ((expectId != null && peer != expectId) || deviceId.compareTo(peer) >= 0) {
        sock.destroy();
        return;
      }
      manual?.peerId = peer;
      _register(sock, reader, peer, host, p.$2);
    } catch (e) {
      _log('LAN: łączenie z $host:$port nie powiodło się: $e');
      sock?.destroy();
    }
  }

  void _onIncoming(Socket sock) {
    _handleIncoming(sock).catchError((Object e) {
      _log('LAN: połączenie przychodzące odrzucone: $e');
      sock.destroy();
    });
  }

  Future<void> _handleIncoming(Socket sock) async {
    sock.setOption(SocketOption.tcpNoDelay, true);
    final reader = _FrameReader(sock);
    final hello = await reader.next(const Duration(seconds: 3));
    final p = hello == null ? null : _parseHello(String.fromCharCodes(hello));
    if (p == null || !_running) {
      sock.destroy();
      return;
    }
    final peer = p.$1;
    final host = sock.remoteAddress.address;
    if (peer == deviceId) {
      sock.destroy();
      return;
    }
    if (deviceId.compareTo(peer) < 0) {
      // Zainicjował wyższy (ręczny adres): zrywamy i sami łączymy się kanonicznie.
      sock.destroy();
      if (!_byPeer.containsKey(peer) && _dialing.add(peer)) {
        _dial(host, p.$2, expectId: peer).whenComplete(() => _dialing.remove(peer));
      }
      return;
    }
    sock.add(encodeFrame(Uint8List.fromList('SZ1|$deviceId|${_server?.port ?? 0}'.codeUnits)));
    _register(sock, reader, peer, host, p.$2);
  }

  void _register(Socket sock, _FrameReader reader, String peer, String host, int port) {
    final old = _byPeer[peer];
    if (old != null) {
      old.close(); // nowe połączenie wygrywa (stare jest martwe)
    }
    final link = _LanLink(this, sock, peer, host, port);
    _byPeer[peer] = link;
    reader.attach(
      onFrame: (f) {
        if (!link._frames.isClosed) link._frames.add(f);
      },
      onEnd: (Object? err) {
        if (err != null) _log('LAN: połączenie z $peer przerwane: $err');
        link.close();
      },
    );
    _log('LAN: połączono z $peer ($host:$port)');
    if (!_links.isClosed) _links.add(link);
    _emitCount();
  }

  void _linkEnded(_LanLink l) {
    if (identical(_byPeer[l.peerId], l)) _byPeer.remove(l.peerId);
    for (final m in _manual) {
      if (m.peerId == l.peerId) m.peerId = null;
    }
    if (_running) _emitCount();
  }

  int _count() => {..._seen.keys, ..._byPeer.keys}.length;

  void _emitCount() {
    final n = _count();
    if (n != _lastCount) {
      _lastCount = n;
      if (!_peers.isClosed) _peers.add(n);
    }
  }
}

/// Czyta ramki z gniazda: najpierw pojedynczo (uzgodnienie), potem strumieniowo.
class _FrameReader {
  _FrameReader(Socket sock) {
    sock.listen(_onData, onError: (Object e) => _end(e), onDone: () => _end(null), cancelOnError: true);
    _sock = sock;
  }

  late final Socket _sock;
  final FrameDecoder _dec = FrameDecoder();
  final List<Uint8List> _queue = [];
  Completer<Uint8List?>? _waiter;
  void Function(Uint8List)? _onFrame;
  void Function(Object?)? _onEnd;
  bool _ended = false;
  Object? _endErr;

  void _onData(Uint8List chunk) {
    try {
      for (final f in _dec.add(chunk)) {
        if (_onFrame != null) {
          _onFrame!(f);
        } else if (_waiter != null) {
          final w = _waiter!;
          _waiter = null;
          w.complete(f);
        } else {
          _queue.add(f);
        }
      }
    } on FrameTooLarge catch (e) {
      _end(e); // ramka za duża: zerwanie połączenia
      _sock.destroy();
    }
  }

  void _end(Object? err) {
    if (_ended) return;
    _ended = true;
    _endErr = err;
    final w = _waiter;
    _waiter = null;
    w?.complete(null);
    _onEnd?.call(err);
  }

  Future<Uint8List?> next(Duration timeout) {
    if (_queue.isNotEmpty) return Future.value(_queue.removeAt(0));
    if (_ended) return Future.value(null);
    _waiter = Completer<Uint8List?>();
    return _waiter!.future.timeout(timeout, onTimeout: () {
      _waiter = null;
      return null;
    });
  }

  void attach({required void Function(Uint8List) onFrame, required void Function(Object?) onEnd}) {
    _onFrame = onFrame;
    _onEnd = onEnd;
    for (final f in _queue) {
      onFrame(f);
    }
    _queue.clear();
    if (_ended) onEnd(_endErr);
  }
}
