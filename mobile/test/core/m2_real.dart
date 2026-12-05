// Pomoce testów M2 na PRAWDZIWYCH kluczach demo i `Trust` z M1.
import 'dart:typed_data';

import 'package:sztafeta/core/compress.dart';
import 'package:sztafeta/core/crypto.dart';
import 'package:sztafeta/core/keys.dart';
import 'package:sztafeta/core/node.dart';
import 'package:sztafeta/core/ranges.dart';
import 'package:sztafeta/core/store.dart';
import 'package:sztafeta/core/trust.dart';
import 'package:sztafeta/gen/sztafeta.pb.dart' as pb;
import 'package:sztafeta/gen/sztafeta.pbenum.dart';

import 'm2_support.dart';

const demoPhrase = 'sztafeta-bhl-2026';

Future<Keypair> demoKey(Role role, int subject) async =>
    Keypair.fromSeed(await demoSeed(demoPhrase, role, subject));

/// Zestaw kluczy demo i fabryka węzłów z prawdziwym `Trust`.
class Real {
  Real._(this.hq, this.driver, this.facility, this.warehouse);

  final Keypair hq;
  final Keypair driver; // kierowca, pojazd 1
  final Keypair facility; // placówka 1
  final Keypair warehouse; // magazynier, placówka 1

  /// Zdarzenia `KeyGrant` (do rozesłania telefonom) — wypełniane przez [grants].
  final List<pb.SignedEvent> grantEvents = [];

  static Future<Real> create() async => Real._(
        await demoKey(Role.HQ, 0),
        await demoKey(Role.DRIVER, 1),
        await demoKey(Role.FACILITY, 1),
        await demoKey(Role.WAREHOUSE, 1),
      );

  Node node(String label, int deviceByte, {EventStore? store}) => Node(
        verifier: TrustVerifier(Trust(hq.publicKey)),
        store: store ?? EventStore.openInMemory(),
        device: Uint8List.fromList(List.filled(8, deviceByte)),
        label: label,
      );

  /// Węzeł sztabu, który wystawia nadania kluczy.
  Future<Node> hqNode() async {
    final n = node('Sztab', 90);
    final specs = [
      (driver, Role.DRIVER, 1, 'Kierowca 1'),
      (facility, Role.FACILITY, 1, 'Placówka 1'),
      (warehouse, Role.WAREHOUSE, 1, 'Magazyn 1'),
    ];
    for (final (kp, role, subject, name) in specs) {
      final v = await n.emit(
        hq,
        (b) => b.keyGrant = pb.KeyGrant(pubkey: kp.publicKey, role: role, subjectId: subject, name: name),
        t0,
      );
      grantEvents.add(v.raw);
    }
    return n;
  }

  /// Węzeł (telefon), który zna nadania kluczy (przyjęte jak z meshu).
  Future<Node> phone(String label, int deviceByte) async {
    final n = node(label, deviceByte);
    for (final g in grantEvents) {
      await n.ingest(g, Via.nearby, Origin.mesh, t0);
    }
    return n;
  }

  Future<Verified> chat(Node n, Keypair as, String text) =>
      n.emit(as, (b) => b.chat = pb.ChatMessage(text: text), t0);

  Future<Verified> need(Node n, {int qty = 3}) => n.emit(
        facility,
        (b) => b.need = pb.NeedReported(siteId: 1, product: Product.WATER, qty: qty, lastsMin: 60),
        t0,
      );

  Future<Verified> stock(Node n, {int qty = 10}) => n.emit(
        warehouse,
        (b) => b.stockSet = pb.StockSet(siteId: 1, product: Product.WATER, qty: qty),
        t0,
      );

  Future<Verified> announce(Node n, String text) =>
      n.emit(hq, (b) => b.announcement = pb.Announcement(text: text), t0);
}

/// Minimalny odpowiednik `handle_sync` serwera (do testów `SyncClient`): przyjmuje paczkę
/// jako `Origin.gateway`, odpowiada zakresem mesh.
Future<pb.SyncResponse> serverHandle(Node s, pb.SyncRequest req, int nowMs) async {
  final hello = req.hello;
  if (req.hasBatch() && req.batch.data.isNotEmpty) {
    for (final ev in decodeBatch(req.batch)) {
      try {
        await s.ingest(ev, Via.http, Origin.gateway, nowMs);
      } on RejectException {
        // odrzucone: liczy test, jeśli trzeba
      }
    }
  }
  final sh = s.store.have();
  final hash = sh.hash();
  Have? ch;
  if (req.hasHave()) {
    ch = Have.fromProto(req.have);
  } else if (bytesEqual(hello.haveHash, hash)) {
    ch = sh;
  } else {
    ch = s.store.recallByHash(hello.haveHash);
  }
  final resp = pb.SyncResponse(haveHash: hash, needHave: ch == null);
  if (!bytesEqual(hello.knownPeerHash, hash)) resp.have = sh.toProto();
  if (ch != null) {
    ch = ch.clone();
    final all = s.store.missingFor(ch, nowMs, 0);
    final (b, n) = packFirst(all, hello.dict);
    resp.more = n < all.length;
    if (n > 0) {
      resp.batch = b;
      // Jak w Rust (gateway.rs): wysłane zdarzenia trafiają do Have klienta przed zapamiętaniem rozmówcy.
      for (final ev in all.sublist(0, n)) {
        final k = eventKeyOf(ev);
        if (k != null) ch.insert(k.author, k.seq);
      }
    }
    s.store.rememberPeer(Uint8List.fromList(hello.device), ch);
  }
  return resp;
}
