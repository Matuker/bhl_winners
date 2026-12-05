// M11: objazdy liczone lokalnie na prawdziwym grafie Warszawy (assets/map/warszawa.szg).
// Scenariusz: Pałac Kultury -> Praga (trasa przez most), blokada odcinka na trasie.

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sztafeta/contracts/models.dart';
import 'package:sztafeta/domain/ports.dart';
import 'package:sztafeta/domain/reroute.dart';
import 'package:sztafeta/routing/road_graph.dart';

const _start = GeoPoint(52.2318, 21.0060);
const _dest = GeoPoint(52.2520, 21.0550);

class _Pos implements PositionSource {
  GeoPoint? _p;
  final _c = StreamController<GeoPoint?>.broadcast(sync: true);
  @override
  GeoPoint? get current => _p;
  @override
  Stream<GeoPoint?> get changes => _c.stream;
  void set(GeoPoint? p) {
    _p = p;
    _c.add(p);
  }
}

ObstructionVM _obs(RoadGraph g, int edge, {bool blocks = true, int confirmations = 2}) => ObstructionVM(
      edgeId: edge,
      kind: ObstructionKind.bridgeOut,
      pos: g.edgeLine(edge).first,
      line: g.edgeLine(edge),
      credibility: blocks ? 0.75 : 0.3,
      level: blocks ? CredibilityLevel.probable : CredibilityLevel.unconfirmed,
      confirmations: confirmations,
      expiresAt: DateTime.utc(2030),
      blocksRouting: blocks,
      info: InfoVM(at: DateTime.utc(2026, 12, 5), authorLabel: 'K3', via: Via.nearby),
    );

