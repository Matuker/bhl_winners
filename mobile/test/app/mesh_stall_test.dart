// Wymiana telefon–telefon nie może zawisnąć, gdy telefon ma kilka łączy naraz: dwa łącza do tego
// samego sąsiada (Bluetooth i Wi-Fi jednocześnie) albo trzech sąsiadów w komplecie. Zawieszona
// sesja blokowała łącze na stałe: po zerwaniu drugiego łącza (telefon „offline”) nie docierało nic,
// także propozycje zleceń dla kierowcy.
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sztafeta/app/sync_engine.dart';
import 'package:sztafeta/contracts/models.dart' as m;
import 'package:sztafeta/contracts/peer_link.dart';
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
  _P(this.name, this.node, this.engine);
  final String name;
  final ObservableNode node;
  final SyncEngine engine;
  bool has(Verified v) => node.store.have().contains(v.author, v.seq);
}

void main() {
  late Real real;
  late Node hqn;
  late Keypair nobody; // klucz bez nadania: telefon tylko przekazuje
  final all = <_P>[];
  var seq = 0;

  setUp(() async {
    all.clear();
    real = await Real.create();
    hqn = await real.hqNode()
      ..demo = true;
    nobody = await demoKey(pbe.Role.FACILITY, 99);
    addTearDown(() async {
      for (final p in all) {
        await p.engine.dispose();
      }
    });
  });

  Future<_P> phone(
    String name,
    int dev,
    List<MeshTransport> transports, {
    Duration? stall,
    FakeServer? server,
    Keypair? key,
  }) async {
    final n = observableNode(real, dev)..demo = true;
    for (final g in real.grantEvents) {
      await n.ingest(g, Via.nearby, Origin.mesh, t0);
    }
    final e = SyncEngine(
      node: n,
      keys: StaticDeviceKey(key ?? nobody),
      transports: transports,
      serverUrl: server == null ? '' : 'http://serwer.test:8080',
      httpClient: server?.client,
      mode: m.SyncMode.demo,
      nowMs: () => t0,
      statusEvery: const Duration(milliseconds: 5),
      sessionStall: stall ?? const Duration(seconds: 15),
    );
    final p = _P(name, n, e);
    all.add(p);
    return p;
  }

  /// Nowe zdarzenie sztabu (jak z serwera), jeszcze nigdzie niedostarczone.
  Future<Verified> fresh() => real.announce(hqn, 'komunikat ${++seq}');

  Future<void> deliver(_P p, Verified v) => p.node.ingest(v.raw, Via.server, Origin.mesh, t0);

  Future<void> quiet(List<_P> ps, {String what = 'sesje zakończone'}) => waitFor(
        () => ps.every((p) => p.engine.busyLinkCount == 0),
        timeout: const Duration(seconds: 3),
        what: '$what (zajęte łącza: ${ps.map((p) => '${p.name}=${p.engine.busyLinkCount}').join(', ')})',
      );

  for (final cut in [0, 1]) {
    test('dwa łącza do tego samego sąsiada: po zerwaniu łącza $cut drugie nadal przenosi zdarzenia', () async {
      final nets = [LoopbackTransport.pair(), LoopbackTransport.pair()];
      final a = await phone('A', 1, [nets[0].transports[0], nets[1].transports[0]]);
      final b = await phone('B', 2, [nets[0].transports[1], nets[1].transports[1]]);
      await a.engine.start();
      await b.engine.start();
      await waitFor(() => a.engine.linkCount == 2 && b.engine.linkCount == 2, what: 'dwa łącza');
      await quiet([a, b], what: 'pierwsze sesje');

      // Zdarzenie z serwera trafia do A; rusza wymiana na obu łączach naraz.
      final e1 = await fresh();
      await deliver(a, e1);
      await waitFor(() => b.has(e1), what: 'B dostał e1');
      await quiet([a, b], what: 'sesje po e1');

      // Telefon traci jedno łącze (np. wychodzi z Wi-Fi): drugie musi działać.
      nets[cut].cut(nets[cut].transports[0], nets[cut].transports[1]);
      await waitFor(() => a.engine.linkCount == 1 && b.engine.linkCount == 1, what: 'jedno łącze');
      final e2 = await fresh();
      await deliver(a, e2);
      await waitFor(() => b.has(e2), timeout: const Duration(seconds: 3), what: 'B dostał e2 po pozostałym łączu');

      // I w drugą stronę (odpowiedź kierowcy).
      final e3 = await fresh();
      await deliver(b, e3);
      await waitFor(() => a.has(e3), timeout: const Duration(seconds: 3), what: 'A dostał e3');
    });
  }

  test('kierowca offline: zlecenie z serwera dociera przez telefon-bramę, odpowiedź wraca na serwer', () async {
    // Brama widzi serwer i ma z kierowcą dwa łącza (Wi-Fi i Bluetooth). Kierowca serwera nie widzi.
    final server = FakeServer(hqn);
    final nets = [LoopbackTransport.pair(), LoopbackTransport.pair()];
    final gate = await phone('brama', 1, [nets[0].transports[0], nets[1].transports[0]], server: server);
    final driver = await phone('kierowca', 2, [nets[0].transports[1], nets[1].transports[1]], key: real.driver);
    await gate.engine.start();
    await driver.engine.start();
    await waitFor(() => gate.engine.linkCount == 2 && driver.engine.linkCount == 2, what: 'dwa łącza');

    // Sztab wystawia propozycję, gdy kierowca jest jeszcze w Wi-Fi (oba łącza).
    final p1 = await hqn.emit(
      real.hq,
      (b) => b.proposal = pb.Proposal(proposalId: 1, vehicleId: 1, orderId: 31, kind: pbe.ProposalKind.ADD),
      t0,
    );
    await gate.engine.syncNow();
    await waitFor(() => driver.has(p1), what: 'kierowca dostał pierwszą propozycję');
    await quiet([gate, driver], what: 'sesje po pierwszej propozycji');

    // Kierowca wychodzi z Wi-Fi: zostaje samo łącze Bluetooth. Następna propozycja musi dojść.
    nets[0].cut(nets[0].transports[0], nets[0].transports[1]);
    await waitFor(() => driver.engine.linkCount == 1, what: 'samo łącze Bluetooth');
    final p2 = await hqn.emit(
      real.hq,
      (b) => b.proposal = pb.Proposal(proposalId: 2, vehicleId: 1, orderId: 32, kind: pbe.ProposalKind.ADD),
      t0,
    );
    await gate.engine.syncNow();
    await waitFor(() => driver.has(p2), timeout: const Duration(seconds: 3), what: 'kierowca offline dostał propozycję');

    // Kierowca przyjmuje: odpowiedź idzie przez bramę na serwer.
    final answer = await driver.node.emit(
      real.driver,
      (b) => b.proposalAnswer = pb.ProposalAnswer(proposalId: 2, accept: true),
      t0,
    );
    await waitFor(() => gate.has(answer), timeout: const Duration(seconds: 3), what: 'brama dostała odpowiedź');
    await waitFor(
      () => hqn.store.have().contains(answer.author, answer.seq),
      timeout: const Duration(seconds: 5),
      what: 'serwer dostał odpowiedź kierowcy',
    );
  });

  test('trzy telefony każdy z każdym: po serii zdarzeń z różnych stron żadna sesja nie wisi', () async {
    // Trójkąt A–B, B–C, A–C: każdy telefon ma dwa łącza (jak trzy telefony w zasięgu Nearby).
    final ab = LoopbackTransport.pair(), bc = LoopbackTransport.pair(), ac = LoopbackTransport.pair();
    final a = await phone('A', 1, [ab.transports[0], ac.transports[0]]);
    final b = await phone('B', 2, [ab.transports[1], bc.transports[0]]);
    final c = await phone('C', 3, [bc.transports[1], ac.transports[1]]);
    final ps = [a, b, c];
    for (final p in ps) {
      await p.engine.start();
    }
    await waitFor(() => ps.every((p) => p.engine.linkCount == 2), what: 'trójkąt łączy');
    await quiet(ps, what: 'pierwsze sesje');

    final rnd = Random(7);
    for (var round = 0; round < 40; round++) {
      // Zdarzenie dociera z serwera do jednego albo (prawie jednocześnie) do dwóch telefonów,
      // a czasem tuż za nim idzie następne.
      final events = [await fresh(), if (rnd.nextInt(3) == 0) await fresh()];
      final first = ps[rnd.nextInt(3)];
      final second = rnd.nextBool() ? ps[rnd.nextInt(3)] : null;
      for (final e in events) {
        final f1 = deliver(first, e);
        if (second != null && second != first) await deliver(second, e);
        await f1;
      }
      await waitFor(() => ps.every((p) => events.every(p.has)),
          timeout: const Duration(seconds: 3), what: 'runda $round: zdarzenia u wszystkich');
      await quiet(ps, what: 'runda $round');
    }
  });

  test('sesja bez odpowiedzi jest ponawiana: sąsiad, który zamilkł w połowie, dostaje nowe Hello', () async {
    // Sąsiad w starszej wersji może zawisnąć w sesji; nowe Hello zaczyna u niego sesję od nowa.
    final net = LoopbackTransport.pair();
    final a = await phone('A', 1, [net.transports[0]], stall: const Duration(milliseconds: 200));
    final hellos = <pb.Hello>[];
    final sub = net.transports[1].links.listen((link) {
      link.frames.listen((bytes) {
        final f = pb.Frame.fromBuffer(Uint8List.fromList(bytes));
        if (f.whichKind() == pb.Frame_Kind.hello) hellos.add(f.hello);
      });
    });
    addTearDown(sub.cancel);
    await net.transports[1].start(); // surowy koniec łącza: nikt nie odpowiada
    await a.engine.start();

    await waitFor(() => hellos.length >= 3, timeout: const Duration(seconds: 3), what: 'ponowione Hello');
    expect(a.engine.linkCount, 1, reason: 'łącze zostaje, ponawiana jest tylko sesja');
  });
}
