// M11: trasa kierowcy pochodzi ze źródła objazdów i zmienia się dopiero po dotknięciu
// „Jadę objazdem” (spec 06 §5 pkt 4) — na ekranie (`currentRoute`) i w symulacji jazdy (`PositionHub`).
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sztafeta/app/position.dart';
import 'package:sztafeta/contracts/models.dart';
import 'package:sztafeta/core/crypto.dart' show Keypair;
import 'package:sztafeta/domain/domain.dart';
import 'package:sztafeta/domain/reroute.dart';
import 'package:sztafeta/gen/sztafeta.pb.dart' as pb;
import 'package:sztafeta/routing/routing.dart';

import 'support.dart';

class _Tap<T> {
  _Tap(Stream<T> s) {
    sub = s.listen(items.add);
  }
  final List<T> items = [];
  late final StreamSubscription<T> sub;
  T get last => items.last;
  Future<void> close() => sub.cancel();
}

Future<void> _pump() async {
  for (var i = 0; i < 4; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 2));
  }
}

/// SZG1 z węzłów (lat_e6, lon_e6) i odcinków (a, b, len_m, speed, flags).
Uint8List _szg(List<(int, int)> nodes, List<(int, int, int, int, int)> edges) {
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
  // Kwadrat: 0 (magazyn) --- 1 (kierowca); odcinek 0 = 10 s, objazd przez 2 i 3 = 30 s.
  const base = 52000000, lon0 = 21000000;
  final nodes = [
    (base, lon0),
    (base, lon0 + 1500),
    (base + 900, lon0 + 1500),
    (base + 900, lon0),
    (base - 2000, lon0 + 750),
  ];
  final edges = [
    (0, 1, 100, 36, 0),
    (1, 2, 100, 36, 0),
    (2, 3, 100, 36, 0),
    (3, 0, 100, 36, 0),
    (0, 4, 300, 36, 0),
    (4, 1, 300, 36, 0),
  ];
  const driverAt = GeoPoint(52.0, 21.0015); // węzeł 1

  late Fx fx;
  late RoadGraph g;
  late ({LiveRepository repo, ObservableNode node, FakeSync sync, Keypair kp, FakePosition pos}) r;
  late RerouteEngine engine;
  late _Tap<RouteVM?> route;

  setUp(() async {
    fx = Fx();
    g = RoadGraph.load(_szg(nodes, edges));
    r = await openRepo(k3, graph: g);
    final me = Actor.ofKey(k3, r.kp);
    await feed(r.node, [
      fx.site(10, pb.SiteKind.WAREHOUSE_SITE, 'W1', 52.0, 21.0, t0),
      fx.site(1, pb.SiteKind.HOSPITAL, 'S', 52.0009, 21.0015, t0),
      fx.order(1, 1, t0, from: 10, to: 1),
      fx.proposal(1, pb.ProposalKind.ADD, 1, me, t0),
    ]);
    r.pos.current = driverAt;
    engine = RerouteEngine.forRepository(r.repo, g, r.pos);
    r.repo.reroute = engine;
    route = _Tap(r.repo.currentRoute);
    await _pump();
    await r.repo.answerProposal(1, true);
    await _pump();
  });

  tearDown(() async {
    await route.close();
    await engine.dispose();
    await r.repo.dispose();
  });

  test('bez blokady trasa jest najkrótsza', () {
    expect(route.last!.seconds, 10);
  });

  test('blokada na trasie bez odpowiedzi: currentRoute nadal stara trasa, a propozycja jest', () async {
    final p = _Tap(r.repo.rerouteProposal);
    await feed(r.node, [fx.obs(hq, 0, t0)]);
    await _pump();
    expect(route.last!.seconds, 10);
    expect(p.last, isNotNull);
    expect(p.last!.newRoute.seconds, 30);
    await p.close();
  });

  test('przyjęcie: currentRoute emituje objazd', () async {
    await feed(r.node, [fx.obs(hq, 0, t0)]);
    await _pump();
    await r.repo.answerReroute(true);
    await _pump();
    expect(route.last!.seconds, 30);
    expect(route.last!.line.length, greaterThan(2));
  });

  test('odrzucenie: stara trasa zostaje, także po kolejnych zdarzeniach', () async {
    await feed(r.node, [fx.obs(hq, 0, t0)]);
    await _pump();
    await r.repo.answerReroute(false);
    await _pump();
    expect(route.last!.seconds, 10);
    await feed(r.node, [fx.obs(k5, 0, t0 + 1000)]);
    await _pump();
    expect(route.last!.seconds, 10);
  });

  test('źródło podpięte po subskrypcji ekranu: trasa idzie od niego, a nie z samoczynnego omijania', () async {
    // Repozytorium z subskrypcją ustawioną PRZED podpięciem źródła.
    final r2 = await openRepo(k3, graph: g);
    final me = Actor.ofKey(k3, r2.kp);
    await feed(r2.node, [
      fx.site(10, pb.SiteKind.WAREHOUSE_SITE, 'W1', 52.0, 21.0, t0),
      fx.site(1, pb.SiteKind.HOSPITAL, 'S', 52.0009, 21.0015, t0),
      fx.order(1, 1, t0, from: 10, to: 1),
      fx.proposal(1, pb.ProposalKind.ADD, 1, me, t0),
    ]);
    r2.pos.current = driverAt;
    final t = _Tap(r2.repo.currentRoute);
    await _pump();
    await r2.repo.answerProposal(1, true);
    await feed(r2.node, [fx.obs(hq, 0, t0)]);
    await _pump();
    expect(t.last!.seconds, 30, reason: 'bez źródła objazdów: samoczynne omijanie jak dotąd');
    final e2 = RerouteEngine.forRepository(r2.repo, g, r2.pos);
    r2.repo.reroute = e2;
    await _pump();
    expect(t.last!.seconds, 10, reason: 'źródło objazdów: stara trasa do czasu decyzji');
    await r2.repo.answerReroute(true);
    await _pump();
    expect(t.last!.seconds, 30);
    await t.close();
    await e2.dispose();
    await r2.repo.dispose();
  });

  test('symulacja jazdy dostaje nową trasę dopiero po przyjęciu', () async {
    final hub = PositionHub(start: driverAt);
    hub.attachRoute(r.repo.currentRoute);
    await _pump();
    hub.setSimulation(true);
    await feed(r.node, [fx.obs(hq, 0, t0)]);
    await _pump();
    hub.step(const Duration(milliseconds: 100));
    expect(hub.current!.lat, closeTo(52.0, 1e-9), reason: 'przed decyzją jedzie starą trasą (odcinek 0 wzdłuż równoleżnika)');

    await r.repo.answerReroute(true);
    await _pump();
    hub.step(const Duration(milliseconds: 100));
    expect(hub.current!.lat, greaterThan(52.0), reason: 'po przyjęciu jedzie objazdem przez węzeł 2');
    await hub.dispose();
  });

  test('symulacja jazdy po „Zostaję” dalej jedzie starą trasą', () async {
    final hub = PositionHub(start: driverAt);
    hub.attachRoute(r.repo.currentRoute);
    hub.setSimulation(true);
    await feed(r.node, [fx.obs(hq, 0, t0)]);
    await _pump();
    await r.repo.answerReroute(false);
    await _pump();
    hub.step(const Duration(milliseconds: 100));
    expect(hub.current!.lat, closeTo(52.0, 1e-9));
    await hub.dispose();
  });
}
