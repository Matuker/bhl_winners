// Strona klienta synchronizacji z serwerem (`POST /v1/sync`, spec 03 §5).
// Lustro `SyncClient` z `sz-sync/gateway.rs`. Operuje na proto; HTTP robi inna paczka.
import 'dart:typed_data';

import '../gen/sztafeta.pb.dart' as pb;
import 'compress.dart';
import 'dict_v1.dart' show dictVersion;
import 'node.dart';
import 'ranges.dart';
import 'session.dart' show TransferStats, buildHello;
import 'store.dart';
import 'trust.dart' show Origin, RejectException;

/// Klucz kursora raportów przeskoków dla „rozmówcy” = serwer (klient nie zna jego `device`).
final Uint8List _serverPeer = Uint8List(8);

typedef _Key = ({Uint8List author, int seq});

List<_Key> _keysOf(Iterable<pb.SignedEvent> events) => [
      for (final e in events)
        if (eventKeyOf(e) case final k?) k,
    ];

/// Pętla: [buildRequest] → wyślij → [applyResponse]; powtarzaj, dopóki [applyResponse]
/// zwraca `true` (najwyżej dwie rundy w typowym przypadku).
class SyncClient {
  SyncClient({this.hopTelemetry = true});

  /// Raporty przeskoków dołączane do żądań tylko w trybie demo (spec 07 §4).
  bool hopTelemetry;

  /// Limit bajtów odpowiedzi serwera (`Hello.max_bytes`, 0 = bez limitu).
  int maxBytes = 0;

  /// Skumulowane liczniki (żądania, odpowiedzi, odrzucenia zdarzeń z serwera).
  final TransferStats stats = TransferStats();

  /// Co (według mnie) ma serwer; `null` = nie wiem (pierwszy kontakt, restart serwera).
  Have? _serverHave;

  /// Zdarzenia wysłane i nieodrzucone w odpowiedzi; serwer ich nie potwierdził jeszcze pełnym `Have`.
  final List<_Key> _unconfirmed = [];

  /// Zdarzenia, które serwer przyjął w `Have`, a nie ma ich w odpowiedzi: nie ponawiamy.
  final Have _suspects = Have();

  /// Zdarzenia w ostatnio zbudowanym żądaniu.
  List<_Key> _inflight = [];

  /// Skrót mojego stanu po ostatniej udanej synchronizacji.
  Uint8List? _syncedHash;

  /// Serwer poprosił o `have` (`need_have`).
  bool _forceHave = false;

  /// Ile zdarzeń czeka na wysłanie do serwera (według znanego `Have` serwera).
  int pendingCount(Node node, int nowMs) {
    final known = _serverHave?.clone() ?? Have();
    known.union(_suspects);
    return node.store.pendingForServer(known, nowMs);
  }

  /// Buduje żądanie. Nie zmienia wiedzy o serwerze: gdy żądanie nie dojdzie, wystarczy
  /// zbudować następne. Raporty przeskoków przekazane w żądaniu uznajemy za dostarczone.
  pb.SyncRequest buildRequest(Node node, int nowMs) {
    final have = node.store.have();
    final myHash = have.hash();
    final includeHave = _forceHave || _syncedHash == null || !bytesEqual(_syncedHash!, myHash);

    pb.Batch? batch;
    _inflight = [];
    final sh = _serverHave;
    if (sh != null) {
      final known = sh.clone()..union(_suspects);
      final events = node.store.missingForServer(known, nowMs, 0);
      if (events.isNotEmpty) {
        // Serwer jest zawsze w najnowszej wersji słownika (ta sama baza kodu).
        final (b, n) = packFirst(events, dictVersion);
        _inflight = _keysOf(events.sublist(0, n));
        batch = b;
        stats.batchWireOut += b.data.length;
        stats.batchRawOut += eventListBytes(events.sublist(0, n)).length;
        stats.eventsSent += n;
      }
    }
    List<int> knownPeerHash = const [];
    if (sh != null) {
      final est = sh.clone();
      for (final k in _inflight) {
        est.insert(k.author, k.seq);
      }
      knownPeerHash = est.hash();
    }

    var hops = hopTelemetry ? node.store.hopsForPeer(_serverPeer) : <pb.HopReport>[];
    if (hops.length > hopRing) hops = hops.sublist(hops.length - hopRing);
    final req = pb.SyncRequest(
      hello: buildHello(node, maxBytes: maxBytes, haveHash: myHash, knownPeerHash: knownPeerHash),
      have: includeHave ? have.toProto() : null,
      batch: batch,
      hops: hops,
    );
    stats.framesOut++;
    stats.wireBytesOut += req.writeToBuffer().length;
    return req;
  }

  /// Przetwarza odpowiedź: zapisuje zdarzenia z serwera (`Via.server`, `Origin.mesh`)
  /// i uaktualnia wiedzę o serwerze. Zwraca `true`, gdy potrzebna jest kolejna runda
  /// (serwer ma jeszcze coś dla mnie, poprosił o `have`, albo jemu czegoś brakuje).
  Future<bool> applyResponse(Node node, pb.SyncResponse resp, int nowMs) async {
    stats.framesIn++;
    stats.wireBytesIn += resp.writeToBuffer().length;
    _forceHave = resp.needHave;
    var again = resp.more || resp.needHave;

    final inflight = _inflight;
    _inflight = [];
    if (resp.hasHave()) {
      final sh = Have.fromProto(resp.have);
      // Co wysłaliśmy, a serwer tego nie ma, choć miał szansę: nie ponawiamy.
      for (final k in [..._unconfirmed, ...inflight]) {
        if (!sh.contains(k.author, k.seq)) _suspects.insert(k.author, k.seq);
      }
      _unconfirmed.clear();
      _serverHave = sh;
    } else if (_serverHave != null) {
      final sh = _serverHave!;
      for (final k in inflight) {
        sh.insert(k.author, k.seq);
      }
      _unconfirmed.addAll(inflight);
      if (!bytesEqual(resp.haveHash, sh.hash())) {
        // Serwer ma inny stan, niż zakładaliśmy: poprosimy o pełny `Have` w następnej rundzie.
        _serverHave = null;
        again = true;
      }
    }

    if (resp.hasBatch()) {
      try {
        final dec = decodeBatchSized(resp.batch);
        stats.batchWireIn += resp.batch.data.length;
        stats.batchRawIn += dec.rawBytes;
        for (final ev in dec.events) {
          try {
            final v = await node.ingest(ev, Via.server, Origin.mesh, nowMs);
            if (v != null) stats.eventsAccepted++;
          } on RejectException catch (e) {
            stats.countReject(e.reason);
          }
        }
      } on FormatException {
        // Nieczytelna paczka: pominięta; zdarzenia przyjdą przy następnej rundzie.
      }
    }
    _syncedHash = node.store.have().hash();

    if (!again && _serverHave != null) {
      final known = _serverHave!.clone()..union(_suspects);
      again = node.store.pendingForServer(known, nowMs) > 0;
    }
    return again;
  }
}
