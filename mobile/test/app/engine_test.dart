// M10: silnik synchronizacji na transporcie w pamięci: zbieżność, okno po zdarzeniu klasy 0/1,
// brama (mesh <-> serwer), „odetnij serwer”, fałszywki i zapamiętane ustawienia.
import 'package:flutter_test/flutter_test.dart';
import 'package:sztafeta/app/settings_store.dart';
import 'package:sztafeta/app/sync_engine.dart';
import 'package:sztafeta/contracts/models.dart';
import 'package:sztafeta/core/node.dart';
import 'package:sztafeta/transport/loopback/loopback_transport.dart';

import 'support.dart';

void main() {
  late Real real;
  late Node hqn;

  setUp(() async {
    real = await Real.create();
    hqn = await real.hqNode();
  });

  test('(a) dwa telefony zbiegają się po zdarzeniu lokalnym', () async {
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
    await waitFor(() => b.has(ev.author, ev.seq), what: 'zdarzenie A na B');

    // i w drugą stronę, już po pierwszej sesji
    final st = await real.stock(b.node); // zakres bezpośredni: nie wychodzi do meshu
    final chat = await real.chat(b.node, real.warehouse, 'cześć');
    await waitFor(() => a.has(chat.author, chat.seq), what: 'zdarzenie B na A');
    expect(a.has(st.author, st.seq), isFalse, reason: 'zakres bezpośredni nie idzie przez mesh');
    expect(a.node.store.have().hash(), isNot(equals(b.node.store.have().hash())));
    expect(a.node.store.meshHave().hash(), equals(b.node.store.meshHave().hash()));

    // telemetria: bajty na łączu, sesja zakończona
    final s = await b.engine.status.first;
    expect(s.bytesIn, greaterThan(0));
    expect(s.bytesOut, greaterThan(0));
    expect(s.lastSessionBytes, greaterThan(0));
    expect(s.peersInRange, 1);
  });

  test('(a) trzy telefony w łańcuchu: zdarzenie przechodzi przez środkowy', () async {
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
    final ev = await real.need(a.node);
    await waitFor(() => c.has(ev.author, ev.seq), what: 'zdarzenie A na C przez B');
  });

  test('(a) lokalne zdarzenie klasy 0/1 otwiera okno natychmiast, także w trybie oszczędnym', () async {
    final net = LoopbackTransport.pair();
    final a = await phone(real, real.facility, 1, transport: net.transports[0], mode: SyncMode.saver);
    // Sąsiad nasłuchuje ciągle (tryb demo): okno oszczędnego telefonu otwiera się tylko u niego.
    final b = await phone(real, real.warehouse, 2, transport: net.transports[1]);
    addTearDown(() async {
      await a.engine.dispose();
      await b.engine.dispose();
    });
    await a.engine.start();
    await b.engine.start();
    expect(a.engine.meshWindowOpen, isTrue, reason: 'okno otwiera się na starcie');
    final first = await real.chat(a.node, real.facility, 'pierwsze');
    await waitFor(() => b.has(first.author, first.seq), what: 'sesja w pierwszym oknie');

    // Tryb oszczędny: okno trwa 10 s, potem zamknięte na 5 minut.
    await waitFor(() => !a.engine.meshWindowOpen, timeout: const Duration(seconds: 15), what: 'zamknięcie okna');

    // Zdarzenie spokojne (klasa 4) nie otwiera okna i nie dociera do sąsiada...
    final calm = await real.chat(a.node, real.facility, 'spokojnie');
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(a.engine.meshWindowOpen, isFalse);
    expect(b.has(calm.author, calm.seq), isFalse);

    // ...a pilne (klasa 0) otwiera je od razu, bez czekania 5 minut, i zabiera zaległe.
    final urgent = await real.need(a.node);
    expect(a.engine.meshWindowOpen, isTrue);
    await waitFor(() => b.has(urgent.author, urgent.seq) && b.has(calm.author, calm.seq), what: 'sesja po zdarzeniu pilnym');
  }, timeout: const Timeout(Duration(seconds: 45)));

  test('seria jednoczesnych zdarzeń z obu stron zbiega się i sesje się uspokajają', () async {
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
    for (var i = 0; i < 12; i++) {
      await Future.wait([
        real.chat(a.node, real.facility, 'a$i'),
        real.chat(c.node, real.warehouse, 'c$i'),
        real.chat(m.node, real.driver, 'm$i'),
      ]);
    }
    await waitFor(
      () => a.node.store.meshHave().hash().toString() == c.node.store.meshHave().hash().toString() &&
          a.node.store.meshHave().hash().toString() == m.node.store.meshHave().hash().toString(),
      what: 'zbieżność trzech telefonów',
    );
    // po zbieżności nie ma już ruchu: bajty na łączu przestają rosnąć
    final s1 = await m.engine.status.first;
    await Future<void>.delayed(const Duration(milliseconds: 300));
    final s2 = await m.engine.status.first;
    expect(s2.bytesOut, s1.bytesOut);
    expect(s2.bytesIn, s1.bytesIn);
  });

  test('(b) brama: A tylko w meshu z B, B z serwerem — zdarzenia idą w obie strony', () async {
    final server = FakeServer(hqn);
    final net = LoopbackTransport.pair();
    final a = await phone(real, real.facility, 1, transport: net.transports[0]);
    final b = await phone(real, real.driver, 2,
        transport: net.transports[1], serverUrl: 'http://serwer.test:8080', client: server.client);
    addTearDown(() async {
      await a.engine.dispose();
      await b.engine.dispose();
    });
    await a.engine.start();
    await b.engine.start();

    // A → mesh → B → serwer (zdarzenie pilne: brama nie czeka na okno serwera)
    final need = await real.need(a.node);
    await waitFor(() => server.node.store.have().contains(need.author, need.seq), what: 'zdarzenie A na serwerze');
    expect(server.syncRequests, greaterThan(0));

    // serwer → B → mesh → A
    final news = await real.announce(server.node, 'Komunikat sztabu');
    await b.engine.syncNow();
    await waitFor(() => b.has(news.author, news.seq), what: 'komunikat na B');
    await waitFor(() => a.has(news.author, news.seq), what: 'komunikat na A przez B');

    // potwierdzenie serwera widać przy zdarzeniu A, które dotarło na serwer przez B
    expect(b.engine.serverAckAt(need.author, need.seq), isNotNull);
    expect(a.engine.serverAckAt(need.author, need.seq), isNull, reason: 'A nie ma własnego łącza z serwerem');
    final sb = await b.engine.status.first;
    expect(sb.lastServerContact, isNotNull);
    expect(sb.clockSkewMs, 250);
    expect(sb.serverAddress, 'http://serwer.test:8080');
    expect(sb.relayedCount, greaterThan(0));
  });

  test('(b) zakresy: zdarzenie bezpośrednie (StockSet) idzie na serwer, nie do sąsiada', () async {
    final server = FakeServer(hqn);
    final net = LoopbackTransport.pair();
    final w = await phone(real, real.warehouse, 1,
        transport: net.transports[0], serverUrl: 'http://serwer.test', client: server.client);
    final other = await phone(real, real.driver, 2, transport: net.transports[1]);
    addTearDown(() async {
      await w.engine.dispose();
      await other.engine.dispose();
    });
    await w.engine.start();
    await other.engine.start();
    final st = await real.stock(w.node);
    await waitFor(() => server.node.store.have().contains(st.author, st.seq), what: 'StockSet na serwerze');
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(other.has(st.author, st.seq), isFalse);
    expect(w.engine.serverAckAt(st.author, st.seq), isNotNull);
  });

  test('(c) setServerCut zatrzymuje ruch do serwera, mesh działa dalej', () async {
    final server = FakeServer(hqn);
    final net = LoopbackTransport.pair();
    final a = await phone(real, real.facility, 1, transport: net.transports[0]);
    final b = await phone(real, real.driver, 2,
        transport: net.transports[1], serverUrl: 'http://serwer.test', client: server.client);
    addTearDown(() async {
      await a.engine.dispose();
      await b.engine.dispose();
    });
    await a.engine.start();
    await b.engine.start();
    await b.engine.syncNow();
    await b.engine.setServerCut(true);
    final before = server.syncRequests;
    expect((await b.engine.status.first).serverCut, isTrue);

    final need = await real.need(a.node);
    await waitFor(() => b.has(need.author, need.seq), what: 'mesh działa mimo odcięcia');
    await b.engine.syncNow();
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect(server.syncRequests, before, reason: 'żadne żądanie HTTP nie wyszło');
    expect(server.node.store.have().contains(need.author, need.seq), isFalse);

    await b.engine.setServerCut(false);
    await waitFor(() => server.node.store.have().contains(need.author, need.seq), what: 'po przywróceniu serwer dostaje zdarzenie');
    expect(server.syncRequests, greaterThan(before));
  });

  test('fałszywki: sąsiad odrzuca je i liczy przyczyny, zdarzenia nie wchodzą do dziennika', () async {
    final net = LoopbackTransport.pair();
    final a = await phone(real, real.facility, 1, transport: net.transports[0]);
    final b = await phone(real, real.warehouse, 2, transport: net.transports[1]);
    addTearDown(() async {
      await a.engine.dispose();
      await b.engine.dispose();
    });
    var last = const SyncStatus();
    final sub = b.engine.status.listen((x) => last = x);
    addTearDown(sub.cancel);
    await a.engine.start();
    await b.engine.start();
    await waitFor(() => a.engine.linkCount == 1 && b.engine.linkCount == 1, what: 'łącze');
    final before = b.node.store.have().hash();

    for (final v in FakeVariant.values) {
      await a.engine.injectFake(v);
    }
    await waitFor(() => last.rejected.values.fold(0, (x, y) => x + y) >= 3, what: 'odrzucenia na B');
    final s = last;
    expect(s.rejected['bad_signature'], 1);
    expect(s.rejected['unknown_author'], 1);
    expect(s.rejected['unauthorized'], 1);
    expect(b.node.store.have().hash(), before);
  });

  test('adres serwera i sąsiedzi LAN są zapamiętani; zły adres to FormatException', () async {
    final kv = MemoryKeyValueStore();
    final a = await phone(real, real.facility, 1, settings: kv);
    await a.engine.setServerAddress('192.168.1.10:8080');
    expect((await a.engine.status.first).serverAddress, 'http://192.168.1.10:8080');
    expect(kv.get(kSettingServer), 'http://192.168.1.10:8080');
    await a.engine.setSyncMode(SyncMode.saver);
    expect(kv.get(kSettingMode), 'saver');
    await a.engine.addManualLanPeer('192.168.1.23:47500');
    await a.engine.addManualLanPeer('192.168.1.23:47500');
    expect(kv.get(kSettingLanPeers), '192.168.1.23:47500');
    expect(() => a.engine.addManualLanPeer('bez-portu'), throwsFormatException);
    expect(() => a.engine.addManualLanPeer('x:99999'), throwsFormatException);
    await a.engine.dispose();

    // nowy silnik na tych samych ustawieniach
    final b = await phone(real, real.facility, 1, settings: kv);
    expect((await b.engine.status.first).serverAddress, 'http://192.168.1.10:8080');
    expect(b.engine.mode, SyncMode.saver);
    await b.engine.setServerAddress('');
    expect((await b.engine.status.first).serverAddress, '');
    expect(kv.get(kSettingServer), isNull);
    await b.engine.dispose();
  });
}
