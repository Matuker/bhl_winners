// Węzeł z powiadomieniem o każdym nowym zdarzeniu (z dowolnego źródła).
import 'dart:async';
import 'dart:typed_data';

import '../core/crypto.dart' show Keypair;
import '../core/node.dart';
import '../core/store.dart';
import '../core/trust.dart' show Origin, Verified;
import '../gen/sztafeta.pb.dart' as pb;

/// Zmiana w magazynie węzła: nowe zdarzenie lokalne ([local], z `emit`) albo cudze (z `ingest`).
class NodeChange {
  const NodeChange({required this.local, required this.cls, required this.kind, required this.author, required this.seq});
  final bool local;

  /// Klasa transmisji zdarzenia (spec 03 §6): 0 najpilniejsza.
  final int cls;

  /// Numer pola `payload` zdarzenia.
  final int kind;
  final Uint8List author;
  final int seq;

  /// Lokalne zdarzenie klasy 0 albo 1 otwiera okno synchronizacji natychmiast, niezależnie
  /// od trybu energii (spec 07 §4).
  bool get opensSyncWindow => local && cls <= 1;
}

/// [Node], który po każdym zapisanym zdarzeniu (`ingest` z sesji mesh, z serwera albo `emit`)
/// powiadamia [changes]. Sesje i klient serwera wołają `ingest` na tej samej instancji,
/// więc `LiveRepository` odświeża widoki natychmiast, bez odpytywania magazynu.
class ObservableNode extends Node {
  ObservableNode({
    required super.verifier,
    required super.store,
    required super.device,
    super.label,
    super.clock,
  });

  final StreamController<NodeChange> _changes = StreamController<NodeChange>.broadcast(sync: true);

  /// Emituje po każdym nowym (nie zduplikowanym) zdarzeniu zapisanym w magazynie; rozróżnia
  /// zdarzenia lokalne od cudzych i podaje klasę zdarzenia (dla silnika synchronizacji, M10).
  Stream<NodeChange> get changes => _changes.stream;

  void _notify(Verified v, {required bool local}) =>
      _changes.add(NodeChange(local: local, cls: v.cls, kind: v.kind, author: v.author, seq: v.seq));

  @override
  Future<Verified?> ingest(pb.SignedEvent ev, Via via, Origin origin, int nowMs) async {
    final v = await super.ingest(ev, via, origin, nowMs);
    if (v != null) _notify(v, local: false);
    return v;
  }

  @override
  Future<Verified> emit(Keypair kp, void Function(pb.EventBody) setPayload, int nowMs, {int? ttlS}) async {
    final v = await super.emit(kp, setPayload, nowMs, ttlS: ttlS);
    _notify(v, local: true);
    return v;
  }
}
