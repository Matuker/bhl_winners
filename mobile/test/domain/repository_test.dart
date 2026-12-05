// LiveRepository: strumienie, zapis, role, trasa, delegowanie do M10/M11.
import 'dart:async';
import 'dart:typed_data';

import 'package:fixnum/fixnum.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sztafeta/contracts/models.dart';
import 'package:sztafeta/core/crypto.dart' show Keypair;
import 'package:sztafeta/core/node.dart';
import 'package:sztafeta/core/store.dart' as st;
import 'package:sztafeta/domain/domain.dart';
import 'package:sztafeta/gen/sztafeta.pb.dart' as pb;
import 'package:sztafeta/routing/routing.dart';

import 'support.dart';

/// Zbiera elementy strumienia.
class Tap<T> {
  Tap(Stream<T> s) {
    sub = s.listen(items.add);
  }
  final List<T> items = [];
  late final StreamSubscription<T> sub;
  T get last => items.last;
  Future<void> close() => sub.cancel();
}

Future<void> pump() async {
  for (var i = 0; i < 4; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 2));
  }
}

/// Ostatnie zdarzenie napisane przez klucz urządzenia.
pb.EventBody lastOwn(Node n, Uint8List author) {
  pb.EventBody? best;
  n.store.replay((e) {
    if (e.author.toString() == author.toString() && (best == null || e.seq > best!.seq.toInt())) best = e.body;
  });
  return best!;
}

List<pb.EventBody> ownEvents(Node n, Uint8List author) {
  final l = <pb.EventBody>[];
  n.store.replay((e) {
    if (e.author.toString() == author.toString()) l.add(e.body);
  });
  return l;
}

/// SZG1 z węzłów (lat_e6, lon_e6) i odcinków (a, b, len_m, speed, flags).
Uint8List szg(List<(int, int)> nodes, List<(int, int, int, int, int)> edges) {
  final b = BytesBuilder();
  void u32(int v) => b.add((ByteData(4)..setUint32(0, v, Endian.little)).buffer.asUint8List());
  void i32(int v) => b.add((ByteData(4)..setInt32(0, v, Endian.little)).buffer.asUint8List());
  b.add('SZG1'.codeUnits);
  u32(nodes.length);
  u32(edges.length);
  final lats = nodes.map((n) => n.$1), lons = nodes.map((n) => n.$2);
  i32(lats.reduce((a, c) => a < c ? a : c));
  i32(lons.reduce((a, c) => a < c ? a : c));
  i32(lats.reduce((a, c) => a > c ? a : c));
  i32(lons.reduce((a, c) => a > c ? a : c));
  for (final n in nodes) {
    i32(n.$1);
    i32(n.$2);
  }
  for (final e in edges) {
    u32(e.$1);
    u32(e.$2);
    b.add([e.$3 & 0xff, e.$3 >> 8, e.$4, e.$5]);
  }
  return b.toBytes();
}

