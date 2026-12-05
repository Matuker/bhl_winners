// Pomoce testów M2: atrapa weryfikacji (bez kryptografii) i budowanie zdarzeń.
import 'dart:typed_data';

import 'package:fixnum/fixnum.dart';
import 'package:protobuf/protobuf.dart' show CodedBufferReader;
import 'package:sztafeta/core/hlc.dart';
import 'package:sztafeta/core/node.dart';
import 'package:sztafeta/core/ranges.dart' show authorHex;
import 'package:sztafeta/core/store.dart';
import 'package:sztafeta/core/trust.dart';
import 'package:sztafeta/gen/sztafeta.pb.dart' as pb;

/// Podpis oznaczony jako nieprawidłowy (same 0xEE) — atrapa go odrzuca.
final Uint8List badSig = Uint8List.fromList(List.filled(64, 0xEE));

const Map<int, int> _classOfKind = {
  10: 0, 11: 0, 12: 3, 13: 3, 14: 1, 15: 1, 17: 1, 18: 1, 19: 1, 20: 1, 21: 2,
  23: 4, 24: 3, 25: 5, 40: 1, 41: 1, 42: 1, 43: 1, //
};

/// Numer pola `payload` w zserializowanym `EventBody`.
int kindOfBody(List<int> body) {
  final r = CodedBufferReader(body);
  while (!r.isAtEnd()) {
    final tag = r.readTag();
    final f = tag >> 3;
    if (f >= 10) return f;
    r.skipField(tag);
  }
  return 0;
}

/// Atrapa [Verifier]: odrzuca zły podpis, resztę przepuszcza. Zapamiętuje `apply`.
class FakeVerifier implements Verifier {
  final List<Verified> applied = [];
  int verifyCalls = 0;

  /// Klasa wymuszona dla klucza "autorhex:seq" (wektory podają klasę jawnie).
  final Map<String, int> classOverride = {};

  @override
  Future<Verified> verify(pb.SignedEvent ev, int nowMs, Origin origin) async {
    verifyCalls++;
    if (ev.sig.length == 64 && ev.sig.every((b) => b == 0xEE)) {
      throw RejectException(Reject.badSignature);
    }
    final pb.EventBody b;
    try {
      b = pb.EventBody.fromBuffer(ev.body);
    } catch (_) {
      throw RejectException(Reject.malformed);
    }
    final kind = kindOfBody(ev.body);
    return Verified(
      author: Uint8List.fromList(b.author),
      seq: b.seq.toInt(),
      hlc: Hlc(b.hlc),
      ttlS: b.ttlS,
      body: b,
      cls: classOverride["${authorHex(b.author)}:${b.seq}"] ?? _classOfKind[kind] ?? 1,
      scope: scopeOfKind(kind),
      kind: kind,
      raw: ev,
    );
  }

  @override
  void apply(Verified v) => applied.add(v);
}

Uint8List author8(int b) => Uint8List.fromList(List.filled(8, b));

/// Zdarzenie o danym numerze pola `payload`; `salt` zmienia treść (rozmiar/różnorodność).
pb.SignedEvent makeEvent(int authorByte, int seq, int kind,
    {int wallMs = 1780000000000, int counter = 0, int ttlS = 0, bool bad = false, int lastValidSeq = 0, int? revokeTarget}) {
  final hlc = Int64(wallMs) << 16 | Int64(counter);
  final b = pb.EventBody(author: author8(authorByte), seq: Int64(seq), hlc: hlc, ttlS: ttlS);
  switch (kind) {
    case 11:
      b.keyRevoked = pb.KeyRevoked(author: author8(revokeTarget ?? 200), lastValidSeq: Int64(lastValidSeq));
    case 13:
      b.siteStatus = pb.SiteStatusSet();
    case 14:
      b.need = pb.NeedReported();
    case 23:
      b.chat = pb.ChatMessage(text: 'wiadomosc $authorByte/$seq');
    case 25:
      b.beacon = pb.PositionBeacon();
    case 40:
      b.stockSet = pb.StockSet();
    case 41:
      b.offerIssued = pb.OfferIssued();
    default:
      throw ArgumentError('kind $kind');
  }
  final sig = bad ? badSig : Uint8List.fromList(List.generate(64, (i) => (authorByte * 31 + seq * 7 + i) & 0xff));
  return pb.SignedEvent(body: b.writeToBuffer(), sig: sig);
}

/// Węzeł testowy na magazynie w pamięci.
Node makeNode(String label, int deviceByte, {Verifier? verifier, EventStore? store}) => Node(
      verifier: verifier ?? FakeVerifier(),
      store: store ?? EventStore.openInMemory(),
      device: Uint8List.fromList(List.filled(8, deviceByte)),
      label: label,
    );

/// Wstawia zdarzenia do węzła jako zapisane lokalnie (bez sesji).
Future<void> seed(Node n, Iterable<pb.SignedEvent> events, {int nowMs = 1780000001000}) async {
  for (final e in events) {
    await n.ingest(e, Via.local, Origin.local, nowMs);
  }
}
