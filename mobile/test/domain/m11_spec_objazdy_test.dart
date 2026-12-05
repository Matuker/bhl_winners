// M11 z perspektywy specyfikacji (docs/spec/06 §3, §4, §5; 10-testy R5/M6): objazdy liczone
// na urządzeniu, na prawdziwym grafie Warszawy. Testy nie zależą od wewnętrznych szczegółów silnika.

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sztafeta/contracts/app_repository.dart';
import 'package:sztafeta/contracts/models.dart';
import 'package:sztafeta/domain/ports.dart';
import 'package:sztafeta/domain/reroute.dart';
import 'package:sztafeta/routing/road_graph.dart';

const _start = GeoPoint(52.2318, 21.0060);
const _dest = GeoPoint(52.2520, 21.0550);
const _deliveryFar = GeoPoint(52.2100, 20.9800);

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

ObstructionVM _obs(RoadGraph g, int edge, {double c = 0.75, int n = 2, int? edgeId}) {
  return ObstructionVM(
    edgeId: edgeId ?? edge,
    kind: ObstructionKind.bridgeOut,
    pos: g.edgeLine(edge).first,
    line: g.edgeLine(edge),
    credibility: c,
    level: c >= 0.85
        ? CredibilityLevel.confirmed
        : c >= 0.75
            ? CredibilityLevel.probable
            : CredibilityLevel.unconfirmed,
    confirmations: n,
    expiresAt: DateTime.utc(2030),
    blocksRouting: c >= 0.5,
    info: InfoVM(at: DateTime.utc(2026, 12, 5), authorLabel: 'K3', via: Via.nearby),
  );
}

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

