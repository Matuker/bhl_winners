// Zaufanie, uprawnienia i weryfikacja zdarzeń (spec 03 §2, §3).
import 'dart:typed_data';

import 'package:fixnum/fixnum.dart';

import '../gen/sztafeta.pb.dart';
import 'crypto.dart';
import 'hlc.dart';
import 'codec.dart' show utf8FieldsValid;
import 'priority.dart';

/// Skąd przyszło zdarzenie. Mesh odrzuca Direct i Server; Gateway odrzuca Server.
enum Origin { local, mesh, gateway }

/// Przyczyny odrzucenia (kolejność weryfikacji: spec 03 §3).
enum Reject {
  malformed('malformed'),
  unknownAuthor('unknown_author'),
  badSignature('bad_signature'),
  revoked('revoked'),
  unauthorized('unauthorized'),
  wrongScope('wrong_scope'),
  expired('expired');

  const Reject(this.code);
  final String code;
}

class RejectException implements Exception {
  RejectException(this.reason);
  final Reject reason;
  @override
  String toString() => 'RejectException(${reason.code})';
}

/// Zdarzenie po pozytywnej weryfikacji.
class Verified {
  Verified({
    required this.author,
    required this.seq,
    required this.hlc,
    required this.ttlS,
    required this.body,
    required this.cls,
    required this.scope,
    required this.kind,
    required this.raw,
  });

  final AuthorId author;
  final int seq;
  final Hlc hlc;
  final int ttlS;
  final EventBody body;
  final int cls;
  final Scope scope;
  final int kind;
  final SignedEvent raw;
}

class _Known {
  _Known(this.key, this.role, this.subject, this.name, this.grantSeq);
  final Uint8List key;
  final Role role;
  final int subject;
  final String? name;
  final Int64 grantSeq;
}

/// Rejestr zaufania: klucz sztabu, nadania (`KeyGrant`), unieważnienia (`KeyRevoked`).
class Trust {
  Trust(Uint8List hqPubkey) : _hq = authorHex(authorOf(hqPubkey)) {
    if (!isValidEd25519Point(hqPubkey)) {
      throw ArgumentError('klucz sztabu: niepoprawny punkt Ed25519');
    }
    _known[_hq] = _Known(Uint8List.fromList(hqPubkey), Role.HQ, 0, null, Int64.ZERO);
  }

  final String _hq;
  final Map<String, _Known> _known = {};

  /// autor (hex) → ostatni ważny `seq` (przy kilku unieważnieniach obowiązuje najmniejszy).
  final Map<String, Int64> _revoked = {};

  Role? roleOf(AuthorId a) => _known[authorHex(a)]?.role;
  int? subjectOf(AuthorId a) => _known[authorHex(a)]?.subject;
  String? nameOf(AuthorId a) => _known[authorHex(a)]?.name;

  Future<Verified> verify(SignedEvent ev, int nowMs, Origin origin) async {
    // 1. Dekodowanie.
    final EventBody body;
    try {
      body = EventBody.fromBuffer(ev.body);
    } catch (_) {
      throw RejectException(Reject.malformed);
    }
    if (body.author.length != 8) throw RejectException(Reject.malformed);
    if (ev.sig.length != 64) throw RejectException(Reject.malformed);
    if (body.seq == Int64.ZERO) throw RejectException(Reject.malformed);
    if (body.whichPayload() == EventBody_Payload.notSet) {
      throw RejectException(Reject.malformed);
    }
    if (!utf8FieldsValid(ev.body, EventBody())) {
      throw RejectException(Reject.malformed);
    }
    final author = Uint8List.fromList(body.author);
    final ah = authorHex(author);
    if (body.whichPayload() == EventBody_Payload.keyGrant) {
      final g = body.keyGrant;
      if (g.pubkey.length != 32 || !isValidEd25519Point(g.pubkey)) {
        throw RejectException(Reject.malformed);
      }
      if (g.role == Role.ROLE_UNSPECIFIED ||
          (g.role == Role.HQ && ah == _hq)) {
        throw RejectException(Reject.malformed);
      }
    }
    // 2. Autor znany.
    final known = _known[ah];
    if (known == null) throw RejectException(Reject.unknownAuthor);
    // 3. Podpis nad bajtami `body` w postaci otrzymanej.
    final ok = await verifySignature(
      known.key,
      Uint8List.fromList(ev.body),
      Uint8List.fromList(ev.sig),
    );
    if (!ok) throw RejectException(Reject.badSignature);
    // 4. Unieważnienie.
    final last = _revoked[ah];
    if (last != null && body.seq > last) {
      throw RejectException(Reject.revoked);
    }
    // 5. Rola.
    final rootOnly = body.whichPayload() == EventBody_Payload.keyGrant ||
        body.whichPayload() == EventBody_Payload.keyRevoked;
    if ((rootOnly && ah != _hq) ||
        !_authorized(known.role, known.subject, body)) {
      throw RejectException(Reject.unauthorized);
    }
    // 6. Zakres.
    final scope = scopeOf(body);
    final scopeOk = switch (origin) {
      Origin.local => true,
      Origin.mesh => scope == Scope.mesh,
      Origin.gateway => scope != Scope.server,
    };
    if (!scopeOk) throw RejectException(Reject.wrongScope);
    // 7. Ważność.
    final hlc = Hlc(body.hlc);
    if (isExpired(hlc, body.ttlS, nowMs)) throw RejectException(Reject.expired);
    return Verified(
      author: author,
      seq: body.seq.toInt(),
      hlc: hlc,
      ttlS: body.ttlS,
      body: body,
      cls: classOf(body),
      scope: scope,
      kind: kindOf(body),
      raw: ev,
    );
  }

