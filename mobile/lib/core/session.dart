// Sesja uzgadniania telefon <-> telefon (spec 03 §5). Lustro `sz-sync/session.rs`.
// Operuje na ramkach proto; transport (Nearby/LAN/HTTP) jest poza tym plikiem.
import 'dart:typed_data';

import 'package:fixnum/fixnum.dart';

import '../gen/sztafeta.pb.dart' as pb;
import '../gen/sztafeta.pbenum.dart' show Transport;
import 'compress.dart';
import 'node.dart';
import 'ranges.dart';
import 'store.dart';
import 'trust.dart' show Origin, Reject, RejectException, Verified;

typedef Frame = pb.Frame;

/// Liczniki transferu jednej sesji (albo klienta synchronizacji): bajty na łączu
/// (ramki proto, bez 4-bajtowego prefiksu długości) i przed kompresją (`EventList`).
class TransferStats {
  /// Wysłane ramki (całe, na łączu).
  int wireBytesOut = 0;

  /// Odebrane ramki (całe, na łączu).
  int wireBytesIn = 0;

  /// Same paczki `Batch.data` po kompresji.
  int batchWireOut = 0;
  int batchWireIn = 0;

  /// Te same paczki przed kompresją.
  int batchRawOut = 0;
  int batchRawIn = 0;

  int framesOut = 0;
  int framesIn = 0;
  int eventsSent = 0;
  int eventsAccepted = 0;
  int eventsRejected = 0;

  /// Odrzucenia wg przyczyny (`Reject.code`).
  final Map<String, int> rejectedByReason = {};

  void countReject(Reject r) {
    eventsRejected++;
    rejectedByReason[r.code] = (rejectedByReason[r.code] ?? 0) + 1;
  }
}

/// Wynik przetworzenia ramki: ramki do odesłania, nowe zdarzenia, raporty przeskoków.
class SessionOut {
  final List<Frame> frames = [];
  final List<Verified> accepted = [];
  final List<Reject> rejected = [];
  final List<pb.HopReport> hops = [];
  bool done = false;
}

Transport _transportOf(Via via) {
  switch (via) {
    case Via.http:
    case Via.server:
      return Transport.HTTP;
    case Via.nearby:
      return Transport.NEARBY;
    case Via.lan:
      return Transport.LAN;
    case Via.sim:
      return Transport.SIM;
    case Via.local:
      return Transport.TRANSPORT_UNSPECIFIED;
  }
}

Uint8List _arr8(List<int> b) => b.length == 8 ? Uint8List.fromList(b) : Uint8List(8);

/// Buduje `Hello` w postaci kanonicznej proto3 (jak prost w Rust): pola o wartości domyślnej nie są
/// ustawiane, więc nie trafiają na łącze (bez tego `Hello` rośnie o kilka bajtów).
pb.Hello buildHello(
  Node node, {
  required int maxBytes,
  required List<int> haveHash,
  required List<int> knownPeerHash,
}) =>
    pb.Hello(
      proto: 1,
      device: node.device,
      label: node.label.isEmpty ? null : node.label,
      maxBytes: maxBytes == 0 ? null : maxBytes,
      haveHash: haveHash.isEmpty ? null : haveHash,
      knownPeerHash: knownPeerHash.isEmpty ? null : knownPeerHash,
      dict: advertisedDictVersion == 0 ? null : advertisedDictVersion,
    );

/// Sesja uzgadniania. Jedna sesja = jeden kontakt; po zerwaniu zaczynamy nową
/// (nowy obiekt + [start]). Stan między kontaktami (pamięć rozmówców, raporty przeskoków)
/// leży w magazynie węzła. Ramki trzeba podawać do [onFrame] po kolei (czekając na wynik).
class Session {
  /// Telemetria przeskoków (HopReport) tylko w trybie demo (spec 07 §4); rdzeń domyślnie ją prowadzi.
  Session({this.hopTelemetry = true});
  final bool hopTelemetry;

  pb.Hello? _peerHello;
  Uint8List _peerDevice = Uint8List(8);
  Have? _peerHave;

  /// Stan rozmówcy, na który powołałem się w swoim `Hello` (`known_peer_hash`). Rozmówca, którego
  /// skrót się z nim zgadza, nie przyśle `Have`, więc muszę ten stan mieć pod ręką do końca sesji.
  /// Pamięć rozmówców w magazynie do tego nie wystarcza: inna sesja (drugie łącze do tego samego
  /// telefonu, trzeci telefon) może w tym czasie podmienić wpis i sesja czekałaby bez końca.
  Have? _claimed;