QueueItemVM _item(QueueStage stage) => QueueItemVM(
      orderId: 1,
      product: Product.water,
      qty: 10,
      from: const SiteRef(id: 1, name: 'Magazyn', pos: _dest),
      to: const SiteRef(id: 2, name: 'Szpital', pos: _deliveryFar),
      deadline: DateTime.utc(2030),
      urgency: Urgency.normal,
      stage: stage,
      info: InfoVM(at: DateTime.utc(2026, 12, 5), authorLabel: 'sztab', via: Via.server),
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
  void go() {
    pos.set(_start);
    dest.add(_dest);
  }

  /// Odcinki trasy bazowej, których łączne zablokowanie nadal zostawia przejazd.
  List<int> passableOnRoute(int count) {
    final out = <int>[];
    for (final e in base.edgeIds) {
      if (g.routeBetween(_start, _dest, blocked: {...out, e}) != null) out.add(e);
      if (out.length == count) break;
    }
    return out;
  }

  group('próg wiarygodności blokady (06 §4)', () {
    test('c = 0,50 (jeden kierowca) blokuje i daje propozycję objazdu', () async {
      go();
      obs.add([_obs(g, passableOnRoute(1).single, c: 0.5, n: 1)]);
      await settle();
      expect(last(), isNotNull);
    });

    test('c = 0,375 (2 zgłoszenia i 1 „przejezdne”) nie blokuje tras i nie daje propozycji', () async {
      go();
      obs.add([_obs(g, passableOnRoute(1).single, c: 0.375)]);
      await settle();
      expect(last(), isNull);
      expect(engine.currentRoute!.seconds, base.seconds);
    });

    test('c rośnie z 0,375 do 0,75: propozycja pojawia się dopiero po przekroczeniu progu', () async {
      go();
      final e = passableOnRoute(1).single;
      obs.add([_obs(g, e, c: 0.375)]);
      await settle();
      expect(last(), isNull);
      obs.add([_obs(g, e, c: 0.75)]);
      await settle();
      expect(last(), isNotNull);
    });
  });

  group('propozycja dotyczy tylko pozostałej części trasy (06 §5.2)', () {
    test('kierowca w połowie trasy: stara trasa w propozycji to tylko pozostały odcinek', () async {
      go();
      await settle();
      final mid = base.edgeIds.length ~/ 2;
      var node = g.nearestNode(_start);
      for (final e in base.edgeIds.take(mid)) {
        node = g.edgeA(e) == node ? g.edgeB(e) : g.edgeA(e);
      }
      final here = g.nodePos(node);
      pos.set(here);
      final ahead = base.edgeIds.skip(mid + 1).toList();
      final blockedEdge = ahead.firstWhere((e) => g.routeBetween(here, _dest, blocked: {e}) != null);
      obs.add([_obs(g, blockedEdge)]);
      await settle();

      final p = last()!;
      var remaining = 0;
      for (final e in base.edgeIds.skip(mid)) {
        remaining += g.edgeSeconds(e);
      }
      expect(p.oldRoute.seconds, remaining, reason: 'stara trasa = tylko pozostała część');
      final detour = g.routeBetween(here, _dest, blocked: {blockedEdge})!;
      expect(p.newRoute.seconds, detour.seconds);
      expect(p.addedMinutes, ((detour.seconds - remaining) / 60).ceil());
      expect(p.addedMinutes, greaterThan(0));
    });

    test('odcinek za kierowcą (już przejechany) nie daje propozycji, choć jest na trasie bazowej', () async {
      go();
      await settle();
      final behind = base.edgeIds.first;
      pos.set(_dest);
      obs.add([_obs(g, behind)]);
      await settle();
      expect(last(), isNull);
    });
  });

  group('kilka blokad naraz', () {
    test('dwie blokady na trasie: jedna propozycja, objazd omija obie, nazwa zbiorcza', () async {
      go();
      final two = passableOnRoute(2);
      expect(two.length, 2, reason: 'trasa ma co najmniej 2 omijalne odcinki');
      obs.add([for (final e in two) _obs(g, e)]);
      await settle();
      final p = last()!;
      final detour = g.routeBetween(_start, _dest, blocked: two.toSet())!;
      expect(p.newRoute.seconds, detour.seconds);
      expect(p.avoids, contains('2'));
      for (final e in two) {
        expect(detour.edgeIds, isNot(contains(e)));
      }
      await engine.answer(false);
      await settle();
      expect(last(), isNull, reason: 'jedno „Zostaję” zamyka decyzję dla obu blokad');
    });

    test('jedno „Jadę objazdem” przy dwóch blokadach: trasa omija obie, propozycja nie wraca', () async {
      go();
      final two = passableOnRoute(2);
      obs.add([for (final e in two) _obs(g, e)]);
      await settle();
      await engine.answer(true);
      await settle();
      expect(last(), isNull);
      expect(engine.currentRoute!.seconds, g.routeBetween(_start, _dest, blocked: two.toSet())!.seconds);
    });
  });

  group('brak ponownej propozycji po odrzuceniu (06 §5, 07 §6)', () {
    test('kierowca jedzie po trasie węzeł po węźle: odrzucona blokada nie wraca', () async {
      go();
      final e = passableOnRoute(1).single;
      obs.add([_obs(g, e)]);
      await settle();
      expect(last(), isNotNull);
      await engine.answer(false);
      var node = g.nearestNode(_start);
      final idx = base.edgeIds.indexOf(e);
      final after = got.length;
      for (final edge in base.edgeIds.take(idx)) {
        node = g.edgeA(edge) == node ? g.edgeB(edge) : g.edgeA(edge);
        pos.set(g.nodePos(node));
        obs.add([_obs(g, e, n: 3, c: 0.875)]);
      }
      await settle();
      expect(got.skip(after).where((p) => p != null), isEmpty,
          reason: 'po „Zostaję” żadna kolejna propozycja dla tej samej blokady');
    });
  });

  group('trasa zmienia się dopiero po dotknięciu (06 §5.4)', () {
    test('strumień trasy nie emituje nowej trasy między propozycją a odpowiedzią', () async {
      go();
      await settle();
      final routes = <RouteVM?>[];
      final rs = engine.route.listen(routes.add);
      await settle();
      final before = routes.length;
      final e = passableOnRoute(1).single;
      obs.add([_obs(g, e)]);
      await settle();
      obs.add([_obs(g, e, n: 3, c: 0.875)]);
      await settle();
      expect(last(), isNotNull);
      expect(routes.length, before, reason: 'bez dotknięcia trasa kierowcy nie zmienia się');
      await engine.answer(true);
      await settle();
      expect(routes.length, before + 1);
      await rs.cancel();
    });
  });

  group('brak trasy (06 §3, 10-testy: zablokowanie wszystkich mostów)', () {
    List<ObstructionVM> allBridges() => [for (var e = 0; e < g.edgeCount; e++) if (g.edgeIsBridge(e)) _obs(g, e)];

    test('wszystkie przeprawy zablokowane: bez wyjątku i bez propozycji objazdu', () async {
      go();
      obs.add(allBridges());
      await settle();
      expect(last(), isNull);
    });

    test('wszystkie przeprawy zablokowane: kierowca dostaje brak trasy (ekran pokazuje „Brak przejazdu”), nie trasę przez zablokowany most', () async {
      go();
      obs.add(allBridges());
      await settle();
      final r = engine.currentRoute;
      // Spec 06 §3: brak trasy to wynik; kierowca widzi „Brak przejazdu — skontaktuj się ze spedytorem”
      // (ekran pokazuje go, gdy trasa jest null).
      expect(r, isNull, reason: 'currentRoute prowadzi dotychczasową trasą przez zablokowane przeprawy');
    });
  });

  group('wygaśnięcie i powrót utrudnienia (06 §4, §5.1)', () {
    test('wygaśnięcie zdejmuje propozycję, powrót tego samego odcinka proponuje od nowa', () async {
      go();
      final e = passableOnRoute(1).single;
      obs.add([_obs(g, e)]);
      await settle();
      expect(last(), isNotNull);
      obs.add(const []);
      await settle();
      expect(last(), isNull);
      obs.add([_obs(g, e)]);
      await settle();
      expect(last(), isNotNull);
    });

    test('odrzucone, wygasłe i wracające: propozycja od nowa', () async {
      go();
      final e = passableOnRoute(1).single;
      obs.add([_obs(g, e)]);
      await settle();
      await engine.answer(false);
      obs.add(const []);
      await settle();
      obs.add([_obs(g, e)]);
      await settle();
      expect(last(), isNotNull);
    });

    test('wygaśnięcie po przyjęciu objazdu: żadna propozycja, trasa kierowcy nie skacze', () async {
      go();
      obs.add([_obs(g, passableOnRoute(1).single)]);
      await settle();
      await engine.answer(true);
      final r = engine.currentRoute!.seconds;
      obs.add(const []);
      await settle();
      expect(last(), isNull);
      expect(engine.currentRoute!.seconds, r);
    });
  });

  group('odporność', () {
    test('utrudnienie z nieistniejącym odcinkiem jest ignorowane bez wyjątku', () async {
      go();
      obs.add([_obs(g, 0, edgeId: -1), _obs(g, 0, edgeId: g.edgeCount + 5)]);
      await settle();
      expect(last(), isNull);
      expect(engine.currentRoute, isNotNull);
    });
  });

  group('zmiana celu: odbiór -> dostawa (07 §6)', () {
    test('blokada tylko na trasie do dostawy daje propozycję dopiero po odbiorze', () async {
      final repo = _Repo();
      final eng = RerouteEngine.forRepository(repo, g, pos);
      final seen = <RerouteVM?>[];
      final s = eng.proposal.listen(seen.add);
      pos.set(_start);
      final toDelivery = g.routeBetween(_start, _deliveryFar)!;
      final e = toDelivery.edgeIds.firstWhere(
        (x) => !base.edgeIds.contains(x) && g.routeBetween(_start, _deliveryFar, blocked: {x}) != null,
      );
      repo.queueCtl.add([_item(QueueStage.confirmed)]);
      repo.obsCtl.add([_obs(g, e)]);
      await settle();
      expect(seen.last, isNull, reason: 'cel to odbiór; blokada leży poza trasą do magazynu');
      repo.queueCtl.add([_item(QueueStage.pickedUp)]);
      await settle();
      expect(seen.last, isNotNull);
      expect(seen.last!.newRoute.seconds, g.routeBetween(_start, _deliveryFar, blocked: {e})!.seconds);
      await s.cancel();
      await eng.dispose();
    });
  });

  group('wydajność (06 §5: liczenie na telefonie)', () {
    test('pojedyncze przeliczenie objazdu na grafie Warszawy mieści się w 500 ms', () async {
      go();
      await settle();
      final e = passableOnRoute(1).single;
      final sw = Stopwatch()..start();
      obs.add([_obs(g, e)]);
      sw.stop();
      await settle();
      expect(last(), isNotNull);
      // ignore: avoid_print
      print('M11: czas przeliczenia objazdu: ${sw.elapsedMilliseconds} ms');
      expect(sw.elapsedMilliseconds, lessThan(500));
    });

    test('cztery blokady naraz: przeliczenie w 1 s', () async {
      go();
      await settle();
      final four = passableOnRoute(4);
      final sw = Stopwatch()..start();
      obs.add([for (final e in four) _obs(g, e)]);
      sw.stop();
      // ignore: avoid_print
      print('M11: czas przeliczenia 4 blokad: ${sw.elapsedMilliseconds} ms');
      expect(sw.elapsedMilliseconds, lessThan(1000));
    });
  });

  group('wydajność na długiej trasie', () {
    test('trasa przez całe miasto z blokadą pośrodku: przeliczenie w 1 s', () async {
      const a = GeoPoint(52.19, 20.95), b = GeoPoint(52.27, 21.08);
      final long = g.routeBetween(a, b)!;
      final e = long.edgeIds[long.edgeIds.length ~/ 2];
      pos.set(a);
      dest.add(b);
      await settle();
      final sw = Stopwatch()..start();
      obs.add([_obs(g, e)]);
      sw.stop();
      await settle();
      // ignore: avoid_print
      print('M11: przeliczenie przez całe miasto: ${sw.elapsedMilliseconds} ms');
      expect(sw.elapsedMilliseconds, lessThan(1000));
    });
  });

  group('działanie offline', () {
    test('silnik działa wyłącznie na grafie i strumieniach lokalnych', () async {
      go();
      obs.add([_obs(g, passableOnRoute(1).single)]);
      await settle();
      expect(last(), isNotNull);
    });
  });
}