  /// Przyjmuje `KeyGrant` i `KeyRevoked`; inne ładunki ignoruje. Idempotentne:
  /// pierwsze nadanie klucza obowiązuje, sztabu nie można unieważnić.
  void apply(Verified v) {
    if (authorHex(v.author) != _hq) return;
    switch (v.body.whichPayload()) {
      case EventBody_Payload.keyGrant:
        final g = v.body.keyGrant;
        if (g.pubkey.length != 32 ||
            !isValidEd25519Point(g.pubkey) ||
            g.role == Role.ROLE_UNSPECIFIED ||
            g.role == Role.HQ) {
          return;
        }
        final id = authorHex(authorOf(g.pubkey));
        if (id == _hq) return;
        final seq = Int64(v.seq);
        final old = _known[id];
        if (old == null || old.grantSeq > seq) {
          _known[id] = _Known(
              Uint8List.fromList(g.pubkey), g.role, g.subjectId, g.name, seq);
        }
      case EventBody_Payload.keyRevoked:
        final r = v.body.keyRevoked;
        if (r.author.length != 8) return;
        final a = authorHex(Uint8List.fromList(r.author));
        if (a == _hq) return;
        final lv = r.lastValidSeq;
        final cur = _revoked[a];
        _revoked[a] = cur == null || lv < cur ? lv : cur;
      default:
        break;
    }
  }
}

/// Tabela „Kto może co napisać” (spec 03 §2), tylko warunki bezstanowe.
bool _authorized(Role role, int subject, EventBody b) {
  switch (b.whichPayload()) {
    case EventBody_Payload.keyGrant:
    case EventBody_Payload.keyRevoked:
    case EventBody_Payload.siteUpsert:
    case EventBody_Payload.order:
    case EventBody_Payload.proposal:
    case EventBody_Payload.announcement:
    case EventBody_Payload.offerIssued:
      return role == Role.HQ;
    case EventBody_Payload.siteStatus:
      return role == Role.HQ ||
          (role == Role.FACILITY && b.siteStatus.siteId == subject);
    case EventBody_Payload.need:
      return role == Role.FACILITY && b.need.siteId == subject;
    case EventBody_Payload.proposalAnswer:
    case EventBody_Payload.orderProgress:
      return role == Role.DRIVER;
    case EventBody_Payload.deliveryConfirmed:
      return role == Role.FACILITY;
    case EventBody_Payload.obstruction:
      return role == Role.DRIVER || role == Role.DISPATCHER || role == Role.HQ;
    case EventBody_Payload.chat:
      return true;
    case EventBody_Payload.beacon:
      return role == Role.DRIVER && b.beacon.vehicleId == subject;
    case EventBody_Payload.stockSet:
      return role == Role.HQ ||
          (role == Role.WAREHOUSE && b.stockSet.siteId == subject);
    case EventBody_Payload.offerAnswered:
      final a = b.offerAnswered.answer;
      if (a == OfferAnswer.ACCEPT || a == OfferAnswer.REJECT) {
        return role == Role.DISPATCHER;
      }
      if (a == OfferAnswer.EXPIRED) return role == Role.HQ;
      return false;
    case EventBody_Payload.vehicleAvail:
      return role == Role.DISPATCHER;
    case EventBody_Payload.notSet:
      return false;
  }
}
