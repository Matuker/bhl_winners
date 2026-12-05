// Transport w pamięci do testów: bez sieci, z możliwością zerwania łącza w zadanym momencie.

import 'dart:async';
import 'dart:typed_data';

import '../../contracts/peer_link.dart';

const int kLoopbackMaxFrame = 32 * 1024;

class _End implements PeerLink {
  _End(this.peerId, this._onClose);
  @override
  final String peerId;
  final void Function() _onClose;
  late _End other;
  final StreamController<Uint8List> _in = StreamController<Uint8List>();
  bool closed = false;

  @override
  TransportKind get kind => TransportKind.loopback;

  @override
  Stream<Uint8List> get frames => _in.stream;

  @override
  Future<void> send(Uint8List frame) async {
    if (closed) throw StateError('Połączenie z $peerId jest zamknięte');
    if (frame.length > kLoopbackMaxFrame) {
      throw ArgumentError('Ramka ${frame.length} B przekracza limit $kLoopbackMaxFrame B');
    }
    final copy = Uint8List.fromList(frame);
    // Dostarczenie asynchroniczne, jak w prawdziwym łączu.
    scheduleMicrotask(() {
      if (!other.closed && !other._in.isClosed) other._in.add(copy);
    });
  }

  @override
  Future<void> close() async {
    _onClose();
  }

  void _shut() {
    if (closed) return;
    closed = true;
    if (!_in.isClosed) _in.close();
  }
}

/// Zbiór transportów w pamięci i krawędzi między nimi (para, łańcuch).
class LoopbackNetwork {
  final List<LoopbackTransport> transports = [];
  final Map<String, ({_End a, _End b})> _live = {};
  final Set<String> _edges = {};
  final Set<String> _cutEdges = {};

  static String _key(String a, String b) => a.compareTo(b) < 0 ? '$a|$b' : '$b|$a';

  /// Zrywa łącze natychmiast (obie strony widzą koniec strumienia) i nie nawiązuje go ponownie
  /// aż do [restore].
  void cut(LoopbackTransport a, LoopbackTransport b) {
    final k = _key(a.id, b.id);
    _cutEdges.add(k);
    _drop(k);
    _recount();
  }

  /// Przywraca łącze (nowe PeerLink pojawia się w `links`, jeśli oba końce działają).
  void restore(LoopbackTransport a, LoopbackTransport b) {
    _cutEdges.remove(_key(a.id, b.id));
    _refresh();
  }

  void _drop(String k) {
    final l = _live.remove(k);
    l?.a._shut();
    l?.b._shut();
  }

  LoopbackTransport? _byId(String id) {
    for (final t in transports) {
      if (t.id == id) return t;
    }
    return null;
  }

  void _refresh() {
    for (final k in _edges) {
      if (_live.containsKey(k) || _cutEdges.contains(k)) continue;
      final ids = k.split('|');
      final x = _byId(ids[0]);
      final y = _byId(ids[1]);
      if (x == null || y == null || !x._running || !y._running) continue;
      final ex = _End(y.id, () => _closeByEnd(k));
      final ey = _End(x.id, () => _closeByEnd(k));
      ex.other = ey;
      ey.other = ex;
      _live[k] = (a: ex, b: ey);
      x._links.add(ex);
      y._links.add(ey);
    }
    _recount();
  }

  void _closeByEnd(String k) {
    _drop(k);
    _recount();
  }

  void _stopped(LoopbackTransport t) {
    for (final k in _live.keys.where((k) => k.split('|').contains(t.id)).toList()) {
      _drop(k);
    }
    _recount();
  }

  void _recount() {
    for (final t in transports) {
      final n = _live.keys.where((k) => k.split('|').contains(t.id)).length;
      t._setPeers(n);
    }
  }
}

class LoopbackTransport implements MeshTransport {
  LoopbackTransport._(this.id, this._net);

  final String id;
  final LoopbackNetwork _net;
  final StreamController<PeerLink> _links = StreamController<PeerLink>.broadcast();
  final StreamController<int> _peers = StreamController<int>.broadcast();
  bool _running = false;
  int _count = 0;

  /// Para połączonych transportów.
  static LoopbackNetwork pair() => chain(2);

  /// Łańcuch n transportów: 0-1-2-...-(n-1). Łącza powstają, gdy oba końce są uruchomione.
  static LoopbackNetwork chain(int n) {
    final net = LoopbackNetwork();
    for (var i = 0; i < n; i++) {
      net.transports.add(LoopbackTransport._('lb${i.toString().padLeft(2, '0')}', net));
    }
    for (var i = 0; i + 1 < n; i++) {
      net._edges.add(LoopbackNetwork._key(net.transports[i].id, net.transports[i + 1].id));
    }
    return net;
  }

  @override
  TransportKind get kind => TransportKind.loopback;

  @override
  Stream<PeerLink> get links => _links.stream;

  @override
  Stream<int> get peersInRange async* {
    yield _count;
    yield* _peers.stream;
  }

  @override
  Stream<RadioState> get radio => Stream<RadioState>.value(const RadioState());

  void _setPeers(int n) {
    if (n == _count) return;
    _count = n;
    if (!_peers.isClosed) _peers.add(n);
  }

  @override
  Future<void> start() async {
    if (_running) return;
    _running = true;
    _net._refresh();
  }

  @override
  Future<void> stop() async {
    if (!_running) return;
    _running = false;
    _net._stopped(this);
  }
}