void main() {
  late RoadGraph g;
  late RouteResult base;
  late _Pos pos;
  late StreamController<List<ObstructionVM>> obs;
  late StreamController<GeoPoint?> dest;
  late RerouteEngine engine;
  late List<RerouteVM?> got;
  late StreamSubscription<RerouteVM?> sub;

  setUpAll(() async {
    g = RoadGraph.load(await File('assets/map/warszawa.szg').readAsBytes());
    base = g.routeBetween(_start, _dest)!;
  });

  setUp(() {
    pos = _Pos();
    obs = StreamController<List<ObstructionVM>>.broadcast(sync: true);
    dest = StreamController<GeoPoint?>.broadcast(sync: true);
    engine = RerouteEngine(graph: g, position: pos, obstructions: obs.stream, destination: dest.stream);
    got = [];
    sub = engine.proposal.listen(got.add);
  });

  tearDown(() async {
    await sub.cancel();
    await engine.dispose();
  });

  RerouteVM? last() => got.isEmpty ? null : got.last;
  Future<void> settle() => Future<void>.delayed(Duration.zero);

  /// Odcinek ze środka trasy bazowej, który da się ominąć.
  int onRoute() => base.edgeIds.firstWhere(g.edgeIsBridge);

  test('blokada odcinka na trasie daje propozycję z trasą omijającą odcinek i różnicą czasu', () async {
    pos.set(_start);
    dest.add(_dest);
    obs.add([_obs(g, onRoute())]);
    await settle();

    final p = last()!;
    final blockedEdge = onRoute();
    final detour = g.routeBetween(_start, _dest, blocked: {blockedEdge})!;
    expect(p.newRoute.seconds, detour.seconds);
    expect(p.newRoute.meters, detour.meters);
    expect(p.oldRoute.seconds, base.seconds);
    expect(p.addedMinutes, ((detour.seconds - base.seconds) / 60).ceil());
    expect(p.addedMinutes, greaterThan(0));
    expect(p.obstruction.edgeId, blockedEdge);
    expect(p.avoids, contains('most'));
    // Objazd nie przechodzi przez zablokowany odcinek i różni się od trasy dotychczasowej.
    expect(detour.edgeIds, isNot(contains(blockedEdge)));
    final a = g.edgeLine(blockedEdge).first, b = g.edgeLine(blockedEdge).last;
    final line = p.newRoute.line;
    for (var i = 0; i + 1 < line.length; i++) {
      final fwd = line[i].lat == a.lat && line[i].lon == a.lon && line[i + 1].lat == b.lat && line[i + 1].lon == b.lon;
      final back = line[i].lat == b.lat && line[i].lon == b.lon && line[i + 1].lat == a.lat && line[i + 1].lon == a.lon;
      expect(fwd || back, isFalse, reason: 'objazd przechodzi przez zablokowany odcinek');
    }
  });

  test('propozycja nie zmienia trasy kierowcy, dopóki kierowca nie odpowie', () async {
    pos.set(_start);
    dest.add(_dest);
    await settle();
    final before = engine.currentRoute!.seconds;
    obs.add([_obs(g, onRoute())]);
    await settle();
    expect(last(), isNotNull);
    expect(engine.currentRoute!.seconds, before);
  });

  test('blokada poza trasą nie daje propozycji', () async {
    pos.set(_start);
    dest.add(_dest);
    final off = List<int>.generate(g.edgeCount, (i) => i).firstWhere((e) => !base.edgeIds.contains(e));
    obs.add([_obs(g, off)]);
    await settle();
    expect(last(), isNull);
  });

  test('utrudnienie niewystarczająco wiarygodne (nie blokuje tras) nie daje propozycji', () async {
    pos.set(_start);
    dest.add(_dest);
    obs.add([_obs(g, onRoute(), blocks: false)]);
    await settle();
    expect(last(), isNull);
  });

  test('wszystkie mosty zablokowane: brak trasy, bez wyjątku i bez propozycji', () async {
    pos.set(_start);
    dest.add(_dest);
    final bridges = [for (var e = 0; e < g.edgeCount; e++) if (g.edgeIsBridge(e)) _obs(g, e)];
    obs.add(bridges);
    await settle();
    expect(last(), isNull);
  });

  test('odrzucenie: ta sama blokada nie jest proponowana ponownie', () async {
    pos.set(_start);
    dest.add(_dest);
    final o = _obs(g, onRoute());
    obs.add([o]);
    await settle();
    expect(last(), isNotNull);

    await engine.answer(false);
    expect(last(), isNull);
    // Kolejne odświeżenia listy i ruch po trasie nie przywracają propozycji.
    obs.add([o]);
    pos.set(g.nodePos(g.nearestNode(_start)));
    obs.add([_obs(g, onRoute(), confirmations: 3)]);
    await settle();
    expect(last(), isNull);
    // Trasa kierowcy bez zmian.
    expect(engine.currentRoute!.seconds, base.seconds);
  });

  test('odrzucona blokada, która wygasła i wróciła, jest proponowana od nowa', () async {
    pos.set(_start);
    dest.add(_dest);
    obs.add([_obs(g, onRoute())]);
    await settle();
    await engine.answer(false);
    obs.add(const []);
    await settle();
    obs.add([_obs(g, onRoute())]);
    await settle();
    expect(last(), isNotNull);
  });

  test('odrzucenie jednej blokady nie wycisza innej, nowej na trasie', () async {
    pos.set(_start);
    dest.add(_dest);
    final first = onRoute();
    obs.add([_obs(g, first)]);
    await settle();
    await engine.answer(false);
    final other = base.edgeIds.firstWhere((e) => e != first && g.routeBetween(_start, _dest, blocked: {e}) != null);
    obs.add([_obs(g, first), _obs(g, other)]);
    await settle();
    expect(last()?.obstruction.edgeId, other);
  });

  test('przyjęcie: trasa kierowcy zmieniona na objazd, propozycja znika', () async {
    pos.set(_start);
    dest.add(_dest);
    final blockedEdge = onRoute();
    obs.add([_obs(g, blockedEdge)]);
    await settle();
    final proposed = last()!;

    await engine.answer(true);
    expect(last(), isNull);
    expect(engine.currentRoute!.seconds, proposed.newRoute.seconds);
    expect(engine.currentRoute!.meters, proposed.newRoute.meters);
    expect(engine.currentRoute!.line.length, proposed.newRoute.line.length);
    // Nowa trasa nie zahacza o zablokowany odcinek, więc blokada nie wraca jako propozycja.
    obs.add([_obs(g, blockedEdge, confirmations: 4)]);
    await settle();
    expect(last(), isNull);
  });

  test('po przyjęciu kolejna blokada na objeździe daje kolejną propozycję', () async {
    pos.set(_start);
    dest.add(_dest);
    final first = onRoute();
    obs.add([_obs(g, first)]);
    await settle();
    final detour = g.routeBetween(_start, _dest, blocked: {first})!;
    await engine.answer(true);
    final second = detour.edgeIds.firstWhere((e) => !base.edgeIds.contains(e));
    obs.add([_obs(g, first), _obs(g, second)]);
    await settle();
    final p = last()!;
    expect(p.obstruction.edgeId, second);
    final detour2 = g.routeBetween(_start, _dest, blocked: {first, second})!;
    expect(p.newRoute.seconds, detour2.seconds);
  });

  test('wygaśnięcie blokady zdejmuje propozycję', () async {
    pos.set(_start);
    dest.add(_dest);
    obs.add([_obs(g, onRoute())]);
    await settle();
    expect(last(), isNotNull);
    obs.add(const []);
    await settle();
    expect(last(), isNull);
  });

  test('blokada odcinka już przejechanego nie daje propozycji', () async {
    pos.set(_start);
    dest.add(_dest);
    await settle();
    final passed = base.edgeIds.first;
    // Kierowca stoi przy końcu trasy bazowej; pierwszy odcinek jest za nim.
    pos.set(_dest);
    obs.add([_obs(g, passed)]);
    await settle();
    expect(last(), isNull);
  });

  test('bez pozycji albo bez celu nie ma propozycji ani trasy', () async {
    obs.add([_obs(g, onRoute())]);
    await settle();
    expect(last(), isNull);
    expect(engine.currentRoute, isNull);
    pos.set(_start);
    await settle();
    expect(last(), isNull);
    dest.add(_dest);
    await settle();
    expect(last(), isNotNull);
    dest.add(null);
    await settle();
    expect(last(), isNull);
    expect(engine.currentRoute, isNull);
  });

  test('zmiana celu zaczyna od nowa: odrzucenia nie przechodzą na kolejne zadanie', () async {
    pos.set(_start);
    dest.add(_dest);
    obs.add([_obs(g, onRoute())]);
    await settle();
    await engine.answer(false);
    expect(last(), isNull);
    dest.add(null);
    await settle();
    dest.add(_dest);
    await settle();
    expect(last(), isNotNull);
  });

  test('późny słuchacz od razu dostaje bieżącą propozycję', () async {
    pos.set(_start);
    dest.add(_dest);
    obs.add([_obs(g, onRoute())]);
    await settle();
    final late = <RerouteVM?>[];
    final s = engine.proposal.listen(late.add);
    await settle();
    expect(late.single, isNotNull);
    await s.cancel();
  });

  test('odpowiedź bez propozycji nic nie robi', () async {
    pos.set(_start);
    dest.add(_dest);
    await settle();
    await engine.answer(true);
    await engine.answer(false);
    expect(engine.currentRoute!.seconds, base.seconds);
    expect(last(), isNull);
  });

  test('zjazd z trasy bez przyjętego objazdu: trasa przeliczana z bieżącej pozycji', () async {
    pos.set(_start);
    dest.add(_dest);
    await settle();
    // Pozycja daleko od trasy bazowej, bliżej celu z innej strony.
    const away = GeoPoint(52.2400, 21.0450);
    pos.set(away);
    await settle();
    final expected = g.routeBetween(away, _dest)!;
    expect(engine.currentRoute!.seconds, expected.seconds);
  });
}
