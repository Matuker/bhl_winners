// Przekaz zdarzeń przez środkowy telefon BEZ roli i klucza (mieszkaniec): propozycja kierowcy,
// utrudnienie, odpowiedź kierowcy i wygasanie. Prawdziwy `Trust` (TrustVerifier), prawdziwe
// podpisy i `Session`; łącza w pamięci (loopback). Zegar silnika jest przestawialny.
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sztafeta/app/sync_engine.dart';
import 'package:sztafeta/contracts/models.dart' as m;
import 'package:sztafeta/core/crypto.dart';
import 'package:sztafeta/core/node.dart';
import 'package:sztafeta/core/store.dart';
import 'package:sztafeta/core/trust.dart';
import 'package:sztafeta/domain/domain.dart';
import 'package:sztafeta/gen/sztafeta.pb.dart' as pb;
import 'package:sztafeta/gen/sztafeta.pbenum.dart' as pbe;
import 'package:sztafeta/transport/loopback/loopback_transport.dart';

import 'support.dart';

class _P {
  _P(this.node, this.engine, this.key);
  final ObservableNode node;
  final SyncEngine engine;
  final Keypair key;
  bool has(Uint8List a, int s) => node.store.have().contains(a, s);
}

/// Telefon z wybranymi nadaniami (domyślnie żadnych) i zegarem [clock].
Future<_P> _phone(Real real, Keypair key, int dev, LoopbackTransport tr, int Function() clock,
    {List<int> grants = const []}) async {
  final n = observableNode(real, dev)..demo = true;
  for (final i in grants) {
    await n.ingest(real.grantEvents[i], Via.nearby, Origin.mesh, t0);
  }
  final e = SyncEngine(
    node: n,
    keys: StaticDeviceKey(key),
    transports: [tr],
    mode: m.SyncMode.demo,
    nowMs: clock,
    statusEvery: const Duration(milliseconds: 5),
  );
  return _P(n, e, key);
}

World _world(_P p, int nowMs) {
  final events = <StoredEvent>[];
  p.node.store.replay(events.add);
  return World.build(events, nowMs: nowMs, viewerAuthor: hexOf(p.key.authorId));
}

Viewer _viewer(_P p, m.Role role, int subject, int nowMs) =>
    Viewer(role: role, subject: subject, author: p.key.authorId, nowMs: nowMs);

