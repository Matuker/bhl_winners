// M10 ze specyfikacji (recenzent): sesje na wszystkich łączach, brama, okno natychmiastowe,
// telemetria przeskoków, duże zdarzenie wobec max_bytes, zachowanie offline i tryby energii.
// Źródła: docs/spec/07 §4, §7, §8; docs/spec/03 §5; docs/spec/10 „M4 / M5 / M10”, scenariusz E2E 2 i 14.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sztafeta/app/settings_store.dart';
import 'package:sztafeta/app/sync_engine.dart';
import 'package:sztafeta/contracts/models.dart' hide Via;
import 'package:sztafeta/core/node.dart';
import 'package:sztafeta/core/session.dart';
import 'package:sztafeta/core/store.dart' as st;
import 'package:sztafeta/core/sync_client.dart';
import 'package:sztafeta/gen/sztafeta.pb.dart' as pb;
import 'package:sztafeta/transport/loopback/loopback_transport.dart';
import 'package:sztafeta/transport/scheduler/sync_scheduler.dart' as sch;

import 'm10_spec_support.dart';

void main() {
  late Real real;
  late Node hqn;

  setUp(() async {
    real = await Real.create();
    hqn = await real.hqNode();
  });

  group('sesje na wszystkich łączach', () {
    test('telefon z dwiema sieciami (dwa transporty) przekazuje zdarzenia między nimi', () async {
      final n1 = LoopbackTransport.pair(); // X — H
      final n2 = LoopbackTransport.pair(); // H — Y
      final x = await phone(real, real.facility, 1, transport: n1.transports[0]);
      final h = await multiPhone(real, real.driver, 2, [n1.transports[1], n2.transports[0]]);
      final y = await phone(real, real.warehouse, 3, transport: n2.transports[1]);
      addTearDown(() async {
        for (final p in [x, h, y]) {
          await p.engine.dispose();
        }
      });
      for (final p in [h, x, y]) {
        await p.engine.start();
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      final ev = await real.need(x.node);
      await waitFor(() => y.has(ev.author, ev.seq), what: 'zdarzenie X na Y przez H (dwa transporty)');
      expect(h.engine.linkCount, 2);
      SyncStatus? last;
      final sub = h.engine.status.listen((v) => last = v);
      addTearDown(sub.cancel);
      await waitFor(() => last?.peersInRange == 2, what: 'peersInRange sumuje sąsiadów ze wszystkich transportów');
    });

    test('gwiazda: hub ma sesje z czterema sąsiadami naraz, wszyscy się zbiegają', () async {
      final nets = [for (var i = 0; i < 4; i++) LoopbackTransport.pair()];
      final hub = await multiPhone(real, real.driver, 9, [for (final n in nets) n.transports[0]]);
      final spokes = [
        for (var i = 0; i < 4; i++) await phone(real, real.facility, 10 + i, transport: nets[i].transports[1]),
      ];
      addTearDown(() async {
        await hub.engine.dispose();
        for (final p in spokes) {
          await p.engine.dispose();
        }
      });
      await hub.engine.start();
      for (final p in spokes) {
        await p.engine.start();
      }
      final ev = await real.chat(spokes[0].node, real.facility, 'z krańca gwiazdy');
      for (final p in spokes) {
        await waitFor(() => p.has(ev.author, ev.seq), what: 'zdarzenie u każdego sąsiada huba');
      }
      expect(hub.engine.linkCount, 4);
    });

    test('rozłączenie jednego łącza nie psuje pozostałych; po przywróceniu sesja rusza ponownie', () async {
      final net = LoopbackTransport.chain(3);
      final a = await phone(real, real.facility, 1, transport: net.transports[0]);
      final m = await phone(real, real.driver, 2, transport: net.transports[1]);
      final c = await phone(real, real.warehouse, 3, transport: net.transports[2]);
      addTearDown(() async {
        for (final p in [a, m, c]) {
          await p.engine.dispose();
        }
      });
      for (final p in [a, m, c]) {
        await p.engine.start();
      }
      net.cut(net.transports[0], net.transports[1]);
      final ev = await real.chat(a.node, real.facility, 'w trakcie przerwy');
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(m.has(ev.author, ev.seq), isFalse);
      final other = await real.chat(c.node, real.warehouse, 'druga strona działa');
      await waitFor(() => m.has(other.author, other.seq), what: 'łącze M-C działa mimo zerwania A-M');
      net.restore(net.transports[0], net.transports[1]);
      await waitFor(() => c.has(ev.author, ev.seq), what: 'zdarzenie dochodzi po przywróceniu łącza');
    });

    test('duży dziennik (setki zdarzeń) dzieli się na ramki ≤ 32 KB i pusty telefon się zbiega', () async {
      final net = LoopbackTransport.pair();
      final a = await phone(real, real.driver, 1, transport: net.transports[0]);
      for (var i = 0; i < 150; i++) {
        await real.chat(a.node, real.driver, randomText(400, seed: i));
      }
      final b = await phone(real, real.warehouse, 2, transport: net.transports[1]);
      addTearDown(() async {
        await a.engine.dispose();
        await b.engine.dispose();
      });
      await a.engine.start();
      await b.engine.start();
      await waitFor(
        () => a.node.store.meshHave().hash().toString() == b.node.store.meshHave().hash().toString(),
        timeout: const Duration(seconds: 20),
        what: 'zbieżność po dużej paczce',
      );
      expect(b.engine.linkCount, 1, reason: 'łącze nie zostało zerwane przez zbyt dużą ramkę');
    }, timeout: const Timeout(Duration(seconds: 40)));

    test('dispose: zamyka łącza, subskrypcje i nie zostawia działających timerów', () async {
      final net = LoopbackTransport.pair();
      final a = await phone(real, real.facility, 1, transport: net.transports[0], mode: SyncMode.normal);
      final b = await phone(real, real.warehouse, 2, transport: net.transports[1], mode: SyncMode.normal);
      await a.engine.start();
      await b.engine.start();
      await waitFor(() => a.engine.linkCount == 1, what: 'łącze');
      await a.engine.dispose();
      await a.engine.dispose(); // idempotentne
      expect(a.engine.linkCount, 0);
      // zdarzenia po dispose nie wywołują żadnej pracy ani wyjątku
      await real.need(a.node);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(a.engine.meshWindowOpen, isFalse);
      await b.engine.dispose();
    });
  });

  group('brama (telefon z dostępem do serwera przekazuje zdarzenia meshu)', () {
    test('zdarzenie pilne z meshu trafia na serwer od razu także w trybie oszczędnym', () async {
      final server = RecordingServer(hqn);
      final net = LoopbackTransport.pair();
      final a = await phone(real, real.facility, 1, transport: net.transports[0]);
      final gate = await phone(real, real.driver, 2,
          transport: net.transports[1], mode: SyncMode.saver, serverUrl: 'http://serwer.test', client: server.client);
      addTearDown(() async {
        await a.engine.dispose();
        await gate.engine.dispose();
      });
      await a.engine.start();
      await gate.engine.start();
      await waitFor(() => server.requests.isNotEmpty, what: 'pierwszy kontakt bramy z serwerem');
      // spokojne zdarzenie z meshu: brama czeka z nim do okna serwera (co 2 min)
      final calm = await real.chat(a.node, real.facility, 'spokojnie');
      await waitFor(() => gate.has(calm.author, calm.seq), what: 'chat na bramie');
      await Future<void>.delayed(const Duration(milliseconds: 400));
      expect(server.node.store.have().contains(calm.author, calm.seq), isFalse,
          reason: 'tryb oszczędny: serwer co 2 min, zdarzenie klasy 4 nie otwiera okna');
      // pilne (klasa 0) z meshu: brama nie czeka
      final need = await real.need(a.node);
      await waitFor(() => server.node.store.have().contains(need.author, need.seq),
          timeout: const Duration(seconds: 3), what: 'pilna potrzeba na serwerze (brama w trybie oszczędnym)');
    });

    test('brama nie wypuszcza do meshu zdarzeń zakresu serwer ani nie wysyła na serwer cudzych bezpośrednich', () async {
      final server = RecordingServer(hqn);
      final net = LoopbackTransport.pair();
      final other = await phone(real, real.warehouse, 1, transport: net.transports[0]);
      final gate = await phone(real, real.driver, 2,
          transport: net.transports[1], serverUrl: 'http://serwer.test', client: server.client);
      addTearDown(() async {
        await other.engine.dispose();
        await gate.engine.dispose();
      });
      await other.engine.start();
      await gate.engine.start();
      final st = await real.stock(gate.node); // zakres bezpośredni (tylko serwer)
      await waitFor(() => server.node.store.have().contains(st.author, st.seq), what: 'StockSet na serwerze');
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(other.has(st.author, st.seq), isFalse);
      // serwer odpowiada tylko zakresem mesh: StockSet serwera nie wraca do bramy jako „nowe”
      expect(gate.engine.serverAckAt(st.author, st.seq), isNotNull);
    });

    test('dwie bramy z jednym serwerem: ta sama paczka nie mnoży zdarzeń na serwerze', () async {
      final server = RecordingServer(hqn);
      final net = LoopbackTransport.chain(3);
      final g1 = await phone(real, real.driver, 1,
          transport: net.transports[0], serverUrl: 'http://serwer.test', client: server.client);
      final mid = await phone(real, real.facility, 2, transport: net.transports[1]);
      final g2 = await phone(real, real.warehouse, 3,
          transport: net.transports[2], serverUrl: 'http://serwer.test', client: server.client);
      addTearDown(() async {
        for (final p in [g1, mid, g2]) {
          await p.engine.dispose();
        }
      });
      for (final p in [g1, mid, g2]) {
        await p.engine.start();
      }
      final ev = await real.need(mid.node);
      await waitFor(() => server.node.store.have().contains(ev.author, ev.seq), what: 'zdarzenie na serwerze');
      await waitFor(() => g1.engine.serverAckAt(ev.author, ev.seq) != null && g2.engine.serverAckAt(ev.author, ev.seq) != null,
          what: 'obie bramy widzą potwierdzenie serwera');
      var total = 0;
      server.node.store.replay((_) => total++);
      final before = total;
      await g1.engine.syncNow();
      await g2.engine.syncNow();
      total = 0;
      server.node.store.replay((_) => total++);
      expect(total, before);
    });
  });

  group('okno natychmiastowe i tryby energii', () {
    test('lokalne zdarzenie klasy 0 w trybie oszczędnym wywołuje kontakt z serwerem natychmiast (nie po 2 min)', () async {
      final server = RecordingServer(hqn);
      final p = await phone(real, real.facility, 1,
          mode: SyncMode.saver, serverUrl: 'http://serwer.test', client: server.client);
      addTearDown(p.engine.dispose);
      await p.engine.start();
      await waitFor(() => server.requests.isNotEmpty, what: 'kontakt początkowy');
      await Future<void>.delayed(const Duration(milliseconds: 100));
      final before = server.requests.length;
      final calm = await real.chat(p.node, real.facility, 'spokojne');
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(server.requests.length, before, reason: 'klasa 4 nie otwiera okna');
      expect(server.node.store.have().contains(calm.author, calm.seq), isFalse);
      final need = await real.need(p.node); // klasa 0
      await waitFor(() => server.node.store.have().contains(need.author, need.seq),
          timeout: const Duration(seconds: 3), what: 'zdarzenie klasy 0 na serwerze');
      expect(server.node.store.have().contains(calm.author, calm.seq), isTrue, reason: 'zaległe jedzie razem');
    });

    test('lokalne zdarzenie klasy 1 (StockSet) także otwiera okno natychmiast', () async {
      final server = RecordingServer(hqn);
      final p = await phone(real, real.warehouse, 1,
          mode: SyncMode.saver, serverUrl: 'http://serwer.test', client: server.client);
      addTearDown(p.engine.dispose);
      await p.engine.start();
      await waitFor(() => server.requests.isNotEmpty, what: 'kontakt początkowy');
      await Future<void>.delayed(const Duration(milliseconds: 100));
      final st = await real.stock(p.node);
      await waitFor(() => server.node.store.have().contains(st.author, st.seq),
          timeout: const Duration(seconds: 3), what: 'StockSet na serwerze');
    });

    test('profile trybów odpowiadają tabeli ze spec 07 §4', () {
      final demo = sch.kSyncProfiles[sch.SyncMode.demo]!;
      expect(demo.meshAlways, isTrue);
      expect(demo.serverEvery, const Duration(seconds: 3));
      final normal = sch.kSyncProfiles[sch.SyncMode.normal]!;
      expect((normal.meshWindow, normal.meshEvery, normal.serverEvery),
          (const Duration(seconds: 15), const Duration(seconds: 60), const Duration(seconds: 30)));
      final saver = sch.kSyncProfiles[sch.SyncMode.saver]!;
      expect((saver.meshWindow, saver.meshEvery, saver.serverEvery),
          (const Duration(seconds: 10), const Duration(minutes: 5), const Duration(minutes: 2)));
    });

    test('tryb jest zapamiętany i przeżywa restart silnika; tryb steruje flagą demo węzła (TTL)', () async {
      final kv = MemoryKeyValueStore();
      final p = await phone(real, real.facility, 1, settings: kv);
      expect(p.node.demo, isTrue);
      await p.engine.setSyncMode(SyncMode.normal);
      expect(p.node.demo, isFalse);
      expect(kv.get(kSettingMode), 'normal');
      expect((await p.engine.status.first).mode, SyncMode.normal);
      await p.engine.dispose();
      final p2 = await phone(real, real.facility, 1, settings: kv);
      addTearDown(p2.engine.dispose);
      expect(p2.engine.mode, SyncMode.normal);
      expect(p2.node.demo, isFalse);
    });

    test('tryb normalny: okno mesh jest otwarte na starcie i zamyka się po 15 s', () async {
      final net = LoopbackTransport.pair();
      final a = await phone(real, real.facility, 1, transport: net.transports[0], mode: SyncMode.normal);
      addTearDown(a.engine.dispose);
      await a.engine.start();
      expect(a.engine.meshWindowOpen, isTrue);
      await Future<void>.delayed(const Duration(seconds: 14));
      expect(a.engine.meshWindowOpen, isTrue);
      await waitFor(() => !a.engine.meshWindowOpen, timeout: const Duration(seconds: 3), what: 'zamknięcie okna po 15 s');
    }, timeout: const Timeout(Duration(seconds: 30)));

    test('zmiana trybu na demo otwiera mesh od razu', () async {
      final net = LoopbackTransport.pair();
      final a = await phone(real, real.facility, 1, transport: net.transports[0], mode: SyncMode.saver);
      addTearDown(a.engine.dispose);
      await a.engine.start();
      await a.engine.setSyncMode(SyncMode.demo);
      expect(a.engine.meshWindowOpen, isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(a.engine.meshWindowOpen, isTrue);
      expect((await a.engine.status.first).mode, SyncMode.demo);
    });
  });

  group('telemetria przeskoków', () {
    test('E2E 2: placówka → mieszkaniec → kierowca-brama → serwer, raporty przeskoków dochodzą do serwera w kolejności', () async {
      final server = RecordingServer(hqn);
      final net = LoopbackTransport.chain(3);
      final fac = await phone(real, real.facility, 1, transport: net.transports[0]);
      final res = await phone(real, real.warehouse, 2, transport: net.transports[1]);
      final gate = await phone(real, real.driver, 3,
          transport: net.transports[2], serverUrl: 'http://serwer.test', client: server.client);
      addTearDown(() async {
        for (final p in [fac, res, gate]) {
          await p.engine.dispose();
        }
      });
      for (final p in [fac, res, gate]) {
        await p.engine.start();
      }
      final need = await real.need(fac.node);
      await waitFor(() => server.node.store.have().contains(need.author, need.seq), what: 'potrzeba na serwerze');
      await waitFor(() => server.hops.length >= 2, what: 'raporty przeskoków na serwerze');
      final hops = server.hops;
      final first = hops.indexWhere((h) => _same(h.fromDevice, dev(1)) && _same(h.toDevice, dev(2)));
      final second = hops.indexWhere((h) => _same(h.fromDevice, dev(2)) && _same(h.toDevice, dev(3)));
      expect(first, greaterThanOrEqualTo(0), reason: 'przeskok placówka → mieszkaniec');
      expect(second, greaterThanOrEqualTo(0), reason: 'przeskok mieszkaniec → brama');
      expect(hops[first].events, 1);
      expect(hops[first].transport, pb.Transport.SIM);
    });

    test('tryb normalny/oszczędny: raporty przeskoków nie powstają i nie idą na serwer (spec 07 §4)', () async {
      final server = RecordingServer(hqn);
      final net = LoopbackTransport.chain(3);
      final fac = await phone(real, real.facility, 1, transport: net.transports[0], mode: SyncMode.normal);
      final res = await phone(real, real.warehouse, 2, transport: net.transports[1], mode: SyncMode.normal);
      final gate = await phone(real, real.driver, 3,
          transport: net.transports[2],
          mode: SyncMode.normal,
          serverUrl: 'http://serwer.test',
          client: server.client);
      addTearDown(() async {
        for (final p in [fac, res, gate]) {
          await p.engine.dispose();
        }
      });
      for (final p in [fac, res, gate]) {
        await p.engine.start();
      }
      final need = await real.need(fac.node);
      await waitFor(() => server.node.store.have().contains(need.author, need.seq), what: 'potrzeba na serwerze');
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(server.hops, isEmpty, reason: 'telemetria przeskoków działa tylko w trybie demo');
      expect(res.node.store.hopsForPeer(dev(77)), isEmpty, reason: 'pośrednik w trybie normalnym nie zbiera raportów');
    });

    test('E2E 14: ponowne spotkanie bez nowych zdarzeń to krótka sesja (≤ 100 B na stronę) i 0 zdarzeń', () async {
      final net = LoopbackTransport.pair();
      final a = await phone(real, real.facility, 1, transport: net.transports[0]);
      final b = await phone(real, real.warehouse, 2, transport: net.transports[1]);
      addTearDown(() async {
        await a.engine.dispose();
        await b.engine.dispose();
      });
      await a.engine.start();
      await b.engine.start();
      final ev = await real.need(a.node);
      await waitFor(() => b.has(ev.author, ev.seq), what: 'zbieżność');
      await Future<void>.delayed(const Duration(milliseconds: 300));
      final s1 = await a.engine.status.first;
      final before = a.node.store.have().hash().toString();
      await a.engine.syncNow();
      net.cut(net.transports[0], net.transports[1]);
      net.restore(net.transports[0], net.transports[1]);
      await waitFor(() => a.engine.linkCount == 1, what: 'nowe łącze');
      await Future<void>.delayed(const Duration(milliseconds: 400));
      final s2 = await a.engine.status.first;
      expect(a.node.store.have().hash().toString(), before);
      final delta = s2.bytesOut - s1.bytesOut;
      expect(delta, lessThanOrEqualTo(100 + 20), reason: 'Hello + Done bez zdarzeń: do 100 B w jedną stronę');
      expect(s2.lastSessionBytes, lessThanOrEqualTo(200));
    });
  });

  group('zdarzenie większe niż Hello.max_bytes', () {
    Future<Node> bigServer(String text) async {
      final s = await real.hqNode();
      await real.chat(s, real.driver, text);
      return s;
    }

    test('SyncClient z małym max_bytes przyjmuje paczkę z jednym zdarzeniem większym niż limit', () async {
      final big = randomText(600);
      final serverNode = await bigServer(big);
      final node = await real.phone('klient', 5);
      final client = SyncClient()..maxBytes = 100;
      var rounds = 0;
      while (rounds++ < 6) {
        final req = client.buildRequest(node, t0);
        expect(req.hello.maxBytes, 100);
        final resp = await serverHandle(serverNode, req, t0);
        if (!await client.applyResponse(node, resp, t0)) break;
      }
      expect(serverNode.store.have().hash(), node.store.have().hash(),
          reason: 'klient musi przyjąć zdarzenie ponad limit, bo inaczej postęp stoi');
    });

    test('serwer wysyłający zdarzenie ponad limit: silnik przyjmuje je i liczy odrzucenia = 0', () async {
      final big = randomText(900, seed: 3);
      final serverNode = await bigServer(big);
      final server = RecordingServer(serverNode);
      final p = await phone(real, real.facility, 1, serverUrl: 'http://serwer.test', client: server.client);
      addTearDown(p.engine.dispose);
      p.engine.start();
      await waitFor(() => p.node.store.have().hash().toString() == serverNode.store.meshHave().hash().toString() ||
          p.node.store.meshHave().hash().toString() == serverNode.store.meshHave().hash().toString(), what: 'zbieżność z serwerem');
      expect((await p.engine.status.first).rejected, isEmpty);
    });

    test('sesja telefon–telefon: nadawca z jednym zdarzeniem większym niż max_bytes rozmówcy i tak je wysyła', () async {
      final a = await real.phone('A', 1);
      final b = await real.phone('B', 2);
      final ev = await real.chat(a, real.driver, randomText(600, seed: 9));
      final sa = Session();
      final sb = Session();
      var toA = <pb.Frame>[sb.start(b, maxBytes: 100)]; // B prosi o co najwyżej 100 B
      var toB = <pb.Frame>[sa.start(a)];
      for (var i = 0; i < 10 && (toA.isNotEmpty || toB.isNotEmpty); i++) {
        final nextA = <pb.Frame>[], nextB = <pb.Frame>[];
        for (final f in toA) {
          nextB.addAll((await sa.onFrame(a, f, st.Via.nearby, t0)).frames);
        }
        for (final f in toB) {
          nextA.addAll((await sb.onFrame(b, f, st.Via.nearby, t0)).frames);
        }
        toA = nextA;
        toB = nextB;
      }
      expect(b.store.have().contains(ev.author, ev.seq), isTrue,
          reason: 'zdarzenie większe niż max_bytes powinno wyjść (inaczej postęp stoi)');
    });
  });

  group('offline: brak serwera i brak sąsiadów to nie błąd', () {
    test('silnik bez serwera i bez łączy: start, status, zdarzenia lokalne, dispose bez wyjątków', () async {
      final p = await phone(real, real.facility, 1);
      final seen = <SyncStatus>[];
      final sub = p.engine.status.listen(seen.add);
      await p.engine.start();
      final ev = await real.need(p.node);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      await p.engine.syncNow();
      final s = seen.last;
      expect(s.lastServerContact, isNull);
      expect(s.peersInRange, 0);
      expect(s.pendingOut, greaterThan(0), reason: 'zdarzenie czeka na wysłanie');
      expect(p.has(ev.author, ev.seq), isTrue);
      await sub.cancel();
      await p.engine.dispose();
    });

    test('serwer nieosiągalny (wyjątek sieci): bez utraty zdarzeń; po powrocie serwera wszystko dochodzi', () async {
      final server = RecordingServer(hqn);
      var up = false;
      final client = MockClient((req) async {
        if (!up) throw http.ClientException('brak sieci');
        return server.client.send(http.Request(req.method, req.url)..bodyBytes = req.bodyBytes).then(http.Response.fromStream);
      });
      final p = await phone(real, real.facility, 1, serverUrl: 'http://serwer.test', client: client);
      addTearDown(p.engine.dispose);
      await p.engine.start();
      final ev = await real.need(p.node);
      await p.engine.syncNow(); // nie wolno rzucić
      await p.engine.syncNow();
      expect((await p.engine.status.first).lastServerContact, isNull);
      expect(p.engine.lastError, isNotNull);
      expect(p.has(ev.author, ev.seq), isTrue);
      up = true;
      await p.engine.syncNow();
      await waitFor(() => server.node.store.have().contains(ev.author, ev.seq), what: 'zdarzenie po powrocie serwera');
    });

    test('serwer odpowiada kodem 500 albo wiesza się: syncNow nie rzuca, silnik działa dalej', () async {
      var mode = 500;
      final client = MockClient((req) async {
        if (mode == 500) return http.Response('awaria', 500);
        await Completer<void>().future; // nigdy
        return http.Response('', 200);
      });
      final p = await phone(real, real.facility, 1, serverUrl: 'http://serwer.test', client: client);
      addTearDown(p.engine.dispose);
      await p.engine.start();
      await p.engine.syncNow();
      expect((await p.engine.status.first).lastServerContact, isNull);
      mode = 0;
      final eng = SyncEngine(
        node: p.node,
        keys: p.engine.keys,
        serverUrl: 'http://serwer.test',
        httpClient: client,
        serverTimeout: const Duration(milliseconds: 100),
        nowMs: () => t0,
      );
      await eng.start();
      await waitFor(() => eng.lastError != null, what: 'błąd limitu czasu');
      expect(eng.lastError, contains('limit czasu'));
      await eng.dispose();
    });

    test('odpowiedź 200 ze śmieciem (portal przechwytujący w Wi-Fi) nie wywraca silnika: syncNow nie rzuca', () async {
      final client = MockClient((req) async => http.Response('<html>Wi-Fi login</html>', 200));
      final p = await phone(real, real.facility, 1, serverUrl: 'http://serwer.test', client: client);
      addTearDown(p.engine.dispose);
      await p.engine.start();
      await waitFor(() => p.engine.lastError != null, what: 'pierwszy kontakt zakończony błędem');
      await Future<void>.delayed(const Duration(milliseconds: 100)); // tick bramy skończony
      // Bezpośrednie wywołania (przycisk, zmiana adresu, koniec „odetnij serwer”) nie mogą rzucić.
      await expectLater(p.engine.syncNow(), completes);
      await p.engine.setServerAddress('http://inny.test');
      await p.engine.setServerCut(true);
      await p.engine.setServerCut(false); // uruchamia kontakt bez await (unawaited)
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect((await p.engine.status.first).lastServerContact, isNull);
    });

    test('bootstrap zwraca JSON nie będący obiektem: synchronizacja i tak działa', () async {
      final server = RecordingServer(hqn);
      final client = MockClient((req) async {
        if (req.url.path == '/v1/bootstrap') return http.Response('[]', 200);
        return server.client.send(http.Request(req.method, req.url)..bodyBytes = req.bodyBytes).then(http.Response.fromStream);
      });
      final p = await phone(real, real.facility, 1, serverUrl: 'http://serwer.test', client: client);
      addTearDown(p.engine.dispose);
      await p.engine.start();
      await p.engine.syncNow();
      await waitFor(() => server.requests.isNotEmpty,
          timeout: const Duration(seconds: 3), what: 'synchronizacja mimo nietypowego bootstrapu');
    });

    test('„odetnij serwer” przed startem: żadne żądanie HTTP (także bootstrap) nie wychodzi', () async {
      final server = RecordingServer(hqn);
      final p = await phone(real, real.facility, 1, serverUrl: 'http://serwer.test', client: server.client);
      addTearDown(p.engine.dispose);
      await p.engine.setServerCut(true);
      await p.engine.start();
      await p.engine.syncNow();
      await p.engine.setServerAddress('http://inny.test');
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(server.paths, isEmpty);
    });

    test('dispose podczas trwającego żądania do serwera nie rzuca nieobsłużonych wyjątków', () async {
      final gate = Completer<void>();
      final server = RecordingServer(hqn);
      final client = MockClient((req) async {
        await gate.future;
        return server.client.send(http.Request(req.method, req.url)..bodyBytes = req.bodyBytes).then(http.Response.fromStream);
      });
      final p = await phone(real, real.facility, 1, serverUrl: 'http://serwer.test', client: client);
      await p.engine.start();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await p.engine.dispose();
      p.node.store.close();
      gate.complete();
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });

    test('pełna synchronizacja dużego serwera kończy się w jednym kontakcie (bez czekania na następne okno)', () async {
      final s = await real.hqNode();
      for (var i = 0; i < 400; i++) {
        await real.chat(s, real.driver, randomText(500, seed: i));
      }
      final server = RecordingServer(s);
      final p = await phone(real, real.facility, 1,
          mode: SyncMode.normal, serverUrl: 'http://serwer.test', client: server.client);
      addTearDown(p.engine.dispose);
      await p.engine.start();
      await waitFor(
        () => p.node.store.meshHave().hash().toString() == s.store.meshHave().hash().toString(),
        timeout: const Duration(seconds: 10),
        what: 'pełna synchronizacja w trybie normalnym (następne okno serwera za 30 s)',
      );
    }, timeout: const Timeout(Duration(seconds: 40)));
  });
}

bool _same(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

