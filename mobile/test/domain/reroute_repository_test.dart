// M11: źródło objazdów zasilane strumieniami repozytorium (kolejka -> cel, utrudnienia) i podpięte
// do LiveRepository przez `repo.reroute = …`.

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sztafeta/contracts/app_repository.dart';
import 'package:sztafeta/contracts/models.dart';
import 'package:sztafeta/domain/ports.dart';
import 'package:sztafeta/domain/reroute.dart';
import 'package:sztafeta/routing/road_graph.dart';

const _start = GeoPoint(52.2318, 21.0060);
const _warehouse = GeoPoint(52.2520, 21.0550);
const _hospital = GeoPoint(52.2318, 21.0060);

class _Pos implements PositionSource {
  @override
  GeoPoint? get current => _start;
  @override
  Stream<GeoPoint?> get changes => const Stream.empty();
}

/// Repozytorium z dwoma strumieniami potrzebnymi silnikowi; reszta niedostępna.
class _Repo implements AppRepository {
  final queueCtl = StreamController<List<QueueItemVM>>.broadcast(sync: true);
  final obsCtl = StreamController<List<ObstructionVM>>.broadcast(sync: true);
  @override
  Stream<List<QueueItemVM>> get queue => queueCtl.stream;
  @override
  Stream<List<ObstructionVM>> get obstructions => obsCtl.stream;
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('${invocation.memberName}');
}

QueueItemVM _item(QueueStage stage, {int toId = 2}) => QueueItemVM(
      orderId: 1,
      product: Product.water,
      qty: 10,
      from: const SiteRef(id: 1, name: 'Magazyn', pos: _warehouse),
      to: SiteRef(id: toId, name: 'Szpital', pos: _hospital),
      deadline: DateTime.utc(2030),
      urgency: Urgency.normal,
      stage: stage,
      info: InfoVM(at: DateTime.utc(2026, 12, 5), authorLabel: 'sztab', via: Via.server),
    );

ObstructionVM _obs(RoadGraph g, int edge) => ObstructionVM(
      edgeId: edge,
      kind: ObstructionKind.bridgeOut,
      pos: g.edgeLine(edge).first,
      line: g.edgeLine(edge),
      credibility: 0.75,
      level: CredibilityLevel.probable,
      confirmations: 2,
      expiresAt: DateTime.utc(2030),
      blocksRouting: true,
      info: InfoVM(at: DateTime.utc(2026, 12, 5), authorLabel: 'K3', via: Via.nearby),
    );

void main() {
  late RoadGraph g;
  late _Repo repo;
  late RerouteEngine engine;
  late List<RerouteVM?> got;
  late StreamSubscription<RerouteVM?> sub;

  setUpAll(() async {
    g = RoadGraph.load(await File('assets/map/warszawa.szg').readAsBytes());
  });

  setUp(() {
    repo = _Repo();
    engine = RerouteEngine.forRepository(repo, g, _Pos());
    got = [];
    sub = engine.proposal.listen(got.add);
  });

  tearDown(() async {
    await sub.cancel();
    await engine.dispose();
  });

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  test('cel po potwierdzeniu zlecenia to magazyn odbioru; blokada na trasie do niego daje propozycję', () async {
    final base = g.routeBetween(_start, _warehouse)!;
    final edge = base.edgeIds.firstWhere(g.edgeIsBridge);
    repo.queueCtl.add([_item(QueueStage.confirmed)]);
    repo.obsCtl.add([_obs(g, edge)]);
    await settle();
    expect(got.last, isNotNull);
    expect(got.last!.newRoute.seconds, g.routeBetween(_start, _warehouse, blocked: {edge})!.seconds);
  });

  test('po odbiorze celem jest placówka: blokada trasy do magazynu przestaje obowiązywać', () async {
    final base = g.routeBetween(_start, _warehouse)!;
    final edge = base.edgeIds.firstWhere(g.edgeIsBridge);
    repo.queueCtl.add([_item(QueueStage.confirmed)]);
    repo.obsCtl.add([_obs(g, edge)]);
    await settle();
    expect(got.last, isNotNull);
    // Placówka leży w miejscu startu: pozostała trasa jest pusta, więc blokada jej nie dotyczy.
    repo.queueCtl.add([_item(QueueStage.pickedUp)]);
    await settle();
    expect(got.last, isNull);
  });

  test('pusta kolejka albo zlecenie bez placówki: brak trasy i propozycji', () async {
    repo.obsCtl.add([_obs(g, 0)]);
    repo.queueCtl.add(const []);
    await settle();
    expect(engine.currentRoute, isNull);
    repo.queueCtl.add([_item(QueueStage.pickedUp, toId: 0)]);
    await settle();
    expect(engine.currentRoute, isNull);
    expect(got.last, isNull);
  });
}