void main() {
  late Real real;
  late Node hqn;
  late Keypair resident; // klucz bez nadania
  var now = t0;

  setUp(() async {
    now = t0;
    real = await Real.create();
    hqn = await real.hqNode()
      ..demo = true;
    resident = await demoKey(pbe.Role.FACILITY, 99);
  });

  Future<void> startAll(List<_P> ps) async {
    addTearDown(() async {
      for (final p in ps) {
        await p.engine.dispose();
      }
    });
    for (final p in ps) {
      await p.engine.start();
    }
  }

  // indeksy w real.grantEvents: 0 kierowca, 1 placówka, 2 magazyn
  test('1. propozycja sztabu (ADD) A -> B bez klucza -> C kierowca; widać w proposalsView (Trust)', () async {
    final net = LoopbackTransport.chain(3);
    final a = await _phone(real, real.hq, 1, net.transports[0], () => now);
    final b = await _phone(real, resident, 2, net.transports[1], () => now);
    final c = await _phone(real, real.driver, 3, net.transports[2], () => now, grants: [0]);
    // zdarzenia sztabu wstrzyknięte na A (jak je emituje sztab), A zna nadania
    for (final g in real.grantEvents) {
      await a.node.ingest(g, Via.nearby, Origin.mesh, t0);
    }
    final ord = await hqn.emit(
      real.hq,
      (e) => e.order = pb.OrderSet(
          orderId: 7, version: 1, status: pbe.OrderStatus.ACTIVE, product: pbe.Product.WATER, qty: 5, fromSite: 2, toSite: 1),
      t0,
    );
    final prop = await hqn.emit(
      real.hq,
      (e) => e.proposal = pb.Proposal(proposalId: 1, kind: pbe.ProposalKind.ADD, orderId: 7, vehicleId: 1, position: 1),
      t0,
    );
    await a.node.ingest(ord.raw, Via.nearby, Origin.mesh, t0);
    await a.node.ingest(prop.raw, Via.nearby, Origin.mesh, t0);
    await startAll([a, b, c]);

    await waitFor(() => c.has(prop.author, prop.seq) && c.has(ord.author, ord.seq), what: 'propozycja na C przez B');
    expect(b.has(prop.author, prop.seq), isTrue, reason: 'B (bez roli) przechowuje i przekazuje');
    final list = proposalsView(_world(c, now), _viewer(c, m.Role.driver, 1, now));
    expect(list, hasLength(1));
    expect(list.single.proposalId, 1);
    expect(list.single.orderId, 7);
    expect(list.single.kind, m.ProposalKind.add);
  });

  test('2. utrudnienie kierowcy A -> B bez klucza -> C; C uczy się też KeyGrant A tą samą drogą', () async {
    final net = LoopbackTransport.chain(3);
    final a = await _phone(real, real.driver, 1, net.transports[0], () => now, grants: [0]);
    final b = await _phone(real, resident, 2, net.transports[1], () => now);
    final c = await _phone(real, real.warehouse, 3, net.transports[2], () => now, grants: [2]);
    final obs = await a.node.emit(
      real.driver,
      (e) => e.obstruction = pb.ObstructionObs(edgeId: 5, kind: pbe.ObstructionKind.FLOODED, passable: false, latE5: 5200000, lonE5: 2100000),
      t0,
    );
    await startAll([a, b, c]);
    await waitFor(() => c.has(obs.author, obs.seq), what: 'utrudnienie na C przez B');
    // KeyGrant kierowcy (autor = sztab) dotarł do C przez B, nie z preładowania
    final w = _world(c, now);
    expect(w.identOf(real.driver.authorId)?.role, pbe.Role.DRIVER);
    final v = obstructionsView(w, _viewer(c, m.Role.warehouse, 1, now), null);
    expect(v, hasLength(1));
    expect(v.single.edgeId, 5);
    expect(v.single.kind, m.ObstructionKind.flooded);
  });

  test('3. utrudnienie sztabu A -> B bez klucza -> C', () async {
    final net = LoopbackTransport.chain(3);
    final a = await _phone(real, real.hq, 1, net.transports[0], () => now);
    final b = await _phone(real, resident, 2, net.transports[1], () => now);
    final c = await _phone(real, real.facility, 3, net.transports[2], () => now, grants: [1]);
    final obs = await a.node.emit(
      real.hq,
      (e) => e.obstruction = pb.ObstructionObs(edgeId: 9, kind: pbe.ObstructionKind.BRIDGE_OUT, passable: false, latE5: 5200000, lonE5: 2100000),
      t0,
    );
    await startAll([a, b, c]);
    await waitFor(() => c.has(obs.author, obs.seq), what: 'utrudnienie sztabu na C');
    final v = obstructionsView(_world(c, now), _viewer(c, m.Role.facility, 1, now), null);
    expect(v, hasLength(1));
    expect(v.single.edgeId, 9);
    expect(v.single.kind, m.ObstructionKind.bridgeOut);
  });

  test('4. odpowiedź kierowcy C (accept) -> B bez klucza -> A trafia do magazynu A', () async {
    final net = LoopbackTransport.chain(3);
    final a = await _phone(real, real.hq, 1, net.transports[0], () => now);
    final b = await _phone(real, resident, 2, net.transports[1], () => now);
    final c = await _phone(real, real.driver, 3, net.transports[2], () => now, grants: [0]);
    final ans = await c.node.emit(
      real.driver, (e) => e.proposalAnswer = pb.ProposalAnswer(proposalId: 1, accept: true), t0);
    await startAll([a, b, c]);
    await waitFor(() => a.has(ans.author, ans.seq), what: 'odpowiedź kierowcy na A przez B');
    expect(b.has(ans.author, ans.seq), isTrue);
  });

  test('5. wygasłe utrudnienie nie jest przekazywane przez B; nie wygasające tak', () async {
    final net = LoopbackTransport.chain(2); // B - C
    final b = await _phone(real, resident, 2, net.transports[0], () => now, grants: [0]);
    final c = await _phone(real, real.warehouse, 3, net.transports[1], () => now, grants: [0, 2]);
    final obs = await hqn.emit(
      real.driver,
      (e) => e.obstruction = pb.ObstructionObs(edgeId: 5, kind: pbe.ObstructionKind.BLOCKED, passable: false),
      t0,
    );
    final news = await real.announce(hqn, 'Komunikat');
    await b.node.ingest(obs.raw, Via.nearby, Origin.mesh, t0);
    await b.node.ingest(news.raw, Via.nearby, Origin.mesh, t0);
    expect(b.has(obs.author, obs.seq), isTrue);
    now = t0 + 601 * 1000; // TTL demo utrudnienia: 600 s
    await startAll([b, c]);
    await waitFor(() => c.has(news.author, news.seq), what: 'kontrolnie: komunikat dociera');
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(c.has(obs.author, obs.seq), isFalse, reason: 'wygasłe utrudnienie nie wychodzi z B');
  });
}