  /// Skrót mojego stanu z mojego `Hello`: z nim rozmówca porównuje to, co o mnie pamięta.
  Uint8List? _advertised;
  bool _payloadSent = false;
  bool _sentDone = false;
  bool _gotDone = false;

  /// Liczniki tej sesji.
  final TransferStats stats = TransferStats();

  bool get isDone => _sentDone && _gotDone;

  /// Skrót `known_peer_hash` ostatniego rozmówcy z pamięci; przy pomyłce rozmówca po prostu
  /// wyśle `Have`. [peerDevice] (np. z odkrycia urządzeń) pozwala użyć skrótu właściwego rozmówcy.
  /// [maxBytes] = limit (0 = bez limitu) na to, co rozmówca może mi wysłać.
  Frame start(Node node, {Uint8List? peerDevice, int maxBytes = 0}) {
    final known = peerDevice != null ? node.store.recallPeer(peerDevice) : node.store.lastPeer()?.$2;
    final myHash = node.store.meshHave().hash();
    _claimed = known;
    _advertised = myHash;
    final f = Frame(
      hello: buildHello(
        node,
        maxBytes: maxBytes,
        haveHash: myHash,
        knownPeerHash: known?.hash() ?? const <int>[],
      ),
    );
    _countOut(f);
    return f;
  }

  void _countOut(Frame f) {
    stats.framesOut++;
    stats.wireBytesOut += f.writeToBuffer().length;
  }

  Future<SessionOut> onFrame(Node node, Frame frame, Via via, int nowMs) async {
    final out = SessionOut();
    stats.framesIn++;
    stats.wireBytesIn += frame.writeToBuffer().length;
    switch (frame.whichKind()) {
      case pb.Frame_Kind.hello:
        _onHello(node, frame.hello, out, nowMs);
      case pb.Frame_Kind.have:
        if (_peerHave == null) {
          _peerHave = Have.fromProto(frame.have);
          _remember(node);
          _trySend(node, out, nowMs);
        }
      case pb.Frame_Kind.batch:
        await _onBatch(node, frame.batch, via, out, nowMs);
      case pb.Frame_Kind.done:
        _gotDone = true;
        if (hopTelemetry) {
          node.store.pushHops(frame.done.hops, _peerDevice);
          out.hops.addAll(frame.done.hops);
        }
      case pb.Frame_Kind.notSet:
        break;
    }
    for (final f in out.frames) {
      _countOut(f);
    }
    out.done = isDone;
    return out;
  }

  void _remember(Node node) {
    if (_peerHello != null && _peerHave != null) {
      node.store.rememberPeer(_peerDevice, _peerHave!);
    }
  }

  void _onHello(Node node, pb.Hello h, SessionOut out, int nowMs) {
    if (_peerHello != null) return;
    _peerDevice = _arr8(h.device);
    final myHave = node.store.meshHave();
    final myHash = myHave.hash();
    final equal = bytesEqual(h.haveHash, myHash);
    // Rozmówca zna mój stan, jeśli pamięta dokładnie ten, który ogłosiłem w swoim `Hello` (mój stan
    // mógł się od tamtej chwili zmienić, a on porównuje z tym, co dostał).
    final peerKnowsMe = bytesEqual(h.knownPeerHash, _advertised ?? myHash);
    final peerHash = List<int>.from(h.haveHash);
    _peerHello = h;

    if (equal) {
      // Stany identyczne: sama wymiana `Done`.
      _peerHave = myHave;
      _remember(node);
      _payloadSent = true;
      _finish(node, 0, out);
      return;
    }
    if (!peerKnowsMe) {
      out.frames.add(Frame(have: myHave.toProto()));
    }
    // Skrót stanu rozmówcy może być mi znany z poprzedniego kontaktu (wtedy nie przyśle `Have`).
    if (peerHash.length == 8) {
      final claimed = _claimed;
      // Najpierw stan, na który sam się powołałem (rozmówca mógł z tego powodu pominąć `Have`).
      final known = claimed != null && claimed.hashEquals(peerHash)
          ? claimed.clone()
          : node.store.recallByHash(peerHash);
      if (known != null) _peerHave = known;
    }
    _trySend(node, out, nowMs);
  }