void main() {
  late Fx fx;
  setUp(() => fx = Fx());

  /// Świat sztabu: punkty, zlecenie 1 z W1 do Szpitala, nadania.
  List<st.StoredEvent> hqWorld() => [
        fx.grant(k5, t0),
        fx.grant(fac1, t0),
        fx.grant(wh10, t0),
        fx.site(1, pb.SiteKind.HOSPITAL, 'Szpital Praski', 52.2519, 21.0326, t0, contact: 'dyżurny'),
        fx.site(4, pb.SiteKind.AID_POINT, 'Punkt pomocy', 52.2308, 21.0043, t0),
        fx.site(10, pb.SiteKind.WAREHOUSE_SITE, 'W1 Odolany', 52.2215, 20.9560, t0),
        fx.order(1, 1, t0 + min1, from: 10, to: 1),
      ];

  group('tożsamość i role', () {
    test('rola tylko z nadania: bez KeyGrant brak jakiejkolwiek metody zapisu', () async {
      final r = await openRepo(k3, grantMe: false);
      expect((await r.repo.identity.first).role, Role.resident);
      expect((await r.repo.identity.first).deviceCode, '');
      final calls = <String, Future<void> Function()>{
        'setMyStatus': () => r.repo.setMyStatus(Availability.open, const [], ''),
        'reportNeed': () => r.repo.reportNeed(product: Product.water, qty: 1, lastsMin: 60),
        'confirmDelivery': () => r.repo.confirmDelivery(1, qtyReceived: 1),
        'answerProposal': () => r.repo.answerProposal(1, true),
        'progress': () => r.repo.progress(1, Stage.pickedUp),
        'reportObstruction': () => r.repo.reportObstruction(at: const GeoPoint(52.2, 21.0)),
        'voteObstruction': () => r.repo.voteObstruction(1, passable: true),
        'setStock': () => r.repo.setStock(Product.water, 1),
      };
      for (final MapEntry(key: name, value: call) in calls.entries) {
        await expectLater(call(), throwsA(isA<NotPermittedException>()), reason: name);
      }
      expect(ownEvents(r.node, r.kp.authorId), isEmpty); // żadne zdarzenie nie powstało
      await r.repo.dispose();
    });

    test('po KeyGrant rola się pojawia, po KeyRevoked znika (strumień identity)', () async {
      final r = await openRepo(k3, grantMe: false);
      final ids = Tap(r.repo.identity);
      await pump();
      expect(ids.last.role, Role.resident);
      await feed(r.node, [
        fx.make(hq, (b) => b.keyGrant = pb.KeyGrant(pubkey: r.kp.publicKey, role: pb.Role.DRIVER, subjectId: 3, name: k3.name), t0),
      ]);
      await pump();
      expect((ids.last.role, ids.last.name, ids.last.subjectId, ids.last.grantedBy), (Role.driver, k3.name, 3, 'sztab'));
      await feed(r.node, [fx.make(hq, (b) => b.keyRevoked = pb.KeyRevoked(author: r.kp.authorId, lastValidSeq: Int64.ZERO), t0 + 5)]);
      await pump();
      expect(ids.last.role, Role.resident);
      await expectLater(r.repo.answerProposal(1, true), throwsA(isA<NotPermittedException>()));
      await ids.close();
      await r.repo.dispose();
    });

    test('rola niewłaściwa dla metody: kierowca nie zgłasza potrzeby, placówka nie odpowiada na propozycje', () async {
      final d = await openRepo(k3);
      await expectLater(d.repo.reportNeed(product: Product.water, qty: 1, lastsMin: 60), throwsA(isA<NotPermittedException>()));
      await expectLater(d.repo.setStock(Product.water, 3), throwsA(isA<NotPermittedException>()));
      final f = await openRepo(fac1);
      await expectLater(f.repo.progress(1, Stage.delivered), throwsA(isA<NotPermittedException>()));
      await expectLater(f.repo.setStock(Product.water, 3), throwsA(isA<NotPermittedException>()));
      await d.repo.dispose();
      await f.repo.dispose();
    });

    test('orgName kierowcy z nadania spedytora i tabeli pojazd → przewoźnik', () async {
      final r = await openRepo(k3, vehicleCarrier: {3: 2});
      await feed(r.node, [fx.grant(disp2, t0)]);
      final id = await r.repo.identity.first;
      expect((id.orgName, id.subjectId), ('SpedPol', 3));
      await r.repo.dispose();
    });
  });

  group('strumienie aktualizują się po każdym zdarzeniu w węźle (z dowolnego źródła)', () {
    test('propozycja z mesh, potem z serwera i z LAN; subskrypcja dostaje stan bieżący', () async {
      final r = await openRepo(k3);
      await feed(r.node, hqWorld());
      final props = Tap(r.repo.proposals);
      final queue = Tap(r.repo.queue);
      final sites = Tap(r.repo.sites);
      await pump();
      expect(props.last, isEmpty);
      expect(queue.last, isEmpty);
      expect(sites.last.map((s) => s.id), [1, 4, 10]);

      await feed(r.node, [fx.proposal(1, pb.ProposalKind.ADD, 1, Actor.ofKey(k3, r.kp), t0 + 2 * min1)], via: st.Via.nearby);
      await pump();
      expect(props.last.single.proposalId, 1);

      // nowe zdarzenie z serwera zmienia status punktu
      await feed(r.node, [fx.status(hq, 1, pb.Availability.LIMITED, t0 + 3 * min1)], via: st.Via.server);
      await pump();
      final s1 = sites.last.firstWhere((s) => s.id == 1);
      expect((s1.avail, s1.info!.via, s1.info!.authorLabel), (Availability.limited, Via.server, 'Sztab'));

      // i z LAN
      await feed(r.node, [fx.status(hq, 4, pb.Availability.CLOSED, t0 + 4 * min1)], via: st.Via.lan);
      await pump();
      expect(sites.last.firstWhere((s) => s.id == 4).info!.via, Via.lan);

      // nowy słuchacz od razu dostaje bieżący stan
      expect((await r.repo.proposals.first).single.proposalId, 1);
      await props.close();
      await queue.close();
      await sites.close();
      await r.repo.dispose();
    });

    test('zwykły Node (bez powiadomień): zmiany wykrywa porównanie skrótu stanu', () async {
      final kp = await Keypair.fromSeed(Uint8List(32)..[0] = 9);
      final node = Node(
        verifier: OpenVerifier(),
        store: st.EventStore.openInMemory(),
        device: Uint8List.fromList(List.filled(8, 7)),
      );
      final repo = LiveRepository(
        node: node,
        keys: StaticDeviceKey(kp),
        sync: FakeSync(),
        nowMs: () => t0,
        tick: null,
        pollEvery: const Duration(milliseconds: 10),
        debounce: Duration.zero,
      );
      final sites = Tap(repo.sites);
      await pump();
      expect(sites.last, isEmpty);
      await feed(node, [fx.site(1, pb.SiteKind.SHELTER, 'S', 52.0, 21.0, t0)]);
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(sites.last.map((s) => s.id), [1]);
      await sites.close();
      await repo.dispose();
    });

    test('własna akcja zmienia widok od razu (bez czekania na sieć)', () async {
      final r = await openRepo(fac1);
      await feed(r.node, hqWorld());
      final needs = Tap(r.repo.myNeeds);
      final mySite = Tap(r.repo.mySite);
      await pump();
      expect(needs.last, isEmpty);
      expect(mySite.last!.name, 'Szpital Praski');
      await r.repo.reportNeed(product: Product.meds, qty: 2, lastsMin: 300, lifeThreat: true, ratePerH: 1, note: 'pilne');
      await pump();
      expect(needs.last.single.state, NeedState.saved);
      expect(needs.last.single.note, 'pilne');
      expect(needs.last.single.info.via, Via.local);
      expect(needs.last.single.urgency, Urgency.critical);
      await r.repo.setMyStatus(Availability.full, [Product.water], 'brak miejsc');
      await pump();
      expect((mySite.last!.avail, mySite.last!.lacking.join(','), mySite.last!.note), (Availability.full, 'Product.water', 'brak miejsc'));
      await needs.close();
      await mySite.close();
      await r.repo.dispose();
    });

    test('czas: pilność liczy się na bieżąco (zegar odświeżający widoki)', () async {
      var now = t0;
      final r = await openRepo(fac1, nowMs: () => now);
      await feed(r.node, hqWorld());
      await r.repo.reportNeed(product: Product.water, qty: 1, lastsMin: 400);
      await pump();
      final repo2 = LiveRepository(
        node: r.node,
        keys: StaticDeviceKey(r.kp),
        sync: r.sync,
        nowMs: () => now,
        tick: const Duration(milliseconds: 15),
        debounce: Duration.zero,
      );
      final needs = Tap(repo2.myNeeds);
      await pump();
      expect(needs.last.single.urgency, Urgency.normal);
      now = t0 + 300 * min1; // zostało 100 min
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(needs.last.single.urgency, Urgency.critical);
      await needs.close();
      await repo2.dispose();
      await r.repo.dispose();
    });

    test('pozycja: odległość punktów zmienia się wraz z pozycją, myPosition emituje', () async {
      final r = await openRepo(k3);
      await feed(r.node, hqWorld());
      final sites = Tap(r.repo.sites);
      final pos = Tap(r.repo.myPosition);
      await pump();
      expect(sites.last.first.distanceM, isNull);
      expect(pos.last, isNull);
      r.pos.moveTo(const GeoPoint(52.2519, 21.0326));
      await pump();
      expect(sites.last.firstWhere((s) => s.id == 1).distanceM, closeTo(0, 1));
      expect(pos.last!.lat, 52.2519);
      await sites.close();
      await pos.close();
      await r.repo.dispose();
    });
  });

  group('zapis emituje właściwe zdarzenia przez Node', () {
    test('placówka: setMyStatus, reportNeed, confirmDelivery', () async {
      final r = await openRepo(fac1);
      await feed(r.node, hqWorld());
      await r.repo.setMyStatus(Availability.limited, [Product.water, Product.meds], 'uwaga');
      await pump();
      var b = lastOwn(r.node, r.kp.authorId);
      expect(b.whichPayload(), pb.EventBody_Payload.siteStatus);
      expect((b.siteStatus.siteId, b.siteStatus.avail, b.siteStatus.note), (1, pb.Availability.LIMITED, 'uwaga'));
      expect(b.siteStatus.lacking, [pb.Product.WATER, pb.Product.MEDS]);
      expect(b.ttlS, 0);

      await r.repo.reportNeed(product: Product.fuel, qty: 4, lastsMin: 120, lifeThreat: true, ratePerH: 2, note: 'n');
      await pump();
      b = lastOwn(r.node, r.kp.authorId);
      final n = b.need;
      expect((n.siteId, n.product, n.qty, n.lastsMin, n.lifeThreat, n.ratePerH, n.note), (1, pb.Product.FUEL, 4, 120, true, 2, 'n'));

      // potwierdzenie odbioru zlecenia 1 (do Szpitala 1)
      await r.repo.confirmDelivery(1, qtyReceived: 5, lastsMin: 600);
      b = lastOwn(r.node, r.kp.authorId);
      expect((b.deliveryConfirmed.orderId, b.deliveryConfirmed.qtyReceived, b.deliveryConfirmed.lastsMin), (1, 5, 600));
      // cudze / nieznane zlecenie: brak zdarzenia
      final before = ownEvents(r.node, r.kp.authorId).length;
      await r.repo.confirmDelivery(99, qtyReceived: 1);
      expect(ownEvents(r.node, r.kp.authorId).length, before);
      await r.repo.dispose();
    });

    test('kierowca: answerProposal, progress, reportObstruction, voteObstruction', () async {
      // graf: kwadrat 0-1-2-3 przy 52.0, 21.0
      const base = 52000000, lon0 = 21000000;
      final g = RoadGraph.load(szg([
        (base, lon0),
        (base, lon0 + 1500),
        (base + 900, lon0 + 1500),
        (base + 900, lon0),
      ], [
        (0, 1, 100, 36, 0),
        (1, 2, 100, 36, 0),
        (2, 3, 100, 36, 0),
        (3, 0, 100, 36, 0),
      ]));
      final r = await openRepo(k3, graph: g);
      final me = Actor.ofKey(k3, r.kp);
      await feed(r.node, hqWorld());
      await feed(r.node, [fx.proposal(1, pb.ProposalKind.ADD, 1, me, t0 + 2 * min1, position: 1)]);
      final q = Tap(r.repo.queue);
      final p = Tap(r.repo.proposals);
      final o = Tap(r.repo.obstructions);
      await pump();
      expect(p.last, hasLength(1));
      expect(q.last, isEmpty);

      await r.repo.answerProposal(1, true);
      await pump();
      var b = lastOwn(r.node, r.kp.authorId);
      expect((b.proposalAnswer.proposalId, b.proposalAnswer.accept), (1, true));
      expect(q.last.single.stage, QueueStage.confirmed);
      expect(p.last, isEmpty);
      // druga odpowiedź na już rozstrzygniętą propozycję: bez zdarzenia
      final n0 = ownEvents(r.node, r.kp.authorId).length;
      await r.repo.answerProposal(1, true);
      await pump();
      await r.repo.answerProposal(404, true);
      await pump();
      expect(ownEvents(r.node, r.kp.authorId).length, n0);

      await r.repo.progress(1, Stage.pickedUp);
      await pump();
      b = lastOwn(r.node, r.kp.authorId);
      expect((b.orderProgress.orderId, b.orderProgress.stage), (1, pb.Stage.PICKED_UP));
      expect(q.last.single.stage, QueueStage.pickedUp);
      final n1 = ownEvents(r.node, r.kp.authorId).length;
      await r.repo.progress(1, Stage.pickedUp); // etapy nie cofają się ani nie dublują
      await pump();
      await r.repo.progress(77, Stage.delivered); // nie moje zlecenie
      await pump();
      expect(ownEvents(r.node, r.kp.authorId).length, n1);

      await r.repo.reportObstruction(kind: ObstructionKind.flooded, at: const GeoPoint(52.0, 21.00075)); // środek odcinka 0
      await pump();
      b = lastOwn(r.node, r.kp.authorId);
      expect((b.obstruction.edgeId, b.obstruction.kind, b.obstruction.passable), (0, pb.ObstructionKind.FLOODED, false));
      expect(b.ttlS, 7200);
      expect(o.last.single.edgeId, 0);
      expect(o.last.single.kind, ObstructionKind.flooded);
      expect(o.last.single.myVote, true);
      expect(o.last.single.blocksRouting, isTrue);
      expect(o.last.single.line, hasLength(2)); // geometria odcinka z grafu
      expect(o.last.single.info.authorLabel, k3.name);

      // ocena „przejezdne” zastępuje moją obserwację (ten sam autor liczy się raz)
      await r.repo.voteObstruction(0, passable: true);
      await pump();
      b = lastOwn(r.node, r.kp.authorId);
      expect((b.obstruction.edgeId, b.obstruction.passable, b.obstruction.kind), (0, true, pb.ObstructionKind.FLOODED));
      expect(o.last, isEmpty); // nie ma już obserwacji „nieprzejezdne”
      // ocena nieistniejącego utrudnienia: bez zdarzenia
      final n2 = ownEvents(r.node, r.kp.authorId).length;
      await r.repo.voteObstruction(55, passable: false);
      await pump();
      expect(ownEvents(r.node, r.kp.authorId).length, n2);

      await r.repo.progress(1, Stage.delivered);
      await pump();
      expect(q.last, isEmpty);
      await r.repo.dispose();
    });

    test('reportObstruction bez grafu albo pozycji zgłasza błąd zamiast zgadywać odcinek', () async {
      final r = await openRepo(k3);
      await expectLater(r.repo.reportObstruction(at: const GeoPoint(52, 21)), throwsA(isA<ObstructionUnavailable>()));
      await r.repo.dispose();
    });

    test('magazynier: setStock, widok stanu, „dotarło do sztabu” po potwierdzeniu serwera', () async {
      final r = await openRepo(wh10);
      await feed(r.node, hqWorld());
      final stock = Tap(r.repo.myStock);
      await pump();
      expect(stock.last, isEmpty);
      await r.repo.setStock(Product.water, 40);
      await pump();
      final b = lastOwn(r.node, r.kp.authorId);
      expect((b.stockSet.siteId, b.stockSet.product, b.stockSet.qty), (10, pb.Product.WATER, 40));
      expect(stock.last.single.qty, 40);
      expect(stock.last.single.reachedHqAt, isNull); // czeka na łączność ze sztabem
      expect(stock.last.single.info.via, Via.local);

      final seq = b.seq.toInt();
      final ackAt = DateTime.fromMillisecondsSinceEpoch(t0 + 3 * min1);
      r.sync.acks['${Actor.ofKey(wh10, r.kp).ah}-$seq'] = ackAt;
      r.sync.ctrl.add(SyncStatus(lastServerContact: ackAt, pendingOut: 0));
      await pump();
      expect(stock.last.single.reachedHqAt, ackAt);
      await stock.close();
      await r.repo.dispose();
    });

    test('magazynier: Do wydania i rezerwacje z propozycji kierowcy', () async {
      final r = await openRepo(wh10);
      await feed(r.node, [
        ...hqWorld(),
        fx.stock(Actor.ofKey(wh10, r.kp), 10, pb.Product.WATER, 40, t0 + min1),
        fx.proposal(1, pb.ProposalKind.ADD, 1, k5, t0 + 2 * min1),
      ]);
      final pick = Tap(r.repo.pickups);
      final stock = Tap(r.repo.myStock);
      await pump();
      expect(pick.last.single.state, PickupState.reserved);
      expect(pick.last.single.vehicleName, 'K5');
      expect(stock.last.single.reserved, 6);
      expect(stock.last.single.available, 34);
      await feed(r.node, [fx.answer(k5, 1, true, t0 + 3 * min1), fx.progress(k5, 1, pb.Stage.PICKED_UP, t0 + 4 * min1)]);
      await pump();
      expect(pick.last.single.state, PickupState.pickedUp);
      expect((stock.last.single.qty, stock.last.single.reserved), (34, 0));
      await pick.close();
      await stock.close();
      await r.repo.dispose();
    });

    test('mieszkaniec i inne role dostają puste widoki cudzych ról', () async {
      final r = await openRepo(k3, grantMe: false);
      await feed(r.node, hqWorld());
      expect(await r.repo.queue.first, isEmpty);
      expect(await r.repo.proposals.first, isEmpty);
      expect(await r.repo.myNeeds.first, isEmpty);
      expect(await r.repo.myStock.first, isEmpty);
      expect(await r.repo.pickups.first, isEmpty);
      expect(await r.repo.mySite.first, isNull);
      expect(await r.repo.currentRoute.first, isNull);
      expect((await r.repo.sites.first).map((s) => s.id), [1, 4]); // bez magazynów
      await r.repo.dispose();
    });
  });

  group('trasa do bieżącego celu (M6)', () {
    // kwadrat: 0 (W1) --- 1 ; 3 --- 2 (Szpital), objazd przez 4
    const base = 52000000, lon0 = 21000000;
    final nodes = [
      (base, lon0), // 0
      (base, lon0 + 1500), // 1
      (base + 900, lon0 + 1500), // 2
      (base + 900, lon0), // 3
      (base - 2000, lon0 + 750), // 4
    ];
    final edges = [
      (0, 1, 100, 36, 0), // 0: 10 s
      (1, 2, 100, 36, 0), // 1
      (2, 3, 100, 36, 0), // 2
      (3, 0, 100, 36, 0), // 3
      (0, 4, 300, 36, 0), // 4: 30 s
      (4, 1, 300, 36, 0), // 5: 30 s
    ];

    test('pozycja → magazyn (potwierdzone) → placówka (odebrane); blokada przełącza na objazd', () async {
      final g = RoadGraph.load(szg(nodes, edges));
      final r = await openRepo(k3, graph: g);
      final me = Actor.ofKey(k3, r.kp);
      await feed(r.node, [
        fx.site(10, pb.SiteKind.WAREHOUSE_SITE, 'W1', 52.0, 21.0, t0),
        fx.site(1, pb.SiteKind.HOSPITAL, 'S', 52.0009, 21.0015, t0),
        fx.order(1, 1, t0, from: 10, to: 1),
        fx.proposal(1, pb.ProposalKind.ADD, 1, me, t0),
      ]);
      r.pos.current = const GeoPoint(52.0, 21.0015); // węzeł 1
      final route = Tap(r.repo.currentRoute);
      await pump();
      expect(route.last, isNull); // kolejka pusta: brak celu
      await r.repo.answerProposal(1, true);
      await pump();
      expect(route.last!.seconds, 10); // 1 → 0 odcinkiem 0
      // utrudnienie na odcinku 0 (sztab, wiarygodność 1.0) => trasa wokół kwadratu
      await feed(r.node, [fx.obs(hq, 0, t0)]);
      await pump();
      expect(route.last!.seconds, 30); // 1 → 2 → 3 → 0
      expect(route.last!.line.length, greaterThan(2));
      // po odbiorze celem jest placówka (węzeł 2) — z pozycji (węzeł 1) jeden odcinek
      await r.repo.progress(1, Stage.pickedUp);
      await pump();
      expect(route.last!.seconds, 10);
      await route.close();
      await r.repo.dispose();
    });

    test('bez grafu albo pozycji trasy nie ma', () async {
      final r = await openRepo(k3);
      expect(await r.repo.currentRoute.first, isNull);
      await r.repo.dispose();
    });

    test('ETA pojazdu po odbiór: z ostatniego sygnału pozycji i trasy do magazynu', () async {
      final g = RoadGraph.load(szg(nodes, edges));
      final r = await openRepo(wh10, graph: g);
      await feed(r.node, [
        fx.grant(k5, t0),
        fx.site(10, pb.SiteKind.WAREHOUSE_SITE, 'W1', 52.0, 21.0, t0),
        fx.site(1, pb.SiteKind.HOSPITAL, 'S', 52.0009, 21.0015, t0),
        fx.order(1, 1, t0, from: 10, to: 1),
        fx.proposal(1, pb.ProposalKind.ADD, 1, k5, t0),
        fx.answer(k5, 1, true, t0 + 1000),
        fx.beacon(k5, t0 + 2000, 52.0, 21.0015), // węzeł 1, 10 s od magazynu
      ]);
      final p = (await r.repo.pickups.first).single;
      expect(p.state, PickupState.enRoute);
      expect(p.eta!.millisecondsSinceEpoch, t0 + 2000 + 10000);
      await r.repo.dispose();
    });
  });

  group('delegowanie do M10 i M11', () {
    test('metody demo/diagnostyki i strumień łączności idą do SyncControl', () async {
      final r = await openRepo(k3);
      await r.repo.setSyncMode(SyncMode.saver);
      await r.repo.setServerCut(true);
      await r.repo.injectFake(FakeVariant.badSignature);
      await r.repo.setDriveSimulation(true);
      await r.repo.setServerAddress('http://192.168.1.10:8080');
      await r.repo.addManualLanPeer('192.168.1.23:47500');
      expect(r.sync.calls, [
        'mode:saver',
        'cut:true',
        'fake:badSignature',
        'drive:true',
        'addr:http://192.168.1.10:8080',
        'peer:192.168.1.23:47500',
      ]);
      final st1 = Tap(r.repo.syncStatus);
      r.sync.ctrl.add(const SyncStatus(peersInRange: 3, pendingOut: 2));
      await pump();
      expect((st1.last.peersInRange, st1.last.pendingOut), (3, 2));
      await st1.close();
      await r.repo.dispose();
    });

    test('propozycja objazdu: bez źródła brak propozycji, ze źródłem — jego strumień i odpowiedź', () async {
      final r = await openRepo(k3);
      expect(await r.repo.rerouteProposal.first, isNull);
      await r.repo.answerReroute(true); // bez źródła: nic się nie dzieje
      final src = _FakeReroute();
      r.repo.reroute = src;
      src.ctrl.add(null);
      final got = Tap(r.repo.rerouteProposal);
      final obs = ObstructionVM(
        edgeId: 1,
        kind: ObstructionKind.blocked,
        pos: const GeoPoint(0, 0),
        credibility: 0.5,
        level: CredibilityLevel.unconfirmed,
        confirmations: 1,
        expiresAt: DateTime(2030),
        blocksRouting: true,
        info: InfoVM(at: DateTime(2030), authorLabel: 'x', via: Via.local),
      );
      const route = RouteVM(line: [], seconds: 1, meters: 1);
      src.ctrl.add(RerouteVM(addedMinutes: 4, avoids: 'most', obstruction: obs, newRoute: route, oldRoute: route));
      await pump();
      expect(got.last!.addedMinutes, 4);
      await r.repo.answerReroute(false);
      expect(src.answers, [false]);
      await got.close();
      await r.repo.dispose();
    });
  });
}

class _FakeReroute implements RerouteSource {
  final StreamController<RerouteVM?> ctrl = StreamController<RerouteVM?>.broadcast();
  final List<bool> answers = [];
  @override
  Stream<RerouteVM?> get proposal => ctrl.stream;
  @override
  Stream<RouteVM?> get route => const Stream<RouteVM?>.empty();
  @override
  Future<void> answer(bool accept) async => answers.add(accept);
}
