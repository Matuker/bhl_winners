// Węzeł: weryfikacja, magazyn, zegar, tożsamość urządzenia. Lustro `sz-sync/node.rs`.
import 'dart:typed_data';

import '../gen/sztafeta.pb.dart' as pb;
import 'codec.dart' show signEvent;
import 'crypto.dart' show Keypair;
import 'hlc.dart';
import 'priority.dart' show defaultTtlS;
import 'store.dart';
import 'trust.dart' show Origin, Trust, Verified;

/// Wąski interfejs weryfikacji i zapisu zaufania. `verify` rzuca `RejectException`.
/// Produkcyjnie: [TrustVerifier] nad `Trust` z M1; w testach: atrapa.
abstract class Verifier {
  Future<Verified> verify(pb.SignedEvent ev, int nowMs, Origin origin);
  void apply(Verified v);
}

/// Adapter `Trust` (M1) do [Verifier].
class TrustVerifier implements Verifier {
  TrustVerifier(this.trust);
  final Trust trust;

  @override
  Future<Verified> verify(pb.SignedEvent ev, int nowMs, Origin origin) => trust.verify(ev, nowMs, origin);

  @override
  void apply(Verified v) => trust.apply(v);
}

/// Węzeł: weryfikator, magazyn, zegar, tożsamość urządzenia.
class Node {
  Node({
    required this.verifier,
    required this.store,
    required this.device,
    this.label = '',
    HlcClock? clock,
  })  : clock = clock ?? HlcClock(),
        assert(device.length == 8, 'device = 8 B');

  final Verifier verifier;
  final EventStore store;
  final HlcClock clock;
  final Uint8List device;
  final String label;

  Future<void> _emitChain = Future.value();

  /// Tryb demo: `emit` używa wtedy `defaultTtlS(.., demo: true)`.
  bool get demo => store.demo;
  set demo(bool v) => store.demo = v;

  /// Weryfikuje i zapisuje zdarzenie. `null` = duplikat; odrzucenie → `RejectException`.
  /// Zapis nowego `KeyGrant`/`KeyRevoked` aktualizuje zaufanie; `KeyRevoked` usuwa z magazynu
  /// zdarzenia autora o `seq > last_valid_seq` (spec 03 §3).
  Future<Verified?> ingest(pb.SignedEvent ev, Via via, Origin origin, int nowMs) async {
    final v = await verifier.verify(ev, nowMs, origin);
    if (!store.insert(v, via, nowMs)) return null;
    verifier.apply(v);
    clock.observe(v.hlc, nowMs);
    _purgeIfRevoked(v);
    return v;
  }

  void _purgeIfRevoked(Verified v) {
    if (v.body.hasKeyRevoked()) {
      final r = v.body.keyRevoked;
      if (r.author.length == 8) store.purgeAuthorAfter(r.author, r.lastValidSeq.toInt());
    }
  }

  /// Tworzy, podpisuje i zapisuje własne zdarzenie (`Via.local`). Domyślny TTL wg
  /// `defaultTtlS` (tryb wg [demo]); [ttlS] go nadpisuje. Wywołania są szeregowane,
  /// żeby numery `seq` się nie dublowały.
  Future<Verified> emit(
    Keypair kp,
    void Function(pb.EventBody) setPayload,
    int nowMs, {
    int? ttlS,
  }) {
    final done = _emitChain.then((_) => _emit(kp, setPayload, nowMs, ttlS));
    _emitChain = done.then((_) {}, onError: (_) {});
    return done;
  }

  Future<Verified> _emit(Keypair kp, void Function(pb.EventBody) setPayload, int nowMs, int? ttlS) async {
    final probe = pb.EventBody();
    setPayload(probe);
    final ttl = ttlS ?? defaultTtlS(probe, demo: demo);
    final seq = store.nextSeq(kp.authorId);
    final hlc = clock.now(nowMs);
    final raw = await signEvent(kp, seq, hlc, ttl, setPayload);
    final v = await verifier.verify(raw, nowMs, Origin.local);
    store.insert(v, Via.local, nowMs);
    verifier.apply(v);
    _purgeIfRevoked(v);
    return v;
  }
}