  /// Gdy znam stan rozmówcy i jego `Hello`: wysyła brakujące zdarzenia i `Done`.
  void _trySend(Node node, SessionOut out, int nowMs) {
    if (_payloadSent) return;
    final h = _peerHello;
    final peerHave = _peerHave;
    if (h == null || peerHave == null) return;
    final all = node.store.missingFor(peerHave, nowMs, 0);
    final events = all.sublist(0, _takeByBytes(all, h.maxBytes));
    final have = peerHave.clone();
    for (final ev in events) {
      final k = eventKeyOf(ev);
      if (k != null) have.insert(k.author, k.seq);
    }
    var rest = events;
    while (rest.isNotEmpty) {
      final (b, n) = packFirst(rest, h.dict);
      stats.batchWireOut += b.data.length;
      stats.batchRawOut += eventListBytes(rest.sublist(0, n)).length;
      out.frames.add(Frame(batch: b));
      rest = rest.sublist(n);
    }
    stats.eventsSent += events.length;
    _peerHave = have;
    _payloadSent = true;
    _remember(node);
    _finish(node, events.length, out);
  }

  void _finish(Node node, int sent, SessionOut out) {
    final hops = hopTelemetry ? node.store.hopsForPeer(_peerDevice) : const <pb.HopReport>[];
    out.frames.add(Frame(done: pb.Done(sent: sent == 0 ? null : sent, hops: hops)));
    _sentDone = true;
  }

  Future<void> _onBatch(Node node, pb.Batch b, Via via, SessionOut out, int nowMs) async {
    final DecodedBatch dec;
    try {
      dec = decodeBatchSized(b);
    } on FormatException {
      stats.countReject(Reject.malformed);
      out.rejected.add(Reject.malformed);
      return;
    }
    stats.batchWireIn += b.data.length;
    stats.batchRawIn += dec.rawBytes;
    final sample = <pb.EventKey>[];
    var accepted = 0;
    var rejected = 0;
    for (final ev in dec.events) {
      final k = eventKeyOf(ev);
      if (k != null) _peerHave?.insert(k.author, k.seq);
      try {
        final v = await node.ingest(ev, via, Origin.mesh, nowMs);
        if (v != null) {
          accepted++;
          stats.eventsAccepted++;
          if (sample.length < 3) sample.add(pb.EventKey(author: v.author, seq: Int64(v.seq)));
          out.accepted.add(v);
        }
      } on RejectException catch (e) {
        rejected++;
        stats.countReject(e.reason);
        out.rejected.add(e.reason);
      }
    }
    _remember(node);
    if (!hopTelemetry) return;
    // Postać kanoniczna proto3: wartości domyślne zostają nieustawione (null), jak w prost.
    final fromLabel = _peerHello?.label ?? '';
    final transport = _transportOf(via);
    final hop = pb.HopReport(
      fromDevice: _peerDevice,
      toDevice: node.device,
      fromLabel: fromLabel.isEmpty ? null : fromLabel,
      toLabel: node.label.isEmpty ? null : node.label,
      transport: transport == Transport.TRANSPORT_UNSPECIFIED ? null : transport,
      bytes: b.data.isEmpty ? null : b.data.length,
      events: accepted == 0 ? null : accepted,
      rejected: rejected == 0 ? null : rejected,
      atMs: nowMs == 0 ? null : Int64(nowMs),
      sample: sample,
      rawBytes: dec.rawBytes == 0 ? null : dec.rawBytes,
    );
    node.store.pushHops([hop], null);
    out.hops.add(hop);
  }
}

/// Ile zdarzeń z posortowanej listy zmieści się w `maxBytes` (0 = bez limitu). Gdy lista nie
/// jest pusta, zwraca co najmniej 1: pojedyncze zdarzenie ponad limit i tak idzie, żeby każda
/// runda robiła postęp (jak `take_by_bytes` w `server/crates/sync/src/gateway.rs`).
int _takeByBytes(List<pb.SignedEvent> events, int maxBytes) {
  if (maxBytes == 0) return events.length;
  var used = 0;
  for (var i = 0; i < events.length; i++) {
    used += wireCost(events[i]);
    if (used > maxBytes) return i < 1 ? 1 : i;
  }
  return events.length;
}
